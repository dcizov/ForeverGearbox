-- Profession Leveling, the panel (part of the ExtrasSkillUp module; Leveling.lua plans, LevelingTrip.lua
-- makes the trip). Drawn with Blizzard's own templates and art, so it reads as part of the
-- profession window:
--   * the way in is a side tab under the profession tabs (LargeSideTabButtonTemplate, as the
--     Character and Bank windows' tabs and Stockpile's on the merchant window), lit while open;
--   * the panel (DefaultPanelBaseTemplate) docks against the side tabs, with the profession window's
--     header band (Profession-Background-Template2) and, inside the client's inset frame, the art the
--     craft page has behind the profession's recipes (Professions.GetProfessionBackgroundAtlas);
--   * the header, two lines: one dropdown "To 300 · Cheapest" (WowStyle1DropdownTemplate: the targets,
--     then Cheapest / Fastest) left, the route's total right ("Costs 28g", green "Earns 2g", after
--     selling what is made; its tooltip has the parts and how old the auction prices are);
--     under them one line "206 to 300 · 108 crafts · 146g up front" left, and Planning…, what planning
--     again saves, or Check Prices while the auction house is open, right;
--   * one list (WowScrollBoxList + MinimalScrollBar) in sections under the recipe list's category bars
--     (common-button-list-collapseexpand with its -/+ glyphs, gold Game15Font_Shadow), each folded with
--     a click (module.db.closed): Next (the step now; for a craft its materials with have/need, what to
--     buy where and for how much, what is in the bank, "You can make N now"; for a learn or rank
--     step where to get it), Later (the steps after it: name ×crafts, "from to to · sell them", the cost
--     when it has one; no figure when selling pays for it), the bar's span only when not the header's, Trip (the stops in the order to walk them: where, how far, what to get there), Left out (each
--     with Bring Back);
--   * the footer, under the list: Start Trip, Shopping List (Auctionator; right-click adds or leaves out
--     what merchants sell), Plan Again while a kept route
--     could be cheaper;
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
local HEAD = 62   -- the header band: two lines under the title bar
local HEAD_ROW = -42
local SUMMARY_Y = -64 -- clear of the inset's top edge, drawn from 20 + HEAD down
local FOOT = 38   -- the footer's buttons; the list ends above it
local TAB_ROOM = 40
local SOFT = { 0.73, 0.67, 0.56 } -- secondary text, the craft page's tan
local GOLD = { 1, 0.82, 0 }
local GREEN = { 0.25, 0.75, 0.25 }
local WHITE = { 1, 1, 1 }
local STAR = "|cffffd100*|r"
local MERCHANT_ICON = 132060  -- a merchant's bag
local TAB_ICON = "Interface\\Icons\\INV_Misc_Map_01"
local STOP_ICONS = {
    merchant = 132060,
    trainer = "Interface\\Icons\\INV_Misc_Book_09",
    auction = "Interface\\Icons\\INV_Misc_Coin_01",
    mail = "Interface\\Icons\\INV_Letter_15",
}
local HEIGHT = { header = 28, step = 36, next = 40, material = 24, line = 20, ready = 20, craft = 30,
    stop = 36, thing = 22, note = 34, toggle = 26 }
local SLOT_FRAMES = { [1] = "Professions-Slot-Frame", [2] = "Professions-Slot-Frame-Green",
    [3] = "Professions-Slot-Frame-Blue", [4] = "Professions-Slot-Frame-Epic", [5] = "Professions-Slot-Frame-Legendary" }

local panel, tab, scrollBox, dataProvider, targetMenu, totalText, status, summary
local checkButton, planAgain, startTrip, sendButton, emptyText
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

local function ago(seenAt)
    local seconds = time() - seenAt
    if seconds < 90 then return L.SKILLUP_AGO_NOW end
    if seconds < 5400 then return L.SKILLUP_AGO_MINUTES:format(math.floor(seconds / 60 + 0.5)) end
    if seconds < 129600 then return L.SKILLUP_AGO_HOURS:format(math.floor(seconds / 3600 + 0.5)) end
    return L.SKILLUP_AGO_DAYS:format(math.floor(seconds / 86400 + 0.5))
end
SkillUp.Ago = ago

-- An item the client hasn't loaded yet has no name: it is asked for, a placeholder shows meanwhile,
-- and the panel redraws when it arrives (GET_ITEM_INFO_RECEIVED, Leveling.lua).
local function itemName(itemID)
    local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    if Kit.IsText(name, true) then return name end
    if Kit.IsNumber(itemID) and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
    SkillUp.namesMissing = true
    return RETRIEVING_ITEM_INFO or "..."
