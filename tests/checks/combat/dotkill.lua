-- DoT Kill Prediction: damage over time read from descriptions by the numbers, the damage left
-- shaded on the target's health bar and compared with its (secret) health, the ratio learned.
local dk = GB.modules.GearboxDotKill
local DK = ns.Test.DotKill
check(dk and dk.category == "combat" and dk.enabled and dk.perCharacter.ratios, "dotkill: registered, on, ratios per character")
local pressed, why = pcall(dk.actions[1].fn)
check(pressed, "dotkill: the Test button on its page runs" .. (pressed and "" or (": " .. tostring(why))))

-- Descriptions, as the client renders them.
local P = DK.Parse
check(P("Corrupts the target, causing 40 Shadow damage over 12 sec.", 12) == 40, "dotkill: Corruption's damage")
local dot, direct = P("Burns the enemy for 11 Fire damage and then an additional 20 Fire damage over 15 sec.", 15)
check(dot == 20 and direct == 11, "dotkill: Immolate's damage over time and initial hit")
check(P("The enemy target is swarmed by insects, decreasing their chance to hit with attacks by 2% and causing 66 Nature damage over 12 sec.", 12) == 66
  and select(2, P("... by 2% and causing 66 Nature damage over 12 sec.", 12)) == 0, "dotkill: percentages aren't damage")
check(P("Transfers 15 health from the target to the caster every 3 sec.  Lasts 30 sec.", 30, 18265) == 150, "dotkill: Siphon Life by its ticks")
check(P("Verursacht 1.020 Schattenschaden über 18 Sek.", 18) == 1020, "dotkill: another language, by the numbers")
check(P("Strikes at an enemy.", 10) == nil and P(nil, 10) == nil, "dotkill: no damage, nothing")

-- A target with Corruption (40 over 12 s), 6 s left, and Immolate (20 over 15 s), 15 s left.
local DESC = { [172] = "Corrupts the target, causing 40 Shadow damage over 12 sec.",
  [348] = "Burns the enemy for 11 Fire damage and then an additional 20 Fire damage over 15 sec." }
SPELLNAMES[172], SPELLNAMES[348] = "Corruption", "Immolate"
local oldDesc, oldAuras = C_Spell.GetSpellDescription, C_UnitAuras.GetUnitAuras
C_Spell.GetSpellDescription = function(id) return DESC[id] end
local TAURAS = {}
C_UnitAuras.GetUnitAuras = function(unit) if unit == "target" then return TAURAS end return {} end
local healthBar = mock(); healthBar._shown = true; healthBar._level = 4
healthBar:GetStatusBarTexture()._atlas = "UI-HUD-UnitFrame-Target-PortraitOn-Bar-Health-Status"
TargetFrame = mock(); TargetFrame._shown = true
TargetFrame.TargetFrameContent = { TargetFrameContentMain = { HealthBarsContainer = { HealthBar = healthBar } } }
local oldHealth, oldAttack = UnitHealth, UnitCanAttack
local HEALTH = 50
function UnitHealth() return HEALTH end
function UnitCanAttack() return true end
local oldGUID = UnitGUID
function UnitGUID(u) if u == "target" then return "Creature-1" end return oldGUID(u) end

TAURAS[1] = { spellId = 172, auraInstanceID = 11, duration = 12, expirationTime = now + 6 }
TAURAS[2] = { spellId = 348, auraInstanceID = 12, duration = 15, expirationTime = now + 15 }
fire("PLAYER_TARGET_CHANGED")
check(math.abs(DK.Left() - 40) < 1e-6, "dotkill: half of Corruption and all of Immolate's ticks left (" .. DK.Left() .. ")")
local d = DK.Displays.frame
check(d and d.holder._shown and d.shade._max == 50 and math.abs(d.shade._value - 40) < 1e-6 and d.skullBar._max == 50,
  "dotkill: shaded on the target frame against its health")
local secret = {}; SECRET[secret] = true
HEALTH = secret; fire("UNIT_HEALTH", "target")
check(d.shade._max == secret and d.holder._shown, "dotkill: secret health only handed to the bars")
HEALTH = 30

-- Corruption ends early (the mob was dispelled, or died): its share that ran counts.
local start = now
now = now + 3; table.remove(TAURAS, 1); fire("UNIT_AURA", "target")
check(math.abs(DK.Left() - 20 * 12 / 15) < 1e-6, "dotkill: a gone aura stops counting")
now = now + 12; TAURAS = {}; fire("UNIT_AURA", "target")
check(not d.holder._shown, "dotkill: nothing left, nothing shown")

