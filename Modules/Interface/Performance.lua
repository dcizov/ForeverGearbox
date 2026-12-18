-- FPS and Latency: an always-available box showing framerate and latency, e.g. "60 fps   42 ms",
-- each number green, yellow or red against the warning thresholds. Unlike Blizzard's framerate
-- text (Ctrl+R), it shows from login and includes latency.
--
-- Style: TooltipBackdropTemplate box, centered white text with PAD pixels around it, an inner child
-- carrying the scale so the box's anchor stays put in Edit Mode, clamped to screen, tooltip above.
-- With `background` off the text is outlined so it reads on any backdrop.
--
-- Tooltip: both latencies, bandwidth, and the addons using the most memory. Memory is read only
-- while the tooltip opens (UpdateAddOnMemoryUsage is expensive) and never in combat. (Click to free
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
    background = true,   -- the tooltip box behind the text
    mouse = true,        -- tooltip on hover
    x = 0,               -- x, y, scale: Edit Mode position and size
    y = 360,
    scale = 120,
})
if not module then
    return
end

module.title = ns.Title(L.PERF_TITLE)
module.category = "interface"

module.options = {
    { key = "fps", editMode = true, name = L.PERF_FPS, description = L.PERF_FPS_DESC },
    { key = "latency", editMode = true, name = L.PERF_LATENCY, description = L.PERF_LATENCY_DESC,
      choices = { { "world", L.PERF_WORLD }, { "home", L.PERF_HOME }, { "both", L.PERF_BOTH },
                  { "off", L.PERF_OFF } } },
    { key = "show", name = L.PERF_SHOW, description = L.PERF_SHOW_DESC,
      choices = { { "always", L.PERF_SHOW_ALWAYS }, { "combat", L.PERF_SHOW_COMBAT },
                  { "noCombat", L.PERF_SHOW_NOCOMBAT }, { "bad", L.PERF_SHOW_BAD } } },
    { key = "mouseover", editMode = true, name = L.PERF_MOUSEOVER, description = L.PERF_MOUSEOVER_DESC },
    { key = "fpsWarn", advanced = true, name = L.PERF_FPS_WARN, description = L.PERF_FPS_WARN_DESC, min = 10, max = 120, step = 5 },
    { key = "msWarn", advanced = true, name = L.PERF_MS_WARN, description = L.PERF_MS_WARN_DESC, min = 50, max = 500, step = 25 },
    { key = "every", advanced = true, name = L.PERF_EVERY, description = L.PERF_EVERY_DESC, min = 0.5, max = 5, step = 0.5 },
    { key = "units", advanced = true, name = L.PERF_UNITS, description = L.PERF_UNITS_DESC },
    { key = "colors", advanced = true, name = L.PERF_COLORS, description = L.PERF_COLORS_DESC },
    { key = "vertical", editMode = true, advanced = true, name = L.PERF_VERTICAL, description = L.PERF_VERTICAL_DESC },
    { key = "background", editMode = true, advanced = true, name = L.PERF_BACKGROUND, description = L.PERF_BACKGROUND_DESC },
    { key = "mouse", name = L.PERF_MOUSE, description = L.PERF_MOUSE_DESC },
}

function module:IsAvailable()
    return GetFramerate ~= nil and GetNetStats ~= nil
end

local TOP = 8       -- addons listed in the tooltip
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

-- Loaded addons by memory use in KB, largest first, plus the total. nil in combat (the update
-- call can stall a frame) or when the memory API is missing.
local function memory()
    if InCombatLockdown() or not (UpdateAddOnMemoryUsage and GetAddOnMemoryUsage) then return nil end
    local count = C_AddOns and C_AddOns.GetNumAddOns and C_AddOns.GetNumAddOns() or 0
    UpdateAddOnMemoryUsage()
    local list, total = {}, 0
    for i = 1, count do
        if C_AddOns.IsAddOnLoaded(i) then
            local kb = GetAddOnMemoryUsage(i) or 0
            local name, title = C_AddOns.GetAddOnInfo(i)
            list[#list + 1] = { title or name, kb }
            total = total + kb
        end
    end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    return list, total
end

local function size(kb)
    if kb >= 1024 then return string.format("%.1f MB", kb / 1024) end
    return string.format("%d KB", math.floor(kb + 0.5))
end

local function showTooltip(self)
    local down, up, home, world = GetNetStats()
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(L.PERF_TITLE)
    GameTooltip:AddDoubleLine(L.PERF_FRAMERATE, string.format("%.1f", GetFramerate() or 0), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.PERF_HOME_LONG, (home or 0) .. " " .. L.PERF_MS, 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.PERF_WORLD_LONG, (world or 0) .. " " .. L.PERF_MS, 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.PERF_BANDWIDTH,
        string.format("%.1f / %.1f KB/s", down or 0, up or 0), 1, 0.82, 0, 1, 1, 1)
    local list, total = memory()
    GameTooltip:AddLine(" ")
    if list then
        GameTooltip:AddDoubleLine(L.PERF_MEMORY, size(total), 1, 0.82, 0, 1, 1, 1)
        for i = 1, math.min(TOP, #list) do
            GameTooltip:AddDoubleLine(list[i][1], size(list[i][2]), 1, 1, 1, 0.8, 0.8, 0.8)
        end
    else
        GameTooltip:AddLine(L.PERF_MEMORY_COMBAT, 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

local function onLeave()
    GameTooltip_Hide()
    fade()
end

local function onEnter(self)
    fade()
    if module.db.mouse then showTooltip(self) end
end

local function create()
    -- Blizzard's tooltip box. pcall because a client without the
    -- template errors in CreateFrame; the fallback draws a similar box (ns.Flyout.Box).
    local ok, box = pcall(CreateFrame, "Button", nil, UIParent, "TooltipBackdropTemplate")
    if not (ok and box) then
        box = CreateFrame("Button", nil, UIParent)
        ns.Flyout.Box(box)
    end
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
