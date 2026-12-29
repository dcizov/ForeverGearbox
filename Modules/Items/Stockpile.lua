-- Stockpile (module ExtrasStockpile): per-character restock lists, bought from vendors when short.
-- Replaces the standalone Stockpile addon (StockpileDB is imported once, then cleared).
--
-- Paired files: this file is the data model and purchasing logic and exposes ns.Stockpile.
-- StockpileWindow.lua is the UI (window, merchant tab, slash command, compartment, module actions)
-- and depends on this file; this file never calls into the window. The window follows changes
-- through Stockpile.Watch. Stockpile.xml holds the list's row template.
--
-- Storage: module.db.lists is account-wide so lists can be copied between characters:
--   lists = { [player GUID] = { name, class, items = { [itemID] = target } } }
-- module.db.window holds the window's free (undocked) position.
-- Settings: autoBuy, wholeBundles, includeBank, spendLimit, defaultTarget, openWithMerchant,
-- tooltip, merchant, chat.
--
-- Buying: Plan/BuyNow work on the list's shortfalls, or on any itemID -> count given (Ammo Count
-- passes the ammo that fills the quiver). BuyMerchantItem(index, quantity) takes a count of single
-- items, also for bundles (arrows sold 200 per purchase can be bought 50 at a time), so exactly the shortfall is bought; Round Up to Bundles (off by default)
-- buys whole bundles instead. A lot is at most GetMerchantItemMaxStack. The lot is taken off what is
-- left to buy when it is sent, and the next waits until the whole lot is in the bags, so items that
-- arrive in pieces are never bought twice; a lot that stays short ends that item.
--
-- Error convention: calls that can fail return `ok, reason`, where reason is a key in ns.L.
-- Nothing here prints on failure; the caller decides (Stockpile.SayReason shows a reason).
--
-- Events: MERCHANT_SHOW, MERCHANT_CLOSED, MERCHANT_UPDATE, BAG_UPDATE_DELAYED; item tooltips via
-- module:OnItemInfo; vendor check marks via Kit.NewItemMarks.
local _, ns = ...
local L = ns.L

local module = ns.Register("ExtrasStockpile", L.STOCKPILE_DESC, {
    enabled = true,
    autoBuy = true,
    wholeBundles = false,
    includeBank = false,
    spendLimit = 0, -- gold per vendor visit; 0 is no limit
    defaultTarget = 20,
    openWithMerchant = true,
    tooltip = true,
    merchant = true, -- vendor check marks on listed items
    chat = true,
    lists = {},
    window = {},
})

local Kit = ns.Kit
local Stockpile = { module = module }
ns.Stockpile = Stockpile

-- Shows a failure reason key from one of the calls below as the game's red error text (ns.Refuse).
-- Nil is ignored, so callers can pass the second return value straight through.
function Stockpile.SayReason(reason)
    if reason == "MODULE_OFF" then ns.RefuseOff(module) elseif reason then ns.Refuse(L[reason]) end
end

module.title = L.STOCKPILE_TITLE
module.category = "items"
local chatOption = Kit.Options.Chat(L.STOCKPILE_CHAT_DESC)
chatOption.section = L.STOCKPILE_SECTION_DISPLAY
local BUYING, DISPLAY = L.STOCKPILE_SECTION_BUYING, L.STOCKPILE_SECTION_DISPLAY
module.options = {
    { key = "autoBuy", name = L.STOCKPILE_AUTOBUY, description = L.STOCKPILE_AUTOBUY_DESC, section = BUYING },
    { key = "wholeBundles", name = L.STOCKPILE_WHOLE_BUNDLES, description = L.STOCKPILE_WHOLE_BUNDLES_DESC,
        section = BUYING },
    { key = "includeBank", name = L.STOCKPILE_INCLUDE_BANK, description = L.STOCKPILE_INCLUDE_BANK_DESC,
        section = BUYING },
    { key = "spendLimit", name = L.STOCKPILE_SPEND_LIMIT, description = L.STOCKPILE_SPEND_LIMIT_DESC,
        section = BUYING, min = 0, max = 500, step = 5, format = "%dg", zero = L.STOCKPILE_NO_LIMIT },
    { key = "defaultTarget", name = L.STOCKPILE_DEFAULT_TARGET, description = L.STOCKPILE_DEFAULT_TARGET_DESC,
        section = BUYING, min = 1, max = 1000, step = 1, format = "%d" },
    { key = "openWithMerchant", name = L.STOCKPILE_OPEN_WITH_MERCHANT,
        description = L.STOCKPILE_OPEN_WITH_MERCHANT_DESC, section = DISPLAY },
    { key = "tooltip", name = L.STOCKPILE_TOOLTIP, description = L.STOCKPILE_TOOLTIP_DESC, section = DISPLAY },
    { key = "merchant", name = L.STOCKPILE_MARKS, description = L.STOCKPILE_MARKS_DESC, section = DISPLAY },
    chatOption,
}

