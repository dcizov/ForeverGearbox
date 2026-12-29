-- Threat Plates (module ExtrasThreatPlates). Blizzard's enemy nameplates stay as they are; only the health bar
-- of a hostile NPC is recolored for the player's threat on it.
--
-- Role: "auto" counts the player as a tank in Defensive Stance (form 18), Bear or Dire Bear Form
-- (5, 8) or with Righteous Fury (25780) up; "tank" and "dps" force it. Colors per state:
--   tank: secure (has aggro, status 3), insecure (has aggro, low: 2), pulling (about to take it:
--         1), offtank (another group tank has it), noaggro (someone else has it);
--   dps:  aggro (status 2 or 3), high (status 1), noaggro.
-- A mob tapped by someone outside the group keeps Blizzard's gray (or the `tapped` color when it
-- was changed). A mob not on the player's list that nobody in the group is tanking is left alone.
--
-- Hidden threat: when UnitThreatSituation returns a secret value the module can't read it, but a
-- StatusBar can show it. Each plate then gets four bars over its health fill, one per threat
-- level, each filling only when the hidden value reaches its level (min level - 0.5, max level),
-- the higher ones on top, so the right color shows without the value ever being read. Blizzard's
-- target highlight, deselected dimming and the bar's texts are drawn again above them.
--
-- Hooks CompactUnitFrame_UpdateHealthColor (remembers Blizzard's color, then applies ours). Events:
-- NAME_PLATE_UNIT_ADDED/REMOVED, UNIT_THREAT_LIST_UPDATE, UNIT_THREAT_SITUATION_UPDATE (a group
-- member's: all plates, at most every 0.2 s), UNIT_TARGET (nameplate units only),
-- PLAYER_REGEN_*, GROUP_ROSTER_UPDATE, PLAYER_TARGET_CHANGED; UPDATE_SHAPESHIFT_FORM, UNIT_AURA
-- (player) and PLAYER_ENTERING_WORLD re-read the role.
-- Settings: mode, palette, colors (state -> "RRGGBB"). Colors are rows on the settings page, one
-- per state (module.colorRows; /threatplates opens it); /threatplates color <state> <RRGGBB> does
-- the same by text.
-- ForeverThreatPlateDB (mode, custom colors) is imported once; while ForeverThreatPlate is loaded
-- the module stays idle.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local DEFAULT_COLORS = {
    tankSecure = "8080FF", tankInsecure = "FFFF00", tankPulling = "FFA600", tankOfftank = "408CFF",
    tankNoaggro = "FF0000", dpsAggro = "FF0000", dpsHigh = "FFA600", dpsNoaggro = "8080FF", tapped = "E6E6E6",
}
-- "blue": blue where all is well for your role. "traffic": green there instead, the rest the same.
local PALETTES = {
    blue = DEFAULT_COLORS,
    traffic = {
        tankSecure = "33CC33", tankInsecure = "FFFF00", tankPulling = "FFA600", tankOfftank = "408CFF",
        tankNoaggro = "FF0000", dpsAggro = "FF0000", dpsHigh = "FFA600", dpsNoaggro = "33CC33", tapped = "E6E6E6",
    },
}

local module = ns.Register("ExtrasThreatPlates", L.THREATPLATES_DESC, {
    enabled = true,
    mode = "auto",
    palette = "blue", -- an old save's "ftp" (its first name) is no choice: Host reads it as this
    colors = {},
})

module.title = L.THREATPLATES_TITLE
module.category = "combat"

-- This file's functions, filled in below; the checks read it as ns.Test.ThreatPlates.
local ThreatPlates = {}
ns.Test.ThreatPlates = ThreatPlates

module.actions = {
    { name = L.THREATPLATES_WHY_NAME, button = L.THREATPLATES_WHY_BUTTON, description = L.THREATPLATES_WHY_DESC,
      fn = function() ThreatPlates.Why() end },
}

module.options = {
    { key = "mode", name = L.THREATPLATES_MODE, description = L.THREATPLATES_MODE_DESC,
      choices = { { "auto", L.THREATPLATES_AUTO }, { "tank", L.THREATPLATES_TANK }, { "dps", L.THREATPLATES_DPS } } },
    { key = "palette", name = L.THREATPLATES_PALETTE, description = L.THREATPLATES_PALETTE_DESC,
      choices = { { "blue", L.THREATPLATES_PALETTE_BLUE }, { "traffic", L.THREATPLATES_PALETTE_TRAFFIC } } },
}

local TAPPED_GRAY = 0.9 -- what CompactUnitFrame_UpdateHealthColor gives a tap-denied mob
local RIGHTEOUS_FURY = 25780
local BEAR_FORMS = { [5] = true, [8] = true }
local DEFENSIVE_STANCE = 18
local FALLBACK_BAR = "Interface\\TargetingFrame\\UI-StatusBar"
-- Which color each hidden threat level gets.
local LEVELS = {
    tank = { [0] = "tankNoaggro", "tankPulling", "tankInsecure", "tankSecure" },
    dps = { [0] = "dpsNoaggro", "dpsHigh", "dpsAggro", "dpsAggro" },
}

local replaced -- ns.Replaces handle, assigned below
local tank = false -- auto-detected role
local painted = setmetatable({}, { __mode = "k" }) -- plates we recolored
local blizzard = setmetatable({}, { __mode = "k" }) -- plate -> { r, g, b } Blizzard last set
local layers = setmetatable({}, { __mode = "k" }) -- plate -> hidden-threat bars

local secret = issecretvalue
-- A value we may test: secrets become nil ("unknown").
local function known(v)
    if secret and secret(v) then return nil end
    return v
end

local function hex(text)
    if type(text) ~= "string" then return nil end
    text = text:gsub("[%s#]", "")
    if #text ~= 6 or text:find("[^%x]") then return nil end
    return tonumber(text:sub(1, 2), 16) / 255, tonumber(text:sub(3, 4), 16) / 255, tonumber(text:sub(5, 6), 16) / 255
end

-- The color for a state: the player's own, else the palette's. Returns r, g, b.
local function color(state)
    local own = type(module.db.colors) == "table" and module.db.colors[state]
    local r, g, b = hex(own)
    if r then return r, g, b end
    return hex((PALETTES[module.db.palette] or DEFAULT_COLORS)[state] or DEFAULT_COLORS[state])
end
ThreatPlates.Color = color

local function active()
    return replaced.Running()
end

-- Role ------------------------------------------------------------------------------------------------

-- Whether Righteous Fury is up: true, false, or nil when the auras can't be read.
local function hasFury()
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, RIGHTEOUS_FURY)
    if not ok then return nil end
    return aura ~= nil
end

local function detectTank()
    local _, class = UnitClass("player")
    local form = known(GetShapeshiftFormID())
    if class == "WARRIOR" then return form == DEFENSIVE_STANCE end
    if class == "DRUID" then return form ~= nil and BEAR_FORMS[form] == true end
    if class == "PALADIN" then return hasFury() end
    return false
end

local function tanking()
    if module.db.mode == "tank" then return true end
    if module.db.mode == "dps" then return false end
    return tank
end

-- Threat ----------------------------------------------------------------------------------------------

-- Whether a unit is a group tank (main tank assignment or the tank role).
local function isTank(unit)
    if not known(UnitIsPlayer(unit)) then return false end
    if known(GetPartyAssignment("MAINTANK", unit)) then return true end
    return known(UnitGroupRolesAssigned(unit)) == "TANK"
end

-- Whether `unit` (not the player) has `mob` on it, and whether the threat API said so.
local function holds(unit, mob)
    if not known(UnitExists(unit)) or known(UnitIsUnit(unit, "player")) then return false end
    local status = known(UnitThreatSituation(unit, mob))
    if status ~= nil then return status >= 2, true end -- 2: has aggro too, though someone has more threat
    return known(UnitIsUnit(mob .. "target", unit)) == true
end

local lastTank = {} -- nameplate unit -> the unit found tanking it last

-- The group member or pet (not the player) `mob` is on, asked of each through the
-- threat API, else by the mob's target where that is readable: the threat of a pet (yours too)
-- can be nil or secret while it is the one being hit, and before your first hit you aren't on
-- the mob's list either, so the plate would keep Blizzard's red. A guardian of yours has no unit of its
-- own to ask for: there only the mob's target tells.
local function otherTank(mob)
    -- The last one first: a raid is up to 80 units to ask, several times a second per plate. Only
    -- one unit has status 2 or 3 on a mob, so while this one has it nobody else needs asking.
    local last = lastTank[mob]
    if last then
        local still, sure = holds(last, mob)
        if still and sure then return last end
        lastTank[mob] = nil
    end
    local function found(unit)
        local yes, sure = holds(unit, mob)
        if yes and sure then lastTank[mob] = unit end
        return yes
    end
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            if found("raid" .. i) then return "raid" .. i end
            if found("raidpet" .. i) then return "raidpet" .. i end
        end
    else
        if found("pet") then return "pet" end
        for i = 1, GetNumSubgroupMembers() do
            if found("party" .. i) then return "party" .. i end
            if found("partypet" .. i) then return "partypet" .. i end
        end
    end
    local target = mob .. "target"
    if known(UnitExists(target)) and known(UnitIsUnit(target, "player")) == false
        and known(UnitIsOwnerOrControllerOfUnit("player", target)) then
        return target
    end
end

local function grayish(r, g, b)
    return r ~= nil and math.abs(r - TAPPED_GRAY) < 0.02 and math.abs(g - TAPPED_GRAY) < 0.02
        and math.abs(b - TAPPED_GRAY) < 0.02
end

local function tapDenied(plate, unit)
    local tapped = known(UnitIsTapDenied(unit))
    if tapped ~= nil then return tapped end
    local c = blizzard[plate]
    return c ~= nil and grayish(c[1], c[2], c[3]) == true
end

-- What a plate should show: a state name, or (nil, value) with a secret threat value, or nil to
-- leave Blizzard's color.
local function stateOf(plate, unit)
    if known(UnitExists(unit)) == false or known(UnitIsPlayer(unit)) then return nil end
    if known(UnitCanAttack("player", unit)) == false or known(UnitIsDead(unit)) then return nil end
    if tapDenied(plate, unit) then
        if grayish(color("tapped")) then return nil end -- Blizzard's own gray: leave it exactly
        return "tapped"
    end
    local status = UnitThreatSituation("player", unit)
    if secret and secret(status) then return nil, status end
    local asTank = tanking()
    if status == 3 then return asTank and "tankSecure" or "dpsAggro" end
    if status == 2 then return asTank and "tankInsecure" or "dpsAggro" end
    if status == 1 then return asTank and "tankPulling" or "dpsHigh" end
    if status == nil and known(UnitAffectingCombat(unit)) == false then return nil end
    local other = otherTank(unit)
    if status == nil and not other then return nil end
    if asTank then return other and isTank(other) and "tankOfftank" or "tankNoaggro" end
    return "dpsNoaggro"
end
ThreatPlates.StateOf = stateOf

-- Painting ---------------------------------------------------------------------------------------------

local function restore(plate)
    if not painted[plate] then return end
    painted[plate] = nil
    local bar = plate.healthBar
    if not bar then return end
    local c = blizzard[plate]
    if c then
        bar:SetStatusBarColor(c[1], c[2], c[3])
    elseif plate.unit then
        bar:SetStatusBarColor(UnitSelectionColor(plate.unit, true)) -- may be secret: only passed on
    end
end

-- The same art as Blizzard's fill, so the layers look like the bar.
local function copyArt(texture, from)
    local atlas = from and from.GetAtlas and from:GetAtlas()
    if atlas and atlas ~= "" and not (secret and secret(atlas)) then
        texture:SetAtlas(atlas)
        return
    end
    local file = from and from.GetTexture and from:GetTexture()
    if file and not (secret and secret(file)) then texture:SetTexture(file) end
end

local function layersOf(plate)
    if layers[plate] then return layers[plate] end
    local bar = plate.healthBar
    local fill = bar and bar.GetStatusBarTexture and bar:GetStatusBarTexture()
    if not fill then return nil end
    local level = bar:GetFrameLevel()
    local holder = CreateFrame("Frame", nil, bar)
    holder:SetAllPoints(fill) -- the filled part only, so it follows the health
    holder:SetFrameLevel(level + 1)
    holder.bars = {}
    for i = 0, 3 do
        local b = CreateFrame("StatusBar", nil, holder)
        b:SetAllPoints(holder)
        b:SetFrameLevel(level + 1 + i)
        b:SetStatusBarTexture(FALLBACK_BAR)
        copyArt(b:GetStatusBarTexture(), fill)
        b:SetMinMaxValues(i - 0.5, i)
        b:SetValue(-1)
        holder.bars[i] = b
    end
    local top = CreateFrame("Frame", nil, holder)
    top:SetAllPoints(holder)
    top:SetFrameLevel(level + 6)
    if plate.selectionHighlight then
        holder.highlight = top:CreateTexture(nil, "OVERLAY")
        holder.highlight:SetAllPoints(top)
        holder.highlight:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-BarFill")
        holder.highlight:SetBlendMode("ADD")
        holder.highlight:SetAlpha(0.25)
    end
    if bar.deselectedOverlay then
        holder.dim = top:CreateTexture(nil, "OVERLAY")
        holder.dim:SetAllPoints(top)
        copyArt(holder.dim, bar.deselectedOverlay)
    end
    local clip = CreateFrame("Frame", nil, holder) -- the texts again, only where the layers are
    clip:SetAllPoints(holder)
    clip:SetFrameLevel(level + 7)
    clip:SetClipsChildren(true)
    holder.textFrame, holder.sources, holder.texts = clip, Kit.PlateTexts(plate, bar), {}
    holder:Hide()
    layers[plate] = holder
    return holder
end

local function hideLayers(plate)
    if layers[plate] then layers[plate]:Hide() end
end

local function showLayers(plate, value)
    local holder = layersOf(plate)
    if not holder then return end
    local keys = tanking() and LEVELS.tank or LEVELS.dps
    for i = 0, 3 do
        holder.bars[i]:SetStatusBarColor(color(keys[i]))
        holder.bars[i]:SetValue(value) -- a StatusBar may take a secret value
    end
    if holder.highlight then holder.highlight:SetShown(plate.selectionHighlight:IsShown()) end
    local dim = plate.healthBar.deselectedOverlay
    if holder.dim then
        holder.dim:SetShown(dim:IsShown())
        holder.dim:SetAlpha(dim:GetAlpha())
    end
    Kit.CopyTexts(holder.textFrame, holder.sources, holder.texts) -- the nameplate options change their look
    Kit.UpdateTexts(holder.sources, holder.texts)
    holder:Show()
end

local function nameplateUnit(plate)
    local unit = plate and plate.unit
    return type(unit) == "string" and unit:find("^nameplate") and plate.healthBar and unit or nil
end

local function apply(plate)
    if not (active() and plate) or (plate.IsForbidden and plate:IsForbidden()) then return end
    local unit = nameplateUnit(plate)
    if not unit then return end
    local state, hidden = stateOf(plate, unit)
    if state then
        hideLayers(plate)
        plate.healthBar:SetStatusBarColor(color(state))
        painted[plate] = true
    elseif hidden ~= nil then
        restore(plate)
        showLayers(plate, hidden)
    else
        hideLayers(plate)
        restore(plate)
    end
end

local function plateOf(unit)
    local plate = unit and C_NamePlate.GetNamePlateForUnit(unit)
    return plate and plate.UnitFrame
end

local function refresh(unit)
    if type(unit) == "string" and unit:find("^nameplate") then
        apply(plateOf(unit))
        return
    end
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        if plate.UnitFrame then apply(plate.UnitFrame) end
    end
end
local refreshAll = ns.Kit.Coalesce(module, 0.05, function() refresh() end)
-- A group member's threat changing touches every plate and fires often in a raid: at most 5 times
-- a second.
local refreshGroup = ns.Kit.Coalesce(module, 0.2, function() refresh() end)
ThreatPlates.Refresh = refresh

-- After Blizzard picks a bar's color: remember it (to put back, and to spot a tapped mob when the
-- tap state is hidden), then paint ours over it.
local function onBlizzardColor(plate)
    if not plate or (plate.IsForbidden and plate:IsForbidden()) or not nameplateUnit(plate) then return end
    local r, g, b = plate.healthBar:GetStatusBarColor()
    if secret and (secret(r) or secret(g) or secret(b)) then
        blizzard[plate] = nil
    else
        -- Reused: Blizzard colors bars many times a second in a fight.
        local c = blizzard[plate]
        if c then c[1], c[2], c[3] = r, g, b else blizzard[plate] = { r, g, b } end
    end
    apply(plate)
