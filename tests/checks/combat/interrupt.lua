-- Interrupt Alert.
local m = GB.modules.ExtrasInterruptAlert
check(m and m.category == "combat" and m.enabled and m.title, "interrupt alert: registered, on its page, on and titled")

local ia = EDITREG.ExtrasInterruptAlert
check(ia and ia.frame and ia.apply and ia.sample, "interrupt alert: in Edit Mode")
ia.frame._shown = false; CASTING = nil; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 8042); runTimers()
check(not ia.frame._shown, "interrupt alert: Earth Shock on a target that isn't casting is just damage")
CASTING = { "Fireball" } -- the target is casting from here on
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766)
fire("UNIT_SPELLCAST_INTERRUPTED", "target", "g2", 999, "Player-6942-009F6795")
runTimers()
check(not ia.frame._shown, "interrupt alert: quiet when the kick interrupted")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766)
fire("UNIT_SPELLCAST_INTERRUPTED", "target", "g2", 999, "Player-OTHER")
C_Timer.After(0.15, function() SHOWN_AT = ia.frame._shown end); runTimers()
check(SHOWN_AT == true, "interrupt alert: shows when the kick stopped nothing (someone else's interrupt doesn't count)")
fire("UNIT_SPELLCAST_SUCCEEDED", "pet", "g", 19244); C_Timer.After(0.15, function() SHOWN_AT = ia.frame._shown end)
ia.frame._shown = false; runTimers(); check(SHOWN_AT == true, "interrupt alert: felhunter's Spell Lock counts")
ia.frame._shown = false; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 2643); runTimers()
check(not ia.frame._shown, "interrupt alert: other spells ignored")
-- A chosen sound.
local iam = GB.modules.ExtrasInterruptAlert
SOUNDKIT = SOUNDKIT or {}; SOUNDKIT.RAID_WARNING = SOUNDKIT.RAID_WARNING or 8959
check(iam.db.playSound == false and iam.db.sound == "warning", "interrupt alert: silent by default, Raid Warning chosen for when it's on")
iam.db.playSound = true; iam.db.sound = "warning"; SOUNDS = {}
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766); C_Timer.After(0.15, function() end); runTimers()
check(SOUNDS[1] == SOUNDKIT.RAID_WARNING, "interrupt alert: plays the chosen sound")
iam.db.playSound = false; SOUNDS = {}
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766); runTimers(); check(#SOUNDS == 0, "interrupt alert: no sound with Sound off")
SOUNDS = {}; ns.SetOption(iam, "sound", "warning"); check(#SOUNDS == 1, "interrupt alert: picking a sound plays it")
-- By number, as in Forever's SoundKitConstants: a name it doesn't have would be silent.
for _, pick in ipairs({ { "alarm", 12889 }, { "error", 47355 }, { "warning", 8959 } }) do
  SOUNDS = {}; ns.SetOption(iam, "sound", pick[1])
  check(#SOUNDS == 1 and SOUNDS[1] == pick[2], "interrupt alert: the sound " .. pick[1] .. " is one Forever has")
end
-- The old single dropdown: a saved None turns Sound off, a saved sound turns it on; once.
ForeverGearboxDB.imported.InterruptAlertSound = nil; iam.db.sound = "none"; iam.db.playSound = true
disable(iam); enable(iam)
check(iam.db.playSound == false and iam.db.sound == "warning", "interrupt alert: an old None becomes Sound off")
ForeverGearboxDB.imported.InterruptAlertSound = nil; iam.db.sound = "alarm"; iam.db.playSound = false
disable(iam); enable(iam)
check(iam.db.playSound == true and iam.db.sound == "alarm", "interrupt alert: an old chosen sound becomes Sound on")
iam.db.playSound = false; disable(iam); enable(iam)
check(iam.db.playSound == false, "interrupt alert: and only once")
-- Only the target we kicked counts, and a channel that just ends (no one named) isn't an interrupt.
local guidOf = UnitGUID; UnitGUID = function(u) if u == "nameplate3" then return "Creature-OTHER" end return guidOf(u) end
ia.frame._shown = false; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766)
fire("UNIT_SPELLCAST_INTERRUPTED", "nameplate3", "g3", 999, "Player-6942-009F6795")
C_Timer.After(0.15, function() SHOWN_AT = ia.frame._shown end); runTimers()
check(SHOWN_AT == true, "interrupt alert: another unit's cast stopping doesn't count as ours")
ia.frame._shown = false; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766)
fire("UNIT_SPELLCAST_CHANNEL_STOP", "target", "g4", 999, nil)
C_Timer.After(0.15, function() SHOWN_AT = ia.frame._shown end); runTimers()
check(SHOWN_AT == true, "interrupt alert: a channel ending by itself doesn't count")
ia.frame._shown = false; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1766)
fire("UNIT_SPELLCAST_INTERRUPTED", "target", "g5", 999, nil); runTimers()
check(not ia.frame._shown, "interrupt alert: an interrupt that names no one is ours")
UnitGUID = guidOf; ia.frame._shown = false; CASTING = nil
