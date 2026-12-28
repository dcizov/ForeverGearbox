-- Trinkets: the bar's buttons, the menu, the combat queue and the rotation's rules.
local tr = GB.modules.GearboxTrinkets
local Trinkets = ns.Test.Trinkets
check(tr and tr.category == "character" and tr.defaults.enabled == false, "trinkets: registered, off by default")
check(tr.perCharacter.list13 and tr.perCharacter.list14, "trinkets: rotation lists are per character")

-- 1001, 1002, 1004 have a Use (spells 501, 502, 504); 1003 and 1005 don't.
local USE = { [1001] = 501, [1002] = 502, [1004] = 504 }
TRINKETS = { [1001] = true, [1002] = true, [1003] = true, [1004] = true, [1005] = true }
WORN = { [13] = 1001, [14] = 1005 }
TBAG = { 1002, 1003, 1004 } -- bag 1
CD = {} -- item ID -> seconds left
PAURAS = {} -- spell ID -> true while on the player
EQUIPS = {}

local oldWorn, oldSlots, oldID = GetInventoryItemID, C_Container.GetContainerNumSlots, C_Container.GetContainerItemID
local oldInstant, oldSpell, oldCooldown = C_Item.GetItemInfoInstant, C_Item.GetItemSpell, C_Item.GetItemCooldown
local oldEquip, oldAura = C_Item.EquipItemByName, C_UnitAuras.GetPlayerAuraBySpellID
function GetInventoryItemID(u, slot) if slot >= 13 and slot <= 17 then return WORN[slot] end return oldWorn(u, slot) end
C_Container.GetContainerNumSlots = function(b) if b == 1 then return 6 end return oldSlots(b) end
C_Container.GetContainerItemID = function(b, s) if b == 1 then return TBAG[s] end return oldID(b, s) end
C_Item.GetItemInfoInstant = function(id) if TRINKETS[id] then return id, nil, nil, "INVTYPE_TRINKET", 1 end return oldInstant(id) end
C_Item.GetItemSpell = function(id) if USE[id] then return "Use", USE[id] end return oldSpell(id) end
C_Item.GetItemCooldown = function(id) local left = CD[id]; if left then return now - (300 - left), 300, true end return 0, 0, true end
C_UnitAuras.GetPlayerAuraBySpellID = function(id) if PAURAS[id] then return { spellId = id } end end
-- Equipping swaps the bag's trinket (or the other slot's) with the worn one.
C_Item.EquipItemByName = function(id, slot)
  assert(not COMBAT, "equipping in combat")
  EQUIPS[#EQUIPS + 1] = { id, slot }
  local old = WORN[slot]
  for i, b in ipairs(TBAG) do if b == id then table.remove(TBAG, i); if old then table.insert(TBAG, i, old) end break end end
  local other = slot == 13 and 14 or 13
  if WORN[other] == id then WORN[other] = old end
  WORN[slot] = id
end
local function last() local e = EQUIPS[#EQUIPS]; return e and e[1], e and e[2] end

tr.db.list13 = {}; tr.db.list14 = {}
disable(tr); enable(tr)
local b13 = Trinkets.Buttons[13]
check(b13 and b13:GetAttribute("type1") == "item" and b13:GetAttribute("item") == "13", "trinkets: the bar's left click uses the worn trinket")
check(Trinkets.Buttons[14]:GetAttribute("type2") == nil and Trinkets.Buttons[14]:GetAttribute("type") == nil, "trinkets: the right click has no secure action")

-- The menu: that slot's list first, then the bag, then the other slot's trinket.
tr.db.list13 = { 1004 }
Trinkets.OpenMenu(13)
local E = Trinkets.Entries
check(E[1].itemID == 1004 and E[2].itemID == 1002 and E[3].itemID == 1003 and E[4].itemID == 1005 and E[1].rank._text == "R1" and E[2].rank._text == "",
  "trinkets: the menu lists the rotation first, then the bags and the other slot")
local tooltipLines, oldAddLine = {}, GameTooltip.AddLine
GameTooltip.AddLine = function(_, text) tooltipLines[#tooltipLines + 1] = text end
E[1]._scripts.OnEnter(E[1])
check(tooltipLines[1] == "Rotation order: 1", "trinkets: the tooltip explains the rotation mark")
GameTooltip.AddLine = oldAddLine
ALT = true; E[2]._scripts.OnClick(E[2]); ALT = false
check(#tr.db.list13 == 2 and tr.db.list13[2] == 1002, "trinkets: Alt-click adds to the rotation")
Trinkets.OpenMenu(13); ALT = true; E[1]._scripts.OnClick(E[1]); ALT = false
check(#tr.db.list13 == 1 and tr.db.list13[1] == 1002, "trinkets: Alt-click again takes it off")
tr.db.list13 = {}

-- Choosing: at once out of combat, queued in combat or while casting.
tr.db.rotation = false
Trinkets.Choose(14, 1003)
check(last() == 1003 and WORN[14] == 1003, "trinkets: a click equips")
COMBAT = true; Trinkets.Choose(14, 1005)
check(last() == 1003 and Trinkets.Buttons[14]._checked, "trinkets: in combat it is queued (marked on the slot)")
COMBAT = false; Trinkets.Rotate()
check(last() == 1005 and WORN[14] == 1005, "trinkets: and equipped once combat is over")
CASTING = { "Frostbolt" }; Trinkets.Choose(14, 1003)
check(WORN[14] == 1005, "trinkets: not while casting")
CASTING = nil; Trinkets.Rotate()
check(WORN[14] == 1003, "trinkets: after the cast")
Trinkets.Choose(14, 1005)

-- Holding something on the cursor: queued, and put on a moment after it is let go, with no event.
local oldCur = GetCursorInfo
runUntil(now + 1) -- nothing left over from above
local holding = true
function GetCursorInfo() if holding then return "item", 6948 end end
Trinkets.Choose(14, 1003)
check(WORN[14] == 1005, "trinkets: not while the cursor holds something")
holding = false; runUntil(now + 1.5)
check(WORN[14] == 1003, "trinkets: put on a moment after the cursor is let go")
GetCursorInfo = oldCur
Trinkets.Choose(14, 1005)

-- The queue: a second click takes one back, one trinket is queued for one slot only, and a pick made while
-- another swap is on its way waits for it instead of being refused.
do
  local worn, bag, equip, locked = WORN, TBAG, C_Item.EquipItemByName, C_Item.IsLocked
  runUntil(now + 3)
  WORN, TBAG, EQUIPS = { [13] = 1001, [14] = 1005 }, { 1002, 1003, 1004 }, {}
  COMBAT = true; Trinkets.Choose(14, 1003); Trinkets.OpenMenu(14)
  local hints, hint = {}, ns.Hint
  ns.Hint = function(_, text) hints[#hints + 1] = text end
  for _, e in ipairs(E) do if e._shown and (e.itemID == 1003 or e.itemID == 1002) then e._scripts.OnEnter(e); hints[e.itemID] = hints[#hints - 1] end end
  ns.Hint = hint
  check(hints[1003] == ns.L.TRINKETS_HINT_QUEUED and hints[1002] == ns.L.TRINKETS_HINT_ENTRY, "trinkets: the menu says so on the queued one only")
  Trinkets.Choose(14, 1003)
  check(not Trinkets.Buttons[14]._checked, "trinkets: clicking the queued one again takes it back")
  COMBAT = false; Trinkets.Rotate(); check(#EQUIPS == 0, "trinkets: and it stays off after combat")
  COMBAT = true; Trinkets.Choose(14, 1003); Trinkets.Choose(14, 1002)
  Trinkets.Choose(13, 1002); check(Trinkets.Buttons[13]._checked and not Trinkets.Buttons[14]._checked, "trinkets: queued for the other slot instead, not for both")
  COMBAT = false; Trinkets.Rotate()
  check(#EQUIPS == 1 and WORN[13] == 1002 and WORN[14] == 1005, "trinkets: so it goes on once")

  -- Swaps land 0.4 s after the call; until then both slots they touch are locked and refuse another.
  runUntil(now + 3)
  local busySlots, refused = {}, 0
  C_Item.IsLocked = function(loc) return busySlots[loc.equipmentSlot] == true end
  C_Item.EquipItemByName = function(id, slot)
    local other = slot == 13 and 14 or 13
    local from = WORN[other] == id
    if busySlots[slot] or from and busySlots[other] then refused = refused + 1 return end
    busySlots[slot] = true
    if from then busySlots[other] = true end
    C_Timer.After(0.4, function() busySlots[slot] = nil; if from then busySlots[other] = nil end; equip(id, slot) end)
  end
  WORN, TBAG = { [13] = 1001, [14] = 1005 }, { 1002, 1003, 1004 }
  COMBAT = true; Trinkets.Choose(13, 1005); Trinkets.Choose(14, 1003); COMBAT = false; Trinkets.Rotate()
  runUntil(now + 5)
  check(WORN[13] == 1005 and WORN[14] == 1003 and refused == 0, "trinkets: both queued picks go on when one comes from the other slot")
  Trinkets.Choose(13, 1002); Trinkets.Choose(13, 1004); runUntil(now + 5)
  check(WORN[13] == 1004 and refused == 0, "trinkets: a second click while the first swap lands counts")
  Trinkets.Choose(13, 1003); Trinkets.Choose(14, 1002); runUntil(now + 5)
  check(WORN[13] == 1003 and WORN[14] == 1002 and refused == 0, "trinkets: as does one for the other slot, whose trinket just left")
  WORN, TBAG = { [13] = 1001, [14] = 1005 }, { 1002, 1003, 1004 }; Trinkets.AsWorn()
  Trinkets.Choose(13, 1002); Trinkets.Choose(14, 1001); runUntil(now + 5)
  check(WORN[13] == 1002 and WORN[14] == 1001 and refused == 0, "trinkets: one just leaving the other slot goes on once it is off")
  -- The rotation leaves a slot alone whose pick still waits.
  WORN, TBAG = { [13] = 1001, [14] = 1004 }, { 1002, 1003 }; Trinkets.AsWorn()
  tr.db.rotation, tr.db.list14 = true, { 1003 }; CD[1004] = 200; EQUIPS = {}
  Trinkets.Choose(13, 1002); Trinkets.Choose(14, 1001); Trinkets.Rotate(); runUntil(now + 5)
  check(WORN[14] == 1001 and #EQUIPS == 2, "trinkets: the rotation doesn't get in before a waiting pick (" .. #EQUIPS .. " swaps)")
  tr.db.rotation, tr.db.list14, CD[1004] = false, {}, nil
  -- The game's lock may show late: what was asked for is enough to wait.
  C_Item.IsLocked = function() return false end
  WORN, TBAG = { [13] = 1001, [14] = 1005 }, { 1002, 1003, 1004 }; Trinkets.AsWorn()
  Trinkets.Choose(13, 1005); Trinkets.Choose(14, 1003); runUntil(now + 5)
  check(WORN[13] == 1005 and WORN[14] == 1003 and refused == 0, "trinkets: also while the lock doesn't show")
  -- Queued for one slot during a cast, then put straight on in the other.
  WORN, TBAG = { [13] = 1001, [14] = 1005 }, { 1002, 1003, 1004 }; Trinkets.AsWorn()
  CASTING = { "Frostbolt" }; Trinkets.Choose(13, 1002); CASTING = nil; Trinkets.Choose(14, 1002); runUntil(now + 5)
  check(WORN[13] == 1001 and WORN[14] == 1002, "trinkets: put on in one slot, it no longer waits for the other")
  C_Item.EquipItemByName, C_Item.IsLocked, WORN, TBAG = equip, locked, worn, bag
  runUntil(now + 3)
end

-- A worn trinket the game hasn't loaded yet (just logged in) isn't taken for one without a Use.
do
  local worn, bag, cached = WORN, TBAG, C_Item.IsItemDataCachedByID
  local loaded = false
  C_Item.IsItemDataCachedByID = function(id) return id ~= 1002 or loaded end
  USE[1002] = nil
  for _, mode in ipairs({ false, true }) do
    loaded = false; tr.db.rotation, tr.db.priorityMode = true, mode
    WORN, TBAG, EQUIPS = { [13] = 1002, [14] = 1005 }, { 1001 }, {}
    tr.db.list13, tr.db.priorities13 = { 1001, 1002 }, { [1002] = 2 }; Trinkets.AsWorn()
    Trinkets.Rotate(); check(#EQUIPS == 0, "trinkets: not swapped before the game has loaded it" .. (mode and " (priorities)" or ""))
    loaded = true; runUntil(now + 1.5)
    check(WORN[13] == 1001, "trinkets: looked at again a moment later" .. (mode and " (priorities)" or ""))
    runUntil(now + 3)
  end
  USE[1002] = 502
  tr.db.rotation, tr.db.priorityMode, tr.db.list13, tr.db.priorities13 = false, false, {}, {}
  C_Item.IsItemDataCachedByID, WORN, TBAG = cached, worn, bag; Trinkets.AsWorn()
end

-- Rotation.
tr.db.rotation = true
tr.db.list13 = { 1001, 1002, 1003 }
CD[1001] = 120
Trinkets.Rotate()
local id, slot = last()
check(id == 1002 and slot == 13, "trinkets: a spent Use trinket gives way to the first ready one")
CD[1002] = 200; PAURAS[502] = true; local n = #EQUIPS
Trinkets.Rotate()
check(#EQUIPS == n, "trinkets: not while its effect is up")
PAURAS[502] = nil; CD[1001] = 20
Trinkets.Rotate()
check(last() == 1001, "trinkets: 30 s or less left counts as ready")
CD[1001] = 200; CD[1002] = 60
Trinkets.Rotate()
check(last() == 1003 and WORN[13] == 1003, "trinkets: a trinket without a Use fills in while the others cool down")
n = #EQUIPS; Trinkets.Rotate()
check(#EQUIPS == n, "trinkets: the filler stays while nothing above it is ready")
CD[1002] = 10; Trinkets.Rotate()
check(last() == 1002, "trinkets: a ready one above the filler takes its place")
CD[1002] = nil; n = #EQUIPS; Trinkets.Rotate()
check(#EQUIPS == n, "trinkets: a ready Use trinket stays until used")

-- Hand-worn trinkets not on the list.
Trinkets.Choose(13, 1004); n = #EQUIPS
CD[1001], CD[1002] = nil, nil
Trinkets.Rotate()
check(#EQUIPS == n, "trinkets: one put on by hand stays while ready")
CD[1004] = 100; Trinkets.Rotate()
check(last() == 1001, "trinkets: and gives way once used")

-- Both slots wanting the same trinket: one gets it.
runUntil(now + 3) -- the last swap has landed
tr.db.list14 = { 1002 }; tr.db.list13 = { 1002 }
WORN[13], WORN[14] = 1004, 1001; TBAG = { 1002, 1003, 1005 }; Trinkets.AsWorn()
CD[1004], CD[1001] = 100, 100
EQUIPS = {}; Trinkets.Rotate()
check(#EQUIPS == 1 and EQUIPS[1][1] == 1002, "trinkets: two slots never take the same trinket")

-- The next check waits for a trinket getting ready.
tr.db.list13 = { 1003, 1002 }; tr.db.list14 = {}
WORN[13] = 1004; TBAG = { 1002, 1003 }; CD[1004] = 100; CD[1003] = 70; CD[1002] = 90; Trinkets.AsWorn()
EQUIPS = {}; Trinkets.Rotate()
check(#EQUIPS == 0, "trinkets: nothing ready yet")
CD[1003] = 25; runUntil(now + 45)
check(last() == 1003, "trinkets: looked at again when the first gets ready")

-- Clearing and turning off.
COMBAT = true; Trinkets.Choose(14, 1005); COMBAT = false
for _, a in ipairs(tr.actions) do a.fn() end
check(#tr.db.list13 == 0 and #tr.db.list14 == 0, "trinkets: the action clears both lists")
disable(tr)
EQUIPS = {}; enable(tr); Trinkets.Rotate()
check(#EQUIPS == 0, "trinkets: turning off forgets the queue")
disable(tr)

-- Places: mount trinkets, the Argent Dawn trinket, the torch.
enable(tr); tr.db.rotation = false; tr.db.list13 = {}; tr.db.list14 = {}; wipe(tr.db.saved)
for _, id in ipairs({ 11122, 274648, 12846, 13209 }) do TRINKETS[id] = true end
WORN[13], WORN[14] = 1001, 1005; TBAG = { 11122, 1002, 1003 }; CD = {}; Trinkets.AsWorn()
EQUIPS = {}; MOUNTED = true; Trinkets.Rotate()
check(WORN[14] == 11122 and WORN[13] == 1001, "trinkets: mounting puts the Carrot on (slot 2)")
MOUNTED = false; Trinkets.Rotate()
check(WORN[14] == 1005, "trinkets: getting off brings your own back")
Trinkets.Rotate()
check(next(tr.db.saved) == nil, "trinkets: and once seen there it is no longer remembered")
MOUNTED = true; Trinkets.Rotate(); MOUNTED = false; COMBAT = true; Trinkets.Rotate()
check(WORN[14] == 11122, "trinkets: not while in combat after getting off")
COMBAT = false; Trinkets.Rotate()
check(WORN[14] == 1005, "trinkets: but once it ends")
-- A Ctrl-click makes a slot's mount trinket.
local ctrl = IsControlKeyDown; function IsControlKeyDown() return true end
Trinkets.OpenMenu(13)
for _, e in ipairs(Trinkets.Entries) do if e._shown and e.itemID == 1003 then e._scripts.OnClick(e) end end
IsControlKeyDown = ctrl
check(tr.db.mount13 == 1003, "trinkets: Ctrl-click marks a slot's mount trinket")
MOUNTED = true; Trinkets.Rotate()
check(WORN[13] == 1003 and WORN[14] == 11122, "trinkets: both mount trinkets go on")
MOUNTED = false; Trinkets.Rotate()
check(WORN[13] == 1001 and WORN[14] == 1005, "trinkets: and both come back")
tr.db.mount13 = 0
-- A swap by hand while mounted is kept until getting off.
MOUNTED = true; Trinkets.Rotate(); Trinkets.Choose(14, 1002); Trinkets.Rotate(); Trinkets.Rotate()
check(WORN[14] == 1002, "trinkets: a trinket put on by hand while mounted stays")
MOUNTED = false; Trinkets.Rotate()
check(WORN[14] == 1002 and next(tr.db.saved) == nil, "trinkets: and nothing is swapped back over it")
Trinkets.Choose(14, 1005)
-- The replaced trinket moved to the other slot while mounted stays there; the Carrot just comes off
-- by the next rotation's rules, never swapped across.
MOUNTED = true; Trinkets.Rotate()
check(WORN[14] == 11122, "trinkets: mounted again, the Carrot is on")
Trinkets.Choose(13, 1005); Trinkets.Rotate()
EQUIPS = {}; MOUNTED = false; Trinkets.Rotate()
check(WORN[13] == 1005 and WORN[14] == 11122 and #EQUIPS == 0 and next(tr.db.saved) == nil,
  "trinkets: one moved to the other slot meanwhile stays there; nothing is swapped across")
Trinkets.Choose(13, 1001); Trinkets.Choose(14, 1005)
-- The Carrot already worn in slot 1 stays there when mounting; the Rose then takes slot 2.
Trinkets.Choose(13, 11122); EQUIPS = {}; MOUNTED = true; Trinkets.Rotate()
check(WORN[13] == 11122 and WORN[14] == 1005 and #EQUIPS == 0, "trinkets: the Carrot worn in slot 1 stays there when mounting")
MOUNTED = false; Trinkets.Rotate()
check(WORN[13] == 11122 and WORN[14] == 1005 and #EQUIPS == 0, "trinkets: and stays on after (the player put it there)")
TBAG[#TBAG + 1] = 274648; MOUNTED = true; Trinkets.Rotate()
check(WORN[13] == 11122 and WORN[14] == 274648, "trinkets: with the Carrot in slot 1, the Rose goes in slot 2")
MOUNTED = false; Trinkets.Rotate()
check(WORN[13] == 11122 and WORN[14] == 1005, "trinkets: and slot 2 gets its own back")
for i, b in ipairs(TBAG) do if b == 274648 then table.remove(TBAG, i) break end end
Trinkets.Choose(13, 1001)
-- Swaps land a moment after they are asked for. Getting off before the Carrot lands still brings
-- your own back, and the rotation's swap landing while mounted is not taken for the player's.
local syncEquip, later = C_Item.EquipItemByName, {}
local function land() while #later > 0 do local e = table.remove(later, 1); syncEquip(e[1], e[2]) end end
C_Item.EquipItemByName = function(id, slot) later[#later + 1] = { id, slot } end
MOUNTED = true; Trinkets.Rotate(); MOUNTED = false; Trinkets.Rotate()
check(WORN[14] == 1005 and #later == 1 and tr.db.saved.mount14 == 1005, "trinkets: getting off before the Carrot lands waits for it")
land(); Trinkets.Rotate(); land(); Trinkets.Rotate()
check(WORN[14] == 1005 and next(tr.db.saved) == nil, "trinkets: then brings your own back")
EQUIP_LOCKED[14] = true; MOUNTED = true; Trinkets.Rotate()
check(#later == 0, "trinkets: no mount swap while the slot's item is locked")
EQUIP_LOCKED[14] = nil; Trinkets.Rotate(); land(); MOUNTED = false; Trinkets.Rotate(); land(); Trinkets.Rotate()
check(WORN[14] == 1005 and next(tr.db.saved) == nil, "trinkets: and it goes on once unlocked")
tr.db.rotation = true; tr.db.list14 = { 1002, 1005 } -- 1005 is a filler: gives way to 1002
Trinkets.Rotate()
check(#later == 1 and later[1][1] == 1002, "trinkets: (the rotation asks for its trinket)")
-- It is slow to land; the Carrot is asked for after it, and a look comes between the two landing.
now = now + 3; MOUNTED = true; Trinkets.Rotate()
syncEquip(unpack(table.remove(later, 1))); now = now + 3; Trinkets.Rotate(); land()
check(WORN[14] == 11122 and tr.db.saved.mount14 == 1002, "trinkets: the rotation's swap landing while mounted keeps the Carrot on")
MOUNTED = false; Trinkets.Rotate(); land(); Trinkets.Rotate()
check(WORN[14] == 1002 and next(tr.db.saved) == nil, "trinkets: and getting off gives the rotation's trinket back")
C_Item.EquipItemByName = syncEquip
tr.db.rotation = false; tr.db.list14 = {}; Trinkets.Choose(14, 1005)
-- Escape closes the menu (CloseSpecialWindows), and it is not one of the game's special frames.
Trinkets.OpenMenu(13)
local menuFrame = Trinkets.Entries[1]:GetParent()
CloseSpecialWindows()
check(not menuFrame._shown, "trinkets: Escape closes the menu")
local listed = false
for _, name in ipairs(UISpecialFrames) do if name == "ForeverGearboxTrinketMenu" then listed = true end end
check(not listed, "trinkets: the menu is not in UISpecialFrames (it opens in combat)")
-- Battlegrounds.
tr.db.mountPvP = false; local inst = INSTANCE; INSTANCE = { true, "pvp", 0 }
MOUNTED = true; Trinkets.Rotate()
check(WORN[14] == 1005, "trinkets: no mount trinket in battlegrounds with that option off")
MOUNTED = false; INSTANCE = inst; tr.db.mountPvP = true
-- Argent Dawn: the Seal for a hunter, in the chosen slot.
TBAG = { 11122, 1002, 1003, 12846, 13209 }; INSTANCE = { true, "party", 329 }
Trinkets.Rotate()
check(WORN[14] == 13209, "trinkets: the Seal of the Dawn goes on in Stratholme")
INSTANCE = inst; Trinkets.Rotate()
check(WORN[14] == 1005, "trinkets: the old trinket comes back on leaving")
tr.db.dawn = "off"; INSTANCE = { true, "party", 329 }; Trinkets.Rotate()
check(WORN[14] == 1005, "trinkets: not with the option off")
INSTANCE = inst; tr.db.dawn = "dungeons"
-- The axe was mistaken for a torch: it must not block swapping when the buff is absent.
WORN[16] = 279887
MOUNTED = true; Trinkets.Rotate()
check(WORN[14] == 11122, "trinkets: J'Alai Flayer does not block mount swaps")
MOUNTED = false; Trinkets.Rotate()
check(WORN[14] == 1005, "trinkets: the original trinket comes back with the axe equipped")
-- The torch is a buff, not a worn item: automatic swaps wait, manual picks still go on.
PAURAS[1309410] = true; MOUNTED = true; Trinkets.Rotate()
check(WORN[14] == 1005, "trinkets: the torch buff blocks automatic swaps")
Trinkets.Choose(13, 1002)
check(WORN[13] == 1002, "trinkets: a pick of yours still goes on")
PAURAS[1309410] = nil; fire("UNIT_AURA", "player"); runUntil(now + 0.5)
check(WORN[14] == 11122, "trinkets: mount swap resumes after the torch buff ends")
MOUNTED = false; Trinkets.Rotate(); WORN[16] = nil
-- Fail safely if the aura API is unavailable or refuses the lookup.
local auraLookup = C_UnitAuras.GetPlayerAuraBySpellID
C_UnitAuras.GetPlayerAuraBySpellID = nil; MOUNTED = true; Trinkets.Rotate()
check(WORN[14] == 1005, "trinkets: no automatic swap if the torch buff cannot be checked")
C_UnitAuras.GetPlayerAuraBySpellID = function() error("aura unavailable") end; Trinkets.Rotate()
check(WORN[14] == 1005, "trinkets: no automatic swap if the torch buff lookup fails")
C_UnitAuras.GetPlayerAuraBySpellID = auraLookup; MOUNTED = false

runUntil(now + 3) -- the look after the last swap back
-- Optional priorities: equal tiers keep a ready trinket; a higher tier preempts after its effect.
check(not tr.defaults.priorityMode and tr.defaults.rotationDelay == 0
  and tr.perCharacter.priorities13 and tr.perCharacter.priorities14,
  "trinkets: priority mode and delay default off; priorities are per character")
tr.db.priorityMode = true; tr.db.rotation = true; tr.db.dawn = "off"
tr.db.list13 = { 1001, 1002, 1004 }; tr.db.list14 = {}
tr.db.priorities13 = { [1001] = 1, [1002] = 1, [1004] = 2 }
tr.db.priorities14 = {}; wipe(tr.db.saved)
WORN[13], WORN[14] = 1004, 1005; TBAG = { 1001, 1002, 1003 }; CD = { [1001] = 45, [1002] = 100 }; PAURAS = {}; Trinkets.AsWorn()
EQUIPS = {}; Trinkets.Rotate()
check(WORN[13] == 1004 and #EQUIPS == 0, "trinkets: a lower priority stays while higher ones are cooling down")
runUntil(now + 14); CD[1001] = 30; runUntil(now + 2)
check(WORN[13] == 1001, "trinkets: a ready higher priority replaces an unused lower one on the timer")
Trinkets.Rotate(); check(WORN[13] == 1001, "trinkets: equal priorities keep the ready one worn")

runUntil(now + 3) -- a swap just asked for counts as on its way for 2 s: let it, before setting a slot by hand
WORN[13], TBAG = 1004, { 1001, 1002, 1003 }; CD = {}; PAURAS[504] = true; Trinkets.AsWorn()
Trinkets.Rotate(); check(WORN[13] == 1004, "trinkets: priority preemption waits for an active effect")
PAURAS[504] = nil; fire("UNIT_AURA", "player"); runUntil(now + 0.5)
check(WORN[13] == 1001, "trinkets: priority preemption resumes when the effect ends")

runUntil(now + 3)
WORN[13], TBAG = 1004, { 1001, 1002, 1003 }; CD = { [1004] = 100 }; Trinkets.AsWorn()
tr.db.priorities13 = { [1001] = 2, [1002] = 2, [1004] = 2 }
Trinkets.Rotate(); check(WORN[13] == 1001, "trinkets: equal-priority alternatives are chosen in list order when spent")
CD = { [1001] = 20, [1002] = 5 }; Trinkets.Rotate()
check(WORN[13] == 1001, "trinkets: equal priorities stay with the worn one even at different short cooldowns")
runUntil(now + 3)
WORN[13], TBAG = 1004, { 1001, 1002, 1003 }; CD = {}; Trinkets.AsWorn()
tr.db.priorities13 = { [1001] = 2, [1002] = 1, [1004] = 3 }
Trinkets.Rotate(); check(WORN[13] == 1002, "trinkets: the highest priority wins even when later on the list")
WORN[13], TBAG = 1004, { 1001, 1002, 1003 }; Trinkets.AsWorn()
local available = { [1001] = true, [1002] = true }
check(Trinkets.Pick(13, available, { [1002] = true }) == 1001,
  "trinkets: priority selection skips a trinket taken by the other slot")
WORN[13], TBAG = 1004, { 1001, 1002, 1003 }; CD = {}; tr.db.list13 = { 1001, 1002 }; Trinkets.AsWorn()
Trinkets.Rotate(); check(WORN[13] == 1004, "trinkets: an unlisted ready trinket stays even in priority mode")

-- The current slot is included in priority mode so its priority can be edited without unequipping it.
tr.db.list13 = { 1004, 1001 }; tr.db.priorities13 = {}
Trinkets.OpenMenu(13)
local ownEntry
for _, e in ipairs(Trinkets.Entries) do if e._shown and e.itemID == 1004 then ownEntry = e; break end end
check(ownEntry ~= nil and ownEntry.rank._text == "P1", "trinkets: the worn trinket appears with its priority")
tooltipLines = {}; oldAddLine = GameTooltip.AddLine
GameTooltip.AddLine = function(_, text) tooltipLines[#tooltipLines + 1] = text end
ownEntry._scripts.OnEnter(ownEntry)
check(tooltipLines[1] == "Priority: 1", "trinkets: the tooltip explains the priority mark")
GameTooltip.AddLine = oldAddLine
if ownEntry then ownEntry._scripts.OnClick(ownEntry, "RightButton") end
check(tr.db.priorities13[1004] == 2 and ownEntry.rank._text == "P2", "trinkets: right-click changes a listed priority")
if ownEntry then ALT = true; ownEntry._scripts.OnClick(ownEntry, "LeftButton"); ALT = false end
ownEntry = nil
for _, e in ipairs(Trinkets.Entries) do if e._shown and e.itemID == 1004 then ownEntry = e; break end end
check(tr.db.priorities13[1004] == nil and #tr.db.list13 == 1 and ownEntry and ownEntry.rank._text == "",
  "trinkets: removing a list entry forgets its priority and mark")
tr.db.priorityMode = false; Trinkets.OpenMenu(13)
check(Trinkets.Entries[1].itemID == 1001 and Trinkets.Entries[1].rank._text == "R1", "trinkets: switching modes shows the rotation mark")
tr.db.priorityMode = true; Trinkets.OpenMenu(13)
check(Trinkets.Entries[1].itemID == 1001 and Trinkets.Entries[1].rank._text == "P1", "trinkets: switching back shows the priority mark")
tr.db.priorities14[1003] = 3
for _, a in ipairs(tr.actions) do a.fn() end
check(next(tr.db.priorities13) == nil and next(tr.db.priorities14) == nil,
  "trinkets: clearing rotation lists clears priorities too")

-- Delay starts at combat end, restarts after another fight, and never holds place or manual swaps.
tr.db.priorityMode = false; tr.db.rotationDelay = 5; tr.db.list13 = { 1001 }; tr.db.dawn = "off"
WORN[13], WORN[14] = 1004, 1005; TBAG = { 1001, 1002, 11122 }; CD = { [1004] = 100 }; Trinkets.AsWorn()
wipe(tr.db.saved); EQUIPS = {}; MOUNTED = false
COMBAT = true; fire("PLAYER_REGEN_DISABLED"); Trinkets.Rotate()
COMBAT = false; fire("PLAYER_REGEN_ENABLED"); runUntil(now + 0.5)
check(WORN[13] == 1004, "trinkets: rotation waits after combat")
MOUNTED = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); runUntil(now + 0.5)
check(WORN[14] == 11122 and WORN[13] == 1004, "trinkets: the mount swap ignores the rotation delay")
MOUNTED = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); runUntil(now + 0.5)
check(WORN[14] == 1005 and WORN[13] == 1004, "trinkets: dismount restoration ignores the delay")
Trinkets.Choose(14, 1002)
check(WORN[14] == 1002, "trinkets: manual choices ignore the rotation delay")
COMBAT = true; fire("PLAYER_REGEN_DISABLED"); runUntil(now + 5)
check(WORN[13] == 1004, "trinkets: a new fight cancels the previous wait")
COMBAT = false; fire("PLAYER_REGEN_ENABLED"); runUntil(now + 4.5)
check(WORN[13] == 1004, "trinkets: the delay restarts at the latest combat end")
fire("BAG_UPDATE_COOLDOWN"); runUntil(now + 0.3); fire("PLAYER_EQUIPMENT_CHANGED"); runUntil(now + 0.1)
check(WORN[13] == 1004, "trinkets: other events do not bypass the delay")
runUntil(now + 1)
check(WORN[13] == 1001, "trinkets: other events do not extend the delay past its deadline")
tr.db.rotationDelay = 0; tr.db.priorityMode = false; tr.db.dawn = "dungeons"

-- After-use delay and effect guesses: use a stable cooldown start, not a moving fake countdown.
do
  check(tr.defaults.useDelay == 0 and option(tr, "useDelay") ~= nil, "trinkets: after-use delay defaults off")
  local cooldown, getBuff = C_Item.GetItemCooldown, C_UnitAuras.GetBuffDataByIndex
  local numTotems, getTotem = GetNumTotemSlots, GetTotemInfo
  local tracked, buff, totem = {}, nil, nil
  C_Item.GetItemCooldown = function(item)
    local value = tracked[item]
    if value then return value.start, value.duration, true end
    return cooldown(item)
  end
  C_UnitAuras.GetBuffDataByIndex = function(_, i) if i == 1 then return buff end end
  GetNumTotemSlots = function() return 1 end
  GetTotemInfo = function() if totem then return true, "Totem", totem.start, totem.duration end end
  local function setup()
    runUntil(now + 3)
    WORN[13], WORN[14] = 1004, 1005; TBAG = { 1001, 1002, 1003, 11122 }; CD = {}; PAURAS = {}; Trinkets.AsWorn()
    tr.db.list13 = { 1001 }; tr.db.list14 = {}; tr.db.priorityMode = false; tr.db.rotation = true
    tr.db.rotationDelay = 0; tr.db.dawn = "off"; MOUNTED = false; COMBAT = false
    tracked, buff, totem, EQUIPS = {}, nil, nil, {}
  end
  local function barStatus()
    local lines, old = {}, GameTooltip.AddLine
    GameTooltip.AddLine = function(_, text) lines[#lines + 1] = text end
    b13._scripts.OnEnter(b13)
    GameTooltip.AddLine = old
    return lines[1]
  end

  setup(); tr.db.useDelay = 10
  tracked[1004] = { start = now, duration = 300 }
  tr.db.list14 = { 1002, 1005 }
  Trinkets.Rotate()
  check(WORN[13] == 1004 and WORN[14] == 1002, "trinkets: after-use delay holds only the used slot")
  check(barStatus() == "Rotation waiting for the delay after use.", "trinkets: tooltip explains the after-use wait")
  runUntil(now + 4); fire("BAG_UPDATE_COOLDOWN"); runUntil(now + 5)
  check(WORN[13] == 1004, "trinkets: other events do not shorten the after-use delay")
  runUntil(now + 2)
  check(WORN[13] == 1001, "trinkets: rotation resumes at the after-use deadline")

  setup(); tr.db.useDelay = 0; tracked[1004] = { start = now, duration = 300 }
  Trinkets.Rotate()
  check(WORN[13] == 1004, "trinkets: a possible use gets a brief effect-detection grace period")
  runUntil(now + 2.5)
  check(WORN[13] == 1001, "trinkets: the grace period rechecks even without another event")

  setup(); tr.db.priorityMode = true; tr.db.list13 = { 1001, 1004 }
  tr.db.priorities13 = { [1001] = 1, [1004] = 2 }
  tracked[1004] = { start = now, duration = 30 }
  Trinkets.Rotate()
  check(WORN[13] == 1001, "trinkets: a 30-second equip cooldown is not treated as a use")

  setup(); tr.db.useDelay = 10; tracked[1004] = { start = now, duration = 300 }
  Trinkets.Rotate(); Trinkets.Choose(13, 1003)
  check(WORN[13] == 1003, "trinkets: a manual choice bypasses the after-use delay")
  setup(); tracked[1004] = { start = now, duration = 300 }; MOUNTED = true; Trinkets.Rotate()
  check(WORN[14] == 11122 and WORN[13] == 1004, "trinkets: mount swaps bypass the after-use delay")
  MOUNTED = false; Trinkets.Rotate()

  setup(); tr.db.useDelay = 10; tr.db.rotationDelay = 5; tracked[1004] = { start = now, duration = 300 }
  COMBAT = true; fire("PLAYER_REGEN_DISABLED")
  check(barStatus() == "Rotation waiting for combat to end.", "trinkets: tooltip explains the combat wait")
  COMBAT = false; fire("PLAYER_REGEN_ENABLED"); runUntil(now + 4)
  check(WORN[13] == 1004 and barStatus() == "Rotation waiting for the delay after combat.",
    "trinkets: combat delay applies independently of the after-use delay")
  runUntil(now + 2)
  check(WORN[13] == 1004 and barStatus() == "Rotation waiting for the delay after use.",
    "trinkets: after-use delay remains after the combat delay")
  runUntil(now + 5)
  check(WORN[13] == 1001, "trinkets: rotation resumes when both delays have passed")

  setup(); tr.db.useDelay = 0; tracked[1004] = { start = now - 3, duration = 300 }
  buff = { name = "Different effect", spellId = 9999, sourceUnit = "player", duration = 20,
    expirationTime = tracked[1004].start + 20 }
  Trinkets.Rotate()
  check(WORN[13] == 1004 and barStatus() == "Rotation waiting for a possible trinket effect to end.",
    "trinkets: a differently named nearby player buff can hold rotation")
  buff = nil; fire("UNIT_AURA", "player"); runUntil(now + 0.5)
  check(WORN[13] == 1001, "trinkets: rotation resumes when the guessed buff ends")

  setup(); tracked[1004] = { start = now - 3, duration = 300 }
  buff = { name = "Unrelated effect", spellId = 9999, sourceUnit = "party1", duration = 20,
    expirationTime = tracked[1004].start + 20 }
  Trinkets.Rotate()
  check(WORN[13] == 1001, "trinkets: another player's unrelated buff does not hold rotation")

  setup(); tracked[1004] = { start = now - 3, duration = 300 }
  totem = { start = tracked[1004].start + 1, duration = 30 }
  Trinkets.Rotate()
  check(WORN[13] == 1004, "trinkets: a nearby active totem can hold rotation")
  totem = nil; fire("PLAYER_TOTEM_UPDATE", 1); runUntil(now + 0.5)
  check(WORN[13] == 1001, "trinkets: rotation resumes after a totem update")

  setup(); tracked[1004] = { start = now - 3, duration = 300 }
  local secret = {}; SECRET[secret] = true; buff = secret
  Trinkets.Rotate()
  check(WORN[13] == 1004 and barStatus() == "Rotation waiting: the trinket or its effect cannot be checked.",
    "trinkets: unreadable buff data holds rotation with an explanation")
  buff = nil; fire("UNIT_AURA", "player"); runUntil(now + 0.5)
  check(WORN[13] == 1001, "trinkets: rotation resumes when effect data becomes readable")
  SECRET[secret] = nil

  setup(); tracked[1004] = { start = now - 3, duration = 300 }
  local scan = C_UnitAuras.GetBuffDataByIndex
  C_UnitAuras.GetBuffDataByIndex = nil; Trinkets.Rotate()
  check(WORN[13] == 1004 and barStatus() == "Rotation waiting: the trinket or its effect cannot be checked.",
    "trinkets: a missing buff scan is not treated as an ended effect")
  C_UnitAuras.GetBuffDataByIndex = scan; fire("UNIT_AURA", "player"); runUntil(now + 0.5)
  check(WORN[13] == 1001, "trinkets: rotation resumes when the buff scan becomes available")

  setup(); tracked[1004] = { start = now - 3, duration = 300 }
  local direct = C_UnitAuras.GetPlayerAuraBySpellID
  C_UnitAuras.GetPlayerAuraBySpellID = function(id)
    if id == 504 then error("effect unavailable") end
    return direct(id)
  end
  Trinkets.Rotate()
  check(WORN[13] == 1004 and barStatus() == "Rotation waiting: the trinket or its effect cannot be checked.",
    "trinkets: an effect lookup error does not mean the effect ended")
  C_UnitAuras.GetPlayerAuraBySpellID = direct
  fire("UNIT_AURA", "player"); runUntil(now + 0.5)
  check(WORN[13] == 1001, "trinkets: rotation resumes when an effect lookup succeeds again")

  setup(); tracked[1004] = { start = now - 181, duration = 300 }
  C_UnitAuras.GetPlayerAuraBySpellID = function(id)
    if id == 504 then error("effect unavailable") end
    return direct(id)
  end
  Trinkets.Rotate()
  check(WORN[13] == 1001, "trinkets: an unreadable effect lookup is bounded by the use window")
  C_UnitAuras.GetPlayerAuraBySpellID = direct

  setup(); tracked[1004] = { start = now - 181, duration = 300 }; buff = { name = "Old", spellId = 9999,
    sourceUnit = "player", duration = 20, expirationTime = tracked[1004].start + 20 }
  Trinkets.Rotate()
  check(WORN[13] == 1001, "trinkets: an old inferred use does not hold rotation indefinitely")

  C_Item.GetItemCooldown, C_UnitAuras.GetBuffDataByIndex = cooldown, getBuff
  GetNumTotemSlots, GetTotemInfo = numTotems, getTotem
  tr.db.useDelay = 0; tr.db.rotationDelay = 0; tr.db.priorityMode = false; tr.db.dawn = "dungeons"
end
-- The bar sits bare; the menu is the flyout's strip, opening upward from the slot.
-- Edit Mode: the bar follows its box while it is dragged, not only when the drag ends.
do
  local reg = EDITREG.GearboxTrinkets
  local anchor, bar = reg.frame, Trinkets.Buttons[13]:GetParent()
  reg.sample(true)
  anchor.GetCenter = function() return 640, 300 end
  anchor._scripts.OnUpdate(anchor)
  check(bar._point and bar._point[1] == "CENTER" and bar._point[4] == 640 and bar._point[5] == 300,
    "trinkets: in Edit Mode the bar follows its box as it is dragged")
  reg.sample(false)
  check(anchor._scripts.OnUpdate == nil and bar._point[2] == UIParent and bar._point[3] == "CENTER",
    "trinkets: and goes back to its saved spot when Edit Mode closes")
  anchor.GetCenter = nil
end
check(Trinkets.Buttons[13]:GetParent().background == nil and not option(tr, "background") and not option(tr, "columns"),
  "trinkets: the bar has no box behind it; no Background or Menu Columns options")

-- Swaps the game holds up, refuses or asks about; Feign Death; flights.
do
  local realInfo, realDead, sync = C_Item.GetItemInfo, UnitIsDeadOrGhost, C_Item.EquipItemByName
  C_Item.GetItemInfo = function(id)
    if TRINKETS[id] then return "Trinket", nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, UNBOUND[id] end
    return realInfo(id)
  end
  TRINKETS[11122] = true
  local function fresh()
    disable(tr); runUntil(now + 5)
    MOUNTED, ON_TAXI, FEIGN, COMBAT = false, false, false, false
    WORN[13], WORN[14] = 1001, 1005; TBAG = { 1002, 1003, 1004, 11122 }
    CD, PAURAS, UNBOUND = {}, {}, {}
    wipe(tr.db.saved); tr.db.list13, tr.db.list14 = {}, {}
    tr.db.rotation, tr.db.priorityMode, tr.db.mount, tr.db.dawn = true, false, true, "off"
    tr.db.mount13, tr.db.mount14, tr.db.rotationDelay, tr.db.useDelay = 0, 0, 0, 0
    enable(tr); runUntil(now + 1); EQUIPS = {}
  end
  local asks -- swaps asked for while the game takes none
  local function refuse() asks = 0; C_Item.EquipItemByName = function() asks = asks + 1 end end
  local function ride() MOUNTED = true; Trinkets.Rotate(); runUntil(now + 20) end

  -- Bags not shown yet after getting off (a loading screen).
  fresh(); ride()
  local bags = TBAG; MOUNTED = false; TBAG = {}; Trinkets.Rotate()
  check(WORN[14] == 11122 and tr.db.saved.mount14 == 1005, "trinkets: bags not loaded: your own is still remembered")
  TBAG = bags; runUntil(now + 5)
  check(WORN[14] == 1005 and next(tr.db.saved) == nil, "trinkets: and comes back once they are, with no event")
  -- The gear not shown yet either.
  fresh(); ride(); MOUNTED = false; WORN[14] = nil; Trinkets.Rotate()
  check(tr.db.saved.mount14 == 1005, "trinkets: gear not loaded: your own is still remembered")
  WORN[14] = 11122; runUntil(now + 3)
  check(WORN[14] == 1005, "trinkets: and comes back once it is")
  -- Sold or banked while riding: looked for a while, then given up.
  fresh(); ride(); MOUNTED = false
  for i, id in ipairs(TBAG) do if id == 1005 then table.remove(TBAG, i) break end end
  Trinkets.Rotate(); runUntil(now + 40)
  check(next(tr.db.saved) == nil, "trinkets: one that is gone for good is given up")

  -- The game refuses the swap back once (stunned).
  fresh(); ride(); MOUNTED = false; refuse(); Trinkets.Rotate()
  check(asks == 1 and WORN[14] == 11122 and tr.db.saved.mount14 == 1005, "trinkets: a refused swap back is remembered")
  C_Item.EquipItemByName = sync; runUntil(now + 6)
  check(WORN[14] == 1005 and next(tr.db.saved) == nil, "trinkets: and tried again, with no event")
  -- Refused for good: only a few tries, and again after the next ride.
  fresh(); ride(); MOUNTED = false; refuse(); Trinkets.Rotate(); runUntil(now + 60)
  for _ = 1, 10 do now = now + 3; Trinkets.Rotate() end
  check(asks == 6, "trinkets: a swap back refused over and over stops being asked for (" .. asks .. ")")
  C_Item.EquipItemByName = sync; ride(); MOUNTED = false; Trinkets.Rotate(); runUntil(now + 3)
  check(WORN[14] == 1005, "trinkets: and is tried again after the next ride")
  -- Back on the mount before the swap back was seen: what was worn then comes back.
  fresh(); ride(); MOUNTED = false; Trinkets.Rotate(); Trinkets.Choose(14, 1002); ride()
  check(WORN[14] == 11122 and tr.db.saved.mount14 == 1002, "trinkets: mounting again remembers what is worn now")
  MOUNTED = false; Trinkets.Rotate()
  check(WORN[14] == 1002, "trinkets: and brings that back")

  -- Feign Death counts as dead for the game's check; really dead still waits.
  fresh(); UnitIsDeadOrGhost = function() return true end; FEIGN = true
  Trinkets.Choose(14, 1003)
  check(WORN[14] == 1003, "trinkets: a pick goes on during Feign Death")
  FEIGN = false; Trinkets.Choose(14, 1005)
  check(WORN[14] == 1003, "trinkets: but not while dead")
  UnitIsDeadOrGhost = realDead

  -- A flight is not riding.
  fresh(); MOUNTED, ON_TAXI = true, true; Trinkets.Rotate()
  check(WORN[14] == 1005 and #EQUIPS == 0, "trinkets: no mount trinket on a flight")
  ON_TAXI = false; Trinkets.Rotate()
  check(WORN[14] == 11122, "trinkets: but on your own mount")

  -- One that would bind is left to the player; one that never binds isn't.
  fresh(); UNBOUND[1002] = Enum.ItemBind.OnEquip; tr.db.list13 = { 1002, 1004 }; CD[1001] = 200; Trinkets.Rotate()
  check(WORN[13] == 1004 and #EQUIPS == 1, "trinkets: the rotation passes over one that would bind")
  Trinkets.Choose(13, 1002)
  check(WORN[13] == 1002, "trinkets: your own click still puts it on")
  fresh(); UNBOUND[1002] = Enum.ItemBind.None; tr.db.list13 = { 1002 }; CD[1001] = 200; Trinkets.Rotate()
  check(WORN[13] == 1002, "trinkets: one that never binds is no question")
  fresh(); UNBOUND[11122] = Enum.ItemBind.OnEquip; MOUNTED = true; Trinkets.Rotate()
  check(#EQUIPS == 0, "trinkets: nor does mounting put on one that would bind")
  -- The menu says why it is passed over.
  fresh(); UNBOUND[1002] = Enum.ItemBind.OnEquip; tr.db.list13 = { 1002 }; Trinkets.OpenMenu(13)
  local lines, addLine = {}, GameTooltip.AddLine
  GameTooltip.AddLine = function(_, text) lines[text] = true end
  Trinkets.Entries[1]._scripts.OnEnter(Trinkets.Entries[1]); GameTooltip.AddLine = addLine
  check(lines[ns.L.TRINKETS_ASKS], "trinkets: the menu says it waits for your click")
  -- Loot that can still be traded: the game's question ends the asking, until it was worn once.
  fresh(); tr.db.list13 = { 1002 }; CD[1001] = 200; refuse(); Trinkets.Rotate()
  fire("EQUIP_BIND_TRADEABLE_CONFIRM", 13, {})
  for _ = 1, 20 do now = now + 3; Trinkets.Rotate() end
  check(asks == 1, "trinkets: a swap the game asks about is asked for once (" .. asks .. ")")
  C_Item.EquipItemByName = sync; Trinkets.Choose(13, 1002); Trinkets.Rotate(); CD[1001] = nil; Trinkets.Choose(13, 1001); Trinkets.Rotate()
  CD[1001] = 200; Trinkets.Rotate() -- used
  check(WORN[13] == 1002, "trinkets: worn once, the rotation takes it again")

  -- What the rotation put on is said once it is there, not when it was asked for.
  local putOn = ns.L.TRINKETS_ROTATED:format("")
  putOn = putOn:sub(1, 6)
  local function saidSince(n)
    local count = 0
    for i = n + 1, #log do if log[i]:find("Gearbox Trinkets: " .. putOn, 1, true) then count = count + 1 end end
    return count
  end
  tr.db.chat = true
  fresh(); tr.db.list13 = { 1002 }; CD[1001] = 200; refuse()
  local n = #log; Trinkets.Rotate()
  check(asks == 1 and saidSince(n) == 0, "trinkets: a rotation swap is not announced when it is asked for")
  for _ = 1, 10 do Trinkets.Rotate() end
  check(asks == 1, "trinkets: nor asked for again while it is on its way")
  C_Item.EquipItemByName = sync; runUntil(now + 3); Trinkets.Rotate(); Trinkets.Rotate()
  check(WORN[13] == 1002 and saidSince(n) == 1, "trinkets: it is announced once it is worn, once")
  -- Refused over and over: a few tries, silence, a rest, and the next on the list meanwhile.
  fresh(); tr.db.list13 = { 1002 }; CD[1001] = 200; refuse(); n = #log
  Trinkets.Rotate(); runUntil(now + 50)
  check(asks == 3 and saidSince(n) == 0, "trinkets: a refused rotation swap is tried 3 times and never announced (" .. asks .. ")")
  C_Item.EquipItemByName = sync; runUntil(now + 30)
  check(WORN[13] == 1002 and saidSince(n) == 1, "trinkets: after a minute's rest it is tried again")
  fresh(); tr.db.list13 = { 1002, 1003 }; CD[1001] = 200
  C_Item.EquipItemByName = function(id, slot) if id ~= 1002 then sync(id, slot) end end
  Trinkets.Rotate(); runUntil(now + 12)
  check(WORN[13] == 1003, "trinkets: the next one on the list goes on instead of a refused one")
  C_Item.EquipItemByName = sync
  -- The player's own pick cancels what the rotation was waiting for.
  fresh(); tr.db.list13 = { 1002 }; CD[1001] = 200; refuse(); n = #log; Trinkets.Rotate()
  C_Item.EquipItemByName = sync; Trinkets.Choose(13, 1002); runUntil(now + 3)
  check(WORN[13] == 1002 and saidSince(n) == 0, "trinkets: a trinket you put on yourself is not announced as the rotation's")

  C_Item.GetItemInfo, UNBOUND = realInfo, {}
  fresh()
end

-- The player's own picks stay; a cooldown a moment ahead of our clock is no use. In both modes.
do
  local USED, SECOND, STEADY, LOW = 1001, 1002, 1003, 1005 -- STEADY and LOW have no Use: always ready
  local cooldown, equipItem, cool = C_Item.GetItemCooldown, C_Item.EquipItemByName, {}
  C_Item.GetItemCooldown = function(id) local c = cool[id]; if c then return c[1], c[2], true end return 0, 0, true end
  local function setup(prio, id)
    disable(tr); runUntil(now + 5); wipe(cool); wipe(tr.db.saved); CD, PAURAS = {}, {}
    MOUNTED, COMBAT = false, false
    tr.db.list13, tr.db.list14 = { USED, SECOND, STEADY, LOW }, {}
    tr.db.priorities13 = { [SECOND] = 3, [STEADY] = 2, [LOW] = 4 }
    tr.db.priorityMode, tr.db.rotation, tr.db.mount, tr.db.dawn = prio, true, true, "off"
    WORN[13], WORN[14] = id, 1004; TBAG = { 11122 }
    for _, other in ipairs(tr.db.list13) do if other ~= id then TBAG[#TBAG + 1] = other end end
    cool[USED] = { now, 600 }
    if not prio then cool[SECOND] = { now, 600 } end -- else it would go on by itself
    enable(tr); runUntil(now + 1); EQUIPS = {}
  end
  -- Time passes with a look every second, as the game's events bring.
  local function look(seconds) for _ = 1, seconds do runUntil(now + 1); Trinkets.Rotate() end end
  for _, prio in ipairs({ true, false }) do
    local mode = prio and " (priorities)" or " (list order)"
    setup(prio, STEADY); Trinkets.Choose(13, LOW); look(30)
    check(WORN[13] == LOW, "trinkets: your own pick is not swapped back" .. mode)
    local status; local addLine = GameTooltip.AddLine
    GameTooltip.AddLine = function(_, text) if text == ns.L.TRINKETS_WAIT_PICK then status = true end end
    Trinkets.Buttons[13]._scripts.OnEnter(Trinkets.Buttons[13]); GameTooltip.AddLine = addLine
    check(status, "trinkets: the slot's tooltip says it is your pick" .. mode)
    MOUNTED = true; tr.db.mount13 = 11122; look(1); Trinkets.Rotate(); look(5)
    local onMount = WORN[13]
    MOUNTED = false; tr.db.mount13 = 0; Trinkets.Rotate(); look(10)
    check(onMount == 11122 and WORN[13] == LOW, "trinkets: also after a ride" .. mode)
    cool[USED] = nil; Trinkets.Rotate()
    check(WORN[13] == USED, "trinkets: one that gets ready later takes your pick's place" .. mode)

    setup(prio, STEADY); COMBAT = true; Trinkets.Choose(13, LOW); COMBAT = false; Trinkets.Rotate(); look(30)
    check(WORN[13] == LOW, "trinkets: a pick queued in combat stays too" .. mode)
    setup(prio, STEADY); equipItem(LOW, 13); Trinkets.Rotate(); look(30)
    check(WORN[13] == LOW, "trinkets: and one put on in the character window" .. mode)

    setup(prio, STEADY); cool[SECOND] = nil; Trinkets.Choose(13, SECOND); look(1); cool[USED] = nil; look(30)
    check(WORN[13] == SECOND, "trinkets: a picked Use trinket stays until used" .. mode)
    cool[SECOND], cool[USED] = { now, 600 }, { now, 900 }; look(200) -- longer than an effect is guessed at
    check(WORN[13] == STEADY, "trinkets: and gives way once used" .. mode)
    Trinkets.Choose(13, SECOND); look(30)
    check(WORN[13] == SECOND, "trinkets: one picked while it cools down stays" .. mode)

    setup(prio, STEADY); Trinkets.Choose(13, LOW); look(5)
    Trinkets.OpenMenu(13); ALT = true
    for _, e in ipairs(Trinkets.Entries) do if e._shown and e.itemID == USED then e._scripts.OnClick(e) end end
    ALT = false; look(3)
    check(WORN[13] == STEADY, "trinkets: changing the list lets the rotation go on" .. mode)

    -- A trinket for the other slot that is worn here: what it leaves behind here is no pick.
    setup(prio, STEADY); WORN[14] = LOW; WORN[13] = STEADY; Trinkets.AsWorn(); look(1)
    Trinkets.Choose(14, STEADY); look(5); cool[SECOND] = nil; Trinkets.Rotate()
    check(WORN[14] == STEADY and WORN[13] == SECOND, "trinkets: what a pick for the other slot sends over is no pick" .. mode)

    -- Put on with 25 s left; the 30 s equip cooldown starts a little after our clock's now.
    setup(prio, STEADY); tr.db.list13 = { USED, LOW }; WORN[13] = LOW; TBAG = { USED }; Trinkets.AsWorn()
    cool[USED] = { now - 575, 600 }; EQUIPS = {}
    C_Item.EquipItemByName = function(id, slot) equipItem(id, slot); if id == USED then cool[id] = { now + 0.5, 30 } end end
    for _ = 1, 20 do Trinkets.Rotate(); now = now + 0.1 end
    look(5); C_Item.EquipItemByName = equipItem
    check(WORN[13] == USED and #EQUIPS == 1, "trinkets: one just put on is not taken for used (" .. #EQUIPS .. " swaps)" .. mode)
  end
  C_Item.GetItemCooldown = cooldown
end

-- Keys: Bindings.xml names the buttons the module makes, and each has a name on the Keybindings page.
do
  local file = assert(io.open(HOME .. "Bindings.xml")); local xml = file:read("*a"); file:close()
  local listed = 0
  for name, category in xml:gmatch('<Binding name="([^"]+)"[^>]-category="([^"]+)"') do
    listed = listed + 1
    local button = _G[name:match("^CLICK (.+):LeftButton$")]
    check(button and type(_G["BINDING_NAME_" .. name]) == "string" and _G[category] == "ForeverGearbox",
      "trinkets: the key " .. name .. " has a button and a name")
  end
  local k13, k14 = Trinkets.KeyButtons[13], Trinkets.KeyButtons[14]
  enable(tr)
  check(listed == 3 and k13:GetAttribute("type1") == "item" and k13:GetAttribute("item") == "13" and k14:GetAttribute("item") == "14",
    "trinkets: the two keys use the two slots")
  check(k13:GetAttribute("useOnKeyDown") == nil and not k13._shown, "trinkets: on press or release as the player has it set, from a hidden button")
  local hot = Trinkets.Buttons[13].HotKey
  fire("UPDATE_BINDINGS")
  check(not hot._shown, "trinkets: no key set, none shown")
  BINDINGS["CLICK ForeverGearboxTrinketKey1:LeftButton"] = "SHIFT-F"; fire("UPDATE_BINDINGS")
  check(hot._shown and hot._text == "s-F" and not Trinkets.Buttons[14].HotKey._shown, "trinkets: a slot's key shows on its button")
  BINDINGS = {}; fire("UPDATE_BINDINGS")
  check(not hot._shown, "trinkets: and goes when it is cleared")
  disable(tr)
  check(k13:GetAttribute("type1") == nil and k14:GetAttribute("type1") == nil, "trinkets: turned off, the keys do nothing")
  COMBAT = true; enable(tr)
  check(k13:GetAttribute("type1") == nil, "trinkets: nothing secure changes in combat")
  COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED")
  check(k13:GetAttribute("type1") == "item", "trinkets: the keys work once it is over")
end

-- The ready alert: only for a trinket that was used, once it is ready in its slot.
do
  local cooldown, cool = C_Item.GetItemCooldown, {} -- item ID -> { start, duration }
  C_Item.GetItemCooldown = function(id)
    local c = cool[id]
    if c and c[1] + c[2] > now then return c[1], c[2], true end
    return 0, 0, true
  end
  local button, pulses = Trinkets.Buttons[13], 0
  button.SpellHighlightAnim.Play = function() pulses = pulses + 1 end
  local glow = button.SpellHighlightTexture
  local function setup()
    disable(tr); wipe(tr.db.saved); MOUNTED = false; COMBAT = false; PAURAS = {}
    tr.db.rotation, tr.db.list13, tr.db.list14, tr.db.ready, tr.db.readySound = false, {}, {}, true, false
    WORN[13], WORN[14], TBAG, cool, pulses, SOUNDS = 1001, 1005, { 1002, 1003 }, {}, 0, {}
    enable(tr); runUntil(now + 1)
  end
  local function use(id, seconds) cool[id] = { now, seconds }; fire("BAG_UPDATE_COOLDOWN"); runUntil(now + 1) end

  setup(); use(1001, 120); runUntil(now + 110)
  check(pulses == 0 and not glow._shown, "trinkets: no alert while it cools down")
  COMBAT = true; runUntil(now + 10)
  check(pulses == 1 and glow._shown and #SOUNDS == 0, "trinkets: a used trinket ready again pulses once, in combat too, without a sound")
  runUntil(now + 3); COMBAT = false
  check(not glow._shown, "trinkets: the pulse ends by itself")
  runUntil(now + 60); fire("BAG_UPDATE_COOLDOWN"); runUntil(now + 1)
  check(pulses == 1, "trinkets: and does not come again")

  setup(); tr.db.readySound = true; use(1001, 120); runUntil(now + 125)
  check(pulses == 1 and #SOUNDS == 1 and SOUNDS[1] == SOUNDKIT.MAP_PING, "trinkets: with the sound on, one ping")

  setup()
  C_Item.EquipItemByName(1002, 13); use(1002, 30); runUntil(now + 40)
  check(pulses == 0, "trinkets: the 30 s after putting one on are no alert")

  -- Used, swapped out, and back on for its last seconds: the 30 s equip cooldown is waited out.
  setup(); use(1001, 120); C_Item.EquipItemByName(1003, 13); fire("PLAYER_EQUIPMENT_CHANGED"); runUntil(now + 95)
  C_Item.EquipItemByName(1001, 13); use(1001, 30); runUntil(now + 26)
  check(pulses == 0, "trinkets: a used one back on is not ready before its equip cooldown ends")
  runUntil(now + 5)
  check(pulses == 1, "trinkets: and alerts then")

  setup(); use(1001, 120); C_Item.EquipItemByName(1003, 13); fire("PLAYER_EQUIPMENT_CHANGED"); runUntil(now + 200)
  C_Item.EquipItemByName(1001, 13); use(1001, 30); runUntil(now + 40)
  check(pulses == 0, "trinkets: one that got ready in the bags does not alert when put on")

  setup(); use(1001, 120); ns.SetOption(tr, "ready", false); runUntil(now + 130)
  check(pulses == 0, "trinkets: no alert with the option off")
  setup(); use(1001, 120); runUntil(now + 120); disable(tr)
  check(not glow._shown, "trinkets: turning the module off ends the pulse")
  C_Item.GetItemCooldown = cooldown
  tr.db.rotation, tr.db.readySound = true, false
end
disable(tr)

GetInventoryItemID, C_Container.GetContainerNumSlots, C_Container.GetContainerItemID = oldWorn, oldSlots, oldID
C_Item.GetItemInfoInstant, C_Item.GetItemSpell, C_Item.GetItemCooldown = oldInstant, oldSpell, oldCooldown
C_Item.EquipItemByName, C_UnitAuras.GetPlayerAuraBySpellID = oldEquip, oldAura
