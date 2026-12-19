-- Profession Leveling (module ExtrasSkillUp, its saved-data key): the cheapest
-- route from your skill to a target, in a panel beside the profession window, with the trip to the
-- trainer, merchants and auction house that gets you what it needs, pinned on the map stop by stop.
-- It stays idle with a notice while another profession planner (Crafteer) is loaded. Our data comes
-- from the game's tables (Data/RecipeSources.lua, Data/VendorPrices.lua), QuestieDB and what the
-- player sees in game.
--
-- The files (in .toc order) and what they share on ns.SkillUp:
--   Leveling.lua         this file: settings, reading the game (recipes, levels, skill, prices,
--                        what the bags hold), learning at merchants and trainers, the route job
--   LevelingPlan.lua     ns.LevelingPlan, the planner (pure Lua)
--   LevelingTrip.lua     where things are: merchants (met, else QuestieDB), trainers and auction
--                        houses met; the trip's stops, their order and the map pin
--   LevelingAuction.lua  Check Prices at the auction house, Send to Auctionator
--   LevelingPanel.lua    the side tab and the panel
--
-- Chance (the game never says): certain below the recipe's yellow level, none from gray, (gray -
-- skill) / (gray - yellow) between; raised by Working Overtime's rank (Legacy tree). Levels come from
-- Data/RecipeSources.lua; the recipe info's maxTrivialLevel wins for gray.
--
-- Mode (`mode`, the panel's switch and the option): "cheapest" plans for the least gold after selling
-- what is made, merchants and the auction house alike, nothing else counted. "fastest" plans for the
-- fewest crafts and stops: each craft counts for FAST_CRAFT, each merchant, trainer or auction stop
-- the route adds for FAST_STOP, and each material comes from the nearer of its merchant and the
-- auction house you have met (the cheaper when both are as near, or either is unknown); gold only
-- decides between routes that take about as long.
--
-- Prices (SkillUp.Price): auction (Auctionator's) plus `markup`, dropped when older than `maxAge`
-- days, against a merchant's price (ours seen at MERCHANT_SHOW, Auctionator's, else the client's list price for an item a merchant is known to sell), chosen by
-- `priceSource`. Listings an auction house search returned (any search: ours, Blizzard's,
-- Auctionator's) price an exact amount up the ladder (SkillUp.ListingCost).
--
-- The route job (SkillUp.Replan): reading a profession's recipes was the profession window's hitch
-- (198 ms in game on 2026-12-12), so it runs in a coroutine, at most BUDGET ms a frame. It reads the
-- recipes, plans, and keeps the route's recipes (`keptRoutes`, per skill line and target): later
-- plans use only those, so prices moving don't reshuffle the route under you, and the panel says
-- what planning again would save. SkillUp.route holds the answer; SkillUp.OnRoute (the panel) is told.
--
-- Events: TRADE_SKILL_SHOW/LIST_UPDATE, ADDON_LOADED (Blizzard_Professions), SKILL_LINES_CHANGED,
-- CHAT_MSG_SKILL, NEW_RECIPE_LEARNED, BAG_UPDATE_DELAYED, TRAIT_CONFIG_UPDATED, MERCHANT_SHOW/CLOSED,
-- TRAINER_SHOW/UPDATE/CLOSED, AUCTION_HOUSE_SHOW/CLOSED, COMMODITY_SEARCH_RESULTS_UPDATED,
-- ITEM_SEARCH_RESULTS_UPDATED, MAIL_CLOSED; LevelingAuction.lua adds what its searches need.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasSkillUp", L.SKILLUP_DESC, {
    enabled = true,
    chat = true,          -- "next stop" lines when the trip moves on by itself
    autoOpen = true,      -- open the panel with the profession window
    mode = "cheapest",    -- "cheapest" (least gold) or "fastest" (fewest crafts and stops)
    priceSource = "cheapest", -- "cheapest", "auction" (preferred) or "merchant" (preferred)
    plans = true,         -- recipes taught by a plan a merchant or the auction house sells count as learnable
    trainerUnseen = true, -- a trainer's recipes count before you have seen its fee
    listMark = true,      -- gold * on the route's recipes in Blizzard's recipe list
    markup = 10,          -- percent on auction prices: buying many goes past the cheapest listing
    maxAge = 7,           -- days an auction price or listing stays good; 0: no limit
    tripWorth = 50,       -- no longer used (Fastest counts stops itself); kept for saved data
    checkOnOpen = false,  -- check the route's materials when the auction house opens
    elsewhere = true,     -- say how many wait in the mail and on alts (Syndicator)
    -- Data, not settings:
    panelShown = false,   -- the panel was left open
    closed = {},          -- panel sections folded away: next, later, trip
    targets = {},         -- skill line -> the target picked in the panel
    leftOut = {},         -- skill line -> { [recipeID] = true }
    keptRoutes = {},      -- skill line -> { target, ids = { recipeID, ... } }
    vendor = {},          -- itemID -> copper a merchant asked for one
    listings = {},        -- itemID -> { seenAt, { unitPrice, quantity }, ... } cheapest first, own excluded
    trained = {},         -- recipe name -> { cost, required skill } as a trainer offered it
    recipePlans = {},     -- recipe name -> { price, required skill, plan item } seen at a merchant
    routeNeed = {},       -- skill line -> { steps = { { from, to, items = { [itemID] = count } } }, alts }: what each profession's last route uses of what it buys
    shops = {},           -- npcID -> { name, mapID, x, y, items = { [itemID] = true } } merchants met
    itemNames = {},       -- itemID -> { name, quality } the panel showed, so a name the client has not
                          -- loaded yet shows at once; namesLocale says the client language they are in
    namesLocale = "",
    trainerSpots = {},    -- npcID -> { name, mapID, x, y, profession } trainers met
    auctionSpots = {},    -- npcID -> { name, mapID, x, y } auctioneers met
})
if not module then return end

module.title = L.SKILLUP_TITLE
module.category = "professions"

local replaced = ns.Replaces(module, {
    addon = "Crafteer",
    notice = { L.SKILLUP_CRAFTEER_NOTICE, L.SKILLUP_CRAFTEER_NOTICE_DESC },
    -- Crafteer's left-out recipes (CrafteerCharDB.professions[line].skip, where its Core.Skip writes
    -- them) come over once. Its saved layout is its own and may change: anything else is skipped.
    import = function()
        local char = rawget(_G, "CrafteerCharDB")
        if type(char) ~= "table" then return false end
        local professions = type(char.professions) == "table" and char.professions or {}
        for line, state in pairs(professions) do
            local skip = type(state) == "table" and state.skip
            if Kit.IsNumber(line) and type(skip) == "table" then
                for id, on in pairs(skip) do
                    if Kit.IsNumber(id) and on == true then
                        module.db.leftOut[line] = module.db.leftOut[line] or {}
                        module.db.leftOut[line][id] = true
                    end
                end
            end
        end
        return true
    end,
})

