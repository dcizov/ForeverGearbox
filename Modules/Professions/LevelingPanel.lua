-- Profession Leveling, the panel (part of the ExtrasSkillUp module; Leveling.lua plans, LevelingTrip.lua
-- makes the trip). Drawn with Blizzard's own templates and art, so it reads as part of the
-- profession window:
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
if not SkillUp then return end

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
local SOFT = { 0.73, 0.67, 0.56 } -- secondary text, the craft page's tan
local GOLD, GREEN, WHITE, RED = Kit.Colors.gold, Kit.Colors.green, Kit.Colors.white, Kit.Colors.red
local STAR = "|cffffd100*|r"
local MERCHANT_ICON = 132060  -- a merchant's bag
-- The side tab: a closed book (a guide to follow), the player's pick. Was a map (INV_Misc_Map_01),
-- whose red marks read as "crossed out", then a scroll (INV_Scroll_03), which didn't fit.
local TAB_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local STOP_ICONS = {
    merchant = 132060,
    trainer = "Interface\\Icons\\INV_Misc_Book_09",
    auction = "Interface\\Icons\\INV_Misc_Coin_01",
    mail = "Interface\\Icons\\INV_Letter_15",
}
local HEIGHT = { header = 28, step = 36, next = 40, material = 24, line = 20, ready = 20, craft = 30,
    stop = 36, thing = 22, note = 34, toggle = 26, compare = 22 }
local SLOT_FRAMES = { [1] = "Professions-Slot-Frame", [2] = "Professions-Slot-Frame-Green",
    [3] = "Professions-Slot-Frame-Blue", [4] = "Professions-Slot-Frame-Epic", [5] = "Professions-Slot-Frame-Legendary" }

local panel, tab, scrollBox, dataProvider, targetMenu, totalText, netText
local checkButton, sendButton, emptyText, setFooter
local attached = false

-- Text ----------------------------------------------------------------------------------------------

---Money in its two largest coins with the coins' colours: 96g, 6g 81s, 56s, 10s 50c.
function SkillUp.Coins(copper)
    copper = math.floor((copper or 0) + 0.5)
    local negative = copper < 0
    copper = math.abs(copper)
    local g, s, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    local G, S, C = g .. "|cffffd100g|r", s .. "|cffc7c7cfs|r", c .. "|cffeda55fc|r"
    local text
    if g >= 10 then text = G
    elseif g > 0 then text = s > 0 and (G .. " " .. S) or G
    elseif s > 0 then text = c > 0 and (S .. " " .. C) or S
    else text = C end
    return negative and ("-" .. text) or text
end
local coins = SkillUp.Coins

local function modeLabel(mode)
    return mode == "fastest" and L.SKILLUP_MODE_FASTEST or L.SKILLUP_MODE_CHEAPEST
end

local function change(n, fewerOne, fewerMany, moreOne, moreMany)
    if n == 0 then return nil end
    local a = math.abs(n)
    if n < 0 then return a == 1 and fewerOne or fewerMany:format(a) end
    return a == 1 and moreOne or moreMany:format(a)
end

