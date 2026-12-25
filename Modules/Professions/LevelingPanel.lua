-- Profession Leveling, the panel (part of the ExtrasSkillUp module; Leveling.lua plans, LevelingTrip.lua
-- makes the trip, LevelingText.lua holds its texts, tooltips and clicks, LevelingRows.lua draws its rows).
-- Drawn with Blizzard's own templates and art, so it reads as part of the profession window:
--   * the way in is a side tab under the profession tabs (LargeSideTabButtonTemplate, as the
--     Character and Bank windows' tabs and Stockpile's on the merchant window), lit while open;
--   * the panel (DefaultPanelBaseTemplate) docks against the side tabs, with the profession window's
--     header band (Profession-Background-Template2) and, inside the client's inset frame, the art the
--     craft page has behind the profession's recipes (Professions.GetProfessionBackgroundAtlas);
--   * the header, two lines: one dropdown "To 300 · Cheapest" (WowStyle1DropdownTemplate: the targets,
--     then Cheapest / Fastest) left, the money right, small: "Spend 196g  After selling 24g" (green "+2g"
--     when it earns; After selling is the figure Cheapest is chosen by), only the spend when nothing
--     is sold back; its tooltip has the parts and how old the auction prices are;
--   * one list (WowScrollBoxList + MinimalScrollBar) in sections under the recipe list's category bars
--     (common-button-list-collapseexpand with its -/+ glyphs, gold Game15Font_Shadow), each folded with
--     a click (module.db.closed): Next (the step now; for a craft its materials with have/need, what to
--     buy where and for how much, what is in the bank, "You can make N now"; for a learn or rank
--     step where to get it), Later (the steps after it: name ×crafts, "from to to · sell them", the cost
--     when it has one; no figure when selling pays for it), the bar's span only when not the header's, Trip (the stops in the order to walk them: where, how far, what to get there), Left out (each
--     with Bring Back);
--   * Start Trip on the Trip bar; Plan Again in the target menu while the plan is kept, and a line on
--     top of the list when planning again would spend less;
--   * the footer, under the list, only while it has a button: Check Prices (auction house open),
--     Shopping List (Auctionator; right-click adds or leaves out what merchants sell);
--   * a gold * after the route's recipes in Blizzard's recipe list (listMark), our own font string
--     on the row kept in a weak table.
-- Nothing of Blizzard's is written: our frames, anchored to theirs; hooks only.
-- Clicks: a craft step opens its recipe with the amount filled (the window's own Create crafts it);
-- right-click leaves a recipe out. A learn or rank step pins where to get it; a
-- recipe sold at the auction house is searched there instead while the house is open. A material: Check Prices for it at the auction
-- house, then Blizzard's Buy tab; Alt-click pins its nearest merchant; Shift-click links it. A stop:
-- the pin on it, and the trip follows from there.
local _, ns = ...
local SkillUp = ns.SkillUp
local Text, Rows = ns.LevelingText, ns.LevelingRows
assert(SkillUp and Text and Rows, "LevelingPanel.lua loads after Leveling.lua, LevelingText.lua and LevelingRows.lua (ForeverGearbox.toc)")

local Kit = ns.Kit
local L = ns.L
local module = SkillUp.module

local WIDTH = 384
-- The header band under the title bar, as tall as the craft window's (its recipe list starts 72 below
-- its top: Blizzard_ProfessionsCrafting.xml), so the two windows' lists start level side by side.
local HEAD = 52
local HEAD_ROW = -46 -- its one row, in the middle: the menu, what you spend and where you end up
local LINE_GAP = 7  -- the two money lines sit this far above and below the row's middle
local FOOT, NO_FOOT = 38, 4 -- where the list ends: above the footer's buttons, or near the bottom without them
-- Footer buttons: 22 high, centered in the strip under the list; their outer edges on the list
-- pane's (13 in from the left, 8 from the right).
local FOOT_Y, FOOT_LEFT, FOOT_RIGHT = 8, 13, -8
local TAB_ROOM = 40
local SOFT, STOP_ICONS = Text.SOFT, Text.STOP_ICONS
local GOLD, GREEN, WHITE, RED = Kit.Colors.gold, Kit.Colors.green, Kit.Colors.white, Kit.Colors.red
local STAR = "|cffffd100*|r"
-- The side tab: a closed book (a guide to follow), the player's pick. Was a map (INV_Misc_Map_01),
-- whose red marks read as "crossed out", then a scroll (INV_Scroll_03), which didn't fit.
local TAB_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local HEIGHT = { header = 28, step = 36, next = 40, material = 24, line = 20, ready = 20, craft = 30,
    stop = 36, thing = 22, note = 34, toggle = 26, compare = 22 }
local coins, stepFigure = SkillUp.Coins, SkillUp.StepFigure
local modeLabel, qualityName, thingText = Text.ModeLabel, Text.QualityName, Text.ThingText
local simpleTip, stepTip, materialTip, stopTip = Text.SimpleTip, Text.StepTip, Text.MaterialTip, Text.StopTip
local skippedMenu, clickStep, clickItem, clickStop = Text.SkippedMenu, Text.ClickStep, Text.ClickItem, Text.ClickStop
local hasAtlas, setAtlas, init = Rows.HasAtlas, Rows.SetAtlas, Rows.Init

