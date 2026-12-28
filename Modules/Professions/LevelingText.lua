-- Profession Leveling, the panel's words (part of the ExtrasSkillUp module): money, item and step
-- texts, the route's money, the tooltips of steps, materials and stops, and what a click on them
-- does. All of it is on ns.LevelingText, for LevelingRows.lua and LevelingPanel.lua.
local _, ns = ...
local SkillUp = ns.SkillUp
assert(SkillUp, "LevelingText.lua loads after Leveling.lua (ForeverGearbox.toc)")

local Kit = ns.Kit
local L = ns.L
local module = SkillUp.module

local Text = {}
ns.LevelingText = Text

local SOFT = { 0.73, 0.67, 0.56 } -- secondary text, the craft page's tan
local stopWhere -- where a stop is; defined with the stops, used by the step tooltips above them
local GOLD, GREEN, WHITE = Kit.Colors.gold, Kit.Colors.green, Kit.Colors.white
local STOP_ICONS = {
    merchant = 132060,
    trainer = "Interface\\Icons\\INV_Misc_Book_09",
    auction = "Interface\\Icons\\INV_Misc_Coin_01",
    mail = "Interface\\Icons\\INV_Letter_15",
    bank = "Interface\\Icons\\INV_Box_02",
}

-- Text ----------------------------------------------------------------------------------------------

-- Money in its two largest coins with the coins' colours: 96g, 6g 81s, 56s, 10s 50c.
function Text.Coins(copper)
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
local coins = Text.Coins

local function modeLabel(mode)
    return mode == "fastest" and L.SKILLUP_MODE_FASTEST or L.SKILLUP_MODE_CHEAPEST
end

local function change(n, fewer, more)
    if n == 0 then return nil end
    return (n < 0 and fewer or more):format(math.abs(n))
end

-- The other plan's differences as signed figures ("-127 crafts", "+15s 86c"), in the order the
-- other mode cares about: Fastest's crafts and stops first, Cheapest's gold.
local function signed(n) return (n > 0 and "+" or "-") .. math.abs(n) end
function Text.CompareShort(route)
    local long, same = Text.CompareText(route)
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

-- What the other plan (Cheapest or Fastest) would change, as "Fastest: 2 fewer crafts, 3 fewer stops,
-- 49g more in the end." Nil while either has an unpriced material or they reach different skills.
function Text.CompareText(route)
    local r, other = route and route.result, route and route.other
    local o = other and other.result
    if not (r and o) or r.unpriced or o.unpriced or r.reached ~= o.reached then return nil end
    local name = modeLabel(other.mode)
    local parts
    local dGold = math.floor((o.total or 0) - (r.total or 0) + 0.5)
    local gold = math.abs(dGold) >= 100 and (dGold < 0 and L.SKILLUP_GOLD_LESS or L.SKILLUP_GOLD_MORE):format(coins(math.abs(dGold))) or nil
    local crafts = change((o.crafts or 0) - (r.crafts or 0), L.SKILLUP_FEWER_CRAFTS, L.SKILLUP_MORE_CRAFTS)
    local stops = change((o.stops or 0) - (r.stops or 0), L.SKILLUP_FEWER_STOPS, L.SKILLUP_MORE_STOPS)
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

-- An item's name and quality. The client has only the items it has loaded: the names the panel
-- showed are kept (module.db.itemNames, per client language), so an item seen before shows its name
-- at once. One never seen is asked for, a placeholder shows meanwhile, and the panel redraws when it
-- arrives (GET_ITEM_INFO_RECEIVED, LevelingJob.lua).
local function knownNames()
    local db, locale = module.db, GetLocale()
    if db.namesLocale ~= locale then
        db.itemNames, db.namesLocale = {}, locale
    end
    return db.itemNames
end

local function itemQuality(itemID)
    local q = itemID and C_Item.GetItemQualityByID(itemID)
    return Kit.IsNumber(q) and q or nil
