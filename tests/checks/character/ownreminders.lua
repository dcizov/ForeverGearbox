-- Buff Reminder: your own reminders, the list, its rows and the window.
local br = GB.modules.ExtrasBuffReminder
local Needs = ns.BuffReminder
local L = ns.L
local SPELL, OTHER, TRAP, ITEM, FOOD, RING = 900001, 900002, 900003, 900011, 900012, 900013
local ITEM_SPELL = 900021
local saved = { auras = AURAS, class = UnitClass, itemSpell = C_Item.GetItemSpell, instant = C_Item.GetItemInfoInstant,
  itemCd = C_Item.GetItemCooldown, spellCd = C_Spell.GetSpellCooldown, get = C_UnitAuras.GetPlayerAuraBySpellID,
  passive = C_Spell.IsSpellPassive, harmful = C_Spell.IsSpellHarmful, ranks = ns.Kit.SpellbookRanks,
  print = br.Print, refuse = ns.Refuse, cursor = GetCursorInfo, clear = ClearCursor, inst = INSTANCE }
local db = {}
for _, k in ipairs({ "weapons", "food", "class", "pet", "group", "elixirs", "camp", "sleepingBag", "xpFood", "growl", "aspects", "soon" }) do db[k] = br.db[k] end
for _, k in ipairs({ "weapons", "food", "class", "pet", "group", "elixirs" }) do br.db[k] = "never" end
for _, k in ipairs({ "camp", "sleepingBag", "xpFood", "growl", "aspects" }) do br.db[k] = false end
br.db.soon = 3; INSTANCE = { false, "none", 0 }

SPELLNAMES[SPELL], SPELLNAMES[OTHER], SPELLNAMES[TRAP] = "Own Ward", "Own Shout", "Own Curse"
SPELLNAMES[433] = SPELLNAMES[433] or "Food"
KNOWN[SPELL], KNOWN[OTHER] = true, true
local uses = { [ITEM] = { "Own Brew", ITEM_SPELL }, [FOOD] = { SPELLNAMES[433], 433 }, [RING] = { "Own Ring", 5 } }
C_Item.GetItemSpell = function(id) if uses[id] then return unpack(uses[id]) end end
C_Item.GetItemInfoInstant = function(id) if id == RING then return id, "", "", "INVTYPE_FINGER" end return saved.instant(id) end
local itemReady, spellReady = 0, 0 -- when each cooldown ends
C_Item.GetItemCooldown = function() if itemReady > now then return now - 1, itemReady - now + 1 end return 0, 0 end
local gcd = false
C_Spell.GetSpellCooldown = function()
  if gcd then return { startTime = now, duration = 1.5 } end
  if spellReady > now then return { startTime = now - 1, duration = spellReady - now + 1 } end
  return { startTime = 0, duration = 0 }
