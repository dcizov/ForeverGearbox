-- Profession Leveling (ExtrasSkillUp): the planner, the trip and its map pins, the panel's rows,
-- Waiting while Crafteer is loaded, and the route's wants for Stockpile. Tests prove logic, not looks.
local L = ns.L
local SkillUp = ns.SkillUp
local Plan = ns.LevelingPlan
local su = GB.modules.ExtrasSkillUp
runTimers() -- whatever login left queued (a pin put back, a welcome) runs before the trip's pins are counted
check(SkillUp and Plan and su and su.category == "professions" and su.enabled, "leveling: registered under Professions and on")

-- The planner --------------------------------------------------------------------------------------

local prices = { [1] = 100, [2] = 90, [11] = 10 }
local market = {
  Unit = function(id) return prices[id], prices[id] and "auction" or nil end,
  Cost = function(id, n) return prices[id] and prices[id] * n, prices[id] and "auction" or nil end,
  Have = function() return 0 end,
  Seller = function() return nil end,
}
local A = { id = 1, name = "A", yellow = 30, gray = 60, points = 1, learned = true, reagents = { { 1, 1 } } }
local B = { id = 2, name = "B", yellow = 50, gray = 100, points = 1, learn = { cost = 500, skill = 20, kind = "trainer" }, reagents = { { 2, 1 } } }
local r = Plan.Run({ from = 1, to = 75, recipes = { A, B }, market = market, cap = 75,
  ranks = { { cap = 75, learn = 50, cost = 500 } } })