-- The other plan's differences as signed figures ("-127 crafts", "+15s 86c"), in the order the
-- other mode cares about: Fastest's crafts and stops first, Cheapest's gold.
local function signed(n) return (n > 0 and "+" or "-") .. math.abs(n) end
function SkillUp.CompareShort(route)
    local long, same = SkillUp.CompareText(route)
    if not long or same then return long end
    local r, other = route.result, route.other
    local o = other.result
    local list = {}
    local dCrafts = (o.crafts or 0) - (r.crafts or 0)
    local dStops = (o.stops or 0) - (r.stops or 0)
    local dGold = math.floor((o.total or 0) - (r.total or 0) + 0.5)
    local crafts = dCrafts ~= 0 and (math.abs(dCrafts) == 1 and L.SKILLUP_DELTA_CRAFT or L.SKILLUP_DELTA_CRAFTS):format(signed(dCrafts)) or nil
    local stops = dStops ~= 0 and (math.abs(dStops) == 1 and L.SKILLUP_DELTA_STOP or L.SKILLUP_DELTA_STOPS):format(signed(dStops)) or nil
    local gold = math.abs(dGold) >= 100 and ((dGold > 0 and "+" or "-") .. coins(math.abs(dGold))) or nil
    local parts = other.mode == "fastest" and { crafts, stops, gold } or { gold, crafts, stops }
    for i = 1, 3 do if parts[i] then list[#list + 1] = parts[i] end end
    return L.SKILLUP_COMPARE_SHORT:format(modeLabel(other.mode), table.concat(list, " · ")), false
end

---What the other plan (Cheapest or Fastest) would change, as "Fastest: 2 fewer crafts, 3 fewer stops,
---49g more in the end." Nil while either has an unpriced material or they reach different skills.
function SkillUp.CompareText(route)
    local r, other = route and route.result, route and route.other
    local o = other and other.result
    if not (r and o) or r.unpriced or o.unpriced or r.reached ~= o.reached then return nil end
    local name = modeLabel(other.mode)
    local parts = {}
    local dGold = math.floor((o.total or 0) - (r.total or 0) + 0.5)
    local gold = math.abs(dGold) >= 100 and (dGold < 0 and L.SKILLUP_GOLD_LESS or L.SKILLUP_GOLD_MORE):format(coins(math.abs(dGold))) or nil
    local crafts = change((o.crafts or 0) - (r.crafts or 0), L.SKILLUP_FEWER_CRAFT, L.SKILLUP_FEWER_CRAFTS, L.SKILLUP_MORE_CRAFT, L.SKILLUP_MORE_CRAFTS)
    local stops = change((o.stops or 0) - (r.stops or 0), L.SKILLUP_FEWER_STOP, L.SKILLUP_FEWER_STOPS, L.SKILLUP_MORE_STOP, L.SKILLUP_MORE_STOPS)
    -- Fastest's gain first (crafts, stops), then the gold; for Cheapest the gold leads.
    if other.mode == "fastest" then
        parts = { crafts, stops, gold }
    else
        parts = { gold, crafts, stops }
    end
    local list = {}
    for i = 1, 3 do if parts[i] then list[#list + 1] = parts[i] end end
    if #list == 0 then return L.SKILLUP_COMPARE_SAME:format(name), true end
    return L.SKILLUP_COMPARE:format(name, table.concat(list, ", ")), false
end

local function ago(seenAt)
    local seconds = time() - seenAt
    if seconds < 90 then return L.SKILLUP_AGO_NOW end
    if seconds < 5400 then return L.SKILLUP_AGO_MINUTES:format(math.floor(seconds / 60 + 0.5)) end
    if seconds < 129600 then return L.SKILLUP_AGO_HOURS:format(math.floor(seconds / 3600 + 0.5)) end
    return L.SKILLUP_AGO_DAYS:format(math.floor(seconds / 86400 + 0.5))
end
SkillUp.Ago = ago

-- An item's name and quality. The client has only the items it has loaded: the names the panel
-- showed are kept (module.db.itemNames, per client language), so an item seen before shows its name
-- at once. One never seen is asked for, a placeholder shows meanwhile, and the panel redraws when it
-- arrives (GET_ITEM_INFO_RECEIVED, Leveling.lua).
local function knownNames()
    local db, locale = module.db, GetLocale and GetLocale() or ""
    if db.namesLocale ~= locale then
        db.itemNames, db.namesLocale = {}, locale
    end
    return db.itemNames
end

local function itemQuality(itemID)
    local q = itemID and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(itemID)
    return Kit.IsNumber(q) and q or nil
end

local function itemName(itemID)
    local known = knownNames()
    local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    if Kit.IsText(name, true) then
        local kept, q = known[itemID], itemQuality(itemID)
        if Kit.IsNumber(itemID) and not (type(kept) == "table" and kept[1] == name and kept[2] == q) then
            known[itemID] = { name, q }
        end
        return name
    end
    if Kit.IsNumber(itemID) and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
    local kept = known[itemID]
    if type(kept) == "table" and Kit.IsText(kept[1], true) then return kept[1], kept[2] end
    SkillUp.namesMissing = true
    return RETRIEVING_ITEM_INFO or "..."
end
SkillUp.ItemName = itemName

local function qualityName(itemID)
    local name, keptQuality = itemName(itemID)
    local q = itemQuality(itemID) or keptQuality
    local color = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    return color and color.hex and (color.hex .. name .. "|r") or name
end

local function rankName(cap)
    return (cap == 75 and L.SKILLUP_RANK_JOURNEYMAN) or (cap == 150 and L.SKILLUP_RANK_EXPERT) or L.SKILLUP_RANK_ARTISAN
end

local function times(n) return (" |cffffd100×%d|r"):format(n or 0) end

-- A step's title and its sub line. A craft: its name in white, ×crafts in gold; under it the skill it
-- covers and, when merchants pay for what it makes, "sell them".
function SkillUp.StepText(step)
    if step.kind == "craft" then
        local sub = L.SKILLUP_SPAN:format(step.from, step.to)
        if (step.back or 0) > 0 then sub = sub .. " · " .. L.SKILLUP_SELL_THEM end
        return step.recipe.name .. times(step.crafts), sub
    elseif step.kind == "make" then
        return step.recipe.name, L.SKILLUP_MAKE_SUB:format(step.crafts, (itemName(step.item)))
    elseif step.kind == "learn" then
        local learn = step.recipe.learn or {}
        local how = (learn.kind == "merchant" and L.SKILLUP_LEARN_MERCHANT) or (learn.kind == "auction" and L.SKILLUP_LEARN_AUCTION)
            or (learn.kind == "held" and L.SKILLUP_LEARN_HELD)
            or L.SKILLUP_LEARN_TRAINER
        return L.SKILLUP_LEARN:format(step.recipe.name), how:format(learn.skill or 0)
    elseif step.kind == "rank" then
        local rank = step.rank
        local how = rank.quest and L.SKILLUP_RANK_QUEST:format(rank.quest) or rank.item and L.SKILLUP_RANK_BOOK:format(itemName(rank.item))
            or L.SKILLUP_RANK_TRAINER:format(rank.level or 0)
        return L.SKILLUP_RANK:format(rankName(rank.cap)), L.SKILLUP_RANK_SUB:format(rank.learn, rank.cap + 75) .. " · " .. how
    end
    return "?", ""
end

-- What a step's figure says on the right, and its colour: what it costs, or a green "earns" for a
-- craft whose output sells for more than its materials cost.
local function stepFigure(step)
    if step.kind == "learn" and step.recipe.learn and step.recipe.learn.feeUnknown then return L.SKILLUP_FEE_UNKNOWN, SOFT end
    if step.kind == "make" then return "", WHITE end
    if step.cost == nil then return "?", SOFT end
    if (step.kind == "learn" or step.kind == "rank") and step.cost == 0 then return L.SKILLUP_FREE, WHITE end
    -- A craft that pays for itself shows no figure: the header's total says what selling brings, and
    -- "sell them" under its name says how.
    if step.cost < 0 then return "", WHITE end
    return coins(step.cost), WHITE
end
SkillUp.StepFigure = stepFigure

-- How a learn or rank step is had: "trainer", "merchant", "auction" or "held" (in the bags).
local function learnKind(step)
    if step.kind == "rank" then return (step.rank and (step.rank.item or step.rank.quest)) and "other" or "trainer" end
    local learn = step.recipe and step.recipe.learn
    return learn and learn.kind or "trainer"
end

-- The line under a learn or rank step in Next: where it is had and what a click does.
function SkillUp.LearnHint(step)
    local how = learnKind(step)
    if how == "auction" then
        local open = SkillUp.Check and SkillUp.Check.HouseOpen()
        return open and L.SKILLUP_HINT_SEARCH_AUCTION or L.SKILLUP_HINT_PIN_AUCTION, STOP_ICONS.auction
    elseif how == "merchant" then
        return L.SKILLUP_HINT_PIN_MERCHANT, STOP_ICONS.merchant
    elseif how == "trainer" then
        return L.SKILLUP_HINT_PIN_TRAINER, STOP_ICONS.trainer
    elseif how == "held" then
        local item = step.recipe.learn.item
        return L.SKILLUP_HINT_HELD, item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(item) or nil
    end
    return L.SKILLUP_HINT_PIN_STEP, nil
end

local function stepIcon(step)
    if step.kind == "rank" then return STOP_ICONS.trainer end
    local r = step.recipe
    if r and r.icon then return r.icon end
    local output = r and r.output
    return output and C_Item.GetItemIconByID and C_Item.GetItemIconByID(output) or 134400
end

-- Tooltips --------------------------------------------------------------------------------------

local function hint(text) ns.Hint(GameTooltip, text) end

local function simpleTip(owner, title, line)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    if line then GameTooltip:AddLine(line, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, true) end
    GameTooltip:Show()
end

local function stepTip(owner, step)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local title, sub = SkillUp.StepText(step)
    GameTooltip:SetText(title, 1, 1, 1)
    GameTooltip:AddLine(sub, SOFT[1], SOFT[2], SOFT[3], true)
    if step.kind == "craft" then
        local chance = SkillUp.Chance(step.recipe, step.from, SkillUp.route and SkillUp.route.line)
        GameTooltip:AddDoubleLine(L.SKILLUP_TIP_CHANCE, ("%d%%"):format(math.floor(chance * 100 + 0.5)), 1, 0.82, 0, 1, 1, 1)
        if step.spare and step.spare > 0 then
            GameTooltip:AddLine(L.SKILLUP_TIP_SPARE:format(step.spare), 1, 1, 1, true)
        end
        if step.spend then GameTooltip:AddDoubleLine(L.SKILLUP_TIP_SPEND, coins(step.spend), 1, 0.82, 0, 1, 1, 1) end
        if (step.back or 0) > 0 then GameTooltip:AddDoubleLine(L.SKILLUP_TIP_BACK, "-" .. coins(step.back), 1, 0.82, 0, 1, 1, 1) end
        hint(L.SKILLUP_HINT_OPEN)
        hint(L.SKILLUP_HINT_LEAVE_OUT)
    elseif step.kind == "learn" and step.recipe.learn and step.recipe.learn.feeUnknown then
        GameTooltip:AddLine(L.SKILLUP_FEE_UNKNOWN_TIP, 1, 1, 1, true)
    end
    if step.kind == "learn" or step.kind == "rank" then hint((SkillUp.LearnHint(step))) end
    GameTooltip:Show()
end

local function materialTip(owner, itemID, row)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if GameTooltip.SetItemByID then GameTooltip:SetItemByID(itemID) else GameTooltip:SetText((itemName(itemID))) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L.SKILLUP_TITLE, GOLD[1], GOLD[2], GOLD[3])
    if row then
        GameTooltip:AddDoubleLine(L.SKILLUP_TIP_NEED, L.SKILLUP_HAVE_NEED:format(row.have, row.need), 1, 0.82, 0, 1, 1, 1)
        if row.craft then
            GameTooltip:AddLine(L.SKILLUP_TIP_MAKE:format(row.craft.crafts, row.craft.recipe.name), 1, 1, 1, true)
        elseif row.cost then
            local from = (row.source == "merchant" and L.SKILLUP_SOURCE_MERCHANT) or (row.source == "listings" and L.SKILLUP_SOURCE_LISTINGS)
                or L.SKILLUP_SOURCE_AUCTION
            GameTooltip:AddDoubleLine(from, coins(row.cost), 1, 0.82, 0, 1, 1, 1)
            if row.short then GameTooltip:AddLine(L.SKILLUP_TIP_SHORT:format(row.short), 1, 0.5, 0.25, true) end
        else
            GameTooltip:AddLine(L.SKILLUP_TIP_NO_PRICE, Kit.Colors.gray[1], Kit.Colors.gray[2], Kit.Colors.gray[3], true)
        end
    end
    local merchants = SkillUp.Merchants(itemID, 3)
    for i, m in ipairs(merchants) do
        local where = m.zone or "?"
        if m.yards then where = where .. " · " .. L.SKILLUP_YARDS:format(m.yards) end
        GameTooltip:AddDoubleLine(i == 1 and L.SKILLUP_TIP_MERCHANTS or " ", m.name .. "  |cffbbab8f" .. where .. "|r",
            1, 0.82, 0, 1, 1, 1)
    end
    local elsewhere = SkillUp.Elsewhere(itemID)
    if elsewhere then
        if elsewhere.mail > 0 then GameTooltip:AddLine(L.SKILLUP_IN_MAIL:format(elsewhere.mail), GREEN[1], GREEN[2], GREEN[3]) end
        if elsewhere.alts > 0 then GameTooltip:AddLine(L.SKILLUP_ON_ALTS:format(elsewhere.alts), 0.73, 0.67, 0.56) end
    end
    hint(SkillUp.Check and SkillUp.Check.HouseOpen() and L.SKILLUP_HINT_CHECK or L.SKILLUP_HINT_AUCTION_CLOSED)
    if #merchants > 0 then hint(L.SKILLUP_HINT_ALT_PIN) end
    GameTooltip:Show()
end

local function stopTip(owner, stop, index)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local title = SkillUp.StopTitle(stop)
    GameTooltip:SetText(("%d. %s"):format(index, title), 1, 1, 1)
    if stop.place then
        GameTooltip:AddLine(SkillUp.StopWhere(stop), SOFT[1], SOFT[2], SOFT[3])
        hint(SkillUp.Following(stop) and L.SKILLUP_HINT_PINNED or L.SKILLUP_HINT_PIN)
    else
        GameTooltip:AddLine((stop.kind == "trainer" and L.SKILLUP_NO_TRAINER) or (stop.kind == "auction" and L.SKILLUP_NO_AUCTION)
            or L.SKILLUP_MAIL_TIP, 1, 1, 1, true)
    end
    GameTooltip:Show()
end

-- Stops -------------------------------------------------------------------------------------------

-- The place's name alone: the row's icon already says what it is (STOP_ICONS), so no "(auction
-- house)" or "(trainer)" after it. Without a known place, what kind of place to look for.
function SkillUp.StopTitle(stop)
    local p = stop.place
    if stop.kind == "mail" then return L.SKILLUP_STOP_MAIL end
    if p then return p.name or "?" end
    if stop.kind == "trainer" then return L.SKILLUP_STOP_ANY_TRAINER end
    if stop.kind == "auction" then return L.SKILLUP_STOP_ANY_AUCTION end
    return "?"
