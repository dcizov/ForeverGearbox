-- Profession Leveling, reading the game (part of the ExtrasSkillUp module): each recipe's levels
-- and chance, the open profession's recipes and their materials (kept per profession and list size:
-- the costly part of a plan), what an unknown recipe costs to learn, the rank steps, the target, and
-- the recipes left out. SkillUp.Forget drops the read when what it holds may have moved.
local _, ns = ...
local SkillUp = ns.SkillUp
assert(SkillUp, "LevelingRecipes.lua loads after Leveling.lua (ForeverGearbox.toc)")

local Kit = ns.Kit
local module = SkillUp.module
local memoized = SkillUp.Memoized

local RANK_STEP = 75
local ENCHANTING = 333 -- its skill line

local function T() return C_TradeSkillUI end

-- Levels and chance ---------------------------------------------------------------------------------

-- { yellow, gray, skillLine } of a recipe, or nil.
function SkillUp.Levels(info)
    if type(info) ~= "table" then return nil end
    local own = Kit.IsNumber(info.recipeID) and ns.RecipeSources[info.recipeID]
    if not own then return nil end
    local levels = { yellow = own[3], gray = own[4], skillLine = own[1] }
    if Kit.IsNumber(info.maxTrivialLevel) and info.maxTrivialLevel > 0 then levels.gray = info.maxTrivialLevel end
    levels.yellow = math.min(levels.yellow, levels.gray)
    return levels
end

-- Working Overtime (Legacy professions tree, node 110290, 5 ranks): each rank raises a yellow or
-- green chance by 4% of itself (players' logs; not confirmed by the game).
local OVERTIME_NODE, OVERTIME_PER_RANK = 110290, 0.04
local overtimeRank = 0
function SkillUp.ReadOvertime()
    local rank = 0
    local config = C_Traits.GetConfigIDByTreeID(Constants.LegacyConsts.LEGACY_TREE_PROFESSIONS_ID)
    local info = Kit.IsNumber(config) and C_Traits.GetNodeInfo(config, OVERTIME_NODE)
    local r = type(info) == "table" and (info.activeRank or info.currentRank)
    if Kit.IsNumber(r) then rank = math.max(0, math.min(r, 5)) end
    local changed = rank ~= overtimeRank
    overtimeRank = rank
    return changed
end
function SkillUp.Bonus() return 1 + overtimeRank * OVERTIME_PER_RANK end
function SkillUp.Chance(levels, skill, line)
    return ns.LevelingPlan.Chance(levels, skill + SkillUp.SkillBonus(line), SkillUp.Bonus())
end

-- Skill and the rank's most for a skill line, as the game reads them.
function SkillUp.Skill(line)
    if not Kit.IsNumber(line) then return nil end
    local t = T()
    local game = t and t.GetProfessionInfoBySkillLineID and t.GetProfessionInfoBySkillLineID(line)
    if game and Kit.IsNumber(game.skillLevel) and game.skillLevel > 0 then
        return game.skillLevel, Kit.IsNumber(game.maxSkillLevel) and game.maxSkillLevel or nil
    end
    -- That one can answer 0 until the profession's window was opened: the professions book then uses these.
    for _, index in pairs({ GetProfessions() }) do
        local _, _, rank, most, _, _, skillLine = GetProfessionInfo(index)
        if skillLine == line and Kit.IsNumber(rank) and rank > 0 then return rank, Kit.IsNumber(most) and most or nil end
    end
end

-- What racial and gear bonuses add to a profession's skill (a gnome's +15 Engineering): recipes turn
-- yellow and gray, and can be learned, by the skill with the bonus; the route's from, to and caps stay
-- the window's skill. The game's skillModifier.
function SkillUp.SkillBonus(line)
    if not Kit.IsNumber(line) then return 0 end
    local t = T()
    local game = t and t.GetProfessionInfoBySkillLineID and t.GetProfessionInfoBySkillLineID(line)
    local mod = type(game) == "table" and game.skillModifier
    return Kit.IsNumber(mod) and mod > 0 and mod or 0
end