module.options = {
    { key = "mode", name = L.SKILLUP_MODE, description = L.SKILLUP_MODE_DESC,
      choices = { { "cheapest", L.SKILLUP_MODE_CHEAPEST }, { "fastest", L.SKILLUP_MODE_FASTEST } } },
    { key = "autoOpen", name = L.SKILLUP_AUTO_OPEN, description = L.SKILLUP_AUTO_OPEN_DESC },
    { key = "priceSource", name = L.SKILLUP_PRICE_SOURCE, description = L.SKILLUP_PRICE_SOURCE_DESC,
      choices = { { "cheapest", L.SKILLUP_PRICE_CHEAPEST }, { "auction", L.SKILLUP_PRICE_AUCTION_FIRST },
                  { "merchant", L.SKILLUP_PRICE_MERCHANT_FIRST } } },
    { key = "plans", name = L.SKILLUP_PLANS, description = L.SKILLUP_PLANS_DESC },
    { key = "trainerUnseen", name = L.SKILLUP_TRAINER_UNSEEN, description = L.SKILLUP_TRAINER_UNSEEN_DESC },
    { key = "listMark", name = L.SKILLUP_MARK, description = L.SKILLUP_MARK_DESC },
    Kit.Options.Chat(L.SKILLUP_CHAT_DESC),
    { key = "markup", advanced = true, name = L.SKILLUP_MARKUP, description = L.SKILLUP_MARKUP_DESC,
      min = 0, max = 100, step = 5, format = "+%d%%" },
    { key = "maxAge", advanced = true, name = L.SKILLUP_MAX_AGE, description = L.SKILLUP_MAX_AGE_DESC,
      min = 0, max = 30, step = 1, format = L.SKILLUP_MAX_AGE_FORMAT, zero = L.SKILLUP_MAX_AGE_ANY },
    { key = "checkOnOpen", advanced = true, name = L.SKILLUP_CHECK_ON_OPEN, description = L.SKILLUP_CHECK_ON_OPEN_DESC },
    -- Only while Syndicator is there to count them.
    { key = "elsewhere", advanced = true, name = L.SKILLUP_ELSEWHERE, description = L.SKILLUP_ELSEWHERE_DESC,
      shown = function() return ns.AddonLoaded("Syndicator") end },
}

local SkillUp = { module = module }
ns.SkillUp = SkillUp

local BASIC = 1   -- Enum.CraftingReagentType.Basic when the enum is missing
local DAY = 86400
local BUDGET = 3  -- ms of planning per frame (a slice runs on to the next pause, so keep under 5)
local RANK_STEP = 75
local SURE = 1.28 -- craft counts cover bad luck: enough for about 9 routes in 10 (z of 90%)
local MAX_LISTINGS = 40
local FAST_CRAFT = 5 * 10000 -- Fastest: what one craft counts for, in copper (crafts outweigh gold)
local FAST_STOP = 25 * 10000 -- Fastest: what one more stop on the trip counts for

function SkillUp.Fastest()
    return module.db.mode == "fastest"
end

