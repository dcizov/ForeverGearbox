-- Stockpile (vendor restock, window, tooltip, limits, copy/remove) and Hide Player Power Bar.

-- Values the checks below keep between steps (locals, so other check files never see them).
local _, busyOK, busyWhy, copied, copyOK, icon, icon2, icon3, row

-- Vendor visit: 340 of 1000 arrows, 200 to a bundle.
MerchantFrame:Show(); fire("MERCHANT_SHOW"); runTimers()
do
  local tab
  for _, f in ipairs(FRAMES) do if f._parent == MerchantFrame and f._template == "LargeSideTabButtonTemplate" then tab = f end end
  check(tab and tab._shown and tab._point and tab._point[1] == "TOPLEFT" and tab._point[3] == "TOPRIGHT" and tab._point[5] == -30,
    "stockpile: a side tab on the vendor window's right edge, where Blizzard puts them")
  local win = _G.ForeverGearboxStockpile
  check(tab._checked == true, "stockpile: the tab shows checked while the docked window is open")
  tab._mouseUp(tab, "LeftButton", true)
  check(not win:IsShown() and tab._checked == false, "stockpile: clicking the tab closes the window")
  tab._mouseUp(tab, "LeftButton", true)
  check(win:IsShown() and tab._checked == true, "stockpile: and opens it docked again")
