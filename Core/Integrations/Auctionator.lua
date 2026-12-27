-- ns.Auctionator: Auctionator's public API (Auctionator.API.v1), for any module. It only reads, except
-- SendList, which writes a shopping list into Auctionator when the player asks for it. Without
-- Auctionator every function answers nil or false. Auctionator is where Gearbox takes auction prices
-- from.
--
--   Auctionator.Loaded()            whether its API is there
--   Auctionator.Price(itemID)       the lowest buyout for one it last saw, and when (time()), or nil
--   Auctionator.VendorPrice(itemID) what a merchant asked for one when Auctionator last saw it, or nil
--   Auctionator.CanSendList()       whether it takes shopping lists
--   Auctionator.SendList(name, items)  makes (or replaces) shopping list `name` from
--                                   { { name, quantity }, ... }, each an exact search for that many;
--                                   how many went, or nil
--   Auctionator.OnPrices(fn)        fn() after each of its scans (its RegisterForDBUpdate, which has
--                                   no way to unregister: fn checks whether it is still wanted).
--                                   Safe to call again: fn is added once, and registering is retried
--                                   until Auctionator takes it
--
-- Globals read: Auctionator.
local _, ns = ...

local Auctionator = {}
ns.Auctionator = Auctionator

local CALLER = "ForeverGearbox" -- the caller ID its API asks for
local DAY = 86400

local function api()
    local a = rawget(_G, "Auctionator")
    local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
    return type(v1) == "table" and v1 or nil
end

function Auctionator.Loaded()
    local v1 = api()
    return v1 ~= nil and v1.GetAuctionPriceByItemID ~= nil
end

function Auctionator.Price(itemID)
    local v1 = api()
    if not (v1 and v1.GetAuctionPriceByItemID and type(itemID) == "number") then return nil end
    local ok, price = pcall(v1.GetAuctionPriceByItemID, CALLER, itemID)
    if not ok or type(price) ~= "number" or price <= 0 then return nil end
    local seenAt
    if v1.GetAuctionAgeByItemID then
        local okAge, days = pcall(v1.GetAuctionAgeByItemID, CALLER, itemID)
        if okAge and type(days) == "number" then seenAt = time() - days * DAY end
    end
    return price, seenAt
end

function Auctionator.VendorPrice(itemID)
    local v1 = api()
    if not (v1 and v1.GetVendorPriceByItemID and type(itemID) == "number") then return nil end
    local ok, price = pcall(v1.GetVendorPriceByItemID, CALLER, itemID)
    if ok and type(price) == "number" and price > 0 then return price end
    return nil
end

function Auctionator.CanSendList()
    local v1 = api()
    return v1 ~= nil and v1.CreateShoppingList ~= nil and v1.ConvertToSearchString ~= nil
end

function Auctionator.SendList(name, items)
    if not Auctionator.CanSendList() then return nil end
    local v1 = api()
    local strings = {}
    for _, item in ipairs(items) do
        local ok, text = pcall(v1.ConvertToSearchString, CALLER,
            { searchString = item[1], isExact = true, quantity = item[2] })
        if ok and type(text) == "string" then strings[#strings + 1] = text end
    end
    local ok = pcall(v1.CreateShoppingList, CALLER, name, strings)
    return ok and #strings or nil
end

local listeners, registered = {}, false
function Auctionator.OnPrices(fn)
    local known = false
    for _, f in ipairs(listeners) do if f == fn then known = true end end
    if not known then listeners[#listeners + 1] = fn end
    local v1 = api()
    if registered or not (v1 and v1.RegisterForDBUpdate) then return end
    registered = pcall(v1.RegisterForDBUpdate, CALLER, function()
        for _, f in ipairs(listeners) do ns.Kit.Call(f) end -- our modules' listeners: errors reported
    end)
end