end

function SkillUp.StopWhere(stop)
    local p = stop.place
    if not p then return "" end
    local where = p.zone or "?"
    if p.yards then where = where .. " · " .. L.SKILLUP_YARDS:format(p.yards) end
    return where
end

local function thingText(thing)
    if thing.recipe then return L.SKILLUP_THING_RECIPE:format(thing.recipe.name) end
    if thing.rank then
        if thing.itemID then return qualityName(thing.itemID) end
        return L.SKILLUP_RANK:format(rankName(thing.rank.cap))
    end
    local count = thing.count and thing.count > 1 and (" |cffffd100×" .. thing.count .. "|r") or ""
    return qualityName(thing.itemID) .. count
end

-- Clicks ------------------------------------------------------------------------------------------

local function openRecipe(step)
    local r = step.recipe
    if not (r and r.learned) then return end
    local t = C_TradeSkillUI
    if t.OpenRecipe then t.OpenRecipe(r.id) end
    -- The amount box is left to the player: filling it in (its SetValue) made the craft page's
    -- amount ours, and the Create button then failed with "Interface action failed because of an
    -- AddOn" (taint audit, 2026-12-18). The step's text says how many to make.
end

-- The trip stop that a learn or rank step is bought at, pinned.
local function pinStep(step)
    local trip = SkillUp.Trip(SkillUp.route)
    for _, stop in ipairs(trip and trip.stops or {}) do
        for _, thing in ipairs(stop.things) do
            if thing.step == step then
                if stop.place and SkillUp.FollowStop(stop) then
                    ns.Say(module, L.SKILLUP_PIN_SET:format(stop.place.name, stop.place.zone or "?"))
                else
                    ns.Refuse(stop.kind == "trainer" and L.SKILLUP_NO_TRAINER or L.SKILLUP_PIN_FAILED)
                end
                return
            end
        end
    end