end
check(#BUYS == 1 and BUYS[1].n == 660, "bought exactly the 660 arrows missing, in one lot (" .. tostring(BUYS[1] and BUYS[1].n) .. ")")
check(BAGS[3030] == 1000, "bags hold 1000")
check(_G.ForeverGearboxStockpile and _G.ForeverGearboxStockpile:IsShown(), "window docked open at vendor")
check(_G.ForeverGearboxStockpile._w == 336, "stockpile: the window is as wide as the vendor window")
check(#provider.list == 1, "window lists one item")
row = mock(); initializer(row, provider.list[1]); check(row.status ~= nil, "row built")
check(not row.status._text:find("/", 1, true), "stockpile: the row says what you have; the target is only in its box")


-- Tooltip line and vendor mark.
TOOLTIPBY.ExtrasStockpile(GameTooltip, { id = 3030 })
check(log[#log]:find("1000 / 1000"), "tooltip shows have / target")
icon = mock(); icon.GetParent = function() return mock() end
WALKS.ExtrasStockpile[1](icon, "item:3030"); check(icon._mark == true, "list item marked at vendor")
icon2 = mock(); icon2.GetParent = icon.GetParent
WALKS.ExtrasStockpile[1](icon2, "item:159"); check(not icon2._mark, "other item unmarked")
sp.db.merchant = false
icon3 = mock(); icon3.GetParent = icon.GetParent
WALKS.ExtrasStockpile[1](icon3, "item:3030"); check(not icon3._mark, "stockpile: no vendor marks with the option off")
sp.db.merchant = true

-- The marks on the merchant's own buttons (Core/ItemMarks.lua).
do
  local shown, page, tab = MerchantFrame:IsShown(), MerchantFrame.page, MerchantFrame.selectedTab
  local oldNum, oldLink, oldUpdate = GetMerchantNumItems, GetMerchantItemLink, MerchantFrame_UpdateMerchantInfo
  local oldBuyback = MerchantFrame_UpdateBuybackInfo
  MerchantFrame_UpdateBuybackInfo = function() end
  local links = { "item:3030", "item:159" }
  GetMerchantNumItems = function() return #links end
  GetMerchantItemLink = function(i) return links[i] end
  MerchantFrame_UpdateMerchantInfo = function() end
  for i = 1, 2 do _G["MerchantItem" .. i .. "ItemButton"] = CreateFrame("Button") end
  local before = #FRAMES
  local function marked(i)
    for n = before + 1, #FRAMES do
      if FRAMES[n]:GetParent() == _G["MerchantItem" .. i .. "ItemButton"] then return FRAMES[n]:IsShown() end
    end
    return false
  end
  MerchantFrame:Show()
  MerchantFrame.page, MerchantFrame.selectedTab = 1, 1
  disable(sp); enable(sp)
  check(marked(1) and not marked(2), "merchant marks: only the listed item's button")
  links = { "item:159", "item:3030" }
  MerchantFrame_UpdateMerchantInfo()
  check(marked(2) and not marked(1), "merchant marks: follow the merchant's page")
  MerchantFrame.selectedTab = 2
  MerchantFrame_UpdateBuybackInfo() -- on this tab the game calls only this one
  check(not marked(1) and not marked(2), "merchant marks: none on the buyback tab")
  MerchantFrame.selectedTab = 1
  MerchantFrame_UpdateMerchantInfo()
  local on = marked(2)
  disable(sp)
  local off = not marked(2)
  MerchantFrame_UpdateMerchantInfo()
  check(on and off and not marked(2), "merchant marks: gone, and stay gone, with the module off")
  enable(sp)
  MerchantItem1ItemButton, MerchantItem2ItemButton = nil, nil
  MerchantFrame.page, MerchantFrame.selectedTab = page, tab
  GetMerchantNumItems, GetMerchantItemLink, MerchantFrame_UpdateMerchantInfo = oldNum, oldLink, oldUpdate
  MerchantFrame_UpdateBuybackInfo = oldBuyback
  MerchantFrame:SetShown(shown)
end

-- Spending limit: 1 bundle's worth.
BUYS = {}; BAGS[3030] = 0; sp.db.spendLimit = 0; MerchantFrame:Hide(); fire("MERCHANT_CLOSED")
Stockpile.SetTarget(3030, 1000)
sp.db.spendLimit = 0
MerchantFrame:Show()
-- spendLimit is gold: test gold shortage instead (spend limit math shares the path).
MONEY = 120; Stockpile.BuyNow(); runTimers()
check(#BUYS == 1 and BUYS[1].n == 480, "with 120c, bought only the 480 arrows it could pay for (" .. tostring(BUYS[1] and BUYS[1].n) .. ")")
MONEY = 1000000; BUYS = {}; BAGS[3030] = 0
sp.db.spendLimit = 5 -- 5g = 50000c, plenty
Stockpile.BuyNow()
busyOK, busyWhy = Stockpile.BuyNow()
check(busyOK == false and busyWhy == "STOCKPILE_BUSY" and ns.L.STOCKPILE_BUSY ~= nil, "a second Buy Now while buying says it's busy")
runTimers()
check(BUYS[1] and BUYS[1].n == 1000, "with a 5g limit the whole 1000 is bought")

-- A lot that lands in the bags in pieces is not bought again; Round Up to Bundles buys whole bundles.
do
  local oldBuy = BuyMerchantItem
  BuyMerchantItem = function(i, n)
    local v = VENDOR[i]; BUYS[#BUYS+1] = { id = v.id, n = n }
    C_Timer.After(0.15, function() BAGS[v.id] = (BAGS[v.id] or 0) + math.floor(n / 2) end)
    C_Timer.After(0.6, function() BAGS[v.id] = (BAGS[v.id] or 0) + n - math.floor(n / 2) end)
  end
  BUYS = {}; BAGS[3030] = 950; sp.db.spendLimit = 0
  Stockpile.BuyNow(); runTimers()
  check(#BUYS == 1 and BUYS[1].n == 50 and BAGS[3030] == 1000, "stockpile: 950 of 1000 buys 50, once, even when they arrive in two parts")
  BuyMerchantItem = oldBuy
  BUYS = {}; BAGS[3030] = 950; sp.db.wholeBundles = true
  Stockpile.BuyNow(); runTimers()
  check(#BUYS == 1 and BUYS[1].n == 200, "stockpile: Round Up to Bundles buys a whole bundle of 200")
  -- A cap ends on a whole bundle too: gold for a bundle and a half buys one; for half a one, none.
  local gold, price = MONEY, VENDOR[1].price
  VENDOR[1].price = 100
  BUYS = {}; BAGS[3030] = 400; MONEY = 150; Stockpile.BuyNow(); runTimers()
  check(#BUYS == 1 and BUYS[1].n == 200, "stockpile: Round Up to Bundles with little gold buys whole bundles only")
  BUYS = {}; BAGS[3030] = 400; MONEY = 50; Stockpile.BuyNow(); runTimers()
  check(#BUYS == 0 and not Stockpile.IsBuying(), "stockpile: and none when it doesn't pay for one")
  MONEY = gold
  sp.db.wholeBundles = false; BAGS[3030] = 0
  -- The merchant closed with a lot on its way: it is still counted and reported.
  BUYS = {}; Stockpile.BuyNow(); MerchantFrame:Hide(); fire("MERCHANT_CLOSED"); local lines = #log; runTimers()
  check(#BUYS == 1 and #log == lines + 1 and log[#log]:find("1000", 1, true) and not Stockpile.IsBuying(),
    "stockpile: closing the merchant mid-purchase still says what was bought")
  -- Open again before it lands: the old purchase ends, the new visit buys on its own.
  BUYS = {}; BAGS[3030] = 0; local auto = sp.db.autoBuy; sp.db.autoBuy = true
  MerchantFrame:Show(); Stockpile.BuyNow(); fire("MERCHANT_CLOSED"); fire("MERCHANT_SHOW"); runTimers()
  check(#BUYS == 1 and BAGS[3030] == 1000 and not Stockpile.IsBuying(), "stockpile: reopened at once, nothing is bought twice")
  -- With lots left to buy and the first one slow: the new visit waits for it, then buys on its own limit.
  local most, purse = VENDOR[1].max, MONEY
  BUYS = {}; BAGS[3030] = 0; MONEY = 100 * 10000; sp.db.spendLimit = 2
  VENDOR[1].max, VENDOR[1].price = 200, 10000 -- 1 gold for 200, a lot at a time
  BuyMerchantItem = function(i, n)
    local v, wait = VENDOR[i], #BUYS == 0 and 1.5 or 0.1
    BUYS[#BUYS + 1] = { id = v.id, n = n }
    C_Timer.After(wait, function() BAGS[v.id] = BAGS[v.id] + n end)
  end
  Stockpile.BuyNow(); fire("MERCHANT_CLOSED"); fire("MERCHANT_SHOW"); runTimers()
  check(BAGS[3030] == 600 and not Stockpile.IsBuying(),
    "stockpile: reopened during a slow purchase, the new visit buys for its own 2 gold after it (" .. BAGS[3030] .. ")")
  BuyMerchantItem, VENDOR[1].max, MONEY, sp.db.spendLimit = oldBuy, most, purse, 0
  sp.db.autoBuy = auto; VENDOR[1].price = price; BAGS[3030] = 0
end

-- Shopping List: short items go to Auctionator as a list, or are searched one by one at the house.
do
  MerchantFrame:Hide(); fire("MERCHANT_CLOSED")
  BAGS[3030] = 400; Stockpile.SetTarget(3030, 1000)
  local short = Stockpile.ShoppingList()
  check(#short >= 1 and short[1].itemID == 3030 and short[1].need == 600, "stockpile: the shopping list holds what the list is short of")
  check(select(2, Stockpile.Shop()) == "STOCKPILE_OPEN_AUCTION_FIRST", "stockpile: without Auctionator, Shopping List needs the auction house open")
  local sentName, sentItems
  Auctionator = { API = { v1 = { CreateShoppingList = function(_, name, items) sentName, sentItems = name, items end,
    ConvertToSearchString = function(_, t) return t.searchString .. ";" .. t.quantity end } } }
  check(Stockpile.Shop() == true and sentName == ns.L.STOCKPILE_LIST_NAME and sentItems[1]:find(";600$"),
    "stockpile: with Auctionator it becomes a shopping list with the amounts missing")
  Auctionator = nil
  local searched, oldName = nil, C_Item.GetItemNameByID
  C_Item.GetItemNameByID = function(id) return id == 3030 and "Rough Arrow" or oldName(id) end
  AuctionHouseFrame = { IsShown = function() return true end, SetSearchText = function(_, t) searched = t; return true end,
    SearchBar = { StartSearch = function() end } }
  check(Stockpile.Shop() == true and searched ~= nil, "stockpile: at the auction house it searches the next item in the Buy tab")
  AuctionHouseFrame = nil; C_Item.GetItemNameByID = oldName
  BAGS[3030] = 0; MerchantFrame:Show()
end

-- Copy from another character, then remove.
copyOK, _, copied = Stockpile.CopyFrom("Player-1-OTHER")
check(copyOK and Stockpile.Items()[159] == 20 and copied.added == 1 and copied.name == "Other - Realm", "copied list from other character (says how many, from whom)")
check(select(2, Stockpile.CopyFrom("Player-NOBODY")) == "STOCKPILE_NO_OTHER_LISTS", "copying from nobody says why")
Stockpile.RemoveItem(159); check(Stockpile.Items()[159] == nil, "removed item")

-- Stockpile off: window closes, slash says so.
disable(sp); check(not _G.ForeverGearboxStockpile:IsShown(), "window hidden when module turns off")
SlashCmdList.FGBSTOCKPILE(""); local errs = UIErrorsFrame.errors
check(errs[#errs] and errs[#errs]:find("is off"), "slash command says the module is off, as red error text")
enable(sp); ForeverGearbox_OnCompartmentClick(nil, "RightButton"); check(opened == "ExtrasStockpile", "options open the module's page")
sp.db.autoBuy = false; MerchantFrame:Show(); fire("MERCHANT_SHOW"); runTimers() -- a new visit: its limit starts over
VENDOR[1].price = 5000; BUYS = {}; BAGS[3030] = 0; sp.db.spendLimit = 1; Stockpile.BuyNow(); runTimers()
check(#BUYS == 1 and BUYS[1].n == 400, "1g limit at 50s a bundle buys 2 bundles (" .. tostring(BUYS[1] and BUYS[1].n) .. ")")
BUYS = {}; BAGS[3030] = 0; Stockpile.BuyNow(); runTimers()
check(#BUYS == 0, "the limit counts the whole visit: a second Buy Now spends nothing more")
check(not Stockpile.IsBuying(), "not left buying after the limit")
local realBuy = BuyMerchantItem
_G.BuyMerchantItem = function() error("vendor broke") end
local seterr = geterrorhandler; local caught
_G.geterrorhandler = function() return function(e) caught = e end end
MerchantFrame:Show(); fire("MERCHANT_SHOW"); runTimers(); BAGS[3030] = 0; Stockpile.BuyNow(); runTimers()
_G.BuyMerchantItem, _G.geterrorhandler = realBuy, seterr
check(caught and not Stockpile.IsBuying(), "an error mid-purchase is reported and doesn't leave Stockpile stuck buying")

do -- The addon compartment entry: Stockpile's list while it is on, the settings while it is off.
  local opened, oldOpen = 0, ns.OpenSettings
  ns.OpenSettings = function() opened = opened + 1 end
  disable(sp); ForeverGearbox_OnCompartmentClick(nil, "LeftButton")
  local whenOff = opened
  enable(sp); ForeverGearbox_OnCompartmentClick(nil, "LeftButton")
  check(whenOff == 1 and opened == 1 and ForeverGearboxStockpile:IsShown(), "stockpile: the compartment entry opens the settings while Stockpile is off")
  ForeverGearboxStockpile:Hide()
  ns.OpenSettings = oldOpen
end

do -- Class Reagents: what the spells the player knows use up, added to the list.
  local L, oldClass, oldMenu, items = ns.L, UnitClass, MenuUtil.CreateContextMenu, Stockpile.Items()
  local saved, known = {}, {}
  for id, target in pairs(items) do saved[id] = target; items[id] = nil end
  local function class(token) UnitClass = function() return token, token end end
  local function know(...) for _, id in ipairs({ ... }) do known[id] = KNOWN[id] or false; KNOWN[id] = true end end
  local function forget(...) for _, id in ipairs({ ... }) do KNOWN[id] = nil end end
  local function clear() for id in pairs(items) do items[id] = nil end end
  local function listed()
    local ids = {}
    for id, target in pairs(items) do ids[#ids + 1] = id .. "x" .. target end
    table.sort(ids)
    return table.concat(ids, ",")
  end

  class("HUNTER")
  check(not Stockpile.HasClassReagents() and #Stockpile.ClassReagents() == 0, "class reagents: none for a class whose spells use none")
  class("MAGE")
  local ok, why = Stockpile.AddClassReagents()
  check(Stockpile.HasClassReagents() and not ok and why == "STOCKPILE_REAGENTS_NONE" and listed() == "",
    "class reagents: nothing for spells not learned, and it says so")
  know(3567, 130); items[17056] = 3
  local added; ok, why, added = Stockpile.AddClassReagents()
  check(ok and added == 1 and listed() == "17031x5,17056x3",
    "class reagents: adds what learned spells use, and leaves an amount already set (" .. listed() .. ")")
  ok = Stockpile.AddClassReagents()
  check(not ok and listed() == "17031x5,17056x3", "class reagents: a second click adds nothing")
  forget(3567, 130); clear()

  class("DRUID"); know(20484, 20739, 20742); Stockpile.AddClassReagents()
  check(listed() == "17036x5", "class reagents: only the highest rank's seed (" .. listed() .. ")")
  forget(20484, 20739, 20742); clear()

  class("PRIEST"); know(21562); Stockpile.AddClassReagents()
  check(listed() == "17028x20", "class reagents: Holy Candles for the first rank (" .. listed() .. ")")
  clear(); know(21564); Stockpile.AddClassReagents()
  check(listed() == "17029x20", "class reagents: only Sacred Candles once the second rank is known (" .. listed() .. ")")
  forget(21562, 21564); clear()

  -- In the window: the Copy From menu offers them, with no other character's list needed.
  local lists, others = sp.db.lists, {}
  for key, list in pairs(lists) do if list.items ~= items then others[key] = list; lists[key] = nil end end
  class("SHAMAN"); know(20608)
  local entry, click
  MenuUtil.CreateContextMenu = function(_, build)
    build(nil, { CreateTitle = function() end, CreateButton = function(_, text, fn) entry, click = text, fn end })
  end
  SlashCmdList.FGBSTOCKPILE("")
  if not ForeverGearboxStockpile:IsShown() then SlashCmdList.FGBSTOCKPILE("") end
  runTimers()
  local copy
  for _, f in ipairs(FRAMES) do if f._parent == ForeverGearboxStockpile and f._text == L.STOCKPILE_COPY_FROM then copy = f end end
  check(copy and copy:IsShown(), "class reagents: the list's menu button shows while some are missing")
  if copy then copy._scripts.OnClick(copy) end
  check(entry == L.STOCKPILE_REAGENTS .. " (1)", "class reagents: the menu offers them with their number (" .. tostring(entry) .. ")")
  if click then click() end
  runTimers()
  check(listed() == "17030x5" and copy and not copy:IsShown(), "class reagents: picked, they are on the list and the button goes")
  ForeverGearboxStockpile:Hide()
  disable(sp); ok, why = Stockpile.AddClassReagents(); enable(sp)
  check(not ok and why == "MODULE_OFF", "class reagents: not while Stockpile is off")

  for key, list in pairs(others) do lists[key] = list end
  for id, was in pairs(known) do KNOWN[id] = was or nil end
  UnitClass, MenuUtil.CreateContextMenu = oldClass, oldMenu
  items = Stockpile.Items(); clear()
  for id, target in pairs(saved) do items[id] = target end
end
