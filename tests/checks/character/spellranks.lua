-- Best Spell Rank: a new rank replaces lower ones on the bars, not on login, after combat, not with a busy cursor.
local sr = GB.modules.GearboxSpellRanks
check(sr and sr.category == "character" and sr.defaults.enabled == false, "ranks: registered, off by default")

-- The spellbook (stubs/game.lua reads BOOK); action slots; the cursor.
BOOK = { { id = 133, name = "Fireball", sub = "Rank 1" }, { id = 168, name = "Frost Armor", sub = "Rank 1" } }
local RANKNAMES = { [133] = "Fireball", [143] = "Fireball", [145] = "Fireball", [3140] = "Fireball", [168] = "Frost Armor" }
local RANKS = { [133] = "Rank 1", [143] = "Rank 2", [145] = "Rank 3", [3140] = "Rank 4", [168] = "Rank 1" }
for id, name in pairs(RANKNAMES) do SPELLNAMES[id] = name end
C_Spell.GetSpellSubtext = function(id) return RANKS[id] end
ACTIONS = { [1] = { "spell", 133 }, [5] = { "spell", 133 }, [7] = { "spell", 168 }, [9] = { "macro", 3 },
  [145] = { "spell", 133 }, [180] = { "spell", 133 } }
function GetActionInfo(slot) local a = ACTIONS[slot]; if a then return a[1], a[2] end end
local cursor, busy, placed = nil, false, 0
C_Spell.PickupSpell = function(id) cursor = id end
function PlaceAction(slot) assert(not COMBAT, "PlaceAction in combat"); ACTIONS[slot] = { "spell", cursor }; placed = placed + 1 end
function ClearCursor() cursor = nil end
local oldCursor = GetCursorInfo
function GetCursorInfo() if busy then return "item", 6948 end end

local function slot(i) return ACTIONS[i] and ACTIONS[i][2] end
local function learn(id) BOOK[#BOOK + 1] = { id = id, name = RANKNAMES[id], sub = RANKS[id] } end

disable(sr); enable(sr)
check(placed == 0 and slot(1) == 133, "ranks: nothing changes when turned on (the bars as they are)")

learn(143); fire("LEARNED_SPELL_IN_SKILL_LINE", 143, 1, false); runUntil(now + 1)
check(slot(1) == 143 and slot(5) == 143 and slot(145) == 143 and slot(180) == 143 and placed == 4, "ranks: a new rank replaces the lower one on every button")
check(slot(7) == 168 and ACTIONS[9][1] == "macro", "ranks: other spells and macros stay")
local said = log[#log] or ""
check(said:find("Fireball", 1, true) and said:find("4 buttons", 1, true), "ranks: says what changed: " .. said)

ACTIONS[5] = { "spell", 133 } -- the player puts rank 1 back on purpose
ns.Test.SpellRanks.Update()
check(slot(5) == 133, "ranks: a lower rank put back by hand stays")
disable(sr); enable(sr)
check(slot(5) == 133, "ranks: and stays across a login")

COMBAT = true
learn(145); ns.Test.SpellRanks.Update()
check(slot(1) == 143, "ranks: nothing in combat")
COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED")
check(slot(1) == 145, "ranks: done when combat ends")
check(slot(5) == 133, "ranks: a rank 1 kept on purpose stays when the next rank is learned")

busy = true
learn(3140); ns.Test.SpellRanks.Update()
check(slot(1) == 145, "ranks: not while the cursor holds something")
busy = false; runUntil(now + 1.5)
check(slot(1) == 3140, "ranks: looked at again once the cursor is free")

-- The best rank's text loads late: until then a rank 1 must not pass for the best.
disable(sr)
local unloaded, wanted = { [3140] = true }, {}
local oldCached, oldLoad, oldSub = C_Spell.IsSpellDataCached, C_Spell.RequestLoadSpellData, C_Spell.GetSpellSubtext
C_Spell.IsSpellDataCached = function(id) return not unloaded[id] end
C_Spell.RequestLoadSpellData = function(id) wanted[#wanted + 1] = id end
C_Spell.GetSpellSubtext = function(id) if not unloaded[id] then return RANKS[id] end end
BOOK = { { id = 133, name = "Fireball", sub = "Rank 1" }, { id = 3140, name = "Fireball" } }
ACTIONS = { [1] = { "spell", 3140 }, [5] = { "spell", 133 } }
placed = 0; enable(sr); ns.Test.SpellRanks.Update()
check(#wanted == 1 and wanted[1] == 3140, "ranks: a rank not loaded yet is asked for, once")
fire("SPELL_DATA_LOAD_RESULT", 3140, false); runUntil(now + 1)
check(#wanted == 1, "ranks: and not again when it fails to load")
unloaded[3140] = nil; fire("SPELL_DATA_LOAD_RESULT", 3140, true); runUntil(now + 1); ns.Test.SpellRanks.Update()
check(slot(5) == 133 and placed == 0, "ranks: a rank 1 kept on purpose stays when the best rank loads late")
-- Learned while its text isn't loaded: put on the bars once it is.
RANKS[8400], RANKNAMES[8400], SPELLNAMES[8400] = "Rank 5", "Fireball", "Fireball"
unloaded[8400] = true; BOOK[#BOOK + 1] = { id = 8400, name = "Fireball" }
fire("LEARNED_SPELL_IN_SKILL_LINE", 8400, 1, false); runUntil(now + 1)
check(slot(1) == 3140, "ranks: a new rank waits for its text")
unloaded[8400] = nil; fire("SPELL_DATA_LOAD_RESULT", 8400, true); runUntil(now + 1)
check(slot(1) == 8400 and slot(5) == 133, "ranks: and then replaces the previous best only")
C_Spell.IsSpellDataCached, C_Spell.RequestLoadSpellData, C_Spell.GetSpellSubtext = oldCached, oldLoad, oldSub

disable(sr)
GetCursorInfo = oldCursor