end

local function recipeName(id)
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    return Kit.IsText(name) and name or tostring(id)
end

-- A right-click on a craft or learn step: a small menu whose one entry skips the recipe, so nothing
-- is skipped by a stray click. The plan is made again without it.
local function stepMenu(step)
    local line = SkillUp.route and SkillUp.route.line
    if not (line and (step.kind == "craft" or step.kind == "learn")) then return end
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(panel, function(_, root)
        root:CreateTitle(step.recipe.name or recipeName(step.recipe.id))
        root:CreateButton(L.SKILLUP_SKIP, function() SkillUp.LeaveOut(line, step.recipe.id, true) end)
    end)
end
SkillUp.StepMenu = stepMenu

-- The skipped recipes of the open profession, each checked while skipped; a click uses it again.
-- Opened from the "2 skipped" link at the header's right.
local function skippedMenu(owner)
    local route = SkillUp.route
    if not (route and MenuUtil and MenuUtil.CreateContextMenu) then return end
    local line = route.line
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L.SKILLUP_LEFT_OUT)
        for _, id in ipairs(SkillUp.LeftOut(line)) do
            if root.CreateCheckbox then
                root:CreateCheckbox(recipeName(id), function() return SkillUp.IsLeftOut(line, id) end,
                    function() SkillUp.LeaveOut(line, id, not SkillUp.IsLeftOut(line, id)) end)
            end
        end
    end)
end

local function clickStep(step, button)
    if button == "RightButton" then return stepMenu(step) end
    if step.kind == "learn" and learnKind(step) == "auction" and step.recipe.learn.item
        and SkillUp.Check and SkillUp.Check.HouseOpen() then
        return SkillUp.SearchAuction(step.recipe.learn.item)
    end
    if step.kind == "learn" or step.kind == "rank" then return pinStep(step) end
    openRecipe(step)
end