end

local function onRole()
    local found = detectTank()
    if found ~= nil and found ~= tank then
        tank = found
        refreshAll()
    end
end

local function importFTP()
    local old = ForeverThreatPlateDB
    if type(old) ~= "table" then return false end
    if old.mode == "auto" or old.mode == "tank" or old.mode == "dps" then module.db.mode = old.mode end
    -- Only colors the player changed from ForeverThreatPlate's defaults are kept as their own.
    local map = {
        tank = { secure = "tankSecure", offtank = "tankOfftank", insecure = "tankInsecure", noaggro = "tankNoaggro",
            pulling = "tankPulling" },
        dps = { aggro = "dpsAggro", high = "dpsHigh", noaggro = "dpsNoaggro" },
        other = { tapped = "tapped" },
    }
    local colors = {}
    for role, keys in pairs(map) do
        local set = type(old.colors) == "table" and old.colors[role]
        for from, to in pairs(keys) do
            local c = type(set) == "table" and set[from]
            if type(c) == "table" and type(c[1]) == "number" and type(c[2]) == "number" and type(c[3]) == "number" then
                local text = ("%02X%02X%02X"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
                    math.floor(c[3] * 255 + 0.5))
                if text ~= DEFAULT_COLORS[to] then colors[to] = text end
            end
        end
    end
    module.db.colors = colors
    module:Print(L.THREATPLATES_TAKEN_OVER)
