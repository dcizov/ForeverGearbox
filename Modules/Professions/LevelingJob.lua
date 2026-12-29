-- Profession Leveling, the route job and the module's events (part of the ExtrasSkillUp module):
-- reads (LevelingRecipes.lua) and plans (LevelingPlan.lua) in a coroutine, at most BUDGET ms a frame;
-- keeps each profession's route; plans again when what it rests on moves; turns the module on and
-- off. See Leveling.lua's header for the whole.
local _, ns = ...
local SkillUp = ns.SkillUp
assert(SkillUp and SkillUp.Recipes and SkillUp.Price and ns.LevelingPlan,
    "LevelingJob.lua loads after Leveling.lua, LevelingPrices.lua, LevelingRecipes.lua and LevelingPlan.lua (ForeverGearbox.toc)")

local Kit = ns.Kit
local module = SkillUp.module
local replaced = SkillUp.replaced
local keepFor, memoized = SkillUp.KeepPerProfession, SkillUp.Memoized

local BUDGET = 3  -- ms of planning per frame (a slice runs on to the next pause, so keep under 5)
local SURE = 1.28 -- craft counts cover bad luck: enough for about 9 routes in 10 (z of 90%)
local FAST_CRAFT = 5 * 10000 -- Fastest: what one craft counts for, in copper (crafts outweigh gold)
local FAST_STOP = 25 * 10000 -- Fastest: what one more stop on the trip counts for

-- Each profession's last route, by ListKey, so switching back to a profession's tab shows its route
-- at once (then planned again behind it).
local shownRoutes = {}

-- The route job -----------------------------------------------------------------------------------