end
local byID = {}
C_UnitAuras.GetPlayerAuraBySpellID = function(id) return byID[id] end
local said, refused = {}, nil
br.Print = function(_, text) said[#said + 1] = text end
ns.Refuse = function(text) refused = text end
BAGS[ITEM] = 2
AURAS = {}
local function on(name, seconds, duration)
  AURAS = name and { { name = name, sourceUnit = "player", expirationTime = seconds and now + seconds or 0, duration = duration or seconds or 0 } } or {}
end
local function look()
  local keys, rows, nextLook = {}, Needs.Wanted()
  for i, row in ipairs(rows) do keys[i] = row.key end
  return table.concat(keys, ","), rows, nextLook
end
local S, O, I = "ownspell" .. SPELL, "ownspell" .. OTHER, "ownitem" .. ITEM

-- The list.
check(look() == "", "own: nothing by default")
check(Needs.AddOwn("spell", SPELL) == true and look() == S, "own: a picked spell shows while its buff is missing")
check(ForeverGearboxCharDB.modules.ExtrasBuffReminder.own[1].spell == SPELL, "own: saved per character")
check(select(2, Needs.AddOwn("spell", SPELL)) == L.BUFFREM_OWN_TWICE, "own: not the same twice")
SPELLNAMES[900004] = "Own Ward"
Needs.AddOwn("item", ITEM); check(select(2, Needs.AddOwn("item", ITEM)) == L.BUFFREM_OWN_TWICE and #br.db.own == 2, "own: nor an item twice")
Needs.RemoveOwn(br.db.own[2])
check(select(2, Needs.AddOwn("spell", 900004)) == L.BUFFREM_OWN_TWICE, "own: nor another rank of it")
C_Spell.IsSpellPassive = function(id) return id == OTHER end
check(select(2, Needs.AddOwn("spell", OTHER)) == L.BUFFREM_OWN_NO_BUFF, "own: no passive spell")
C_Spell.IsSpellPassive = saved.passive
C_Spell.IsSpellHarmful = function(id) return id == TRAP end
check(select(2, Needs.AddOwn("spell", TRAP)) == L.BUFFREM_OWN_NO_BUFF, "own: no spell for enemies")
check(select(2, Needs.AddOwn("item", FOOD)) == L.BUFFREM_OWN_NO_BUFF, "own: no food, its buff ends with the meal")
check(select(2, Needs.AddOwn("item", RING)) == L.BUFFREM_OWN_NO_BUFF, "own: nothing that has to be worn")
check(select(2, Needs.AddOwn("item", 900099)) == L.BUFFREM_OWN_NO_BUFF, "own: no item without a use")
check(Needs.AddOwn("item", ITEM) and Needs.AddOwn("spell", OTHER) and look() == S .. "," .. I .. "," .. O, "own: in the order picked")

-- When a row shows.
local _, rows = look()
check(rows[1].spell == SPELL and rows[1].unit == "player" and rows[2].item == ITEM and not rows[2].unit, "own: a spell is cast on you, an item used")
on("Own Ward"); check(look() == I .. "," .. O, "own: gone while its buff is on")
on("Own Ward", 3600); local keys, _, nextLook = look()
check(keys == I .. "," .. O and nextLook == 3600 - 180, "own: a timed one is looked at again as it runs out")
on("Own Ward", 120, 3600); keys, rows = look()
check(keys:find(S, 1, true) and rows[1].left == 2 and rows[1].sweep, "own: running out, with its minutes")
on("Own Ward", 20, 30); check(not look():find(S, 1, true), "own: a short buff isn't running out all the time")
on(); byID[ITEM_SPELL] = { expirationTime = 0, duration = 0 }
check(look() == S .. "," .. O, "own: an item's buff of another name is found by its spell"); byID = {}
BAGS[ITEM] = 0; check(look() == S .. "," .. O, "own: nothing for an item you don't carry"); BAGS[ITEM] = 2
KNOWN[OTHER] = nil; ns.Kit.SpellbookRanks = function() return {} end; Needs.ForgetSpells()
check(look() == S .. "," .. I, "own: nothing for a spell you don't know")
ns.Kit.SpellbookRanks = function() return { ["Own Shout"] = { id = 1 } } end
check(look() == S .. "," .. I, "own: the spellbook isn't read again each time")
fire("SPELLS_CHANGED"); check(look() == S .. "," .. I .. "," .. O, "own: known by a higher rank, read again as spells change")
spellReady = now + 40; keys, _, nextLook = look()
check(keys == I and nextLook == 40, "own: not while a spell is on cooldown, looked at again after it"); spellReady = 0
itemReady = now + 50; check(look() == S .. "," .. O, "own: nor an item"); itemReady = 0
gcd = true; check(look() == S .. "," .. I .. "," .. O, "own: the global cooldown hides nothing"); gcd = false
Needs.Dismiss(S); check(look() == I .. "," .. O, "own: right-click hides one"); now = now + 601
check(Needs.KeyRow(select(2, look())).key == S, "own: the key does them too")

-- What another reminder already offers isn't shown twice; a stronger version counts.
SPELLNAMES[13165], SPELLNAMES[13163] = "Aspect of the Hawk", "Aspect of the Monkey" -- ranks 1; 14319 is a higher Hawk
br.db.own = { { spell = 14319 } }; br.db.class = "always"
br.db.lastAspect = 13163; keys, rows = look()
check(keys == "aspect" and rows[1].spell == 14319 and rows[1].text == "Aspect of the Hawk", "own: the class reminder's one icon casts your pick (" .. keys .. ")")
br.db.own = { { spell = 14319 }, { spell = 13163 } }; keys, rows = look()
check(keys == "aspect" and rows[1].spell == 14319, "own: the first of two picks of a kind wins")
br.db.own = { { spell = 13163 }, { spell = 14319 } }; br.db.lastAspect = 14319; keys, rows = look()
check(keys == "aspect" and rows[1].spell == 13163, "own: also when the class reminder would have cast the second")
br.db.own = { { spell = 14319 } }; br.db.lastAspect = 0
on("Aspect of the Monkey")
check(look() == "ownspell14319", "own: but alone when another aspect is enough for the class one")
br.db.class = "never"; on()
uses[8949] = { "Agility", 11328 }; BAGS[8949] = 1; br.db.elixirs = "always"
br.db.drunk = { [11328] = GetServerTime() }; br.db.own = { { item = 8949 } }
check(look() == "elixir11328", "own: not beside the elixir reminder for the same item")
br.db.elixirs, br.db.drunk, BAGS[8949] = "never", {}, nil
SPELLNAMES[1126], SPELLNAMES[21849] = "Mark of the Wild", "Gift of the Wild"; KNOWN[1126] = true
UnitClass = function() return "Druid", "DRUID" end; Needs.Start(); br.db.own = { { spell = 1126 } }
check(look() == "ownspell1126", "own: a Druid's Mark, picked")
on("Gift of the Wild"); check(look() == "", "own: its group version counts as having it"); on()
UnitClass = saved.class; Needs.Start(); KNOWN[1126] = nil

-- One that gives no buff is taken out, only after a click on its icon.
br.db.own = { { item = ITEM }, { spell = SPELL } }
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", SPELL); runUntil(now + 4)
check(#br.db.own == 2 and #said == 0, "own: cast without the icon (on a friend): kept")
_, rows = look(); Needs.Used(rows[2]); fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", SPELL); on("Own Ward"); runUntil(now + 4); on()
check(#br.db.own == 2 and #said == 0, "own: clicked and its buff came: kept")
_, rows = look(); Needs.Used(rows[2]); COMBAT = true; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", SPELL); runUntil(now + 4); COMBAT = false
check(#br.db.own == 2, "own: not judged in combat")
_, rows = look(); Needs.Used(rows[1]); now = now + 60; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", ITEM_SPELL); runUntil(now + 4)
check(#br.db.own == 2, "own: an old click doesn't count")
_, rows = look(); Needs.Used(rows[1]); fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", ITEM_SPELL); runUntil(now + 2)
check(#br.db.own == 2, "own: given a moment for the buff")
runUntil(now + 2)
check(#br.db.own == 1 and br.db.own[1].spell == SPELL and #said == 1 and said[1]:find("Own Brew", 1, true), "own: clicked with no buff: taken out, and said so")

-- The same through the icon and the key themselves.
local icon
br.db.own = { { spell = SPELL } }
local function refreshed() fire("BAG_UPDATE_DELAYED"); runUntil(now + 0.3) end
refreshed()
for _, f in ipairs(FRAMES) do if f._template == "SecureActionButtonTemplate" and f.face and f.row and f.row.own then icon = f end end
check(icon and icon._attr.spell == "Own Ward" and icon._attr.unit == "player", "own: its icon casts it on you")
icon._scripts.PostClick(icon, "LeftButton", true); fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", SPELL); runUntil(now + 4)
check(#br.db.own == 0, "own: clicked on the icon with no buff: taken out")
br.db.own = { { spell = SPELL } }; refreshed()
local key = _G.ForeverGearboxBuffKey
check(key.row and key.row.own, "own: the key has it to do")
local cvar = C_CVar.GetCVarBool; C_CVar.GetCVarBool = function(n) if n == "ActionButtonUseKeyDown" then return true end return cvar(n) end
key._scripts.PostClick(key, "LeftButton", true); key._scripts.PostClick(key, "LeftButton", false)
C_CVar.GetCVarBool = cvar
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", SPELL); runUntil(now + 4)
check(#br.db.own == 0, "own: by the key with no buff: taken out")

-- The window.
local cursor, cleared = nil, 0
GetCursorInfo = function() if cursor then return unpack(cursor) end end
ClearCursor = function() cleared = cleared + 1; cursor = nil end
br.db.own = {}
br.actions[1].fn()
local T = ns.Test.BuffReminderOwn
local window, slots = T.Window(), T.Slots
check(window._shown and #slots == 8 and not slots[1].entry, "own: the settings button opens the window, empty slots")
cursor = { "spell", 5, "spell", SPELL }; window._scripts.OnReceiveDrag(window)
check(br.db.own[1].spell == SPELL and cleared == 1 and slots[1].entry == br.db.own[1], "own: a spell dropped on it is added")
cursor = { "item", ITEM }; slots[1]._scripts.OnClick(slots[1], "LeftButton")
check(br.db.own[2].item == ITEM and slots[2].entry, "own: an item clicked onto a slot too")
cursor = { "item", FOOD }; window._scripts.OnMouseUp(window)
check(refused == L.BUFFREM_OWN_NO_BUFF and cursor and #br.db.own == 2, "own: one that can't be is refused and stays on the cursor")
refused = nil; cursor = { "money", 5 }; window._scripts.OnReceiveDrag(window); check(refused == nil and #br.db.own == 2, "own: other things are ignored")
cursor = nil; slots[1]._scripts.OnClick(slots[1], "LeftButton"); check(#br.db.own == 2, "own: a plain click changes nothing")
slots[1]._scripts.OnClick(slots[1], "RightButton")
check(#br.db.own == 1 and slots[1].entry.item == ITEM and not slots[2].entry, "own: right-click takes one out")
for i = 1, 7 do SPELLNAMES[900100 + i] = "Own " .. i; Needs.AddOwn("spell", 900100 + i) end
check(#br.db.own == 8 and select(2, Needs.AddOwn("spell", OTHER)) == L.BUFFREM_OWN_FULL:format(8), "own: at most 8")
disable(br); check(not window._shown, "own: the window closes with the module"); enable(br)

br.db.own = {}
AURAS, INSTANCE, GetCursorInfo, ClearCursor = saved.auras, saved.inst, saved.cursor, saved.clear
C_Item.GetItemSpell, C_Item.GetItemInfoInstant, C_Item.GetItemCooldown = saved.itemSpell, saved.instant, saved.itemCd
C_Spell.GetSpellCooldown, C_Spell.IsSpellHarmful = saved.spellCd, saved.harmful
C_UnitAuras.GetPlayerAuraBySpellID, ns.Kit.SpellbookRanks = saved.get, saved.ranks
br.Print, ns.Refuse = saved.print, saved.refuse
BAGS[ITEM], KNOWN[SPELL], KNOWN[OTHER] = nil, nil, nil
for k, v in pairs(db) do br.db[k] = v end
Needs.ForgetSpells(); fire("BAG_UPDATE_DELAYED"); runUntil(now + 0.3)
