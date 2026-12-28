-- Buff Reminder: elixirs and flasks you drank, once they run out and another is in the bags.
local br = GB.modules.ExtrasBuffReminder
local Needs = ns.BuffReminder
local AGILITY, MONGOOSE, TITANS, WISDOM, WATER = 11328, 17538, 17626, 17627, 7178 -- spells
local saved, db = { get = C_UnitAuras.GetPlayerAuraBySpellID, inst = INSTANCE, auras = AURAS, bags = {} }, {}
for _, k in ipairs({ "weapons", "food", "class", "pet", "group", "camp", "sleepingBag", "xpFood", "growl", "aspects", "elixirs", "soon" }) do db[k] = br.db[k] end
for _, k in ipairs({ "weapons", "food", "class", "pet", "group" }) do br.db[k] = "never" end
for _, k in ipairs({ "camp", "sleepingBag", "xpFood", "growl", "aspects" }) do br.db[k] = false end
check(db.elixirs == "instance", "elixirs: in dungeons and raids by default")
for _, id in ipairs({ 8949, 13452, 13510, 13511, 5996 }) do saved.bags[id] = BAGS[id] or false; BAGS[id] = 3 end

local on = {} -- spell -> when its buff ends
AURAS = {}
C_UnitAuras.GetPlayerAuraBySpellID = function(id)
  if on[id] and on[id] > now then return { expirationTime = on[id], duration = 3600 } end
end
local function dungeon(inside) INSTANCE = inside and { true, "party", 36 } or { false, "none", 0 } end
local function look()
  local keys, rows = {}, Needs.Wanted()
  for i, row in ipairs(rows) do keys[i] = row.key end
  return table.concat(keys, ","), rows
end
local function drink(spell, seconds) fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", spell); on[spell] = now + (seconds or 3600) end
local function later(seconds) now = now + seconds end
local AG, MO, TI, WI = "elixir" .. AGILITY, "elixir" .. MONGOOSE, "elixir" .. TITANS, "elixir" .. WISDOM

dungeon(true)
check(look() == "", "elixirs: carried but never drunk: nothing")
drink(WATER); on[WATER] = nil; check(look() == "", "elixirs: water breathing is no elixir to be reminded of")
drink(AGILITY)
local _, _ = look(); local list, nextLook = Needs.Wanted()
check(#list == 0 and nextLook == 3600 - 180, "elixirs: nothing while it is on; looked at again as it runs out")
later(3600 - 120); local keys, rows = look()
check(keys == AG and rows[1].item == 8949 and rows[1].left == 2 and rows[1].sweep, "elixirs: running out, with its minutes")
later(200); keys, rows = look()
check(keys == AG and rows[1].left == nil and rows[1].title == ns.L.BUFFREM_ELIXIR, "elixirs: gone: drink the next one")
check(Needs.KeyRow(rows) == rows[1], "elixirs: the key drinks it too")
BAGS[8949] = 0; check(look() == "", "elixirs: none left in the bags: nothing"); BAGS[8949] = 3

dungeon(false); check(look() == "", "elixirs: not outdoors")
br.db.elixirs = "always"; check(look() == AG, "elixirs: outdoors when set to Always")
br.db.elixirs = "never"; dungeon(true); check(look() == "", "elixirs: can be left out")
br.db.elixirs = "instance"

-- Two that go together, and one that replaces another.
drink(AGILITY); look(); later(10); drink(MONGOOSE); check(look() == "", "elixirs: two at once are both fine")
later(4000); check(look() == AG .. "," .. MO, "elixirs: both gone: both, always in the same order")
for _, where in ipairs({ true, false }) do
  dungeon(where); br.db.drunk = {}
  drink(AGILITY); look(); later(10); on[AGILITY] = nil; drink(MONGOOSE); look()
  later(60); dungeon(true)
  check(look() == "", "elixirs: one replaced by another is forgotten" .. (where and "" or ", outdoors too"))
end
drink(AGILITY); look(); later(60); on[AGILITY], on[MONGOOSE] = nil, nil
check(look() == AG .. "," .. MO, "elixirs: lost by dying, not replaced: both are asked for")

br.db.drunk = {}; on = {}
drink(AGILITY); look(); later(1); on[AGILITY] = nil
check(look() == AG, "elixirs: gone right after drinking it, with no other drunk: asked for")

-- Flasks: only the last one.
br.db.drunk = {}; on = {}
drink(TITANS); on[TITANS] = nil; drink(WISDOM); on[WISDOM] = nil
check(look() == WI, "elixirs: of flasks only the last one drunk")
drink(AGILITY); on[AGILITY] = nil; check(look() == AG .. "," .. WI, "elixirs: a flask and an elixir side by side")

-- Remembered for four hours, per character.
later(4 * 3600 - 10); check(look() == AG .. "," .. WI, "elixirs: still remembered just before four hours")
later(20); check(look() == "" and next(br.db.drunk) == nil, "elixirs: forgotten after them")
drink(AGILITY); on[AGILITY] = nil
check(ForeverGearboxCharDB.modules.ExtrasBuffReminder.drunk[AGILITY] ~= nil, "elixirs: remembered per character, over a reload")
C_UnitAuras.GetPlayerAuraBySpellID = function() error("no access") end
check(look() == "", "elixirs: buffs that can't be read: nothing")

br.db.drunk = {}
C_UnitAuras.GetPlayerAuraBySpellID, INSTANCE, AURAS = saved.get, saved.inst, saved.auras
for id, n in pairs(saved.bags) do BAGS[id] = n or nil end
for k, v in pairs(db) do br.db[k] = v end
fire("BAG_UPDATE_DELAYED"); runUntil(now + 0.3)