-- After the fight the meter says 60 for Corruption (estimated 40 x 9/12 = 30): ratio 2.
Enum.DamageMeterSessionType = { Current = 1 }; Enum.DamageMeterType = { DamageDone = 0 }
local oldMeter = C_DamageMeter.GetCombatSessionSourceFromType
C_DamageMeter.GetCombatSessionSourceFromType = function()
  return { combatSpells = { { spellID = 172, totalAmount = 60 }, { spellID = 348, totalAmount = 31 } } }
end
fire("PLAYER_REGEN_ENABLED")
check(dk.db.ratios.Corruption and math.abs(dk.db.ratios.Corruption.ratio - 2) < 1e-6, "dotkill: the meter teaches Corruption's ratio")
check(dk.db.ratios.Immolate and math.abs(dk.db.ratios.Immolate.ratio - 1) < 1e-6, "dotkill: Immolate's (ticks and hit, 31)")

-- With the ratio: 40 x 2 > 50 health -> the bar is full, the skull shows.
TAURAS = { { spellId = 172, auraInstanceID = 21, duration = 12, expirationTime = now + 12 } }
HEALTH = 50; fire("UNIT_AURA", "target")
check(math.abs(d.skullBar._value - 80) < 1e-6 and d.skullBar._value >= d.skullBar._max, "dotkill: learned ratio used; enough to kill")
-- A target switch with the DoT still running keeps that spell out of the fight's learning.
function UnitGUID(u) if u == "target" then return "Creature-2" end return oldGUID(u) end
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
check(not d.holder._shown, "dotkill: a new target without DoTs shows nothing")
fire("PLAYER_REGEN_ENABLED")
check(dk.db.ratios.Corruption.weight == 1, "dotkill: a DoT lost from sight teaches nothing")

-- Auras restricted (reading would raise): nothing read, a cast is timed from the duration seen before.
local oldSecrets = C_Secrets
C_Secrets = { ShouldAurasBeSecret = function() return true end }
C_UnitAuras.GetUnitAuras = function() error("RequiresUnitAuraAccess") end
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
dk.db.durations = {} -- nothing seen before: the game's tables give 12 s
check(ns.DotDurations and ns.DotDurations[172] == 12 and ns.DotDurations[348] == 15, "dotkill: durations from the game's tables")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c1", 172)
check(math.abs(DK.Left() - 40 * 2) < 1e-6 and d.holder._shown, "dotkill: auras restricted: timed from the cast, no aura read")
now = now + 6; fire("UNIT_AURA", "target")
check(math.abs(DK.Left() - 40) < 1e-6, "dotkill: counts down without reading the aura")
-- A cast at another mob (a [@focus] or mouseover macro) doesn't count on the target.
local oldName = UnitName
function UnitName(u) if u == "target" then return "Rotting Dead" end return oldName(u) end
fire("UNIT_SPELLCAST_SENT", "player", "Ravaged Corpse", "c2", 348)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c2", 348)
check(math.abs(DK.Left() - 40) < 1e-6, "dotkill: a cast sent to another mob isn't counted on the target")
fire("UNIT_SPELLCAST_SENT", "player", "Rotting Dead", "c3", 348)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c3", 348)
check(math.abs(DK.Left() - 60) < 1e-6, "dotkill: one sent to the target is")
UnitName = oldName
check(d.shade._level == healthBar._level and d.holder._level == healthBar._level,
  "dotkill: the tint at the health bar's own level, under its border and name")
check(d.edge and d.edge._texture == "Interface\\RaidFrame\\Absorb-Edge" and d.edge._w == 8 and d.shade._reverse ~= false
  and d.shade._sbt == "UI-HUD-UnitFrame-Target-PortraitOn-Bar-Health-Status", "dotkill: the health bar's own texture in purple, Blizzard's edge shadow where the damage starts")
local oldDead = UnitIsDead
function UnitIsDead() return true end
fire("UNIT_HEALTH", "target")
check(not d.holder._shown and DK.Left() == 0, "dotkill: the target died: nothing left")
UnitIsDead = oldDead
C_Secrets = oldSecrets
C_UnitAuras.GetUnitAuras = function(unit) if unit == "target" then return TAURAS end return {} end

