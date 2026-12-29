-- Execute Icon: the hit read from the description, the best rank from the spellbook, the StatusBar
-- that compares it with the (secret) health, and the ratio learned from the damage meter.
local ex = GB.modules.GearboxExecute
local EX = ns.Test.ExecuteIcon
check(ex and ex.category == "combat" and ex.defaults.enabled == true and ex.perCharacter.ratios,
  "execute: registered, on by default, ratios per character")

-- Reading descriptions.
local P = EX.Parse
check(P("Hurls a hammer that strikes an enemy for 316 to 348 Holy damage. Only usable on enemies that have 20% or less health.") == 316,
  "execute: a range's low end, not the 20%")
check(P("Instantly blasts the target for 1,020 to 1,100 Shadow damage.") == 1020, "execute: thousands separators")
local low, per = P("Attempt to finish off a wounded foe, causing 600 damage and converting each extra point of rage into 15 additional damage.")
check(low == 600 and per == 15, "execute: Execute's base and damage per extra rage")
local evis = "Finishing move that causes damage per combo point:\n 1 point  : 224-332 damage\n 2 points: 394-502 damage\n 3 points: 564-672 damage\n 4 points: 734-842 damage\n 5 points: 904-1012 damage"
check(P(evis, 3) == 564 and P(evis, 9) == 904 and P(evis) == 224, "execute: a finisher's row for the combo points")
check(P("Schleudert einen Hammer, der 316 bis 348 Heiligschaden verursacht.") == 316, "execute: a range in another language")
check(P(nil) == nil and P("No numbers here.") == nil, "execute: nothing to read, no hit")

-- A warrior who knows Execute ranks 1 and 3 (Forever numbers ranks its own way: rank 3 is 20660).
function UnitClass() return "Warrior", "WARRIOR" end
BOOK = { { id = 5308, name = "Execute", sub = "Rank 1" }, { id = 20660, name = "Execute", sub = "Rank 3" },
  { id = 20662, name = "Execute", sub = "Rank 2" } }
for _, b in ipairs(BOOK) do SPELLNAMES[b.id] = b.name end
local DESC = { [20660] = "Attempt to finish off a wounded foe, causing 600 damage and converting each extra point of rage into 15 additional damage." }
C_Spell.GetSpellDescription = function(id) return DESC[id] end
local oldCost = C_Spell.GetSpellPowerCost
C_Spell.GetSpellPowerCost = function(id) if id == 20660 then return { { type = 1, cost = 15 } } end return oldCost(id) end
USABLE = true
C_Spell.IsSpellUsable = function() return USABLE end
RAGE = 40
function UnitPower(_, kind) if kind == 1 then return RAGE end return 0 end
HEALTH = 2000
function UnitHealth() return HEALTH end
ATTACKABLE.target = true
disable(ex); enable(ex)
local frame, bar = EX.Frames()
check(frame and bar and bar._parent == frame.inner, "execute: the icon's frame and its bar")
-- 600 + (40 - 15) x 15 = 975, times 0.65 for a melee hit until a fight teaches better.
check(frame._shown and bar._max == 2000 and math.abs(bar._value - 975 * 0.65) < 1e-6,
  "execute: best rank's hit against the target's health, compared by the bar (" .. tostring(bar._value) .. ")")
local secretHealth = {}; SECRET[secretHealth] = true
HEALTH = secretHealth; fire("UNIT_HEALTH", "target"); runUntil(now + 0.1)
check(bar._max == secretHealth and frame._shown, "execute: secret health only passed on to the bar")
HEALTH = 2000
USABLE = false; fire("SPELL_UPDATE_USABLE"); runUntil(now + 0.1); check(not frame._shown, "execute: hidden while it can't be cast")
USABLE = true; ATTACKABLE.target = nil; fire("PLAYER_TARGET_CHANGED"); check(not frame._shown, "execute: no attackable target, no icon")
ATTACKABLE.target = true; fire("PLAYER_TARGET_CHANGED"); check(frame._shown, "execute: back for an enemy")