end

local function itemName(itemID)
    local known = knownNames()
    local name = C_Item.GetItemNameByID(itemID)
    if Kit.IsText(name, true) then
        local kept, q = known[itemID], itemQuality(itemID)
        if Kit.IsNumber(itemID) and not (type(kept) == "table" and kept[1] == name and kept[2] == q) then
            known[itemID] = { name, q }
        end
        return name
    end
    if Kit.IsNumber(itemID) then C_Item.RequestLoadItemDataByID(itemID) end
    local kept = known[itemID]
    if type(kept) == "table" and Kit.IsText(kept[1], true) then return kept[1], kept[2] end
    SkillUp.namesMissing = true
    return RETRIEVING_ITEM_INFO
end

local function qualityName(itemID)
    local name, keptQuality = itemName(itemID)
    local q = itemQuality(itemID) or keptQuality
    local color = q and ITEM_QUALITY_COLORS[q]
    return color and color.hex and (color.hex .. name .. "|r") or name
end

local function rankName(cap)
    return (cap == 75 and L.SKILLUP_RANK_JOURNEYMAN) or (cap == 150 and L.SKILLUP_RANK_EXPERT) or L.SKILLUP_RANK_ARTISAN
end

local function times(n) return (" |cffffd100×%d|r"):format(n or 0) end

-- A step's title and its sub line. A craft: its name in white, ×crafts in gold; under it the skill it
-- covers and, when merchants pay for what it makes, "sell them".
function Text.StepText(step)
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
Text.StepFigure = stepFigure

-- How a learn or rank step is had: "trainer", "merchant", "auction" or "held" (in the bags).
local function learnKind(step)
    if step.kind == "rank" then return (step.rank and (step.rank.item or step.rank.quest)) and "other" or "trainer" end
    local learn = step.recipe and step.recipe.learn
    return learn and learn.kind or "trainer"
end

-- The line under a learn or rank step in Next: where it is had and what a click does.
local function learnHint(step)
    local how = learnKind(step)
    if how == "auction" then
        local open = ns.Kit.AuctionHouseOpen()
        return open and L.SKILLUP_HINT_SEARCH_AUCTION or L.SKILLUP_HINT_PIN_AUCTION, STOP_ICONS.auction
    elseif how == "merchant" then
        return L.SKILLUP_HINT_PIN_MERCHANT, STOP_ICONS.merchant
    elseif how == "trainer" then
        return L.SKILLUP_HINT_PIN_TRAINER, STOP_ICONS.trainer
    elseif how == "held" then
        local item = step.recipe.learn.item
        return L.SKILLUP_HINT_HELD, item and C_Item.GetItemIconByID(item) or nil
    end
    return L.SKILLUP_HINT_PIN_STEP, nil
end

local function stepIcon(step)
    if step.kind == "rank" then return STOP_ICONS.trainer end
    local r = step.recipe
    if r and r.icon then return r.icon end
    local output = r and r.output
    return output and C_Item.GetItemIconByID(output) or 134400
end