end

-- Whether the game's own threat color on enemy health bars is on (Options > Nameplates: the
-- nameplateThreatDisplay CVar's HealthBarColor bit, read as Blizzard_NamePlateUnitFrame.lua's
-- UpdateThreatDisplay does). Ours is painted after the game's, so this is only a heads-up.
local function gameThreatColors()
    return C_CVar.GetCVarBitfield("nameplateThreatDisplay", Enum.NamePlateThreatDisplay.HealthBarColor) == true
end

replaced = ns.Replaces(module, {
    addon = "ForeverThreatPlate", import = importFTP, notice = { L.THREATPLATES_OLD, L.THREATPLATES_OLD_DESC },
    notices = { { text = L.THREATPLATES_GAMECOLORS, description = L.THREATPLATES_GAMECOLORS_DESC, shown = gameThreatColors } },
})

local hooked = false
module.OnEnable = function(self)
    if not replaced.Enable() then return end
    if not hooked then
        hooked = true
        self:Hook(_G, "CompactUnitFrame_UpdateHealthColor", onBlizzardColor)
    end
    self:On("NAME_PLATE_UNIT_ADDED", function(_, unit) refresh(unit) end)
    self:On("NAME_PLATE_UNIT_REMOVED", function(_, unit)
        if unit then lastTank[unit] = nil end -- the token goes to another mob
        local plate = plateOf(unit)
        if plate then
            restore(plate)
            hideLayers(plate)
            blizzard[plate] = nil -- the frame goes to another mob
        end
    end)
    for _, event in ipairs({ "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE" }) do
        self:On(event, function(_, unit)
            if type(unit) == "string" and unit:find("^nameplate") then refresh(unit) else refreshGroup() end
        end)
    end
    -- Only a mob changing target matters; a group member's target fires for every one of them and
    -- says nothing about threat (their threat events do).
    self:On("UNIT_TARGET", function(_, unit)
        if type(unit) == "string" and unit:find("^nameplate") then refresh(unit) end
    end)
    for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "GROUP_ROSTER_UPDATE",
        "PLAYER_TARGET_CHANGED" }) do
        self:On(event, refreshAll)
    end
    self:On("PLAYER_TARGET_CHANGED", function() ThreatPlates.Log() end) -- Troubleshooting Log
    self:On("UPDATE_SHAPESHIFT_FORM", onRole)
    self:On("PLAYER_ENTERING_WORLD", onRole)
    self:OnUnit("UNIT_AURA", { "player" }, onRole)
    tank = detectTank() == true
    refresh()
