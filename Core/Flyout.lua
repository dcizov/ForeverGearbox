-- Shared flyouts: one line of action-bar-sized buttons (45 px) on the frame art of the game's own
-- action bars (Blizzard_ActionBar/Mainline/MainActionBar.xml, forever branch): MainActionBar's
-- BorderArt ("UI-HUD-ActionBar-Frame", a nine-slice atlas, reaching 6 px left and above the buttons,
-- 4 px right and 5 px below) with the bar's dividers between buttons (MainActionBarMixin:
-- UpdateDividers: the "ui-hud-actionbar-frame-divider" three-slices, 12 px thick, centred on the
-- 2 px gap). Opening UP, DOWN, LEFT or RIGHT from where it starts. Used by Drawer Macros, Pet Food
-- and the Trinkets menu.
-- History (2026-12-18): first a grid on a tooltip box, then the spell flyout's strip
-- (UI-HUD-ActionBar-IconFrame-Flyout*), whose Forever art draws a border on one side only and so
-- looked cut off; small 30 px buttons were too small.
--
-- Forever draws some action bar atlases from its own "-c60" variants; an atlas missing under its
-- plain name is looked up with that suffix. Without the art the buttons stand bare.
--
-- Secure buttons can only be created, shown, hidden or re-attributed out of combat; callers must
-- check InCombatLockdown() before building or opening a flyout.
--
--   Flyout.Strip(parent)               the frame art, covering `parent`, under its buttons
--   Flyout.SetDirection(strip, dir, size) which way it runs: "UP", "DOWN", "LEFT", "RIGHT"
--   Flyout.SetCount(strip, n)          the dividers for n buttons
--   Flyout.LineSize(n, dir, size)      width, height of a flyout of n buttons
--   Flyout.LinePoint(i, dir, size)     point, x, y of button i (from 1) inside it
--   Flyout.Button(parent, size)        a secure action button (size Flyout.SMALL or Flyout.BUTTON)
--   Flyout.SetUsable(button, usable)   the unusable shading
--   Flyout.DirectionFor(opener)       which way a flyout opens, by where the opener sits
--   Flyout.Attach(flyout, opener, dir) places it on that side of the opener
--   Flyout.MarkOpener(button, dir, open) the open border on the button a flyout opens from
--   Flyout.Border(parent, target)      the open border around a frame that is not ours
local _, ns = ...

local Flyout = {}
ns.Flyout = Flyout

Flyout.BUTTON = 45          -- ActionButtonTemplate
Flyout.SMALL = 30           -- SmallActionButtonTemplate
Flyout.GAP = 2              -- the action bars' default Icon Padding
-- Room around the buttons for the frame art: MainActionBar's BorderArt anchors.
Flyout.LEFT, Flyout.RIGHT, Flyout.TOP, Flyout.BOTTOM = 6, 4, 6, 5
Flyout.ACROSS = Flyout.LEFT + Flyout.RIGHT -- kept for callers: width beyond the buttons, vertically
Flyout.OFFSET = 1           -- between a flyout and the button it opens from
Flyout.TEMPLATE = "ActionButtonTemplate, SecureActionButtonTemplate"
Flyout.SMALL_TEMPLATE = "SmallActionButtonTemplate, SecureActionButtonTemplate"

local FRAME = "UI-HUD-ActionBar-Frame"
local DIVIDER = "UI-HUD-ActionBar-Frame-Divider-ThreeSlice-" -- Edge/Center pieces, as NineSliceLayouts

-- The atlas name this client has: the plain one, else Forever's "-c60" variant; nil without either.
local function atlasName(name)
    if not (C_Texture and C_Texture.GetAtlasInfo) then return nil end
    if C_Texture.GetAtlasInfo(name) then return name end
    if C_Texture.GetAtlasInfo(name .. "-c60") then return name .. "-c60" end
end

local function hasAtlas(name)
    return atlasName(name) ~= nil
end

local function rotate(texture, degrees)
    if SetClampedTextureRotation then
        SetClampedTextureRotation(texture, degrees)
    elseif texture.SetRotation then
        texture:SetRotation(math.rad(degrees))
    end
end

function Flyout.Strip(parent)
    local strip = CreateFrame("Frame", nil, parent)
    strip:SetAllPoints()
    strip:SetFrameLevel(parent:GetFrameLevel())
    strip.direction, strip.size, strip.dividers = "UP", Flyout.BUTTON, {}
    local atlas = atlasName(FRAME)
    strip.art = strip:CreateTexture(nil, "BACKGROUND", nil, -3)
    strip.art:SetAllPoints()
    if atlas then strip.art:SetAtlas(atlas) end
    strip:SetShown(atlas ~= nil)
    return strip
