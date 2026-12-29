-- Threat Plates: threat colors on Blizzard's enemy nameplate health bars.
local Lx = ns.L
tp = GB.modules.ExtrasThreatPlates
TP = ns.Test.ThreatPlates
check(tp and tp.category == "combat" and option(tp, "mode") and option(tp, "palette"), "threat plates: registered with its options")

-- One enemy plate. The bar remembers the color it was given, as a StatusBar does.
local function bar()
  local b = mock(); b._sbc = { 1, 0, 0 }
  b.SetStatusBarColor = function(s, r, g, bb) s._sbc = { r, g, bb } end
  b.GetStatusBarColor = function(s) return s._sbc[1], s._sbc[2], s._sbc[3] end
  b.GetStatusBarTexture = function(s) s._fill = s._fill or mock(); return s._fill end
  b.SetValue = function(s, v) s._value = v end
  return b
end
PLATE = mock(); PLATE.unit = "nameplate1"; PLATE.healthBar = bar()
local holder = { UnitFrame = PLATE }
local oldGet = C_NamePlate.GetNamePlateForUnit
C_NamePlate.GetNamePlateForUnit = function(u) if u == "nameplate1" then return holder end return oldGet(u) end
C_NamePlate.GetNamePlates = function() return { holder } end
ATTACKABLE.nameplate1 = true
TSIT = {}
function UnitThreatSituation(u, mob) return TSIT[u .. ">" .. (mob or "")] end
function UnitIsPlayer(u) return u == "player" or u:find("^party%d$") ~= nil end
function UnitIsTapDenied() return TAPPED == true end
function IsInRaid() return false end
function GetNumSubgroupMembers() return 0 end
function GetNumGroupMembers() return 0 end
function GetShapeshiftFormID() return FORM end
BLIZZ = { 1, 0, 0 }
disable(tp); enable(tp)

local function shows(state) local r, g, b = TP.Color(state); local c = PLATE.healthBar._sbc
  return math.abs(c[1] - r) < 1e-6 and math.abs(c[2] - g) < 1e-6 and math.abs(c[3] - b) < 1e-6 end

TSIT["player>nameplate1"] = 3; CompactUnitFrame_UpdateHealthColor(PLATE)
check(shows("dpsAggro"), "threat plates: a damage dealer with aggro sees red")
BLIZZ = { 1, 1, 0 }; CompactUnitFrame_UpdateHealthColor(PLATE)
check(shows("dpsAggro"), "threat plates: painted again right after Blizzard's own color"); BLIZZ = { 1, 0, 0 }
TSIT["player>nameplate1"] = 1; fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
check(shows("dpsHigh"), "threat plates: high threat in orange")
-- Group members' events: their targets repaint nothing, their threat all plates once per burst.
do
  local calls, oldPlates = 0, C_NamePlate.GetNamePlates
  C_NamePlate.GetNamePlates = function() calls = calls + 1; return { holder } end
  runUntil(now + 0.5); calls = 0
  for _ = 1, 10 do fire("UNIT_TARGET", "party1") end
  runUntil(now + 0.5)
  check(calls == 0, "threat plates: a group member changing target repaints nothing")
  for _ = 1, 10 do fire("UNIT_THREAT_SITUATION_UPDATE", "party1") end
  runUntil(now + 0.5)
  check(calls == 1, "threat plates: a burst of group threat changes repaints all plates once")
  C_NamePlate.GetNamePlates = oldPlates