local kinds = {}
for _, s in ipairs(r.steps) do kinds[#kinds + 1] = s.kind .. (s.recipe and s.recipe.name or "") end
check(table.concat(kinds, ",") == "craftA,learnB,craftB,rank,craftB", "plan: cheap known recipe, then learn the better one, rank on the way (" .. table.concat(kinds, ",") .. ")")
check(r.reached == 75 and not r.stuck and r.total == 8750, "plan: reaches the target for the least gold (" .. tostring(r.total) .. ")")
local learns = 0
for _, s in ipairs(r.steps) do if s.kind == "learn" then learns = learns + 1 end end
check(learns == 1, "plan: a recipe's fee is paid once, whatever the switches")
check(Plan.Chance(A, 20) == 1 and Plan.Chance(A, 60) == 0 and Plan.Chance(A, 45) == 0.5, "plan: chance certain under yellow, none at gray, even half way")

-- A material nobody sells but a known recipe makes: a sub-craft before the step.
local M = { id = 3, name = "Bolt", yellow = 1, gray = 2, points = 1, learned = true, reagents = { { 11, 2 } }, output = 10 }
local C = { id = 4, name = "Shirt", yellow = 40, gray = 60, points = 1, learned = true, reagents = { { 10, 1 } } }
r = Plan.Run({ from = 20, to = 25, recipes = { C, M }, makers = { [10] = M }, market = market })
local made
for _, row in ipairs(r.shopping) do if row.itemID == 10 then made = row end end
check(made and made.craft and made.craft.recipe == M and r.steps[1].kind == "make", "plan: an unsold material is made first")
do -- a material made from another made one: the shared one is counted for both, and made first
  local silk = { id = 5, name = "Lining", yellow = 1, gray = 2, points = 1, learned = true, reagents = { { 10, 2 } }, output = 12 }
  local cloak = { id = 6, name = "Cloak", yellow = 40, gray = 60, points = 1, learned = true, reagents = { { 10, 1 }, { 12, 1 } } }
  for _, reagents in ipairs({ { { 10, 1 }, { 12, 1 } }, { { 12, 1 }, { 10, 1 } } }) do
    cloak.reagents = reagents
    r = Plan.Run({ from = 20, to = 25, recipes = { cloak }, makers = { [10] = M, [12] = silk }, market = market })
    local order, raw = {}, nil
    for _, s in ipairs(r.steps) do order[#order + 1] = s.kind .. s.recipe.name .. s.crafts end
    for _, row in ipairs(r.shopping) do if row.itemID == 11 then raw = row.missing end end
    check(table.concat(order, ",") == "makeBolt15,makeLining5,craftCloak5" and raw == 30 and not r.unpriced,
      "plan: a material made in two stages (" .. table.concat(order, ",") .. ", " .. tostring(raw) .. " raw)")
  end
  cloak.reagents = { { 12, 1 } }
  r = Plan.Run({ from = 20, to = 25, recipes = { cloak }, makers = { [10] = M, [12] = silk }, market = market })
  check(#r.steps == 3 and r.steps[1].recipe == M and r.steps[1].crafts == 10 and r.steps[2].recipe == silk,
    "plan: the first stage is a step of its own though no route step uses it")
  -- Two that turn into each other, neither sold: no endless making.
  local up = { id = 7, name = "Up", yellow = 1, gray = 2, points = 1, learned = true, reagents = { { 13, 3 } }, output = 14 }
  local down = { id = 8, name = "Down", yellow = 1, gray = 2, points = 1, learned = true, reagents = { { 14, 1 } }, output = 13, made = 3 }
  cloak.reagents = { { 14, 1 }, { 13, 1 } }
  r = Plan.Run({ from = 20, to = 25, recipes = { cloak }, makers = { [13] = down, [14] = up }, market = market })
  local makes = 0
  for _, s in ipairs(r.steps) do if s.kind == "make" then makes = makes + 1 end end
  check(makes == 1 and r.unpriced, "plan: of two materials that turn into each other only one is made (" .. makes .. ")")
end
r = Plan.Run({ from = 70, to = 90, recipes = { A }, market = market })
check(r.stuck and #r.steps == 0, "plan: stuck when no recipe gives skill there")

-- Cheapest against Fastest: a cheap recipe that is green (many crafts a point) and a dearer one that
-- stays orange (one craft a point). Cheapest takes the cheap one; Fastest the one with fewer crafts.
do
  local cheap = { id = 21, name = "Cheap", yellow = 10, gray = 30, points = 1, learned = true, reagents = { { 1, 1 } } }
  local quick = { id = 22, name = "Quick", yellow = 60, gray = 80, points = 1, learned = true, reagents = { { 2, 3 } } }
  local slow = Plan.Run({ from = 20, to = 30, recipes = { cheap, quick }, market = market })
  local fast = Plan.Run({ from = 20, to = 30, recipes = { cheap, quick }, market = market,
    craftWorth = 50000, tripWorth = 250000, learnWorth = 250000 })
  check(slow.steps[1].recipe == cheap and slow.crafts > fast.crafts, "plan: Cheapest takes the cheap green recipe (" .. slow.crafts .. " crafts)")
  check(fast.steps[1].recipe == quick and fast.crafts == 10 and fast.total > slow.total,
    "plan: Fastest takes the recipe with the fewest crafts, though it costs more (" .. fast.crafts .. " crafts)")
end

-- The trip -----------------------------------------------------------------------------------------

-- A flat world: every map is continent 1, a map's 0..1 spans 1000 yards from (mapID * 1000, 0).
C_Map = C_Map or {}
C_Map.GetBestMapForUnit = function() return 1 end
C_Map.GetPlayerMapPosition = function() return { x = 0, y = 0 } end
C_Map.GetWorldPosFromMapPos = function(mapID, v) return 1, { x = mapID * 1000 + v.x * 1000, y = v.y * 1000 } end
C_Map.GetMapInfo = function(mapID) return { name = "Zone" .. mapID } end
function CreateVector2D(x, y) return { x = x, y = y } end
ns.Test.LevelingTrip.ForgetPlaces()
su.db.shops = {
  [100] = { name = "Near", mapID = 1, x = 0.1, y = 0, items = { [1] = true } },
  [200] = { name = "Both", mapID = 1, x = 0.5, y = 0, items = { [1] = true, [2] = true } },
  [300] = { name = "Far", mapID = 3, x = 0, y = 0, items = { [5] = true } },
}
su.db.trainerSpots = { [400] = { name = "Teacher", mapID = 2, x = 0, y = 0, profession = "Tailoring" } }
su.db.auctionSpots = {}
check(SkillUp.NearestMerchant(1).name == "Near" and math.floor(SkillUp.NearestMerchant(1).yards) == 100, "trip: the nearest merchant of an item, in yards")
local oldNames = SkillUp.ProfessionNames
SkillUp.ProfessionNames = function() return { Tailoring = true } end
local learnB = { id = 9, name = "Recipe B", learn = { cost = 500, kind = "trainer" } }
local route = { line = 197, skill = 1, target = 75, result = {
  steps = { { kind = "learn", recipe = learnB, cost = 500 } },
  shopping = {
    { itemID = 1, need = 3, have = 0, missing = 3, cost = 300, source = "merchant" },
    { itemID = 2, need = 2, have = 0, missing = 2, cost = 180, source = "merchant" },
    { itemID = 5, need = 1, have = 0, missing = 1, cost = 50, source = "merchant" },
    { itemID = 6, need = 1, have = 0, missing = 1, cost = nil, source = nil },
  } } }
local trip = SkillUp.Trip(route)
local names = {}
for _, stop in ipairs(trip.stops) do names[#names + 1] = stop.place and stop.place.name or stop.kind end
check(table.concat(names, ",") == "Both,Teacher,Far", "trip: fewest merchants, nearest first, then the trainer, the far one last (" .. table.concat(names, ",") .. ")")
check(#trip.stops[1].things == 2 and trip.stops[1].cost == 480 and #trip.unknown == 1, "trip: what to get at each stop, and what no one is known to sell")
check(SkillUp.Trip(route) == trip, "trip: made once per route")
do -- where a recipe is learned decides the stop; one already in the bags needs none
  local function kinds(learn)
    local t = SkillUp.Trip({ line = 197, skill = 1, target = 75, result = { shopping = {},
      steps = { { kind = "learn", recipe = { id = 9, name = "Recipe B", learn = learn }, cost = 0 } } } })
    local out = {}
    for _, stop in ipairs(t.stops) do out[#out + 1] = stop.kind end
    return table.concat(out, ",") .. "/" .. #t.unknown
  end
  check(kinds({ kind = "held", item = 1, cost = 0 }) == "/0", "trip: no stop for a recipe already in the bags")
  check(kinds({ kind = "merchant", item = 1, cost = 5 }) == "merchant/0" and kinds({ kind = "auction", item = 1, cost = 5 }) == "auction/0"
    and kinds({ kind = "trainer", cost = 5 }) == "trainer/0", "trip: a recipe's stop is where it is sold or taught")
end

-- Auction houses known before you open one (Data/AuctionHouses.lua): yours or neutral, the nearest.
local saveHouses = ns.AuctionHouses
ns.AuctionHouses = { { 5, 0, 0, "H" }, { 6, 0, 0, "A" }, { 2, 0.05, 0, "" } }
local house = SkillUp.NearestAuction()
check(house and house.name == "Zone2" and house.mapID == 2, "trip: the nearest auction house before you have opened one (yours or neutral)")
su.db.auctionSpots = { [77] = { name = "Auctioneer Met", mapID = 2, x = 0.07, y = 0 } }
check(SkillUp.NearestAuction().name == "Auctioneer Met", "trip: one you opened there names the auctioneer")
su.db.auctionSpots = {}
ns.AuctionHouses = saveHouses
-- A merchant next to the trainer the trip goes to anyway beats one a little nearer to you.
su.db.shops[500] = { name = "Close", mapID = 1, x = 0.2, y = 0, items = { [7] = true } }
su.db.shops[600] = { name = "ByTeacher", mapID = 2, x = 0.05, y = 0, items = { [7] = true } }
local onWay = SkillUp.Trip({ line = 197, skill = 1, target = 75, result = {
  steps = { { kind = "learn", recipe = learnB, cost = 500 } },
  shopping = { { itemID = 7, need = 1, have = 0, missing = 1, cost = 10, source = "merchant" } } } })
local shopName
for _, stop in ipairs(onWay.stops) do if stop.kind == "merchant" then shopName = stop.place.name end end
check(shopName == "ByTeacher", "trip: a merchant next to the trainer wins over one a bit nearer (" .. tostring(shopName) .. ")")
su.db.shops[500], su.db.shops[600] = nil, nil

-- Pins: the game's own pin, tracked, named in our own record of it.
local pins = {}
local user, tracked
C_Map.CanSetUserWaypointOnMap = function(mapID) return mapID ~= 99 end
C_Map.SetUserWaypoint = function(point) user = point; pins[#pins + 1] = point end
UiMapPoint = { CreateFromCoordinates = function(mapID, x, y) return { uiMapID = mapID, x = x, y = y } end }
C_SuperTrack.SetSuperTrackedUserWaypoint = function(on) tracked = on end
local function keptName() local k = ns.MapPin.Kept(); return k and k.name end
SkillUp.route = route
check(SkillUp.StartTrip() and #pins == 1 and keptName() == L.SKILLUP_PIN_MERCHANT:format("Both") and SkillUp.Following(trip.stops[1])
  and tracked == true, "pin: Start Trip pins the first stop, tracked")
-- Bought there, the window closes: the pin moves on.
BAGS[1], BAGS[2] = 3, 2
fire("MERCHANT_CLOSED")
runTimers()
check(#pins == 2 and keptName() == L.SKILLUP_PIN_TRAINER:format("Teacher") and SkillUp.Following(trip.stops[2]), "pin: moves to the next stop once the merchant's part is done")
fire("MERCHANT_CLOSED"); runTimers()
check(#pins == 2, "pin: another window closing doesn't move it")
check(SkillUp.FollowStop(trip.stops[3]) and user and user.uiMapID == 3, "pin: the game's own pin on the stop's map")
check(not ns.MapPin.Set(99, 0.5, 0.5, "x") and not ns.MapPin.Set(3, 1.5, 0.5), "pin: none where the map takes none, nor off the map")
check(SkillUp.FollowStop(trip.stops[3]) and ns.MapPin.Kept() ~= nil, "pin: following a stop")
disable(SkillUp.module)
check(ns.MapPin.Kept() == nil and not SkillUp.Following(trip.stops[3]),
  "pin: turning the module off ends the trip; the pin is no longer kept")
enable(SkillUp.module); SkillUp.route = route
SkillUp.StopFollowing()
BAGS[1], BAGS[2] = nil, nil

-- The panel's rows ---------------------------------------------------------------------------------

local craftA = { id = 1, name = "A", yellow = 30, gray = 60, points = 1, learned = true, reagents = { { 1, 2 } } }
local view = { line = 197, skill = 1, target = 75, most = 75, result = {
  steps = { { kind = "craft", recipe = craftA, from = 1, to = 30, crafts = 29, cost = 5800 },
    { kind = "learn", recipe = learnB, cost = 500, at = 30 } },
  shopping = { { itemID = 1, need = 58, have = 0, missing = 58, cost = 5800, source = "merchant" } },
  total = 6300, spend = 5800, back = 0, fees = 500, reached = 75, crafts = 29 } }
local rows = SkillUp.Rows(view)
local seq = {}
for _, row in ipairs(rows) do seq[#seq + 1] = row.kind end
local text = table.concat(seq, ",")
check(text:match("^header,next,material,") and text:find("header,step,header,stop", 1, true), "panel: Next with its materials, Later, then the Trip's stops (" .. text .. ")")
-- Every row the panel would list draws on one recycled row frame (LevelingRows.lua), and a row
-- shows only what its kind uses: a header after a step leaves none of the step's texts.
do
  local Rows = ns.LevelingRows
  local frame = CreateFrame("Button")
  local drawn, why = pcall(function()
    for _, row in ipairs(rows) do Rows.Init(frame, row) end
    for _, row in ipairs({ { kind = "note", text = "n" }, { kind = "compare", text = "c" },
      { kind = "line", text = "l", icon = 1 }, { kind = "ready", text = "r" },
      { kind = "craft", text = "x", button = "B", buttonTip = "t" },
      { kind = "toggle", text = "t", checked = true, onToggle = function() end },
      { kind = "header", label = "H", link = { text = "go", click = function() end } } }) do
      Rows.Init(frame, row)
    end
  end)
  check(drawn, "panel rows: every kind draws on a recycled row (" .. tostring(why) .. ")")
  Rows.Init(frame, rows[2])
  local w = frame.gb
  check(w.name._shown and w.icon._shown and w.active._shown, "panel rows: Next shows its name, icon and highlight")
  Rows.Init(frame, rows[1])
  check(w.bar._shown and not w.name._shown and not w.icon._shown and not w.active._shown and not w.hover._shown,
    "panel rows: a header shows only its bar, nothing the row showed before")
end
su.db.closed.later = true
local folded = 0
for _, row in ipairs(SkillUp.Rows(view)) do if row.kind == "step" then folded = folded + 1 end end
check(folded == 0, "panel: a folded section shows only its bar")
su.db.closed.later = nil
-- The plan's facts sit on the Later bar, folded or not: its crafts, and how many recipes are skipped.
do
  local v = { line = 4243, skill = 1, target = 75, most = 75, result = {
    steps = { view.result.steps[1], { kind = "craft", recipe = craftA, from = 30, to = 60, crafts = 40, cost = 0 },
      { kind = "learn", recipe = learnB, cost = 500, at = 60 } },
    shopping = {}, total = 0, spend = 0, back = 0, fees = 0, reached = 75, crafts = 69 } }
  SkillUp.LeaveOut(4243, 555, true)
  local function laterBar()
    for _, row in ipairs(SkillUp.Rows(v)) do
      if row.kind == "header" and row.label == L.SKILLUP_LATER then return row end
    end
  end
  local open = laterBar()
  su.db.closed.later = true
  local shut = laterBar()
  su.db.closed.later = nil
  SkillUp.LeaveOut(4243, 555, false)
  runTimers()
  local skippedText = L.SKILLUP_SKIPPED_COUNT:format(1)
  check(open and open.figure == L.SKILLUP_SUMMARY:format(40) and open.link and open.link.text == skippedText
    and shut and shut.figure == open.figure and shut.link and shut.link.text == skippedText,
    "panel: the Later bar says its crafts and the skipped count, folded too")
end
check(ns.LevelingText.Coins(96 * 10000 + 5) == "96|cffffd100g|r" and ns.LevelingText.Coins(681) == "6|cffc7c7cfs|r 81|cffeda55fc|r", "panel: money in its two largest coins")
-- The header's money: what the route costs once what it makes is sold (white like the list's),
-- or earns (green); what you spend where nothing is sold back or a price is missing.
local t1, c1 = ns.LevelingText.TotalText({ total = -25300, spend = 1000, back = 26300, fees = 0 })
local t2, c2 = ns.LevelingText.TotalText({ total = 240000, spend = 1960000, back = 1720000, fees = 0 })
check(t1 == "+" .. ns.LevelingText.Coins(25300) and c1[2] > c1[1]
  and t2 == ns.LevelingText.Coins(240000) and c2[1] == c2[2]
  and ns.LevelingText.TotalText({ total = 5000, spend = 4000, back = 0, fees = 1000 }) == ns.LevelingText.Coins(5000)
  and ns.LevelingText.TotalText({ total = -5, spend = 5, back = 10, fees = 0, unpriced = true }) == ns.LevelingText.Coins(5) .. "+"
  and ns.LevelingText.TotalText({ total = 0, spend = 0, back = 0, fees = 0, unpriced = true }) == L.SKILLUP_TOTAL_UNKNOWN
  and ns.LevelingText.SpendText({ spend = 1960000, fees = 0 }) == ns.LevelingText.Coins(1960000),
  "panel: the cost after selling (196g spent, 172g back: 24g), or the spend where nothing is sold back")
local head1, head2 = ns.LevelingText.HeaderText({ total = 240000, spend = 1960000, back = 1720000, fees = 0 })
local head = head1 .. "\n" .. head2
check(head1:find(L.SKILLUP_HEAD_SPEND, 1, true) and not head1:find(L.SKILLUP_HEAD_NET, 1, true)
  and head2:find(L.SKILLUP_HEAD_NET, 1, true), "panel: up front on the first line, in the end on its own second line")
check(head:find(L.SKILLUP_HEAD_SPEND, 1, true) and head:find(ns.LevelingText.Coins(1960000), 1, true)
  and head:find(L.SKILLUP_HEAD_NET, 1, true) and head:find(ns.LevelingText.Coins(240000), 1, true)
  and select(2, ns.LevelingText.HeaderText({ total = 5000, spend = 4000, back = 0, fees = 1000 })) == nil,
  "panel: header shows Up front and In the end, labelled; only the spend when nothing is sold back")
local earns, earnsColor = ns.LevelingText.StepFigure({ kind = "craft", recipe = craftA, from = 1, to = 30, crafts = 29, cost = -2803, back = 5000 })
check(earns == "", "panel: a step that pays for itself shows no figure (the header's total says it)")
local title, sub = ns.LevelingText.StepText({ kind = "craft", recipe = craftA, from = 212, to = 240, crafts = 28, back = 10 })
check(title:find("×28", 1, true) and sub == L.SKILLUP_SPAN:format(212, 240) .. " · " .. L.SKILLUP_SELL_THEM, "panel: a craft step reads name ×crafts, from to to · sell them")
check(ns.LevelingText.MaterialFigure(75, 27, { cost = 9600, missing = 96, source = "auction" }) == ""
  and ns.LevelingText.MaterialFigure(30, 0, { cost = 150, missing = 30, source = "merchant" }) == ""
  and ns.LevelingText.MaterialFigure(30, 30, nil) == L.SKILLUP_HAVE_ALL
  and ns.LevelingText.MaterialFigure(30, 0, { craft = { crafts = 3 } }) == L.SKILLUP_MAKE_SHORT:format(3),
  "panel: a bought material shows no source or price (the trip says it); made or had, it says so")
-- A right-click on a step opens a menu whose one entry skips the recipe; nothing is skipped before.
do
  local made
  local real, wasRoute = MenuUtil.CreateContextMenu, SkillUp.route
  local menuOwner, thePanel = nil, {}
  MenuUtil.CreateContextMenu = function(owner, gen) made, menuOwner = gen, owner end
  local su = GB.modules.ExtrasSkillUp
  local keep = su.db.keptRoutes[4242]
  SkillUp.route = { line = 4242 }
  ns.LevelingText.ClickStep({ kind = "craft", recipe = { id = 777, name = "Pants" } }, "RightButton", thePanel)
  check(menuOwner == thePanel, "panel: the skip menu belongs to the panel, so it closes with it")
  local entries = {}
  local root = { CreateTitle = function(_, t) entries[#entries + 1] = { title = t } end,
    CreateButton = function(_, t, fn) entries[#entries + 1] = { text = t, fn = fn } end }
  local before = SkillUp.IsLeftOut(4242, 777)
  if made then made(nil, root) end
  local ok = not before and entries[1] and entries[1].title == "Pants" and entries[2] and entries[2].text == L.SKILLUP_SKIP
  if entries[2] then entries[2].fn() end
  check(ok and SkillUp.IsLeftOut(4242, 777) and #SkillUp.LeftOut(4242) == 1,
    "panel: right-click a step for Skip This Recipe; skipped only once picked")
  made = nil
  ns.Test.LevelingText.StepMenu({ kind = "rank", recipe = { id = 778 } })
  check(made == nil, "panel: a training step has no skip menu")
  SkillUp.LeaveOut(4242, 777, false)
  su.db.keptRoutes[4242] = keep
  SkillUp.route, MenuUtil.CreateContextMenu = wasRoute, real
  runTimers()
end
local hintRow
for _, row in ipairs(SkillUp.Rows({ line = 197, skill = 30, target = 75, most = 75, result = {
  steps = { { kind = "learn", recipe = { id = 9, name = "Boots", learn = { cost = 500, kind = "auction", item = 77 } }, cost = 500, at = 30 } },
  shopping = {}, total = 500, spend = 0, back = 0, fees = 500, reached = 75, crafts = 0 } })) do
  if row.kind == "line" then hintRow = row end
end
check(hintRow and hintRow.icon and hintRow.text == L.SKILLUP_HINT_PIN_AUCTION, "panel: a recipe from the auction house says to get it there, with an icon")
check(ns.LevelingText.StopTitle({ kind = "auction", place = { name = "Auctioneer Tricket" } }) == "Auctioneer Tricket"
  and ns.LevelingText.StopTitle({ kind = "trainer", place = { name = "Telonis" } }) == "Telonis"
  and ns.LevelingText.StopTitle({ kind = "auction" }) == L.SKILLUP_STOP_ANY_AUCTION,
  "panel: a stop is its place's name; the icon says what it is (no \"(auction house)\")")
do -- item names the panel showed are kept, so an unloaded item shows its name at once
  local getName, asked = C_Item.GetItemNameByID, 0
  local request = C_Item.RequestLoadItemDataByID
  C_Item.RequestLoadItemDataByID = function() asked = asked + 1 end
  local first = ns.Test.LevelingText.ItemName(2589)
  C_Item.GetItemNameByID = function() return nil end
  local again = ns.Test.LevelingText.ItemName(2589)
  local never = ns.Test.LevelingText.ItemName(987654)
  su.db.namesLocale = "deDE"
  local otherLanguage = ns.Test.LevelingText.ItemName(2589)
  C_Item.GetItemNameByID, C_Item.RequestLoadItemDataByID = getName, request
  SkillUp.namesMissing = nil
  check(first == "Linen Cloth" and again == "Linen Cloth" and asked >= 1 and never == (RETRIEVING_ITEM_INFO or "...")
    and otherLanguage == (RETRIEVING_ITEM_INFO or "..."),
    "panel: a name shown once shows again before the client loads it; not in another client language")
end
check(SkillUp.DockSpot(100, 900, 2000, 40, 384) == "right" and SkillUp.DockSpot(500, 1800, 2000, 40, 384) == "left", "panel: docks right of the window, else left")

-- Stockpile reads what the route still has to buy.
-- Kept by skill range: crafting part of the route uses materials up and wants less, not more.
local saveInfo = C_TradeSkillUI.GetProfessionInfoBySkillLineID
local firstAid = 10
C_TradeSkillUI.GetProfessionInfoBySkillLineID = function(line) if line == 129 then return { skillLevel = firstAid, maxSkillLevel = 75 } end end
su.db.routeNeed = { [129] = { steps = { { from = 10, to = 20, items = { [2589] = 10 } }, { from = 20, to = 30, items = { [2589] = 10 } } } } }
BAGS[2589] = 1
local wanted = SkillUp.RouteWanted()
check(wanted and wanted[2589] == 19, "route wants: what it still has to buy, less what you have")
BAGS[2589] = 20
check(SkillUp.RouteWanted() == nil, "route wants: nothing once you have it")
firstAid, BAGS[2589] = 25, 1
wanted = SkillUp.RouteWanted()
check(wanted and wanted[2589] == 4, "route wants: crafting part of the route wants only what is left (" .. tostring(wanted and wanted[2589]) .. ")")
firstAid = 30
check(SkillUp.RouteWanted() == nil, "route wants: nothing once the route is done")
su.db.routeNeed = { [2589] = { want = 5 } }
check(SkillUp.RouteWanted() == nil, "route wants: the old saved shape is skipped")
BAGS[2589] = nil
su.db.routeNeed = {}
C_TradeSkillUI.GetProfessionInfoBySkillLineID = saveInfo

-- The route job, as the game runs it: read and planned in slices over several frames, inside one
-- pass (the stubs keep Lua 5.1's rule against yielding inside a pcall).
local saveT, saveClock, saveFrame = C_TradeSkillUI, debugprofilestop, ProfessionsFrame
C_TradeSkillUI = setmetatable({
  GetAllRecipeIDs = function() return { 3275 } end,
  GetRecipeInfo = function(id) if id == 3275 then return { recipeID = 3275, name = "Linen Bandage", learned = true, icon = 1 } end end,
  GetProfessionInfoBySkillLineID = function(line) if line == 129 then return { skillLevel = 1, maxSkillLevel = 75, professionName = "First Aid" } end end,
}, { __index = saveT })
local tick = 0
debugprofilestop = function() tick = tick + 3; return tick end -- every other read is past the 4 ms budget
ProfessionsFrame = mock(); ProfessionsFrame._shown = true
su.db.vendor[2589] = 10
SkillUp.route, SkillUp.readDone, SkillUp.readFailed = nil, nil, nil
local errors = {}
local saveHandler = geterrorhandler
geterrorhandler = function() return function(e) errors[#errors + 1] = tostring(e) end end
SkillUp.Replan(true)
local frames = 0
while not SkillUp.readDone and not SkillUp.readFailed and frames < 200 do runTimers(); frames = frames + 1 end
check(#errors == 0 and SkillUp.readDone and frames >= 1, "route job: runs over several frames without an error (" .. frames .. " frames)" .. (errors[1] and (": " .. errors[1]) or ""))
check(SkillUp.route and SkillUp.route.line == 129 and SkillUp.route.result and SkillUp.route.result.steps[1]
  and SkillUp.route.result.steps[1].recipe.name == "Linen Bandage", "route job: plans the open profession")
check(SkillUp.route.other and SkillUp.route.other.mode ~= (SkillUp.module.db.mode or "cheapest")
  and SkillUp.route.other.result and SkillUp.route.result.stops ~= nil,
  "route job: also plans the other mode, and each route counts its stops")
do -- re-planning keeps the last comparison on screen until the new one is in
  local lastOther = SkillUp.route.other
  local seen
  local onRoute = SkillUp.OnRoute
  SkillUp.OnRoute = function() if not seen and SkillUp.route then seen = SkillUp.route.other end end
  SkillUp.Replan(true)
  for _ = 1, 50 do runTimers() end
  SkillUp.OnRoute = onRoute
  check(seen == lastOther and SkillUp.route.other and SkillUp.route.other ~= lastOther,
    "route job: a re-plan shows the last comparison until the new one replaces it")
  local rows = SkillUp.Rows and SkillUp.Rows({ line = 129, skill = 1, most = 75, target = 75,
    result = SkillUp.route.result, comparing = "fastest" })
  local held
  for _, d in ipairs(rows or {}) do if d.kind == "compare" then held = d.text end end
  check(rows == nil or held == L.SKILLUP_COMPARING:format(L.SKILLUP_MODE_FASTEST),
    "panel: the comparison row's place is held while it is made")
end
do
  local cheap = { total = 180000, crafts = 76, stops = 7, reached = 300 }
  local fast = { total = 670000, crafts = 74, stops = 4, reached = 300 }
  local onCheap = ns.LevelingText.CompareText({ result = cheap, other = { mode = "fastest", result = fast } })
  local onFast = ns.LevelingText.CompareText({ result = fast, other = { mode = "cheapest", result = cheap } })
  check(onCheap and onCheap:find(L.SKILLUP_FEWER_CRAFTS:format(2), 1, true) and onCheap:find(L.SKILLUP_FEWER_STOPS:format(3), 1, true)
    and onCheap:find(L.SKILLUP_GOLD_MORE:format(ns.LevelingText.Coins(490000)), 1, true) and onCheap:find(L.SKILLUP_MODE_FASTEST, 1, true),
    "compare: on Cheapest, what Fastest saves in crafts and stops and costs in gold")
  check(onFast and onFast:find(L.SKILLUP_GOLD_LESS:format(ns.LevelingText.Coins(490000)), 1, true) and onFast:find(L.SKILLUP_MORE_STOPS:format(3), 1, true)
    and onFast:find(L.SKILLUP_MORE_CRAFTS:format(2), 1, true) and onFast:find(L.SKILLUP_MODE_CHEAPEST, 1, true),
    "compare: on Fastest, what Cheapest saves in gold and costs in crafts and stops")
  local short = ns.LevelingText.CompareShort({ result = cheap, other = { mode = "fastest", result = fast } })
  check(short == L.SKILLUP_COMPARE_SHORT:format(L.SKILLUP_MODE_FASTEST, L.SKILLUP_DELTA_CRAFTS:format("-2") .. " · "
    .. L.SKILLUP_DELTA_STOPS:format("-3") .. " · +" .. ns.LevelingText.Coins(490000)), "compare: one short line, signed: " .. tostring(short))
  local shortFast = ns.LevelingText.CompareShort({ result = fast, other = { mode = "cheapest", result = cheap } })
  check(shortFast and shortFast:find("-" .. ns.LevelingText.Coins(490000), 1, true) == #L.SKILLUP_MODE_CHEAPEST + 3,
    "compare: on Fastest the short line leads with the gold Cheapest saves")
  local _, same = ns.LevelingText.CompareText({ result = cheap, other = { mode = "fastest", result = cheap } })
  check(same == true, "compare: the same route says so")
  check(ns.LevelingText.CompareText({ result = cheap, other = { mode = "fastest", result = { total = 1, crafts = 1, stops = 1, reached = 300, unpriced = true } } }) == nil
    and ns.LevelingText.CompareText({ result = cheap }) == nil, "compare: nothing while a material has no price or there is no other plan")
  check(asRead(ns.LevelingText.CompareText({ result = { total = 0, crafts = 2, stops = 1, reached = 300 }, other = { mode = "fastest", result = { total = 0, crafts = 1, stops = 0, reached = 300 } } }))
    :find("1 fewer craft,", 1, true), "compare: one craft in the singular")
end
-- Re-planning only when something the route reads changed: the recipe read is kept, list updates, other items in the bags,
-- other skills and other auction searches plan nothing; crafting plans once it has paused.
local reads, runs = 0, 0
local saveInfo, saveRun = C_TradeSkillUI.GetRecipeInfo, ns.LevelingPlan.Run
C_TradeSkillUI.GetRecipeInfo = function(id) reads = reads + 1; return saveInfo(id) end
local professionShown = 129
C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = professionShown, skillLevel = 1, maxSkillLevel = 75 } end
ns.LevelingPlan.Run = function(...) runs = runs + 1; return saveRun(...) end
local function settle() for _ = 1, 50 do runTimers() end end
local saveAttach = SkillUp.Attach
SkillUp.Attach = function() end -- the fake profession frame has no panel to build
SkillUp.Forget(); SkillUp.Replan(true); settle()
reads, runs = 0, 0
SkillUp.Replan(true); settle()
check(reads == 0 and runs == 0, "re-plan: nothing changed, nothing planned (" .. runs .. " runs)")
SkillUp.PlanAgain(SkillUp.route.line); settle()
check(reads == 0 and runs >= 1, "re-plan: the recipe read is kept between plans of one profession (" .. reads .. " reads)")
do -- another profession's tab and back: its route at once, its recipe read kept
  local first = SkillUp.route
  professionShown = 999; SkillUp.Replan(true); settle()
  local other = SkillUp.route
  reads = 0
  professionShown = 129; SkillUp.Replan(true)
  local atOnce = SkillUp.route
  settle()
  check(other ~= first and atOnce == first and reads == 0 and SkillUp.route.result,
    "re-plan: back on a profession's tab its last route shows at once and its recipes aren't read again (" .. reads .. " reads)")
  local before = SkillUp.route
  professionShown = 999; SkillUp.Replan(true); settle()
  professionShown = 129; SkillUp.Replan() -- the window's updates: the re-plan waits a moment
  check(SkillUp.route == before, "re-plan: the kept route shows before the waiting re-plan starts")
  settle()
  runs = 0
  professionShown = 999; SkillUp.Replan(true); settle()
  professionShown = 129; SkillUp.Replan(true); settle()
  check(runs == 0 and SkillUp.route == before and not SkillUp.route.planning,
    "re-plan: switching tabs with nothing changed plans nothing (" .. runs .. " runs)")
  -- What it uses moved in the bags while the other tab was shown (its own route doesn't watch that).
  C_TradeSkillUI.GetRecipeSchematic = function() return { outputItemID = 1251, reagentSlotSchematics = {
    { required = true, reagentType = Enum.CraftingReagentType.Basic, quantityRequired = 2, reagents = { { itemID = 2589 } } } } } end
  SkillUp.Forget(); SkillUp.Replan(true); settle()
  before = SkillUp.route
  professionShown = 999; SkillUp.Replan(true); settle()
  professionShown = 129; SkillUp.Replan(true); settle()
  local still = SkillUp.route == before
  professionShown = 999; SkillUp.Replan(true); settle()
  runs = 0; BAGS[2589] = 7
  professionShown = 129; SkillUp.Replan(true); settle()
  check(still and runs >= 1 and SkillUp.route ~= before, "re-plan: switching back plans again when its materials moved meanwhile (" .. runs .. " runs)")
  BAGS[2589], C_TradeSkillUI.GetRecipeSchematic = nil, nil
  SkillUp.Forget(); SkillUp.Replan(true); settle()
  -- A plan under way for the other tab is dropped when this one's kept route is still right.
  SkillUp.Forget()
  local saveClock = debugprofilestop
  local t = 0; debugprofilestop = function() t = t + 2; return t end -- every pause point yields
  professionShown = 999; SkillUp.Replan(true) -- its first slice only
  debugprofilestop = saveClock
  professionShown = 129; SkillUp.Replan(true) -- the window's update for the switch
  settle()
  check(SkillUp.route.key and SkillUp.route.key:find("^129"),
    "re-plan: a plan for the tab you left doesn't take this tab's place (" .. tostring(SkillUp.route.key) .. ")")
  local mine = SkillUp.route
  professionShown = 999; SkillUp.Replan(true); settle()
  check(SkillUp.route ~= mine and SkillUp.route.result, "re-plan: and the tab you left plans again when you come back")
  professionShown = 129; SkillUp.Replan(true); settle()
  reads, runs = 0, 0
end
do -- asked again while planning, and nothing left to do then: the finished comparison still shows
  local clock, onRoute, t, last = GetTimePreciseSec, SkillUp.OnRoute, 0, nil
  GetTimePreciseSec = function() t = t + 0.005; return t end
  SkillUp.OnRoute = function() last = SkillUp.route and (SkillUp.route.comparing or SkillUp.route.planning) or "shown" end
  SkillUp.Forget(); SkillUp.Replan(true); SkillUp.Replan(true)
  for _ = 1, 400 do runTimers() end
  check(last == "shown" and SkillUp.route.other, "re-plan: the panel is told when the comparison is in (" .. tostring(last) .. ")")
  GetTimePreciseSec, SkillUp.OnRoute = clock, onRoute
end
do -- a rank of Working Overtime changes every chance: the route is planned with it
  local node, config = C_Traits.GetNodeInfo, C_Traits.GetConfigIDByTreeID
  C_Traits.GetConfigIDByTreeID = function() return 1 end
  C_Traits.GetNodeInfo = function() return { activeRank = 3 } end
  runs = 0; fire("TRAIT_CONFIG_UPDATED", 1); settle()
  check(runs >= 1, "re-plan: a new rank of Working Overtime plans again (" .. runs .. " runs)")
  C_Traits.GetNodeInfo = function() return { activeRank = 0 } end
  fire("TRAIT_CONFIG_UPDATED", 1); settle()
  C_Traits.GetNodeInfo, C_Traits.GetConfigIDByTreeID = node, config
end
runs = 0
fire("TRADE_SKILL_LIST_UPDATE"); fire("TRADE_SKILL_LIST_UPDATE"); settle()
check(runs == 0 and SkillUp.Current(), "re-plan: profession list updates (clicks, filters, search) plan nothing")
BAGS[2996] = 3; fire("BAG_UPDATE_DELAYED"); settle()
check(runs == 0, "re-plan: an item the route doesn't use in the bags plans nothing")
fire("CHAT_MSG_SKILL", "Your skill in Swords has increased to 120."); fire("SKILL_LINES_CHANGED"); settle()
check(runs == 0, "re-plan: another skill going up plans nothing")
do -- a recipe spell not loaded yet: asked for once, and the route planned again when it comes in
  local missing
  for id, row in pairs(ns.RecipeSources) do if row[1] == 129 then missing = id break end end
  local getName, asked = C_Spell.GetSpellName, {}
  local saveReq = C_Spell.RequestLoadSpellData
  C_Spell.GetSpellName = function(id) if id == missing then return nil end return getName(id) end
  C_Spell.RequestLoadSpellData = function(id) asked[#asked + 1] = id end
  SkillUp.Forget(); SkillUp.Replan(true); settle()
  runs = 0
  fire("SPELL_DATA_LOAD_RESULT", missing, true); settle()
  local first = runs
  fire("SPELL_DATA_LOAD_RESULT", missing, false); settle()
  check(missing and #asked == 1 and asked[1] == missing and first >= 1 and runs == first,
    "re-plan: a recipe spell not loaded yet is asked for once, and the route planned again when it loads (" .. #asked .. " asked, " .. first .. "/" .. runs .. " runs)")
  C_Spell.GetSpellName, C_Spell.RequestLoadSpellData = getName, saveReq
  runs = 0
end
do -- items the plan asked for: only their own arrival plans again, once; a failed one is dropped
  SkillUp.infoMissing = { [4306] = true, [2589] = true }
  runs = 0
  fire("GET_ITEM_INFO_RECEIVED", 12345, true); settle()
  local stranger = runs
  fire("GET_ITEM_INFO_RECEIVED", 2589, false); settle()
  local failed = runs
  fire("GET_ITEM_INFO_RECEIVED", 4306, true); settle()
  local arrived = runs
  fire("GET_ITEM_INFO_RECEIVED", 4306, true); settle()
  check(stranger == 0 and failed == 0 and arrived >= 1 and runs == arrived,
    "re-plan: only an item the plan asked for that loaded plans again, once (" .. stranger .. "/" .. failed .. "/" .. arrived .. "/" .. runs .. ")")
  SkillUp.infoMissing = nil
  runs = 0
end
SkillUp.OnCommodityResults(nil, 2996)
settle()
check(runs == 0, "re-plan: an auction search for an item no recipe uses plans nothing")
-- Crafting: each craft raises the skill; the route is planned again once crafting pauses.
local skillNow = 2
C_TradeSkillUI.GetProfessionInfoBySkillLineID = function(line) if line == 129 then return { skillLevel = skillNow, maxSkillLevel = 75 } end end
CASTING = { "Linen Bandage" }
fire("CHAT_MSG_SKILL", "Your skill in First Aid has increased to 2.")
runTimers()
check(runs == 0, "re-plan: not while crafting")
CASTING = nil; settle()
check(runs >= 1 and SkillUp.route.skill == 2, "re-plan: once crafting has paused, when the profession's skill moved")
BAGS[2589], BAGS[2996] = nil, nil
C_TradeSkillUI.GetRecipeInfo, C_TradeSkillUI.GetBaseProfessionInfo, ns.LevelingPlan.Run = saveInfo, nil, saveRun
C_TradeSkillUI.GetProfessionInfoBySkillLineID = function(line) if line == 129 then return { skillLevel = 1, maxSkillLevel = 75, professionName = "First Aid" } end end
SkillUp.Forget()
SkillUp.Attach = saveAttach
-- A failed read says so instead of reading forever.
C_TradeSkillUI.GetAllRecipeIDs = function() error("boom") end
SkillUp.readDone = nil
SkillUp.Replan(true)
for _ = 1, 5 do runTimers() end
check(SkillUp.readFailed and #errors == 1, "route job: a failed read is reported and ends")
geterrorhandler = saveHandler
C_TradeSkillUI, debugprofilestop, ProfessionsFrame = saveT, saveClock, saveFrame
SkillUp.route, SkillUp.readDone, SkillUp.readFailed = nil, nil, nil

-- Prices: Auctionator's -------------------------------------------------------------------------

su.db.markup = 0
check(SkillUp.AuctionPrice(2589) == nil, "prices: no auction prices without Auctionator")
local dbUpdate
Auctionator = { API = { v1 = {
  GetAuctionPriceByItemID = function(caller, id) return id == 2589 and 300 or nil end,
  GetAuctionAgeByItemID = function() return 2 end,
  GetVendorPriceByItemID = function(caller, id) return id == 2320 and 10 or nil end,
  RegisterForDBUpdate = function(caller, fn) dbUpdate = fn end,
  CreateShoppingList = function() end, ConvertToSearchString = function(caller, t) return t.searchString end,
} } }
local price, _, seenAt = SkillUp.AuctionPrice(2589)
check(price == 300 and seenAt == time() - 2 * 86400 and ns.Auctionator.Loaded(), "prices: Auctionator's, with its age, when it is loaded")
check(SkillUp.AuctionPrice(4306) == nil, "prices: none for what Auctionator hasn't seen")
check(ns.Auctionator.VendorPrice(2320) == 10 and ns.Auctionator.SendList("x", { { "Linen Cloth", 2 } }) == 1, "prices: Auctionator's merchant prices and shopping lists")
disable(su); enable(su)
local replans = 0
local saveReplan = SkillUp.Replan
SkillUp.Replan = function() replans = replans + 1 end
if dbUpdate then dbUpdate() end
check(dbUpdate and replans == 1, "prices: plans again after an Auctionator scan")
SkillUp.Replan = saveReplan
Auctionator = nil
su.db.markup = 10

-- The game's pin is asked again a frame later when Forever doesn't keep it tracked.
local asks = 0
C_Map.HasUserWaypoint = function() return true end
C_SuperTrack.IsSuperTrackingUserWaypoint = function() return false end
C_SuperTrack.SetSuperTrackedUserWaypoint = function() asks = asks + 1 end
ns.MapPin.Set(3, 0.5, 0.5)
runTimers()
check(asks == 2, "pin: tracked again on the next frame if it didn't stick")

-- Kept: cleared early by another addon, put back once; cleared again, left; another pin wins.
do
  local pin, sets = nil, 0
  C_Map.SetUserWaypoint = function(point) pin = point; sets = sets + 1 end
  C_Map.HasUserWaypoint = function() return pin ~= nil end
  C_Map.GetUserWaypoint = function() return pin and { uiMapID = pin.uiMapID, position = { x = pin.x, y = pin.y } } end
  C_SuperTrack.IsSuperTrackingUserWaypoint = function() return true end
  C_SuperTrack.SetSuperTrackedUserWaypoint = function() end
  local OnEvent = ns.Test.MapPinWatcher._scripts.OnEvent
  ns.MapPin.Set(3, 0.4, 0.6, "Shop")
  pin = nil; OnEvent(ns.Test.MapPinWatcher, "USER_WAYPOINT_UPDATED"); runTimers()
  check(pin and pin.uiMapID == 3 and pin.x == 0.4 and sets == 2, "pin: cleared early by another addon, put back a second later")
  pin = nil; OnEvent(ns.Test.MapPinWatcher, "USER_WAYPOINT_UPDATED"); runTimers()
  check(pin == nil and sets == 2, "pin: cleared a second time, it stays gone (no fight with another addon)")
  ns.MapPin.Set(3, 0.4, 0.6, "Shop")
  pin = { uiMapID = 7, x = 0.1, y = 0.1 }; OnEvent(ns.Test.MapPinWatcher, "USER_WAYPOINT_UPDATED"); runTimers()
  check(ns.MapPin.Kept() == nil and pin.uiMapID == 7, "pin: a pin of your own replaces ours and is left alone")
  -- A spot on a building's map goes on the zone's map.
  local oldInfo, oldW, oldM = C_Map.GetMapInfo, C_Map.GetWorldPosFromMapPos, C_Map.GetMapPosFromWorldPos
  C_Map.GetMapInfo = function(id) return ({ [500] = { mapType = 5, parentMapID = 3 }, [3] = { mapType = 3, parentMapID = 1 } })[id] end
  C_Map.GetWorldPosFromMapPos = function(id, v) return 1, { x = v.x, y = v.y } end
  C_Map.GetMapPosFromWorldPos = function(c, w, override) return override, { x = 0.25, y = 0.75 } end
  ns.MapPin.Set(500, 0.5, 0.5, "Inn")
  check(pin.uiMapID == 3 and pin.x == 0.25 and pin.y == 0.75, "pin: a spot inside a building goes on the zone's map")
  C_Map.GetMapInfo, C_Map.GetWorldPosFromMapPos, C_Map.GetMapPosFromWorldPos = oldInfo, oldW, oldM
  ns.MapPin.Release()
end

-- Crafteer ----------------------------------------------------------------------------------------

LOADED.Crafteer = true
disable(su); enable(su)
check(not SkillUp.Running() and noticeShown(su, L.SKILLUP_CRAFTEER_NOTICE) == true and SkillUp.RouteWanted() == nil, "crafteer: waits with a notice while Crafteer is loaded")
LOADED.Crafteer = nil
disable(su); enable(su)
check(SkillUp.Running() and noticeShown(su, L.SKILLUP_CRAFTEER_NOTICE) == false, "crafteer: runs once Crafteer is gone")
SkillUp.ProfessionNames = oldNames
SkillUp.route = nil

-- Questie's own trainer lists, read only while Questie is there.
check(ns.QuestieDB.Trainers(165) == nil, "questie: no trainer list without Questie")
QuestieLoader = { ImportModule = function(_, name) return name == "Townsfolk" and { professionTrainers = { [165] = { 3007, "x", 5564 } } } or nil end }
local trainers = ns.QuestieDB.Trainers(165)
check(trainers and #trainers == 2 and trainers[1] == 3007, "questie: a profession's trainers from Questie's list")
QuestieLoader = nil

-- Learning: the skill a recipe asks comes from the item that teaches it (Elixir of Lesser Agility's
-- recipe asks 140, the table's old figure was 1); one only a trainer teaches is estimated 25 below
-- yellow until a trainer is seen.
check(ns.Test.LevelingRecipes.LearnSkill(ns.RecipeSources[2333]) == 140, "learn: a recipe item's required skill (Lesser Agility at 140, not 1)")
check(ns.Test.LevelingRecipes.LearnSkill(ns.RecipeSources[2337]) == 60, "learn: a trainer recipe's skill is estimated below yellow")
check(ns.Test.LevelingRecipes.LearnSkill({ 171, 0, 10, 30 }) == 1, "learn: the estimate never goes under 1")

-- Bad luck: a step's crafts cover its expected count plus `sure` standard deviations; certain
-- (orange) points need no spare.
local G = { id = 1, name = "G", yellow = 10, gray = 30, points = 1, learned = true, reagents = { { 1, 1 } } }
local plain = Plan.Run({ from = 15, to = 25, recipes = { G }, market = market, cap = 75 })
local sure = Plan.Run({ from = 15, to = 25, recipes = { G }, market = market, cap = 75, sure = 1.28 })
check(sure.steps[1].crafts > plain.steps[1].crafts and sure.steps[1].spare == sure.steps[1].crafts - plain.steps[1].crafts,
  "margin: green steps get spare crafts (" .. plain.steps[1].crafts .. " -> " .. sure.steps[1].crafts .. ")")
local orange = Plan.Run({ from = 1, to = 9, recipes = { G }, market = market, cap = 75, sure = 1.28 })
check(orange.steps[1].spare == 0, "margin: certain points need no spare")
-- A racial bonus (+15) makes recipes turn green and gray sooner: the same steps take more crafts, and a
-- recipe gray by skill + bonus is not used.
local bonus = Plan.Run({ from = 15, to = 25, recipes = { G }, market = market, cap = 75, skillBonus = 5 })
check(bonus.steps[1].crafts > plain.steps[1].crafts, "skill bonus: colours go by skill + bonus")
local gone = Plan.Run({ from = 15, to = 25, recipes = { G }, market = market, cap = 75, skillBonus = 15 })
check(#gone.steps == 0 or gone.reached == 15, "skill bonus: a recipe gray by skill + bonus gives nothing")
local saveInfo2 = C_TradeSkillUI.GetProfessionInfoBySkillLineID
C_TradeSkillUI.GetProfessionInfoBySkillLineID = function(line) if line == 202 then return { skillLevel = 200, maxSkillLevel = 225, skillModifier = 15 } end end
check(SkillUp.SkillBonus(202) == 15 and SkillUp.SkillBonus(171) == 0, "skill bonus: the game's skill modifier")
C_TradeSkillUI.GetProfessionInfoBySkillLineID = saveInfo2
