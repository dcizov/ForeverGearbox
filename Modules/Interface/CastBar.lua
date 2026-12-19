-- Cast Bar: restyles the player's cast bar (PlayerCastingBarFrame).
--
-- The bar's size is Edit Mode's (Bar Size); this module never scales it, since Edit Mode owns that
-- frame and setting it from here would taint Edit Mode.
--
-- Settings:
--   simplify      hides the name box (TextBorder) and puts the spell name just above the bar,
--                 centered in SystemFont_Shadow_Small: Blizzard's own small cast bar look
--                 (CastingBarMixin:SetLook, Shared/CastingBarFrame.lua, look "UIPARENT")
--   ticks         a marker at each tick of a channelled spell (TICK_SPELLS), drawn with the
--                 cast bar's own stage divider (ui-castingbar-empower-pip)
--   timerOutline  cast timer (CastTimeText) outlined, at its own size (GameFontHighlightLarge)
--   timerInside   cast timer moved inside the bar's right edge, in small type (at most 10)
-- (There was a "as wide as the Cooldown Manager" width option: resizing this Edit Mode frame
-- risks tainting Edit Mode, so it went on 2026-12-17.)
--
-- Hooks the bar's OnShow and SetLook; listens to the player's UNIT_SPELLCAST_CHANNEL_* events.
-- Blizzard's own values are captured before the first change
-- (save) and put back by OnDisable, so turning the module off restores the stock bar without a
-- reload.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasCastBar", L.CASTBAR_DESC, {
    enabled = true,
    simplify = true,
    ticks = true,
    timerOutline = true,
    timerInside = true,
})
if not module then
    return
end

module.title = L.CASTBAR_TITLE
module.category = "interface"

module.options = {
    { key = "simplify", name = L.CASTBAR_SIMPLIFY, description = L.CASTBAR_SIMPLIFY_DESC },
    { key = "ticks", name = L.CASTBAR_TICKS, description = L.CASTBAR_TICKS_DESC },
    { key = "timerOutline", name = L.CASTBAR_TIMER_OUTLINE, description = L.CASTBAR_TIMER_OUTLINE_DESC,
      section = L.CASTBAR_TIMER },
    { key = "timerInside", name = L.CASTBAR_TIMER_INSIDE, description = L.CASTBAR_TIMER_INSIDE_DESC,
      section = L.CASTBAR_TIMER },
}

function module:IsAvailable()
    return PlayerCastingBarFrame ~= nil
end

-- Channelled spells and the seconds between their ticks, keyed by the rank-1 spell ID. The IDs
-- are turned into localized names on first use (tickByName) and matched by name, so every rank
-- and every client language is covered by one entry.
local TICK_SPELLS = {
    [5143] = 1,  -- Arcane Missiles
    [10] = 1,    -- Blizzard
    [15407] = 1, -- Mind Flay
    [689] = 1,   -- Drain Life
    [5138] = 1,  -- Drain Mana
    [1120] = 3,  -- Drain Soul (15 s, a tick every 3 s)
    [755] = 1,   -- Health Funnel
    [1949] = 1,  -- Hellfire
    [16914] = 1, -- Hurricane
    [1510] = 1,  -- Volley
    [5740] = 2,  -- Rain of Fire
    [740] = 2,   -- Tranquility
    [12051] = 2, -- Evocation
    [746] = 1,   -- First Aid (every bandage channels this name)
}
local tickByName

local bar = PlayerCastingBarFrame
-- Blizzard's values from before our first change. The SetLook hook in OnEnable refreshes it when
-- Edit Mode changes the bar, so restore() puts back the current stock look.
local saved
local markers = {} -- tick textures, created on demand and reused
local INSIDE_SIZE = 10 -- the timer's largest size inside the bar

-- Snapshot and replay of a region's anchors, used to restore Blizzard's layout.
local function points(region)
    local list = {}
    for i = 1, region:GetNumPoints() do list[i] = { region:GetPoint(i) } end
    return list
end

local function setPoints(region, list)
    region:ClearAllPoints()
    for _, p in ipairs(list) do region:SetPoint(unpack(p)) end
end

-- `font` is a packed GetFont() result; skipped when the region had no font file yet.
local function setFont(region, font)
    if font[1] then region:SetFont(font[1], font[2], font[3] or "") end
end

local function saveText()
    if bar.Text then
        saved.text = { font = { bar.Text:GetFont() }, points = points(bar.Text), justify = bar.Text:GetJustifyH() }
    end
end

-- Captures the stock look once; later calls do nothing, so our own changes are never saved.
local function save()
    if saved or not bar then return end
    saved = {}
    saveText()
    if bar.TextBorder then saved.borderAlpha = bar.TextBorder:GetAlpha() end
    if bar.CastTimeText then
        saved.timer = { font = { bar.CastTimeText:GetFont() }, points = points(bar.CastTimeText) }
    end
end