end

function Flyout.SetDirection(strip, direction, size)
    strip.direction, strip.size = direction or "UP", size or Flyout.BUTTON
end

-- A divider: three textures, the edges at either end and the tiled centre between.
local function divider(strip, k)
    local d = strip.dividers[k]
    if d then return d end
    d = {}
    for _, key in ipairs({ "a", "b", "c" }) do d[key] = strip:CreateTexture(nil, "BORDER") end
    strip.dividers[k] = d
    return d
end

-- Places a divider in each gap of an n-button flyout, under the buttons, as the action bars do.
function Flyout.SetCount(strip, count)
    local dir, size = strip.direction, strip.size
    local across = dir == "UP" or dir == "DOWN" -- dividers lie across a column
    local pieces = across and { "EdgeLeft", "EdgeRight", "Center" } or { "EdgeTop", "EdgeBottom", "Center" }
    local names = {}
    for i, piece in ipairs(pieces) do
        local name = (piece == "Center" and (across and "_" or "!") or "") .. DIVIDER .. piece
        names[i] = atlasName(name)
    end
    local usable = names[1] and names[2] and names[3]
    for k = 1, math.max(count - 1, #strip.dividers) do
        local d = (k < count and usable) and divider(strip, k) or strip.dividers[k]
        if d then
            local show = k < count and usable
            for _, t in pairs(d) do t:SetShown(show and true or false); t:ClearAllPoints() end
            if show then
                -- The gap's centre, from the start of the line, and the buttons' span across it.
                local point, x, y = Flyout.LinePoint(k, dir, size)
                local along = (dir == "UP" or dir == "DOWN") and math.abs(y) or math.abs(x)
                local centre = along + size + Flyout.GAP / 2
                local a, b, c = d.a, d.b, d.c
                a:SetAtlas(names[1], true); b:SetAtlas(names[2], true); c:SetAtlas(names[3])
                if across then
                    -- A row across the column: left edge, centre, right edge (12 px, the atlases' size).
                    local y0 = (dir == "UP" and 1 or -1) * centre
                    local from = dir == "UP" and "BOTTOMLEFT" or "TOPLEFT"
                    a:SetPoint("LEFT", strip, from, Flyout.LEFT, y0)
                    b:SetPoint("RIGHT", strip, from, Flyout.LEFT + size, y0)
                    c:SetPoint("TOPLEFT", a, "TOPRIGHT"); c:SetPoint("BOTTOMRIGHT", b, "BOTTOMLEFT")
                    c:SetHorizTile(true)
                else
                    -- A column across the row: top edge, centre, bottom edge.
                    local x0 = (dir == "RIGHT" and 1 or -1) * centre
                    local from = dir == "RIGHT" and "TOPLEFT" or "TOPRIGHT"
                    a:SetPoint("TOP", strip, from, x0, -Flyout.TOP)
                    b:SetPoint("BOTTOM", strip, from, x0, -Flyout.TOP - size)
                    c:SetPoint("TOPLEFT", a, "BOTTOMLEFT"); c:SetPoint("BOTTOMRIGHT", b, "TOPRIGHT")
                    c:SetVertTile(true)
                end
            end
        end
    end
end

-- The button a flyout opens from shows, while it is open, the dark border action buttons get then
-- (FlyoutBorderShadow, 4 px outside the button; ActionButtonTemplate has it as BorderShadow). No
-- flyout arrow: ours open on a right-click or at the cursor, and an arrow reads as "click here"
-- (tried 2026-12-18, dropped the same day).
function Flyout.MarkOpener(button, direction, open)
    local shadow, arrow = button.BorderShadow, button.Arrow
    if type(shadow) == "table" then shadow:SetShown(open and true or false) end
    if type(arrow) == "table" then arrow:Hide() end
end

-- The open border around a frame that is not ours (a child of `parent`, which is ours): shown and
-- hidden with `parent`.
function Flyout.Border(parent, target)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetPoint("TOPLEFT", target, "TOPLEFT", -4, 4)
    frame:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 4, -4)
    if hasAtlas("UI-HUD-ActionBar-IconFrame-FlyoutBorderShadow") then
        local texture = frame:CreateTexture(nil, "ARTWORK")
        texture:SetAtlas("UI-HUD-ActionBar-IconFrame-FlyoutBorderShadow")
        texture:SetAllPoints()
    end
    return frame
end

function Flyout.LineSize(count, direction, size)
    size = size or Flyout.BUTTON
    count = math.max(count, 1)
    local span = count * size + (count - 1) * Flyout.GAP
    if direction == "LEFT" or direction == "RIGHT" then
        return Flyout.LEFT + span + Flyout.RIGHT, Flyout.TOP + size + Flyout.BOTTOM
    end
    return Flyout.LEFT + size + Flyout.RIGHT, Flyout.TOP + span + Flyout.BOTTOM
end

-- Which way a flyout opens from `opener`, by where the opener sits on screen: up from the bottom
-- third (as the action bars' flyouts open), down from the top third, and in between sideways
-- toward the middle of the screen, so it never covers the frame the opener belongs to (the pet's
-- happiness icon sits at the side of the pet and player frames).
function Flyout.DirectionFor(opener)
    local x, y
    if opener and opener.GetCenter then x, y = opener:GetCenter() end
    local width, height = UIParent:GetWidth(), UIParent:GetHeight()
    if not (x and y and width and height and width > 0 and height > 0) then return "UP" end
    local scale = (opener.GetEffectiveScale and opener:GetEffectiveScale() or 1)
        / (UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1)
    x, y = x * scale, y * scale
    if y < height / 3 then return "UP" end
    if y > height * 2 / 3 then return "DOWN" end
    return x < width / 2 and "RIGHT" or "LEFT"
end

local ATTACH = { UP = { "BOTTOM", "TOP", 0, 1 }, DOWN = { "TOP", "BOTTOM", 0, -1 },
    RIGHT = { "LEFT", "RIGHT", 1, 0 }, LEFT = { "RIGHT", "LEFT", -1, 0 } }

-- Places `flyout` against `opener` on its `direction` side, Flyout.OFFSET away, centred.
function Flyout.Attach(flyout, opener, direction)
    local a = ATTACH[direction] or ATTACH.UP
    flyout:ClearAllPoints()
    flyout:SetPoint(a[1], opener, a[2], a[3] * Flyout.OFFSET, a[4] * Flyout.OFFSET)
end

-- From the end the flyout starts at: x, y of the button's outer corner inside the frame art.
function Flyout.LinePoint(i, direction, size)
    local along = (i - 1) * ((size or Flyout.BUTTON) + Flyout.GAP)
    if direction == "RIGHT" then return "TOPLEFT", Flyout.LEFT + along, -Flyout.TOP end
    if direction == "LEFT" then return "TOPRIGHT", -(Flyout.RIGHT + along), -Flyout.TOP end
    if direction == "DOWN" then return "TOPLEFT", Flyout.LEFT, -(Flyout.TOP + along) end
    return "BOTTOMLEFT", Flyout.LEFT, Flyout.BOTTOM + along -- UP
end

-- A secure action button styled like an action bar slot. Out of combat only, like any secure frame.
-- The caller sets its "type" attribute and the matching action attributes.
function Flyout.Button(parent, size)
    local small = size == Flyout.SMALL
    local button = CreateFrame("CheckButton", nil, parent, small and Flyout.SMALL_TEMPLATE or Flyout.TEMPLATE)
    button:SetSize(small and Flyout.SMALL or Flyout.BUTTON, small and Flyout.SMALL or Flyout.BUTTON)
    button:SetFrameLevel(parent:GetFrameLevel() + 2)
    -- Act on mouse release regardless of the "cast on key down" CVar. SecureActionButton_OnClick
    -- acts on the press while that CVar is on (the default), and only Blizzard's own buttons can
    -- flag a click as coming from the mouse; a button registered for "AnyUp" only must therefore
    -- set useOnKeyDown = false, or clicks do nothing. Release rather than press because callers
    -- hide the flyout in PostClick, which on the press would happen before the action fires.
    button:RegisterForClicks("AnyUp")
    button:SetAttribute("useOnKeyDown", false)
    -- A CheckButton stays checked after a click; an action button doesn't.
    button:SetScript("PostClick", function(self) self:SetChecked(false) end)
    return button
end

-- Darkens the icon for an unusable action, matching ActionButton's usable/unusable shading.
function Flyout.SetUsable(button, usable)
    local shade = usable and 1 or 0.4
    button.icon:SetVertexColor(shade, shade, shade)
end