end

module.OnDisable = function()
    replaced.Stop()
    wipe(lastTank)
    for plate in pairs(painted) do restore(plate) end
    for plate in pairs(layers) do hideLayers(plate) end
end

module.OnOptionChanged = function()
    refresh()
end

-- Colors on the settings page -------------------------------------------------------------------------
-- One color row per state on the Combat page, under the module (module.colorRows, read by
-- Core/Settings/SettingsPages.lua): Blizzard's own Settings color swatch row (Settings.CreateColorSwatch;
-- clicking opens the game's color picker, live, Cancel puts the old color back), labelled
-- "<role>: <state>". The page's Defaults button puts every color back to the palette's.
local GROUPS = {
    { L.THREATPLATES_GROUP_TANK, { "tankSecure", "tankOfftank", "tankInsecure", "tankPulling", "tankNoaggro" } },
    { L.THREATPLATES_GROUP_DPS, { "dpsAggro", "dpsHigh", "dpsNoaggro" } },
    { L.THREATPLATES_GROUP_OTHER, { "tapped" } },
}

local function toHex(r, g, b)
    return ("%02X%02X%02X"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- Stores a color the player picked; one equal to the palette's is stored as none.
local function setColor(state, text)
    if not hex(text) then return end
    text = text:gsub("#", ""):upper()
    if type(module.db.colors) ~= "table" then module.db.colors = {} end
    local palette = PALETTES[module.db.palette] or DEFAULT_COLORS
    module.db.colors[state] = text ~= palette[state] and text or nil
    refresh()
end
ThreatPlates.SetColor = setColor

module.colorRows = {}
for _, group in ipairs(GROUPS) do
    for _, state in ipairs(group[2]) do
        module.colorRows[#module.colorRows + 1] = {
            key = state,
            name = L.THREATPLATES_COLOR_ROW:format(group[1], L["THREATPLATES_STATE_" .. state]),
            description = L.THREATPLATES_COLOR_DESC,
            advanced = true, -- fine-tuning: Starting Colors covers most players
            default = DEFAULT_COLORS[state],
            get = function() return toHex(color(state)) end,
            set = function(text) setColor(state, text) end,
        }
    end
end

-- /threatplates: the settings page, at this module, where the colors are.
function ThreatPlates.OpenColors()
    ns.OpenSettings(module.name)
end

-- /threatplates why: what the target's color was worked out from, for when a plate shows the wrong
-- one. Each input as read: a number, nil (not on the list / nothing) or "secret".
local function shown(v)
    if secret and secret(v) then return L.THREATPLATES_WHY_SECRET end
    return tostring(v)
end

local function targetPlateUnit()
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local u = plate.UnitFrame and nameplateUnit(plate.UnitFrame)
        if u and known(UnitIsUnit(u, "target")) then return u end
    end
end

-- Troubleshooting Log (while the player has it on): the same inputs as /threatplates why, each time
-- the target changes in combat; values "secret" where hidden, never a secret kept.
local function logged(v)
    if secret and secret(v) then return "secret" end
    return v
end

function ThreatPlates.Log()
    if not (Kit.Logging() and InCombatLockdown()) then return end
    local unit = targetPlateUnit()
    if not unit then return end
    local state, hidden = stateOf(plateOf(unit), unit)
    Kit.Log(module, "targets", { threat = logged(UnitThreatSituation("player", unit)),
        inCombat = logged(UnitAffectingCombat(unit)), role = tanking() and "tank" or "dps",
        state = state or (hidden ~= nil and "layers") or "blizzard" })
end

function ThreatPlates.Why()
    local unit = targetPlateUnit()
    if not unit then
        ns.Say(module, L.THREATPLATES_WHY_NONE)
        return
    end
    local plate = plateOf(unit)
    local state, hidden = stateOf(plate, unit)
    local pet = known(UnitExists("pet")) and shown(UnitThreatSituation("pet", unit)) or "-"
    ns.Say(module, L.THREATPLATES_WHY:format(shown(UnitThreatSituation("player", unit)),
        shown(UnitAffectingCombat(unit)), pet, shown(UnitIsUnit(unit .. "target", "pet")),
        tanking() and L.THREATPLATES_TANK or L.THREATPLATES_DPS,
        state and L["THREATPLATES_STATE_" .. state] or (hidden ~= nil and L.THREATPLATES_WHY_LAYERS)
            or L.THREATPLATES_WHY_BLIZZARD))
end

SLASH_FGBTHREATPLATES1 = "/threatplates"
SlashCmdList.FGBTHREATPLATES = function(text)
    if Kit.IsText(text) and text:lower():match("^%s*why") then return ThreatPlates.Why() end
    ThreatPlates.OpenColors()
end
