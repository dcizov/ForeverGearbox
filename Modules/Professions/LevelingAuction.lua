-- Profession Leveling, the auction house (part of the ExtrasSkillUp module; Leveling.lua stores the
-- listings any search returns and prices the route from them, LevelingPanel.lua shows the buttons).
--   * Check (SkillUp.Check): searches the auction house for single items so the route can price the
--     exact amount it needs up the listings, not the last scan's cheapest price: Check.All(itemIDs)
--     for the panel's Check Prices button and, with `checkOnOpen`, for what the route still needs
--     when the auction house opens; Check.Item(itemID) for a click on a material, which jumps the
--     queue and then opens the item in Blizzard's Buy tab.
--   * Send to Auctionator (SkillUp.SendList): what the route buys at the auction house (and, with
--     `sendVendor`, at merchants) as Auctionator's shopping list "<Profession> to <target>".
--
-- Rules: one search out at a time; only when C_AuctionHouse.IsThrottledMessageSystemReady() (and
-- again on AUCTION_HOUSE_THROTTLED_SYSTEM_READY); none while Blizzard's window lists one item's
-- auctions, since each answer redraws those lists and the Sell tab takes its price from them; an answer
-- not in within WAIT seconds is given up. Searching is not a protected action.
-- Events (Check.Listen, from Leveling.lua's OnEnable): AUCTION_HOUSE_SHOW, AUCTION_HOUSE_CLOSED,
-- AUCTION_HOUSE_THROTTLED_SYSTEM_READY, COMMODITY_SEARCH_RESULTS_RECEIVED.
local _, ns = ...
local SkillUp = ns.SkillUp
if not SkillUp then
    return
end

local Kit = ns.Kit
local L = ns.L
local module = SkillUp.module

local WAIT = 10        -- seconds to wait for an answer before moving on
local RETRY = 1        -- seconds between looks while the throttle or Blizzard's lists hold us back
local FRESH = 15 * 60  -- auto-check skips items whose listings are younger than this

-- queue: item IDs waiting; current: the item whose search is out; done/total: progress of the run
-- the button shows; browse: item to open in the Buy tab once its check is answered.
local Check = { queue = {}, done = 0, total = 0 }
SkillUp.Check = Check
local current, browse, waitTimer, retryTimer

-- Pure logic -------------------------------------------------------------------------------------

local function houseOpen()
    local frame = _G.AuctionHouseFrame
    return frame ~= nil and frame:IsShown() and true or false
end
Check.HouseOpen = houseOpen

-- Whether Blizzard's window shows one item's auctions, which a search answer would redraw: the Buy views of one item, the Auctions tab's
-- item views, or a Sell tab with an item in its box. Unknown modes count as not showing.
local function listingsShown()
    local frame, modes = _G.AuctionHouseFrame, _G.AuctionHouseFrameDisplayMode
    if not (frame and modes and frame.GetDisplayMode) then return false end
    local mode = frame:GetDisplayMode()
    if mode == modes.ItemBuy or mode == modes.CommoditiesBuy then return true end
    if mode == modes.Auctions then
        local auctions, auctionModes = frame.AuctionsFrame, _G.AuctionsFrameDisplayMode
        local shown = auctions and auctionModes and auctions.GetDisplayMode and auctions:GetDisplayMode()
        return shown ~= nil and (shown == auctionModes.Item or shown == auctionModes.Commodity)
    end
    local sell = (mode == modes.ItemSell and frame.ItemSellFrame)
        or (mode == modes.CommoditiesSell and frame.CommoditiesSellFrame)
    return sell and sell.GetItem and sell:GetItem() ~= nil or false
end

-- The search Blizzard's Sell tab sends for one item, cheapest first: by item key for commodities
-- and non-gear (SendSearchQuery); for gear, SendSellSearchQuery, which covers every item level.
-- GetItemKeyInfo can be nil for an item the client hasn't cached; the plain search still works.
local function send(itemID)
    local ah, sortOrder = C_AuctionHouse, Enum.AuctionHouseSortOrder
    local key = ah.MakeItemKey(itemID)
    local info = ah.GetItemKeyInfo and ah.GetItemKeyInfo(key)
    if info and info.isCommodity then
        ah.SendSearchQuery(key, { { sortOrder = sortOrder.Price, reverseSort = false } }, false)
        return
    end
    local sorts = { { sortOrder = sortOrder.Buyout, reverseSort = false } }
    if info and info.isEquipment and ah.SendSellSearchQuery then
        ah.SendSellSearchQuery(key, sorts, false)
    else
        ah.SendSearchQuery(key, sorts, false)
    end
end

local function cancelTimers()
    if waitTimer then waitTimer:Cancel(); waitTimer = nil end
    if retryTimer then retryTimer:Cancel(); retryTimer = nil end
end

-- The route redraws to show progress and the new prices.
local function changed()
    if SkillUp.OnRoute then SkillUp.OnRoute() end
end

-- The queue --------------------------------------------------------------------------------------

local sendNext

-- The search that was out is answered (or timed out): count it, open the Buy tab if the player
-- clicked this item, and go on.
local function finish()
    local itemID = current
    current = nil
    cancelTimers()
    Check.done = Check.done + 1
    if browse == itemID and SkillUp.SearchAuction then
        browse = nil
        SkillUp.SearchAuction(itemID)
    end
    changed()
    sendNext()
end

-- Sends the next search, or waits for the answer out, the throttle, or Blizzard's item lists to
-- close (no event for that, hence the RETRY timer). An empty queue ends the run.
function sendNext()
    if retryTimer then retryTimer:Cancel(); retryTimer = nil end
    if current then return end
    local itemID = Check.queue[1]
    if not itemID then
        Check.done, Check.total = 0, 0
        changed()
        if SkillUp.CheckEnded then SkillUp.CheckEnded() end -- plan once with all the new prices
        return
    end
    if not houseOpen() then
        Check.Stop()
        return
    end
    if listingsShown() or not C_AuctionHouse.IsThrottledMessageSystemReady() then
        retryTimer = C_Timer.NewTimer(RETRY, sendNext)
        return
    end
    table.remove(Check.queue, 1)
    current = itemID
    waitTimer = C_Timer.NewTimer(WAIT, function()
        if current == itemID then finish() end
    end)
    send(itemID)
    changed()
end

-- Called by SkillUp.lua after it stored listings from a search answer (any search): when that
-- answers ours, the next one can go. COMMODITY_SEARCH_RESULTS_UPDATED may arrive before all
-- results are in; later updates overwrite the stored listings, so moving on early loses nothing.
function Check.Answered(itemID)
    if current and itemID == current then finish() end
end

-- Whether a run is going (button shows progress) and whether an item is waiting or out.
function Check.Running()
    return current ~= nil or #Check.queue > 0
end

function Check.Pending(itemID)
    if current == itemID then return true end
    for _, id in ipairs(Check.queue) do
        if id == itemID then return true end
    end
    return false
end

-- Queues searches for every item not already waiting. Returns how many were added.
function Check.All(itemIDs)
    local added = 0
    for _, id in ipairs(itemIDs) do
        if Kit.IsNumber(id) and not Check.Pending(id) then
            Check.queue[#Check.queue + 1] = id
            added = added + 1
        end
    end
    Check.total = Check.total + added
    if added > 0 then sendNext() end
    return added
end

-- A row click: this item first, then show it in the Buy tab once answered. While its search is
-- already out, only the Buy tab part is added.
function Check.Item(itemID)
    if not houseOpen() then return end
    browse = itemID
    if current == itemID then return end
    for i, id in ipairs(Check.queue) do
        if id == itemID then table.remove(Check.queue, i); Check.total = Check.total - 1; break end
    end
    table.insert(Check.queue, 1, itemID)
    Check.total = Check.total + 1
    sendNext()
end

-- Drops everything waiting; an answer still coming is ignored (current is cleared).
function Check.Stop()
    wipe(Check.queue)
    current, browse = nil, nil
    cancelTimers()
    Check.done, Check.total = 0, 0
    changed()
    if SkillUp.CheckEnded then SkillUp.CheckEnded() end
end

-- Events -----------------------------------------------------------------------------------------

-- COMMODITY_SEARCH_RESULTS_RECEIVED carries no item: it means the client has the results for the
-- last commodity search. When those are ours, store them (an empty result included, which fires
-- no UPDATED with listings) and move on.
local function onReceived()
    if not current then return end
    local ah = C_AuctionHouse
    if ah.HasSearchResults and ah.HasSearchResults(ah.MakeItemKey(current)) then
        SkillUp.OnCommodityResults(nil, current)
    end
end

-- Auto-check when the house opens: the last route's missing reagents (module.db.routeNeed, saved
-- by the route on each refresh, so it works without the profession window open) still short now
-- and whose listings are older than FRESH.
local function onShow()
    changed()
    if not module.db.checkOnOpen then return end
    local list = {}
    for id in pairs(SkillUp.RouteWanted() or {}) do
        local rows = module.db.listings[id]
        if not (type(rows) == "table" and Kit.IsNumber(rows.seenAt) and time() - rows.seenAt < FRESH) then
            list[#list + 1] = id
        end
    end
    Check.All(list)
end

function Check.Listen(mod)
    mod:On("AUCTION_HOUSE_SHOW", onShow)
    mod:On("AUCTION_HOUSE_CLOSED", Check.Stop)
    mod:On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
        if Check.Running() then sendNext() end
    end)
    mod:On("COMMODITY_SEARCH_RESULTS_RECEIVED", onReceived)
end

-- Opens an item in Blizzard's Buy tab through the house window's own search (SetSearchText and the
-- search bar's StartSearch, as a Shift click on a link does): Buy mode when SetSearchText refuses in
-- the current one, the category filter cleared. Nothing while the house is closed or the item's name
-- isn't loaded yet.
function SkillUp.SearchAuction(itemID)
    Kit.SearchAuctionHouse(itemID)
end

-- Send to Auctionator ------------------------------------------------------------------------------

local SENT_SHOWN = 3 -- seconds the button says how many went

---What Send would hand Auctionator: { items = { { name, count } }, merchant = how many left out as a
---merchant's, unnamed = not loaded yet, name = the list's name }.
function SkillUp.ListToSend(route)
    local items, merchant, unnamed = {}, 0, 0
    for _, row in ipairs(route and route.result and route.result.shopping or {}) do
        if not row.craft and (row.missing or 0) > 0 then
            if row.source == "merchant" and not module.db.sendVendor then
                merchant = merchant + 1
            else
                local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(row.itemID)
                if Kit.IsText(name, true) then items[#items + 1] = { name, row.missing } else unnamed = unnamed + 1 end
            end
        end
    end
    local profession = route and SkillUp.ProfessionName(route.line) or "?"
    return { items = items, merchant = merchant, unnamed = unnamed,
        name = L.SKILLUP_LIST_NAME:format(profession, route and route.target or 0) }
end

function SkillUp.SendList(route)
    local list = SkillUp.ListToSend(route)
    local sent = ns.Auctionator.SendList(list.name, list.items)
    if not sent then return nil end
    ns.Say(module, L.SKILLUP_SENT_SAY:format(sent, list.name))
    SkillUp.sent = { text = L.SKILLUP_SENT:format(sent), untilTime = GetTime() + SENT_SHOWN }
    changed()
    C_Timer.After(SENT_SHOWN + 0.1, changed)
    return sent
end