local function market()
    return {
        Unit = function(id) return SkillUp.Price(id) end,
        Cost = function(id, n) return SkillUp.Cost(id, n) end,
        Have = function(id, alts) return SkillUp.Have(id, alts) end,
        Bank = function(id, alts) return SkillUp.InBank(id, alts) end,
        Mail = function(id, alts) return SkillUp.InMail(id, alts) end,
        Seller = function(id)
            return memoized("seller", id, function(item)
                local _, source = SkillUp.Price(item)
                if source ~= "merchant" then return nil end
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
        -- (nor one with a material nobody sells any more, while another route can be bought)
        local gone = again and fresh and again.unpriced and not fresh.unpriced
        if again and fresh and not gone and again.reached >= fresh.reached then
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

ns.Test.LevelingJob = { PlanRoute = planRoute }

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
        if Kit.IsNumber(from) and Kit.IsNumber(to) and to > from and (to > skill) then
            local share = skill > from and (to - skill) / (to - from) or 1
            for itemID, count in pairs(step.items or {}) do
                left[itemID] = (left[itemID] or 0) + count * share
            end
        end
    end
    return left
end

local SALT_SHAKER = 19566 -- the spell of its use
local cooldownUsed = Kit.Coalesce(module, 1, function() SkillUp.OnRoute() end)

local job -- { co, line } while a plan is being made
local again = false -- asked to plan again while one was running
local stepTimer = Kit.Timer(module)
-- The game's precise clock in ms (not debugprofilestop: any addon can reset that one).
local function clock()
    return GetTimePreciseSec() * 1000
end
local sliceStart = 0

local function yieldIfOverBudget()
    if coroutine.running() and clock() - sliceStart > BUDGET then coroutine.yield() end
end

local function routeJob()
    local gen = SkillUp.Generation()
    SkillUp.Pass(function()
        SkillUp.ReadOvertime()
        phase = "read"
        local list, makers, line, skill, most = SkillUp.Recipes(yieldIfOverBudget)
        if not (list and skill and most) then
            SkillUp.route = nil
            return
        end
        local target = SkillUp.Target(line, skill, most)
        local key = SkillUp.ReadKey()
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
            route.result, route.saving, route.kept, input = planRoute(list, makers, line, skill, most, target, yieldIfOverBudget)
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
            SkillUp.OnRoute()
            route.other = planOther(input, not SkillUp.Fastest())
            route.comparing = nil
        end
    end)
end

-- What a finished route depends on in the bags: the counts of what it buys or uses and of the recipe
-- and rank items it learns from. A bag change re-plans only when one of these moved (looting cloth
-- for another profession, or selling junk, doesn't). Kept on each route (route.watched): the bags can move
-- while another profession's is shown.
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
    route.watched = {}
    for itemID in pairs(watchedItems(route)) do route.watched[itemID] = SkillUp.Have(itemID) end
end
local function bagsMoved(route)
    for itemID, count in pairs(route.watched or {}) do
        if SkillUp.Have(itemID) ~= count then return true end
    end
    return false
end


local function runSlice()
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
        SkillUp.OnRoute()
        Kit.Report(err)
        return
    end
    if coroutine.status(job.co) == "dead" then
        job = nil
        SkillUp.readFailed = nil
        SkillUp.readDone = true
        -- Shown before planning again too: that one may find nothing left to do.
        if SkillUp.route then SkillUp.route.planning = nil end
        SkillUp.OnRoute()
        if again then
            again = false
            SkillUp.Replan(true)
        end
    else
        stepTimer:Start(0, runSlice)
    end
end

-- Whether a route is wanted now: the window shows a profession that gives skill, and the panel or
-- the list's marks use it.
local function planningWanted()
    local frame = _G.ProfessionsFrame
    return replaced.Running() and frame and frame:IsShown() and SkillUp.ListHasSkillUps()
        and (module.db.panelShown or module.db.listMark)
end

-- Plans the route again: at once (the first slice now) or after a short quiet spell.
local replanSoon, replanCancel
local current -- below, with the events that use it
-- Back on a profession planned before: its last route at once, before any waiting; the new one is
-- planned behind it. (Shown only once the re-plan started, it came up to 1.5 s late: the window's
-- list updates during a tab switch keep putting the re-plan off.)
local function showKept()
    if not planningWanted() then return end
    local ok, key = pcall(SkillUp.ListKey) -- a failing list is the job's to report, not this call's
    local shown = ok and key and shownRoutes[key]
    if shown and SkillUp.route ~= shown and shown.result then
        if bagsMoved(shown) then SkillUp.Forget() end -- while another profession's was shown
        SkillUp.route = shown
        SkillUp.OnRoute()
    end
end

-- The shown route needs no planning: made since the last change, for this list, skill and target.
local function upToDate()
    local route = SkillUp.route
    if not (route and route.result and planningWanted()) then return false end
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
    if not planningWanted() then return end
    if job then again = true return end
    -- "Planning…" only while there is nothing to show yet: a quiet re-plan (bags, prices) keeps the
    -- route on screen until the new one is in, and the panel isn't redrawn for it.
    if SkillUp.route and not SkillUp.route.result and not SkillUp.route.planning then
        SkillUp.route.planning = true
        SkillUp.OnRoute()
    end
    job = { co = coroutine.create(routeJob) }
    runSlice()
end
replanSoon, replanCancel = Kit.Debounce(module, 0.3, 1.5, function() SkillUp.Replan(true) end)

-- While crafting: a craft changes the bags and the skill every few seconds. The route is planned
-- again once crafting has stopped for a moment, not after each craft;
-- the panel's counts still follow the bags meanwhile.
local QUIET = 3
local quietTimer = Kit.Timer(module)
local function isCasting()
    return UnitCastingInfo("player") or UnitChannelInfo("player")
end
local function whenQuiet()
    quietTimer:Start(QUIET, function()
        if isCasting() then return whenQuiet() end
        SkillUp.Replan(true)
    end)
end

-- What the last route still has to buy right now: itemID -> count; nil when nothing.
function SkillUp.RouteWanted()
    if not replaced.Running() then return nil end
    local total, alts = {}, {}
    for line, entry in pairs(module.db.routeNeed) do
        -- (The old shape, itemID -> { want }, is skipped: the next plan replaces it.)
        if Kit.IsNumber(line) and type(entry) == "table" and type(entry.steps) == "table" then
            -- A profession without a skill (dropped, or not known yet after login) wants nothing now.
            local skill = SkillUp.Skill(line)
            for itemID, n in pairs(skill and needLeft(entry, skill) or {}) do
                total[itemID] = (total[itemID] or 0) + n
                alts[itemID] = alts[itemID] or (type(entry.alts) == "table" and entry.alts[itemID]) or nil
            end
        end
    end
    local wantedNow, any = {}, false
    for itemID, n in pairs(total) do
        local short = math.ceil(n - 1e-9) - SkillUp.Have(itemID, alts[itemID])
            - SkillUp.InBank(itemID, alts[itemID]) - SkillUp.InMail(itemID, alts[itemID])
        if short > 0 then wantedNow[itemID], any = short, true end
    end
    return any and wantedNow or nil
end

function SkillUp.Running() return replaced.Running() end

-- On and off --------------------------------------------------------------------------------------

-- Whether the shown route is still the open profession's at its skill and cap: nothing to plan.
function current()
    local route = SkillUp.route
    if not (route and route.gen == SkillUp.Generation() and route.key and route.key == SkillUp.ListKey()) then
        return false
    end
    local skill, most = SkillUp.Skill(route.line)
    return skill == route.skill and most == route.most
end
SkillUp.Current = current

-- Blizzard_Professions loaded, the window opened or its list changed: plan when what is shown isn't
-- current. TRADE_SKILL_LIST_UPDATE comes often while the window is open (picking recipes, filters,
-- searching); current() plans only when another profession is open, the list grew (SkillUp.ListKey)
-- or the skill moved.
local function professionsLoaded()
    if not SkillUp.Attached() then SkillUp.Attach() end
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
    SkillUp.OnRoute()
    if not SkillUp.route then return end
    -- A recipe item or a rank book that turned up (or went) changes what learning costs.
    if bagsMoved(SkillUp.route) then
        SkillUp.Forget()
        whenQuiet()
    end
end

-- New prices: drop the recipe read (learning costs use them) and plan again; while Check Prices is
-- asking the auction house, once it has finished.
local pricesPending = false
function SkillUp.PricesChanged()
    if not replaced.Running() then return end
    SkillUp.Forget()
    if SkillUp.Check.Running() then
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
local itemInfoSoon = Kit.Debounce(module, 1, 5, function()
    if itemInfoArrived then
        itemInfoArrived = false
        SkillUp.Forget()
        SkillUp.Replan()
    end
end)

-- GET_ITEM_INFO_RECEIVED: plans again only for an item the plan asked for that has now loaded; one
-- that fails to load is dropped, so it can't keep the route re-planning.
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

local spellInfoSoon = Kit.Debounce(module, 1, 5, function()
    if SkillUp.spellsMissing then
        SkillUp.spellsMissing = nil
        SkillUp.Forget()
        SkillUp.Replan()
    end
end)

-- Auctionator's scan finished: plan with its new prices (once registered, it can't be undone).
local function pricesChanged() SkillUp.PricesChanged() end

module.OnEnable = function(self)
    if not replaced.Enable() then return end
    SkillUp.PruneListings()
    SkillUp.ReadOvertime()
    self:On("ADDON_LOADED", function(_, name) if name == "Blizzard_Professions" then professionsLoaded() end end)
    self:On("TRADE_SKILL_SHOW", professionsLoaded)
    self:On("TRADE_SKILL_LIST_UPDATE", professionsLoaded)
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
        if SkillUp.namesMissing then
            SkillUp.namesMissing = nil
            SkillUp.OnRoute()
        end
    end)
    self:On("TRAIT_CONFIG_UPDATED", function()
        if SkillUp.ReadOvertime() then SkillUp.Forget(); SkillUp.Replan() end
    end)
    self:On("TRADE_SKILL_CLOSE", function() SkillUp.HidePanel() end)
    -- A transmute, Mooncloth or the Salt Shaker used: the panel's "ready" line goes. A moment later, once
    -- the cooldown has arrived.
    self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", { "player" }, function(_, _, _, spellID)
        if Kit.IsNumber(spellID) and (ns.RecipeCooldowns[spellID] or spellID == SALT_SHAKER) then cooldownUsed() end
    end)
    self:On("MERCHANT_SHOW", SkillUp.LearnMerchant)
    self:On("TRAINER_SHOW", SkillUp.LearnTrainer)
    self:On("TRAINER_UPDATE", SkillUp.LearnTrainer)
    self:On("COMMODITY_SEARCH_RESULTS_UPDATED", SkillUp.OnCommodityResults)
    self:On("ITEM_SEARCH_RESULTS_UPDATED", SkillUp.OnItemResults)
    ns.Auctionator.OnPrices(pricesChanged)
    SkillUp.TripListen(self)
    SkillUp.Check.Listen(self)
    professionsLoaded()
end

module.OnDisable = function()
    replaced.Stop()
    job, again = nil, false
    SkillUp.EndPass() -- a pass cut off mid-way would keep its memo for good
    SkillUp.Forget()
    pricesPending, SkillUp.infoMissing, SkillUp.spellsMissing = false, nil, nil
    itemInfoArrived = false
    SkillUp.route = nil
    wipe(shownRoutes) -- SkillUp.Forget dropped the recipe reads
    SkillUp.Check.Stop()
    -- The trip ends: the pin stays on the map as it is, but is no longer kept or moved on.
    SkillUp.StopFollowing()
    SkillUp.HidePanel()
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
    SkillUp.OnRoute()
end