local function clickItem(itemID)
    local link = select(2, C_Item.GetItemInfo(itemID))
    if IsModifiedClick and IsModifiedClick("CHATLINK") and link and ChatEdit_InsertLink and ChatEdit_InsertLink(link) then return end
    if IsAltKeyDown and IsAltKeyDown() then
        local m = SkillUp.NearestMerchant(itemID)
        if m and ns.MapPin.Set(m.mapID, m.x, m.y, L.SKILLUP_PIN_MERCHANT:format(m.name)) then
            ns.Say(module, L.SKILLUP_PIN_SET:format(m.name, m.zone or "?"))
        else
            ns.Refuse(L.SKILLUP_PIN_NONE)
        end
        return
    end
    if SkillUp.Check and SkillUp.Check.HouseOpen() then SkillUp.Check.Item(itemID) end
end

local function clickStop(stop)
    if not stop.place then return end
    if SkillUp.FollowStop(stop) then
        ns.Say(module, L.SKILLUP_PIN_SET:format(stop.place.name, stop.place.zone or "?"))
    else
        ns.Refuse(L.SKILLUP_PIN_FAILED)
    end
end

-- Rows --------------------------------------------------------------------------------------------

local function hasAtlas(name)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

local function setAtlas(texture, name, r, g, b, a)
    if hasAtlas(name) then texture:SetAtlas(name) else texture:SetColorTexture(r, g, b, a) end
end

-- A bar from one atlas whose ends keep their shape: left cap, stretched middle, right cap.
local function threeSlice(parent, name, cap)
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name)
    if not (info and Kit.IsNumber(info.width) and info.width > cap * 2) then return false end
    local file = info.file or info.filename
    local l, r, t, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local edge = (r - l) * cap / info.width
    local function piece(from, to)
        local tex = parent:CreateTexture(nil, "BACKGROUND")
        tex:SetTexture(file)
        tex:SetTexCoord(from, to, t, b)
        return tex
    end
    local left, middle, right = piece(l, l + edge), piece(l + edge, r - edge), piece(r - edge, r)
    left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(cap)
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(cap)
    middle:SetPoint("TOPLEFT", left, "TOPRIGHT"); middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    return true
end

-- An item icon framed as Blizzard's reagent slots frame theirs (ProfessionsButtonTemplate): the
-- slot background, the icon, the quality's slot frame. A thin dark edge without the atlases.
local function frameIcon(owner, icon)
    local edge = owner:CreateTexture(nil, "OVERLAY")
    edge.bg = owner:CreateTexture(nil, "BACKGROUND", nil, 2)
    edge.bg:SetAllPoints(icon)
    if hasAtlas(SLOT_FRAMES[1]) then
        edge.native = true
        edge:SetPoint("TOPLEFT", icon, "TOPLEFT")
        edge:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -1)
        edge:SetAtlas(SLOT_FRAMES[1])
        if hasAtlas("Professions-Slot-bg") then edge.bg:SetAtlas("Professions-Slot-bg") else edge.bg:Hide() end
    else
        edge:SetDrawLayer("BORDER")
        edge:SetPoint("TOPLEFT", icon, "TOPLEFT", -1, 1)
        edge:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -1)
        edge:SetColorTexture(0, 0, 0, 1)
        edge.bg:Hide()
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    return edge
end

