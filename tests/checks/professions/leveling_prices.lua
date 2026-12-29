-- Profession Leveling's prices on their own (LevelingPrices.lua): which price an item gets, what
-- buying many costs up the listings, and what an auction house search leaves stored.
local SkillUp = ns.SkillUp
local su = GB.modules.ExtrasSkillUp
local A = ns.Auctionator

-- Prices this file decides, not the integration or the trip helpers.
local saved = {
  price = A.Price, vendorPrice = A.VendorPrice, fastest = SkillUp.Fastest, listPrice = SkillUp.ListPrice,
  nearestMerchant = SkillUp.NearestMerchant, nearestAuction = SkillUp.NearestAuction,
  priceSource = su.db.priceSource, markup = su.db.markup, maxAge = su.db.maxAge,
  vendor = su.db.vendor, listings = su.db.listings,
}
local AUCTION, SEEN, VENDOR = {}, {}, {}
A.Price = function(id) return AUCTION[id], SEEN[id] end
A.VendorPrice = function(id) return VENDOR[id] end
SkillUp.ListPrice = function() return nil end
SkillUp.Fastest = function() return false end
su.db.vendor, su.db.listings = {}, {}
su.db.markup, su.db.maxAge, su.db.priceSource = 10, 7, "cheapest"
local DAY = 86400

-- The auction price: the markup on top; nothing once older than maxAge days.
AUCTION[1] = 100; SEEN[1] = time()
check(math.abs(SkillUp.AuctionPrice(1) - 110) < 1e-9, "leveling prices: the auction price gets the markup")
SEEN[1] = time() - 8 * DAY
check(SkillUp.AuctionPrice(1) == nil, "leveling prices: an auction price older than Max Age is not used")
su.db.maxAge = 0
check(SkillUp.AuctionPrice(1) ~= nil, "leveling prices: Max Age 0 keeps every price")
su.db.maxAge = 7; SEEN[1] = time()
su.db.listings[8] = { { 30, 4 }, { 40, 1 }, seenAt = time() }
check(SkillUp.AuctionPrice(8) == 30 and select(2, SkillUp.Price(8)) == "auction", "leveling prices: without a scan's price, the cheapest listing a search found")
su.db.listings[8].seenAt = time() - 8 * DAY
check(SkillUp.AuctionPrice(8) == nil, "leveling prices: unless that search is too old")
su.db.listings[8] = nil

-- A merchant's price: one seen at MERCHANT_SHOW wins over Auctionator's.
VENDOR[1] = 90; su.db.vendor[1] = 80
check(SkillUp.MerchantPrice(1) == 80, "leveling prices: the price a merchant asked us wins")
su.db.vendor[1] = nil

-- Which one: Cheapest takes the lower, the preferred source takes its own while it has one.
local price, from = SkillUp.Price(1) -- auction 110, merchant 90
check(price == 90 and from == "merchant", "leveling prices: Cheapest takes the merchant at 90 over the auction at 110")
AUCTION[1] = 50
price, from = SkillUp.Price(1)
check(math.abs(price - 55) < 1e-9 and from == "auction", "leveling prices: and the auction once it is cheaper")
su.db.priceSource = "merchant"
check(select(2, SkillUp.Price(1)) == "merchant", "leveling prices: Merchant preferred takes the merchant though dearer")
VENDOR[1] = nil
check(select(2, SkillUp.Price(1)) == "auction", "leveling prices: and the auction when no merchant sells it")
VENDOR[1] = 40; su.db.priceSource = "auction"; AUCTION[1] = 100
check(select(2, SkillUp.Price(1)) == "auction", "leveling prices: Auction preferred takes the auction though dearer")
su.db.priceSource = "cheapest"

-- Fastest: the nearer of the two when they are more than 50 yards apart, else the cheaper.
SkillUp.Fastest = function() return true end
local shop, house = { yards = 400 }, { yards = 100 }
SkillUp.NearestMerchant = function() return shop end
SkillUp.NearestAuction = function() return house end
check(select(2, SkillUp.Price(1)) == "auction", "leveling prices: Fastest takes the nearer auction house though dearer")
house.yards = 380
check(select(2, SkillUp.Price(1)) == "merchant", "leveling prices: within 50 yards Fastest takes the cheaper")
SkillUp.Fastest = saved.fastest

-- Buying many up the listings, cheapest first; past the last one, at the dearest price.
su.db.listings[2] = { { 10, 3 }, { 20, 5 }, seenAt = time() }
local total, from2, seen, short = SkillUp.ListingCost(2, 5)
check(total == 3 * 10 + 2 * 20 and short == nil, "leveling prices: 5 bought up the listings cost 70")
check(from2 == "listings" and seen == su.db.listings[2].seenAt and select(2, SkillUp.AuctionPrice(1)) == "auction"
  and select(3, SkillUp.AuctionPrice(1)) == SEEN[1], "leveling prices: every price answers amount, source, when seen")
total, _, _, short = SkillUp.ListingCost(2, 10)
check(total == 3 * 10 + 5 * 20 + 2 * 20 and short == 8, "leveling prices: 10 when 8 are listed: the 2 more at the dearest, and says 8")
su.db.listings[2].seenAt = time() - 8 * DAY
check(SkillUp.ListingCost(2, 5) == nil, "leveling prices: listings older than Max Age are not used")
su.db.listings[2].seenAt = time()

