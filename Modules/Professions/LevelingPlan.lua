-- Profession Leveling, the planner (ns.LevelingPlan). Pure Lua: no game calls, so the checks run it
-- as it ships. LevelingJob.lua builds its input from the game (recipes, prices, what the bags hold) and
-- LevelingPanel.lua shows its answer.
--
-- The route is a dynamic program over skill points. For each point s and each recipe r usable at
-- s, cur[r] is the least it costs to reach s + 1 with r as the last recipe used:
--   cur[r] = min(cur[r] (keep making r), best (any recipe so far) + setup(r)) + net(r) * crafts(r, s)
-- crafts(r, s) = 1 / (chance * points) is the expected number of crafts for that point; net(r) is
-- what one craft costs in materials less what a merchant pays for what it makes; setup(r) is what
-- starting r costs once: its learning fee when it isn't known, plus `tripWorth` for each merchant
-- it needs that the route doesn't already visit. That is O(points x recipes), a few ms.
--
-- A fee is charged each time the route switches to a recipe, and materials are priced one at a time,
-- while a real route learns a recipe once and buys every material in one go, up the auction house's
-- listings. So the plan runs in rounds: after each, the recipes it used count as learned, the merchants
-- it visits as visited, and every material is priced at what buying the whole route's amount costs
-- (owned ones free). Each round's plan is valued as it would really cost, and the cheapest is kept
-- (at most ROUNDS rounds; it stops early when a round is no better).
--
--   Plan.Chance(r, skill, bonus)      0..1, the classic estimate: certain under yellow, none from gray
--   Plan.Run(input)                    the route, see below
--
-- input = {
--   from, to             skill now and the skill to reach
--   recipes              { { id, name, yellow, gray, points, learned, learn = { cost, skill, kind, item },
--                          reagents = { { itemID, count, alts = { itemID, ... } } }, output, made, sell } }
--                        learn: how an unknown recipe is learned (kind "trainer", "merchant", "auction")
--   makers               optional itemID -> recipe (learned, any colour) that makes it, for sub-crafts
--   ranks                optional { { cap, learn, cost } } past the current cap, in order
--   cap                  optional: the most skill the current rank allows
--   market               { Unit(itemID) -> price, source;  Cost(itemID, n) -> total, source,
--                          seenAt, listed (when fewer than n are);
--                          Have(itemID, alts) -> count;  Seller(itemID) -> merchant key or nil;
--                          optional Bank(itemID, alts), Mail(itemID, alts) -> count in your own bank
--                          (beyond Have) or mail: owned, fetched there, never bought }
--   tripWorth            copper a merchant the route doesn't visit yet counts for (0: none)
--   craftWorth           copper each craft counts for besides its materials (Fastest; 0: none). It
--                        also makes buying a material win over crafting it
--   learnWorth           copper learning an unknown recipe counts for besides its fee (Fastest: a stop)
--   bonus                optional multiplier on yellow/green chances (Working Overtime)
--   skillBonus           optional skill racial or gear bonuses add: colours and learning go by skill + it
--   sure                 optional z: a step's crafts cover its expected count plus z standard deviations
--                        (each point is a geometric draw), so the shopping list doesn't run short
--   check                optional fn() called now and then, so a coroutine can yield
--   phase                optional fn(name) told which step runs ("choose", "value"), for the log
-- }
-- Run returns {
--   steps     in order: { kind = "craft", recipe, from, to, crafts, spend, back, cost },
--             { kind = "learn", recipe, cost, at }, { kind = "rank", rank, cost, at },
--             { kind = "make", recipe, crafts, item, at } (a material made for the step after it)
--   shopping  { { itemID, need, have, bank, mail, missing, alts, cost, source, short, craft = { recipe, crafts } } }
--             have: what crafting may use (Forever: the bags); bank, mail: to take from the bank, then
--             the mail; missing: to buy or make. A row is there when any of bank, mail and missing is
--             above 0; cost is 0 when missing is 0.
--   total, spend, back, fees  copper; reached (the skill the route ends at); stuck (true when it ends
--   before `to`); unpriced (a material has no price); crafts (all crafts); trips (merchants it buys
--   from), learns (recipes it learns), stops (the two together)
-- }
local _, ns = ...

