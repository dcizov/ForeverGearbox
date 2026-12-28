-- Profession Leveling (module ExtrasSkillUp, its saved-data key): the cheapest
-- route from your skill to a target, in a panel beside the profession window, with the trip to the
-- trainer, merchants and auction house that gets you what it needs, pinned on the map stop by stop.
-- It stays idle with a notice while another profession planner (Crafteer) is loaded. Our data comes
-- from the game's tables (Data/RecipeSources.lua, Data/VendorPrices.lua), QuestieDB and what the
-- player sees in game.
--
-- The files (in .toc order) and what they share on ns.SkillUp:
--   Leveling.lua         this file: settings, ns.SkillUp, one pass's memo, what the later files fill in
--   LevelingPrices.lua   prices: merchants, the auction house, listings; plans and fees met at merchants and trainers
--   LevelingRecipes.lua  reading the game: levels and chance, recipes and materials, ranks, targets, what the bags hold
--   LevelingPlan.lua     ns.LevelingPlan, the planner (pure Lua)
--   LevelingJob.lua      the route job (read and plan over frames), planning again, the module's events
--   LevelingTrip.lua     where things are: merchants (met, else QuestieDB), trainers and auction
--                        houses met; the trip's stops, their order and the map pin
--   LevelingAuction.lua  Check Prices at the auction house, Send to Auctionator
--   LevelingText.lua     ns.LevelingText: the panel's texts, tooltips and clicks
--   LevelingRows.lua     ns.LevelingRows: draws each kind of row in the panel's list
--   LevelingPanel.lua    the side tab and the panel
--
-- Words used across these files: a route is the plan for one profession (recipes from skill to
-- target, SkillUp.route); a step is one recipe crafted over a skill range; a stop is a place the trip
-- visits (trainer, merchant, auction house); a listing is one auction a search returned; the route
-- job is the coroutine that reads and plans, run a slice (at most BUDGET ms) per frame; a pass is
-- one read of the game with lookups memoized (SkillUp.Pass). LevelingTrip.lua, LevelingAuction.lua
-- and LevelingPanel.lua fill in the SkillUp functions this file starts as no-ops.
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
-- Events (LevelingJob.lua): TRADE_SKILL_SHOW/LIST_UPDATE, ADDON_LOADED (Blizzard_Professions), SKILL_LINES_CHANGED,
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
    trained = {},         -- recipe name -> { cost, required skill, specialization's spell? } as a trainer offered it
    recipePlans = {},     -- recipe name -> { price, required skill, plan item } seen at a merchant
    routeNeed = {},       -- skill line -> { steps = { { from, to, items = { [itemID] = count } } }, alts }: what each profession's last route uses of what it buys
    shops = {},           -- npcID -> { name, mapID, x, y, items = { [itemID] = true } } merchants met;
                          -- (few = { [itemID] = { left, price } }: small stocks);
                          -- these three also { sides = { Alliance = true } }: whose characters met it
    itemNames = {},       -- itemID -> { name, quality } the panel showed, so a name the client has not
                          -- loaded yet shows at once; namesLocale says the client language they are in
    namesLocale = "",
    trainerSpots = {},    -- npcID -> { name, mapID, x, y, profession } trainers met
    auctionSpots = {},    -- npcID -> { name, mapID, x, y } auctioneers met
})

-- What belongs to one character's skill; the rest (places met, prices, skipped recipes) serves all.
module.perCharacter = { targets = true, keptRoutes = true, routeNeed = true }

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

local SkillUp = { module = module, replaced = replaced }
ns.SkillUp = SkillUp

-- What the trip, auction and panel files fill in. ForeverGearbox.toc loads them after the files that
-- call these (each asserts so), and those call them without asking whether they are there; until
-- then they do nothing.
local function none() end
-- LevelingPanel.lua
SkillUp.OnRoute = none          -- the route or what it shows changed: redraw the panel (coalesced)
SkillUp.HidePanel = none
SkillUp.Attach = none           -- dock the panel to the profession window
SkillUp.Attached = function() return true end
-- LevelingTrip.lua
SkillUp.ListPrice = none        -- itemID -> the client's list price, when a merchant met sells it
SkillUp.NearestMerchant = none  -- itemID -> the nearest merchant met that sells it
SkillUp.NearestAuction = none   -- the nearest auction house
SkillUp.InMail = function() return 0 end -- (itemID, alts) -> how many wait in your own mail
SkillUp.LearnShop = none        -- MERCHANT_SHOW: note where this merchant stands
SkillUp.LearnTrainerSpot = none -- TRAINER_SHOW: note where this trainer stands
SkillUp.StopFollowing = none
SkillUp.TripListen = none       -- (module) registers the trip's events
-- LevelingAuction.lua
local function no() return false end
SkillUp.Check = { Answered = none, Running = no, Item = none, Listen = none, Stop = none }

-- What the files tell each other as they work; nil until set.
SkillUp.route = nil         -- { line, skill, most, target, result, saving, kept, planning }: LevelingJob
                            -- sets it, the panel, texts and trip read it
SkillUp.readFailed = nil    -- true: the last route job failed. LevelingJob sets it, the panel's empty text reads it
SkillUp.readDone = nil      -- true: a route job ran to its end. The same two
SkillUp.infoMissing = nil   -- { [itemID] = true } items whose sell price had not loaded: LevelingPrices adds
                            -- them, LevelingJob plans again as they come in
SkillUp.spellsMissing = nil -- true: a recipe's spell had not loaded. LevelingRecipes sets it, LevelingJob plans again
SkillUp.namesMissing = nil  -- true: a name showed as a placeholder. LevelingText sets it, LevelingJob redraws
SkillUp.sent = nil          -- { text, untilTime } after a shopping list went out: LevelingAuction sets it, the
                            -- panel's button shows it

function SkillUp.Fastest()
    return module.db.mode == "fastest"
end

-- Switches Cheapest / Fastest and plans again (the panel's switch).
function SkillUp.SetMode(mode)
    if mode ~= "cheapest" and mode ~= "fastest" then return end
    ns.SetOption(module, "mode", mode)
end

local function T() return C_TradeSkillUI end

-- One pass: each recipe's schematic and each item's price read once (a route reads them for every
-- recipe that uses an item). Outside a pass nothing is kept.
-- No pcall here: the route job runs a pass in a coroutine and yields inside it, and WoW's Lua 5.1
-- can't yield across a pcall ("attempt to yield across metamethod/C-call boundary"). An error ends
-- the pass at the caller: runSlice() calls SkillUp.EndPass when the job fails.
local memo
function SkillUp.Pass(fn, ...)
    if memo then return fn(...) end
    memo = { schematic = {}, info = {}, reagents = {}, output = {}, price = {}, seller = {} }
    fn(...)
    memo = nil
end
function SkillUp.EndPass() memo = nil end

-- fn(a), read once per pass under (kind, key); outside a pass, read every time.
function SkillUp.Memoized(kind, key, fn, a)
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
