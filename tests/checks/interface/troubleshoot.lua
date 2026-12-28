-- Troubleshooting Log for the other modules (dotkill.lua checks the setting itself and DoT Kill
-- Prediction's part): what each notes, only while the log is on.
local tm, Kit = GB.modules.GearboxTroubleshoot, ns.Kit
local mc = GB.modules.GearboxManaCost
enable(tm)
local TL = ns.Test.Diagnostics.LogData()

-- Mana Cost Preview: the predicted cost and the mana the cast took.
POWER = 0; MANA_NOW, MANA_MAX = 500, 1000
function UnitPower() return MANA_NOW end
function UnitPowerMax() return MANA_MAX end
if not mc.enabled then enable(mc) end
fire("UNIT_SPELLCAST_START", "player", "t1", 2643)
MANA_NOW = 395
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "t1", 2643)
runTimers()
local casts = TL.modules.GearboxManaCost and TL.modules.GearboxManaCost.casts
local last = casts and casts[#casts]
check(last and last.spell == 2643 and last.predicted == 100 and last.took == 105,
  "troubleshoot: Mana Cost Preview notes the predicted cost and what the cast took")

-- Carried on: turned on again (a /reload), the same character's log with a new session.
check(last.session == 1, "troubleshoot: entries carry their session")
Kit.LogSwitch(false); ForeverGearboxDB.troubleshoot = { ["Ivayi-Realm"] = TL, ["Other-Realm"] = { modules = {}, sessions = 3 } }
Kit.LogSwitch(true)
check(ns.Test.Diagnostics.LogData() == TL and TL.sessions == 2 and #TL.modules.GearboxManaCost.casts == 1
  and ForeverGearboxDB.troubleshoot["Other-Realm"].sessions == 3, "troubleshoot: one log per character, carried on across a /reload")

-- Surnames: a log saved under the first name goes to the character of its class and race only.
do
  local plain, keep = UnitName, ForeverGearboxDB.troubleshoot
  local realm = GetRealmName
  function GetRealmName() return "" end
  function UnitName() return "Ivayi", "Dawnfield" end
  local _, class = UnitClass("player")
  local _, race = UnitRace("player")
  local mine, other = { modules = {}, sessions = 4, class = class, race = race }, { modules = {}, sessions = 7, class = "OTHER", race = race }
  Kit.LogSwitch(false); ForeverGearboxDB.troubleshoot = { Ivayi = mine }; Kit.LogSwitch(true)
  check(ForeverGearboxDB.troubleshoot["Ivayi Dawnfield"] == mine and ForeverGearboxDB.troubleshoot.Ivayi == nil and mine.sessions == 5,
    "troubleshoot: your log moves to your full name")
  Kit.LogSwitch(false); ForeverGearboxDB.troubleshoot = { Ivayi = other }; Kit.LogSwitch(true)
  check(ForeverGearboxDB.troubleshoot.Ivayi == other and other.sessions == 7 and ForeverGearboxDB.troubleshoot["Ivayi Dawnfield"].sessions == 1,
    "troubleshoot: a namesake's log stays theirs")
  UnitName, GetRealmName = plain, realm
  Kit.LogSwitch(false); ForeverGearboxDB.troubleshoot = keep; Kit.LogSwitch(true)
end

-- A stall: the addons busy in that frame and what had just happened; a normal frame notes nothing.
do
  local frame = ns.Test.Troubleshoot.Watch()
  local update = frame._scripts.OnUpdate
  fire("LOOT_READY"); update(frame, 0.016)
  local mine = TL.modules.GearboxTroubleshoot
  check(not (mine and mine.stalls), "troubleshoot: a normal frame notes nothing")
  update(frame, 0.12)
  mine = TL.modules.GearboxTroubleshoot
  local s = mine and mine.stalls and mine.stalls[1]
  check(s and s.ms == 120 and s.addons == 95 and s.game == 118 and s.busiest == "SlowAddon 80.3, OtherAddon 4"
    and s.after == "LOOT_READY", "troubleshoot: a stall names the busiest addons, after what")
  check(mine.counts["SlowAddon: stalls"] == 1 and mine.counts["SlowAddon: ms"] == 80.3 and not mine.counts["OtherAddon: stalls"],
    "troubleshoot: and counts them per addon")
end

-- Off: the next cast notes nothing, and the log is gone.
disable(tm)
fire("UNIT_SPELLCAST_START", "player", "t2", 2643)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "t2", 2643)
runTimers()
check(ns.Test.Troubleshoot.Watch()._scripts.OnUpdate == nil, "troubleshoot: off, no frame is watched")
check(ForeverGearboxDB.troubleshoot == nil and not Kit.Logging(), "troubleshoot: off, Mana Cost Preview notes nothing")