local Plan = {}
ns.LevelingPlan = Plan

local ROUNDS = 3
local UNPRICED = 1e6   -- what a craft with an unpriced material counts for: used only when nothing else gives skill
local FLOOR = 0.05     -- a craft never counts as cheaper than this share of its materials, whatever it sells for
local MAX_CHAIN = 4    -- sub-craft depth when pricing a material by making it
local MAX_MAKE = 8     -- sub-craft depth on the shopping list
local RANK_STEP = 75
local INF = math.huge

local function nothing() end

function Plan.Chance(r, skill, bonus)
    if skill < r.yellow then return 1 end
    if skill >= r.gray then return 0 end
    local chance = (r.gray - skill) / (r.gray - r.yellow)
    if bonus and bonus > 1 then chance = math.min(1, chance * bonus) end
    return chance
end

local function points(r, skill)
    return skill < r.yellow and (r.points or 1) or 1
end

-- Unit prices for one round -----------------------------------------------------------------------

-- What one of an item costs: the market's price, or making it from a known recipe when that is
-- cheaper (to MAX_CHAIN deep; a recipe already being priced up the chain isn't used again).
local function unitPrice(input, prices, itemID, busy, depth)
    local own = prices[itemID]
    if own == nil then
        own = input.market.Unit(itemID) or false
        prices[itemID] = own
        -- A first lookup can be slow (in Fastest it finds the nearest merchant): a pause point, so
        -- a recipe with many new reagents doesn't run long in one go.
        if input.check then input.check() end
    end
    local buy = own or nil
    local maker = input.makers and input.makers[itemID]
    if not maker or depth >= MAX_CHAIN or busy[maker] then return buy end
    busy[maker] = true
    local total = 0
    for _, reagent in ipairs(maker.reagents or {}) do
        local price = unitPrice(input, prices, reagent[1], busy, depth + 1)
        if not price then total = nil break end
        total = total + price * reagent[2]
    end
    busy[maker] = nil
    local each = total and (total + (input.craftWorth or 0)) / (maker.made or 1)
    if each and (not buy or each < buy) then return each end
    return buy
end

-- A craft's materials, less what a merchant pays for what it makes (never below FLOOR of the
-- materials), and whether every material has a price.
local function netCost(input, prices, r)
    local materials, priced = 0, true
    for _, reagent in ipairs(r.reagents or {}) do
        local price = unitPrice(input, prices, reagent[1], { [r] = true }, 0)
        if price then materials = materials + price * reagent[2] else priced = false end
    end
    if not priced then return UNPRICED, false end
    local back = (r.sell or 0) * (r.made or 1)
    return math.max(materials - back, materials * FLOOR), true
end

-- Merchants a recipe sends the route to (keys), for its trip worth.
local function sellersOf(input, r)
    local out = {}
    for _, reagent in ipairs(r.reagents or {}) do
        local key = input.market.Seller and input.market.Seller(reagent[1])
        if key then out[key] = true end
        if input.check then input.check() end
    end
    return out
end

-- The program ----------------------------------------------------------------------------------------

-- The skill caps along the way: capAt[s] the cap in force at s, and the rank learned at s.
local function caps(input)
    local capAt, rankAt = {}, {}
    local cap, nextRank = input.cap, 1
    for s = input.from, input.to - 1 do
        while input.ranks and input.ranks[nextRank] and s >= input.ranks[nextRank].learn do
            rankAt[s] = rankAt[s] or {}
            table.insert(rankAt[s], input.ranks[nextRank])
            cap = input.ranks[nextRank].cap + RANK_STEP
            nextRank = nextRank + 1
        end
        capAt[s] = cap
    end
    return capAt, rankAt