local panel, tab, scrollBox, dataProvider, targetMenu, totalText, netText
local checkButton, sendButton, emptyText, setFooter
local attached = false

-- The list ------------------------------------------------------------------------------------------

local function folded(key) return module.db.closed[key] == true end

-- The "2 skipped" link: its click lists them.
local function skippedLink(count)
    if (count or 0) <= 0 then return nil end
    return { text = L.SKILLUP_SKIPPED_COUNT:format(count), title = L.SKILLUP_LEFT_OUT, tip = L.SKILLUP_SKIPPED_TIP,
        click = function(self) skippedMenu(self) end }
end

local function header(add, key, label, figure, link)
    local closed = folded(key)
    add({ kind = "header", label = label, figure = figure, link = link, closed = closed, click = function()
        module.db.closed[key] = not closed or nil
        SkillUp.OnRoute()
    end })
    return not closed
end

-- What a material of the step still takes, at the row's right: "have all" (green), "make 3" when
-- the plan makes it; nothing when it is bought, since the Shopping Trip below says where and for how
-- much (the material's tooltip says it too, for a folded trip).
function SkillUp.MaterialFigure(need, have, row)
    if have >= need then return L.SKILLUP_HAVE_ALL, GREEN end
    if row and row.craft then return L.SKILLUP_MAKE_SHORT:format(row.craft.crafts), SOFT end
    return "", WHITE
end

local function materialRow(add, reagent, step, byItem, indent)
    local itemID, perCraft = reagent[1], reagent[2]
    local need = perCraft * step.crafts
    local have = SkillUp.Have(itemID, reagent.alts)
    local row = byItem[itemID]
    local right, color = SkillUp.MaterialFigure(need, have, row)
    local sold = SkillUp.KnownSeller(itemID)
    add({ kind = "material", itemID = itemID, icon = C_Item.GetItemIconByID(itemID), indent = indent,
        text = qualityName(itemID) .. "  |cffbbab8f" .. L.SKILLUP_HAVE_NEED:format(math.min(have, need), need) .. "|r",
        right = right, rightColor = color, merchant = sold, merchantUsed = row and row.source == "merchant",
        click = function() clickItem(itemID) end, tip = function(self) materialTip(self, itemID, row) end })
    -- What the bank holds of the rest (Forever crafts from the bags only): take it out before crafting.
    local banked = math.min(SkillUp.InBank(itemID, reagent.alts), math.max(0, need - have))
    if banked > 0 then
        add({ kind = "line", indent = indent + 24, color = GOLD, text = L.SKILLUP_IN_BANK:format(banked) })
    end
end

-- How many crafts the bags allow now (the recipe info's numAvailable, else counted).
-- How many crafts the bags allow now: the game's count for a learned recipe, else the materials in the
-- bags (any of a slot's alternatives).
local function craftable(step)
    local t = C_TradeSkillUI
    if step.recipe.learned and t and t.GetCraftableCount then
        local n = t.GetCraftableCount(step.recipe.id)
        if Kit.IsNumber(n) then return n end
    end
    local n = math.huge
    for _, reagent in ipairs(step.recipe.reagents or {}) do
        local held = 0
        for _, id in ipairs(reagent.alts and #reagent.alts > 0 and reagent.alts or { reagent[1] }) do
            held = held + SkillUp.InBags(id)
        end
        n = math.min(n, math.floor(held / math.max(reagent[2], 1)))
    end
    return n == math.huge and 0 or n
end

local function nextSection(add, step, byItem)
    add({ kind = "next", step = step, click = function(b) clickStep(step, b) end, tip = function(self) stepTip(self, step) end })
    if step.kind == "craft" or step.kind == "make" then
        for _, reagent in ipairs(step.recipe.reagents or {}) do materialRow(add, reagent, step, byItem, 40) end
        local can = math.min(craftable(step), step.crafts)
        if can > 0 then
            add({ kind = "ready", indent = 40, color = GREEN,
                text = can >= step.crafts and L.SKILLUP_CAN_ALL or L.SKILLUP_CAN_SOME:format(can) })
        end
        -- No Craft button: a click on the step opens its recipe with the amount filled, and the
        -- profession window's own Create does the rest.
    elseif step.kind == "learn" or step.kind == "rank" then
        local text, icon = Text.LearnHint(step)
        add({ kind = "line", indent = 40, text = text, icon = icon })
    end
end

local function tripSection(add, route)
    local trip = SkillUp.Trip(route)
    if not trip then return end
    -- No total on the bar: the header says what you spend. The number of stops only while folded,
    -- to say what the folded section holds.
    local count = folded("trip") and #trip.stops > 0 and tostring(#trip.stops) or nil
    -- Start Trip on the bar, while a stop is left to go to.
    local start = SkillUp.NextStop(trip) and { text = L.SKILLUP_START_TRIP, title = L.SKILLUP_START_TRIP,
        tip = L.SKILLUP_START_TRIP_TIP, color = GOLD, click = function() SkillUp.StartTrip() end } or nil
    if not header(add, "trip", L.SKILLUP_TRIP, count, start) then return end
    if #trip.stops == 0 and #trip.unknown == 0 then
        add({ kind = "line", text = L.SKILLUP_TRIP_NONE })
    end
    for index, stop in ipairs(trip.stops) do
        add({ kind = "stop", stop = stop, index = index, click = function() clickStop(stop) end,
            tip = function(self) stopTip(self, stop, index) end })
        for _, thing in ipairs(stop.things) do
            local icon = thing.itemID and C_Item.GetItemIconByID(thing.itemID)
                or (thing.recipe and thing.recipe.icon) or STOP_ICONS.trainer
            local right = thing.feeUnknown and L.SKILLUP_FEE_UNKNOWN or (thing.cost and (thing.cost > 0 and coins(thing.cost) or L.SKILLUP_FREE)) or "?"
            add({ kind = "thing", itemID = thing.itemID, icon = icon, text = thingText(thing), right = right,
                click = thing.itemID and function() clickItem(thing.itemID) end or nil,
                tip = thing.itemID and function(self) materialTip(self, thing.itemID, thing.row) end or nil })
        end
    end
    if #trip.unknown > 0 then
        add({ kind = "line", text = L.SKILLUP_NO_SELLER, color = RED })
        for _, thing in ipairs(trip.unknown) do
            add({ kind = "thing", itemID = thing.itemID, icon = thing.itemID and C_Item.GetItemIconByID(thing.itemID),
                text = thingText(thing), right = "?", rightColor = SOFT,
                click = thing.itemID and function() clickItem(thing.itemID) end or nil,
                tip = thing.itemID and function(self) materialTip(self, thing.itemID, thing.row) end or nil })
        end
    end
    -- Shopping List is in the footer, under the list.
end

---The panel's rows for a route, in order (the checks read them).
function SkillUp.Rows(route)
    local rows = {}
    local function add(d)
        d.height = HEIGHT[d.kind] or 24
        rows[#rows + 1] = d
    end
    local result = route and route.result
    if not result then return rows end
    local byItem = {}
    for _, row in ipairs(result.shopping) do byItem[row.itemID] = row end
    local steps = result.steps
    -- The plan's facts on the Later bar ("133 crafts · 2 skipped"), on Next's when nothing comes later.
    -- The skill it goes from and to is on the craft window's rank bar and in the target menu.
    -- A kept plan that planning again would make cheaper: a line on top says how much; its click plans
    -- again (Plan Again is also in the target menu).
    if route.kept and route.saving and not route.planning then
        local line = route.line
        add({ kind = "note", text = L.SKILLUP_SAVING:format(coins(route.saving)) .. " " .. L.SKILLUP_SAVING_CLICK,
            color = GREEN, click = function() SkillUp.PlanAgain(line) end,
            tip = function(self) simpleTip(self, L.SKILLUP_PLAN_AGAIN, L.SKILLUP_PLAN_AGAIN_TIP) end })
    end
    -- What the other plan would change; a click switches to it.
    -- One short line of plain text (a click would drop the kept plan and plan everything again; the
    -- menu above switches); its tooltip has the sentence, what a stop is, and where to switch.
    local compare, same = SkillUp.CompareShort(route)
    if compare and not route.planning then
        local mode = route.other.mode
        local long = SkillUp.CompareText(route)
        add({ kind = "compare", text = compare, plain = true,
            tip = function(self)
                if GameTooltip:IsForbidden() then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(modeLabel(mode), 1, 1, 1)
                GameTooltip:AddLine(long, 1, 0.82, 0, true)
                GameTooltip:AddLine(L.SKILLUP_COMPARE_TIP, SOFT[1], SOFT[2], SOFT[3], true)
                if not same then GameTooltip:AddLine(L.SKILLUP_COMPARE_SWITCH, 0, 1, 0, true) end
                GameTooltip:Show()
            end })
    elseif route.comparing and not route.planning then
        -- Its place, held while the comparison is made: the list doesn't jump when it comes in.
        add({ kind = "compare", text = L.SKILLUP_COMPARING:format(modeLabel(route.comparing)) })
    end
    local skipped = #SkillUp.LeftOut(route.line)
    local later = 0
    for i = 2, #steps do later = later + (steps[i].kind == "craft" and steps[i].crafts or 0) end
    if steps[1] and header(add, "next", L.SKILLUP_NEXT, nil, skippedLink(#steps == 1 and skipped or 0)) then
        nextSection(add, steps[1], byItem)
    end
    if #steps > 1 and header(add, "later", L.SKILLUP_LATER, later > 0 and L.SKILLUP_SUMMARY:format(later) or nil, skippedLink(skipped)) then
        for i = 2, #steps do
            local step = steps[i]
            add({ kind = "step", step = step, click = function(b) clickStep(step, b) end, tip = function(self) stepTip(self, step) end })
        end
    end
    if result.stuck then
        local text = #steps > 0 and L.SKILLUP_STOPS_AT:format(result.reached) or L.SKILLUP_NO_ROUTE:format(result.reached)
        local click
        if skipped > 0 then
            text = text .. " " .. L.SKILLUP_LEFT_OUT_HINT
            click = function() skippedMenu(panel) end
        end
        add({ kind = "note", text = text, color = RED, click = click })
    end
    if result.unpriced then add({ kind = "note", text = L.SKILLUP_UNPRICED_NOTE, color = GOLD }) end
    tripSection(add, route)
    return rows
end

-- Recipe list marks -----------------------------------------------------------------------------------

local stars = setmetatable({}, { __mode = "k" }) -- Blizzard's row -> our star
local routeIDs = {}

local function markRow(row)
    if type(row) ~= "table" or not row.GetElementData then return end
    local node = row:GetElementData()
    local data = node and (node.GetData and node:GetData() or node.data)
    local info = data and data.recipeInfo
    local on = module.enabled and SkillUp.Running() and module.db.listMark and info and routeIDs[info.recipeID]
    if on and not stars[row] and row.Label then
        stars[row] = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        stars[row]:SetPoint("LEFT", row.Label, "RIGHT", 2, 0)
        stars[row]:SetText(STAR)
    end
    if stars[row] then stars[row]:SetShown(on and true or false) end
end

local function markList()
    routeIDs = {}
    local result = SkillUp.route and SkillUp.route.result
    for _, step in ipairs(result and result.steps or {}) do
        if step.kind == "craft" or step.kind == "make" then routeIDs[step.recipe.id] = true end
    end
    local page = _G.ProfessionsFrame and _G.ProfessionsFrame.CraftingPage
    local box = page and page.RecipeList and page.RecipeList.ScrollBox
    if box and box.ForEachFrame then box:ForEachFrame(markRow) end
end

-- The panel ----------------------------------------------------------------------------------------

local function craftPageShown()
    local frame = _G.ProfessionsFrame
    local page = frame and frame.CraftingPage
    return frame and frame:IsShown() and page and page:IsShown() and true or false
end

local function tabWanted()
    return module.enabled and SkillUp.Running() and craftPageShown() and SkillUp.ListHasSkillUps()
end

-- Where the panel goes: right of the side tabs, else left of the window when the screen has no room.
function SkillUp.DockSpot(frameLeft, frameRight, screenRight, room, width)
    if not (Kit.IsNumber(frameLeft) and Kit.IsNumber(frameRight) and Kit.IsNumber(screenRight)) then return "right", room end
    if frameRight + room + width <= screenRight then return "right", room end
    if frameLeft - width - 2 >= 0 then return "left", -2 end
    return "right", math.max(room - (frameRight + room + width - screenRight), -width)
end

local function dock()
    local frame = _G.ProfessionsFrame
    if not (panel and frame) then return end
    local overview = frame.ProfessionsOverviewTab
    local width = type(overview) == "table" and overview.GetWidth and overview:GetWidth()
    local room = Kit.IsNumber(width) and width > 10 and width or TAB_ROOM
    local screenRight
    local ui, fs, us = UIParent:GetRight(), frame:GetEffectiveScale(), UIParent:GetEffectiveScale()
    if Kit.IsNumber(ui) and Kit.IsNumber(fs) and Kit.IsNumber(us) and fs > 0 then screenRight = ui * us / fs end
    local side, x = SkillUp.DockSpot(frame:GetLeft(), frame:GetRight(), screenRight, room, WIDTH)
    panel:ClearAllPoints()
    if side == "left" then
        panel:SetPoint("TOPRIGHT", frame, "TOPLEFT", x, 0)
        panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", x, 0)
    else
        panel:SetPoint("TOPLEFT", frame, "TOPRIGHT", x, 0)
        panel:SetPoint("BOTTOMLEFT", frame, "BOTTOMRIGHT", x, 0)
    end
end

local function professionArt()
    local rules = _G.Professions
    if type(rules) ~= "table" or type(rules.GetProfessionBackgroundAtlas) ~= "function"
        or type(rules.GetProfessionInfo) ~= "function" then return nil end
    local ok, atlas = pcall(function() return rules.GetProfessionBackgroundAtlas(rules.GetProfessionInfo()) end)
    return ok and type(atlas) == "string" and hasAtlas(atlas) and atlas or nil
end

local function checkLabel()
    local check = SkillUp.Check
    if check and check.Running() then return L.SKILLUP_CHECKING:format(math.min(check.done + 1, check.total), check.total) end
    return L.SKILLUP_CHECK
end

-- What you spend up front (materials, training, recipes), as money like the list's ("192g"), "+"
-- after it while a material has no price.
function SkillUp.SpendText(result)
    local pay = (result.spend or 0) + (result.fees or 0)
    return coins(pay) .. (result.unpriced and "+" or "")
end

-- The header's figure, the one Cheapest is chosen by: what the route costs once what it makes is sold
-- to merchants ("24g", white like the list's money), or what it earns ("+82s", green). Where nothing
-- is sold back, or a material has no price, it is what you spend. Words only when there is no figure.
function SkillUp.TotalText(result)
    if not result then return "", WHITE end
    local pay = (result.spend or 0) + (result.fees or 0)
    if not result.unpriced and (result.back or 0) > 0 then
        local total = result.total or 0
        if total < 0 then return "+" .. coins(-total), GREEN end
        if total == 0 then return L.SKILLUP_COSTS_NOTHING, GOLD end
        return coins(total), WHITE
    end
    if pay <= 0 and result.unpriced then return L.SKILLUP_TOTAL_UNKNOWN, SOFT end
    if pay <= 0 then return L.SKILLUP_COSTS_NOTHING, GOLD end
    return SkillUp.SpendText(result), WHITE
end

local function hex(c)
    return ("|cff%02x%02x%02x"):format(c[1] * 255, c[2] * 255, c[3] * 255)
end

-- The header's money: what you pay up front ("Up front 196g", gold label) and, where something is
-- sold back, under it in smaller type what the route costs in the end ("In the end 24g", tan
-- label; the figure green when it earns). Each its own string: one string with a line break
-- shows only its first line. Otherwise the one figure, unlabelled: what you spend.
function SkillUp.HeaderText(result)
    local total, color = SkillUp.TotalText(result)
    if not result or result.unpriced or (result.back or 0) <= 0 then return hex(color) .. total .. "|r", nil end
    return ("%s%s|r %s"):format(hex(GOLD), L.SKILLUP_HEAD_SPEND, SkillUp.SpendText(result)),
        ("%s%s|r %s%s|r"):format(hex(SOFT), L.SKILLUP_HEAD_NET, hex(color), total)
end

-- When the auction prices the route buys at were seen: the oldest, or nil when it buys nothing there.
local function pricesSeen(result)
    local oldest
    for _, row in ipairs(result and result.shopping or {}) do
        if not row.craft and (row.missing or 0) > 0 and (row.source == "auction" or row.source == "listings") then
            local seenAt
            if row.source == "listings" and SkillUp.ListingCost then
                seenAt = select(2, SkillUp.ListingCost(row.itemID, row.missing))
            end
            if not Kit.IsNumber(seenAt) then seenAt = select(2, SkillUp.AuctionPrice(row.itemID)) end
            if Kit.IsNumber(seenAt) and (not oldest or seenAt < oldest) then oldest = seenAt end
        end
    end
    return oldest
end


-- What a list of rows shows, as text: two lists with the same key look the same.
function SkillUp.RowsKey(rows)
    local parts = {}
    for _, d in ipairs(rows) do
        local p = {}
        for k, v in pairs(d) do
            local t = type(v)
            if t == "string" or t == "number" or t == "boolean" then p[#p + 1] = k .. "=" .. tostring(v) end
        end
        table.sort(p)
        if d.link then p[#p + 1] = "link=" .. d.link.text end
        if d.step then
            local title, sub = SkillUp.StepText(d.step)
            p[#p + 1] = title .. "|" .. sub .. "|" .. (stepFigure(d.step))
        end
        if d.stop then
            p[#p + 1] = table.concat({ SkillUp.StopTitle(d.stop) or "", Text.StopWhere(d.stop) or "",
                tostring(d.stop.cost), tostring(SkillUp.Following(d.stop)), tostring(SkillUp.StopDone(d.stop)) }, "|")
        end
        parts[#parts + 1] = table.concat(p, ",")
    end
    return table.concat(parts, "\n")
end

local shownKey, shownRows -- the key of the rows on screen, and those rows

-- The list, its pane and frame end above the footer while it has a button, else near the bottom.
local footerShown
setFooter = function(shown)
    if shown == footerShown or not panel then return end
    footerShown = shown
    local bottom = shown and FOOT or NO_FOOT
    panel.pane:SetPoint("BOTTOMRIGHT", -8, bottom + 5)
    panel.inset:SetPoint("BOTTOMRIGHT", -3, bottom)
    scrollBox:SetPoint("BOTTOMRIGHT", -26, bottom + 6)
end

local function refresh()
    if not panel then return end
    markList()
    local show = tabWanted() and module.db.panelShown
    if tab then
        tab:SetShown(tabWanted() and true or false)
        if tab.SetChecked then tab:SetChecked(show and true or false) end
    end
    if not show then panel:Hide() return end
    dock()
    panel:Show()
    local art = professionArt()
    if art then panel.art:SetAtlas(art); panel.art:Show() else panel.art:Hide() end
    local route = SkillUp.route
    local result = route and route.result
    -- Header line 1: the target and the mode. Line 2: the plan's size, the net, what you spend.
    targetMenu:SetShown(route ~= nil)
    if targetMenu.SetDefaultText and route then
        targetMenu:SetDefaultText(L.SKILLUP_TO:format(route.target) .. " · " .. modeLabel(module.db.mode))
    end
    if targetMenu.GenerateMenu then targetMenu:GenerateMenu() end
    local head, net = SkillUp.HeaderText(result)
    -- Two figures: up front above, in the end below and smaller; one: centred in the row.
    totalText:SetText(head)
    totalText:SetTextColor(1, 1, 1)
    totalText:ClearAllPoints()
    -- Both anchors carry the same height: the left one sets it too, and at 0 put both lines on one.
    local lift = net and LINE_GAP or 0
    totalText:SetPoint("RIGHT", panel, "TOPRIGHT", -15, HEAD_ROW + lift)
    totalText:SetPoint("LEFT", targetMenu, "RIGHT", 8, lift) -- never under the menu
    netText:SetText(net or "")
    netText:SetShown(net ~= nil)
    totalText.result = result
    totalText.seen = pricesSeen(result)
    -- After it, where you end up once you sell what you make, by colour.
    local items = {}
    for _, row in ipairs(result and result.shopping or {}) do
        if not row.craft and row.missing > 0 and row.source ~= "merchant" then items[#items + 1] = row.itemID end
    end
    local houseOpen = ns.Kit.AuctionHouseOpen()
    checkButton:SetShown(houseOpen and #items > 0 or false)
    checkButton.items = items
    checkButton:SetText(checkLabel())
    -- Footer: the auction house's buttons, Check Prices (while it is open) and Shopping List (with
    -- Auctionator); without either there is no footer and the list takes its room.
    local trip = result and SkillUp.Trip(route)
    local canSend = trip ~= nil and ns.Auctionator.CanSendList()
    sendButton:SetShown(canSend and true or false)
    if canSend then
        local list = SkillUp.ListToSend(route)
        local sent = SkillUp.sent and GetTime() < SkillUp.sent.untilTime and SkillUp.sent.text
        sendButton:SetText(sent or L.SKILLUP_SEND)
        sendButton:SetEnabled(not sent and #list.items > 0)
        sendButton.tip = #list.items > 0 and L.SKILLUP_SEND_TIP:format(list.name) or L.SKILLUP_SEND_NOTHING
    end
    setFooter(checkButton:IsShown() or sendButton:IsShown())
    -- The list.
    -- Re-plans come often (bags, prices) and mostly change nothing on screen: the list is only rebuilt
    -- when what it shows changed, and then keeps where it was scrolled to.
    local rows = SkillUp.Rows(route)
    local key = SkillUp.RowsKey(rows)
    if key == shownKey and shownRows and #shownRows == #rows then
        -- Looks the same: the rows on screen take the new route's data (their clicks act on the
        -- route now shown, not on the one before), without rebuilding a frame.
        for i, d in ipairs(rows) do
            local old = shownRows[i]
            for k in pairs(old) do old[k] = nil end
            for k, v in pairs(d) do old[k] = v end
        end
    else
        shownKey, shownRows = key, rows
        if ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition and CreateDataProvider then
            dataProvider = CreateDataProvider(rows)
            scrollBox:SetDataProvider(dataProvider, ScrollBoxConstants.RetainScrollPosition)
        else
            dataProvider:Flush()
            dataProvider:InsertTable(rows)
        end
    end
    local message
    if not route then
        message = (SkillUp.readFailed and L.SKILLUP_EMPTY_FAILED) or (SkillUp.readDone and L.SKILLUP_EMPTY_NONE)
            or L.SKILLUP_EMPTY_READING
    elseif route.target <= route.skill then message = L.SKILLUP_EMPTY_DONE
    elseif not result and route.planning then message = L.SKILLUP_PLANNING end
    emptyText:SetText(message or "")
    emptyText:SetShown(message ~= nil)
end

local refreshSoon = Kit.Coalesce(module, 0.05, function() refresh() end)
SkillUp.OnRoute = function() refreshSoon() end

function SkillUp.HidePanel()
    if panel then panel:Hide() end
    if tab then tab:Hide() end
    routeIDs = {}
    local page = _G.ProfessionsFrame and _G.ProfessionsFrame.CraftingPage
    local box = page and page.RecipeList and page.RecipeList.ScrollBox
    if box and box.ForEachFrame then box:ForEachFrame(markRow) end
end

local function setOpen(open)
    module.db.panelShown = open and true or false
    refresh()
    if open and not SkillUp.Current() then SkillUp.Replan(true) end
end

local function newPanel(frame)
    -- Named: the template names its children "$parent…"; unnamed, they'd take ProfessionsFrame's name.
    -- (Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml; SetTitle from TitledPanelMixin)
    local f = CreateFrame("Frame", "ForeverGearboxLevelingPanel", frame, "DefaultPanelBaseTemplate")
    f:SetTitle(L.SKILLUP_TITLE)
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButtonDefaultAnchors")
    local ground = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    ground:SetPoint("TOPLEFT", 5, -20)
    ground:SetPoint("BOTTOMRIGHT", 0, 0)
    ground:SetColorTexture(4 / 255, 3 / 255, 2 / 255, 1)
    local pane = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    pane:SetPoint("TOPLEFT", 13, -(20 + HEAD + 5))
    pane:SetPoint("BOTTOMRIGHT", -8, FOOT + 5)
    f.pane = pane
    setAtlas(pane, "Professions-background-summarylist", 26 / 255, 19 / 255, 13 / 255, 1)
    f.art = f:CreateTexture(nil, "BACKGROUND", nil, -6)
    f.art:SetAllPoints(pane)
    f.art:SetAlpha(0.6)
    f.art:Hide()
    local band = f:CreateTexture(nil, "BACKGROUND", nil, -4)
    band:SetPoint("TOPLEFT", 5, -20)
    band:SetPoint("TOPRIGHT", 0, -20)
    band:SetHeight(HEAD)
    local window = C_Texture.GetAtlasInfo("Profession-Background-Template2")
    if window and Kit.IsNumber(window.topTexCoord) then
        local top, bottom = window.topTexCoord, window.bottomTexCoord
        band:SetTexture(window.file or window.filename)
        band:SetTexCoord(window.leftTexCoord, window.rightTexCoord, top, top + (bottom - top) * HEAD / 570)
    else
        band:Hide()
    end
    local inset = f:CreateTexture(nil, "BORDER")
    inset:SetPoint("TOPLEFT", 8, -(20 + HEAD))
    inset:SetPoint("BOTTOMRIGHT", -3, FOOT)
    f.inset = inset
    if hasAtlas("common-insideframe") then inset:SetAtlas("common-insideframe") else inset:Hide() end
    return f
end

-- The width a UIPanelButtonTemplate button needs for the longest of `labels`: the text plus the
-- template's end caps, at least 80. Leaves the last label set.
local function fitWidth(button, labels)
    local text, widest = button:GetFontString(), 0
    for _, label in ipairs(labels) do
        button:SetText(label)
        local w = text and text:GetStringWidth() or 0
        if Kit.IsNumber(w) and w > widest then widest = w end
    end
    return math.max(80, math.ceil(widest) + 28)
end

local function newTab(frame)
    local t = CreateFrame("Frame", nil, frame, "LargeSideTabButtonTemplate")
    t.Icon:SetTexture(TAB_ICON)
    t:SetFillToInterior(true)
    t.tooltipText = L.SKILLUP_TITLE
    function t.GetTooltipTextSetupFunction()
        return function(tip)
            tip:SetText(L.SKILLUP_TITLE, 1, 1, 1)
            local route = SkillUp.route
            local name = route and SkillUp.ProfessionName(route.line)
            if name then tip:AddLine(L.SKILLUP_TAB_TIP:format(name, route.skill), 1, 0.82, 0) end
            return true
        end
    end
    t:SetCustomOnMouseUpHandler(function(_, button, upInside)
        if button == "LeftButton" and upInside ~= false then setOpen(not module.db.panelShown) end
    end)
    return t
end

-- Under the last profession tab showing, 2 below it as Blizzard spaces its own.
local function placeTab()
    local frame = _G.ProfessionsFrame
    if not (tab and frame) then return end
    local above = frame.ProfessionsOverviewTab
    for _, other in ipairs(frame.rightProfessionTabs or {}) do
        if other ~= tab and other.IsShown and other:IsShown() then above = other end
    end
    tab:ClearAllPoints()
    if type(above) == "table" then tab:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -2)
    else tab:SetPoint("TOPLEFT", frame, "TOPRIGHT", 0, -60) end
end

local function sync()
    placeTab()
    refresh()
end

function SkillUp.Attached() return attached end

---Builds the tab and the panel once Blizzard_Professions has loaded. Safe to call again.
function SkillUp.Attach()
    local frame = _G.ProfessionsFrame
    local page = frame and frame.CraftingPage
    if attached or not (frame and page) then
        if attached then sync() end
        return
    end
    attached = true
    tab = newTab(frame)
    tab:Hide()
    panel = newPanel(frame)
    panel:SetWidth(WIDTH)
    panel:EnableMouse(true)
    panel:Hide()
    panel.close:SetScript("OnClick", function() setOpen(false) end)

    -- One dropdown for both choices: the skill to reach, then Cheapest / Fastest (SkillUp.SetMode saves
    -- it and plans again). It reads "To 300 · Cheapest".
    targetMenu = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    targetMenu:SetPoint("LEFT", panel, "TOPLEFT", 16, HEAD_ROW)
    targetMenu:SetWidth(170) -- "To 300, Cheapest" whole, and room beside it for the money
    if targetMenu.SetupMenu then
        targetMenu:SetupMenu(function(_, root)
            local route = SkillUp.route
            if not route then return end
            for _, t in ipairs(SkillUp.Targets(route.line, route.skill, route.most)) do
                root:CreateRadio(L.SKILLUP_TO:format(t), function() return route.target == t end,
                    function() SkillUp.SetTarget(route.line, t) end)
            end
            root:CreateDivider()
            root:CreateTitle(L.SKILLUP_MODE)
            for _, mode in ipairs({ "cheapest", "fastest" }) do
                root:CreateRadio(modeLabel(mode), function() return (module.db.mode or "cheapest") == mode end,
                    function() SkillUp.SetMode(mode) end)
            end
            -- A kept plan keeps its recipes when prices change: planning again uses today's.
            if route.kept and not route.planning then
                root:CreateDivider()
                local text = route.saving and L.SKILLUP_PLAN_AGAIN_SAVES:format(coins(route.saving)) or L.SKILLUP_PLAN_AGAIN
                local button = root:CreateButton(text, function() SkillUp.PlanAgain(route.line) end)
                if button and button.SetTooltip then
                    button:SetTooltip(function(tip) GameTooltip_SetTitle(tip, L.SKILLUP_PLAN_AGAIN)
                        GameTooltip_AddNormalLine(tip, L.SKILLUP_PLAN_AGAIN_TIP) end)
                end
            end
        end)
    end
    targetMenu:HookScript("OnEnter", function(self) simpleTip(self, L.SKILLUP_MODE, L.SKILLUP_MODE_DESC) end)
    targetMenu:HookScript("OnLeave", GameTooltip_Hide)
    -- Across from the menu: what you pay up front and, under it in smaller type, what the route
    -- costs in the end ("+82s" green when it earns). Their tooltip has the parts.
    totalText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    totalText:SetPoint("RIGHT", panel, "TOPRIGHT", -15, HEAD_ROW)
    totalText:SetPoint("LEFT", targetMenu, "RIGHT", 8, 0) -- never under the menu
    totalText:SetJustifyH("RIGHT")
    totalText:SetWordWrap(false)
    netText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    netText:SetPoint("RIGHT", panel, "TOPRIGHT", -15, HEAD_ROW - LINE_GAP)
    netText:SetPoint("LEFT", targetMenu, "RIGHT", 8, -LINE_GAP)
    netText:SetJustifyH("RIGHT")
    netText:SetWordWrap(false)
    netText:Hide()
    local totalHit = CreateFrame("Frame", nil, panel) -- the whole space right of the menu, both lines
    totalHit:SetPoint("TOPLEFT", targetMenu, "TOPRIGHT", 4, 4)
    totalHit:SetPoint("BOTTOMRIGHT", panel, "TOPRIGHT", -13, HEAD_ROW - 14)
    totalHit:EnableMouse(true)
    totalHit:SetScript("OnEnter", function(self) Text.MoneyTip(self, totalText.result, totalText.seen) end)
    totalHit:SetScript("OnLeave", GameTooltip_Hide)

    checkButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    checkButton:SetHeight(22)
    checkButton:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", FOOT_LEFT, FOOT_Y)
    checkButton:SetScript("OnClick", function(self)
        local check = SkillUp.Check
        if not check then return end
        if check.Running() then check.Stop() else check.All(self.items or {}) end
    end)
    checkButton:SetScript("OnEnter", function(self) simpleTip(self, L.SKILLUP_CHECK, L.SKILLUP_CHECK_TIP) end)
    checkButton:SetScript("OnLeave", GameTooltip_Hide)
    checkButton:Hide()


    scrollBox = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 14, -(20 + HEAD + 6))
    scrollBox:SetPoint("BOTTOMRIGHT", -26, FOOT + 6)
    local bar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, -4)
    bar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 4)
    local view = CreateScrollBoxListLinearView()
    if view.SetElementExtentCalculator then
        view:SetElementExtentCalculator(function(_, d) return d.height or 24 end)
    else
        view:SetElementExtent(28)
    end
    if view.SetPadding then view:SetPadding(2, 2, 0, 0, 1) end
    view:SetElementInitializer("ForeverGearboxRowTemplate", init)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, bar, view)
    dataProvider = CreateDataProvider()
    scrollBox:SetDataProvider(dataProvider)

    emptyText = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyText:SetPoint("TOPLEFT", scrollBox, "TOPLEFT", 20, -60)
    emptyText:SetPoint("TOPRIGHT", scrollBox, "TOPRIGHT", -20, -60)
    emptyText:SetWordWrap(true)

    sendButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    sendButton:SetHeight(22)
    sendButton:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", FOOT_RIGHT, FOOT_Y)
    sendButton:SetScript("OnClick", function() SkillUp.SendList(SkillUp.route) end)
    -- Disabled buttons still show their tooltip, so the player learns why.
    if sendButton.SetMotionScriptsWhileDisabled then sendButton:SetMotionScriptsWhileDisabled(true) end
    sendButton:SetScript("OnEnter", function(self) simpleTip(self, L.SKILLUP_SEND, self.tip) end)
    sendButton:SetScript("OnLeave", GameTooltip_Hide)
    sendButton:Hide()
    -- Each as wide as its longest label, so nothing jumps while a label changes ("Checking 3/40",
    -- "12 on the list").
    checkButton:SetWidth(fitWidth(checkButton, { L.SKILLUP_CHECK, L.SKILLUP_CHECKING:format(88, 88) }))
    sendButton:SetWidth(fitWidth(sendButton, { L.SKILLUP_SEND, L.SKILLUP_SENT:format(888) }))
    checkButton:SetText(L.SKILLUP_CHECK)
    sendButton:SetText(L.SKILLUP_SEND)

    -- The window shows another profession, or another page (Specializations): the tab follows.
    module:Hook(frame, "RefreshRightTabs", sync)
    module:Hook(frame, "RightTabSelected", sync)
    module:HookScript(frame, "OnShow", function()
        if module.db.autoOpen then module.db.panelShown = true end
        sync()
        if not SkillUp.Current() then SkillUp.Replan() end
    end)
    module:HookScript(frame, "OnHide", function() if panel then panel:Hide() end end)
    module:HookScript(page, "OnShow", sync)
    module:HookScript(page, "OnHide", sync)
    module:HookScript(page, "OnSizeChanged", function() if panel:IsShown() then dock() end end)
    local mixin = _G.ProfessionsRecipeListRecipeMixin
    if mixin then module:Hook(mixin, "Init", markRow) end
    if module.db.autoOpen then module.db.panelShown = true end
    sync()
end