-- Change notifications -------------------------------------------------------------------------
-- Stockpile.Watch(fn) registers fn(change), called with one of CHANGE's values. notify() rejects
-- unknown names so a typo errors at the call site. Each listener runs under Kit.Call; an error is sent
-- to the error handler and the remaining listeners still run.

local CHANGE = {
    STATE = "STATE",                     -- list edited, option changed, or buying started/ended
    COUNTS = "COUNTS",                   -- bag contents or vendor stock changed
    MERCHANT_SHOW = "MERCHANT_SHOW",     -- vendor opened while the module is enabled
    MERCHANT_CLOSED = "MERCHANT_CLOSED",
    AUCTION = "AUCTION",                 -- the auction house opened or closed
    DISABLED = "DISABLED",
}
Stockpile.CHANGE = CHANGE

local watchers = {}

function Stockpile.Watch(fn)
    watchers[#watchers + 1] = fn
end

local function notify(change)
    if CHANGE[change] ~= change then
        error(("unknown Stockpile change %q"):format(tostring(change)), 2)
    end
    for _, fn in ipairs(watchers) do Kit.Call(fn, change) end
end

-- Items ------------------------------------------------------------------------------------------

-- Resolves user input to an item ID: a number, an item link, or a name. Name lookup via
-- GetItemInfoInstant only works for items already in the client cache.
local function itemIDFrom(input)
    if type(input) == "number" then return input end
    if type(input) ~= "string" then return nil end
    input = strtrim(input)
    return tonumber(input) or tonumber(input:match("item:(%d+)")) or (C_Item.GetItemInfoInstant(input))
end

-- Returns name, link, quality, icon. Name/link/quality are nil until the item is cached; the icon
-- comes from GetItemInfoInstant (always available) with the question-mark icon as last resort.
function Stockpile.ItemInfo(itemID)
    local name, link, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
    if not icon then
        icon = select(5, C_Item.GetItemInfoInstant(itemID))
    end
    return name, link, quality, icon or 134400
end

function Stockpile.ItemName(itemID)
    return Stockpile.ItemInfo(itemID) or L.STOCKPILE_ITEM_N:format(itemID)
end

-- Owned count, including the bank when includeBank is set. Any API error or non-number counts as 0.
function Stockpile.Count(itemID)
    local ok, n = pcall(C_Item.GetItemCount, itemID, module.db.includeBank)
    return ok and type(n) == "number" and n or 0
end

-- Copper as the game shows money, with its coin icons.
function Stockpile.FormatMoney(copper)
    return GetMoneyString(copper, true)
end

-- The character's list -------------------------------------------------------------------------

local charKey -- player GUID; set in prepareList on enable
-- Returned by Items() while not Ready: reads as empty, and any write errors at the caller so a
-- missing Ready() check is caught instead of silently writing to a throwaway table.
local NONE = setmetatable({}, { __newindex = function() error("Stockpile's list isn't ready", 2) end })

function Stockpile.Ready()
    return module.enabled and charKey ~= nil
end

-- itemID -> target for this character (live table; mutations are saved), or NONE while not Ready.
function Stockpile.Items()
    if not Stockpile.Ready() then return NONE end
    return module.db.lists[charKey].items
end

local marks -- vendor check marks; assigned further down once targetFor exists

-- Call after any list or option change: refreshes vendor marks and notifies the window.

local function stateChanged()
    if marks then marks:Refresh() end
    notify(CHANGE.STATE)
end

function Stockpile.AddItem(input, target)
    if not Stockpile.Ready() then return false, "MODULE_OFF" end
    local itemID = itemIDFrom(input)
    if not itemID then return false, "STOCKPILE_NOT_FOUND" end
    local items = Stockpile.Items()
    if items[itemID] then return false, "STOCKPILE_ALREADY" end
    items[itemID] = target or module.db.defaultTarget
    stateChanged()
    -- The name may not be cached yet; redraw once the item data loads so the row isn't "Item #id".
    local item = Item:CreateFromItemID(itemID)
    if not item:IsItemEmpty() then item:ContinueOnItemLoad(stateChanged) end
    return true
end

function Stockpile.RemoveItem(itemID)
    if not Stockpile.Ready() then return false, "MODULE_OFF" end
    Stockpile.Items()[itemID] = nil
    stateChanged()
    return true
end

function Stockpile.SetTarget(itemID, target)
    if not Stockpile.Ready() then return false, "MODULE_OFF" end
    local items = Stockpile.Items()
    if not items[itemID] then return false, "STOCKPILE_NOT_ON_LIST" end
    items[itemID] = ns.ClampInt(tonumber(target) or 0, 0, 99999)
    stateChanged()
    return true
end

-- Other characters' non-empty lists, sorted by name, for the Copy From menu.
function Stockpile.OtherLists()
    local others = {}
    for key, list in pairs(module.db.lists) do
        if key ~= charKey and type(list.items) == "table" and next(list.items) then
            others[#others + 1] = { key = key, list = list }
        end
    end
    table.sort(others, function(a, b) return (a.list.name or "") < (b.list.name or "") end)
    return others
end

-- Merges another character's list into this one; existing entries keep their target. Returns
-- ok, reason, and on success a third value { added = count, name, class = the source character's }.
function Stockpile.CopyFrom(key)
    if not Stockpile.Ready() then return false, "MODULE_OFF" end
    local source = module.db.lists[key]
    if type(source) ~= "table" or type(source.items) ~= "table" then return false, "STOCKPILE_NO_OTHER_LISTS" end
    local items, added = Stockpile.Items(), 0
    for itemID, target in pairs(source.items) do
        if not items[itemID] then
            items[itemID], added = target, added + 1
        end
    end
    stateChanged()
    return true, nil, { added = added, name = source.name or "?", class = source.class }
end

-- Class reagents -----------------------------------------------------------------------------------
-- What each class's spells use up and merchants sell (Forever's client tables, build 1.60.1). An entry
-- is `keep`, how many to carry, and { item, the spells that use it } from the highest rank down: only
-- the first with a spell the player knows counts, since a higher rank uses another item.
local REAGENTS = {
    PALADIN = {
        { keep = 100, { 21177, 25782, 25894, 25898, 25916, 25918 } }, -- Symbol of Kings: Greater Blessings
        { keep = 1, { 17033, 19752 } }, -- Symbol of Divinity: Divine Intervention
    },
    ROGUE = {
        { keep = 20, { 5140, 1856, 1857 } }, -- Flash Powder: Vanish
        { keep = 10, { 5530, 2094 } }, -- Blinding Powder: Blind
    },
    PRIEST = {
        -- Sacred Candle: Prayer of Fortitude (rank 2), Spirit and Shadow Protection
        { keep = 20, { 17029, 21564, 27681, 27683 } },
        -- Holy Candle: Prayer of Fortitude (rank 1), until rank 2
        { keep = 20, { false, 21564 }, { 17028, 21562 } },
        { keep = 5, { 17056, 1706 } }, -- Light Feather: Levitate
    },
    SHAMAN = {
        { keep = 5, { 17030, 20608 } }, -- Ankh: Reincarnation
        { keep = 5, { 17057, 131 } }, -- Shiny Fish Scales: Water Breathing
        { keep = 5, { 17058, 546 } }, -- Fish Oil: Water Walking
    },
    MAGE = {
        -- Rune of Teleportation, Rune of Portals: both sides' cities and Dalaran
        { keep = 5, { 17031, 3561, 3562, 3565, 3567, 3563, 3566, 1297659 } },
        { keep = 5, { 17032, 10059, 11416, 11419, 11417, 11418, 11420 } },
        { keep = 20, { 17020, 23028 } }, -- Arcane Powder: Arcane Brilliance
        { keep = 5, { 17056, 130 } }, -- Light Feather: Slow Fall
    },
    WARLOCK = {
        { keep = 1, { 5565, 1122 } }, -- Infernal Stone: Inferno
        { keep = 1, { 16583, 18540 } }, -- Demonic Figurine: Ritual of Doom
    },
    DRUID = {
        -- Ironwood, Hornbeam, Ashwood, Stranglethorn, Maple Seed: Rebirth
        { keep = 5, { 17038, 20748 }, { 17037, 20747 }, { 17036, 20742 }, { 17035, 20739 }, { 17034, 20484 } },
        { keep = 20, { 17026, 21850 }, { 17021, 21849 } }, -- Wild Thornroot, Wild Berries: Gift of the Wild
    },
}

local function knowsAny(use)
    for i = 2, #use do
        if C_SpellBook.IsSpellKnown(use[i]) then return true end
    end
    return false
end

-- The reagents of the spells the player knows that aren't on the list yet: { { itemID, keep }, ... }.
-- Empty for a class whose spells use none (Warrior, Hunter).
function Stockpile.ClassReagents()
    local missing, items = {}, Stockpile.Items()
    for _, entry in ipairs(REAGENTS[select(2, UnitClass("player"))] or {}) do
        for _, use in ipairs(entry) do
            if knowsAny(use) then
                if use[1] and not items[use[1]] then missing[#missing + 1] = { itemID = use[1], keep = entry.keep } end
                break
            end
        end
    end
    return missing
end

-- Whether the class has reagents at all.
function Stockpile.HasClassReagents()
    return REAGENTS[select(2, UnitClass("player"))] ~= nil
end

-- Puts them on the list. Returns ok, reason, and on success how many were added.
function Stockpile.AddClassReagents()
    if not Stockpile.Ready() then return false, "MODULE_OFF" end
    local missing = Stockpile.ClassReagents()
    if #missing == 0 then return false, "STOCKPILE_REAGENTS_NONE" end
    for _, reagent in ipairs(missing) do Stockpile.AddItem(reagent.itemID, reagent.keep) end
    return true, nil, #missing
end

-- Import from the standalone Stockpile addon (via ns.ImportOnce). OLD_KEYS maps our setting name to
-- its name; values are copied only when the types match. Existing entries are never overwritten.
-- StockpileDB is set to nil afterwards so the old data is not imported twice.
local OLD_KEYS = { autoBuy = "autoBuy", wholeBundles = "wholeBundles", includeBank = "includeBank",
    spendLimit = "spendLimit", defaultTarget = "defaultTarget", openWithMerchant = "openWithMerchant",
    chat = "summary" }

local function importOldLists()
    local old = StockpileDB
    if type(old) ~= "table" then return false end
    local lists = module.db.lists
    for key, char in pairs(type(old.chars) == "table" and old.chars or {}) do
        if type(char) == "table" and type(char.items) == "table" then
            local list = lists[key] or { name = char.name, class = char.class, items = {} }
            for itemID, target in pairs(char.items) do
                -- Saved-variable keys may be strings; invalid IDs or targets are dropped.
                local id, amount = ns.ClampInt(tonumber(itemID), 1, 2 ^ 31), ns.ClampInt(target, 0, 99999)
                if id and amount and list.items[id] == nil then list.items[id] = amount end
            end
            lists[key] = list
        end
    end
    local settings = type(old.settings) == "table" and old.settings or {}
    for new, key in pairs(OLD_KEYS) do
        local value = settings[key]
        if value ~= nil and type(value) == type(module.db[new]) then
            module.db[new] = value
        end
    end
    StockpileDB = nil
    ns.Say(module, L.STOCKPILE_IMPORTED)
end

-- Ensures this character's list exists and refreshes its display name ("Name Surname", " - Realm" where there is one) and class.
local function prepareList()
    charKey = UnitGUID("player")
    local lists = module.db.lists
    local list = lists[charKey] or { items = {} }
    local realm = GetRealmName() or ""
    list.name = (Kit.FullName("player") or "?") .. (realm ~= "" and (" - " .. realm) or "")
    list.class = select(2, UnitClass("player"))
    list.items = type(list.items) == "table" and list.items or {}
    lists[charKey] = list
end

-- Buying -----------------------------------------------------------------------------------------

local WAIT = 3    -- seconds to wait for a lot to appear in the bags before giving up on that item
local POLL = 0.1  -- bag-count polling interval while waiting
local GAP = 0.15  -- pause between lots

local visit = 0 -- counts vendor visits: a purchase loop belongs to the one it started in
local visitSpent = 0 -- copper spent at this vendor visit; spendLimit is per visit, reset on MERCHANT_SHOW
local buyTimer = Kit.Timer(module)   -- purchase loop timer; Kit timers stop when the module disables
local showTimer = Kit.Timer(module)  -- delay after MERCHANT_SHOW so the vendor's item list is populated
local buying = false

function Stockpile.MerchantOpen()
    return MerchantFrame:IsShown()
end

-- Item ID of a vendor slot. Falls back to parsing the link where GetMerchantItemID returns nil.
function Stockpile.MerchantItemID(index)
    local id = GetMerchantItemID(index)
    if id then return id end
    local link = GetMerchantItemLink(index)
    return link and tonumber(link:match("item:(%d+)"))
end

-- Returns price per bundle, bundle size, bundles in stock (-1 = unlimited), and whether it has an
-- extended (token/item) cost; returns nothing when the slot can't be purchased.
local function merchantInfo(index)
    local info = C_MerchantFrame.GetItemInfo(index)
    if info and info.isPurchasable ~= false then
        return info.price or 0, math.max(info.stackCount or 1, 1), info.numAvailable or -1, info.hasExtendedCost
    end
end

-- Largest quantity one BuyMerchantItem call may request (at least one).
local function lotSize(index, bundle)
    local most = GetMerchantItemMaxStack(index) or bundle
    return math.max(most, 1)
end

-- Copper for `count` items sold `bundle` at a time for `price`.
local function costOf(count, price, bundle)
    return math.ceil(count * price / bundle)
end

-- This character's list as itemID -> how many short of its target.
local function listWanted()
    local wanted = {}
    for itemID, target in pairs(Stockpile.Items()) do
        local need = target - Stockpile.Count(itemID)
        if need > 0 then wanted[itemID] = need end
    end
    return wanted
end

-- Plans purchases at the open vendor. Returns jobs, totalCost; nil, reason when not Ready or no
-- vendor is open; an empty job list when nothing is short or sold here.
-- `wanted` (itemID -> count to buy) defaults to the list's shortfalls; Ammo Count passes its own.
-- Exactly the shortfall is planned; wholeBundles rounds it up to whole bundles (may overshoot the
-- target), unless `exact` (Ammo Count filling a quiver). Extended-cost items are never bought. Each item is planned from
-- the first vendor slot that sells it.
function Stockpile.Plan(wanted, exact)
    if not Stockpile.Ready() then return nil, "MODULE_OFF" end
    if not Stockpile.MerchantOpen() then return nil, "STOCKPILE_OPEN_VENDOR_FIRST" end
    local jobs, total = {}, 0
    local whole = module.db.wholeBundles and not exact
    -- A copy: items are crossed off as a vendor slot is found for them.
    local left = {}
    for itemID, need in pairs(wanted or listWanted()) do
        if need > 0 then left[itemID] = need end
    end
    wanted = left
    if not next(wanted) then return jobs, total end
    for index = 1, GetMerchantNumItems() do
        local itemID = Stockpile.MerchantItemID(index)
        local need = itemID and wanted[itemID]
        local price, bundle, available, extended
        if need then
            price, bundle, available, extended = merchantInfo(index)
        end
        if price and not extended then
            local amount = whole and math.ceil(need / bundle) * bundle or need
            if available >= 0 then amount = math.min(amount, available * bundle) end
            if amount > 0 then
                jobs[#jobs + 1] = { itemID = itemID, index = index, bundle = bundle, price = price,
                    amount = amount, lot = lotSize(index, bundle), whole = whole }
                total = total + costOf(amount, price, bundle)
                wanted[itemID] = nil
            end
        end
    end
    return jobs, total
end

-- Shopping list ----------------------------------------------------------------------------------
-- What the list is short of, for buying at the auction house: { { itemID, need }, ... } by name.
-- With Auctionator it goes over as its shopping list (STOCKPILE_LIST_NAME, one exact search per
-- item for the amount missing). Without it, at the auction house, each Shopping List click opens the
-- next item in Blizzard's own Buy tab (Kit.SearchAuctionHouse), so it works with no other addon.

function Stockpile.ShoppingList()
    local items = {}
    local names = {} -- each name looked up once, not on every comparison
    for itemID, need in pairs(listWanted()) do
        items[#items + 1] = { itemID = itemID, need = need }
        names[itemID] = Stockpile.ItemInfo(itemID) or ""
    end
    -- Same names (not loaded yet) by item ID, so the order is the same from one call to the next
    -- and Shop's next search doesn't skip or repeat one.
    table.sort(items, function(a, b)
        local x, y = names[a.itemID], names[b.itemID]
        if x ~= y then return x < y end
        return a.itemID < b.itemID
    end)
    return items
end

-- Whether Shopping List can do anything here: Auctionator takes lists, or the auction house is open.
function Stockpile.CanShop()
    return ns.Auctionator.CanSendList() or Kit.AuctionHouseOpen()
end

local nextSearch = 0 -- the last item searched without Auctionator, so each click moves on

-- Sends the list to Auctionator, or searches its next item at the auction house. Returns ok, and a
-- reason key when nothing happened.
function Stockpile.Shop()
    if not Stockpile.Ready() then return false, "MODULE_OFF" end
    local items = Stockpile.ShoppingList()
    if #items == 0 then return false, "STOCKPILE_NOTHING_MISSING" end
    if ns.Auctionator.CanSendList() then
        local named = {}
        for _, item in ipairs(items) do
            local name = Stockpile.ItemInfo(item.itemID)
            if name then named[#named + 1] = { name, item.need } end
        end
        local sent = ns.Auctionator.SendList(L.STOCKPILE_LIST_NAME, named)
        if not sent then return false, "SHOPPING_LIST_FAILED" end
        ns.Say(module, L.STOCKPILE_LIST_SENT:format(sent, L.STOCKPILE_LIST_NAME))
        return true
    end
    if not Kit.AuctionHouseOpen() then return false, "STOCKPILE_OPEN_AUCTION_FIRST" end
    nextSearch = nextSearch % #items + 1
    local item = items[nextSearch]
    if not Kit.SearchAuctionHouse(item.itemID) then return false, "STOCKPILE_LIST_FAILED" end
    ns.Say(module, L.STOCKPILE_LIST_SEARCH:format(nextSearch, #items, item.need, Kit.ItemText(item.itemID)))
    return true
end

function Stockpile.IsBuying()
    return buying
end

-- Runs the purchase loop asynchronously over Plan(wanted)'s jobs (the list's shortfalls when
-- `wanted` is nil) and prints a summary when done. Returns whether it started, plus a reason key
-- when it didn't. The spend limit counts every purchase of the visit, the list and Ammo Count alike. The loop is a chain of timers:
-- step() sends one lot, arrived() polls the bag count until it rises or WAIT passes. Closing the
-- vendor ends the loop once the lot already paid for is in the bags (or WAIT passes).
function Stockpile.BuyNow(wanted, exact)
    if buying then return false, "STOCKPILE_BUSY" end
    local jobs, reason = Stockpile.Plan(wanted, exact)
    if not jobs then return false, reason end
    if #jobs == 0 then return false, "STOCKPILE_NOTHING_MISSING" end

    local limit = module.db.spendLimit * 10000
    local spent, bought, skipped = 0, {}, {}
    local limitNoted = false
    local thisVisit = visit
    local function left() return visit ~= thisVisit or not Stockpile.MerchantOpen() end
    local j, job, waitStart, before = 1, nil, nil, nil
    buying = true
    stateChanged()

    -- Advances to the next job, recording what the current one bought and an optional skip note.
    local function nextJob(note)
        if job and job.done then bought[#bought + 1] = { itemID = job.itemID, count = job.done } end
        if note then skipped[#skipped + 1] = note end
        j, job = j + 1, nil
    end

    local function finish()
        if job then nextJob() end -- record a partially completed job
        buying = false
        stateChanged()
        local parts = {}
        for _, b in ipairs(bought) do
            parts[#parts + 1] = L.STOCKPILE_BOUGHT_ITEM:format(b.count, Kit.ItemText(b.itemID))
        end
        if #parts > 0 then
            module:Print(L.STOCKPILE_BOUGHT:format(table.concat(parts, ", "), Stockpile.FormatMoney(spent)))
        end
        for _, note in ipairs(skipped) do module:Print(note) end
    end

    local step, arrived

    -- Wraps loop callbacks: an error ends the run (so `buying` can't stay stuck), prints what was
    -- bought, and forwards the error to the error handler.
    local function guarded(fn)
        return function()
            local ok, err = pcall(fn)
            if not ok then
                if buying then finish() end
                Kit.Report(err)
            end
        end
    end

    -- Charges and records `count` items of the current lot.
    local function charge(count)
        if count <= 0 then return end
        job.done = (job.done or 0) + count
        local cost = math.min(job.pendingCost, costOf(count, job.price, job.bundle))
        spent = spent + cost
        if visit == thisVisit then visitSpent = visitSpent + cost end
    end

    -- Poll after a purchase. Waits until the whole lot is in the bags (a big lot can land in pieces
    -- over several polls), then moves on. After WAIT, whatever arrived is charged and the item ends
    -- there: bags full or the vendor refused, and buying again could double what is still on its way.
    arrived = function()
        local got = Stockpile.Count(job.itemID) - before
        if got >= job.pending then
            charge(job.pending)
            if left() then return finish() end
            if job.amount <= 0 then nextJob() end
            buyTimer:Start(GAP, guarded(step))
        elseif GetTime() - waitStart > WAIT then
            charge(got)
            if left() then return finish() end
            nextJob(L.STOCKPILE_BAGS_FULL:format(Kit.ItemText(job.itemID)))
            buyTimer:Start(GAP, guarded(step))
        else
            buyTimer:Start(POLL, guarded(arrived))
        end
    end

    step = function()
        if left() then return finish() end
        job = job or jobs[j]
        if not job then return finish() end
        -- Vendor slots can shift (limited stock sold out, list refresh); skip a job whose slot no
        -- longer holds its item rather than buying the wrong thing.
        if Stockpile.MerchantItemID(job.index) ~= job.itemID then
            nextJob()
            return step()
        end
        -- Items in this lot: capped by the remaining need, the per-purchase max, gold on hand and the
        -- remaining spend limit. Free items (price 0) skip the money checks.
        local count = math.min(job.amount, job.lot)
        if job.price > 0 then
            local each = job.price / job.bundle
            local byGold = math.floor(GetMoney() / each)
            local byLimit = limit > 0 and math.floor((limit - visitSpent) / each) or math.huge
            if job.whole then -- a cap ends on a whole bundle too
                if byGold < job.amount then byGold = math.floor(byGold / job.bundle) * job.bundle end
                if byLimit < job.amount then byLimit = math.floor(byLimit / job.bundle) * job.bundle end
            end
            if byLimit < 1 then
                -- Skip rather than stop: a cheaper item later may still fit. Note it only once.
                nextJob(not limitNoted and L.STOCKPILE_LIMIT_REACHED:format(Kit.ItemText(job.itemID),
                    Stockpile.FormatMoney(limit)) or nil)
                limitNoted = true
                return step()
            elseif byGold < 1 then
                nextJob(L.STOCKPILE_NO_GOLD:format(Kit.ItemText(job.itemID)))
                return step()
            end
            count = math.min(count, byGold, byLimit)
        end
        if count <= 0 then
            nextJob()
            return step()
        end
        before, waitStart = Stockpile.Count(job.itemID), GetTime()
        job.pending, job.pendingCost = count, costOf(count, job.price, job.bundle)
        job.amount = job.amount - count
        BuyMerchantItem(job.index, count)
        buyTimer:Start(POLL, guarded(arrived))
    end

    guarded(step)()
    return true
end

-- Tooltip line and vendor check marks ------------------------------------------------------------

local function targetFor(itemID)
    return itemID and Stockpile.Items()[itemID] or nil
end

-- Check mark on vendor item buttons for listed items, while the "merchant" option is on.
-- OnOptionChanged refreshes, so turning it off clears the marks at once.
marks = Kit.NewItemMarks(module, function(link)
    return module.db.merchant and targetFor(tonumber(link:match("item:(%d+)"))) ~= nil
end, "Interface\\RaidFrame\\ReadyCheck-Ready")

-- "Stockpile: have/target" on listed items' tooltips, green when stocked, orange when short.
local function addTooltipLine(tooltip, data)
    if not module.db.tooltip then return end
    local itemID = Kit.ItemTooltip.ItemID(data)
    local target = targetFor(itemID)
    if target then
        local have = Stockpile.Count(itemID)
        Kit.ItemTooltip.AddInfo(tooltip, L.STOCKPILE_TOOLTIP_LABEL, L.STOCKPILE_TOOLTIP_COUNT:format(have, target),
            have >= target and Kit.Colors.green or Kit.Colors.orange)
    end
end

-- Lifecycle --------------------------------------------------------------------------------------

-- Says nothing when there is nothing to buy: an idle vendor visit shouldn't print anything. While a
-- purchase of the visit before (or Ammo Count's) is still arriving, it waits for that.
local function autoBuy()
    if not module.db.autoBuy then return end
    local _, reason = Stockpile.BuyNow()
    if reason == "STOCKPILE_BUSY" then showTimer:Start(1, autoBuy) end
end

module.OnEnable = function(self)
    ns.ImportOnce("Stockpile", importOldLists)
    prepareList()
    self:On("MERCHANT_SHOW", function()
        visit, visitSpent = visit + 1, 0
        notify(CHANGE.MERCHANT_SHOW)
        -- 0.4 s gives the vendor list time to populate before planning.
        showTimer:Start(0.4, function()
            autoBuy()
            stateChanged()
        end)
    end)
    self:On("MERCHANT_CLOSED", function() notify(CHANGE.MERCHANT_CLOSED) end)
    -- MERCHANT_UPDATE fires for every purchase; skip it while buying to avoid redraw churn (the
    -- STATE change at the end refreshes the window anyway).
    self:On("MERCHANT_UPDATE", function()
        if not buying then notify(CHANGE.COUNTS) end
    end)
    self:On("BAG_UPDATE_DELAYED", function() notify(CHANGE.COUNTS) end)
    self:On("AUCTION_HOUSE_SHOW", function() nextSearch = 0; notify(CHANGE.AUCTION) end)
    self:On("AUCTION_HOUSE_CLOSED", function() notify(CHANGE.AUCTION) end)
    self:OnItemInfo(addTooltipLine)
    marks:Enable()
    stateChanged()
end

module.OnDisable = function()
    buying = false -- buyTimer was stopped by the module disabling; just clear the flag
    notify(CHANGE.DISABLED)
end

module.OnOptionChanged = function()
    stateChanged()
end
