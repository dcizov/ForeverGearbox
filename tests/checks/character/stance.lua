-- Buff Reminder: Defensive Stance for a Warrior tanking a dungeon group.
local br = GB.modules.ExtrasBuffReminder
local oldClass, oldForm, oldRole, oldSlot, oldInfo = UnitClass, GetShapeshiftFormID, UnitGroupRolesAssigned,
  GetInventoryItemID, C_Item.GetItemInfoInstant
local oldInstance, oldGroup, oldArmor, oldSub, oldAuras = INSTANCE, INGROUP, Enum.ItemClass.Armor, Enum.ItemArmorSubclass, AURAS
local FORM, ROLE, OFFHAND = 17, "TANK", nil
Enum.ItemClass.Armor, Enum.ItemArmorSubclass = 4, { Shield = 6 }
UnitClass = function() return "Warrior", "WARRIOR" end
GetShapeshiftFormID = function() return FORM end
UnitGroupRolesAssigned = function() return ROLE end
GetInventoryItemID = function(_, slot) if slot == 17 then return OFFHAND end end
C_Item.GetItemInfoInstant = function(id) if id == 2362 then return id, nil, nil, nil, 1, 4, 6 end return id, nil, nil, nil, 1, 2, 7 end
SPELLNAMES[71] = "Defensive Stance"; KNOWN[71] = true
AURAS, INSTANCE, INGROUP = {}, { true, "party", 1 }, true
disable(br); enable(br)
local function stance()
  for _, row in ipairs(ns.BuffReminder.Wanted()) do if row.key == "stance" then return row end end
end
local row = stance()
check(row and row.spell == 71 and row.warn and row.title == ns.L.BUFFREM_STANCE_ROW:format("Defensive Stance"),
  "stance: a tank in another stance in a dungeon group is reminded")
FORM = 18; check(not stance(), "stance: not in Defensive Stance"); FORM = 17
ROLE = "DAMAGER"; OFFHAND = 2362; check(not stance(), "stance: not with another role, shield or not")
ROLE = "NONE"; check(stance() ~= nil, "stance: a shield counts while no role is set")
OFFHAND = 25; check(not stance(), "stance: a second weapon is no shield")
OFFHAND = nil; check(not stance(), "stance: no role and no shield, no reminder"); ROLE = "TANK"
INGROUP = false; check(not stance(), "stance: not alone"); INGROUP = true
INSTANCE = { false, "none", 0 }; check(not stance(), "stance: not outdoors")
INSTANCE = { true, "pvp", 1 }; check(not stance(), "stance: not in a battleground"); INSTANCE = { true, "raid", 1 }
check(stance() ~= nil, "stance: in a raid too")
KNOWN[71] = nil; check(not stance(), "stance: not before it is learned"); KNOWN[71] = true
local secret = {}; SECRET[secret] = true; FORM = secret
check(not stance(), "stance: a stance the game hides says nothing"); FORM = 17
br.db.stance = false; check(not stance(), "stance: off, no reminder"); br.db.stance = true
KNOWN[71] = nil
UnitClass, GetShapeshiftFormID, UnitGroupRolesAssigned, GetInventoryItemID, C_Item.GetItemInfoInstant =
  oldClass, oldForm, oldRole, oldSlot, oldInfo
INSTANCE, INGROUP, Enum.ItemClass.Armor, Enum.ItemArmorSubclass, AURAS = oldInstance, oldGroup, oldArmor, oldSub, oldAuras
disable(br); enable(br)