-- What a material of the step still takes, at the row's right: "have all" (green), "make 3" when
-- the plan makes it; nothing when it is bought, since the Shopping Trip below says where and for how
-- much (the material's tooltip says it too, for a folded trip).
function Text.MaterialFigure(need, have, row)
    if have >= need then return L.SKILLUP_HAVE_ALL, GREEN end
    if row and row.craft then return L.SKILLUP_MAKE_SHORT:format(row.craft.crafts), SOFT end
    return "", WHITE
end

-- The route's money --------------------------------------------------------------------------------

-- What you spend up front (materials, training, recipes), as money like the list's ("192g"), "+"
-- after it while a material has no price.
function Text.SpendText(result)
    local pay = (result.spend or 0) + (result.fees or 0)
    return coins(pay) .. (result.unpriced and "+" or "")
end

-- The header's figure, the one Cheapest is chosen by: what the route costs once what it makes is sold
-- to merchants ("24g", white like the list's money), or what it earns ("+82s", green). Where nothing
-- is sold back, or a material has no price, it is what you spend. Words only when there is no figure.
function Text.TotalText(result)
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
    return Text.SpendText(result), WHITE
end

local function hex(c)
    return ("|cff%02x%02x%02x"):format(c[1] * 255, c[2] * 255, c[3] * 255)
end

-- The header's money: what you pay up front ("Up front 196g", gold label) and, where something is
-- sold back, under it in smaller type what the route costs in the end ("In the end 24g", tan
-- label; the figure green when it earns). Each its own string: one string with a line break
-- shows only its first line. Otherwise the one figure, unlabelled: what you spend.
function Text.HeaderText(result)
    local total, color = Text.TotalText(result)
    if not result or result.unpriced or (result.back or 0) <= 0 then return hex(color) .. total .. "|r", nil end
    return ("%s%s|r %s"):format(hex(GOLD), L.SKILLUP_HEAD_SPEND, Text.SpendText(result)),
        ("%s%s|r %s%s|r"):format(hex(SOFT), L.SKILLUP_HEAD_NET, hex(color), total)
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
    local title, sub = Text.StepText(step)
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
    if step.kind == "learn" or step.kind == "rank" then hint((learnHint(step))) end
    GameTooltip:Show()
end

local function materialTip(owner, itemID, row)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(itemID)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L.SKILLUP_TITLE, GOLD[1], GOLD[2], GOLD[3])
    if row then
        GameTooltip:AddDoubleLine(L.SKILLUP_TIP_NEED, L.SKILLUP_HAVE_NEED:format(row.have, row.need), 1, 0.82, 0, 1, 1, 1)
        if (row.bank or 0) > 0 then
            GameTooltip:AddLine(L.SKILLUP_IN_BANK:format(row.bank), GREEN[1], GREEN[2], GREEN[3])
        end
        -- With none missing there is nothing to buy: the bank line above and the mail line below say
        -- where it waits.
        local buying = row.missing ~= 0
        if buying and row.craft then
            GameTooltip:AddLine(L.SKILLUP_TIP_MAKE:format(row.craft.crafts, row.craft.recipe.name), 1, 1, 1, true)
        elseif buying and row.cost then
            local from = (row.source == "merchant" and L.SKILLUP_SOURCE_MERCHANT) or (row.source == "listings" and L.SKILLUP_SOURCE_LISTINGS)
                or L.SKILLUP_SOURCE_AUCTION
            GameTooltip:AddDoubleLine(from, coins(row.cost), 1, 0.82, 0, 1, 1, 1)
            if row.short then GameTooltip:AddLine(L.SKILLUP_TIP_SHORT:format(row.short), 1, 0.5, 0.25, true) end
        elseif buying then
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
    -- A small stock someone had: worth a look on the way, not counted on.
    for i, few in ipairs(SkillUp.SmallStock(itemID)) do
        if i > 2 then break end
        if i == 1 then GameTooltip:AddLine(L.SKILLUP_TIP_STOCK, 1, 0.82, 0) end
        GameTooltip:AddDoubleLine(few.place.name .. "  |cffbbab8f" .. (few.place.zone or "?") .. "|r",
            L.SKILLUP_TIP_STOCK_LEFT:format(few.left) .. " · " .. coins(few.price), 1, 1, 1, 1, 1, 1)
    end
    local elsewhere = SkillUp.Elsewhere(itemID)
    if elsewhere then
        if elsewhere.mail > 0 then GameTooltip:AddLine(L.SKILLUP_IN_MAIL:format(elsewhere.mail), GREEN[1], GREEN[2], GREEN[3]) end
        if elsewhere.alts > 0 then GameTooltip:AddLine(L.SKILLUP_ON_ALTS:format(elsewhere.alts), 0.73, 0.67, 0.56) end
    end
    hint(ns.Kit.AuctionHouseOpen() and L.SKILLUP_HINT_CHECK or L.SKILLUP_HINT_AUCTION_CLOSED)
    if #merchants > 0 then hint(L.SKILLUP_HINT_ALT_PIN) end
    GameTooltip:Show()
end

local function stopTip(owner, stop, index)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local title = Text.StopTitle(stop)
    GameTooltip:SetText(("%d. %s"):format(index, title), 1, 1, 1)
    if stop.place then
        GameTooltip:AddLine(stopWhere(stop), SOFT[1], SOFT[2], SOFT[3])
        hint(SkillUp.Following(stop) and L.SKILLUP_HINT_PINNED or L.SKILLUP_HINT_PIN)
    else
        GameTooltip:AddLine((stop.kind == "trainer" and L.SKILLUP_NO_TRAINER) or (stop.kind == "auction" and L.SKILLUP_NO_AUCTION)
            or (stop.kind == "bank" and L.SKILLUP_BANK_TIP) or L.SKILLUP_MAIL_TIP, 1, 1, 1, true)
    end
    GameTooltip:Show()
end

-- Stops -------------------------------------------------------------------------------------------

-- The place's name alone: the row's icon already says what it is (STOP_ICONS), so no "(auction
-- house)" or "(trainer)" after it. Without a known place, what kind of place to look for.
function Text.StopTitle(stop)
    local p = stop.place
    if stop.kind == "mail" then return L.SKILLUP_STOP_MAIL end
    if stop.kind == "bank" then return L.SKILLUP_STOP_BANK end
    if p then return p.name or "?" end
    if stop.kind == "trainer" then return L.SKILLUP_STOP_ANY_TRAINER end
    if stop.kind == "auction" then return L.SKILLUP_STOP_ANY_AUCTION end
    return "?"
