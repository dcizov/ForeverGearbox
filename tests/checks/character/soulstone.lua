-- Soulstone Timer: whose Soulstone it is and how long it lasts, from the cast and the holder's auras.
local st = GB.modules.GearboxSoulstone
local ST = ns.Test.SoulstoneTimer
check(st and st.category == "character" and st.perCharacter.holder and st.perCharacter.ends, "soulstone: registered, kept per character")
check(st:IsAvailable() == false and not st.enabled, "soulstone: idle for a Hunter")

local old = { UnitClass = UnitClass, UnitName = UnitName, IsInGroup = IsInGroup, IsInRaid = IsInRaid, UnitIsVisible = UnitIsVisible,
  aura = C_UnitAuras.GetAuraDataByIndex, secret = C_Secrets.ShouldAurasBeSecret }
local NAMES = { player = { "Corvin", "Ash" }, party1 = { "Mira", "Vale" }, party2 = { "Mira", "Stone" } }
local ON, VISIBLE, HIDDEN = {}, true, false
UnitClass = function() return "Warlock", "WARLOCK" end
UnitName = function(u) local n = NAMES[u]; if n then return n[1], n[2] end end
IsInGroup, IsInRaid = function() return true end, function() return false end
UnitIsVisible = function() return VISIBLE end
C_UnitAuras.GetAuraDataByIndex = function(u, i) return ON[u] and ON[u][i] end
C_Secrets.ShouldAurasBeSecret = function() return HIDDEN end
SPELLNAMES[20707] = "Soulstone Resurrection"
local function stone(left, source)
  return { name = "Soulstone Resurrection", sourceUnit = source or "player", expirationTime = GetTime() + left, duration = 1800 }
end
enable(st)
local frame, label, sweep = ST.Parts()
local START, LENGTH
sweep.SetCooldown = function(_, s, d) START, LENGTH = s, d end
local function left() return START + LENGTH - GetTime() end
check(not frame:IsShown(), "soulstone: nothing before one is used")

HIDDEN = true -- in combat: only the cast tells
fire("UNIT_SPELLCAST_SENT", "player", "Mira Stone", "g1", 20765); fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g1", 20765)
check(frame:IsShown() and label._text == "Mira Stone" and math.abs(left() - 1800) < 1.1, "soulstone: the cast shows the holder and 30 minutes")
runUntil(now + 60); ST.Look()
check(frame:IsShown() and math.abs(left() - 1740) < 1.1, "soulstone: hidden auras change nothing")

HIDDEN = false; ON.party1 = {}; ON.party2 = { stone(1700) }; ST.Look()
check(frame:IsShown() and math.abs(left() - 1700) < 1.1, "soulstone: out of combat the aura gives the exact time, on the right Mira")
VISIBLE = false; ON.party2 = {}; ST.Look(); check(frame:IsShown(), "soulstone: a holder out of sight keeps the time")
VISIBLE = true; disable(st); check(not frame:IsShown(), "soulstone: off hides it")
ON.party2 = { stone(1600) }; enable(st); check(frame:IsShown() and label._text == "Mira Stone", "soulstone: back after a reload")
ON.party2 = { stone(1600, "party1") }; ST.Look(); check(not frame:IsShown(), "soulstone: another Warlock's stone isn't yours")

fire("UNIT_SPELLCAST_SENT", "player", "Corvin", "g2", 20707); fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g2", 20707)
ON.player = {}; ST.Look(); check(frame:IsShown(), "soulstone: an aura not there yet right after the cast isn't lost")
ON.player = { stone(1799) }; ST.Look(); check(label._text == "Corvin Ash", "soulstone: on yourself, by your full name")
ON.player = {}; runUntil(now + 5); ST.Look(); check(not frame:IsShown() and st.db.ends == 0, "soulstone: gone when used or lost")

fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g3", 688); check(not frame:IsShown(), "soulstone: another spell starts nothing")
HIDDEN = true
fire("UNIT_SPELLCAST_SENT", "player", "Mira Vale", "g4", 20707); fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g4", 20707)
runUntil(now + 1802); check(not frame:IsShown(), "soulstone: gone when its time is up")
EDITREG.GearboxSoulstone.sample(true); check(frame:IsShown(), "soulstone: Edit Mode shows a sample")
EDITREG.GearboxSoulstone.sample(false); check(not frame:IsShown(), "soulstone: and takes it away again")

disable(st); st.db.holder, st.db.ends = "", 0
UnitClass, UnitName, IsInGroup, IsInRaid, UnitIsVisible = old.UnitClass, old.UnitName, old.IsInGroup, old.IsInRaid, old.UnitIsVisible
C_UnitAuras.GetAuraDataByIndex, C_Secrets.ShouldAurasBeSecret = old.aura, old.secret
