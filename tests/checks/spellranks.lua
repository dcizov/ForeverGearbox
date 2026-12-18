-- Best Spell Rank: a new rank replaces lower ones on the bars, not on login, after combat, not with a busy cursor.
local sr = GB.modules.GearboxSpellRanks
check(sr and sr.category == "character" and sr.defaults.enabled == false, "ranks: registered, off by default")

-- A spellbook of one skill line; action slots; the cursor.
BOOK = { { id = 133, name = "Fireball", sub = "Rank 1" }, { id = 168, name = "Frost Armor", sub = "Rank 1" } }
C_SpellBook.GetNumSpellBookSkillLines = function() return 1 end
C_SpellBook.GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #BOOK } end
C_SpellBook.GetSpellBookItemInfo = function(i)
  local b = BOOK[i]; if b then return { itemType = 1, spellID = b.id, name = b.name, subName = b.sub, isPassive = false } end end
local RANKNAMES = { [133] = "Fireball", [143] = "Fireball", [145] = "Fireball", [3140] = "Fireball", [168] = "Frost Armor" }
local RANKS = { [133] = "Rank 1", [143] = "Rank 2", [145] = "Rank 3", [3140] = "Rank 4", [168] = "Rank 1" }
for id, name in pairs(RANKNAMES) do SPELLNAMES[id] = name end
C_Spell.GetSpellSubtext = function(id) return RANKS[id] end
ACTIONS = { [1] = { "spell", 133 }, [5] = { "spell", 133 }, [7] = { "spell", 168 }, [9] = { "macro", 3 } }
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
check(slot(1) == 143 and slot(5) == 143 and placed == 2, "ranks: a new rank replaces the lower one on every button")
check(slot(7) == 168 and ACTIONS[9][1] == "macro", "ranks: other spells and macros stay")
local said = log[#log] or ""
check(said:find("Fireball", 1, true) and said:find("2 buttons", 1, true), "ranks: says what changed: " .. said)

ACTIONS[5] = { "spell", 133 } -- the player puts rank 1 back on purpose
sr.Update()
check(slot(5) == 133, "ranks: a lower rank put back by hand stays")
disable(sr); enable(sr)
check(slot(5) == 133, "ranks: and stays across a login")

COMBAT = true
learn(145); sr.Update()
check(slot(1) == 143, "ranks: nothing in combat")
COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED")
check(slot(1) == 145, "ranks: done when combat ends")
check(slot(5) == 133, "ranks: a rank 1 kept on purpose stays when the next rank is learned")

busy = true
learn(3140); sr.Update()
check(slot(1) == 145, "ranks: not while the cursor holds something")
busy = false; runUntil(now + 1.5)
check(slot(1) == 3140, "ranks: looked at again once the cursor is free")

disable(sr)
GetCursorInfo = oldCursor