local function build(row)
    local w = {}
    row.gb = w
    w.bar = CreateFrame("Frame", nil, row)
    w.bar:SetPoint("TOPLEFT", 0, -1)
    w.bar:SetPoint("BOTTOMRIGHT", 0, 3)
    if not threeSlice(w.bar, "common-button-list-collapseexpand", 10) then
        local flat = w.bar:CreateTexture(nil, "BACKGROUND")
        flat:SetAllPoints()
        flat:SetColorTexture(0.3, 0.2, 0.05, 0.6)
    end
    w.label = w.bar:CreateFontString(nil, "OVERLAY", _G.Game15Font_Shadow and "Game15Font_Shadow" or "GameFontNormal")
    w.label:SetPoint("LEFT", 10, 0)
    w.label:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    -- The fold mark: the recipe list's own minus and plus glyphs, a text one without them.
    w.minus = w.bar:CreateTexture(nil, "ARTWORK")
    w.minus:SetSize(13, 4)
    w.minus:SetPoint("RIGHT", -10, 0)
    w.plus = w.bar:CreateTexture(nil, "ARTWORK")
    w.plus:SetSize(13, 13)
    w.plus:SetPoint("RIGHT", -10, 0)
    w.glyphs = hasAtlas("common-button-list-minus") and hasAtlas("common-button-list-plus")
    if w.glyphs then
        w.minus:SetAtlas("common-button-list-minus")
        w.plus:SetAtlas("common-button-list-plus")
    end
    w.fold = w.bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    w.fold:SetPoint("RIGHT", -10, 0)
    w.figure = w.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.figure:SetPoint("RIGHT", -28, 0)
    -- A link at the bar's right, after the figure: "2 skipped" (lists them), "Start Trip" on the
    -- trip's bar. Its own click; the rest of the bar folds.
    w.link = CreateFrame("Button", nil, w.bar)
    w.link:SetHeight(16)
    w.link:SetPoint("RIGHT", -28, 0)
    w.link:SetFrameLevel(row:GetFrameLevel() + 5)
    w.link.text = w.link:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    w.link.text:SetPoint("RIGHT")
    w.link:SetScript("OnClick", function(self) if self.data then self.data.click(self) end end)
    w.link:SetScript("OnEnter", function(self)
        self.text:SetTextColor(1, 1, 1)
        if self.data then simpleTip(self, self.data.title, self.data.tip) end
    end)
    w.link:SetScript("OnLeave", function(self)
        local c = self.data and self.data.color or SOFT
        self.text:SetTextColor(c[1], c[2], c[3])
        GameTooltip_Hide()
    end)
    w.active = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    w.active:SetAllPoints()
    setAtlas(w.active, "Professions_Recipe_Active", 1, 0.8, 0.2, 0.12)
    w.number = row:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    w.number:SetPoint("LEFT", 6, 0)
    w.number:SetWidth(18)
    w.icon = row:CreateTexture(nil, "ARTWORK")
    w.icon:SetSize(26, 26)
    w.edge = frameIcon(row, w.icon)
    w.badge = row:CreateTexture(nil, "OVERLAY", nil, 2)
    w.badge:SetSize(14, 14)
    w.badge:SetPoint("BOTTOMRIGHT", w.icon, "BOTTOMRIGHT", 3, -3)
    w.badge:SetTexture(MERCHANT_ICON)
    -- The followed stop's pin, on its icon's corner (the right edge stays the figures').
    w.pin = row:CreateTexture(nil, "OVERLAY", nil, 3)
    w.pin:SetSize(16, 16)
    w.pin:SetPoint("TOPRIGHT", w.icon, "TOPRIGHT", 6, 6)
    setAtlas(w.pin, "Waypoint-MapPin-Tracked", 1, 0.82, 0, 1)
    w.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.name:SetJustifyH("LEFT")
    w.name:SetWordWrap(false)
    w.sub = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    w.sub:SetJustifyH("LEFT")
    w.sub:SetWordWrap(false)
    w.sub:SetTextColor(SOFT[1], SOFT[2], SOFT[3])
    w.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.right:SetJustifyH("RIGHT")
    w.note = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.note:SetPoint("LEFT", 12, 0)
    w.note:SetPoint("RIGHT", -12, 0)
    w.note:SetJustifyH("LEFT")
    w.note:SetWordWrap(true)
    w.note:SetMaxLines(2)
    w.glyph = row:CreateTexture(nil, "ARTWORK")
    w.glyph:SetSize(14, 14)
    w.check = row:CreateTexture(nil, "OVERLAY", nil, 3)
    w.check:SetSize(14, 14)
    setAtlas(w.check, "common-icon-checkmark", 0.25, 0.75, 0.25, 1)
    w.button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    w.button:SetSize(110, 22)
    w.button:SetPoint("RIGHT", -8, 0)
    w.toggle = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    w.toggle:SetSize(22, 22)
    w.hover = row:CreateTexture(nil, "HIGHLIGHT")
    w.hover:SetAllPoints()
    if hasAtlas("Professions_Recipe_Hover") then
        w.hover:SetAtlas("Professions_Recipe_Hover")
        w.hover:SetAlpha(0.5)
    else
        w.hover:SetColorTexture(1, 1, 1, 0.08)
    end
    row:EnableMouse(true)
    if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    row:SetScript("OnMouseUp", function(self, button)
        local d = self.data
        if d and d.click then d.click(button) end
    end)
    row:SetScript("OnEnter", function(self)
        local d = self.data
        if d and d.tip then d.tip(self) end
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

local ALL = { "bar", "active", "number", "icon", "edge", "badge", "pin", "name", "sub", "right", "note", "glyph",
    "check", "button", "toggle", "hover" }

local function layIcon(w, indent, size)
    w.icon:ClearAllPoints()
    w.icon:SetPoint("LEFT", indent, 0)
    w.icon:SetSize(size, size)
    w.edge.bg:SetShown(w.edge.native == true)
    w.name:ClearAllPoints()
    w.sub:ClearAllPoints()
    w.right:ClearAllPoints()
    w.right:SetPoint("RIGHT", -8, 0)
end

local function setIcon(w, icon, itemID)
    w.icon:SetTexture(icon or 134400)
    if w.edge.native then
        local q = itemID and itemQuality(itemID)
        w.edge:SetAtlas(SLOT_FRAMES[q or 1] or SLOT_FRAMES[1])
    end
    w.icon:Show(); w.edge:Show()
end

local function init(row, d)
    if not row.gb then build(row) end
    local w = row.gb
    row.data = d
    for _, key in ipairs(ALL) do w[key]:Hide() end
    w.edge.bg:Hide() -- the slot background, shown by layIcon: a recycled row keeps none
    w.right:SetTextColor(1, 1, 1)
    w.button:SetScript("OnClick", nil)
    w.button:SetScript("OnEnter", nil)
    w.button:SetScript("OnLeave", nil)
    w.toggle:SetScript("OnClick", nil)
    if d.kind == "header" then
        w.bar:Show()
        w.label:SetText(d.label)
        w.figure:SetText(d.figure or "")
        w.figure:ClearAllPoints()
        if d.link then
            local c = d.link.color or SOFT
            w.link.data = d.link
            w.link.text:SetText(d.link.text)
            w.link.text:SetTextColor(c[1], c[2], c[3])
            w.link:SetWidth(w.link.text:GetStringWidth() + 2)
            w.link:Show()
            w.figure:SetPoint("RIGHT", w.link, "LEFT", -4, 0)
            if d.figure then w.figure:SetText(d.figure .. " ·") end
        else
            w.link.data = nil
            w.link:Hide()
            w.figure:SetPoint("RIGHT", -28, 0)
        end
        w.minus:SetShown(w.glyphs and not d.closed)
        w.plus:SetShown(w.glyphs and d.closed == true)
        w.fold:SetText(w.glyphs and "" or (d.closed and "+" or "-"))
        return
    end
    if d.click or (d.tip and not d.plain) then w.hover:Show() end -- plain: a tooltip, no highlight
    if d.kind == "note" or d.kind == "compare" then
        w.note:Show()
        w.note:SetMaxLines(d.kind == "compare" and 1 or 2)
        w.note:SetText(d.text)
        local c = d.color or SOFT
        w.note:SetTextColor(c[1], c[2], c[3])
        return
    end
    if d.kind == "line" or d.kind == "ready" then
        local x = d.indent or 12
        if d.kind == "ready" then
            w.check:ClearAllPoints()
            w.check:SetPoint("LEFT", x, 0)
            w.check:Show()
            x = x + 18
        elseif d.icon then
            w.glyph:ClearAllPoints()
            w.glyph:SetPoint("LEFT", x, 0)
            w.glyph:SetTexture(d.icon)
            w.glyph:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            w.glyph:Show()
            x = x + 20
        end
        w.name:ClearAllPoints()
        w.name:SetPoint("LEFT", x, 0)
        w.name:SetPoint("RIGHT", -8, 0)
        w.name:SetFontObject("GameFontNormalSmall")
        w.name:SetText(d.text)
        local c = d.color or SOFT
        w.name:SetTextColor(c[1], c[2], c[3])
        w.name:Show()
        return
    end
    w.name:SetFontObject(d.kind == "next" and "GameFontHighlight" or "GameFontHighlightSmall")
    w.name:SetTextColor(1, 1, 1)
    if d.kind == "step" or d.kind == "next" then
        local size = d.kind == "next" and 30 or 26
        layIcon(w, 8, size)
        setIcon(w, stepIcon(d.step), d.step.recipe and d.step.recipe.output)
        w.name:SetPoint("TOPLEFT", w.icon, "TOPRIGHT", 8, -1)
        w.name:SetPoint("RIGHT", w.right, "LEFT", -6, 0)
        w.sub:SetPoint("BOTTOMLEFT", w.icon, "BOTTOMRIGHT", 8, 1)
        w.sub:SetPoint("RIGHT", w.right, "LEFT", -6, 0)
        local title, sub = SkillUp.StepText(d.step)
        local figure, color = stepFigure(d.step)
        w.name:SetText(title); w.sub:SetText(sub); w.right:SetText(figure)
        w.right:SetTextColor(color[1], color[2], color[3])
        w.name:Show(); w.sub:Show(); w.right:Show()
        if d.kind == "next" then w.active:Show() end
    elseif d.kind == "material" or d.kind == "thing" then
        local indent = 40 -- under the step's or the stop's name
        layIcon(w, indent, 18)
        setIcon(w, d.icon, d.itemID)
        w.badge:SetShown(d.merchant == true)
        w.badge:SetAlpha(d.merchantUsed and 1 or 0.4)
        w.badge:SetDesaturated(not d.merchantUsed)
        w.name:SetPoint("LEFT", w.icon, "RIGHT", 6, 0)
        w.name:SetPoint("RIGHT", w.right, "LEFT", -6, 0)
        w.name:SetText(d.text)
        w.right:SetText(d.right or "")
        if d.rightColor then w.right:SetTextColor(d.rightColor[1], d.rightColor[2], d.rightColor[3]) else w.right:SetTextColor(1, 1, 1) end
        w.name:Show(); w.right:Show()
    elseif d.kind == "stop" then
        layIcon(w, 8, 26) -- stops are in the order to walk them; no numbers
        setIcon(w, STOP_ICONS[d.stop.kind] or MERCHANT_ICON)
        w.name:SetPoint("TOPLEFT", w.icon, "TOPRIGHT", 8, -1)
        w.name:SetPoint("RIGHT", w.right, "LEFT", -6, 0)
        w.sub:SetPoint("BOTTOMLEFT", w.icon, "BOTTOMRIGHT", 8, 1)
        w.sub:SetPoint("RIGHT", w.right, "LEFT", -6, 0)
        local doneNow = SkillUp.StopDone(d.stop)
        w.name:SetText(doneNow and ("|cff808080" .. SkillUp.StopTitle(d.stop) .. "|r") or SkillUp.StopTitle(d.stop))
        local where = SkillUp.StopWhere(d.stop)
        if not d.stop.place then where = d.stop.kind == "mail" and L.SKILLUP_MAIL_SUB or L.SKILLUP_NO_PIN end
        w.sub:SetText(where)
        -- A stop's total only when it adds up more than one thing (else it repeats the line under it).
        local several = #(d.stop.things or {}) > 1
        w.right:SetText(several and d.stop.cost and d.stop.cost > 0 and coins(d.stop.cost) or "")
        w.name:Show(); w.sub:Show(); w.right:Show()
        if SkillUp.Following(d.stop) then w.pin:Show(); w.active:Show() end
        if doneNow then w.check:ClearAllPoints(); w.check:SetPoint("BOTTOMRIGHT", w.icon, "BOTTOMRIGHT", 4, -4); w.check:Show() end
    elseif d.kind == "craft" then
        w.button:Show()
        w.button:SetText(d.button)
        w.button:SetEnabled(d.enabled ~= false)
        w.button:SetScript("OnClick", function(...) if d.onButton then d.onButton(...) end end)
        if d.buttonTip then
            w.button:SetScript("OnEnter", function(b) simpleTip(b, d.button, d.buttonTip) end)
            w.button:SetScript("OnLeave", GameTooltip_Hide)
        end
        w.name:ClearAllPoints()
        w.name:SetPoint("LEFT", 40, 0)
        w.name:SetPoint("RIGHT", w.button, "LEFT", -6, 0)
        w.name:SetFontObject("GameFontNormalSmall")
        w.name:SetTextColor(SOFT[1], SOFT[2], SOFT[3])
        w.name:SetText(d.text or "")
        w.name:Show()
    elseif d.kind == "toggle" then
        w.toggle:ClearAllPoints()
        w.toggle:SetPoint("LEFT", 30, 0)
        w.toggle:SetChecked(d.checked)
        w.toggle:SetScript("OnClick", function(b) d.onToggle(b:GetChecked() and true or false) end)
        w.toggle:Show()
        w.name:ClearAllPoints()
        w.name:SetPoint("LEFT", w.toggle, "RIGHT", 2, 0)
        w.name:SetFontObject("GameFontHighlightSmall")
        w.name:SetText(d.text)
        w.name:Show()
    end
end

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
    add({ kind = "material", itemID = itemID, icon = C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID), indent = indent,
        text = qualityName(itemID) .. "  |cffbbab8f" .. L.SKILLUP_HAVE_NEED:format(math.min(have, need), need) .. "|r",
        right = right, rightColor = color, merchant = sold, merchantUsed = row and row.source == "merchant",
        click = function() clickItem(itemID) end, tip = function(self) materialTip(self, itemID, row) end })
    -- Crafting draws on the bank too (Have counts it): say how many of those counted wait there.
    local bags = SkillUp.InBags and SkillUp.InBags(itemID) or have
    local banked = math.min(have, need) - math.min(bags, need)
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
        local text, icon = SkillUp.LearnHint(step)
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
            local icon = thing.itemID and C_Item.GetItemIconByID and C_Item.GetItemIconByID(thing.itemID)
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
            add({ kind = "thing", itemID = thing.itemID, icon = thing.itemID and C_Item.GetItemIconByID and C_Item.GetItemIconByID(thing.itemID),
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
            p[#p + 1] = table.concat({ SkillUp.StopTitle(d.stop) or "", SkillUp.StopWhere(d.stop) or "",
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
        if not row.craft and row.source ~= "merchant" then items[#items + 1] = row.itemID end
    end
    local houseOpen = SkillUp.Check and SkillUp.Check.HouseOpen()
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

local refreshSoon = Kit.Coalesce(function() refresh() end, 0.05, module)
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
    local ok, f = pcall(CreateFrame, "Frame", "ForeverGearboxLevelingPanel", frame, "DefaultPanelBaseTemplate")
    if not (ok and f) then
        ok, f = pcall(CreateFrame, "Frame", "ForeverGearboxLevelingPanel", frame, "ButtonFrameTemplateNoPortrait")
        if not (ok and f) then f = CreateFrame("Frame", "ForeverGearboxLevelingPanel", frame) end
    end
    if f.SetTitle then f:SetTitle(L.SKILLUP_TITLE) end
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
    local window = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Profession-Background-Template2")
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
    local ok, t = pcall(CreateFrame, "Frame", nil, frame, "LargeSideTabButtonTemplate")
    if ok and t and type(t.Icon) == "table" and t.SetCustomOnMouseUpHandler then
        t.Icon:SetTexture(TAB_ICON)
        if t.SetFillToInterior then t:SetFillToInterior(true) end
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
    if ok and t then t:Hide() end
    t = CreateFrame("Button", nil, frame)
    t:SetSize(36, 36)
    t:SetNormalTexture(TAB_ICON)
    t:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    t:SetScript("OnClick", function() setOpen(not module.db.panelShown) end)
    t:SetScript("OnEnter", function(self) simpleTip(self, L.SKILLUP_TITLE) end)
    t:SetScript("OnLeave", GameTooltip_Hide)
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
            if SkillUp.SetMode then
                root:CreateDivider()
                root:CreateTitle(L.SKILLUP_MODE)
                for _, mode in ipairs({ "cheapest", "fastest" }) do
                    root:CreateRadio(modeLabel(mode), function() return (module.db.mode or "cheapest") == mode end,
                        function() SkillUp.SetMode(mode) end)
                end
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
    totalHit:SetScript("OnEnter", function(self)
        local r = totalText.result
        if not r or GameTooltip:IsForbidden() then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        local sold = not r.unpriced and r.back > 0
        GameTooltip:SetText(sold and L.SKILLUP_NET_TITLE or L.SKILLUP_TOTAL_TIP, 1, 1, 1)
        GameTooltip:AddDoubleLine(L.SKILLUP_TIP_SPEND, coins(r.spend), 1, 0.82, 0, 1, 1, 1)
        if r.fees > 0 then GameTooltip:AddDoubleLine(L.SKILLUP_TIP_FEES, coins(r.fees), 1, 0.82, 0, 1, 1, 1) end
        if sold then
            GameTooltip:AddDoubleLine(L.SKILLUP_TIP_UP_FRONT, SkillUp.SpendText(r), 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddDoubleLine(L.SKILLUP_TIP_BACK, "+" .. coins(r.back), 1, 0.82, 0, GREEN[1], GREEN[2], GREEN[3])
            local net, c = SkillUp.TotalText(r)
            GameTooltip:AddDoubleLine(L.SKILLUP_TIP_NET, net, 1, 0.82, 0, c[1], c[2], c[3])
            GameTooltip:AddLine(L.SKILLUP_NET_TIP, SOFT[1], SOFT[2], SOFT[3], true)
        end
        if r.unpriced then GameTooltip:AddLine(L.SKILLUP_UNPRICED_NOTE, 1, 0.82, 0, true) end
        if totalText.seen then
            GameTooltip:AddLine(L.SKILLUP_PRICES_SEEN:format(ago(totalText.seen)), SOFT[1], SOFT[2], SOFT[3], true)
        end
        GameTooltip:AddLine(L.SKILLUP_ESTIMATE_NOTE, SOFT[1], SOFT[2], SOFT[3], true)
        GameTooltip:Show()
    end)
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
