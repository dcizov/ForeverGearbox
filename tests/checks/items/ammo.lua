-- Ammo Count: quiver space and buying the equipped ammo.
local ac = GB.modules.ExtrasAmmoCount
local A = ns.Test.AmmoCount
local Lx = ns.L
local savedMoney = MONEY
local savedBags, savedPrice, savedLimit, savedStack = BAGS[3030], VENDOR[1].price, GB.modules.ExtrasStockpile.db.spendLimit, C_Item.GetItemMaxStackSizeByID
AMMO = 3030; ITEMCLASS[3030] = { 6, 2 }; BAGS[3030] = 300
function GetInventoryItemID(_, slot) if slot == 0 then return AMMO end end
FAMILY = { [2] = 1 }
C_Container.GetContainerNumFreeSlots = function(b) return 3, FAMILY[b] or 0 end
-- Bag 2 is a quiver of 8 slots: two stacks of 150 arrows, six empty.
QUIVERBAG = { { itemID = 3030, stackCount = 150 }, { itemID = 3030, stackCount = 150 } }
local oldSlots, oldInfo = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo
C_Container.GetContainerNumSlots = function(b) if b == 2 then return 8 end return oldSlots(b) end
C_Container.GetContainerItemInfo = function(b, s) if b == 2 then return QUIVERBAG[s] end return oldInfo(b, s) end
C_Item.GetItemMaxStackSizeByID = function() return 200 end
disable(ac); enable(ac)

local space = A.Space(3030)
check(space.slots == 8 and space.free == 6 and space.held == 300 and space.room == 6 * 200 + 2 * 50 and space.capacity == 1600,
  "ammo: quiver space counts empty slots and part stacks")
ac.db.showSpace = "both"; ac.OnOptionChanged(ac, "showSpace"); runUntil(now + 0.2)
local shown
for _, c in ipairs(CharacterBag1Slot._children or {}) do if c._shown then shown = c._text end end
check(shown == "300/1600", "ammo: the bag button can show carried / quiver space")
ac.db.showSpace = "count"

-- Fill: exactly the room left, so nothing spills.
check(A.Wanted(3030) == 1300, "ammo: filling buys exactly what fits in the quiver")
ac.db.buyTo = "amount"; ac.db.buyAmount = 1000
check(A.Wanted(3030) == 700, "ammo: or up to the amount you want to carry")
ac.db.buyTo = "fill"

-- At a merchant who sells it.
MerchantFrame._shown = true; MONEY = 1000000; BUYS = {}; MONEY = savedMoney
VENDOR[1].price = 50; GB.modules.ExtrasStockpile.db.spendLimit = 0 -- as other checks left them
ac.db.buy = false; A.Buy(0); runUntil(now + 5)
check(#BUYS == 0, "ammo: buys nothing while buying is off")
ac.db.buy = true
A.Buy(0); runUntil(now + 30)
local bought = 0
for _, b in ipairs(BUYS) do if b.id == 3030 then bought = bought + b.n end end
check(bought == 1300, "ammo: buys to fill the quiver at the merchant")
-- Stockpile off: buys on its own, within the money.
local stock = GB.modules.ExtrasStockpile
disable(stock); BUYS = {}; MONEY = 50 * 3 -- three bundles' worth
A.Buy(0)
bought = 0
for _, b in ipairs(BUYS) do if b.id == 3030 then bought = bought + b.n end end
check(bought == 600, "ammo: without Stockpile, buys what the money allows")
check(log[#log] and log[#log]:find("600"), "ammo: says in chat how much it bought")
local ammo = GB.modules.ExtrasAmmoCount
ammo.db.chat = false; BUYS = {}; MONEY = 50 * 3; local lines = #log
A.Buy(0)
check(#BUYS > 0 and #log == lines, "ammo: with Chat Messages off, buys without a chat line")
ammo.db.chat = true
enable(stock)
-- No ammo equipped: nothing.
AMMO = nil; BUYS = {}; A.Buy(0)
check(#BUYS == 0, "ammo: nothing to buy with no ammo equipped")
ac.db.buy = false; MerchantFrame._shown = false
C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo = oldSlots, oldInfo
runUntil(now + 5)
AMMO = 2512
BAGS[3030], VENDOR[1].price, C_Item.GetItemMaxStackSizeByID = savedBags, savedPrice, savedStack
GB.modules.ExtrasStockpile.db.spendLimit = savedLimit
BUYS = {}; MONEY = savedMoney
