-- Profession Leveling, prices (part of the ExtrasSkillUp module): what an item sells for, what a
-- merchant asks (ours seen at MERCHANT_SHOW, Auctionator's, the client's list price), the auction
-- price and the listings searches returned, chosen by `priceSource`; and what merchants and trainers
-- offer that teaches a recipe (plans, trainer fees), learned when their windows open.
local _, ns = ...
local SkillUp = ns.SkillUp
assert(SkillUp, "LevelingPrices.lua loads after Leveling.lua (ForeverGearbox.toc)")

local Kit = ns.Kit
local module = SkillUp.module
local memoized = SkillUp.Memoized

local DAY = 86400
local MAX_LISTINGS = 40 -- listings kept per item, cheapest first
local NONE_LISTED = 3600 -- seconds a search that found nothing listed outweighs the scan's price

-- Prices ------------------------------------------------------------------------------------------

-- AuctionPrice, Price, ListingCost and Cost answer in one order, nil when there is none:
--   amount, source, seenAt, listed
-- source is "auction" (Auctionator's price), "listings" or "merchant"; seenAt is when an auction price
-- or the listings were seen; listed is how many are listed when that is fewer than asked for.

function SkillUp.SellPrice(itemID)
    if not Kit.IsNumber(itemID) then return nil end
    local name, _, _, _, _, _, _, _, _, _, price = C_Item.GetItemInfo(itemID)
    if not name then
        -- Not loaded yet: the client asks the server, and the route is planned again once this item
        -- answers (only this one: other addons and tooltips load items all the time).
        SkillUp.infoMissing = SkillUp.infoMissing or {}
        SkillUp.infoMissing[itemID] = true
        return nil
    end
    return Kit.IsNumber(price) and price > 0 and price or nil
end

-- What a merchant asks for one: seen by us or by Auctionator, else the client's list price
-- for an item a merchant is known to sell (LevelingTrip.lua). None when the only merchants known for it
-- are the other side's or have just a few.
function SkillUp.MerchantPrice(itemID)
    if SkillUp.OutOfReach(itemID) then return nil end
    local seen = module.db.vendor[itemID]
    if Kit.IsNumber(seen) then return seen end
    return ns.Auctionator.VendorPrice(itemID)
        or SkillUp.ListPrice(itemID)
end

local function stale(seenAt)
    local maxAge = module.db.maxAge or 0
    return maxAge > 0 and Kit.IsNumber(seenAt) and time() - seenAt > maxAge * DAY
end

-- A search just now found none for sale (keepListings stores an empty answer then).
local function noneListed(itemID)
    local rows = module.db.listings[itemID]
    return type(rows) == "table" and rows[1] == nil and Kit.IsNumber(rows.seenAt) and time() - rows.seenAt < NONE_LISTED
end

-- Auctionator's auction price for one, with the markup; without one (or with one too old), the cheapest
-- listing a search found. Nil when neither is known, or when none is listed.
function SkillUp.AuctionPrice(itemID)
    if noneListed(itemID) then return nil end
    local auction, seenAt = ns.Auctionator.Price(itemID)
    if not (Kit.IsNumber(auction) and auction > 0) or stale(seenAt) then
        local rows = module.db.listings[itemID]
        if type(rows) == "table" and rows[1] and not stale(rows.seenAt) then return rows[1][1], "auction", rows.seenAt end
        return nil
    end
    return auction * (1 + (module.db.markup or 0) / 100), "auction", seenAt
end

local function readPrice(itemID)
    local auction, _, seenAt = SkillUp.AuctionPrice(itemID)
    local vendor = SkillUp.MerchantPrice(itemID)
    local from = module.db.priceSource
    local useAuction
    if auction and vendor and SkillUp.Fastest() then
        -- Fastest: whichever is nearer, when both are known to be there; else the cheaper.
        local shop = SkillUp.NearestMerchant(itemID)
        local house = SkillUp.NearestAuction()
        local a, m = house and house.yards, shop and shop.yards
        if a and m and math.abs(a - m) > 50 then
            if a < m then return auction, "auction", seenAt end
            return vendor, "merchant"
        end
        from = "cheapest"
    end
    if from == "auction" then
        useAuction = auction ~= nil
    elseif from == "merchant" then
        useAuction = vendor == nil and auction ~= nil
    else
        useAuction = auction ~= nil and (vendor == nil or auction < vendor)
    end
    if useAuction then return auction, "auction", seenAt end
    if vendor then return vendor, "merchant" end
    return nil
end

-- One of an item, from the auction house or a merchant as `priceSource` says.
function SkillUp.Price(itemID)
    return memoized("price", itemID, readPrice, itemID)
end

-- Buying `count` up the stored listings, cheapest first; when fewer are listed, the rest at the
-- dearest listing, with how many are listed (not said when more were listed than are kept). Nil without
-- listings or when too old.
function SkillUp.ListingCost(itemID, count)
    local rows = module.db.listings[itemID]
    if not (type(rows) == "table" and rows[1] and count > 0) or stale(rows.seenAt) then return nil end
    local left, total, listed = count, 0, 0
    for _, row in ipairs(rows) do
        local take = math.min(left, row[2])
        total, left, listed = total + take * row[1], left - take, listed + row[2]
        if left <= 0 then break end
    end
    if left > 0 then total = total + left * rows[#rows][1] end
    return total, "listings", rows.seenAt, left > 0 and not rows.cut and listed or nil
end

-- Buying `count`. The listings win over the scan's price, and over a merchant's unless the price
-- source setting or a cheaper merchant says otherwise.
function SkillUp.Cost(itemID, count)
    local price, source, priceSeen = SkillUp.Price(itemID)
    local cost = price and price * count
    local total, _, seenAt, listed = SkillUp.ListingCost(itemID, count)
    if not total then
        if not cost then return nil end
        return cost, source, priceSeen
    end
    -- The merchant's cost to weigh against the listings: the one Price chose, or under Cheapest the
    -- merchant's even when the scan's price looked cheaper (the listings may show it is not). Fastest
    -- that chose the nearer auction house keeps it.
    local from = module.db.priceSource
    local merchant = source == "merchant" and cost or nil
    if not merchant and from == "cheapest" and not SkillUp.Fastest() then
        local one = SkillUp.MerchantPrice(itemID)
        merchant = one and one * count
    end
    if merchant and (from == "merchant" or (from == "cheapest" and merchant <= total)) then
        return merchant, "merchant"
    end
    return total, "listings", seenAt, listed
end

-- Auction listings from any search (Blizzard's, Auctionator's, ours): COMMODITY_SEARCH_RESULTS_UPDATED
-- (stackable goods, unitPrice and quantity, less the player's own units) and
-- ITEM_SEARCH_RESULTS_UPDATED (buyout of a whole auction). Field names from
-- AuctionHouseDocumentation.lua; an empty answer is stored only once the client says it is complete.
local function keepListings(itemID, rows, complete)
    if #rows == 0 and not complete then return end
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    rows.seenAt = time()
    module.db.listings[itemID] = rows
    SkillUp.Check.Answered(itemID)
    if SkillUp.Uses(itemID) then SkillUp.PricesChanged() end
end

-- The first MAX_LISTINGS of n search results as { unitPrice, count } rows; rowAt(i) gives a row
-- or nil for a listing that does not count (our own, or not for sale outright).
local function readListings(n, rowAt)
    local rows = { cut = (n or 0) > MAX_LISTINGS or nil } -- cut: there were more
    for i = 1, math.min(n or 0, MAX_LISTINGS) do
        local price, count = rowAt(i)
        if price then rows[#rows + 1] = { price, count } end
    end
    return rows
end

function SkillUp.OnCommodityResults(_, itemID)
    local ah = C_AuctionHouse
    if not Kit.IsNumber(itemID) then return end
    local rows = readListings(ah.GetNumCommoditySearchResults(itemID), function(i)
        local r = ah.GetCommoditySearchResultInfo(itemID, i)
        local count = r and Kit.IsNumber(r.quantity) and r.quantity - (Kit.IsNumber(r.numOwnerItems) and r.numOwnerItems or 0)
        if count and count > 0 and Kit.IsNumber(r.unitPrice) then return r.unitPrice, count end
    end)
    keepListings(itemID, rows, ah.HasSearchResults(ah.MakeItemKey(itemID)))
end

function SkillUp.OnItemResults(_, itemKey)
    local ah = C_AuctionHouse
    local itemID = type(itemKey) == "table" and itemKey.itemID
    if not Kit.IsNumber(itemID) then return end
    local rows = readListings(ah.GetNumItemSearchResults(itemKey), function(i)
        local r = ah.GetItemSearchResultInfo(itemKey, i)
        if not r or r.containsOwnerItem or r.containsAccountItem then return end
        local buyout, count = r.buyoutAmount, r.quantity
        if Kit.IsNumber(buyout) and buyout > 0 and Kit.IsNumber(count) and count > 0 then return buyout / count, count end
    end)
    keepListings(itemID, rows, ah.HasSearchResults(itemKey))
end

function SkillUp.PruneListings()
    local limit = ((module.db.maxAge or 0) > 0 and module.db.maxAge or 30) * DAY
    for id, rows in pairs(module.db.listings) do
        if type(rows) ~= "table" or not Kit.IsNumber(rows.seenAt) or time() - rows.seenAt > limit then
            module.db.listings[id] = nil
        end
    end
end

-- Merchants and trainers --------------------------------------------------------------------------

local minSkillPattern
local function requiredSkill(index)
    if not ITEM_MIN_SKILL then return nil end
    minSkillPattern = minSkillPattern or ("^" .. ITEM_MIN_SKILL:gsub("[%(%)%.%-%+%[%]]", "%%%0")
        :gsub("%%s", ".+"):gsub("%%d", "(%%d+)") .. "$")
    local data = C_TooltipInfo.GetMerchantItem(index)
    for _, line in ipairs(type(data) == "table" and data.lines or {}) do
        local n = Kit.IsText(line.leftText) and line.leftText:match(minSkillPattern)
        if n then return tonumber(n) end
    end
end

-- Whether a merchant is a source for the many a route needs: for gold, and not from a small stock that
-- runs out (numAvailable; -1 is endless). A recipe is bought once, so its stock doesn't matter.
function SkillUp.SellsFreely(itemID, info)
    if not info or info.hasExtendedCost then return false end
    if not (Kit.IsNumber(info.numAvailable) and info.numAvailable >= 0) then return true end
    return select(6, C_Item.GetItemInfoInstant(itemID)) == Enum.ItemClass.Recipe
end

-- MERCHANT_SHOW: what each item costs here, and the plans sold (by the recipe name after the colon).
function SkillUp.LearnMerchant()
    local vendor, scarce = module.db.vendor, {}
    for i = 1, GetMerchantNumItems() do
        local id = GetMerchantItemID(i)
        local info = C_MerchantFrame.GetItemInfo(i)
        local price, stack = info and info.price, info and info.stackCount
        if Kit.IsNumber(id) and Kit.IsNumber(price) and price > 0 and SkillUp.SellsFreely(id, info) then
            vendor[id] = price / (Kit.IsNumber(stack) and stack > 0 and stack or 1)
            local classID = select(6, C_Item.GetItemInfoInstant(id))
            if classID == Enum.ItemClass.Recipe then
                local name = C_Item.GetItemNameByID(id)
                local taught = Kit.IsText(name) and name:match("^[^:]+:%s*(.+)$")
                local skill = requiredSkill(i)
                if taught and skill then module.db.recipePlans[taught] = { price, skill, id } end
            end
        elseif Kit.IsNumber(id) then
            scarce[#scarce + 1] = id
        end
    end
    SkillUp.LearnShop()
    -- A price kept from such a stock goes, unless another merchant met has plenty.
    for _, id in ipairs(scarce) do
        if not SkillUp.MetSelling(id) then vendor[id] = nil end
    end
    SkillUp.Forget()
end

-- The specialization a trainer's offer asks for (its spell), or nil. The trainer names it; its spell is one
-- of those the plans ask for.
local function specAsked(index)
    for i = 1, GetTrainerServiceNumAbilityReq(index) or 0 do
        local name = GetTrainerServiceAbilityReq(index, i)
        for _, spec in pairs(Kit.IsText(name) and ns.RecipeSpecs or {}) do
            if C_Spell.GetSpellName(spec) == name then return spec end
        end
    end
end

-- TRAINER_SHOW/UPDATE: each recipe a profession trainer offers, its fee and the skill it asks.
function SkillUp.LearnTrainer()
    if not IsTradeskillTrainer() then return end
    local trained = module.db.trained
    local step = GetTrainerServiceStepIndex()
    for i = 1, GetNumTrainerServices() do
        local name, kind = GetTrainerServiceInfo(i)
        if i ~= step and Kit.IsText(name) and kind ~= "used" then
            local cost = GetTrainerServiceCost(i)
            local _, rank = GetTrainerServiceSkillReq(i)
            trained[name] = { Kit.IsNumber(cost) and cost or 0, Kit.IsNumber(rank) and rank or 0, specAsked(i) }
        end
    end
    SkillUp.LearnTrainerSpot()
    SkillUp.Forget()
end