end

-- One round: the recipe for every point, as { [s] = recipe }, and the skill it ends at.
local function solveRoute(input, live, prices, known, visited)
    local check = input.check or nothing
    local net, setup = {}, {}
    for i, r in ipairs(live) do
        net[i] = netCost(input, prices, r)
        local cost = 0
        if not known[r] then cost = (r.learn and r.learn.cost or 0) + (input.learnWorth or 0) end
        if (input.tripWorth or 0) > 0 then
            for key in pairs(sellersOf(input, r)) do
                if not visited[key] then cost = cost + input.tripWorth end
            end
        end
        setup[i] = cost
        check()
    end
    local capAt = caps(input)
    local cur, back = {}, {}
    for i = 1, #live do cur[i] = INF end
    local best, bestIndex = 0, 0 -- the cost so far; 0: nothing used yet
    local reached = input.from
    for s = input.from, input.to - 1 do
        if capAt[s] and s >= capAt[s] then break end
        local nextCur, choice = {}, {}
        local any = false
        for i, r in ipairs(live) do
            local e = s + (input.skillBonus or 0)
            local usable = r.learned or (r.learn and (r.learn.skill or 0) <= e)
            local chance = usable and Plan.Chance(r, e, input.bonus) or 0
            if chance > 0 then
                local crafts = 1 / (chance * points(r, e))
                local stay, switch = cur[i], best + setup[i]
                if stay <= switch then
                    nextCur[i], choice[i] = stay, i
                else
                    nextCur[i], choice[i] = switch, bestIndex
                end
                nextCur[i] = nextCur[i] + (net[i] + (input.craftWorth or 0)) * crafts
                any = true
            else
                nextCur[i] = INF
            end
        end
        check()
        if not any then break end
        cur, back[s] = nextCur, choice
        best, bestIndex = INF, 0
        for i = 1, #live do
            if cur[i] < best then best, bestIndex = cur[i], i end
        end
        reached = s + 1
    end
    -- Walk back from the cheapest recipe at the end.
    local route = {}
    local i = bestIndex
    for s = reached - 1, input.from, -1 do
        if i == 0 then break end
        route[s] = live[i]
        local from = back[s][i]
        i = from
    end
    return route, reached
end

-- Valuing a route as it would really go ---------------------------------------------------------