---Switches Cheapest / Fastest and plans again (the panel's switch).
function SkillUp.SetMode(mode)
    if mode ~= "cheapest" and mode ~= "fastest" then return end
    ns.SetOption(module, "mode", mode)
end

local function T() return C_TradeSkillUI end

-- One pass: each recipe's schematic and each item's price read once (a route reads them for every
-- recipe that uses an item). Outside a pass nothing is kept.
-- No pcall here: the route job runs a pass in a coroutine and yields inside it, and WoW's Lua 5.1
-- can't yield across a pcall ("attempt to yield across metamethod/C-call boundary"). An error ends
-- the pass at the caller: slice() calls SkillUp.EndPass when the job fails.
local memo
function SkillUp.Pass(fn, ...)
    if memo then return fn(...) end
    memo = { schematic = {}, info = {}, reagents = {}, output = {}, price = {}, seller = {} }
    fn(...)
    memo = nil
end
function SkillUp.EndPass() memo = nil end

local function remembered(kind, key, fn, a)
    if not memo then return fn(a) end
    local saved = memo[kind][key]
    if saved == nil then
        saved = { fn(a) }
        memo[kind][key] = saved
    end
    return unpack(saved)
end

-- The open list gives skill: not a guild's, an NPC's or someone else's linked list.
function SkillUp.ListHasSkillUps()
    local t = T()
    if not t then return false end
    for _, name in ipairs({ "IsTradeSkillGuild", "IsNPCCrafting", "IsRuneforging", "IsTradeSkillLinked" }) do
        if t[name] and t[name]() then return false end
    end
    return true
end

-- Levels and chance ---------------------------------------------------------------------------------

---{ yellow, gray, skillLine } of a recipe, or nil.
function SkillUp.Levels(info)
    if type(info) ~= "table" then return nil end
    local own = Kit.IsNumber(info.recipeID) and ns.RecipeSources and ns.RecipeSources[info.recipeID]
    if not own then return nil end
    local levels = { yellow = own[3], gray = own[4], skillLine = own[1] }
    if Kit.IsNumber(info.maxTrivialLevel) and info.maxTrivialLevel > 0 then levels.gray = info.maxTrivialLevel end
    levels.yellow = math.min(levels.yellow, levels.gray)
    return levels
end

-- Working Overtime (Legacy professions tree, node 110290, 5 ranks): each rank raises a yellow or
-- green chance by 4% of itself (players' logs; not confirmed by the game).
local OVERTIME_NODE, OVERTIME_TREE, OVERTIME_PER_RANK = 110290, 1187, 0.04
local overtimeRank = 0
function SkillUp.ReadOvertime()
    local rank = 0
    local traits = C_Traits
    if type(traits) == "table" and traits.GetConfigIDByTreeID and traits.GetNodeInfo then
        local consts = Constants and Constants.LegacyConsts
        local config = traits.GetConfigIDByTreeID(consts and consts.LEGACY_TREE_PROFESSIONS_ID or OVERTIME_TREE)
        local info = Kit.IsNumber(config) and traits.GetNodeInfo(config, OVERTIME_NODE)
        local r = type(info) == "table" and (info.activeRank or info.currentRank)
        if Kit.IsNumber(r) then rank = math.max(0, math.min(r, 5)) end
    end
    local changed = rank ~= overtimeRank
    overtimeRank = rank
    return changed
end
function SkillUp.Bonus() return 1 + overtimeRank * OVERTIME_PER_RANK end
function SkillUp.Chance(levels, skill, line)
    return ns.LevelingPlan.Chance(levels, skill + SkillUp.SkillBonus(line), SkillUp.Bonus())
end

---Skill and the rank's most for a skill line, as the game reads them.
function SkillUp.Skill(line)
    if not Kit.IsNumber(line) then return nil end
    local t = T()
    local game = t and t.GetProfessionInfoBySkillLineID and t.GetProfessionInfoBySkillLineID(line)
    if game and Kit.IsNumber(game.skillLevel) and game.skillLevel > 0 then
        return game.skillLevel, Kit.IsNumber(game.maxSkillLevel) and game.maxSkillLevel or nil
    end
end

---What racial and gear bonuses add to a profession's skill (a gnome's +15 Engineering): recipes turn
---yellow and gray, and can be learned, by the skill with the bonus; the route's from, to and caps stay
---the window's skill. The game's skillModifier.
function SkillUp.SkillBonus(line)
    if not Kit.IsNumber(line) then return 0 end
    local t = T()
    local game = t and t.GetProfessionInfoBySkillLineID and t.GetProfessionInfoBySkillLineID(line)
    local mod = type(game) == "table" and game.skillModifier
    return Kit.IsNumber(mod) and mod > 0 and mod or 0
end

---The open profession's name, for texts ("Leatherworking").
function SkillUp.ProfessionName(line)
    local t = T()
    local info = t and t.GetProfessionInfoBySkillLineID and Kit.IsNumber(line) and t.GetProfessionInfoBySkillLineID(line)
    return info and Kit.IsText(info.professionName, true) and info.professionName or nil
end

-- Prices ------------------------------------------------------------------------------------------

function SkillUp.SellPrice(itemID)
    if not (Kit.IsNumber(itemID) and C_Item.GetItemInfo) then return nil end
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

---What a merchant asks for one: seen by us or by Auctionator, else the client's list price
---for an item a merchant is known to sell (LevelingTrip.lua).
function SkillUp.MerchantPrice(itemID)
    local seen = module.db.vendor[itemID]
    if Kit.IsNumber(seen) then return seen end
    return ns.Auctionator.VendorPrice(itemID)
        or (SkillUp.ListPrice and SkillUp.ListPrice(itemID))
end

local function stale(seenAt)
    local maxAge = module.db.maxAge or 0
    return maxAge > 0 and Kit.IsNumber(seenAt) and time() - seenAt > maxAge * DAY
end

---Auctionator's auction price with the markup, and when it was seen; nil when unknown or too old.
function SkillUp.AuctionPrice(itemID)
    local auction, seenAt = ns.Auctionator.Price(itemID)
    if not (Kit.IsNumber(auction) and auction > 0) or stale(seenAt) then return nil end
    return auction * (1 + (module.db.markup or 0) / 100), seenAt
end

---Who the auction prices come from, for saying so: "Auctionator" or nil.
function SkillUp.PriceSource()
    if ns.Auctionator.Loaded() then return "Auctionator" end
    return nil
end

local function readPrice(itemID)
    local auction, seenAt = SkillUp.AuctionPrice(itemID)
    local vendor = SkillUp.MerchantPrice(itemID)
    local from = module.db.priceSource
    local useAuction
    if auction and vendor and SkillUp.Fastest() then
        -- Fastest: whichever is nearer, when both are known to be there; else the cheaper.
        local shop = SkillUp.NearestMerchant and SkillUp.NearestMerchant(itemID)
        local house = SkillUp.NearestAuction and SkillUp.NearestAuction()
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

---One of an item: price, source ("auction" or "merchant") and, for auction, when it was seen.
function SkillUp.Price(itemID)
    return remembered("price", itemID, readPrice, itemID)
end

---Buying `count` up the stored listings, cheapest first: total, when seen, and how many are listed
---when fewer than `count` (the rest at the dearest listing). Nil without listings or when too old.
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
    return total, rows.seenAt, left > 0 and listed or nil
end

---Buying `count`: total, source ("auction", "listings" or "merchant"), and how many are listed when
---that is fewer. The listings win over the scan's price, and over a merchant's unless the price
---source setting or a cheaper merchant says otherwise.
function SkillUp.Cost(itemID, count)
    local price, source = SkillUp.Price(itemID)
    local cost = price and price * count
    local listed, _, short = SkillUp.ListingCost(itemID, count)
    local from = module.db.priceSource
    if listed and (not cost or source ~= "merchant" or from == "auction" or (from == "cheapest" and listed < cost)) then
        return listed, "listings", short
    end
    if not cost then return nil end
    return cost, source
end

-- Auction listings from any search (Blizzard's, Auctionator's, ours): COMMODITY_SEARCH_RESULTS_UPDATED
-- (stackable goods, unitPrice and quantity, less the player's own units) and
-- ITEM_SEARCH_RESULTS_UPDATED (buyout of a whole auction). Field names from
-- AuctionHouseDocumentation.lua; an empty answer is stored only once the client says it is complete.
local function keepListings(itemID, rows, complete)
    if #rows == 0 and not complete then return end
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    for i = #rows, MAX_LISTINGS + 1, -1 do rows[i] = nil end
    rows.seenAt = time()
    module.db.listings[itemID] = rows
    if SkillUp.Check then SkillUp.Check.Answered(itemID) end
    if SkillUp.Uses and SkillUp.Uses(itemID) then SkillUp.PricesChanged() end
end

function SkillUp.OnCommodityResults(_, itemID)
    local ah = C_AuctionHouse
    if not (Kit.IsNumber(itemID) and ah and ah.GetNumCommoditySearchResults and ah.GetCommoditySearchResultInfo) then return end
    local rows = {}
    for i = 1, math.min(ah.GetNumCommoditySearchResults(itemID) or 0, MAX_LISTINGS) do
        local r = ah.GetCommoditySearchResultInfo(itemID, i)
        local count = r and Kit.IsNumber(r.quantity) and r.quantity - (Kit.IsNumber(r.numOwnerItems) and r.numOwnerItems or 0)
        if count and count > 0 and Kit.IsNumber(r.unitPrice) then rows[#rows + 1] = { r.unitPrice, count } end
    end
    keepListings(itemID, rows, ah.HasSearchResults and ah.MakeItemKey and ah.HasSearchResults(ah.MakeItemKey(itemID)))
end

function SkillUp.OnItemResults(_, itemKey)
    local ah = C_AuctionHouse
    local itemID = type(itemKey) == "table" and itemKey.itemID
    if not (Kit.IsNumber(itemID) and ah and ah.GetNumItemSearchResults and ah.GetItemSearchResultInfo) then return end
    local rows = {}
    for i = 1, math.min(ah.GetNumItemSearchResults(itemKey) or 0, MAX_LISTINGS) do
        local r = ah.GetItemSearchResultInfo(itemKey, i)
        local buyout, count = r and r.buyoutAmount, r and r.quantity
        if r and not r.containsOwnerItem and not r.containsAccountItem
            and Kit.IsNumber(buyout) and buyout > 0 and Kit.IsNumber(count) and count > 0 then
            rows[#rows + 1] = { buyout / count, count }
        end
    end
    keepListings(itemID, rows, ah.HasSearchResults and ah.HasSearchResults(itemKey))
end

local function pruneListings()
    local limit = ((module.db.maxAge or 0) > 0 and module.db.maxAge or 30) * DAY
    for id, rows in pairs(module.db.listings) do
        if type(rows) ~= "table" or not Kit.IsNumber(rows.seenAt) or time() - rows.seenAt > limit then
            module.db.listings[id] = nil
        end
    end
end

-- Recipes -----------------------------------------------------------------------------------------

local function readSchematic(id)
    local t = T()
    return t and t.GetRecipeSchematic and t.GetRecipeSchematic(id, false)
end
local function readInfo(id)
    local t = T()
    return t and t.GetRecipeInfo and t.GetRecipeInfo(id)
end
function SkillUp.Schematic(id) return remembered("schematic", id, readSchematic, id) end
function SkillUp.RecipeInfo(id) return remembered("info", id, readInfo, id) end

-- Required materials { { itemID, count, alts }, ... } as Blizzard's recipe form lists them: required
-- slots not hidden from the form, Basic, or a required Modifying slot; variableQuantities wins.
local function readReagents(id)
    local schematic = SkillUp.Schematic(id)
    if not schematic then return nil end
    local types = Enum and Enum.CraftingReagentType
    local basic, modifying = types and types.Basic or BASIC, types and types.Modifying or 0
    local list = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        local first = slot.reagents and slot.reagents[1]
        if slot.required and not slot.hiddenInCraftingForm and (slot.reagentType == basic or slot.reagentType == modifying)
            and first and Kit.IsNumber(first.itemID) then
            local alts = {}
            for _, reagent in ipairs(slot.reagents) do
                if Kit.IsNumber(reagent.itemID) then alts[#alts + 1] = reagent.itemID end
            end
            local amount = slot.quantityRequired or 1
            for _, variable in ipairs(slot.variableQuantities or {}) do
                if variable.reagent and variable.reagent.itemID == first.itemID and Kit.IsNumber(variable.quantity) then
                    amount = variable.quantity
                end
            end
            list[#list + 1] = { first.itemID, amount, alts = alts }
        end
    end
    return list
end
function SkillUp.Reagents(id) return remembered("reagents", id, readReagents, id) end

-- What a craft makes and how many on average.
local function readOutput(id)
    local schematic = SkillUp.Schematic(id)
    local item = schematic and schematic.outputItemID
    if not Kit.IsNumber(item) then return nil end
    local low, high = schematic.quantityMin, schematic.quantityMax
    low = Kit.IsNumber(low) and low > 0 and low or 1
    high = Kit.IsNumber(high) and high >= low and high or low
    return item, (low + high) / 2
end
function SkillUp.Output(id) return remembered("output", id, readOutput, id) end

-- What crafting may use: bags and the banks crafting draws from (as Blizzard's reagent slots count).
local function reagentCount(id)
    local util = ItemUtil and ItemUtil.GetCraftingReagentCount
    if util then
        local ok, n = pcall(util, id, false)
        if ok and Kit.IsNumber(n) then return n end
    end
    return C_Item.GetItemCount(id, true, false, true, true) or 0
end

function SkillUp.Have(itemID, alts)
    local total = 0
    for _, id in ipairs(alts and #alts > 0 and alts or { itemID }) do
        local n = reagentCount(id)
        if Kit.IsNumber(n) then total = total + n end
    end
    return total
end

-- In the bags only (what crafting now can use).
function SkillUp.InBags(itemID)
    return C_Item.GetItemCount(itemID, false, false, false, false) or 0
end

-- Ranks -------------------------------------------------------------------------------------------
-- Past the current one, by the Classic rules: a trainer teaches the next rank from 25 below the cap
-- (50, 125, 200) for 5s, 50s and 5g at level 10, 20, 35. Cooking's and First Aid's Expert come from a
-- book, their Artisan from a quest at 225.
local RANK_FEE = { [75] = 500, [150] = 5000, [225] = 50000 }
local RANK_LEVEL = { [75] = 10, [150] = 20, [225] = 35 }
local RANK_OTHER = {
    [185] = { [150] = { item = 16072, cost = 10000 }, [225] = { learn = 225, cost = 0, quest = "Clamlette Surprise" } },
    [129] = { [150] = { item = 16084, cost = 10000 }, [225] = { learn = 225, cost = 0, quest = "Triage" } },
}
local CRAFTING = { [171] = true, [164] = true, [185] = true, [333] = true, [202] = true, [129] = true, [165] = true, [197] = true }

---The ranks between the cap `most` and `target`: { cap, learn, cost, level, item?, quest? }.
function SkillUp.Ranks(line, most, target)
    local list = {}
    if not (CRAFTING[line] and Kit.IsNumber(most)) then return list end
    local c = most
    while c < target and RANK_FEE[c] do
        local other = RANK_OTHER[line] and RANK_OTHER[line][c] or {}
        local cost = other.cost or RANK_FEE[c]
        if other.item and SkillUp.InBags(other.item) > 0 then cost = 0 end -- the book is in the bags
        list[#list + 1] = { cap = c, learn = other.learn or (c - 25), cost = cost,
            level = RANK_LEVEL[c], item = other.item, quest = other.quest }
        c = c + RANK_STEP
    end
    return list
end

---The targets the panel offers: every 25 past the skill, up to 300 where the ranks are known.
function SkillUp.Targets(line, skill, most)
    local top = CRAFTING[line] and 300 or most
    local list = {}
    for t = (math.floor(skill / 25) + 1) * 25, top - 1, 25 do list[#list + 1] = t end
    if top > skill then list[#list + 1] = top end
    return list
end

---The target: the one picked, else the rank's most (the next rank's once it can be learned).
function SkillUp.Target(line, skill, most)
    local picked = module.db.targets[line]
    if Kit.IsNumber(picked) and picked > skill then return picked end
    if not most then return nil end
    local next = SkillUp.Ranks(line, most, most + RANK_STEP)[1]
    if next and skill >= next.learn then return most + RANK_STEP end
    return most
end

-- Raised whenever something a route rests on changes (SkillUp.Forget: prices, bags, recipes learned,
-- item and spell info; skipped recipes; settings). A kept route made at the same count, skill and
-- target is still right, so switching back to its profession plans nothing.
local generation = 0

function SkillUp.SetTarget(line, target)
    module.db.targets[line] = target
    SkillUp.Replan(true)
end

-- Skipped recipes: a step right-clicked away, kept by recipe ID; listed in the panel's top menu,
-- where a click uses one again.
function SkillUp.LeaveOut(line, recipeID, on)
    if not (line and recipeID) then return end
    local all = module.db.leftOut
    all[line] = all[line] or {}
    all[line][recipeID] = on and true or nil
    if not next(all[line]) then all[line] = nil end
    module.db.keptRoutes[line] = nil
    generation = generation + 1
    SkillUp.Replan(true)
end

function SkillUp.IsLeftOut(line, recipeID)
    return line ~= nil and module.db.leftOut[line] ~= nil and module.db.leftOut[line][recipeID] == true
end

function SkillUp.LeftOut(line)
    local ids = {}
    for id in pairs(line and module.db.leftOut[line] or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

function SkillUp.PlanAgain(line)
    module.db.keptRoutes[line] = nil
    generation = generation + 1
    SkillUp.Replan(true)
end

-- How an unknown recipe is learned: a trainer's offer, a plan a merchant sells, or one on the auction
-- house; { cost, skill, kind, item, feeUnknown } or nil.
-- The skill a recipe asks before it can be learned: the teaching item's (generated table), else an
-- estimate for one only a trainer teaches (the table has no figure: 0), 25 below where it turns
-- yellow, as the Classic trainers mostly ask.
local function learnSkill(src)
    if not src then return 1 end
    if Kit.IsNumber(src[2]) and src[2] > 0 then return src[2] end
    return math.max(1, (src[3] or 1) - 25)
end
SkillUp.LearnSkill = learnSkill

local function learnFor(id, name)
    local trained = Kit.IsText(name) and module.db.trained[name]
    if trained then return { cost = trained[1] or 0, skill = trained[2] or 0, kind = "trainer" } end
    local src = ns.RecipeSources and ns.RecipeSources[id]
    -- A recipe item already in the bags costs nothing more (it only has to be used).
    for i = 5, #(src or {}) do
        if SkillUp.InBags(src[i]) > 0 then
            local plan = module.db.recipePlans[name]
            return { cost = 0, skill = plan and plan[2] or learnSkill(src), kind = "held", item = src[i] }
        end
    end
    if module.db.plans then
        local plan = Kit.IsText(name) and module.db.recipePlans[name]
        if plan then return { cost = plan[1] or 0, skill = plan[2] or 0, kind = "merchant", item = plan[3] } end
        local best
        for i = 5, #(src or {}) do
            local item = src[i]
            local price = SkillUp.MerchantPrice(item)
            if price and (not best or price < best.cost) then
                best = { cost = price, skill = learnSkill(src), kind = "merchant", item = item }
            end
            price = SkillUp.AuctionPrice(item)
            if price and (not best or price < best.cost) then
                best = { cost = price, skill = learnSkill(src), kind = "auction", item = item }
            end
        end
        if best then return best end
    end
    -- No item teaches it: a trainer does. Its fee shows once you have seen it at one.
    if module.db.trainerUnseen and src and #src == 4 then
        return { cost = 0, skill = learnSkill(src), kind = "trainer", feeUnknown = true }
    end
end

-- Lazily read fields of a recipe the route may never use (gray ones: the planner skips them, only a
-- sub-craft reads their materials).
local LATER = { __index = function(entry, key)
    local value
    if key == "reagents" then
        value = SkillUp.Reagents(entry.id) or {}
    elseif key == "output" or key == "made" then
        local output, made = SkillUp.Output(entry.id)
        rawset(entry, "output", output or false)
        rawset(entry, "made", made or 1)
        return rawget(entry, key) or nil
    elseif key == "sell" then
        value = SkillUp.SellPrice(entry.output) or false
    else
        return nil
    end
    rawset(entry, key, value)
    return value or nil
end }

local function entryFor(id, info, levels, learn, skill)
    local entry = setmetatable({
        id = id, name = info.name, icon = info.icon, learned = info.learned and true or false,
        yellow = levels.yellow, gray = levels.gray, learn = learn,
        points = Kit.IsNumber(info.numSkillUps) and info.numSkillUps > 1 and info.numSkillUps or 1,
    }, LATER)
    if not (Kit.IsNumber(skill) and levels.gray <= skill) then
        local _ = entry.reagents, entry.output, entry.sell -- read now: the route will
    end
    return entry
end

---The planner's recipes for the open profession: list, makers (item -> learned recipe), skill line,
---skill and the rank's most; nil when the window shows nothing that gives skill. `yield` is called
---between recipes so the job can spread over frames.
-- The recipe read is the costly part of a plan (every recipe's info and materials, and the generated
-- table's for the ones the list doesn't hold), and it rarely changes: it is kept per open profession
-- and list size, and SkillUp.Forget drops it when what it holds may have moved (a recipe learned, a
-- trainer or merchant seen, prices, item info that came late, an option).
local recipeCache
-- Each profession's last recipe read and route, by ListKey, so switching back to a profession's tab
-- shows its route at once (then planned again behind it) instead of reading and planning from
-- nothing. One entry per profession: a new list for it (a recipe learned) replaces the old.
local reads, shownRoutes = {}, {}
local function professionOf(key) return key and key:match("^(.-):") end
local function keepFor(store, key, value)
    local prof = professionOf(key)
    for k in pairs(store) do if professionOf(k) == prof then store[k] = nil end end
    store[key] = value
end

function SkillUp.Forget() recipeCache = nil; wipe(reads); generation = generation + 1 end

-- Which profession the window shows, and how many recipes it lists: the recipe read is kept while
-- both stay the same.
function SkillUp.ListKey()
    local t = T()
    local ok, info = pcall(function() return t and t.GetBaseProfessionInfo and t.GetBaseProfessionInfo() end)
    local ids = t and t.GetAllRecipeIDs and t.GetAllRecipeIDs()
    if not (ok and type(info) == "table" and type(ids) == "table") then return nil end
    return tostring(info.professionID) .. ":" .. #ids
end

local readRecipes
local spellAsked = {} -- recipe spells asked for (RequestLoadSpellData) this session

function SkillUp.Recipes(yield)
    local key = SkillUp.ListKey()
    if not (recipeCache and key and recipeCache.key == key) then
        recipeCache = key and reads[key] or nil
    end
    if not (recipeCache and key and recipeCache.key == key) then
        local list, makers, line = readRecipes(yield)
        recipeCache = list and { key = key, list = list, makers = makers, line = line } or nil
        if recipeCache and key then keepFor(reads, key, recipeCache) end
    end
    if not recipeCache then return nil end
    local line = recipeCache.line
    local skill, most = SkillUp.Skill(line)
    return recipeCache.list, recipeCache.makers, line, skill, most
end

function readRecipes(yield)
    local t = T()
    if not (t and t.GetAllRecipeIDs and t.GetRecipeInfo and SkillUp.ListHasSkillUps()) then return nil end
    yield = yield or function() end
    local list, makers, seen, line, skill = {}, {}, {}, nil, nil
    local learnedNames = {}
    local ids = t.GetAllRecipeIDs() or {}
    local listed = {}
    for _, id in ipairs(ids) do
        listed[id] = true
        local info = SkillUp.RecipeInfo(id)
        if info and info.learned and Kit.IsText(info.name) then learnedNames[info.name] = true end
        yield()
    end
    for _, id in ipairs(ids) do
        local info = SkillUp.RecipeInfo(id)
        local levels = info and not info.isRecraft and Kit.IsText(info.name) and SkillUp.Levels(info)
        if levels then
            line = line or levels.skillLine
            if not skill and line then skill = SkillUp.Skill(line) end
            local learn = not info.learned and not learnedNames[info.name] and learnFor(id, info.name)
            local key = info.name .. (info.learned and "+" or "-")
            if (info.learned or learn) and not seen[key] then
                seen[key] = true
                local entry = entryFor(id, info, levels, learn or nil, skill)
                list[#list + 1] = entry
                if entry.learned and entry.output and not makers[entry.output] then makers[entry.output] = entry end
            end
        end
        yield()
    end
    if not line then return nil end
    -- Recipes the open list doesn't hold (Classic lists only what you know): the game's own table
    -- names them, and the client reads a recipe's materials by its spell.
    for id, row in pairs(ns.RecipeSources or {}) do
        if row[1] == line and not listed[id] then
            local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
            -- A recipe spell the client hasn't loaded yet has no name: the first route after login
            -- then had no recipes to learn at all ("No recipe you can get…" until opened again). Ask
            -- for it; SPELL_DATA_LOAD_RESULT plans again (SkillUp.spellsMissing, its own flag: spells
            -- load all the time).
            -- Each spell is asked for once a session, so one the client never has can't plan again and again.
            if not spellAsked[id] and (not Kit.IsText(name) or (C_Spell.IsSpellDataCached and not C_Spell.IsSpellDataCached(id))) then
                spellAsked[id] = true
                SkillUp.spellsMissing = true
                if C_Spell.RequestLoadSpellData then C_Spell.RequestLoadSpellData(id) end
            end
            local learn = Kit.IsText(name) and not learnedNames[name] and learnFor(id, name)
            -- GetRecipeSchematic answers a table for any spell: a recipe counts only with materials
            -- and something it makes.
            local reagents = learn and SkillUp.Reagents(id)
            if learn and not seen[name .. "-"] and reagents and #reagents > 0 and SkillUp.Output(id) then
                seen[name .. "-"] = true
                local info = { name = name, learned = false, icon = C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id) }
                list[#list + 1] = entryFor(id, info, { yellow = row[3], gray = row[4] }, learn, skill)
            end
            yield()
        end
    end
    return list, makers, line
end

-- The route job -----------------------------------------------------------------------------------

SkillUp.route = nil -- { line, skill, most, target, result, saving, kept, planning }

local function market()
    return {
        Unit = function(id) return SkillUp.Price(id) end,
        Cost = function(id, n) return SkillUp.Cost(id, n) end,
        Have = function(id, alts) return SkillUp.Have(id, alts) end,
        Seller = function(id)
            return remembered("seller", id, function(item)
                local _, source = SkillUp.Price(item)
                if source ~= "merchant" or not SkillUp.NearestMerchant then return nil end
                local m = SkillUp.NearestMerchant(item)
                return m and m.key or nil
            end, id)
        end,
    }
end

local function withoutLeftOut(list, line)
    local out = module.db.leftOut[line]
    if not out then return list end
    local kept = {}
    for _, r in ipairs(list) do if not out[r.id] then kept[#kept + 1] = r end end
    return kept
end

-- Plans afresh, and over the kept route's recipes when one is saved for this line and target and it
-- still gets as far. Returns the result, what planning again would save, and whether it was kept.
-- Troubleshooting Log: which part of the job a slice spent its time in, for slices far over the
-- budget (a stretch with no pause in it).
local phase = "start"
local SLOW_SLICE = 8 -- ms

-- The other mode's plan, made fresh (never a kept one), so the panel can say what choosing it would
-- change: crafts, stops and gold in the end. Run in the same job, sliced like the route itself.
local function planOther(input, fastest)
    local other = {}
    for k, v in pairs(input) do other[k] = v end
    other.tripWorth = fastest and FAST_STOP or 0
    other.craftWorth = fastest and FAST_CRAFT or 0
    other.learnWorth = fastest and FAST_STOP or 0
    local result = ns.LevelingPlan.Run(other)
    return result and { mode = fastest and "fastest" or "cheapest", result = result } or nil
end

local function planRoute(list, makers, line, skill, most, target, yield)
    local fastest = SkillUp.Fastest()
    local input = {
        from = skill, to = target, recipes = withoutLeftOut(list, line), makers = makers,
        ranks = SkillUp.Ranks(line, most, target), cap = most, market = market(),
        bonus = SkillUp.Bonus(), check = yield, skillBonus = SkillUp.SkillBonus(line), sure = SURE,
        tripWorth = fastest and FAST_STOP or 0, craftWorth = fastest and FAST_CRAFT or 0,
        learnWorth = fastest and FAST_STOP or 0,
        phase = function(name) phase = (phase:match("^(%a+)") or phase) .. ":" .. name end,
    }
    phase = "plan"
    yield() -- the read's last stretch and this setup in one slice was too much
    local fresh = ns.LevelingPlan.Run(input)
    local all = input.recipes -- the other mode plans from all of them, not a kept plan's
    local kept = module.db.keptRoutes[line]
    if kept and kept.target == target and type(kept.ids) == "table" then
        local allowed, subset = {}, {}
        for _, id in ipairs(kept.ids) do allowed[id] = true end
        for _, r in ipairs(input.recipes) do if allowed[r.id] then subset[#subset + 1] = r end end
        input.recipes = subset
        phase = "kept"
        local again = ns.LevelingPlan.Run(input)
        input.recipes = all
        if again and fresh and again.reached >= fresh.reached then
            local saving = not (again.unpriced or fresh.unpriced) and again.total - fresh.total or nil
            return again, saving and saving >= 1 and saving or nil, true, input
        end
    end
    if fresh and #fresh.steps > 0 then
        local ids = {}
        for _, step in ipairs(fresh.steps) do
            if step.kind == "craft" then ids[#ids + 1] = step.recipe.id end
        end
        module.db.keptRoutes[line] = { target = target, ids = ids }
    end
    return fresh, nil, false, input
end

-- What the route buys, for Stockpile at a merchant and the auction check with the window closed: kept
-- by the skill range that uses it, so what is still wanted shrinks as the skill goes up (crafting uses
-- the materials up; a count to hold would ask to buy them back). One per profession.
local function saveNeed(line, result)
    if not line then return end
    local buys, alts = {}, {}
    for _, row in ipairs(result and result.shopping or {}) do
        if not row.craft then buys[row.itemID] = true; alts[row.itemID] = row.alts end
    end
    local steps = {}
    for _, step in ipairs(result and result.steps or {}) do
        if (step.kind == "craft" or step.kind == "make") and step.recipe then
            local from = step.from or step.at
            local to = step.to or (from and from + 1) -- a sub-craft is made before the step at `at`
            local items = {}
            for _, reagent in ipairs(step.recipe.reagents or {}) do
                if buys[reagent[1]] then items[reagent[1]] = (items[reagent[1]] or 0) + reagent[2] * step.crafts end
            end
            if from and next(items) then steps[#steps + 1] = { from = from, to = to, items = items } end
        end
    end
    module.db.routeNeed[line] = #steps > 0 and { steps = steps, alts = alts } or nil
end

-- What a saved need still uses at `skill`: the steps not reached yet, and the part of the one under way.
local function needLeft(entry, skill)
    local left = {}
    for _, step in ipairs(entry.steps or {}) do
        local from, to = step.from, step.to
        if Kit.IsNumber(from) and Kit.IsNumber(to) and to > from and (not skill or to > skill) then
            local share = skill and skill > from and (to - skill) / (to - from) or 1
            for itemID, count in pairs(step.items or {}) do
                left[itemID] = (left[itemID] or 0) + count * share
            end
        end
    end
    return left
end

local job -- { co, line } while a plan is being made
local again = false -- asked to plan again while one was running
local stepTimer = Kit.Timer(module)
-- The game's precise clock in ms: debugprofilestop is a fallback only, as any addon can reset it.
local function clock()
    if GetTimePreciseSec then return GetTimePreciseSec() * 1000 end
    return debugprofilestop and debugprofilestop() or 0
end
local sliceStart = 0

local function yield()
    if coroutine.running() and clock() - sliceStart > BUDGET then coroutine.yield() end
end

local function work()
    local gen = generation
    SkillUp.Pass(function()
        SkillUp.ReadOvertime()
        phase = "read"
        local list, makers, line, skill, most = SkillUp.Recipes(yield)
        if not (list and skill and most) then
            SkillUp.route = nil
            return
        end
        local target = SkillUp.Target(line, skill, most)
        local key = recipeCache and recipeCache.key
        if job then job.key = key end
        local route = { line = line, skill = skill, most = most, target = target, gen = gen, key = key }
        -- The last comparison stays on screen until the new one is made (it would blink out on
        -- every re-plan: bags, prices), if it is for this profession, target and mode.
        local last = SkillUp.route
        local otherMode = SkillUp.Fastest() and "cheapest" or "fastest"
        if last and last.line == line and last.target == target and last.other and last.other.mode == otherMode then
            route.other = last.other
        end
        local input
        if target > skill then
            route.result, route.saving, route.kept, input = planRoute(list, makers, line, skill, most, target, yield)
        end
        -- The window moved to another profession meanwhile: kept for its tab, not shown, and planned
        -- again (with its comparison) when that tab comes back.
        if key and SkillUp.ListKey() ~= key then
            route.gen = nil
            keepFor(shownRoutes, key, route)
            return
        end
        SkillUp.route = route
        if job then job.route = route end
        if key then keepFor(shownRoutes, key, route) end
        saveNeed(line, route.result)
        SkillUp.Watch(route)
        -- The route shows now; the other mode's plan, for the comparison row, follows in later slices.
        if input then
            route.comparing = otherMode -- the panel keeps the row's place meanwhile
            phase = "compare"
            if SkillUp.OnRoute then SkillUp.OnRoute() end
            route.other = planOther(input, not SkillUp.Fastest())
            route.comparing = nil
        end
    end)
end

-- What a finished route depends on in the bags: the counts of what it buys or uses and of the recipe
-- and rank items it learns from. A bag change re-plans only when one of these moved (looting cloth
-- for another profession, or selling junk, doesn't).
local watched = {}
local function watchedItems(route)
    local items = {}
    local result = route and route.result
    for _, row in ipairs(result and result.shopping or {}) do
        items[row.itemID] = true
        for _, alt in ipairs(row.alts or {}) do items[alt] = true end
    end
    for _, step in ipairs(result and result.steps or {}) do
        local learn = step.recipe and step.recipe.learn
        if learn and learn.item then items[learn.item] = true end
        if step.rank and step.rank.item then items[step.rank.item] = true end
        for _, reagent in ipairs(step.recipe and step.recipe.reagents or {}) do items[reagent[1]] = true end
    end
    return items
end
function SkillUp.Watch(route)
    watched = {}
    for itemID in pairs(watchedItems(route)) do watched[itemID] = SkillUp.Have(itemID) end
end
local function bagsMoved()
    for itemID, count in pairs(watched) do
        if SkillUp.Have(itemID) ~= count then return true end
    end
    return false
end

-- Whether an item matters to the open profession's plans: a material of a recipe it reads, or an
-- item that teaches one (an auction search for anything else changes nothing here).
function SkillUp.Uses(itemID)
    if not recipeCache then return false end
    if not recipeCache.uses then
        local uses = {}
        for _, r in ipairs(recipeCache.list) do
            for _, reagent in ipairs(rawget(r, "reagents") or {}) do
                uses[reagent[1]] = true
                for _, alt in ipairs(reagent.alts or {}) do uses[alt] = true end
            end
            if r.learn and r.learn.item then uses[r.learn.item] = true end
            local src = ns.RecipeSources and ns.RecipeSources[r.id]
            for i = 5, #(src or {}) do uses[src[i]] = true end
        end
        recipeCache.uses = uses
    end
    return recipeCache.uses[itemID] and true or false
end

local function slice()
    if not job then return end
    sliceStart = clock()
    local from = phase
    local ok, err = coroutine.resume(job.co)
    local took = clock() - sliceStart
    if took > SLOW_SLICE and Kit.Logging() then
        Kit.Log(module, "slowSlices", { ms = math.floor(took * 10) / 10, from = from, to = phase })
    end
    if not ok then
        job = nil
        SkillUp.EndPass()
        SkillUp.readFailed = true
        if SkillUp.OnRoute then SkillUp.OnRoute() end
        local handler = geterrorhandler and geterrorhandler()
        if handler then handler(err) end
        return
    end
    if coroutine.status(job.co) == "dead" then
        job = nil
        SkillUp.readFailed = nil
        SkillUp.readDone = true
        if again then
            again = false
            SkillUp.Replan(true)
            return
        end
        if SkillUp.route then SkillUp.route.planning = nil end
        if SkillUp.OnRoute then SkillUp.OnRoute() end
    else
        stepTimer:Start(0, slice)
    end
end

-- Whether a route is wanted now: the window shows a profession that gives skill, and the panel or
-- the list's marks use it.
local function wanted()
    local frame = _G.ProfessionsFrame
    return module.enabled and replaced.Running() and frame and frame:IsShown() and SkillUp.ListHasSkillUps()
        and (module.db.panelShown or module.db.listMark)
end

---Plans the route again: at once (the first slice now) or after a short quiet spell.
local replanSoon, replanCancel
local current -- below, with the events that use it
-- Back on a profession planned before: its last route at once, before any waiting; the new one is
-- planned behind it. (Shown only once the re-plan started, it came up to 1.5 s late: the window's
-- list updates during a tab switch keep putting the re-plan off.)
local function showKept()
    if not wanted() then return end
    local ok, key = pcall(SkillUp.ListKey) -- a failing list is the job's to report, not this call's
    local shown = ok and key and shownRoutes[key]
    if shown and SkillUp.route ~= shown and shown.result then
        SkillUp.route = shown
        if SkillUp.OnRoute then SkillUp.OnRoute() end
    end
end

-- The shown route needs no planning: made since the last change, for this list, skill and target.
local function upToDate()
    local route = SkillUp.route
    if not (route and route.result and wanted()) then return false end
    local ok, fine = pcall(function()
        if not current() then return false end
        return route.target == SkillUp.Target(route.line, route.skill, route.most)
    end)
    return ok and fine
end

-- Drops the job under way (it was for another profession): its half-made comparison is not kept,
-- and its route is planned again when its profession comes back.
local function dropJob()
    if job.route then job.route.comparing = nil; job.route.gen = nil end
    job, again = nil, false
    stepTimer:Cancel()
    SkillUp.EndPass()
end

function SkillUp.Replan(now)
    showKept()
    if upToDate() then
        if job and job.key ~= SkillUp.route.key then dropJob() end
        if SkillUp.route.planning then SkillUp.route.planning = nil end
        replanCancel()
        return
    end
    if not now then return replanSoon() end
    if not wanted() then return end
    if job then again = true return end
    -- "Planning…" only while there is nothing to show yet: a quiet re-plan (bags, prices) keeps the
    -- route on screen until the new one is in, and the panel isn't redrawn for it.
    if SkillUp.route and not SkillUp.route.result and not SkillUp.route.planning then
        SkillUp.route.planning = true
        if SkillUp.OnRoute then SkillUp.OnRoute() end
    end
    job = { co = coroutine.create(work) }
    slice()
end
replanSoon, replanCancel = Kit.Debounce(function() SkillUp.Replan(true) end, 0.3, 1.5, module)

-- While crafting: a craft changes the bags and the skill every few seconds. The route is planned
-- again once crafting has stopped for a moment, not after each craft;
-- the panel's counts still follow the bags meanwhile.
local QUIET = 3
local quietTimer = Kit.Timer(module)
local function casting()
    return (UnitCastingInfo and UnitCastingInfo("player")) or (UnitChannelInfo and UnitChannelInfo("player"))
end
local function whenQuiet()
    quietTimer:Start(QUIET, function()
        if casting() then return whenQuiet() end
        SkillUp.Replan(true)
    end)
end
SkillUp.ReplanWhenQuiet = whenQuiet

---What the last route still has to buy right now: itemID -> count; nil when nothing.
function SkillUp.RouteWanted()
    if not (module.enabled and replaced.Running()) then return nil end
    local total, alts = {}, {}
    for line, entry in pairs(module.db.routeNeed) do
        -- (The old shape, itemID -> { want }, is skipped: the next plan replaces it.)
        if Kit.IsNumber(line) and type(entry) == "table" and type(entry.steps) == "table" then
            local skill = SkillUp.Skill(line)
            for itemID, n in pairs(needLeft(entry, skill)) do
                total[itemID] = (total[itemID] or 0) + n
                alts[itemID] = alts[itemID] or (type(entry.alts) == "table" and entry.alts[itemID]) or nil
            end
        end
    end
    local wantedNow, any = {}, false
    for itemID, n in pairs(total) do
        local short = math.ceil(n - 1e-9) - SkillUp.Have(itemID, alts[itemID])
        if short > 0 then wantedNow[itemID], any = short, true end
    end
    return any and wantedNow or nil
end

function SkillUp.Running() return replaced.Running() end

-- Merchants and trainers --------------------------------------------------------------------------

local RECIPE_CLASS = 9 -- Enum.ItemClass.Recipe
local minSkillPattern
local function requiredSkill(index)
    if not (ITEM_MIN_SKILL and C_TooltipInfo and C_TooltipInfo.GetMerchantItem) then return nil end
    minSkillPattern = minSkillPattern or ("^" .. ITEM_MIN_SKILL:gsub("[%(%)%.%-%+%[%]]", "%%%0")
        :gsub("%%s", ".+"):gsub("%%d", "(%%d+)") .. "$")
    local data = C_TooltipInfo.GetMerchantItem(index)
    for _, line in ipairs(type(data) == "table" and data.lines or {}) do
        local n = Kit.IsText(line.leftText) and line.leftText:match(minSkillPattern)
        if n then return tonumber(n) end
    end
end

-- MERCHANT_SHOW: what each item costs here, and the plans sold (by the recipe name after the colon).
function SkillUp.LearnMerchant()
    local vendor = module.db.vendor
    for i = 1, GetMerchantNumItems and GetMerchantNumItems() or 0 do
        local id = GetMerchantItemID and GetMerchantItemID(i)
        local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(i)
        local price, stack = info and info.price, info and info.stackCount
        if Kit.IsNumber(id) and Kit.IsNumber(price) and price > 0 and not (info and info.hasExtendedCost) then
            vendor[id] = price / (Kit.IsNumber(stack) and stack > 0 and stack or 1)
            local classID = select(6, C_Item.GetItemInfoInstant(id))
            if classID == RECIPE_CLASS then
                local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
                local taught = Kit.IsText(name) and name:match("^[^:]+:%s*(.+)$")
                local skill = requiredSkill(i)
                if taught and skill then module.db.recipePlans[taught] = { price, skill, id } end
            end
        end
    end
    if SkillUp.LearnShop then SkillUp.LearnShop() end
    SkillUp.Forget()
end

-- TRAINER_SHOW/UPDATE: each recipe a profession trainer offers, its fee and the skill it asks.
function SkillUp.LearnTrainer()
    if not (IsTradeskillTrainer and IsTradeskillTrainer()) then return end
    local trained = module.db.trained
    local step = GetTrainerServiceStepIndex and GetTrainerServiceStepIndex()
    for i = 1, GetNumTrainerServices and GetNumTrainerServices() or 0 do
        local name, kind = GetTrainerServiceInfo(i)
        if i ~= step and Kit.IsText(name) and kind ~= "used" then
            local cost = GetTrainerServiceCost(i)
            local _, rank = GetTrainerServiceSkillReq(i)
            trained[name] = { Kit.IsNumber(cost) and cost or 0, Kit.IsNumber(rank) and rank or 0 }
        end
    end
    if SkillUp.LearnTrainerSpot then SkillUp.LearnTrainerSpot() end
    SkillUp.Forget()
end

-- On and off --------------------------------------------------------------------------------------

-- Whether the shown route is still the open profession's at its skill and cap: nothing to plan.
function current()
    local route = SkillUp.route
    if not (route and route.gen == generation and route.key and route.key == SkillUp.ListKey()) then
        return false
    end
    local skill, most = SkillUp.Skill(route.line)
    return skill == route.skill and most == route.most
end
SkillUp.Current = current

-- Blizzard_Professions loaded, or the window opened: plan when what is shown isn't current.
local function professionsLoaded()
    if SkillUp.Attach and not SkillUp.Attached() then SkillUp.Attach() end
    if not current() then SkillUp.Replan() end
end

-- TRADE_SKILL_LIST_UPDATE comes often while the window is open (picking recipes, filters, searching):
-- it plans only when another profession is open or the list grew (SkillUp.ListKey) or the skill moved.
local function listUpdated()
    if SkillUp.Attach and not SkillUp.Attached() then SkillUp.Attach() end
    if not current() then SkillUp.Replan() end
end

-- A skill changed (any skill: weapon skills too): plan only when the open profession's moved, once
-- crafting has paused.
local function skillChanged()
    if SkillUp.route and current() then return end
    whenQuiet()
end

-- Bags: the panel's counts follow at once; the route is planned again only when something it uses
-- moved, once crafting has paused.
local function bagsChanged()
    if SkillUp.OnRoute then SkillUp.OnRoute() end
    if not SkillUp.route then return end
    -- A recipe item or a rank book that turned up (or went) changes what learning costs.
    if bagsMoved() then
        SkillUp.Forget()
        whenQuiet()
    end
end

-- New prices: drop the recipe read (learning costs use them) and plan again; while Check Prices is
-- asking the auction house, once it has finished.
local pricesPending = false
function SkillUp.PricesChanged()
    if not (module.enabled and replaced.Running()) then return end
    SkillUp.Forget()
    if SkillUp.Check and SkillUp.Check.Running() then
        pricesPending = true
        return
    end
    pricesPending = false
    SkillUp.Replan()
end
function SkillUp.CheckEnded()
    if pricesPending then SkillUp.PricesChanged() end
end

-- Item or spell info the plan missed (sell prices of what it makes, recipe spells not loaded yet)
-- came in: plan once more, after the burst.
local itemInfoArrived = false
local itemInfoSoon = Kit.Debounce(function()
    if itemInfoArrived then
        itemInfoArrived = false
        SkillUp.Forget()
        SkillUp.Replan()
    end
end, 1, 5, module)

---GET_ITEM_INFO_RECEIVED: plans again only for an item the plan asked for that has now loaded; one
---that fails to load is dropped, so it can't keep the route re-planning.
function SkillUp.ItemInfoReceived(itemID, success)
    local missing = SkillUp.infoMissing
    if not (missing and Kit.IsNumber(itemID) and missing[itemID]) then return end
    missing[itemID] = nil
    if next(missing) == nil then SkillUp.infoMissing = nil end
    if success == true then
        itemInfoArrived = true
        itemInfoSoon()
    end
end

local spellInfoSoon = Kit.Debounce(function()
    if SkillUp.spellsMissing then
        SkillUp.spellsMissing = nil
        SkillUp.Forget()
        SkillUp.Replan()
    end
end, 1, 5, module)

-- Auctionator's scan finished: plan with its new prices (once registered, it can't be undone).
local function pricesChanged() SkillUp.PricesChanged() end

module.OnEnable = function(self)
    if not replaced.Enable() then return end
    pruneListings()
    SkillUp.ReadOvertime()
    self:On("ADDON_LOADED", function(_, name) if name == "Blizzard_Professions" then professionsLoaded() end end)
    self:On("TRADE_SKILL_SHOW", professionsLoaded)
    self:On("TRADE_SKILL_LIST_UPDATE", listUpdated)
    self:On("SKILL_LINES_CHANGED", skillChanged)
    self:On("CHAT_MSG_SKILL", skillChanged)
    self:On("BAG_UPDATE_DELAYED", bagsChanged)
    self:On("NEW_RECIPE_LEARNED", function() SkillUp.Forget(); SkillUp.Replan() end)
    self:On("SPELL_DATA_LOAD_RESULT", function()
        if SkillUp.spellsMissing then spellInfoSoon() end
    end)
    self:On("GET_ITEM_INFO_RECEIVED", function(_, itemID, success)
        SkillUp.ItemInfoReceived(itemID, success)
        -- A name the panel showed as a placeholder: redraw (coalesced) once it is in.
        if SkillUp.namesMissing and SkillUp.OnRoute then
            SkillUp.namesMissing = nil
            SkillUp.OnRoute()
        end
    end)
    self:On("TRAIT_CONFIG_UPDATED", function() if SkillUp.ReadOvertime() then SkillUp.Replan() end end)
    self:On("TRADE_SKILL_CLOSE", function() if SkillUp.HidePanel then SkillUp.HidePanel() end end)
    self:On("MERCHANT_SHOW", SkillUp.LearnMerchant)
    self:On("TRAINER_SHOW", SkillUp.LearnTrainer)
    self:On("TRAINER_UPDATE", SkillUp.LearnTrainer)
    self:On("COMMODITY_SEARCH_RESULTS_UPDATED", SkillUp.OnCommodityResults)
    self:On("ITEM_SEARCH_RESULTS_UPDATED", SkillUp.OnItemResults)
    ns.Auctionator.OnPrices(pricesChanged)
    if SkillUp.TripListen then SkillUp.TripListen(self) end
    if SkillUp.Check then SkillUp.Check.Listen(self) end
    professionsLoaded()
end

module.OnDisable = function()
    replaced.Stop()
    job, again = nil, false
    SkillUp.EndPass() -- a pass cut off mid-way would keep its memo for good
    SkillUp.Forget()
    watched, pricesPending, SkillUp.infoMissing, SkillUp.spellsMissing = {}, false, nil, nil
    itemInfoArrived = false
    SkillUp.route = nil
    wipe(shownRoutes); wipe(reads)
    if SkillUp.Check then SkillUp.Check.Stop() end
    -- The trip ends: the pin stays on the map as it is, but is no longer kept or moved on.
    if SkillUp.StopFollowing then SkillUp.StopFollowing() end
    if SkillUp.HidePanel then SkillUp.HidePanel() end
end

module.OnOptionChanged = function(_, key)
    if not replaced.Running() then return end
    if key == "priceSource" or key == "plans" or key == "trainerUnseen" or key == "markup" or key == "maxAge"
        or key == "mode" then
        module.db.keptRoutes = {}
    end
    wipe(shownRoutes) -- made with the old setting: not to be shown on switching back
    SkillUp.Forget()
    SkillUp.Replan(true)
    if SkillUp.OnRoute then SkillUp.OnRoute() end
end