end

local function itemQuality(itemID)
    local q = itemID and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(itemID)
    return Kit.IsNumber(q) and q or nil
end

local function qualityName(itemID)
    local q = itemQuality(itemID)
    local color = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    local name = itemName(itemID)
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
        return step.recipe.name, L.SKILLUP_MAKE_SUB:format(step.crafts, itemName(step.item))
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
    if GameTooltip.SetItemByID then GameTooltip:SetItemByID(itemID) else GameTooltip:SetText(itemName(itemID)) end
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
            GameTooltip:AddLine(L.SKILLUP_TIP_NO_PRICE, 0.6, 0.6, 0.6, true)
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
        if elsewhere.mail > 0 then GameTooltip:AddLine(L.SKILLUP_IN_MAIL:format(elsewhere.mail), 0.25, 0.75, 0.25) end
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

function SkillUp.StopTitle(stop)
    local p = stop.place
    if stop.kind == "mail" then return L.SKILLUP_STOP_MAIL end
    if stop.kind == "trainer" then return p and L.SKILLUP_STOP_TRAINER:format(p.name) or L.SKILLUP_STOP_ANY_TRAINER end
    if stop.kind == "auction" then return p and L.SKILLUP_STOP_AUCTION:format(p.name) or L.SKILLUP_STOP_ANY_AUCTION end
    return p and p.name or "?"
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
    -- OpenRecipe selects later and resets the amount box: set it a moment after.
    C_Timer.After(0.1, function()
        local page = _G.ProfessionsFrame and _G.ProfessionsFrame.CraftingPage
        local box = page and page.CreateMultipleInputBox
        if box and box.SetValue and box.IsEnabled and box:IsEnabled() then pcall(box.SetValue, box, step.crafts) end
    end)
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
                    ns.Say(module, stop.kind == "trainer" and L.SKILLUP_NO_TRAINER or L.SKILLUP_PIN_FAILED)
                end
                return
            end
        end
    end
end

local function clickStep(step, button)
    if button == "RightButton" then
        if step.kind == "craft" or step.kind == "learn" then
            SkillUp.LeaveOut(SkillUp.route and SkillUp.route.line, step.recipe.id, true)
        end
        return
    end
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
            ns.Say(module, L.SKILLUP_PIN_NONE)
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
        ns.Say(module, L.SKILLUP_PIN_FAILED)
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
        w.minus:SetShown(w.glyphs and not d.closed)
        w.plus:SetShown(w.glyphs and d.closed == true)
        w.fold:SetText(w.glyphs and "" or (d.closed and "+" or "-"))
        return
    end
    if d.click or d.tip then w.hover:Show() end
    if d.kind == "note" then
        w.note:Show()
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

local function header(add, key, label, figure)
    local closed = folded(key)
    add({ kind = "header", label = label, figure = figure, closed = closed, click = function()
        module.db.closed[key] = not closed or nil
        SkillUp.OnRoute()
    end })
    return not closed
end