-- A channel (Mind Flay 30 over 3 s, base): counted while channelled, by its own times.
SPELLNAMES[15407] = "Mind Flay"; DESC[15407] = "Assault the target's mind with Shadow energy, causing 30 Shadow damage over 3 sec  and slowing their movement speed by 50%."
local oldChannel = UnitChannelInfo
local CH = { "Mind Flay", "", 1, now * 1000, (now + 3) * 1000, false, false, 15407 }
function UnitChannelInfo() return unpack(CH) end
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
fire("UNIT_SPELLCAST_CHANNEL_START", "player")
check(math.abs(DK.Left() - 30) < 1e-6, "dotkill: a damage channel counts (" .. DK.Left() .. ")")
now = now + 1; CH[5] = (now + 3) * 1000; fire("UNIT_SPELLCAST_CHANNEL_UPDATE", "player")
check(math.abs(DK.Left() - 30 * 3 / 4) < 1e-6, "dotkill: pushback stretches it, the total stays")
fire("UNIT_SPELLCAST_CHANNEL_STOP", "player")
check(DK.Left() == 0 and not d.holder._shown, "dotkill: stopping the channel ends it")
UnitChannelInfo = oldChannel

-- Troubleshooting Log: nothing while off; on, aura access and hits counted, DoTs and outcomes listed.
local tm = GB.modules.GearboxTroubleshoot
check(tm and not tm.enabled and not ns.Kit.Logging() and ForeverGearboxDB.troubleshoot == nil,
  "troubleshoot: off by default, nothing kept")
fire("UNIT_COMBAT", "target", "WOUND", "", 12, 32)
check(ForeverGearboxDB.troubleshoot == nil, "troubleshoot: nothing noted while off")
enable(tm)
local TL = ns.Test.Diagnostics.LogData()
check(TL and TL.modules and TL.class and ns.Kit.PerfOn(), "troubleshoot: on, a fresh log with the profile running")
TAURAS = { { spellId = 172, auraInstanceID = 40, duration = 12, expirationTime = now + 12 } }
fire("UNIT_AURA", "target")
local keepSecrets = C_Secrets
C_Secrets = { ShouldAurasBeSecret = function() return true end }
COMBAT = true; fire("UNIT_AURA", "target"); COMBAT = false
C_Secrets = keepSecrets
fire("UNIT_SPELLCAST_SENT", "player", "", "c9", 348)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c9", 348)
local DL = TL.modules.GearboxDotKill
check(DL and DL.counts.aurasReadable > 0 and DL.counts.aurasHiddenInCombat > 0 and #DL.dots > 0 and DL.dots[1].estimate
  and DL.dots[1].t and DL.dots[1].combat ~= nil, "troubleshoot: DoT Kill Prediction counts aura access and lists its DoTs")