-- A burst of health, power and usability changes: one update; a new description is read at once.
do
  local reads, get, text = 0, C_Spell.GetSpellDescription, DESC[20660]
  C_Spell.GetSpellDescription = function(id) reads = reads + 1; return get(id) end
  for _ = 1, 10 do fire("UNIT_HEALTH", "target"); fire("UNIT_POWER_FREQUENT", "player"); fire("SPELL_UPDATE_USABLE") end
  runUntil(now + 0.1); check(reads == 1, "execute: a burst of changes updates once (" .. reads .. ")")
  RAGE = 50; fire("UNIT_POWER_FREQUENT", "player"); runUntil(now + 0.1)
  check(math.abs(bar._value - 1125 * 0.65) < 1e-6, "execute: the same description, more rage: a bigger hit")
  DESC[20660] = text:gsub("600", "700"); fire("UNIT_POWER_FREQUENT", "player"); runUntil(now + 0.1)
  check(math.abs(bar._value - 1225 * 0.65) < 1e-6, "execute: a changed description is read again")
  local hidden = {}; SECRET[hidden] = true; DESC[20660] = hidden; fire("UNIT_HEALTH", "target"); runUntil(now + 0.1)
  check(not frame._shown, "execute: a secret description, no icon and no error")
  DESC[20660], RAGE = text, 40; fire("UNIT_POWER_FREQUENT", "player"); runUntil(now + 0.1)
  C_Spell.GetSpellDescription = get
end

-- Learning: two casts estimated at 975 each, the meter says 2340 after the fight, no crits: 1.2.
function GetCritChance() return 0 end
Enum.DamageMeterSessionType = { Current = 1 }; Enum.DamageMeterType = { DamageDone = 0 }
C_DamageMeter.GetCombatSessionSourceFromType = function()
  return { combatSpells = { { spellID = 20660, totalAmount = 2340 }, { spellID = 78, totalAmount = 500 } } }
end
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g1", 20660); fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g2", 20660)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g3", 78)
fire("PLAYER_REGEN_ENABLED")
check(ex.db.ratios[20660] and math.abs(ex.db.ratios[20660].ratio - 1.2) < 1e-6 and ex.db.ratios[20660].weight == 2,
  "execute: the damage meter teaches the ratio")
fire("UNIT_POWER_FREQUENT", "player"); runUntil(now + 0.1)
check(math.abs(bar._value - 975 * 1.2) < 1e-6, "execute: the learned ratio is used")
-- A fight whose total is way off (another spell mixed in) teaches nothing.
C_DamageMeter.GetCombatSessionSourceFromType = function() return { combatSpells = { { spellID = 20660, totalAmount = 9000 } } } end
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g4", 20660); fire("PLAYER_REGEN_ENABLED")
check(math.abs(ex.db.ratios[20660].ratio - 1.2) < 1e-6, "execute: an implausible fight is ignored")
-- The meter not ready yet: tried again a moment later.
local ready = false
C_DamageMeter.GetCombatSessionSourceFromType = function()
  if not ready then return nil end
  return { combatSpells = { { spellID = 20660, totalAmount = 1170 } } }
end
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g5", 20660); fire("PLAYER_REGEN_ENABLED")
ready = true; runTimers()
check(ex.db.ratios[20660].weight == 3, "execute: waits for the damage meter")

-- Edit Mode shows the icon in full.
local reg = EDITREG.GearboxExecute
check(reg and reg.frame == frame, "execute: placed in Edit Mode")
ATTACKABLE.target = nil; fire("PLAYER_TARGET_CHANGED")
reg.sample(true); check(frame._shown and bar._value == 1 and bar._max == 1, "execute: Edit Mode sample")
reg.sample(false); check(not frame._shown, "execute: sample gone after Edit Mode")
disable(ex); check(not frame._shown, "execute: off hides it")
reg.sample(true); check(not frame._shown, "execute: and Edit Mode doesn't bring it back"); reg.sample(false)

ex.db.ratios = {}
function UnitClass() return "Hunter", "HUNTER" end
C_Spell.GetSpellPowerCost = oldCost
