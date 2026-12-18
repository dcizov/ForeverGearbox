-- Loot Feed rendering (ns.LootFeedRows). No module of its own: LootFeed.lua creates a feed with
-- Rows.New(module) and pushes entries with feed.Add(entry). Must load before LootFeed.lua (.toc).
--
-- Row styles (option "look"), all built from stock game art:
--   card   the loot window's item card atlases (looting_itemcard_*, LootFrame.xml), vertex-tinted
--          with the quality color as LootFrame does
--   dark   black fill at 0.8 alpha (DialogBorderTranslucentTemplate's Bg) plus a quality-colored
--          edge bar
--   band   black horizontal gradient fading toward the far side, plus the edge bar
--   clean  no background; text is outlined to stay legible over the world
-- Icon styles (option "icons"):
--   game    a real ItemButton (quality border via SetItemButtonQuality, stack count)
--   none    no icon; a 1 px slot keeps the text anchors valid
-- "side" is where rows fade and slide out to: "right" (LootFrame's own way: icon and edge bar on
-- the left), "left" (mirrored), or "auto": toward the nearer screen edge, from the feed's x, so a
-- feed on the left fades out to the left. Card art is mirrored for the left. Animations copy
-- LootFrame's ShowAnim (fade in) and, shorter, its SlideOutRightAnim (exit; money rows only fade); merging into a live row plays a short
-- flash. Rows let the mouse through in combat, so the camera can be turned over the feed.
-- "compact": one short line per row (COMPACT measures): the name, and right after it the entry's
-- `short` text ("17x", what you have now) instead of the line under it.
-- Also reads: lines, background, fontSize, duration, growUp, tooltips, dismiss (right-click
-- removes a row), x, y, scale.
--
-- Entry fields accepted by feed.Add:
--   kind      "item", "money", "currency" or "rep"
--   key       merge key; an Add with the key of a live (not exiting) row adds to its count
--   count     amount; also name, icon (file ID or path), link (for the tooltip), quality
--   color     {r, g, b}: card tint / edge bar, flash, and the name unless nameColor is set
--   nameColor optional {r, g, b} override for the name
--   sub       function(entry) -> second line text or ""; subColor its color (default grey)
--   short     function(entry) -> the short form for Compact Lines ("17x"), or nil for none
--   onMerge   function(entry), called after a merge updated count (e.g. to recolor or rename)
--   replace   true: a merge copies this entry's fields over the live row's instead of adding
--             counts (rows that show a current state: bag space, an objective, a skill level)
--   duration  seconds this row stays, instead of the `duration` option (longer rare loot)
--   glow      {r, g, b}: a glow around the icon (an item that starts a quest)
--   junk      true: a small coin on the icon's corner (poor items and Junk List's junk)
--   minor     true: drawn at MINOR opacity (other players' loot)
--   preview   true for Edit Mode samples: never expire, never merge, cleared when Edit Mode closes
local _, ns = ...
local MINOR = 0.7 -- opacity of minor rows (party loot)
local L = ns.L

local Rows = {}
ns.LootFeedRows = Rows

local WIDTH, GAP = 230, 2
local BUTTON = 37     -- ItemButtonTemplate's native size; smaller slots scale the button down
-- Per-style row height, icon size and icon inset. "card" matches LootFrame: a 46 px card with the
-- 37 px item button inset 5. COMPACT replaces whichever style is chosen.
local COMPACT = { height = 24, icon = 20, inset = 2 }
local LOOKS = {
    card = { height = 46, icon = 37, inset = 5 },
    dark = { height = 40, icon = 32, inset = 4 },
    band = { height = 36, icon = 30, inset = 5 },
    clean = { height = 32, icon = 28, inset = 2 },
}
local DARK = 0.8      -- "dark" fill alpha at 100% background (DialogBorderTranslucentTemplate's Bg)
local FLASH = 0.35    -- peak alpha of the merge flash
local CARD_HOVER = 0.7 -- alpha of the click-state stroke shown on card hover, as LootFrame uses
local STAGGER = 0.25  -- delay between expiries of rows added in the same batch
local BATCH = 0.3     -- adds within this many seconds of the previous one form a batch
local SLIDE = 60      -- how far a leaving row slides toward its faded side
local BAND = 0.75     -- "band" gradient alpha at its solid end, at 100% background
local HOVER = 0.2     -- alpha added to dark/band backgrounds while hovered (tooltip rows only)
local BLACK = { 0, 0, 0 }
local GREY = { 0.6, 0.6, 0.6 }
local GLOW = "Interface\\Buttons\\UI-ActionButton-Border" -- the action bar's glow ring, additive
local COIN_ATLAS = "bags-junkcoin" -- Blizzard's junk coin, as Junk List uses it in bags
local COIN_FILE = "Interface\\Buttons\\UI-GroupLoot-Coin-Up"

Rows.GOLD = { 1, 0.82, 0 }
Rows.WHITE = { 1, 1, 1 }
Rows.COIN = "Interface\\Icons\\INV_Misc_Coin_01"

-- An item quality's color as {r, g, b}; white for unknown qualities.
function Rows.QualityColor(quality)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if c then return { c.r, c.g, c.b } end
    return Rows.WHITE
end

-- Creates a feed bound to `module` (reads module.db live). The frame is created lazily by Show,
-- so Add before Show is a no-op.
function Rows.New(module)
    local feed = {}

    local frame
    local rows, pool = {}, {}  -- live rows, oldest first; hidden rows kept for reuse
    local lastAdd, batchIndex = 0, 0 -- batch tracking for nextExpiry()

    -- The active row style; unknown saved values fall back to "card".
    local function style()
        return LOOKS[module.db.look] and module.db.look or "card"
    end

    local function measures()
        return module.db.compact and COMPACT or LOOKS[style()]
    end

    -- Whether rows fade out to the left: chosen, or (Automatic) the feed is left of the middle.
    local function fadesLeft()
        local side = module.db.side
        if side == "auto" then return module.db.x < 0 end
        return side == "left"
    end

    -- Applies the texture's original texcoords (saved as texture.coords), left and right swapped
    -- when `flipped`.
    local function mirror(texture, flipped)
        local c = texture.coords
        if not c or #c < 8 then return end
        if flipped then
            texture:SetTexCoord(c[5], c[6], c[7], c[8], c[1], c[2], c[3], c[4])
        else
            texture:SetTexCoord(unpack(c))
        end
    end

    -- A horizontal gradient from `color` at `alpha` on the solid side to transparent.
    local function fade(texture, color, alpha)
        local solid = CreateColor(color[1], color[2], color[3], alpha)
        local clear = CreateColor(color[1], color[2], color[3], 0)
        if fadesLeft() then
            texture:SetGradient("HORIZONTAL", clear, solid)
        else
            texture:SetGradient("HORIZONTAL", solid, clear)
        end
    end

    -- Shows only the textures of the active style and applies tint, opacity and hover lift.
    -- Called on every draw and on hover changes.
    local function paintBackground(row)
        local opacity = module.db.background / 100
        local look = style()
        local card = look == "card"
        local c = row.entry.color or Rows.GOLD
        local lift = row.hover and HOVER or 0
        row.card:SetShown(card)
        row.stroke:SetShown(card)
        row.highlight:SetShown(card and row.hover == true)
        row.dark:SetShown(look == "dark")
        row.band:SetShown(look == "band")
        row.edge:SetShown(look == "dark" or look == "band")
        row.flash:SetVertexColor(c[1], c[2], c[3])
        if card then
            row.card:SetVertexColor(c[1], c[2], c[3])
            row.card:SetAlpha(opacity)
        elseif look == "dark" then
            row.dark:SetAlpha(math.min(1, DARK * opacity + lift))
        elseif look == "band" then
            fade(row.band, BLACK, math.min(1, BAND * opacity + lift))
        end
        row.edge:SetVertexColor(c[1], c[2], c[3])
    end

    -- Icon slot and edge bar on the solid side, card art mirrored for the left, the exit slide
    -- toward the faded side.
    local function arrangeEnds(row)
        local left = fadesLeft()
        local solid = left and "RIGHT" or "LEFT"
        local inset = measures().inset
        row.slot:ClearAllPoints()
        row.slot:SetPoint(solid, left and -inset or inset, 0)
        for _, texture in ipairs({ row.card, row.stroke, row.highlight }) do mirror(texture, left) end
        row.edge:ClearAllPoints()
        row.edge:SetPoint("TOP" .. solid)
        row.edge:SetPoint("BOTTOM" .. solid)
        -- Text with coin icons in it (money) only fades: the coins in a font string can lag behind a
        -- sliding row and show over the row below for a moment.
        local coins = row.entry and row.entry.kind == "money"
        row.slide:SetOffset(coins and 0 or (left and -SLIDE or SLIDE), 0)
    end

    -- A font string's full text width (unbounded where the client has it), for sizing the name.
    local function textWidth(fontString)
        local width = fontString.GetUnboundedStringWidth and fontString:GetUnboundedStringWidth()
        if type(width) ~= "number" then width = fontString:GetStringWidth() end
        return type(width) == "number" and width or 0
    end

    -- Name beside the icon; the line under it, or in Compact Lines the short text right after the
    -- name ("Linen Cloth 17x"), the name cut short only when both don't fit. With nothing under it
    -- the name is centered on the icon.
    local function arrangeText(row, hasSub, compact)
        local left = fadesLeft()
        local near, far = left and "RIGHT" or "LEFT", left and "LEFT" or "RIGHT"
        local gap = left and -6 or 6
        row.name:ClearAllPoints()
        row.sub:ClearAllPoints()
        row.name:SetJustifyH(near)
        if compact then
            row.sub:SetJustifyH(near)
            row.name:SetPoint(near, row.slot, far, gap, 0)
            local m = measures()
            local room = WIDTH - m.inset - row.slot:GetWidth() - 12
            if hasSub then
                row.sub:SetPoint(near, row.name, far, left and -4 or 4, 0)
                room = room - textWidth(row.sub) - 4
            end
            row.name:SetWidth(math.max(1, math.min(textWidth(row.name), room)))
            return
        end
        row.name:SetWidth(0)
        row.sub:SetJustifyH(near)
        if hasSub then
            row.name:SetPoint("BOTTOM" .. near, row.slot, far, gap, 1)
            row.sub:SetPoint("TOP" .. near, row.name, "BOTTOM" .. near, 0, -1)
            row.sub:SetPoint(far, row, far, -gap, 0)
        else
            row.name:SetPoint(near, row.slot, far, gap, 0)
        end
        row.name:SetPoint(far, row, far, -gap, 0)
    end

    local function applyFonts(row)
        local file = GameFontNormal:GetFont()
        if not file then return end
        -- "clean" has no background, so its text is outlined to stay readable.
        local outline = style() == "clean" and "OUTLINE" or ""
        row.name:SetFont(file, module.db.fontSize, outline)
        row.sub:SetFont(file, math.max(8, module.db.fontSize - 2), outline)
    end

    -- Fully redraws a row from row.entry and current options. Safe to call repeatedly (merges,
    -- option changes); every visual property is set, nothing is assumed from the previous draw.
    local function draw(row)
        local e = row.entry
        local m = measures()
        row:SetHeight(m.height)
        row.slot:SetSize(m.icon, m.icon)
        row.item:SetScale(m.icon / BUTTON)
        local icons = module.db.icons == "none" and "none" or "game" -- old "plain"/"border" read as game
        local stack = (e.kind == "item" or e.kind == "currency") and (e.count or 0) > 1
        local count = stack and e.count or ""
        -- "none" keeps a 1 px slot because the text is anchored to the slot's far edge.
        row.slot:SetWidth(icons == "none" and 1 or m.icon)
        row.item:SetShown(icons == "game")
        if icons == "game" then
            local item = row.item
            item.icon:SetTexture(e.icon or 134400)
            -- SetItemButtonQuality draws no border for Common or nil quality (money), as LootFrame.
            -- Only item entries pass a link; currency links are not item links.
            if item.SetItemButtonQuality then item:SetItemButtonQuality(e.quality, e.kind == "item" and e.link or nil) end
            item.Count:SetText(count)
            item.Count:SetShown(stack)
        end
        applyFonts(row)
        arrangeEnds(row)
        paintBackground(row)
        local nameColor = e.nameColor or e.color or Rows.GOLD
        row.name:SetText(e.name or "")
        row.name:SetTextColor(nameColor[1], nameColor[2], nameColor[3])
        local compact = module.db.compact
        local sub
        if compact then sub = e.short and e.short(e) or "" else sub = e.sub and e.sub(e) or "" end
        local subColor = e.subColor or GREY
        row.sub:SetText(sub)
        row.sub:SetShown(sub ~= "")
        row.sub:SetTextColor(subColor[1], subColor[2], subColor[3])
        arrangeText(row, sub ~= "", compact)
        if e.glow then row.glow:SetVertexColor(e.glow[1], e.glow[2], e.glow[3]) end
        row.glow:SetShown(e.glow ~= nil and icons ~= "none")
        row.junk:SetShown(e.junk == true and icons ~= "none")
        row.fadeInAlpha:SetToAlpha(e.minor and MINOR or 1)
        row.link = module.db.tooltips and e.link or nil
        row:EnableMouse(feed.Interactive(row))
    end

    -- Removes a row from the live list, stops its animations, hides it and returns it to the pool.
    -- Callers must call stackRows() afterwards to close the gap.
    local function putAway(row)
        for i, r in ipairs(rows) do
            if r == row then table.remove(rows, i) break end
        end
        row.fadeIn:Stop()
        row.fadeOut:Stop()
        row.hover = false
        row:Hide()
        if GameTooltip:GetOwner() == row then GameTooltip:Hide() end
        pool[#pool + 1] = row
    end

    -- Positions live rows: newest nearest the anchor edge, older rows pushed away (up or down per
    -- growUp). Rows anchor to frame.inner so Edit Mode scale applies to them.
    local function stackRows()
        local up = module.db.growUp
        local n = #rows
        for i, row in ipairs(rows) do
            local offset = (n - i) * (measures().height + GAP)
            row:ClearAllPoints()
            if up then
                row:SetPoint("BOTTOMLEFT", frame.inner, "BOTTOMLEFT", 0, offset)
            else
                row:SetPoint("TOPLEFT", frame.inner, "TOPLEFT", 0, -offset)
            end
        end
    end

    -- Hover only reaches rows that take the mouse (feed.Interactive). Hovering pins the row: expiry
    -- pauses (tick skips hovered rows) and leaving grants at least one more second.
    local function onEnter(row)
        row.hover = true
        paintBackground(row)
        if not row.link then return end
        if GameTooltip:IsForbidden() then return end
        GameTooltip:SetOwner(row, "ANCHOR_LEFT")
        GameTooltip:SetHyperlink(row.link)
        GameTooltip:Show()
    end

    -- Right-click (option `dismiss`) sends the row out at once.
    local function onMouseUp(row, button)
        if button ~= "RightButton" or not module.db.dismiss or row.fadeOut:IsPlaying() then return end
        row.hover = false
        row.expire = 0
        if GameTooltip:GetOwner() == row then GameTooltip:Hide() end
        row.fadeOut:Play()
    end

    local function onLeave(row)
        row.hover = false
        paintBackground(row)
        row.expire = math.max(row.expire, GetTime() + 1)
        if GameTooltip:GetOwner() == row then GameTooltip:Hide() end
    end

    -- Fade in: LootFrame item's ShowAnim (0.1 s alpha 0 -> 1).
    local function addFadeIn(row)
        local group = row:CreateAnimationGroup()
        group:SetToFinalAlpha(true)
        local alpha = group:CreateAnimation("Alpha")
        alpha:SetFromAlpha(0)
        alpha:SetToAlpha(1)
        alpha:SetDuration(0.1)
        alpha:SetSmoothing("IN")
        group:SetScript("OnPlay", function() row:SetAlpha(row.entry and row.entry.minor and MINOR or 1) end)
        row.fadeIn, row.fadeInAlpha = group, alpha
    end

    -- Exit: after LootFrame's SlideOutRightAnim (slide + fade), a shorter slide and the fade over the
    -- whole slide, so a row is gone before the stack closes up. The slide direction is set per draw
    -- in arrangeEnds. On finish the row is pooled and the stack closes up.
    local function addFadeOut(row)
        local group = row:CreateAnimationGroup()
        group:SetToFinalAlpha(true)
        local slide = group:CreateAnimation("Translation")
        slide:SetDuration(0.35)
        slide:SetSmoothing("IN")
        local alpha = group:CreateAnimation("Alpha")
        alpha:SetFromAlpha(1)
        alpha:SetToAlpha(0)
        alpha:SetDuration(0.3)
        alpha:SetSmoothing("OUT")
        group:SetScript("OnFinished", function()
            putAway(row)
            stackRows()
        end)
        row.slide = slide
        row.fadeOut = group
    end

    -- Builds a row with the textures for every style; paintBackground/draw choose what shows.
    local function createRow()
        local row = CreateFrame("Frame", nil, frame.inner)
        row:SetSize(WIDTH, LOOKS.card.height)
        -- "card": LootFrame item card background, stroke, and click-state stroke used as hover.
        -- The atlas texcoords are kept: mirror() needs them after SetAtlas.
        local function cardArt(layer, atlas)
            local texture = row:CreateTexture(nil, layer)
            texture:SetAtlas(atlas)
            texture:SetAllPoints()
            texture.coords = { texture:GetTexCoord() }
            return texture
        end
        row.card = cardArt("BACKGROUND", "looting_itemcard_bg")
        row.stroke = cardArt("BORDER", "looting_itemcard_stroke_normal")
        row.highlight = cardArt("OVERLAY", "looting_itemcard_stroke_clickstate")
        row.highlight:SetBlendMode("ADD")
        row.highlight:SetAlpha(CARD_HOVER)
        -- "dark": solid black; alpha set in paintBackground.
        row.dark = row:CreateTexture(nil, "BACKGROUND")
        row.dark:SetColorTexture(0, 0, 0)
        row.dark:SetAllPoints()
        -- "band": white base so SetGradient fully controls color and alpha.
        row.band = row:CreateTexture(nil, "BACKGROUND")
        row.band:SetColorTexture(1, 1, 1)
        row.band:SetAllPoints()
        -- Quality-colored edge bar for "dark" and "band"; anchored to the solid side in arrangeEnds.
        row.edge = row:CreateTexture(nil, "BORDER")
        row.edge:SetColorTexture(1, 1, 1)
        row.edge:SetWidth(2)
        row.edge:SetAlpha(0.9)
        -- Icon slot: container sized per style; holds either the ItemButton or the bare icon.
        row.slot = CreateFrame("Frame", nil, row)
        -- ItemButton for icons = "game", scaled to the slot. Mouse disabled so the row gets hover.
        row.item = CreateFrame("ItemButton", nil, row.slot)
        row.item:SetSize(BUTTON, BUTTON)
        row.item:SetPoint("CENTER")
        row.item:EnableMouse(false)
        -- Quest-start glow (the action bar's border ring, additive) and the junk coin.
        row.glow = row.slot:CreateTexture(nil, "OVERLAY", nil, 2)
        row.glow:SetTexture(GLOW)
        row.glow:SetBlendMode("ADD")
        row.glow:SetPoint("TOPLEFT", -0.45 * BUTTON / 2, 0.45 * BUTTON / 2)
        row.glow:SetPoint("BOTTOMRIGHT", 0.45 * BUTTON / 2, -0.45 * BUTTON / 2)
        row.glow:Hide()
        row.junk = row.slot:CreateTexture(nil, "OVERLAY", nil, 3)
        local atlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(COIN_ATLAS)
        if atlas then row.junk:SetAtlas(COIN_ATLAS) else row.junk:SetTexture(COIN_FILE) end
        row.junk:SetSize(14, 14)
        row.junk:SetPoint("TOPLEFT", 1, -1)
        row.junk:Hide()
        row.name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        row.name:SetWordWrap(false)
        row.sub = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        row.sub:SetWordWrap(false)
        -- Merge flash: additive overlay tinted in paintBackground, 0 -> FLASH -> 0.
        row.flash = row:CreateTexture(nil, "OVERLAY", nil, 1)
        row.flash:SetColorTexture(1, 1, 1)
        row.flash:SetBlendMode("ADD")
        row.flash:SetAllPoints()
        row.flash:SetAlpha(0)
        row.flashAnim = row.flash:CreateAnimationGroup()
        local up = row.flashAnim:CreateAnimation("Alpha")
        up:SetFromAlpha(0)
        up:SetToAlpha(FLASH)
        up:SetDuration(0.12)
        up:SetOrder(1)
        local down = row.flashAnim:CreateAnimation("Alpha")
        down:SetFromAlpha(FLASH)
        down:SetToAlpha(0)
        down:SetDuration(0.4)
        down:SetOrder(2)
        row.flashAnim:SetToFinalAlpha(true)
        addFadeIn(row)
        addFadeOut(row)
        row:SetScript("OnEnter", onEnter)
        row:SetScript("OnLeave", onLeave)
        row:SetScript("OnMouseUp", onMouseUp)
        return row
    end

    -- Expiry time for a row added/merged at `now`. Adds that arrive within BATCH of each other get
    -- staggered expiries so a burst of loot leaves one row at a time. Mutates batch state: call
    -- exactly once per add or merge.
    local function nextExpiry(now, entry)
        if now - lastAdd > BATCH then batchIndex = 0 end
        batchIndex = batchIndex + 1
        lastAdd = now
        local duration = entry and entry.duration or module.db.duration
        return now + duration + (batchIndex - 1) * STAGGER
    end

    -- Starts the exit animation for expired, unhovered rows. Driven by the frame's OnUpdate at 10 Hz.
    local function tick()
        local now = GetTime()
        for _, row in ipairs(rows) do
            if not row.hover and now >= row.expire and not row.fadeOut:IsPlaying() then
                row.fadeOut:Play()
            end
        end
    end

    -- Pools all rows, or only Edit Mode preview rows.
    local function clear(previewsOnly)
        for i = #rows, 1, -1 do
            if not previewsOnly or rows[i].entry.preview then putAway(rows[i]) end
        end
        stackRows()
    end

    -- Outer frame is what Edit Mode moves and sizes; frame.inner carries the scale.
    local function createFrame()
        frame = CreateFrame("Frame", nil, UIParent)
        frame:SetFrameStrata("MEDIUM")
        frame:SetClampedToScreen(true)
        frame.inner = CreateFrame("Frame", nil, frame)
        frame.inner:SetPoint("CENTER")
        frame:SetScript("OnUpdate", function(self, elapsed)
            self.sinceTick = (self.sinceTick or 0) + elapsed
            if self.sinceTick >= 0.1 then
                self.sinceTick = 0
                tick()
            end
        end)
    end

    -- Public API ------------------------------------------------------------------------------------

    -- Whether a row takes the mouse: for its tooltip, or to be right-clicked away; never in combat,
    -- so the camera can be turned over the feed.
    function feed.Interactive(row)
        if InCombatLockdown() then return false end
        return row.link ~= nil or module.db.dismiss == true
    end

    -- Adds an entry, or merges it into a live row with the same key (count summed, expiry reset,
    -- flash). When the stack is full the oldest row is dropped without animation.
    function feed.Add(entry)
        if not frame then return end
        local now = GetTime()
        for _, row in ipairs(rows) do
            local e = row.entry
            if e.key == entry.key and not e.preview and not row.fadeOut:IsPlaying() then
                if entry.replace then
                    for k, v in pairs(entry) do e[k] = v end
                else
                    e.count = (e.count or 0) + (entry.count or 0)
                end
                if e.onMerge then e.onMerge(e) end
                row.expire = nextExpiry(now, e)
                draw(row)
                row.fadeIn:Play()
                row.flashAnim:Stop()
                row.flashAnim:Play()
                return
            end
        end
        while #rows >= module.db.lines do putAway(rows[1]) end
        local row = table.remove(pool) or createRow()
        row.entry = entry
        row.hover = false
        row.expire = entry.preview and math.huge or nextExpiry(now, entry)
        draw(row)
        rows[#rows + 1] = row
        stackRows()
        row:SetAlpha(0)
        row:Show()
        row.fadeIn:Play()
        frame:Show()
    end

    -- Sizes the frame for `lines` rows and positions it from x/y/scale. Edit Mode's place callback.
    -- With Fade Toward on Automatic, moving the feed across the middle redraws the rows.
    local placedLeft
    function feed.Place()
        local height = module.db.lines * (measures().height + GAP)
        frame:SetSize(WIDTH, height)
        frame.inner:SetSize(WIDTH, height)
        frame.inner:SetScale(module.db.scale / 100)
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", UIParent, "CENTER", module.db.x, module.db.y)
        if placedLeft ~= nil and placedLeft ~= fadesLeft() then
            for _, row in ipairs(rows) do draw(row) end
        end
        placedLeft = fadesLeft()
        stackRows()
    end

    -- Edit Mode preview callback: adds sample rows while editing, removes them on exit.
    function feed.Preview(editing)
        clear(true)
        if not editing then return end
        local have = function(count) return function() return L.LOOTFEED_HAVE:format(count) end end
        local short = function(count) return function() return L.LOOTFEED_HAVE_SHORT:format(count) end end
        -- Real item IDs (epic, common, common) so each icon style shows a quality border; the
        -- fallbacks cover items not yet in the client cache.
        local function example(key, id, fallbackName, fallbackQuality, count, owned)
            local quality = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
            if type(quality) ~= "number" then quality = fallbackQuality end
            feed.Add({ preview = true, kind = "item", key = key, count = count, quality = quality,
                name = C_Item.GetItemNameByID(id) or fallbackName, icon = C_Item.GetItemIconByID(id),
                color = Rows.QualityColor(quality), sub = have(owned), short = short(owned) })
        end
        example("preview1", 2244, "Krol Blade", 4, 1, 1)
        example("preview2", 2589, "Linen Cloth", 1, 4, 17)
        example("preview3", 6948, "Hearthstone", 1, 1, 1)
        feed.Add({ preview = true, kind = "money", key = "preview4", count = 1234,
            name = GetMoneyString(1234, true), icon = Rows.COIN, color = Rows.GOLD, nameColor = Rows.WHITE })
    end

    function feed.Show()
        if not frame then createFrame() end
        frame:Show()
        feed.Place()
        return frame
    end

    function feed.Hide()
        if not frame then return end
        clear()
        frame:Hide()
    end

    -- Re-applies current options to live rows, trimming to `lines`. Called on option changes.
    function feed.Redraw()
        if not frame then return end
        while #rows > module.db.lines do putAway(rows[1]) end
        for _, row in ipairs(rows) do draw(row) end
        feed.Place()
    end

    return feed
end