end

function stopWhere(stop) -- the local declared at the top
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
                    ns.Say(module, L.SKILLUP_PIN_SET:format(ns.Kit.Gold(stop.place.name), stop.place.zone or "?"))
                else
                    ns.Refuse(stop.kind == "trainer" and L.SKILLUP_NO_TRAINER or L.SKILLUP_PIN_FAILED)
                end
                return
            end
        end
    end
end

local function recipeName(id)
    local name = C_Spell.GetSpellName(id)
    return Kit.IsText(name) and name or tostring(id)
end

-- A right-click on a craft or learn step: a small menu whose one entry skips the recipe, so nothing
-- is skipped by a stray click. The plan is made again without it. The menu closes with `owner`, the panel.
local function stepMenu(step, owner)
    local line = SkillUp.route and SkillUp.route.line
    if not (line and (step.kind == "craft" or step.kind == "learn")) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(step.recipe.name or recipeName(step.recipe.id))
        root:CreateButton(L.SKILLUP_SKIP, function() SkillUp.LeaveOut(line, step.recipe.id, true) end)
    end)
end

-- The skipped recipes of the open profession, each checked while skipped; a click uses it again.
-- Opened from the "2 skipped" link at the header's right.
local function skippedMenu(owner)
    local route = SkillUp.route
    if not route then return end
    local line = route.line
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L.SKILLUP_LEFT_OUT)
        for _, id in ipairs(SkillUp.LeftOut(line)) do
            root:CreateCheckbox(recipeName(id), function() return SkillUp.IsLeftOut(line, id) end,
                function() SkillUp.LeaveOut(line, id, not SkillUp.IsLeftOut(line, id)) end)
        end
    end)
end

local function clickStep(step, button, owner)
    if button == "RightButton" then return stepMenu(step, owner) end
    if step.kind == "learn" and learnKind(step) == "auction" and step.recipe.learn.item
        and ns.Kit.AuctionHouseOpen() then
        return ns.Kit.SearchAuctionHouse(step.recipe.learn.item)
    end
    if step.kind == "learn" or step.kind == "rank" then return pinStep(step) end
    openRecipe(step)
