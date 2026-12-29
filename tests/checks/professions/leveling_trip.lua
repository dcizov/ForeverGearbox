-- Profession Leveling's trip and auction helpers on their own (LevelingTrip.lua, LevelingAuction.lua):
-- merchants of an item, the list price, the trainer, the next stop, the Auctionator list, the queue.
local SkillUp = ns.SkillUp
local su = GB.modules.ExtrasSkillUp
local L = ns.L

-- A flat world: map m's point (x, y) is at (m * 1000 + x * 1000, y * 1000) yards; you stand at 0, 0.
C_Map = C_Map or {}
C_Map.GetBestMapForUnit = function() return 1 end
C_Map.GetPlayerMapPosition = function() return { x = 0, y = 0 } end
C_Map.GetWorldPosFromMapPos = function(mapID, v) return 1, { x = mapID * 1000 + v.x * 1000, y = v.y * 1000 } end
C_Map.GetMapInfo = function(mapID) return { name = "Zone" .. mapID } end
function CreateVector2D(x, y) return { x = x, y = y } end
ns.Test.LevelingTrip.ForgetPlaces()
local saved = { shops = su.db.shops, trainers = su.db.trainerSpots }

-- Merchants: those you met that sell it, nearest first, at most `limit`.
su.db.shops = {
  [11] = { name = "Middle", mapID = 1, x = 0.5, y = 0, items = { [901] = true } },
  [12] = { name = "Close", mapID = 1, x = 0.1, y = 0, items = { [901] = true, [902] = true } },
  [13] = { name = "Away", mapID = 2, x = 0, y = 0, items = { [901] = true } },
  [14] = { name = "Other", mapID = 1, x = 0, y = 0, items = { [903] = true } },
}
local names = {}
for _, p in ipairs(SkillUp.Merchants(901)) do names[#names + 1] = p.name end
check(table.concat(names, ",") == "Close,Middle,Away", "trip: an item's merchants, nearest first (" .. table.concat(names, ",") .. ")")
check(#SkillUp.Merchants(901, 2) == 2 and SkillUp.Merchants(901, 2)[2].name == "Middle", "trip: no more merchants than asked for")
check(#SkillUp.Merchants(904) == 0 and #SkillUp.Merchants("x") == 0, "trip: none for an item no one is known to sell, nor for a bad ID")
check(SkillUp.KnownSeller(902) and not SkillUp.KnownSeller(904), "trip: a merchant you met is a known seller")

-- The client's list price counts only for an item a merchant is known to sell.
local listed
for id, price in pairs(ns.VendorPrices or {}) do if price > 0 then listed = id break end end
if listed then
  su.db.shops[15] = { name = "Lister", mapID = 1, x = 0.2, y = 0, items = { [listed] = true } }
  check(SkillUp.ListPrice(listed) == ns.VendorPrices[listed], "trip: the client's list price for an item a merchant you met sells")
  su.db.shops[15] = nil
  check(SkillUp.KnownSeller(listed) or SkillUp.ListPrice(listed) == nil, "trip: no list price when no merchant is known to sell it")
end

-- Trainers: the nearest one you met that teaches the profession.
su.db.trainerSpots = {
  [21] = { name = "Far Teacher", mapID = 3, x = 0, y = 0, profession = "Tailoring" },
  [22] = { name = "Near Teacher", mapID = 1, x = 0.3, y = 0, profession = "Tailoring" },
  [23] = { name = "Smith", mapID = 1, x = 0, y = 0, profession = "Blacksmithing" },
}
local trainer = SkillUp.NearestTrainer({ Tailoring = true }, 197)
check(trainer and trainer.name == "Near Teacher", "trip: the nearest trainer of the profession, not another's")
check(SkillUp.NearestTrainer({ Cooking = true }, 185) == nil, "trip: no trainer for a profession none was met for")

-- The next stop: the first not done after the one you were at, wrapping round; trainers once trained.
local spot = { name = "S", mapID = 1, x = 0, y = 0 }
local stops = {
  { kind = "merchant", place = spot, things = { { itemID = 931, want = 1 } } },
  { kind = "trainer", place = spot, things = {} },
  { kind = "merchant", place = spot, things = { { itemID = 932, want = 2 } } },
  { kind = "merchant", things = { { itemID = 933, want = 1 } } }, -- nowhere to go: never next
}
local trip = { stops = stops }
BAGS[931], BAGS[932], BAGS[933] = 0, 0, 0
check(SkillUp.NextStop(trip) == stops[1], "trip: the first stop comes first")
check(SkillUp.NextStop(trip, stops[1]) == stops[2], "trip: then the one after it")
stops[2].trained = true
check(SkillUp.NextStop(trip, stops[1]) == stops[3], "trip: a trainer you have trained at is passed")
check(SkillUp.NextStop(trip, stops[3]) == stops[1], "trip: past the last, back round to one still undone")
BAGS[931], BAGS[932] = 1, 2
check(SkillUp.NextStop(trip, stops[1]) == nil, "trip: nothing next once every stop with a place is done")
check(SkillUp.NextStop(nil) == nil, "trip: no trip, no stop")
BAGS[931], BAGS[932], BAGS[933] = nil, nil, nil

-- The Auctionator list: what the route buys at the auction house, named after the profession.
local oldName = C_Item.GetItemNameByID
C_Item.GetItemNameByID = function(id) if id ~= 944 then return "Item" .. id end end
local list = SkillUp.ListToSend({ line = 197, target = 150, result = { shopping = {
  { itemID = 941, missing = 4, source = "auction" },
  { itemID = 942, missing = 2, source = "merchant" },
  { itemID = 943, missing = 0, source = "auction" },
  { itemID = 944, missing = 1, source = "auction" },
  { itemID = 945, missing = 3, source = "auction", craft = true },
} } })
check(#list.items == 1 and list.items[1][1] == "Item941" and list.items[1][2] == 4,
  "auction list: only what is bought at the auction house and still missing")
check(list.merchant == 1 and list.unnamed == 1, "auction list: counts what merchants sell and what has no name yet")
C_TradeSkillUI = C_TradeSkillUI or {}
local oldInfo = C_TradeSkillUI.GetProfessionInfoBySkillLineID
C_TradeSkillUI.GetProfessionInfoBySkillLineID = function(line) if line == 197 then return { professionName = "Tailoring" } end end
check(SkillUp.ListToSend({ line = 197, target = 150, result = { shopping = {} } }).name == L.SKILLUP_LIST_NAME:format("Tailoring", 150),
  "auction list: named for the profession and target")
C_TradeSkillUI.GetProfessionInfoBySkillLineID = oldInfo
check(#SkillUp.ListToSend(nil).items == 0, "auction list: empty without a route")
C_Item.GetItemNameByID = oldName

-- The price check's queue: an item waiting or being searched is pending, others not.
SkillUp.Check.Stop()
check(not SkillUp.Check.Pending(951) and not SkillUp.Check.Running(), "auction check: nothing pending while nothing runs")
do
  local Check, ah, searched = SkillUp.Check, C_AuctionHouse, {}
  local oldSend, oldReady, oldFrame, oldSearch = ah.SendSearchQuery, ah.IsThrottledMessageSystemReady, AuctionHouseFrame, ns.Kit.SearchAuctionHouse
  local ready, browsed = true, nil
  ah.SendSearchQuery = function(key) searched[#searched + 1] = key.itemID end
  ah.IsThrottledMessageSystemReady = function() return ready end
  ns.Kit.SearchAuctionHouse = function(id) browsed = id end
  Check.All({ 951 })
  check(#searched == 0 and not Check.Running(), "auction check: nothing is searched while the auction house is closed")
  AuctionHouseFrame = { IsShown = function() return true end }
  check(Check.All({ 951, 952, 951, 953 }) == 3 and #searched == 1 and Check.total == 3,
    "auction check: each item once, one search out at a time")
  Check.Answered(999)
  check(#searched == 1, "auction check: another item's answer doesn't move it on")
  Check.Item(953)
  Check.Answered(951)
  check(searched[2] == 953 and Check.done == 1, "auction check: a clicked item goes before the others")
  ready = false
  Check.Answered(953)
  check(browsed == 953 and #searched == 2 and Check.Running(), "auction check: the clicked item opens in the Buy tab; the next waits for the throttle")
  ready = true
  fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  check(searched[3] == 952, "auction check: goes on once the throttle is ready")
  runTimers()
  check(not Check.Running() and Check.total == 0, "auction check: a search never answered is given up")
  Check.All({ 951, 952 }); Check.Stop()
  check(not Check.Running() and not Check.Pending(952), "auction check: closing the house drops the rest")
  ah.SendSearchQuery, ah.IsThrottledMessageSystemReady, AuctionHouseFrame, ns.Kit.SearchAuctionHouse = oldSend, oldReady, oldFrame, oldSearch
end
do -- a list Auctionator won't take is said, not swallowed
  local refused, oldRefuse, oldSendList = nil, ns.Refuse, ns.Auctionator.SendList
  ns.Refuse = function(text) refused = text end
  ns.Auctionator.SendList = function() return nil end
  check(SkillUp.SendList({ line = 197, target = 150, result = { shopping = {} } }) == nil and refused == L.SHOPPING_LIST_FAILED,
    "auction list: a list that couldn't be made is said")
  ns.Refuse, ns.Auctionator.SendList = oldRefuse, oldSendList
end

-- Done stops: a recipe or rank learned meanwhile counts as got, its item used up.
do
  local info, skill = C_TradeSkillUI.GetRecipeInfo, C_TradeSkillUI.GetProfessionInfoBySkillLineID
  local learned, most = {}, 150
  C_TradeSkillUI.GetRecipeInfo = function(id) return { recipeID = id, learned = learned[id] or false } end
  C_TradeSkillUI.GetProfessionInfoBySkillLineID = function() return { skillLevel = 140, maxSkillLevel = most } end
  local shop = { kind = "merchant", place = spot, things = { { itemID = 934, want = 1, recipe = { id = 8001 } },
    { itemID = 16072, want = 1, line = 185, rank = { cap = 150, item = 16072 } } } }
  local teacher = { kind = "trainer", place = spot, things = { { recipe = { id = 8002 } }, { line = 185, rank = { cap = 150 } } } }
  check(not SkillUp.StopDone(shop) and not SkillUp.StopDone(teacher), "trip: open while nothing is learned")
  learned[8001], learned[8002] = true, true
  check(not SkillUp.StopDone(shop) and not SkillUp.StopDone(teacher), "trip: and while the rank isn't")
  most = 225
  check(SkillUp.StopDone(shop) and SkillUp.StopDone(teacher), "trip: done once recipe and rank are learned, the items used up")
  C_TradeSkillUI.GetRecipeInfo, C_TradeSkillUI.GetProfessionInfoBySkillLineID = info, skill
end

-- Moving on: what was bought at the auction house comes by mail; only the right trainer counts.
do
  local set, release, onRoute, route = ns.MapPin.Set, ns.MapPin.Release, SkillUp.OnRoute, SkillUp.route
  ns.MapPin.Set, ns.MapPin.Release, SkillUp.OnRoute = function() return true end, function() end, function() end
  local house = { kind = "auction", place = { name = "House", mapID = 1, x = 0, y = 0, key = "h" }, things = { { itemID = 935, want = 2 } } }
  local teacher = { kind = "trainer", names = { Tailoring = true }, place = { name = "T", mapID = 1, x = 0, y = 0, key = "t" },
    things = { { recipe = { id = 8003 } } } }
  local last = { kind = "merchant", place = { name = "M", mapID = 1, x = 0, y = 0, key = "m" }, things = { { itemID = 936, want = 1 } } }
  SkillUp.route = { result = {}, trip = { stops = { house, teacher, last } } }
  SkillUp.FollowStop(house)
  fire("AUCTION_HOUSE_CLOSED"); runTimers()
  local waits = SkillUp.Following(house)
  fire("MAIL_CLOSED"); runTimers()
  waits = waits and SkillUp.Following(house)
  BAGS[935] = 2
  fire("MAIL_CLOSED"); runTimers()
  check(waits and SkillUp.Following(teacher), "trip: past the auction house once its things are out of the mail")
  local g = { IsTradeskillTrainer, GetNumTrainerServices, GetTrainerServiceSkillLine, GetTrainerServiceInfo }
  fire("TRAINER_SHOW"); fire("TRAINER_CLOSED"); runTimers()
  check(SkillUp.Following(teacher), "trip: a class trainer's window doesn't move it on")
  local line = "Cooking"
  IsTradeskillTrainer = function() return true end
  GetNumTrainerServices = function() return line and 1 or 0 end
  GetTrainerServiceSkillLine = function() return line end
  GetTrainerServiceInfo = function() return nil end
  fire("TRAINER_SHOW"); fire("TRAINER_CLOSED"); runTimers()
  check(SkillUp.Following(teacher), "trip: nor another profession's")
  line = "Tailoring"; fire("TRAINER_SHOW"); line = nil; fire("TRAINER_UPDATE"); fire("TRAINER_CLOSED"); runTimers()
  check(SkillUp.Following(last), "trip: the profession's does, also once its list is empty")
  IsTradeskillTrainer, GetNumTrainerServices, GetTrainerServiceSkillLine, GetTrainerServiceInfo = g[1], g[2], g[3], g[4]
  SkillUp.StopFollowing()
  BAGS[935] = nil
  ns.MapPin.Set, ns.MapPin.Release, SkillUp.OnRoute, SkillUp.route = set, release, onRoute, route
end

-- Your mail (Syndicator's counts): owned, fetched at a mailbox, never bought.
do
  local mailed = { [961] = 15, [962] = 3, [971] = 2, [972] = 4 }
  local oldSyndicator = rawget(_G, "Syndicator")
  Syndicator = { API = {
    GetInventoryInfoByItemID = function(id) return { characters = {
      { character = "Ivayi", realmNormalized = "Realm", mail = mailed[id] or 0, bags = 7 },
      { character = "Alt", realmNormalized = "Realm", mail = 1 } } } end,
    GetCurrentCharacter = function() return "Ivayi-Realm" end,
    GetByCharacterFullName = function() return { details = { character = "Ivayi", realmNormalized = "Realm" } } end,
  } }
  check(SkillUp.InMail(961) == 15 and SkillUp.InMail(999) == 0,
    "mail: only your own mail counts, not your bags or an alt's mail")
  check(SkillUp.InMail(970, { 971, 972 }) == 6, "mail: a reagent's alternatives in the mail count for it")
  su.db.elsewhere = false
  check(SkillUp.InMail(961) == 0, "mail: nothing counted with Mail and Alts turned off")
  su.db.elsewhere = true

  -- The planner: what the mail holds is not bought and costs nothing.
  local Plan = ns.LevelingPlan
  local A = { id = 1, name = "A", yellow = 30, gray = 60, points = 1, learned = true, reagents = { { 1, 1 } } }
  local function run(inMail)
    local market = {
      Unit = function() return 100, "auction" end,
      Cost = function(_, n) return 100 * n, "auction" end,
      Have = function() return 2 end,
      Mail = function() return inMail end,
      Seller = function() return nil end,
    }
    local r = Plan.Run({ from = 1, to = 11, recipes = { A }, market = market })
    return r, r.shopping[1]
  end
  local r, row = run(3)
  check(row and row.need == 10 and row.have == 2 and row.mail == 3 and row.missing == 5 and row.cost == 500
    and r.spend == 500, "mail: the planner buys only what the bags and mail lack, and prices only that")
  r, row = run(50)
  check(row and row.mail == 8 and row.missing == 0 and row.cost == 0 and r.spend == 0 and not r.unpriced,
    "mail: all of it in the mail: nothing to buy, nothing unpriced")

  -- The trip: the mailed part from the mailbox first, the rest where it is bought.
  local trip = SkillUp.Trip({ line = 197, skill = 1, target = 75, result = { steps = {}, shopping = {
    { itemID = 961, need = 20, have = 0, mail = 15, missing = 5, cost = 50, source = "auction" },
    { itemID = 962, need = 3, have = 0, mail = 3, missing = 0, cost = 0 },
  } } })
  local first, auction = trip.stops[1], nil
  for _, stop in ipairs(trip.stops) do if stop.kind == "auction" then auction = stop end end
  check(first.kind == "mail" and #first.things == 2 and first.things[1].count == 15 and first.things[1].want == 15
    and first.things[2].count == 3 and first.cost == 0, "mail: the mailbox comes first, for what waits there")
  check(auction and #auction.things == 1 and auction.things[1].count == 5 and auction.things[1].want == 20,
    "mail: only the rest is bought, done once the bags hold both")
  check(#SkillUp.ListToSend({ line = 197, target = 75, result = { shopping = {
    { itemID = 962, need = 3, have = 0, mail = 3, missing = 0, cost = 0 } } } }).items == 0,
    "mail: what waits in the mail is not on the Auctionator list")
  Syndicator = oldSyndicator
end

-- Your bank: Forever crafts from the bags only, so what the bank holds is owned but fetched first.
do
  BAGS[981], BANKED[981], BANKED[982], BANKED[983] = 2, 6, 1, 3
  check(SkillUp.InBank(981) == 6 and SkillUp.Have(981) == 2 and SkillUp.InBank(984) == 0,
    "bank: counted apart from what crafting may use (the bags)")
  check(SkillUp.InBank(980, { 982, 983 }) == 4, "bank: a reagent's alternatives in the bank count for it")

  local Plan = ns.LevelingPlan
  local A = { id = 1, name = "A", yellow = 30, gray = 60, points = 1, learned = true, reagents = { { 1, 1 } } }
  local r = Plan.Run({ from = 1, to = 11, recipes = { A }, market = {
    Unit = function() return 100, "auction" end,
    Cost = function(_, n) return 100 * n, "auction" end,
    Have = function() return 2 end,
    Bank = function() return 4 end,
    Mail = function() return 1 end,
    Seller = function() return nil end,
  } })
  local row = r.shopping[1]
  check(row and row.have == 2 and row.bank == 4 and row.mail == 1 and row.missing == 3 and row.cost == 300 and r.spend == 300,
    "bank: the planner takes the bank first, then the mail, and buys only the rest")

  local trip = SkillUp.Trip({ line = 197, skill = 1, target = 75, result = { steps = {}, shopping = {
    { itemID = 981, need = 12, have = 2, bank = 6, mail = 1, missing = 3, cost = 30, source = "auction" },
  } } })
  local kinds = {}
  for _, stop in ipairs(trip.stops) do kinds[#kinds + 1] = stop.kind end
  local bankStop, auction = trip.stops[1], trip.stops[3]
  check(table.concat(kinds, ",") == "bank,mail,auction" and bankStop.things[1].count == 6 and bankStop.things[1].want == 8
    and trip.stops[2].things[1].want == 9 and auction.things[1].count == 3 and auction.things[1].want == 12,
    "bank: the bank stop first, then the mailbox, then the rest bought (" .. table.concat(kinds, ",") .. ")")
  check(not SkillUp.StopDone(bankStop) and ns.LevelingText.StopTitle(bankStop) == L.SKILLUP_STOP_BANK,
    "bank: the stop is open until the bags hold it")
  BAGS[981], BANKED[981] = 8, 0
  check(SkillUp.StopDone(bankStop), "bank: done once it is taken out")
  BAGS[981], BANKED[981], BANKED[982], BANKED[983] = nil, nil, nil, nil
end

do -- a material's tooltip: how to get it, unless none is missing
  local oldTip, lines = GameTooltip, {}
  local function quiet() end
  GameTooltip = { IsForbidden = function() return false end, SetOwner = quiet, SetItemByID = quiet, Show = quiet,
    AddLine = function(_, text) lines[text] = true end, AddDoubleLine = function(_, text) lines[text] = true end }
  local function says(row, text)
    wipe(lines)
    row.need, row.have = 3, 0
    ns.LevelingText.MaterialTip(CreateFrame("Frame"), 985, row)
    return lines[text] == true
  end
  local made = { crafts = 2, recipe = { name = "Bolt" } }
  check(says({ missing = 3 }, L.SKILLUP_TIP_NO_PRICE) and says({ missing = 3, cost = 30, source = "auction" }, L.SKILLUP_SOURCE_AUCTION)
    and says({ missing = 3, craft = made }, L.SKILLUP_TIP_MAKE:format(2, "Bolt")), "material tooltip: made, bought, or no price known")
  check(not says({ missing = 0 }, L.SKILLUP_TIP_NO_PRICE) and not says({ missing = 0, cost = 0 }, L.SKILLUP_SOURCE_AUCTION)
    and not says({ missing = 0, craft = made }, L.SKILLUP_TIP_MAKE:format(2, "Bolt")), "material tooltip: nothing on buying with none missing")
  GameTooltip = oldTip
end

su.db.shops, su.db.trainerSpots = saved.shops, saved.trainers
ns.Test.LevelingTrip.ForgetPlaces()