-- The cost of many: listings over the scan's price; a cheaper merchant still wins under Cheapest.
AUCTION[2] = 5; VENDOR[2] = nil
local cost, source = SkillUp.Cost(2, 5)
check(cost == 70 and source == "listings", "leveling prices: the listings, not the scan's price, for many")
VENDOR[2] = 12
cost, source = SkillUp.Cost(2, 5)
check(cost == 60 and source == "merchant", "leveling prices: a merchant at 12 each beats listings at 70 for 5")
su.db.priceSource = "auction"
cost, source = SkillUp.Cost(2, 5)
check(cost == 70 and source == "listings", "leveling prices: Auction preferred keeps the listings")
su.db.priceSource = "cheapest"

-- A commodity search: own units left out, cheapest first, at most 40 kept; an empty answer is kept
-- only once the client says it is complete.
local ah, results, complete = C_AuctionHouse, {}, false
local savedAh = { n = ah.GetNumCommoditySearchResults, info = ah.GetCommoditySearchResultInfo, has = ah.HasSearchResults }
ah.GetNumCommoditySearchResults = function() return #results end
ah.GetCommoditySearchResultInfo = function(_, i) return results[i] end
ah.HasSearchResults = function() return complete end
results = { { unitPrice = 30, quantity = 4, numOwnerItems = 0 }, { unitPrice = 10, quantity = 5, numOwnerItems = 2 },
  { unitPrice = 20, quantity = 2, numOwnerItems = 2 } }
SkillUp.OnCommodityResults(nil, 3)
local rows = su.db.listings[3]
check(rows and #rows == 2 and rows[1][1] == 10 and rows[1][2] == 3 and rows[2][1] == 30 and rows.seenAt == time(),
  "leveling prices: a search's listings stored cheapest first, without our own")
results = {}
for i = 1, 50 do results[i] = { unitPrice = 100 - i, quantity = 1, numOwnerItems = 0 } end
SkillUp.OnCommodityResults(nil, 4)
check(#su.db.listings[4] == 40 and su.db.listings[4][1][1] == 60, "leveling prices: at most 40 listings, the cheapest of the first 40")
check(select(4, SkillUp.ListingCost(4, 100)) == nil, "leveling prices: more were listed than kept: not said to be 40")
results = { results[1], results[2] }
SkillUp.OnCommodityResults(nil, 4)
check(select(4, SkillUp.ListingCost(4, 100)) == 2, "leveling prices: all kept: their number is said")
results = {}
SkillUp.OnCommodityResults(nil, 5)
check(su.db.listings[5] == nil, "leveling prices: an empty answer still loading is not stored")
complete = true; SkillUp.OnCommodityResults(nil, 5)
check(su.db.listings[5] and #su.db.listings[5] == 0, "leveling prices: an empty complete answer is: nothing listed")
-- Items (not commodities) list a buyout for the whole stack: the price per item, without ours.
local savedItem = { n = ah.GetNumItemSearchResults, info = ah.GetItemSearchResultInfo }
ah.GetNumItemSearchResults = function() return #results end
ah.GetItemSearchResultInfo = function(_, i) return results[i] end
results = { { buyoutAmount = 500, quantity = 5 }, { buyoutAmount = 90, quantity = 1, containsOwnerItem = true },
  { buyoutAmount = 0, quantity = 1 }, { buyoutAmount = 60, quantity = 2 } }
SkillUp.OnItemResults(nil, { itemID = 7 })
rows = su.db.listings[7]
check(rows and #rows == 2 and rows[1][1] == 30 and rows[1][2] == 2 and rows[2][1] == 100 and rows[2][2] == 5,
  "leveling prices: an item search's stacks stored per item, cheapest first, without ours or bids only")
SkillUp.OnItemResults(nil, "not an item key")
check(su.db.listings[7] == rows, "leveling prices: an answer without an item key changes nothing")
ah.GetNumItemSearchResults, ah.GetItemSearchResultInfo = savedItem.n, savedItem.info
ah.GetNumCommoditySearchResults, ah.GetCommoditySearchResultInfo, ah.HasSearchResults = savedAh.n, savedAh.info, savedAh.has

-- Old listings go: past Max Age, or 30 days with Max Age 0.
su.db.listings[6] = { { 1, 1 }, seenAt = time() - 8 * DAY }
SkillUp.PruneListings()
check(su.db.listings[6] == nil and su.db.listings[2] ~= nil, "leveling prices: listings past Max Age are pruned")

A.Price, A.VendorPrice, SkillUp.ListPrice = saved.price, saved.vendorPrice, saved.listPrice
SkillUp.NearestMerchant, SkillUp.NearestAuction = saved.nearestMerchant, saved.nearestAuction
su.db.priceSource, su.db.markup, su.db.maxAge = saved.priceSource, saved.markup, saved.maxAge
su.db.vendor, su.db.listings = saved.vendor, saved.listings

-- The footer's money tooltip: costs alone, then with crafts that sell back.
do
  local Text = ns.LevelingText
  local owner = mock()
  local ok1 = pcall(Text.MoneyTip, owner, { spend = 1000, fees = 20, back = 0 }, time() - 3600)
  local ok2 = pcall(Text.MoneyTip, owner, { spend = 1000, fees = 0, back = 400 }, nil)
  check(ok1 and ok2 and GameTooltip:IsShown(), "leveling prices: the money tooltip shows cost alone and with what selling pays back")
  check(pcall(Text.MoneyTip, owner, nil), "leveling prices: no tooltip before there is a route")
end