local hidden = {}; SECRET[hidden] = true
fire("UNIT_COMBAT", "target", "WOUND", "", 12, 32)
fire("UNIT_COMBAT", "target", "WOUND", "", hidden, 32)
check(DL.counts.hitsReadable == 1 and DL.counts.hitsSecret == 1, "troubleshoot: hits counted readable or secret, no amount kept")
local oldDead2 = UnitIsDead
function UnitIsDead(u) return u == "target" end
fire("UNIT_HEALTH", "target")
UnitIsDead = oldDead2
local oc = DL.outcomes and DL.outcomes[#DL.outcomes]
check(oc and oc.how == "died" and type(oc.mob) == "string", "troubleshoot: a fight's outcome noted (" .. tostring(oc and oc.how) .. ")")

-- /dotkill test: the skull in full on the target for a few seconds, whatever is tracked.
local oldExists = UnitExists
function UnitExists(u) if u == "target" then return true end return oldExists(u) end
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
SlashCmdList.FGBDOTKILL("test")
check(d.holder._shown and d.skullBar._value == 1 and d.skullBar._max == 1 and log[#log]:find("5 seconds", 1, true),
  "dotkill: /dotkill test shows the skull")
fire("UNIT_HEALTH", "target")
check(d.holder._shown, "dotkill: the test isn't cleared by the next update")
UnitExists = oldExists
runTimers()
check(not d.holder._shown, "dotkill: and goes after its seconds")
-- The skull bar is laid out from secret health: the game blocks measuring it, so nothing may.
local fill = d.skullBar:GetStatusBarTexture()
local function blocked() error("Can't measure restricted regions") end
fill.GetRight, d.window.GetRight = blocked, blocked
TAURAS = { { spellId = 172, auraInstanceID = 50, duration = 12, expirationTime = now + 12 } }
fire("PLAYER_TARGET_CHANGED")
HEALTH = 30; fire("UNIT_HEALTH", "target")
check(d.holder._shown and d.skullBar._max == 30, "troubleshoot: with the log on, the skull bar is drawn and never measured")
fill.GetRight, d.window.GetRight = nil, nil
check(type(oc.mostLeft) == "number" and oc.skull == nil, "troubleshoot: an outcome keeps the most DoT damage shown, no skull guess")
fire("PLAYER_LOGOUT")
check(TL.timing and TL.timing.list and TL.timing.seconds, "troubleshoot: timings saved at logout")
disable(tm)
fire("UNIT_COMBAT", "target", "WOUND", "", 12, 32)
check(ForeverGearboxDB.troubleshoot == nil and not ns.Kit.Logging() and not ns.Kit.PerfOn(),
  "troubleshoot: turned off, it stops, the profile stops and the log is deleted")

-- Every class: only an enemy, and only damage over time.
check(ns.DotDurations[589] and ns.DotDurations[1978] and ns.DotDurations[8921] and ns.DotDurations[772]
  and not ns.DotDurations[139] and not ns.DotDurations[774] and not ns.DotDurations[3034] and not ns.DotDurations[1949],
  "dotkill: durations for every class's DoTs (Pain, Serpent Sting, Moonfire, Rend), none for heals, mana drains or Hellfire")
function UnitCanAttack() return false end
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
fire("UNIT_SPELLCAST_SENT", "player", "", "f1", 172)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "f1", 172)
check(DK.Left() == 0 and not d.holder._shown, "dotkill: nothing on a friendly target")
function UnitCanAttack() return true end
fire("PLAYER_TARGET_CHANGED")

-- Review fixes: a recast while auras are hidden replaces the running DoT (not added twice); an aura
-- that is the channel isn't counted again; the skull stays above the target frame's art.
local keepS = C_Secrets
TAURAS = { { spellId = 172, auraInstanceID = 60, duration = 12, expirationTime = now + 12 } }
fire("PLAYER_TARGET_CHANGED")
local before = DK.Left()
C_Secrets = { ShouldAurasBeSecret = function() return true end }
fire("UNIT_SPELLCAST_SENT", "player", "", "r1", 172)
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "r1", 172)
check(math.abs(DK.Left() - before) < 1e-6, "dotkill: a recast in combat replaces the running DoT, not doubles it (" .. DK.Left() .. ")")
C_Secrets = keepS
check(d.window._strata == "HIGH", "dotkill: the skull window is set HIGH when placed, after the holder")
local keepCh = UnitChannelInfo
function UnitChannelInfo() return "Mind Flay", "", 1, now * 1000, (now + 3) * 1000, false, false, 15407 end
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
fire("UNIT_SPELLCAST_CHANNEL_START", "player")
TAURAS = { { spellId = 15407, auraInstanceID = 61, duration = 3, expirationTime = now + 3 } }
fire("UNIT_AURA", "target")
check(math.abs(DK.Left() - 30) < 1e-6, "dotkill: a channel's own aura isn't counted on top of it (" .. DK.Left() .. ")")
fire("UNIT_SPELLCAST_CHANNEL_STOP", "player")
UnitChannelInfo = keepCh

-- A mob that dies after its DoTs ran out is "died", not "switched" when the next one is targeted.
enable(tm)
TAURAS = {}; fire("PLAYER_TARGET_CHANGED")
fire("UNIT_SPELLCAST_SENT", "player", "", "d1", 172)
C_Secrets = { ShouldAurasBeSecret = function() return true end }
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "d1", 172)
C_Secrets = keepS
now = now + 13; runTimers(); fire("UNIT_AURA", "target") -- Corruption's 12 s are over
local keepDead = UnitIsDead
function UnitIsDead(u) return u == "target" end
fire("UNIT_HEALTH", "target")
UnitIsDead = keepDead
local outs = ns.Test.Diagnostics.LogData().modules.GearboxDotKill.outcomes
check(outs[#outs].how == "died", "dotkill: a death after the DoTs ran out still counts as died (" .. tostring(outs[#outs].how) .. ")")
fire("PLAYER_TARGET_CHANGED")
check(outs[#outs].how == "died", "dotkill: and targeting the next mob adds no 'switched'")
disable(tm)

-- Turned off for the target frame: only plates (none here).
ns.SetOption(dk, "targetFrame", false)
function UnitGUID(u) if u == "target" then return "Creature-1" end return oldGUID(u) end
TAURAS = { { spellId = 172, auraInstanceID = 31, duration = 12, expirationTime = now + 12 } }
fire("PLAYER_TARGET_CHANGED")
check(not d.holder._shown, "dotkill: target frame option off")
ns.SetOption(dk, "targetFrame", true)

disable(dk)
dk.db.ratios = {}; dk.db.durations = {}
C_Spell.GetSpellDescription, C_UnitAuras.GetUnitAuras = oldDesc, oldAuras
UnitHealth, UnitCanAttack, UnitGUID = oldHealth, oldAttack, oldGUID
C_DamageMeter.GetCombatSessionSourceFromType = oldMeter
TargetFrame = nil