local function steps(input, route, reached)
    local list, current = {}, nil
    local _, rankAt = caps(input)
    for s = input.from, reached - 1 do
        for _, rank in ipairs(rankAt[s] or {}) do
            current = nil
            list[#list + 1] = { kind = "rank", rank = rank, cost = rank.cost or 0, at = s }
        end
        local r = route[s]
        if r then
            local e = s + (input.skillBonus or 0)
            local p = Plan.Chance(r, e, input.bonus)
            local crafts = 1 / (p * points(r, e))
            local var = (1 - p) / (p * p) -- a point's crafts: geometric (none while it's certain)
            if current and current.recipe == r then
                current.to, current.exact, current.var = s + 1, current.exact + crafts, current.var + var
            else
                current = { kind = "craft", recipe = r, from = s, to = s + 1, exact = crafts, var = var }
                list[#list + 1] = current
            end
        end
    end
    -- Learning a recipe, once, before its first step.
    local out, learned = {}, {}
    for _, step in ipairs(list) do
        if step.kind == "craft" then
            local expected = math.ceil(step.exact - 1e-9)
            step.crafts = math.ceil(step.exact + (input.sure or 0) * math.sqrt(step.var or 0) - 1e-9)
            step.spare = step.crafts - expected -- crafts in case the skill-ups come slowly
            local r = step.recipe
            if not r.learned and not learned[r] then
                learned[r] = true
                out[#out + 1] = { kind = "learn", recipe = r, cost = r.learn and r.learn.cost or 0, at = step.from }
            end
        end
        out[#out + 1] = step
    end
    return out
end

-- Materials still to get for `list`: the shopping list, and the sub-craft steps it adds. What the
-- route's own steps make is taken off later needs (never off those of the step itself or before it); a material a known recipe makes is made when that
-- costs less than buying it (or it can't be bought), its own materials added in its place, down to
-- MAX_MAKE levels. Returns the list's rows, how many crafts each made item takes, those items with a
-- maker's own made materials before it, and the step each is first needed at.
local function shopping(input, list, prices)
    local market, makers = input.market, input.makers or {}
    local check = input.check or nothing
    local made = {} -- itemID -> { [step index] = how many that step makes }
    for index, step in ipairs(list) do
        local r = step.kind == "craft" and step.recipe
        if r and r.output then
            made[r.output] = made[r.output] or {}
            made[r.output][index] = step.crafts * (r.made or 1)
        end
    end
    local haveOf, bankOf, mailOf, toMake, making = {}, {}, {}, {}, {}
    local need, order, alts, makeCrafts, firstUse
    local chain = {} -- the made items, each after those its maker uses
    local at -- itemID -> { [step index] = how many that step uses }
    local function have(id)
        if haveOf[id] == nil then haveOf[id] = market.Have(id, alts[id]) or 0 end
        return haveOf[id]
    end
    local function inBank(id)
        if bankOf[id] == nil then bankOf[id] = market.Bank and market.Bank(id, alts[id]) or 0 end
        return bankOf[id]
    end
    local function inMail(id)
        if mailOf[id] == nil then mailOf[id] = market.Mail and market.Mail(id, alts[id]) or 0 end
        return mailOf[id]
    end
    -- Still to get, and of that what the bank and mail hold: the rest is bought or made.
    local function gap(id)
        if not made[id] then return math.max(0, need[id] - have(id)) end
        local held, short = have(id), 0
        for index = 1, #list do
            held = held - (at[id][index] or 0)
            if held < 0 then short, held = short - held, 0 end
            held = held + (made[id][index] or 0)
        end
        return short
    end
    local function missing(id) return math.max(0, gap(id) - inBank(id) - inMail(id)) end
    local function add(reagent, n, index)
        local id = reagent[1]
        if not need[id] then order[#order + 1] = id; need[id] = 0; at[id] = {} end
        need[id] = need[id] + n
        at[id][index] = (at[id][index] or 0) + n
        alts[id] = alts[id] or reagent.alts
    end
    -- Whether making `id` takes `target`, itself or through what is made for it.
    local function takes(id, target)
        for _, reagent in ipairs(makers[id].reagents or {}) do
            if reagent[1] == target or (making[reagent[1]] and takes(reagent[1], target)) then return true end
        end
        return false
    end
    local function sortChain()
        local seen = {}
        chain = {}
        local function visit(id)
            if seen[id] then return end
            seen[id] = true
            for _, reagent in ipairs(makers[id].reagents or {}) do
                if making[reagent[1]] then visit(reagent[1]) end
            end
            chain[#chain + 1] = id
        end
        for _, id in ipairs(toMake) do visit(id) end
    end
    local function count()
        need, order, alts, makeCrafts, at, firstUse = {}, {}, {}, {}, {}, {}
        sortChain()
        for index, step in ipairs(list) do
            if step.kind == "craft" then
                for _, reagent in ipairs(step.recipe.reagents or {}) do add(reagent, reagent[2] * step.crafts, index) end
            end
        end
        -- From the end of the chain back: all that uses an item is counted before the item itself.
        for i = #chain, 1, -1 do
            local id = chain[i]
            local maker = makers[id]
            local n = need[id] and math.ceil(missing(id) / (maker.made or 1) - 1e-9) or 0
            makeCrafts[id] = n
            if n > 0 then
                local first = math.huge -- made just before the first step that uses it
                for index in pairs(at[id]) do first = math.min(first, index) end
                firstUse[id] = first
                for _, reagent in ipairs(maker.reagents or {}) do add(reagent, reagent[2] * n, first) end
            end
        end
    end
    local worth = {}
    local function worthMaking(id)
        if worth[id] == nil then
            local maker = makers[id]
            local buy = prices[id]
            if buy == nil then buy = market.Unit(id) or false; prices[id] = buy end
            local make = maker and (input.craftWorth or 0)
            for _, reagent in ipairs(maker and maker.reagents or {}) do
                local p = unitPrice(input, prices, reagent[1], { [maker] = true }, 1)
                if not p then make = nil break end
                make = make + p * reagent[2]
            end
            worth[id] = maker ~= nil and (not buy or (make ~= nil and make / (maker.made or 1) < buy))
        end
        return worth[id]
    end
    local found = true
    for _ = 1, MAX_MAKE do
        count()
        check()
        found = false
        for _, id in ipairs(order) do
            -- (Not one made from itself in the end: two items that turn into each other.)
            if makers[id] and not making[id] and missing(id) > 0 and worthMaking(id) and not takes(id, id) then
                making[id] = true
                toMake[#toMake + 1] = id
                found = true
            end
        end
        if not found then break end
    end
    if found then count() end -- the last ones found, at the deepest level
    local rows = {}
    for _, id in ipairs(order) do
        local short, owed = missing(id), gap(id)
        if owed > 0 then
            local banked = math.min(owed, inBank(id))
            local row = { itemID = id, need = need[id], have = have(id), bank = banked,
                mail = owed - short - banked, missing = short, alts = alts[id] }
            if making[id] and short > 0 then
                row.craft = { recipe = makers[id], crafts = makeCrafts[id] }
            elseif short > 0 then
                local cost, source, _, listed = market.Cost(id, short)
                row.cost, row.source, row.short = cost, source, listed
            else
                row.cost = 0 -- all of it waits in the bank or mail
            end
            rows[#rows + 1] = row
            check()
        end
    end
    return rows, makeCrafts, chain, firstUse
end

-- The route written out and costed: { steps (sub-crafts put in), shopping, spend, back (what merchants
-- pay for what it makes), fees, total = spend - back + fees, unpriced (a material has no price),
-- reached, stuck (short of the target), crafts }.
local function costRoute(input, route, reached, prices)
    local check = input.check or nothing
    local list = steps(input, route, reached)
    check()
    local rows, makeCrafts, chain, firstUse = shopping(input, list, prices)
    -- Sub-crafts become steps of their own, just before the first step that uses what they make; a
    -- material made for another sub-craft comes before that one.
    local before = {} -- step index -> items made just before it
    for _, id in ipairs(chain) do
        local index = firstUse[id]
        if index and makeCrafts[id] > 0 then
            before[index] = before[index] or {}
            table.insert(before[index], id)
        end
    end
    local out = {}
    for index, step in ipairs(list) do
        for _, id in ipairs(before[index] or {}) do
            out[#out + 1] = { kind = "make", recipe = input.makers[id], crafts = makeCrafts[id], item = id, at = step.from }
        end
        out[#out + 1] = step
    end
    -- What the materials cost, what goes back to merchants, the fees.
    local spend, unpriced = 0, false
    for _, row in ipairs(rows) do
        if not row.craft then
            if row.cost then spend = spend + row.cost else unpriced = true end
        end
    end
    -- How many of what a step makes the steps after it use; the rest is sold. Read from the end back.
    local used, keeps = {}, {}
    for index = #out, 1, -1 do
        local step = out[index]
        if step.kind == "craft" or step.kind == "make" then
            local r = step.recipe
            if step.kind == "craft" and r.output then
                keeps[step] = math.min(step.crafts * (r.made or 1), used[r.output] or 0)
                used[r.output] = (used[r.output] or 0) - keeps[step]
            end
            for _, reagent in ipairs(r.reagents or {}) do
                used[reagent[1]] = (used[reagent[1]] or 0) + step.crafts * reagent[2]
            end
        end
    end
    local back, fees, crafts = 0, 0, 0
    for _, step in ipairs(out) do
        if step.kind == "craft" then
            local r = step.recipe
            crafts = crafts + step.crafts
            local materials = 0
            for _, reagent in ipairs(r.reagents or {}) do
                local p = unitPrice(input, prices, reagent[1], { [r] = true }, 0)
                materials = materials + (p or 0) * reagent[2]
            end
            step.spend = math.floor(materials * step.crafts + 0.5)
            step.back = 0
            if r.sell and r.output then
                local made = step.crafts * (r.made or 1)
                step.back = math.floor((made - keeps[step]) * r.sell)
            end
            back = back + step.back
            step.cost = step.spend - step.back
            check()
        elseif step.kind == "make" then
            crafts = crafts + step.crafts
        else
            fees = fees + (step.cost or 0)
        end
    end
    return {
        steps = out, shopping = rows, spend = spend, back = back, fees = fees,
        total = spend - back + fees, unpriced = unpriced, reached = reached, stuck = reached < input.to,
        crafts = crafts,
    }
end

-- Rounds ------------------------------------------------------------------------------------------

function Plan.Run(input)
    local check = input.check or nothing
    -- Only recipes that can still give a point: past gray one never does again.
    local live = {}
    for _, r in ipairs(input.recipes or {}) do
        if r.gray > input.from + (input.skillBonus or 0) and r.yellow and (r.learned or r.learn) then live[#live + 1] = r end
    end
    local known = {}
    for _, r in ipairs(live) do if r.learned then known[r] = true end end
    local visited, prices = {}, {}
    local best, bestScore
    local phase = input.phase or nothing
    for _ = 1, ROUNDS do
        phase("choose")
        local route, reached = solveRoute(input, live, prices, known, visited)
        phase("value")
        local result = costRoute(input, route, reached, {})
        check()
        -- Score: the real cost, plus each merchant visited at its trip worth, less reach (a route that
        -- goes further always wins).
        local merchants = {}
        for _, row in ipairs(result.shopping) do
            local key = not row.craft and input.market.Seller and input.market.Seller(row.itemID)
            if key then merchants[key] = true end
        end
        local trips = 0
        for _ in pairs(merchants) do trips = trips + 1 end
        local learns = 0
        for _, step in ipairs(result.steps) do if step.kind == "learn" then learns = learns + 1 end end
        local score = result.total + trips * (input.tripWorth or 0) - result.reached * 1e9
            + result.crafts * (input.craftWorth or 0) + learns * (input.learnWorth or 0)
            + (result.unpriced and 1e8 or 0)
        result.trips, result.learns = trips, learns
        result.stops = trips + learns -- merchants to buy from and recipes to go and learn
        if best and score >= bestScore - 0.5 then break end
        best, bestScore = result, score
        -- Next round: what this route used counts as learned and visited, and each material is
        -- priced at what the route's whole amount costs, owned ones free.
        for _, step in ipairs(result.steps) do
            if step.kind == "craft" then known[step.recipe] = true end
        end
        visited = merchants
        prices = {}
        local need, alts = {}, {}
        for _, step in ipairs(result.steps) do
            if step.kind == "craft" or step.kind == "make" then
                for _, reagent in ipairs(step.recipe.reagents or {}) do
                    need[reagent[1]] = (need[reagent[1]] or 0) + reagent[2] * step.crafts
                    alts[reagent[1]] = reagent.alts
                end
            end
        end
        for id, n in pairs(need) do
            local have = (input.market.Have(id, alts[id]) or 0)
                + (input.market.Bank and input.market.Bank(id, alts[id]) or 0)
                + (input.market.Mail and input.market.Mail(id, alts[id]) or 0)
            local buy = math.max(0, n - have)
            -- What can't be priced stays unpriced (it used to become free here, and the next round
            -- then favoured recipes whose materials have no price).
            if buy == 0 then
                prices[id] = 0
            else
                local total = input.market.Cost(id, buy)
                if total then prices[id] = total / n end
            end
        end
    end
    return best
end
