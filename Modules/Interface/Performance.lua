-- FPS and Latency: an always-available box showing framerate and latency, e.g. "60 fps   42 ms",
-- each number green, yellow or red against the warning thresholds. Unlike Blizzard's framerate
-- text (Ctrl+R), it shows from login and includes latency.
--
-- Style: TooltipBackdropTemplate box, centered white text with PAD pixels around it, an inner child
-- carrying the scale so the box's anchor stays put in Edit Mode, clamped to screen, tooltip above.
-- With `background` off the text is outlined so it reads on any backdrop.
--
-- No tooltip: the Game Menu micro button's own (MainMenuBarPerformanceBarFrame_OnEnter,
-- Blizzard_PerformanceBar) already lists both latencies, framerate, bandwidth and the addons using
-- the most memory; this adds only what the game lacks, the numbers always on screen. (Click to free
-- memory went on 2026-12-17: the game manages its own garbage.)
--
-- Settings are documented on the defaults below. Events: PLAYER_REGEN_DISABLED/ENABLED (for
-- `show` = "combat"/"noCombat"). Updates run on a Kit.Timer every `every` seconds.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasPerformance", L.PERF_DESC, {
    enabled = true,
    fps = true,
    latency = "world",   -- "world", "home", "both" or "off"
    show = "always",     -- "always", "combat", "noCombat" or "bad" (only while a number is yellow or red)
    fpsWarn = 40,        -- yellow below this, red below half of it
    msWarn = 150,        -- yellow above this, red above twice it
    every = 1,           -- seconds between updates
    units = true,        -- "fps" and "ms" after the numbers
    colors = true,       -- threshold colors; plain white when off
    vertical = false,    -- the numbers in a column instead of a row
    mouseover = false,   -- transparent until the mouse is over it
    background = false,  -- the tooltip box behind the text (off: plain text, as the game's Ctrl+R framerate)
    x = 0,               -- x, y, scale: Edit Mode position and size
    y = 360,
    scale = 120,
})
if not module then
    return
end

module.title = L.PERF_TITLE
module.category = "interface"

module.options = {
    { key = "fps", name = L.PERF_FPS, description = L.PERF_FPS_DESC },
    { key = "latency", name = L.PERF_LATENCY, description = L.PERF_LATENCY_DESC,
      choices = { { "world", L.PERF_WORLD }, { "home", L.PERF_HOME }, { "both", L.PERF_BOTH },
                  { "off", L.PERF_OFF } } },
    { key = "show", name = L.PERF_SHOW, description = L.PERF_SHOW_DESC,
      choices = { { "always", L.PERF_SHOW_ALWAYS }, { "combat", L.PERF_SHOW_COMBAT },
                  { "noCombat", L.PERF_SHOW_NOCOMBAT }, { "bad", L.PERF_SHOW_BAD } } },
    { key = "mouseover", name = L.PERF_MOUSEOVER, description = L.PERF_MOUSEOVER_DESC },
    { key = "fpsWarn", advanced = true, name = L.PERF_FPS_WARN, description = L.PERF_FPS_WARN_DESC, min = 10, max = 120, step = 5 },
    { key = "msWarn", advanced = true, name = L.PERF_MS_WARN, description = L.PERF_MS_WARN_DESC, min = 50, max = 500, step = 25 },
    { key = "every", advanced = true, name = L.PERF_EVERY, description = L.PERF_EVERY_DESC, min = 0.5, max = 5, step = 0.5 },
    { key = "units", advanced = true, name = L.PERF_UNITS, description = L.PERF_UNITS_DESC },
    { key = "colors", advanced = true, name = L.PERF_COLORS, description = L.PERF_COLORS_DESC },
    { key = "vertical", editMode = true, advanced = true, name = L.PERF_VERTICAL, description = L.PERF_VERTICAL_DESC },
    { key = "background", advanced = true, name = L.PERF_BACKGROUND, description = L.PERF_BACKGROUND_DESC },
}

function module:IsAvailable()
    return GetFramerate ~= nil and GetNetStats ~= nil
end

local GRAY = "ff999999" -- units and separators
local PAD = 10      -- pixels between the text and the box's edge

local frame
local ticker = Kit.Timer(module)
local editing = false -- Edit Mode is open: always shown, never faded
-- Tracked from PLAYER_REGEN_DISABLED/ENABLED, because InCombatLockdown() is still false while
-- PLAYER_REGEN_DISABLED is being handled.
local fighting = false

-- Formats a number in green, yellow or red (plain with `colors` off) and returns its severity:
-- 0 fine, 1 warn, 2 bad. `low` true means lower is worse (framerate).
local function colored(value, warn, bad, low)
    local level
    if low then
        level = value < bad and 2 or value < warn and 1 or 0
    else
        level = value > bad and 2 or value > warn and 1 or 0
    end
    local text = tostring(math.floor(value + 0.5))
    if not module.db.colors then return text, level end
    local color = level == 2 and RED_FONT_COLOR or level == 1 and YELLOW_FONT_COLOR or GREEN_FONT_COLOR
    return color:WrapTextInColorCode(text), level
end

local function gray(text)
    return "|c" .. GRAY .. text .. "|r"
end

local function withUnit(number, unit)
    if module.db.units then return number .. " " .. gray(unit) end
    return number
end

