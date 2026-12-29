-- Profession Leveling: which recipes, merchants and places a route may count on. Recipes with a long
-- cooldown or another specialization, enchants (they make no item), merchants with little in stock,
-- places only the other side can use, what one character keeps from another, and the order of crafts.
local SkillUp = ns.SkillUp
local Plan = ns.LevelingPlan
local su = GB.modules.ExtrasSkillUp

-- The recipes read from the game ------------------------------------------------------------------

local saved = { T = C_TradeSkillUI, name = C_Spell.GetSpellName, known = C_SpellBook.IsSpellKnown, vendor = su.db.vendor,
  shops = su.db.shops, trainers = su.db.trainerSpots, auctions = su.db.auctionSpots, listings = su.db.listings,
  side = UnitFactionGroup, npc = UnitGUID, unitName = UnitName, items = VENDOR, price = ns.Auctionator.Price }
local LINE, KNOWN = 165, {} -- the open profession; spells the player has
local listed = {}           -- recipe ID -> learned, what the window lists
C_TradeSkillUI = setmetatable({
  GetBaseProfessionInfo = function() return { professionID = LINE } end,
  GetAllRecipeIDs = function() local out = {} for id in pairs(listed) do out[#out + 1] = id end return out end,
  GetRecipeInfo = function(id) if listed[id] ~= nil then return { recipeID = id, name = "Recipe " .. id, learned = listed[id], icon = 1 } end end,
  GetProfessionInfoBySkillLineID = function(line) if line == LINE then return { skillLevel = 240, maxSkillLevel = 300 } end end,
  GetRecipeSchematic = function(id)
    return { outputItemID = LINE ~= 333 and 700000 + id or nil, quantityMin = 1, quantityMax = 1,
      reagentSlotSchematics = id == 13262 and {} or { { required = true, reagentType = Enum.CraftingReagentType.Basic, quantityRequired = 1, reagents = { { itemID = 2589 } } } } }
  end,
}, { __index = saved.T })
C_Spell.GetSpellName = function(id) return "Recipe " .. id end
C_SpellBook.IsSpellKnown = function(id) return KNOWN[id] == true end

-- The recipes the planner gets: recipe ID -> its entry.
local function read(line, list)
  LINE, listed = line, list
  SkillUp.Forget()
  local out, all, makers = {}, SkillUp.Recipes()
  for _, r in ipairs(all or {}) do out[r.id] = r end
  return out, makers
end

-- Arcanite takes two days a craft, Mooncloth four: no way to level, learned or not, nor to make a material.
local got, makers = read(171, { [17187] = true, [2329] = true })
check(got[2329] and not got[17187] and not makers[700000 + 17187] and makers[700000 + 2329],
  "leveling sources: a learned recipe with a long cooldown is no step and makes no material")
su.db.vendor = { [14526] = 100, [2406] = 100 }
got = read(197, { [2387] = true })
check(got[2387] and not got[18560], "leveling sources: nor is one learned for the route (Mooncloth)")

-- Enchants make no item; the ones not learned yet still count.
got = read(333, { [7418] = true })
check(got[7418] and got[7420] and got[7420].learn and got[7420].learn.kind == "trainer", "leveling sources: an enchant not learned yet can be learned for the route")
check(not got[13262], "leveling sources: Disenchant, without materials, is no recipe")

-- A plan only another specialization can use (Green Dragonscale Leggings: Dragonscale Leatherworking).
local plan, spec
for id, ability in pairs(ns.RecipeSpecs or {}) do
  if ns.RecipeSources[id][1] == 165 and ns.RecipeSources[id][3] < 280 then plan, spec = id, ability break end
end
su.db.vendor = plan and { [ns.RecipeSources[plan][5]] = 100 } or {}
got = read(165, { [2149] = true })
check(plan and not got[plan], "leveling sources: a plan for a specialization you don't have is not learned")
KNOWN[spec or 0] = true
got = read(165, { [2149] = true })
check(plan and got[plan], "leveling sources: with the specialization it is")
KNOWN = {}
got = read(165, { [2149] = true, [plan or 0] = true })
check(got[plan or 0], "leveling sources: one you have learned already always counts")
do -- a plan seen at a merchant this character can't buy from
  local id, item
  for spell, row in pairs(ns.RecipeSources) do
    if row[1] == 165 and row[5] and not ns.RecipeSpecs[spell] and not ns.RecipeCooldowns[spell] then id, item = spell, row[5] break end
  end
  local plans = su.db.recipePlans
  su.db.vendor, su.db.shops, su.db.recipePlans = {}, {}, { ["Recipe " .. id] = { 100, 1, item } }
  got = read(165, { [2149] = true })
  check(got[id] and got[id].learn.kind == "merchant", "leveling sources: a plan seen at a merchant can be bought")
  su.db.shops = { [1] = { name = "Theirs", mapID = 1, x = 0, y = 0, items = { [item] = true }, sides = { Nobody = true } } }
  got = read(165, { [2149] = true })
  check(not got[id], "leveling sources: not when only the other side's merchant sells it")
  su.db.recipePlans = plans
end
do -- something changed while the recipes were being read: that read is not kept
  local info, reads, forget = C_TradeSkillUI.GetRecipeInfo, 0, true
  C_TradeSkillUI.GetRecipeInfo = function(id)
    reads = reads + 1
    if forget then forget = false; SkillUp.Forget() end
    return info(id)
  end
  SkillUp.Forget()
  local list = SkillUp.Recipes()
  check(list and #list > 0 and SkillUp.ReadKey() == SkillUp.ListKey(), "leveling sources: a read overtaken by a change still serves its plan")
  reads = 0; SkillUp.Recipes()
  check(reads > 0, "leveling sources: but the next plan reads again")
  reads = 0; SkillUp.Recipes()
  check(reads == 0, "leveling sources: an undisturbed read is kept")
  C_TradeSkillUI.GetRecipeInfo = info
end
C_TradeSkillUI, C_Spell.GetSpellName, C_SpellBook.IsSpellKnown = saved.T, saved.name, saved.known
SkillUp.Forget()

-- Merchants ---------------------------------------------------------------------------------------

-- A flat world, you at 0, 0 (as in leveling_trip.lua).
C_Map = C_Map or {}
C_Map.GetBestMapForUnit = function() return 1 end
C_Map.GetPlayerMapPosition = function() return { x = 0, y = 0 } end
C_Map.GetWorldPosFromMapPos = function(mapID, v) return 1, { x = mapID * 1000 + v.x * 1000, y = v.y * 1000 } end
C_Map.GetMapInfo = function(mapID) return { name = "Zone" .. mapID } end
function CreateVector2D(x, y) return { x = x, y = y } end
ns.Test.LevelingTrip.ForgetPlaces()
su.db.vendor, su.db.shops = {}, {}
local NPC = 501
UnitGUID = function() return "Creature-0-0-0-0-" .. NPC .. "-0" end
UnitName = function() return "Npc" .. NPC end
VENDOR = { { id = 9101, price = 50, stack = 1, max = 5 }, { id = 9102, price = 60, stack = 1, max = 5, left = 2 },
  { id = 9103, price = 70, stack = 1, max = 5, currency = true } }
SkillUp.LearnMerchant()
check(su.db.vendor[9101] == 50 and SkillUp.KnownSeller(9101), "leveling sources: a merchant with plenty of it is a source")
check(su.db.vendor[9102] == nil and not SkillUp.KnownSeller(9102), "leveling sources: one with 2 in stock is none")
check(su.db.vendor[9103] == nil and not SkillUp.KnownSeller(9103), "leveling sources: nor one that takes another currency")
do -- Auctionator remembers merchants' prices too, whatever their stock
  local vendorPrice = ns.Auctionator.VendorPrice
  ns.Auctionator.VendorPrice = function() return 60 end
  check(SkillUp.MerchantPrice(9102) == nil and SkillUp.MerchantPrice(9109) == 60,
    "leveling sources: no merchant price where only a few were seen; one from a merchant never met counts")
  ns.Auctionator.VendorPrice = vendorPrice
end
NPC, VENDOR = 502, { { id = 9102, price = 60, stack = 1, max = 5 } }
SkillUp.LearnMerchant()
NPC, VENDOR = 501, { { id = 9102, price = 40, stack = 1, max = 5, left = 1 } }
SkillUp.LearnMerchant()
check(su.db.vendor[9102] == 60 and SkillUp.KnownSeller(9102), "leveling sources: the price of the merchant with plenty stays")

-- The other side's places: met by a character there, no use to this one.
do
  local SIDE = "Horde"
  UnitFactionGroup = function() return SIDE end
  su.db.shops, su.db.trainerSpots, su.db.auctionSpots = {}, {}, {}
  NPC, VENDOR = 503, { { id = 9104, price = 10, stack = 1, max = 5 } }
  fire("MERCHANT_SHOW")
  local here = SkillUp.NearestMerchant(9104)
  SIDE = "Alliance"
  check(here and here.npcID == 503 and SkillUp.NearestMerchant(9104) == nil and not SkillUp.KnownSeller(9104),
    "leveling sources: a merchant met on the other side is no stop")
  check(su.db.vendor[9104] == 10 and SkillUp.MerchantPrice(9104) == nil, "leveling sources: nor is its price one to plan with")
  fire("MERCHANT_SHOW")
  check(SkillUp.NearestMerchant(9104) ~= nil, "leveling sources: one met on both sides is")
  SIDE = "Horde"
  check(SkillUp.NearestMerchant(9104) ~= nil, "leveling sources: and still for the first")
  local houses = ns.AuctionHouses
  ns.AuctionHouses = {}
  NPC = 504; fire("AUCTION_HOUSE_SHOW")
  local mine = SkillUp.NearestAuction()
  SIDE = "Alliance"
  check(mine and SkillUp.NearestAuction() == nil, "leveling sources: the other side's auction house neither")
  ns.AuctionHouses = houses
  su.db.trainerSpots = { [505] = { name = "T", mapID = 1, x = 0, y = 0, profession = "Tailoring", sides = { Horde = true } },
    [506] = { name = "Old", mapID = 1, x = 0.5, y = 0, profession = "Tailoring" } }
  local t = SkillUp.NearestTrainer({ Tailoring = true }, 197)
  check(t and t.name == "Old", "leveling sources: nor its trainer; a place saved without its side still counts")
end
UnitFactionGroup, UnitGUID, UnitName, VENDOR = saved.side, saved.npc, saved.unitName, saved.items
fire("AUCTION_HOUSE_CLOSED"); fire("MERCHANT_CLOSED"); runTimers()

-- One character's route is not another's --------------------------------------------------------------

do
  local mine, info = ns.CharDB().modules, C_TradeSkillUI.GetProfessionInfoBySkillLineID
  C_TradeSkillUI.GetProfessionInfoBySkillLineID = function() return { skillLevel = 1, maxSkillLevel = 75 } end
  su.db.targets[197] = 150; su.db.routeNeed[197] = { steps = { { from = 1, to = 2, items = { [9105] = 4 } } } }
  check(SkillUp.RouteWanted() ~= nil, "leveling sources: the route's wants")
  ns.CharDB().modules = {}
  check(su.db.targets[197] == nil and SkillUp.RouteWanted() == nil, "leveling sources: another character has neither the target nor the wants")
  ns.CharDB().modules = mine
  C_TradeSkillUI.GetProfessionInfoBySkillLineID = function() return { skillLevel = 0, maxSkillLevel = 0 } end
  check(SkillUp.RouteWanted() == nil, "leveling sources: a profession you no longer have wants nothing")
  local list, one = GetProfessions, GetProfessionInfo
  GetProfessions = function() return nil, 7 end
  GetProfessionInfo = function(i) return "Tailoring", 1, 1, 75, 1, 1, i == 7 and 197 or 0 end
  check(SkillUp.RouteWanted() ~= nil and select(2, SkillUp.Skill(197)) == 75,
    "leveling sources: one whose window wasn't opened yet does, by the professions book's skill")
  GetProfessions, GetProfessionInfo = list, one
  C_TradeSkillUI.GetProfessionInfoBySkillLineID = info
  su.db.targets[197], su.db.routeNeed[197] = nil, nil
end

-- Nothing listed ---------------------------------------------------------------------------------------

do
  su.db.listings = {}
  ns.Auctionator.Price = function() return 100, time() end
  check(SkillUp.AuctionPrice(9106) ~= nil, "leveling sources: the scan's price")
  su.db.listings[9106] = { seenAt = time() }
  check(SkillUp.AuctionPrice(9106) == nil and SkillUp.Cost(9106, 3) == nil, "leveling sources: none once a search found nothing listed")
  su.db.listings[9106].seenAt = time() - 2 * 3600
  check(SkillUp.AuctionPrice(9106) ~= nil, "leveling sources: two hours later the scan's price counts again")
  ns.Auctionator.Price = saved.price
end
su.db.vendor, su.db.shops, su.db.trainerSpots, su.db.auctionSpots, su.db.listings =
  saved.vendor, saved.shops, saved.trainers, saved.auctions, saved.listings

-- The order of crafts -------------------------------------------------------------------------------------

-- Early uses item 50 up to 10, Maker makes it from 10 on: the first ones can't come out of the second.
do
  local prices = { [50] = 100, [51] = 1 }
  local market = { Unit = function(id) return prices[id] end, Cost = function(id, n) return prices[id] and prices[id] * n end,
    Have = function() return 0 end }
  local early = { id = 1, name = "Early", yellow = 10, gray = 10, learned = true, reagents = { { 50, 1 } }, output = 60, sell = 1 }
  local maker = { id = 2, name = "Maker", yellow = 20, gray = 20, learn = { cost = 0, skill = 10, kind = "trainer" }, reagents = { { 51, 1 } }, output = 50, sell = 30 }
  local late = { id = 3, name = "Late", yellow = 30, gray = 30, learn = { cost = 0, skill = 20, kind = "trainer" }, reagents = { { 50, 1 } }, output = 61 }
  local function bought(r, id) for _, row in ipairs(r.shopping) do if row.itemID == id then return row.missing end end return 0 end
  local r = Plan.Run({ from = 0, to = 20, recipes = { early, maker }, market = market })
  check(bought(r, 50) == 10, "leveling sources: what a later step makes is still bought for an earlier one (" .. bought(r, 50) .. ")")
  check(r.back == 10 + 300, "leveling sources: and what comes out later is sold (" .. r.back .. ")")
  r = Plan.Run({ from = 10, to = 30, recipes = { maker, late }, market = market })
  check(bought(r, 50) == 0 and r.back == 0, "leveling sources: what an earlier step makes is used, not bought nor sold")
end

-- A kept route with a material no one sells any more gives way to one that can be bought.
do
  local kept, list = su.db.keptRoutes[4243], {
    { id = 1, name = "Gone", yellow = 20, gray = 20, learned = true, reagents = { { 9107, 1 } } },
    { id = 2, name = "Sold", yellow = 20, gray = 20, learned = true, reagents = { { 9108, 1 } } } }
  su.db.vendor[9108] = 5
  su.db.keptRoutes[4243] = { target = 20, ids = { 1 } }
  local result, _, wasKept = ns.Test.LevelingJob.PlanRoute(list, {}, 4243, 10, 75, 20, function() end)
  check(result.steps[1].recipe.name == "Sold" and not wasKept, "leveling sources: a kept route without a price gives way to one with")
  su.db.vendor[9108], su.db.keptRoutes[4243] = nil, kept
end

-- The extras beside the route -----------------------------------------------------------------------

-- A small stock: no source for the route, but the material's tooltip says where some was seen.
do
  local keep = { shops = su.db.shops, npc = UnitGUID, name = UnitName, items = VENDOR, side = UnitFactionGroup, add = GameTooltip.AddDoubleLine }
  local side, npcID = "Horde", 601
  UnitFactionGroup = function() return side end
  UnitGUID = function() return "Creature-0-0-0-0-" .. npcID .. "-0" end
  UnitName = function() return "Npc" .. npcID end
  su.db.shops = {}
  VENDOR = { { id = 9201, price = 80, stack = 2, max = 5, left = 3 }, { id = 9202, price = 80, stack = 1, max = 5, left = 0 },
    { id = 9203, price = 80, stack = 1, max = 5, left = 3, currency = true }, { id = 9204, price = 80, stack = 1, max = 5 } }
  SkillUp.LearnMerchant()
  local few = SkillUp.SmallStock(9201)
  check(#few == 1 and few[1].left == 3 and few[1].price == 40 and few[1].place.name == "Npc601", "leveling extras: a small stock seen is kept, with what one costs")
  check(#SkillUp.SmallStock(9202) == 0 and #SkillUp.SmallStock(9203) == 0 and #SkillUp.SmallStock(9204) == 0,
    "leveling extras: not a sold out one, another currency's, nor one with plenty")
  local lines = {}
  GameTooltip.AddDoubleLine = function(_, a, b) lines[#lines + 1] = tostring(a) .. "|" .. tostring(b) end
  ns.LevelingText.MaterialTip(CreateFrame("Frame"), 9201, nil)
  local text = table.concat(lines, "\n")
  check(text:find("Npc601", 1, true) and text:find(ns.L.SKILLUP_TIP_STOCK_LEFT:format(3), 1, true), "leveling extras: the material's tooltip says it")
  GameTooltip.AddDoubleLine = keep.add
  side = "Alliance"
  check(#SkillUp.SmallStock(9201) == 0, "leveling extras: the other side's small stock is not named")
  side = "Horde"; VENDOR = { { id = 9201, price = 80, stack = 2, max = 5, left = 0 } }
  SkillUp.LearnMerchant()
  check(#SkillUp.SmallStock(9201) == 0, "leveling extras: gone once it was seen sold out")
  su.db.shops, UnitGUID, UnitName, VENDOR, UnitFactionGroup = keep.shops, keep.npc, keep.name, keep.items, keep.side
end

-- What a trainer asks of a specialization is known once you have seen its list.
do
  local spec = next(ns.RecipeSpecs) and ns.RecipeSpecs[next(ns.RecipeSpecs)]
  local names, known = C_Spell.GetSpellName, C_SpellBook.IsSpellKnown
  local g = { IsTradeskillTrainer, GetNumTrainerServices, GetTrainerServiceInfo, GetTrainerServiceCost, GetTrainerServiceSkillReq, GetTrainerServiceNumAbilityReq, GetTrainerServiceAbilityReq }
  local trained, T, have = su.db.trained, C_TradeSkillUI, false
  C_Spell.GetSpellName = function(id) return id == spec and "The Branch" or "Recipe " .. id end
  C_SpellBook.IsSpellKnown = function(id) return id == spec and have end
  IsTradeskillTrainer = function() return true end
  GetNumTrainerServices = function() return 2 end
  GetTrainerServiceInfo = function(i) return i == 1 and "Recipe 2329" or "Recipe 2330", "unavailable" end
  GetTrainerServiceCost = function() return 10 end
  GetTrainerServiceSkillReq = function() return "Alchemy", 1 end
  GetTrainerServiceNumAbilityReq = function(i) return i == 1 and 1 or 0 end
  GetTrainerServiceAbilityReq = function() return "The Branch", false end
  su.db.trained = {}
  SkillUp.LearnTrainer()
  C_TradeSkillUI = setmetatable({
    GetBaseProfessionInfo = function() return { professionID = 171 } end,
    GetAllRecipeIDs = function() return { 2329, 2330 } end,
    GetRecipeInfo = function(id) return { recipeID = id, name = "Recipe " .. id, learned = false, icon = 1 } end,
    GetProfessionInfoBySkillLineID = function() return { skillLevel = 1, maxSkillLevel = 300 } end,
    GetRecipeSchematic = function(id) return { outputItemID = 700000 + id, reagentSlotSchematics = {
      { required = true, reagentType = Enum.CraftingReagentType.Basic, quantityRequired = 1, reagents = { { itemID = 2589 } } } } } end,
  }, { __index = T })
  local function has(id) SkillUp.Forget() for _, r in ipairs(SkillUp.Recipes() or {}) do if r.id == id then return true end end return false end
  check(not has(2329) and has(2330), "leveling extras: a trainer's recipe for a specialization you don't have is no step")
  have = true
  check(has(2329), "leveling extras: with the specialization it is")
  C_TradeSkillUI, su.db.trained, C_Spell.GetSpellName, C_SpellBook.IsSpellKnown = T, trained, names, known
  IsTradeskillTrainer, GetNumTrainerServices, GetTrainerServiceInfo, GetTrainerServiceCost, GetTrainerServiceSkillReq, GetTrainerServiceNumAbilityReq, GetTrainerServiceAbilityReq =
    g[1], g[2], g[3], g[4], g[5], g[6], g[7]
  SkillUp.Forget()
end

-- Transmute ready: a line on top, also at 300 with no route left; nothing while it runs (the recipe's own
-- page counts that down) or with Profession Cooldowns off.
do
  local pc = GB.modules.GearboxProfCooldowns
  local get, known, T = C_Spell.GetSpellCooldown, C_SpellBook.IsSpellKnown, C_TradeSkillUI
  local cd, learned = { startTime = 0, duration = 0 }, { [17187] = true }
  C_Spell.GetSpellCooldown = function() return cd end
  C_SpellBook.IsSpellKnown = function() return false end
  C_TradeSkillUI = setmetatable({ GetRecipeInfo = function(id) return { recipeID = id, learned = learned[id] or false } end }, { __index = T })
  local want = ns.L.PROFCD_LIST_READY:format(ns.L.PROFCD_TRANSMUTE)
  local function shown(line)
    for i, d in ipairs(SkillUp.Rows({ line = line, skill = 300, most = 300, target = 300 })) do if d.text == want then return i end end
  end
  check(shown(171) == 1, "leveling extras: transmute ready, on top, also with no route left")
  check(not shown(197), "leveling extras: only on its own profession")
  cd = { startTime = GetTime() - 100, duration = 47 * 3600 }
  check(not shown(171), "leveling extras: nothing while it runs")
  cd = { startTime = 0, duration = 0 }; learned = {}
  check(not shown(171), "leveling extras: nothing for one who can't transmute")
  learned = { [17187] = true }; cd = { startTime = "secret", duration = "secret" }
  check(not shown(171), "leveling extras: nothing when the game won't say")
  cd = { startTime = 0, duration = 0 }; disable(pc)
  check(not shown(171), "leveling extras: nothing with Profession Cooldowns off")
  enable(pc)
  local drawn, onRoute = 0, SkillUp.OnRoute
  SkillUp.OnRoute = function() drawn = drawn + 1 end
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 1); runUntil(now + 3)
  local other = drawn
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 17187); runUntil(now + 3)
  check(other == 0 and drawn == 1, "leveling extras: the line is looked at again after a transmute, not after every cast (" .. other .. "/" .. drawn .. ")")
  SkillUp.OnRoute = onRoute
  C_Spell.GetSpellCooldown, C_SpellBook.IsSpellKnown, C_TradeSkillUI = get, known, T
end