-- What a material of the step still takes, said where to get it: "auction x48 · 2g 16s" at the
-- auction house, "merchant x30 · 1g 50s" at a merchant, "make 3" when the route makes it, "have all" (green).
-- The shopping row's cost is for the whole route's missing amount: this step's share is priced per unit.
function SkillUp.MaterialFigure(need, have, row)
    if have >= need then return L.SKILLUP_HAVE_ALL, GREEN end
    if row and row.craft then return L.SKILLUP_MAKE_SHORT:format(row.craft.crafts), SOFT end
    local buy = need - have
    local cost = row and row.cost
    if cost and (row.missing or 0) > 0 then cost = cost * math.min(buy, row.missing) / row.missing end
    local what = (row and row.source == "merchant") and L.SKILLUP_BUY_MERCHANT or L.SKILLUP_BUY_AUCTION
    if not cost then return what:format(buy, "?"), SOFT end
    return what:format(buy, coins(cost)), WHITE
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
            add({ kind = "ready", indent = 40, color = { 0.25, 0.75, 0.25 },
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
    -- No total on the bar: it is what the header's "up front" already says.
    if not header(add, "trip", L.SKILLUP_TRIP, #trip.stops > 0 and tostring(#trip.stops) or nil) then return end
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
        add({ kind = "line", text = L.SKILLUP_NO_SELLER, color = { 1, 0.35, 0.3 } })
        for _, thing in ipairs(trip.unknown) do
            add({ kind = "thing", itemID = thing.itemID, icon = thing.itemID and C_Item.GetItemIconByID and C_Item.GetItemIconByID(thing.itemID),
                text = thingText(thing), right = "?", rightColor = SOFT,
                click = thing.itemID and function() clickItem(thing.itemID) end or nil,
                tip = thing.itemID and function(self) materialTip(self, thing.itemID, thing.row) end or nil })
        end
    end
    -- Start Trip and Shopping List are in the footer, under the list; right-clicking Shopping List
    -- adds or leaves out what merchants sell.
end

-- A recipe's icon: the item it makes, as the recipe list shows it; the recipe's own icon, the spell's
-- last (a profession spell's texture is the game's generic logo on Forever).
local function recipeIcon(id)
    local schematic = SkillUp.Schematic and SkillUp.Schematic(id)
    local output = schematic and schematic.outputItemID
    local icon = Kit.IsNumber(output) and C_Item.GetItemIconByID and C_Item.GetItemIconByID(output)
    if icon then return icon end
    local info = SkillUp.RecipeInfo and SkillUp.RecipeInfo(id)
    if info and info.icon then return info.icon end
    return C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id) or nil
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
    if steps[1] and header(add, "next", L.SKILLUP_NEXT, nil) then nextSection(add, steps[1], byItem) end
    -- The Later bar's span only when it isn't the header's (Next is a learn or rank step: the same).
    local laterFrom = steps[2] and (steps[2].from or steps[2].at or route.skill)
    local span = laterFrom and laterFrom ~= route.skill and L.SKILLUP_SPAN:format(laterFrom, result.reached) or nil
    if #steps > 1 and header(add, "later", L.SKILLUP_LATER, span) then
        for i = 2, #steps do
            local step = steps[i]
            add({ kind = "step", step = step, click = function(b) clickStep(step, b) end, tip = function(self) stepTip(self, step) end })
        end
    end
    if result.stuck then
        local text = #steps > 0 and L.SKILLUP_STOPS_AT:format(result.reached) or L.SKILLUP_NO_ROUTE:format(result.reached)
        if #SkillUp.LeftOut(route.line) > 0 then text = text .. " " .. L.SKILLUP_LEFT_OUT_HINT end
        add({ kind = "note", text = text, color = { 1, 0.35, 0.3 } })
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

-- What the plan makes you spend (materials, training, recipes, fees), in words: "Spend 15g", "+" after
-- it while a material has no price.
function SkillUp.TotalText(result)
    if not result then return "", WHITE end
    local pay = (result.spend or 0) + (result.fees or 0)
    if pay <= 0 and result.unpriced then return L.SKILLUP_TOTAL_UNKNOWN, SOFT end
    if pay <= 0 then return L.SKILLUP_COSTS_NOTHING, GOLD end
    return L.SKILLUP_SPEND:format(coins(pay) .. (result.unpriced and "+" or "")), GOLD
end

-- Where you end up once what you make is sold to merchants: "82s profit" (green) or "3g after
-- selling"; nil when nothing is sold back or a price is missing (no claim then).
function SkillUp.NetText(result)
    if not result or result.unpriced or (result.back or 0) <= 0 then return nil end
    local total = result.total or 0
    if total < 0 then return L.SKILLUP_PROFIT:format(coins(-total)), GREEN end
    return L.SKILLUP_NET:format(coins(total)), SOFT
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

local function modeLabel(mode)
    return mode == "fastest" and L.SKILLUP_MODE_FASTEST or L.SKILLUP_MODE_CHEAPEST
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
    -- Header line 1: the target and the mode, the total in words.
    targetMenu:SetShown(route ~= nil)
    if targetMenu.SetDefaultText and route then
        targetMenu:SetDefaultText(L.SKILLUP_TO:format(route.target) .. " · " .. modeLabel(module.db.mode))
    end
    if targetMenu.GenerateMenu then targetMenu:GenerateMenu() end
    local total, totalColor = SkillUp.TotalText(result)
    totalText:SetText(total)
    totalText:SetTextColor(totalColor[1], totalColor[2], totalColor[3])
    totalText.result = result
    totalText.seen = pricesSeen(result)
    -- Line 2: the size of the plan and where you end up after selling; at the right Planning… or what
    -- planning again saves.
    local line = result and L.SKILLUP_SUMMARY:format(route.skill, result.reached, result.crafts) or ""
    local net, netColor = SkillUp.NetText(result)
    if net then
        line = line .. " · " .. ("|cff%02x%02x%02x"):format(netColor[1] * 255, netColor[2] * 255, netColor[3] * 255) .. net .. "|r"
    end
    summary:SetText(line)
    local parts = {}
    if route and route.planning then parts[#parts + 1] = L.SKILLUP_PLANNING end
    if route and result and route.saving then parts[#parts + 1] = "|cff40bf40" .. L.SKILLUP_SAVING:format(coins(route.saving)) .. "|r" end
    status:SetText(table.concat(parts, " · "))
    local items = {}
    for _, row in ipairs(result and result.shopping or {}) do
        if not row.craft and row.source ~= "merchant" then items[#items + 1] = row.itemID end
    end
    local houseOpen = SkillUp.Check and SkillUp.Check.HouseOpen()
    checkButton:SetShown(houseOpen and #items > 0 or false)
    checkButton.items = items
    checkButton:SetText(checkLabel())
    -- Footer: Start Trip (Check Prices in its place while the auction house is open), Shopping List,
    -- Plan Again.
    local trip = result and SkillUp.Trip(route)
    startTrip:SetShown(trip ~= nil and not checkButton:IsShown())
    startTrip:SetEnabled(trip and SkillUp.NextStop(trip) ~= nil or false)
    local canSend = trip ~= nil and ns.Auctionator.CanSendList()
    sendButton:SetShown(canSend and true or false)
    if canSend then
        local list = SkillUp.ListToSend(route)
        local sent = SkillUp.sent and GetTime() < SkillUp.sent.untilTime and SkillUp.sent.text
        sendButton:SetText(sent or L.SKILLUP_SEND)
        sendButton:SetEnabled(not sent and #list.items > 0)
        sendButton.tip = L.SKILLUP_SEND_TIP:format(list.name) .. "\n\n"
            .. (module.db.sendVendor and L.SKILLUP_SEND_MERCHANT_ON or L.SKILLUP_SEND_MERCHANT_OFF)
    end
    planAgain:SetShown(route ~= nil and route.kept == true)
    planAgain.line = route and route.line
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
function SkillUp.RefreshPanel() refresh() end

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
    if hasAtlas("common-insideframe") then inset:SetAtlas("common-insideframe") else inset:Hide() end
    return f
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
    targetMenu:SetWidth(150)
    if targetMenu.SetupMenu then
        targetMenu:SetupMenu(function(_, root)
            local route = SkillUp.route
            if not route then return end
            for _, t in ipairs(SkillUp.Targets(route.line, route.skill, route.most)) do
                root:CreateRadio(L.SKILLUP_TO:format(t), function() return route.target == t end,
                    function() SkillUp.SetTarget(route.line, t) end)
            end
            if not SkillUp.SetMode then return end
            root:CreateDivider()
            root:CreateTitle(L.SKILLUP_MODE)
            for _, mode in ipairs({ "cheapest", "fastest" }) do
                root:CreateRadio(modeLabel(mode), function() return (module.db.mode or "cheapest") == mode end,
                    function() SkillUp.SetMode(mode) end)
            end
            -- Recipes skipped with a right-click on their step: checked while skipped; a click uses
            -- one again.
            local skipped = SkillUp.LeftOut(route.line)
            if #skipped == 0 or not root.CreateCheckbox then return end
            root:CreateDivider()
            root:CreateTitle(L.SKILLUP_LEFT_OUT)
            for _, id in ipairs(skipped) do
                local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id) or tostring(id)
                root:CreateCheckbox(name, function() return SkillUp.IsLeftOut(route.line, id) end,
                    function() SkillUp.LeaveOut(route.line, id, not SkillUp.IsLeftOut(route.line, id)) end)
            end
        end)
    end
    targetMenu:HookScript("OnEnter", function(self) simpleTip(self, L.SKILLUP_MODE, L.SKILLUP_MODE_DESC) end)
    targetMenu:HookScript("OnLeave", GameTooltip_Hide)
    totalText = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    totalText:SetPoint("LEFT", targetMenu, "RIGHT", 6, 0)
    totalText:SetPoint("RIGHT", panel, "TOPRIGHT", -15, HEAD_ROW)
    totalText:SetJustifyH("RIGHT")
    totalText:SetWordWrap(false)
    local totalHit = CreateFrame("Frame", nil, panel)
    totalHit:SetAllPoints(totalText)
    totalHit:EnableMouse(true)
    totalHit:SetScript("OnEnter", function(self)
        local r = totalText.result
        if not r or GameTooltip:IsForbidden() then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText(L.SKILLUP_TOTAL_TIP, 1, 1, 1)
        GameTooltip:AddDoubleLine(L.SKILLUP_TIP_SPEND, coins(r.spend), 1, 0.82, 0, 1, 1, 1)
        if r.fees > 0 then GameTooltip:AddDoubleLine(L.SKILLUP_TIP_FEES, coins(r.fees), 1, 0.82, 0, 1, 1, 1) end
        if r.back > 0 then GameTooltip:AddDoubleLine(L.SKILLUP_TIP_BACK, "-" .. coins(r.back), 1, 0.82, 0, 1, 1, 1) end
        if r.unpriced then GameTooltip:AddLine(L.SKILLUP_UNPRICED_NOTE, 1, 0.82, 0, true) end
        if totalText.seen then
            GameTooltip:AddLine(L.SKILLUP_PRICES_SEEN:format(ago(totalText.seen)), SOFT[1], SOFT[2], SOFT[3], true)
        end
        GameTooltip:AddLine(L.SKILLUP_ESTIMATE_NOTE, SOFT[1], SOFT[2], SOFT[3], true)
        GameTooltip:Show()
    end)
    totalHit:SetScript("OnLeave", GameTooltip_Hide)

    checkButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    checkButton:SetSize(100, 22)
    checkButton:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 14, 8)
    checkButton:SetScript("OnClick", function(self)
        local check = SkillUp.Check
        if not check then return end
        if check.Running() then check.Stop() else check.All(self.items or {}) end
    end)
    checkButton:SetScript("OnEnter", function(self) simpleTip(self, L.SKILLUP_CHECK, L.SKILLUP_CHECK_TIP) end)
    checkButton:SetScript("OnLeave", GameTooltip_Hide)
    checkButton:Hide()

    status = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    status:SetPoint("RIGHT", panel, "TOPRIGHT", -15, SUMMARY_Y)
    status:SetJustifyH("RIGHT")
    status:SetWordWrap(false)
    status:SetTextColor(SOFT[1], SOFT[2], SOFT[3])

    summary = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    summary:SetPoint("LEFT", panel, "TOPLEFT", 20, SUMMARY_Y)
    summary:SetPoint("RIGHT", panel, "TOPRIGHT", -15, SUMMARY_Y)
    summary:SetJustifyH("LEFT")
    summary:SetWordWrap(false)
    summary:SetTextColor(SOFT[1], SOFT[2], SOFT[3])
    local summaryHit = CreateFrame("Frame", nil, panel)
    summaryHit:SetAllPoints(summary)
    summaryHit:EnableMouse(true)
    summaryHit:SetScript("OnEnter", function(self) simpleTip(self, summary:GetText() or "", L.SKILLUP_NET_TIP) end)
    summaryHit:SetScript("OnLeave", GameTooltip_Hide)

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

    planAgain = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    planAgain:SetSize(110, 22)
    planAgain:SetText(L.SKILLUP_PLAN_AGAIN)
    planAgain:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 8)
    planAgain:SetScript("OnClick", function(self) SkillUp.PlanAgain(self.line) end)
    planAgain:SetScript("OnEnter", function(self) simpleTip(self, L.SKILLUP_PLAN_AGAIN, L.SKILLUP_PLAN_AGAIN_TIP) end)
    planAgain:SetScript("OnLeave", GameTooltip_Hide)
    planAgain:Hide()

    startTrip = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    startTrip:SetSize(100, 22)
    startTrip:SetText(L.SKILLUP_START_TRIP)
    startTrip:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 14, 8)
    startTrip:SetScript("OnClick", function() SkillUp.StartTrip() end)
    startTrip:SetScript("OnEnter", function(self) simpleTip(self, L.SKILLUP_START_TRIP, L.SKILLUP_START_TRIP_TIP) end)
    startTrip:SetScript("OnLeave", GameTooltip_Hide)
    startTrip:Hide()

    sendButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    sendButton:SetSize(110, 22)
    sendButton:SetPoint("LEFT", startTrip, "RIGHT", 4, 0)
    sendButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    sendButton:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            module.db.sendVendor = not module.db.sendVendor
            SkillUp.OnRoute()
            C_Timer.After(0.1, function()
                if self:IsMouseOver() and self:GetScript("OnEnter") then self:GetScript("OnEnter")(self) end
            end)
            return
        end
        SkillUp.SendList(SkillUp.route)
    end)
    sendButton:SetScript("OnEnter", function(self) simpleTip(self, L.SKILLUP_SEND, self.tip) end)
    sendButton:SetScript("OnLeave", GameTooltip_Hide)
    sendButton:Hide()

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