-- The latency part per the `latency` setting, and its severity. Home is the realm-server
-- connection (chat, auction house); world is the world-server connection (combat, movement).
local function latencyText(home, world)
    local which, warn = module.db.latency, module.db.msWarn
    if which == "off" then return nil, 0 end
    if which == "both" then
        local h, hl = colored(home, warn, warn * 2)
        local w, wl = colored(world, warn, warn * 2)
        return withUnit(h .. gray("/") .. w, L.PERF_MS), math.max(hl, wl)
    end
    local text, level = colored(which == "home" and home or world, warn, warn * 2)
    return withUnit(text, L.PERF_MS), level
end

-- The full display text and the worst severity in it; nil text when both parts are turned off.
local function line()
    local parts, worst = {}, 0
    if module.db.fps then
        local text, level = colored(GetFramerate() or 0, module.db.fpsWarn, module.db.fpsWarn / 2, true)
        parts[#parts + 1] = withUnit(text, L.PERF_FPS_UNIT)
        worst = level
    end
    local _, _, home, world = GetNetStats()
    local latency, level = latencyText(home or 0, world or 0)
    if latency then
        parts[#parts + 1] = latency
        worst = math.max(worst, level)
    end
    if #parts == 0 then return nil, 0 end
    if module.db.vertical then return table.concat(parts, "\n"), worst end
    return table.concat(parts, module.db.units and "   " or gray(" | ")), worst
end

-- Whether the `show` setting wants the box visible right now.
local function wanted(worst)
    if editing then return true end
    local show = module.db.show
    if show == "combat" then return fighting end
    if show == "noCombat" then return not fighting end
    if show == "bad" then return worst > 0 end
    return true
end

-- Sizes the box to the scaled text plus PAD. The box itself stays at
-- scale 1 so its Edit Mode anchor doesn't move when the scale changes.
local function fit()
    local scale = module.db.scale / 100
    frame.inner:SetScale(scale)
    frame:SetSize(math.max(frame.text:GetStringWidth() or 0, 24) * scale + PAD * 2,
        math.max(frame.text:GetStringHeight() or 0, 12) * scale + PAD * 2)
end

-- Whether the client is using the gamepad interface style (no cursor to hover with).
local function gamepad()
    local C, types = C_InputInterfaceStyle, Enum and Enum.InputDeviceInterfaceType
    return C and C.GetCurrentStyle and types and types.Gamepad and C.GetCurrentStyle() == types.Gamepad or false
end

-- Show on Mouseover: alpha 0 rather than Hide(), so the frame still receives OnEnter where it
-- sits. Always fully visible in Edit Mode (it must be seen to be moved) and with the gamepad
-- interface (there is no mouse to hover with).
local function fade()
    if not frame then return end
    local hide = module.db.mouseover and not editing and not frame:IsMouseOver() and not gamepad()
    frame:SetAlpha(hide and 0 or 1)
end

local function update()
    local text, worst = line()
    frame.text:SetText(text or "")
    fit()
    frame:SetShown(text ~= nil and wanted(worst))
end

-- Self-rescheduling update loop; restarting it (OnOptionChanged) picks up a new `every`.
local function tick()
    update()
    ticker:Start(module.db.every, tick)
end

-- Shows or hides the box art (the template's NineSlice, or the fallback's own textures) per
-- `background`, and switches to the outlined font when the art is hidden.
local function backdrop()
    local on = module.db.background
    for _, part in ipairs(frame.art) do part:SetShown(on) end
    frame.text:SetFontObject(on and "GameFontHighlight" or "GameFontHighlightOutline")
end

-- Edit Mode apply callback. Edit Mode's reset changes the position and its scale slider changes
-- the size, so this always re-applies both.
local function place()
    backdrop()
    fit()
    Kit.EditMode.Place(frame, module.db.x, module.db.y)
end

-- The mouse only brings the numbers back (Show on Mouseover).
local function onLeave() fade() end
local function onEnter() fade() end

local function create()
    -- Blizzard's tooltip box. pcall because a client without the template errors in CreateFrame;
    -- there the text goes without a box.
    local ok, box = pcall(CreateFrame, "Button", nil, UIParent, "TooltipBackdropTemplate")
    if not (ok and box) then box = CreateFrame("Button", nil, UIParent) end
    frame = box
    -- Every region created so far belongs to the box, so this list is what `background` toggles.
    -- The text is created later, in a child frame, and is never in it.
    frame.art = { frame:GetRegions() }
    if type(frame.NineSlice) == "table" then frame.art[#frame.art + 1] = frame.NineSlice end
    frame:SetSize(130, 30)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    -- The text sits in a child that carries the scale, so the box's anchor stays put in Edit Mode.
    frame.inner = CreateFrame("Frame", nil, frame)
    frame.inner:SetSize(1, 1)
    frame.inner:SetPoint("CENTER")
    frame.text = frame.inner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.text:SetPoint("CENTER")
    frame.text:SetJustifyH("CENTER")
    frame:EnableMouse(true)
    frame:SetScript("OnEnter", onEnter)
    frame:SetScript("OnLeave", onLeave)
end

-- Edit Mode change callback: show and un-fade while Edit Mode is open.
local function onEditMode(active)
    editing = active and true or false
    update()
    fade()
end

module.OnEnable = function(self)
    if not frame then create() end
    update()
    place()
    fade()
    tick()
    fighting = InCombatLockdown() and true or false
    self:On("PLAYER_REGEN_DISABLED", function() fighting = true; update() end)
    self:On("PLAYER_REGEN_ENABLED", function() fighting = false; update() end)
    Kit.EditMode.Register(self, frame, L.PERF_TITLE, place, onEditMode)
end

module.OnDisable = function()
    ticker:Cancel()
    if frame then frame:Hide() end
end

module.OnOptionChanged = function()
    if module.enabled and frame then
        tick()
        place()
        fade()
    end
end
