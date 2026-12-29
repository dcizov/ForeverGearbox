-- Profession Leveling, the trip (part of the ExtrasSkillUp module; Leveling.lua has the settings).
-- Where the route's materials and recipes can be had, and the stops that get them, in order, with the
-- game's map pin moved from one to the next.
--
-- Places:
--   * Merchants: one you met (module.db.shops: the NPC from UnitGUID("npc"), where you stood while
--     its window was open, what it sold) counts as Forever has it; else QuestieDB's vendor lists and
--     spawns (Classic's data). A merchant QuestieDB names that you found not selling the item is
--     dropped. Friendly to your faction only, the ones an alt met too (`sides`). One with a small
--     stock or another currency is no source.
--   * Auction houses: the ones you opened, and every one in Data/AuctionHouses.lua (generated from
--     QuestieDB's auctioneers; yours and neutral ones), so the nearest is known before you go there.
--   * Trainers: the ones you met (TRAINER_SHOW). With Questie
--     installed, also its list of the profession's trainers (ns.QuestieDB.Trainers), placed by
--     QuestieDB's spawns, friendly to you; the nearest wins. Without it an unmet trainer is a stop
--     without a pin.
--   * Mail and alts: ns.Syndicator's counts (connected realms, your faction).
-- Distances: C_Map.GetWorldPosFromMapPos puts you and a place in yards of their continent; another
-- continent has none and comes last.
--
-- The trip (SkillUp.Trip(route)): stops built from the route's shopping list and learning steps:
--   trainer  the recipes and ranks a trainer teaches
--   merchant each merchant the route buys from: fewest stops first (greedy set cover over the
--            nearest few merchants of each item, and any within NEAR_STOP yards of the trainer or
--            auction house the trip goes to anyway); on a tie the one next to such a stop, then the
--            nearest
--   auction  what the route buys at the auction house (materials, plans on sale there)
--   bank     what already lies in your bank (no pin: any banker)
--   mail     what already waits in your mail (no pin: any mailbox)
-- in nearest-neighbour order from where you stand. Following (SkillUp.FollowStop): the pin is on one
-- stop; when that place's window closes with its part done (bags hold what it was for; at a trainer,
-- the window closing is enough), the next stop not done gets the pin and a chat line says so.
--
-- The pin: ns.MapPin.Set, the game's own map pin, tracked (Core/Integrations/MapPin.lua), moved up to the zone's
-- map and kept while the stop is followed (put back once when another addon clears it early, tracked
-- again when it loses the arrow). Arrow and compass addons show that same pin. No markers are drawn
-- on Blizzard's map.
local _, ns = ...
local SkillUp = ns.SkillUp
assert(SkillUp, "LevelingTrip.lua loads after Leveling.lua (ForeverGearbox.toc)")

local Kit = ns.Kit
local L = ns.L
local module = SkillUp.module

local NEAREST = 4   -- merchants of an item considered for the set cover
local NEAR_STOP = 100 -- yards: a merchant this close to a stop the trip makes anyway is "on the way"
local SIDES = { Alliance = "A", Horde = "H" }
local ADVANCE_DELAY = 0.5 -- after a window closes, so the last purchase is in the bags

-- QuestieDB ---------------------------------------------------------------------------------------

local function read(kind, id, fields) return ns.QuestieDB.Read(kind, id, fields) end

local sellers = {} -- itemID -> npcIDs
local npcs = {}    -- npcID -> { name, friendlyTo, spawns } or false

local function vendorsOf(itemID)
    local list = sellers[itemID]
    if not list then
        list = {}
        local f = read("Item", itemID, { "vendors" })
        for _, id in ipairs(f and type(f.vendors) == "table" and f.vendors or {}) do
            if Kit.IsNumber(id) and id > 0 then list[#list + 1] = id end
        end
        sellers[itemID] = list
    end
    return list
end

local function npc(npcID)
    local entry = npcs[npcID]
    if entry == nil then
        entry = false
        local f = read("Npc", npcID, { "name", "spawns", "friendlyToFaction" })
        if f and type(f.name) == "string" then
            entry = { name = f.name, friendlyTo = type(f.friendlyToFaction) == "string" and f.friendlyToFaction or "", spawns = {} }
            for area, points in pairs(type(f.spawns) == "table" and f.spawns or {}) do
                local map = Kit.IsNumber(area) and ns.QuestieDB.MapOfArea(area)
                for _, p in ipairs(map and type(points) == "table" and points or {}) do
                    local x, y = type(p) == "table" and p[1], type(p) == "table" and p[2]
                    if Kit.IsNumber(x) and Kit.IsNumber(y) and x >= 0 and y >= 0 then
                        entry.spawns[#entry.spawns + 1] = { mapID = map, x = x / 100, y = y / 100 }
                    end
                end
            end
        end
        npcs[npcID] = entry
    end
    return entry or nil
end

-- Whether your side can use a place met (they are kept for all your characters): one a character of your
-- side met, else what QuestieDB says of the NPC; one saved without its side counts.
local function forMySide(npcID, met)
    if type(met) ~= "table" then return false end
    local faction = UnitFactionGroup("player")
    local sides = type(met.sides) == "table" and met.sides
    if sides and sides[faction] then return true end
    local n, side = npc(npcID), SIDES[faction]
    if n and side and n.friendlyTo ~= "" then return n.friendlyTo:find(side, 1, true) ~= nil end
    return not sides
end

-- The sides whose characters met a place, with yours added.
local function sidesOf(met)
    local sides = {}
    for side in pairs(type(met) == "table" and type(met.sides) == "table" and met.sides or {}) do sides[side] = true end
    local faction = UnitFactionGroup("player")
    if faction then sides[faction] = true end
    return sides
end

-- For the checks: forget what was read.
ns.Test.LevelingTrip = { ForgetPlaces = function() sellers, npcs = {}, {} end }

local function metSelling(itemID)
    for npcID, shop in pairs(module.db.shops) do
        if type(shop) == "table" and type(shop.items) == "table" and shop.items[itemID] and forMySide(npcID, shop) then
            return true
        end
    end
    return false
end

SkillUp.MetSelling = metSelling

-- Whether a merchant QuestieDB lists for an item is one to buy it from: one met sells it (it is no
-- longer QuestieDB's word) and is your side's, one not met is friendly to you and has a place.
local function listedSells(npcID, itemID)
    local met = module.db.shops[npcID]
    if met then
        return type(met) == "table" and type(met.items) == "table" and met.items[itemID] == true and forMySide(npcID, met)
    end
    local n, side = npc(npcID), SIDES[UnitFactionGroup("player")]
    return n ~= nil and side ~= nil and #n.spawns > 0 and n.friendlyTo:find(side, 1, true) ~= nil
end

-- Whether some merchant this character can use is known to sell it: one met, or one QuestieDB lists.
function SkillUp.KnownSeller(itemID)
    if not Kit.IsNumber(itemID) then return false end
    if metSelling(itemID) then return true end
    for _, npcID in ipairs(vendorsOf(itemID)) do
        if listedSells(npcID, itemID) then return true end
    end
    return false
end

-- Whether every merchant known for an item is no use to this character: the other side's, or with only
-- a small stock. (False when none is known: a price seen where no place could be saved still counts.)
function SkillUp.OutOfReach(itemID)
    if not Kit.IsNumber(itemID) or SkillUp.KnownSeller(itemID) then return false end
    for _, shop in pairs(module.db.shops) do
        if type(shop) == "table" and ((type(shop.items) == "table" and shop.items[itemID])
            or (type(shop.few) == "table" and shop.few[itemID])) then
            return true
        end
    end
    return false
end

-- The client's price for an item a merchant is known to sell (Data/VendorPrices.lua), before
-- anyone has seen it at one.
function SkillUp.ListPrice(itemID)
    local price = ns.VendorPrices[itemID]
    if Kit.IsNumber(price) and price > 0 and SkillUp.KnownSeller(itemID) then return price end
    return nil
end

-- Distances ---------------------------------------------------------------------------------------

local function world(mapID, x, y)
    local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    if ok and continent and pos and Kit.IsNumber(pos.x) and Kit.IsNumber(pos.y) then return continent, pos.x, pos.y end
end

local function here()
    local mapID = C_Map.GetBestMapForUnit("player")
    local pos = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
    if pos and Kit.IsNumber(pos.x) and Kit.IsNumber(pos.y) then return mapID, pos.x, pos.y end
end

local function mapName(mapID)
    local info = C_Map.GetMapInfo(mapID)
    return info and info.name or nil
end

-- Yards from a world spot to a place, or nil (another continent, or unknown).
local function yardsFrom(c, x, y, place)
    if not (c and place) then return nil end
    local pc, px, py = world(place.mapID, place.x, place.y)
    if pc ~= c then return nil end
    return math.sqrt((px - x) ^ 2 + (py - y) ^ 2)
end

local function fromPlayer(place)
    local mapID, x, y = here()
    if not mapID then return nil end
    local c, wx, wy = world(mapID, x, y)
    return yardsFrom(c, wx, wy, place)
end

local function nearestFirst(a, b)
    if (a.yards ~= nil) ~= (b.yards ~= nil) then return a.yards ~= nil end
    if a.yards and a.yards ~= b.yards then return a.yards < b.yards end
    return a.name < b.name
end

local function place(name, mapID, x, y, npcID)
    local p = { name = name, mapID = mapID, x = x, y = y, npcID = npcID, zone = mapName(mapID),
        key = name .. "@" .. tostring(mapID) }
    p.yards = fromPlayer(p)
    return p
end

-- Merchants -------------------------------------------------------------------------------------

-- Where a small stock of an item was seen (no source for a route: it runs out), nearest first:
-- { place, left, price of one }. As it was at the last visit.
function SkillUp.SmallStock(itemID)
    local out = {}
    for npcID, shop in pairs(module.db.shops) do
        local few = type(shop) == "table" and type(shop.few) == "table" and shop.few[itemID]
        if few and forMySide(npcID, shop) then
            out[#out + 1] = { place = place(shop.name, shop.mapID, shop.x, shop.y, npcID), left = few[1], price = few[2] }
        end
    end
    table.sort(out, function(a, b) return nearestFirst(a.place, b.place) end)
    return out
end

-- The merchants selling an item, friendly to you, nearest first (at most `limit`, default NEAREST):
-- { name, npcID, mapID, x, y, zone, yards, key }. A merchant you met stands where you met it.
function SkillUp.Merchants(itemID, limit)
    local out = {}
    if not Kit.IsNumber(itemID) then return out end
    local shops, listed = module.db.shops, {}
    for _, npcID in ipairs(vendorsOf(itemID)) do
        listed[npcID] = true
        local met = shops[npcID]
        if listedSells(npcID, itemID) then
            if met then
                out[#out + 1] = place(met.name, met.mapID, met.x, met.y, npcID)
            else
                local n, best = npc(npcID), nil
                for _, s in ipairs(n.spawns) do
                    local p = place(n.name, s.mapID, s.x, s.y, npcID)
                    if not best or nearestFirst(p, best) then best = p end
                end
                out[#out + 1] = best
            end
        end
    end
    for npcID, met in pairs(shops) do
        if not listed[npcID] and type(met) == "table" and type(met.items) == "table" and met.items[itemID]
            and forMySide(npcID, met) then
            out[#out + 1] = place(met.name, met.mapID, met.x, met.y, npcID)
        end
    end
    table.sort(out, nearestFirst)
    for i = #out, (limit or NEAREST) + 1, -1 do out[i] = nil end
    return out
end

function SkillUp.NearestMerchant(itemID)
    return SkillUp.Merchants(itemID, 1)[1]
end

-- Who is in front of you -------------------------------------------------------------------------

local function openNpc()
    local id, name = ns.QuestieDB.NpcID(UnitGUID("npc")), UnitName("npc")
    if id and Kit.IsText(name, true) then return id, name end
end

local atNpc -- the NPC whose window is open
local taught -- the profession the open trainer window teaches

-- MERCHANT_SHOW: this merchant, where it stands and what it sells.
function SkillUp.LearnShop()
    local id, name = openNpc()
    atNpc = id
    local mapID, x, y = here()
    if not (id and mapID) then return end
    local items, few = {}, {}
    for i = 1, GetMerchantNumItems() do
        local item, info = GetMerchantItemID(i), C_MerchantFrame.GetItemInfo(i)
        if Kit.IsNumber(item) and SkillUp.SellsFreely(item, info) then
            items[item] = true
        elseif Kit.IsNumber(item) and info and not info.hasExtendedCost and info.numAvailable > 0 then
            few[item] = { info.numAvailable, (info.price or 0) / math.max(info.stackCount or 1, 1) }
        end
    end
    module.db.shops[id] = { name = name, mapID = mapID, x = x, y = y, items = items, few = few,
        sides = sidesOf(module.db.shops[id]) }
end

-- TRAINER_SHOW: a profession trainer, where it stands and the profession it teaches.
function SkillUp.LearnTrainerSpot()
    local id, name = openNpc()
    atNpc = id
    local profession
    for i = 1, GetNumTrainerServices() do
        local line = GetTrainerServiceSkillLine(i)
        if Kit.IsText(line, true) then profession = line break end
    end
    taught = profession or taught -- (its list can be empty once everything is learned)
    local mapID, x, y = here()
    if not (id and mapID) then return end
    if profession then
        module.db.trainerSpots[id] = { name = name, mapID = mapID, x = x, y = y, profession = profession,
            sides = sidesOf(module.db.trainerSpots[id]) }
    end
end

local function learnAuctionSpot()
    local id, name = openNpc()
    atNpc = id
    local mapID, x, y = here()
    if not (id and mapID) then return end
    module.db.auctionSpots[id] = { name = name, mapID = mapID, x = x, y = y, sides = sidesOf(module.db.auctionSpots[id]) }
end

local function nearestOf(spots, test)
    local best
    for npcID, s in pairs(spots) do
        if type(s) == "table" and Kit.IsNumber(s.mapID) and (not test or test(s)) and forMySide(npcID, s) then
            local p = place(s.name, s.mapID, s.x, s.y, npcID)
            if not best or nearestFirst(p, best) then best = p end
        end
    end
    return best
end

-- The names a trainer's skill line can carry for a profession: its own and its parent's.
function SkillUp.ProfessionNames(line)
    local t = C_TradeSkillUI
    local info = t and t.GetProfessionInfoBySkillLineID and Kit.IsNumber(line) and t.GetProfessionInfoBySkillLineID(line)
    local names = {}
    for _, key in ipairs({ "professionName", "parentProfessionName" }) do
        if info and Kit.IsText(info[key], true) then names[info[key]] = true end
    end
    return names
end

function SkillUp.NearestTrainer(names, line)
    local best = nearestOf(module.db.trainerSpots, function(s) return names[s.profession] == true end)
    local side = SIDES[UnitFactionGroup("player")]
    for _, npcID in ipairs(side and ns.QuestieDB.Trainers(line) or {}) do
        local n = not module.db.trainerSpots[npcID] and npc(npcID)
        if n and n.friendlyTo:find(side, 1, true) then
            for _, s in ipairs(n.spawns) do
                local p = place(n.name, s.mapID, s.x, s.y, npcID)
                if not best or nearestFirst(p, best) then best = p end
            end
        end
    end
    return best
end

-- The nearest auction house: one you opened (it has the auctioneer's name), else one from the shipped
-- list, yours or neutral, named by its zone.
function SkillUp.NearestAuction()
    local best = nearestOf(module.db.auctionSpots)
    local side = SIDES[UnitFactionGroup("player")]
    for _, h in ipairs(ns.AuctionHouses) do
        if h[4] == "" or h[4] == side then
            local p = place(mapName(h[1]) or L.SKILLUP_STOP_ANY_AUCTION, h[1], h[2], h[3], nil)
            -- (a spot you met there is the same house: it wins when it's as near)
            if not best or (nearestFirst(p, best) and not (best.yards and p.yards and best.yards <= p.yards + 50)) then
                best = p
            end
        end
    end
    return best
end

-- Syndicator: mail and alts -------------------------------------------------------------------------

-- { mail, alts } counts of an item waiting elsewhere, or nil (also with the option off).
function SkillUp.Elsewhere(itemID)
    if not module.db.elsewhere then return nil end
    return ns.Syndicator.Elsewhere(itemID)
end

-- How many of an item, or of any of its alternatives, wait in your own mail (0 without Syndicator).
function SkillUp.InMail(itemID, alts)
    local total = 0
    for _, id in ipairs(alts and #alts > 0 and alts or { itemID }) do
        local elsewhere = SkillUp.Elsewhere(id)
        if elsewhere then total = total + elsewhere.mail end
    end
    return total
end

-- The trip ----------------------------------------------------------------------------------------

-- A thing to get at a stop: { itemID, count, want (to hold), alts, cost, recipe?, rank?, row? }.
-- The bought part counts as got only once the banked and mailed parts are in the bags too (the bank
-- and mailbox come first).
local function need(row)
    return { itemID = row.itemID, count = row.missing,
        want = row.have + (row.bank or 0) + (row.mail or 0) + row.missing, alts = row.alts, cost = row.cost, row = row }
end
-- `before`: what an earlier stop (the bank) brings into the bags first.
local function fetch(row, n, before)
    return { itemID = row.itemID, count = n, want = row.have + (before or 0) + n, alts = row.alts, cost = 0, row = row }
end

-- Whether a recipe or rank a thing is for is learned by now (its item is used up, or it never had one).
local function learned(thing)
    local id = thing.recipe and thing.recipe.id
    if id then
        local info = C_TradeSkillUI.GetRecipeInfo(id)
        return type(info) == "table" and info.learned == true or C_SpellBook.IsSpellKnown(id) == true
    end
    if not thing.rank then return false end
    local _, most = SkillUp.Skill(thing.line)
    return most ~= nil and most > thing.rank.cap
end

local function done(stop)
    local trainer = stop.kind == "trainer"
    if trainer and (stop.trained or #stop.things == 0) then return stop.trained == true end
    for _, thing in ipairs(stop.things) do
        if thing.itemID then
            if SkillUp.Have(thing.itemID, thing.alts) < (thing.want or 1) and not learned(thing) then return false end
        elseif trainer and not learned(thing) then
            return false
        end
    end
    return true
end
SkillUp.StopDone = done

-- Greedy set cover: each round the merchant covering most of what is left, the nearest on a tie.
-- Yards between two places, or nil (another continent, or unknown).
local function between(a, b)
    if not (a and b) then return nil end
    local c, x, y = world(a.mapID, a.x, a.y)
    return yardsFrom(c, x, y, b)
end

-- Whether a merchant stands next to one of the places the trip goes to anyway.
local function onTheWay(m, anchors)
    for _, a in ipairs(anchors or {}) do
        local yards = between(m, a)
        if yards and yards <= NEAR_STOP then return true end
    end
    return false
end

local function merchantStops(things, anchors)
    local options, stops, rest = {}, {}, {}
    for i, thing in ipairs(things) do
        -- The nearest few, and any next to a stop the trip makes anyway.
        local all, list = SkillUp.Merchants(thing.itemID, 12), {}
        for n, m in ipairs(all) do
            m.onTheWay = onTheWay(m, anchors)
            if n <= NEAREST or m.onTheWay then list[#list + 1] = m end
        end
        options[i] = list
        if #list == 0 then rest[#rest + 1] = thing end
    end
    local left = {}
    for i in ipairs(things) do if #options[i] > 0 then left[i] = true end end
    while next(left) do
        local count, byKey = {}, {}
        for i in pairs(left) do
            for _, m in ipairs(options[i]) do
                count[m.key] = (count[m.key] or 0) + 1
                byKey[m.key] = byKey[m.key] or m
            end
        end
        local best
        for key, m in pairs(byKey) do
            local tie = count[key] == count[best and best.key or key]
            if not best or count[key] > count[best.key]
                or (tie and m.onTheWay and not best.onTheWay)
                or (tie and m.onTheWay == best.onTheWay and nearestFirst(m, best)) then
                best = m
            end
        end
        local stop = { kind = "merchant", place = best, things = {} }
        for i in pairs(left) do
            for _, m in ipairs(options[i]) do
                if m.key == best.key then
                    stop.things[#stop.things + 1] = things[i]
                    left[i] = nil
                    break
                end
            end
        end
        table.sort(stop.things, function(a, b) return (a.itemID or 0) < (b.itemID or 0) end)
        stops[#stops + 1] = stop
    end
    return stops, rest
end

-- Nearest neighbour from where you stand; stops without a place, or on another continent, last.
local function order(stops)
    local mapID, x, y = here()
    local c, wx, wy
    if mapID then c, wx, wy = world(mapID, x, y) end
    local out, left = {}, {}
    for _, stop in ipairs(stops) do left[#left + 1] = stop end
    while #left > 0 do
        local bestIndex, bestYards
        for i, stop in ipairs(left) do
            local yards = yardsFrom(c, wx, wy, stop.place)
            if yards and (not bestYards or yards < bestYards) then bestIndex, bestYards = i, yards end
        end
        if not bestIndex then break end
        local stop = table.remove(left, bestIndex)
        stop.leg = bestYards
        out[#out + 1] = stop
        c, wx, wy = world(stop.place.mapID, stop.place.x, stop.place.y)
    end
    -- The rest: by continent, then name.
    table.sort(left, function(a, b)
        if (a.place ~= nil) ~= (b.place ~= nil) then return a.place ~= nil end
        local an, bn = a.place and a.place.zone or a.kind, b.place and b.place.zone or b.kind
        return tostring(an) < tostring(bn)
    end)
    for _, stop in ipairs(left) do out[#out + 1] = stop end
    return out
end

-- The trip for a route (SkillUp.route): { stops = { { kind, place?, things, cost, trained? } },
-- unknown = things no one is known to sell }. Kept on the route, made once.
function SkillUp.Trip(route)
    local result = route and route.result
    if not result then return nil end
    if route.trip then return route.trip end
    local trainer, merchantThings, auction, bank, mail, unknown = {}, {}, {}, {}, {}, {}
    for _, row in ipairs(result.shopping) do
        if (row.bank or 0) > 0 then bank[#bank + 1] = fetch(row, row.bank) end
        if (row.mail or 0) > 0 then mail[#mail + 1] = fetch(row, row.mail, row.bank) end
        if not row.craft and row.missing > 0 then
            local thing = need(row)
            if row.source == "merchant" then
                merchantThings[#merchantThings + 1] = thing
            elseif row.source == "auction" or row.source == "listings" then
                auction[#auction + 1] = thing
            else
                unknown[#unknown + 1] = thing
            end
        end
    end
    for _, step in ipairs(result.steps) do
        if step.kind == "learn" then
            local learn = step.recipe.learn or {}
            local thing = { recipe = step.recipe, cost = learn.cost, feeUnknown = learn.feeUnknown,
                itemID = learn.item, want = learn.item and 1 or nil, step = step }
            if learn.kind == "merchant" then
                merchantThings[#merchantThings + 1] = thing
            elseif learn.kind == "auction" then
                auction[#auction + 1] = thing
            elseif learn.kind ~= "held" then -- held: already in the bags, no stop, it only has to be used
                thing.itemID, thing.want = nil, nil
                trainer[#trainer + 1] = thing
            end
        elseif step.kind == "rank" then
            local rank = step.rank
            local thing = { rank = rank, line = route.line, cost = rank.cost, step = step }
            if rank.item then
                thing.itemID, thing.want = rank.item, 1
                if SkillUp.KnownSeller(rank.item) then
                    merchantThings[#merchantThings + 1] = thing
                else
                    auction[#auction + 1] = thing
                end
            elseif not rank.quest then
                trainer[#trainer + 1] = thing
            end
        end
    end
    -- The trainer and the auction house first: merchants next to them are on the way.
    local fixed, anchors = {}, {}
    if #trainer > 0 then
        local names = SkillUp.ProfessionNames(route.line)
        fixed[#fixed + 1] = { kind = "trainer", names = names, place = SkillUp.NearestTrainer(names, route.line), things = trainer }
    end
    if #auction > 0 then fixed[#fixed + 1] = { kind = "auction", place = SkillUp.NearestAuction(), things = auction } end
    for _, stop in ipairs(fixed) do if stop.place then anchors[#anchors + 1] = stop.place end end
    local stops, rest = merchantStops(merchantThings, anchors)
    for _, thing in ipairs(rest) do unknown[#unknown + 1] = thing end
    for _, stop in ipairs(fixed) do stops[#stops + 1] = stop end
    stops = order(stops)
    if #mail > 0 then table.insert(stops, 1, { kind = "mail", things = mail }) end
    if #bank > 0 then table.insert(stops, 1, { kind = "bank", things = bank }) end
    for _, stop in ipairs(stops) do
        local cost = 0
        for _, thing in ipairs(stop.things) do cost = cost + (thing.cost or 0) end
        stop.cost = cost
    end
    route.trip = { stops = stops, unknown = unknown }
    return route.trip
end

-- Following ---------------------------------------------------------------------------------------

local following -- the stop with the pin

function SkillUp.Following(stop)
    return stop ~= nil and following ~= nil and (stop == following
        or (stop.place and following.place and stop.place.key == following.place.key and stop.kind == following.kind))
end

local function pinName(stop)
    local p = stop.place
    if stop.kind == "trainer" then return L.SKILLUP_PIN_TRAINER:format(p.name) end
    if stop.kind == "auction" then return L.SKILLUP_PIN_AUCTION:format(p.name) end
    return L.SKILLUP_PIN_MERCHANT:format(p.name)
end

-- Puts the pin on a stop and follows the trip from there. Whether a pin was set.
function SkillUp.FollowStop(stop)
    if not (stop and stop.place) then return false end
    following = stop
    local ok = ns.MapPin.Set(stop.place.mapID, stop.place.x, stop.place.y, pinName(stop))
    if ok then PlaySound(SOUNDKIT.UI_MAP_WAYPOINT_SUPER_TRACK_ON) end
    SkillUp.OnRoute()
    return ok
end

-- The first stop with a place that isn't done yet.
function SkillUp.NextStop(trip, after)
    local passed = after == nil
    for _, stop in ipairs(trip and trip.stops or {}) do
        if passed and stop.place and not done(stop) and stop ~= after then return stop end
        if stop == after then passed = true end
    end
    -- Wrap round: a stop before `after` still undone.
    for _, stop in ipairs(trip and trip.stops or {}) do
        if stop.place and not done(stop) and stop ~= after then return stop end
    end
end

-- Start Trip: the pin on the first stop not done.
function SkillUp.StartTrip()
    local trip = SkillUp.Trip(SkillUp.route)
    local stop = SkillUp.NextStop(trip)
    if not stop then
        ns.Refuse(L.SKILLUP_TRIP_NOTHING)
        return false
    end
    local ok = SkillUp.FollowStop(stop)
    if ok then
        ns.Say(module, L.SKILLUP_TRIP_FIRST:format(Kit.Gold(stop.place.name), stop.place.zone or "?"))
    else
        ns.Refuse(L.SKILLUP_PIN_FAILED)
    end
    return ok
end

function SkillUp.StopFollowing()
    following = nil
    ns.MapPin.Release()
end

-- Moves the pin on from the followed stop, once its part is done.
local function advance(stop)
    Kit.After(module, ADVANCE_DELAY, function()
        if following ~= stop or not done(stop) then return end
        -- The route may have been planned again since (a new route object): its trip, built if need be.
        local trip = SkillUp.route and SkillUp.Trip(SkillUp.route)
        local nextStop = SkillUp.NextStop(trip, stop)
        if not nextStop then
            following = nil
            ns.MapPin.Release()
            module:Print(L.SKILLUP_TRIP_DONE)
            SkillUp.OnRoute()
            return
        end
        if SkillUp.FollowStop(nextStop) then
            module:Print(L.SKILLUP_TRIP_NEXT:format(Kit.Gold(nextStop.place.name), nextStop.place.zone or "?"))
        end
    end)
end

-- A window closed: when it was the followed stop's place, and the stop's part is done, the pin moves on.
local function closed(kind)
    local id, profession = atNpc, taught
    atNpc, taught = nil, nil
    local stop = following
    if not (stop and stop.place) then return end
    if stop.kind ~= kind or (stop.place.npcID and id and stop.place.npcID ~= id and kind ~= "trainer") then return end
    -- Any trainer of the stop's profession will do, another profession's or a class trainer won't.
    if kind == "trainer" and profession and (next(stop.names or {}) == nil or stop.names[profession]) then
        stop.trained = true
    end
    advance(stop)
end

-- What was bought at the auction house, and the mailed part of a merchant's things, come by mail: the
-- followed stop may only be done once the mailbox has been emptied.
local function mailClosed()
    if following and following.place then advance(following) end
end

function SkillUp.TripListen(mod)
    mod:On("AUCTION_HOUSE_SHOW", learnAuctionSpot)
    mod:On("MERCHANT_CLOSED", function() closed("merchant") end)
    mod:On("TRAINER_CLOSED", function() closed("trainer") end)
    mod:On("AUCTION_HOUSE_CLOSED", function() closed("auction") end)
    mod:On("MAIL_CLOSED", mailClosed)
end