end
TSIT["player>nameplate1"] = 0; COMBAT = true; TSIT["party1>nameplate1"] = 3; THREAT.party1 = {}
function GetNumSubgroupMembers() return 1 end
fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
check(shows("dpsNoaggro"), "threat plates: someone else tanking it, the safe color")
tp.db.mode = "tank"; tp.OnOptionChanged(tp, "mode")
check(shows("tankNoaggro"), "threat plates: as a tank, losing it is red")
function UnitGroupRolesAssigned(u) return u == "party1" and "TANK" or "NONE" end
fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
check(shows("tankOfftank"), "threat plates: another tank holding it, the off-tank color")
TSIT["player>nameplate1"] = 3; fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
check(shows("tankSecure"), "threat plates: holding it as a tank")
-- Auto role from the stance.
tp.db.mode = "auto"; function UnitClass() return "Warrior", "WARRIOR" end
FORM = 18; fire("UPDATE_SHAPESHIFT_FORM"); runUntil(now + 0.1)
check(shows("tankSecure"), "threat plates: Defensive Stance counts as a tank")
FORM = 17; fire("UPDATE_SHAPESHIFT_FORM"); runUntil(now + 0.1)
check(shows("dpsAggro"), "threat plates: Berserker Stance as damage")
function UnitClass() return "Hunter", "HUNTER" end
-- Tapped by someone else: Blizzard's gray stays.
TAPPED = true; BLIZZ = { 0.9, 0.9, 0.9 }; CompactUnitFrame_UpdateHealthColor(PLATE)
check(PLATE.healthBar._sbc[1] == 0.9, "threat plates: a tapped mob keeps Blizzard's gray")
TAPPED = false; BLIZZ = { 1, 0, 0 }
-- Your pet fighting it before your first hit: you're not on its list and the pet's threat is
-- unreadable, but the mob targets the pet, so it's someone else holding it.
do
  local hiddenPet = {}; SECRET[hiddenPet] = true
  local oldIsUnit = UnitIsUnit
  function UnitIsUnit(a, b) if a == "nameplate1target" then return b == "pet" end return oldIsUnit(a, b) end
  TSIT = { ["pet>nameplate1"] = hiddenPet }; COMBAT = true; THREAT.pet = {}
  function GetNumSubgroupMembers() return 0 end
  fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
  check(shows("dpsNoaggro"), "threat plates: a mob on your pet before you hit it, the safe color")
  local oldTargetIsUnit = UnitIsUnit
  UnitIsUnit = function(a, b) if a == "nameplate1" and b == "target" then return true end return oldTargetIsUnit(a, b) end
  SlashCmdList.FGBTHREATPLATES("why")
  local said = log[#log] or ""
  check(said:find(ns.L.THREATPLATES_WHY_SECRET, 1, true) and said:find(ns.L.THREATPLATES_STATE_dpsNoaggro, 1, true),
    "threat plates: /threatplates why lists the inputs and the color chosen")
  UnitIsUnit = oldTargetIsUnit
  UnitIsUnit = oldIsUnit; THREAT.pet = nil
  CompactUnitFrame_UpdateHealthColor(PLATE)
  check(not shows("dpsNoaggro"), "threat plates: nobody's on it, no safe color")
end
-- Whoever has aggro without the most threat (2) has the mob too.
do
  TSIT = { ["pet>nameplate1"] = 2 }; COMBAT = true; THREAT.pet = {}
  fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
  check(shows("dpsNoaggro"), "threat plates: a mob on your pet, though someone has more threat, the safe color")
  TSIT["pet>nameplate1"] = 1; fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
  check(not shows("dpsNoaggro"), "threat plates: a pet that only comes close doesn't have it")
  TSIT = {}; THREAT.pet = nil
end
-- A guardian of yours has the mob before your first hit: it's no pet unit, the mob's target tells.
do
  local oldExists = UnitExists
  function UnitExists(u) if u == "nameplate1target" then return true end return oldExists(u) end
  OWNED = { nameplate1target = "player" }
  fire("UNIT_TARGET", "nameplate1")
  check(shows("dpsNoaggro"), "threat plates: a mob on your guardian, the safe color")
  OWNED = { nameplate1target = "party1" }; fire("UNIT_TARGET", "nameplate1")
  check(not shows("dpsNoaggro"), "threat plates: on a stranger, Blizzard's color")
  local oldIsUnit = UnitIsUnit
  function UnitIsUnit(a, b) if a == "nameplate1target" then return b == "player" end return oldIsUnit(a, b) end
  OWNED = { nameplate1target = "player" }; fire("UNIT_TARGET", "nameplate1")
  check(not shows("dpsNoaggro"), "threat plates: on you is not on a guardian")
  UnitIsUnit, UnitExists, OWNED = oldIsUnit, oldExists, nil
end
-- A 40-player raid: the unit found tanking a mob is asked first, so the rest isn't gone through again.
do
  local was = { IsInRaid, GetNumGroupMembers, UnitThreatSituation, UnitExists }
  local asked, tank = 0, "raid30"
  function IsInRaid() return true end
  function GetNumGroupMembers() return 40 end
  function UnitExists() return true end
  function UnitThreatSituation(u) if u == "player" then return 0 end asked = asked + 1; return u == tank and 3 or 0 end
  COMBAT = true
  fire("UNIT_THREAT_LIST_UPDATE", "nameplate1"); local first = asked
  asked = 0; fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
  check(first > 30 and asked == 1 and shows("dpsNoaggro"), "threat plates: a raid's tank is looked for once, then asked first (" .. first .. ", " .. asked .. ")")
  tank = "raid5"; asked = 0; fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
  check(asked > 1 and shows("dpsNoaggro"), "threat plates: another tank takes over, the raid is asked again")
  asked = 0; fire("UNIT_THREAT_LIST_UPDATE", "nameplate1"); check(asked == 1, "threat plates: and the new one is remembered")
  fire("NAME_PLATE_UNIT_REMOVED", "nameplate1"); asked = 0; fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
  check(asked > 1, "threat plates: a plate given to another mob starts over")
  IsInRaid, GetNumGroupMembers, UnitThreatSituation, UnitExists = unpack(was)
end
-- Out of combat and not on the list: left alone, Blizzard's color back.
TSIT = {}; COMBAT = false; CompactUnitFrame_UpdateHealthColor(PLATE)
check(PLATE.healthBar._sbc[1] == 1 and PLATE.healthBar._sbc[2] == 0, "threat plates: a mob not fighting you keeps Blizzard's color")
-- Hidden threat: four layers, each given the secret value, none of it read.
local hiddenValue = {}; SECRET[hiddenValue] = true
PLATE.name = mock(); PLATE.name:SetText("Toxic Horror"); PLATE.name:Show()
PLATE.healthBar.Text, PLATE.healthBar.LeftText, PLATE.healthBar.RightText = false, false, false
TSIT["player>nameplate1"] = hiddenValue; fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
local layered
for _, f in ipairs(FRAMES) do if f._parent == PLATE.healthBar and f.bars then layered = f end end
check(layered and layered._shown and layered.bars[3]._value == hiddenValue and layered.bars[0]._value == hiddenValue,
  "threat plates: hidden threat shown through layers, never read")
check(layered.texts[1] and layered.texts[1]._text == "Toxic Horror" and layered.texts[1]._shown ~= false and layered.textFrame._level > layered.bars[3]._level,
  "threat plates: the name is drawn again above the layers")
PLATE.name:SetText("Tainted Ooze"); CompactUnitFrame_UpdateHealthColor(PLATE)
check(layered.texts[1]._text == "Tainted Ooze", "threat plates: and follows the plate to another mob")
TSIT["player>nameplate1"] = 2; fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
check(not layered._shown and shows("dpsAggro"), "threat plates: readable again, the layers go")
-- Own colors and palettes.
TP.SetColor("dpsAggro", "00ff00")
check(tp.db.colors.dpsAggro == "00FF00" and shows("dpsAggro") and PLATE.healthBar._sbc[2] == 1, "threat plates: an own color for one state")
tp.db.colors = {}; tp.OnOptionChanged(tp)
tp.db.palette = "traffic"; check(select(2, TP.Color("dpsNoaggro")) > 0.7, "threat plates: Green When Safe palette")
local bits = {}; C_CVar.GetCVarBitfield = function(name, i) return name == "nameplateThreatDisplay" and bits[i] == true end
check(noticeShown(tp, ns.L.THREATPLATES_GAMECOLORS) == false, "threat plates: no notice while the game's threat color is off")
bits[3] = true
check(noticeShown(tp, ns.L.THREATPLATES_GAMECOLORS) == true, "threat plates: a notice while the game's own threat color is on")
C_CVar.GetCVarBitfield = function() return false end
tp.db.palette = "blue"
disable(tp)
check(PLATE.healthBar._sbc[1] == 1 and PLATE.healthBar._sbc[2] == 0, "threat plates: off gives Blizzard's color back")
-- ForeverThreatPlate: its settings taken over once; idle while it's loaded.
LOADED.ForeverThreatPlate = true
ForeverThreatPlateDB = { mode = "tank", colors = { tank = { secure = { 0, 1, 0 }, noaggro = { 1, 0, 0 } } } }
enable(tp)
check(tp.db.mode == "tank" and tp.db.colors.tankSecure == "00FF00" and tp.db.colors.tankNoaggro == nil,
  "threat plates: took over ForeverThreatPlate's role and changed colors")
check(noticeShown(tp, Lx.THREATPLATES_OLD) == true, "threat plates: waits while ForeverThreatPlate is loaded")
disable(tp); LOADED.ForeverThreatPlate = nil; tp.db.mode = "auto"; tp.db.colors = {}
COMBAT = false; TSIT = {}; BLIZZ = nil
THREAT.party1 = nil

-- The colors: a color row per state on the Combat page, under Enable.
local P = ns.Test.SettingsPages
local rows = {}
for _, init in ipairs(P.pages.combat.elements) do
  if init.kind == "color" and init.data.setting.variable:find("ExtrasThreatPlates", 1, true) then rows[init.data.setting.variable] = init end
end
local n = 0
for _ in pairs(rows) do n = n + 1 end
local high = rows.ForeverGearbox_ExtrasThreatPlates_color_dpsHigh
check(n == 9 and high and high.parent == P.inits[tp].enabled and high.data.setting.name == Lx.THREATPLATES_GROUP_DPS .. ": " .. Lx.THREATPLATES_STATE_dpsHigh,
  "threat plates: a color row for every state on the Combat page, under Enable, named by role")
check(high.data.tooltip == Lx.THREATPLATES_COLOR_DESC and high.shown[1] and not (function() local was = ns.SettingsModel.ShowAdvanced(tp); ns.SettingsModel.SetShowAdvanced(tp, false); local s = high:IsShown(); ns.SettingsModel.SetShowAdvanced(tp, was); return s end)(),
  "threat plates: color rows have a tooltip and show only with Show Advanced Options")
check(high.data.setting.GetValue() == "FFFFA600" and high.data.setting.default == "FFFFA600", "threat plates: the row holds the color as the swatch reads it")
high.data.setting.SetValue("ff00ff00")
local r, g = TP.Color("dpsHigh")
check(r == 0 and g == 1 and tp.db.colors.dpsHigh == "00FF00", "threat plates: picking a color sets it")
high.data.setting.SetValue(high.data.setting.default)
check(next(tp.db.colors) == nil, "threat plates: the page's Defaults puts the palette's color back, nothing stored")
tp.db.palette = "traffic"; high.data.setting.SetValue("FFFFA600")
check(next(tp.db.colors) == nil, "threat plates: a color equal to the palette's is stored as none")
tp.db.palette = "blue"
opened = nil; SlashCmdList.FGBTHREATPLATES("")
check(opened == tp.name, "threat plates: /threatplates opens the settings at Threat Plates")
-- An old save's first name for Blue is no longer a choice: at login it reads as the default.
ForeverGearboxDB.modules.ExtrasThreatPlates.palette = "ftp"
ns.Test.Host.CheckSaved(tp)
check(tp.db.palette == "blue", "threat plates: a saved palette that is no longer a choice reads as the default")