-- The tick marker is the divider the cast bar itself draws between empowered stages
-- (CastingBarFrameStagePipTemplate's BasePip, Blizzard_UIPanels_Game/Mainline/CastingBarFrame.xml).
-- A plain white line stands in on a client without that atlas.
local PIP = "ui-castingbar-empower-pip"
local function hasPip()
    return C_Texture ~= nil and C_Texture.GetAtlasInfo ~= nil and C_Texture.GetAtlasInfo(PIP) ~= nil
end

local function hideTicks()
    for _, marker in ipairs(markers) do marker:Hide() end
end

-- Places one marker per tick of the player's current channel. UnitChannelInfo can return secret
-- values; the Kit.Is* checks skip drawing rather than do arithmetic on them.
local function showTicks()
    hideTicks()
    if not (module.enabled and module.db.ticks) then return end
    local name, _, _, startMS, endMS = UnitChannelInfo("player")
    if not (Kit.IsText(name) and Kit.IsNumber(startMS) and Kit.IsNumber(endMS)) then return end
    if not tickByName then
        tickByName = {}
        for id, every in pairs(TICK_SPELLS) do
            local spell = C_Spell.GetSpellName(id)
            if spell then tickByName[spell] = every end
        end
    end
    local every, duration = tickByName[name], (endMS - startMS) / 1000
    local width, height = bar:GetSize()
    if not every or duration <= 0 or width <= 0 then return end
    local n = 0
    for elapsed = every, duration - 0.05, every do
        n = n + 1
        local marker = markers[n]
        if not marker then
            marker = bar:CreateTexture(nil, "OVERLAY", nil, 7)
            if hasPip() then
                marker:SetAtlas(PIP, true) -- at its atlas size, as CastingBarFrameStagePipTemplate
                marker.native = true
            else
                marker:SetColorTexture(1, 1, 1, 0.9)
            end
            markers[n] = marker
        end
        if not marker.native then
            -- Whole screen pixels, so every marker draws equally sharp.
            local scale = bar:GetEffectiveScale()
            local pixel = scale > 0 and 1 / scale or 1
            marker:SetSize(math.max(pixel, math.floor(2 * scale + 0.5) * pixel),
                math.max(pixel, math.floor(height * 0.82 * scale + 0.5) * pixel))
        end
        marker:ClearAllPoints()
        -- A channel bar drains from right to left, so the tick at `elapsed` seconds sits that
        -- fraction of the width in from the right edge.
        marker:SetPoint("CENTER", bar, "LEFT", width * (1 - elapsed / duration), 0)
        marker:Show()
    end
end

-- Applies the module's look. Called again after anything of Blizzard's that redraws the bar
-- (OnShow, SetLook) and after combat.
local function applyLook()
    if not (module.enabled and bar) then return end
    save()
    local db = module.db
    if bar.Text then
        if db.simplify then
            bar.Text:ClearAllPoints()
            bar.Text:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 3)
            bar.Text:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 3)
            bar.Text:SetJustifyH("CENTER")
            bar.Text:SetFontObject("SystemFont_Shadow_Small")
        elseif saved.text then
            setFont(bar.Text, saved.text.font)
            setPoints(bar.Text, saved.text.points)
            bar.Text:SetJustifyH(saved.text.justify)
        end
    end
    if bar.TextBorder then bar.TextBorder:SetAlpha(db.simplify and 0 or (saved.borderAlpha or 1)) end
    local timer = bar.CastTimeText
    if timer and saved.timer then
        local font = saved.timer.font
        -- Inside the bar, at most INSIDE_SIZE (the name's small type): the stock large font is taller
        -- than the 11 px bar and spilled over its edges.
        local size = db.timerInside and font[2] and math.min(font[2], INSIDE_SIZE) or font[2]
        if font[1] and (db.timerOutline or size ~= font[2]) then
            timer:SetFont(font[1], size, db.timerOutline and "OUTLINE" or (font[3] or ""))
        else
            setFont(timer, font)
        end
        if db.timerInside then
            timer:ClearAllPoints()
            timer:SetPoint("RIGHT", bar.Border or bar, "RIGHT", -4, 0)
        else
            setPoints(timer, saved.timer.points)
        end
    end
end

-- Puts back everything save() captured.
local function restore()
    hideTicks()
    if not saved then return end
    if bar.Text and saved.text then
        setFont(bar.Text, saved.text.font)
        setPoints(bar.Text, saved.text.points)
        bar.Text:SetJustifyH(saved.text.justify)
    end
    if bar.TextBorder then bar.TextBorder:SetAlpha(saved.borderAlpha or 1) end
    if bar.CastTimeText and saved.timer then
        setFont(bar.CastTimeText, saved.timer.font)
        setPoints(bar.CastTimeText, saved.timer.points)
    end
end

module.OnEnable = function(self)
    self:HookScript(bar, "OnShow", function() applyLook(); showTicks() end)
    -- SetLook (Edit Mode's "Lock to Player Frame") moves the name and changes its font. Re-capture
    -- that as the stock look, so Simplify off or module off restores the current Blizzard layout.
    self:Hook(bar, "SetLook", function()
        if saved then saveText() end
        applyLook()
    end)
    self:OnUnit("UNIT_SPELLCAST_CHANNEL_START", { "player" }, showTicks)
    self:OnUnit("UNIT_SPELLCAST_CHANNEL_UPDATE", { "player" }, showTicks)
    self:OnUnit("UNIT_SPELLCAST_CHANNEL_STOP", { "player" }, hideTicks)
    applyLook()
end

module.OnDisable = restore

module.OnOptionChanged = function()
    if module.enabled then
        applyLook()
        showTicks()
    end
end