-- Off at login: an old log left in the saved file goes.
ForeverGearboxDB.troubleshoot = { modules = {} }
gameEvent("PLAYER_LOGIN")
check(ForeverGearboxDB.troubleshoot == nil, "troubleshoot: a log left from before is deleted at login while off")

-- Switched on, but a /reload in combat holds its start: the log stays.
tm.db.enabled = true; COMBAT = true
ForeverGearboxDB.troubleshoot = { modules = {} }
gameEvent("PLAYER_LOGIN")
check(ForeverGearboxDB.troubleshoot ~= nil, "troubleshoot: a /reload in combat keeps the log of a switched-on Troubleshoot")
COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED"); runTimers()
disable(tm)

-- Every chat command has a button too, and the first page lists them all.
local Kit2 = ns.Kit
local function button(m, fnName)
  for _, a in ipairs(m and m.actions or {}) do if a.button and a.fn then return a end end
end
local tp, dk2, pc = GB.modules.ExtrasThreatPlates, GB.modules.GearboxDotKill, GB.modules.GearboxProfCooldowns
check(button(tp) and button(dk2) and button(tm) and button(pc) and button(GB.modules.ExtrasInstanceLimit)
  and button(GB.modules.ExtrasLootLog), "commands: Threat Plates, DoT Kill, Profile, Cooldowns, Instances and Loot each have a button")
local wasOn = Kit2.PerfOn()
button(tm).fn()
check(Kit2.PerfOn() ~= wasOn, "commands: the Profile button starts timing")
button(tm).fn()
check(Kit2.PerfOn() == wasOn, "commands: and pressed again reports and stops")
local ok = pcall(button(tp).fn)
check(ok, "commands: the Why button runs")
local listed = {}
for _, t in ipairs(ns.Test.SettingsPages.about.commands) do listed[#listed + 1] = t._text:match("|cffffd100(.-)|r") end
local all = table.concat(listed, " ")
check(all:find("/instances", 1, true) and all:find("/loothistory", 1, true) and all:find("/cooldowns", 1, true)
  and all:find("/dotkill test", 1, true) and all:find("/fgb profile", 1, true), "commands: the first page lists every command (" .. all .. ")")

-- Minimap Button: on the minimap edge (Button Bag can collect it by name); left-click opens the
-- settings, right-click Loot History; dragging sets its angle.
local mb = GB.modules.GearboxMinimapButton
check(mb and mb.enabled and mb.category == "interface", "minimap button: on by default, on the Interface page")
disable(mb); enable(mb) -- the minimap exists now (addon_takeovers.lua)
local btn = ns.Test.MinimapButton.Button()
check(btn and btn._shown and btn._parent == Minimap and btn._name == "ForeverGearboxMinimapButton",
  "minimap button: a named button on the minimap")
local opened, toggled = 0, 0
local keepOpen, keepToggle = ns.OpenSettings, ns.LootHistory.Toggle
ns.OpenSettings = function() opened = opened + 1 end
ns.LootHistory.Toggle = function() toggled = toggled + 1 end
btn._scripts.OnClick(btn, "LeftButton"); btn._scripts.OnClick(btn, "RightButton")
check(opened == 1 and toggled == 1, "minimap button: left-click settings, right-click Loot History")
ns.OpenSettings, ns.LootHistory.Toggle = keepOpen, keepToggle
disable(mb)
check(not btn._shown, "minimap button: off hides it")
enable(mb)