end

local function clickItem(itemID)
    local link = select(2, C_Item.GetItemInfo(itemID))
    if link and IsModifiedClick("CHATLINK") and ChatFrameUtil.InsertLink(link) then return end
    if IsAltKeyDown() then
        local m = SkillUp.NearestMerchant(itemID)
        if m and ns.MapPin.Set(m.mapID, m.x, m.y, L.SKILLUP_PIN_MERCHANT:format(m.name)) then
            ns.Say(module, L.SKILLUP_PIN_SET:format(ns.Kit.Gold(m.name), m.zone or "?"))
        else
            ns.Refuse(L.SKILLUP_PIN_NONE)
        end
        return
    end
    if ns.Kit.AuctionHouseOpen() then SkillUp.Check.Item(itemID) end
end

local function clickStop(stop)
    if not stop.place then return end
    if SkillUp.FollowStop(stop) then
        ns.Say(module, L.SKILLUP_PIN_SET:format(ns.Kit.Gold(stop.place.name), stop.place.zone or "?"))
    else
        ns.Refuse(L.SKILLUP_PIN_FAILED)
    end
end

-- The route's money, on the footer's total: what it costs, fees, and when selling the crafts pays
-- some back, up front, back and net; then how old the prices are. r is the planner's result.
local function moneyTip(owner, r, seen)
    if not r or GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
    local sold = not r.unpriced and r.back > 0
    GameTooltip:SetText(sold and L.SKILLUP_NET_TITLE or L.SKILLUP_TOTAL_TIP, 1, 1, 1)
    GameTooltip:AddDoubleLine(L.SKILLUP_TIP_SPEND, coins(r.spend), 1, 0.82, 0, 1, 1, 1)
    if r.fees > 0 then GameTooltip:AddDoubleLine(L.SKILLUP_TIP_FEES, coins(r.fees), 1, 0.82, 0, 1, 1, 1) end
    if sold then
        GameTooltip:AddDoubleLine(L.SKILLUP_TIP_UP_FRONT, Text.SpendText(r), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine(L.SKILLUP_TIP_BACK, "+" .. coins(r.back), 1, 0.82, 0, GREEN[1], GREEN[2], GREEN[3])
        local net, c = Text.TotalText(r)
        GameTooltip:AddDoubleLine(L.SKILLUP_TIP_NET, net, 1, 0.82, 0, c[1], c[2], c[3])
        GameTooltip:AddLine(L.SKILLUP_NET_TIP, SOFT[1], SOFT[2], SOFT[3], true)
    end
    if r.unpriced then GameTooltip:AddLine(L.SKILLUP_UNPRICED_NOTE, 1, 0.82, 0, true) end
    if seen then GameTooltip:AddLine(L.SKILLUP_PRICES_SEEN:format(ago(seen)), SOFT[1], SOFT[2], SOFT[3], true) end
    GameTooltip:AddLine(L.SKILLUP_ESTIMATE_NOTE, SOFT[1], SOFT[2], SOFT[3], true)
    GameTooltip:Show()
end

ns.Test.LevelingText = { ItemName = itemName, StepMenu = stepMenu }

-- The rest of what the panel and its rows use.
Text.SOFT = SOFT
Text.STOP_ICONS = STOP_ICONS
Text.Ago = ago
Text.LearnHint = learnHint
Text.StopWhere = stopWhere
Text.ModeLabel = modeLabel
Text.ItemQuality = itemQuality
Text.QualityName = qualityName
Text.StepIcon = stepIcon
Text.ThingText = thingText
Text.SimpleTip = simpleTip
Text.StepTip = stepTip
Text.MaterialTip = materialTip
Text.StopTip = stopTip
Text.MoneyTip = moneyTip
Text.SkippedMenu = skippedMenu
Text.ClickStep = clickStep
Text.ClickItem = clickItem
Text.ClickStop = clickStop