-- The open profession's name, for texts ("Leatherworking").
function SkillUp.ProfessionName(line)
    local t = T()
    local info = t and t.GetProfessionInfoBySkillLineID and Kit.IsNumber(line) and t.GetProfessionInfoBySkillLineID(line)
    return info and Kit.IsText(info.professionName, true) and info.professionName or nil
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
function SkillUp.Schematic(id) return memoized("schematic", id, readSchematic, id) end
function SkillUp.RecipeInfo(id) return memoized("info", id, readInfo, id) end

-- Required materials { { itemID, count, alts }, ... } as Blizzard's recipe form lists them: required
-- slots not hidden from the form, Basic, or a required Modifying slot; variableQuantities wins.
local function readReagents(id)
    local schematic = SkillUp.Schematic(id)
    if not schematic then return nil end
    local basic, modifying = Enum.CraftingReagentType.Basic, Enum.CraftingReagentType.Modifying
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
function SkillUp.Reagents(id) return memoized("reagents", id, readReagents, id) end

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
function SkillUp.Output(id) return memoized("output", id, readOutput, id) end

-- What crafting may use: bags and the banks crafting draws from (as Blizzard's reagent slots count).
local function reagentCount(id)
    return ItemUtil.GetCraftingReagentCount(id, false)
end

function SkillUp.Have(itemID, alts)
    local total = 0
    for _, id in ipairs(alts and #alts > 0 and alts or { itemID }) do
        local n = reagentCount(id)
        if Kit.IsNumber(n) then total = total + n end
    end
    return total
end

-- How many of an item, or of any of its alternatives, lie in your bank beyond what crafting may use.
-- Forever crafts from the bags only (ReagentsFromBankAllowed() is false), so this is the whole bank
-- there; counted as far as the client knows the bank.
function SkillUp.InBank(itemID, alts)
    local total = 0
    for _, id in ipairs(alts and #alts > 0 and alts or { itemID }) do
        local all, usable = C_Item.GetItemCount(id, true, false, true, false), reagentCount(id)
        if Kit.IsNumber(all) and Kit.IsNumber(usable) and all > usable then total = total + all - usable end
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

-- The ranks between the cap `most` and `target`: { cap, learn, cost, level, item?, quest? }.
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

-- The targets the panel offers: every 25 past the skill, up to 300 where the ranks are known.
function SkillUp.Targets(line, skill, most)
    local top = CRAFTING[line] and 300 or most
    local list = {}
    for t = (math.floor(skill / 25) + 1) * 25, top - 1, 25 do list[#list + 1] = t end
    if top > skill then list[#list + 1] = top end
    return list
end

-- The target: the one picked, else the rank's most (the next rank's once it can be learned).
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
    SkillUp.PlanAgain(line)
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
ns.Test.LevelingRecipes = { LearnSkill = learnSkill }

-- Whether you can learn it at all: some plans ask for a specialization (Dragonscale Leatherworking).
-- `asked`: what a trainer asked for it, once seen there.
local function specMissing(id, asked)
    local spec = asked or ns.RecipeSpecs[id]
    return spec ~= nil and not C_SpellBook.IsSpellKnown(spec)
end

local function learnFor(id, name)
    local trained = Kit.IsText(name) and module.db.trained[name]
    if specMissing(id, trained and trained[3]) then return nil end
    if trained then return { cost = trained[1] or 0, skill = trained[2] or 0, kind = "trainer" } end
    local src = ns.RecipeSources[id]
    -- A recipe item already in the bags costs nothing more (it only has to be used).
    for i = 5, #(src or {}) do
        if SkillUp.InBags(src[i]) > 0 then
            local plan = module.db.recipePlans[name]
            return { cost = 0, skill = plan and plan[2] or learnSkill(src), kind = "held", item = src[i] }
        end
    end
    if module.db.plans then
        local plan = Kit.IsText(name) and module.db.recipePlans[name]
        if plan and not SkillUp.OutOfReach(plan[3]) then return { cost = plan[1] or 0, skill = plan[2] or 0, kind = "merchant", item = plan[3] } end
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
        for _, field in ipairs({ "reagents", "output", "sell" }) do
            local _ = entry[field] -- read now: the route will
        end
    end
    return entry
end

-- The planner's recipes for the open profession: list, makers (item -> learned recipe), skill line,
-- skill and the rank's most; nil when the window shows nothing that gives skill. `yield` is called
-- between recipes so the job can spread over frames.
-- The recipe read is the costly part of a plan (every recipe's info and materials, and the generated
-- table's for the ones the list doesn't hold), and it rarely changes: it is kept per open profession
-- and list size, and SkillUp.Forget drops it when what it holds may have moved (a recipe learned, a
-- trainer or merchant seen, prices, item info that came late, an option).
local recipeCache
-- Each profession's last recipe read and route, by ListKey, so switching back to a profession's tab
-- shows its route at once (then planned again behind it) instead of reading and planning from
-- nothing. One entry per profession: a new list for it (a recipe learned) replaces the old.
local reads = {}
local function professionOf(key) return key and key:match("^(.-):") end
local function keepFor(store, key, value)
    local prof = professionOf(key)
    for k in pairs(store) do if professionOf(k) == prof then store[k] = nil end end
    store[key] = value
end
-- Keeps value under key (a ListKey), dropping what store held for the same profession.
SkillUp.KeepPerProfession = keepFor

-- The count SkillUp.Forget and the left-out recipes raise: a route made at another is stale.
function SkillUp.Generation() return generation end
-- The ListKey of the recipes last read, or nil.
local readKey
function SkillUp.ReadKey() return readKey end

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
    local read = recipeCache
    if not read then
        local gen = generation
        local list, makers, line = readRecipes(yield)
        read = list and { key = key, list = list, makers = makers, line = line } or nil
        -- Something it holds changed while it was being read (over several frames): good for this plan,
        -- which is made again, but not kept.
        if gen == generation then
            recipeCache = read
            if read and key then keepFor(reads, key, read) end
        end
    end
    readKey = read and read.key or nil
    if not read then return nil end
    local skill, most = SkillUp.Skill(read.line)
    return read.list, read.makers, read.line, skill, most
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
            -- A cooldown of an hour or more (transmutes, Mooncloth): no way to gain skill, nor to make
            -- the many of a material a route needs.
            local slow = ns.RecipeCooldowns[id] ~= nil
            local key = info.name .. (info.learned and "+" or "-")
            if not slow and (info.learned or learn) and not seen[key] then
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
    for id, row in pairs(ns.RecipeSources) do
        if row[1] == line and not listed[id] and not ns.RecipeCooldowns[id] then
            local name = C_Spell.GetSpellName(id)
            -- A recipe spell the client hasn't loaded yet has no name: the first route after login
            -- then had no recipes to learn at all ("No recipe you can get…" until opened again). Ask
            -- for it; SPELL_DATA_LOAD_RESULT plans again (SkillUp.spellsMissing, its own flag: spells
            -- load all the time).
            -- Each spell is asked for once a session, so one the client never has can't plan again and again.
            if not spellAsked[id] and (not Kit.IsText(name) or (not C_Spell.IsSpellDataCached(id))) then
                spellAsked[id] = true
                SkillUp.spellsMissing = true
                C_Spell.RequestLoadSpellData(id)
            end
            local learn = Kit.IsText(name) and not learnedNames[name] and learnFor(id, name)
            -- GetRecipeSchematic answers a table for any spell: a recipe counts only with materials
            -- and something it makes (an enchant makes no item).
            local reagents = learn and SkillUp.Reagents(id)
            if learn and not seen[name .. "-"] and reagents and #reagents > 0 and (line == ENCHANTING or SkillUp.Output(id)) then
                seen[name .. "-"] = true
                local info = { name = name, learned = false, icon = C_Spell.GetSpellTexture(id) }
                list[#list + 1] = entryFor(id, info, { yellow = row[3], gray = row[4] }, learn, skill)
            end
            yield()
        end
    end
    return list, makers, line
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
            local src = ns.RecipeSources[r.id]
            for i = 5, #(src or {}) do uses[src[i]] = true end
        end
        recipeCache.uses = uses
    end
    return recipeCache.uses[itemID] and true or false
end
