-- Loot Feed (module ExtrasLootLog): a stack of rows near screen center showing items, money,
-- currency and reputation gained. Repeat gains of the same thing merge into the existing row.
-- Also: experience, skill-ups, quest objective progress, a junk summary after
-- looting junk, and a warning as the bags fill. Item rows can carry a glow for an item that starts
-- a quest and a coin for junk; rare and better loot can stay longer.
--
-- Paired files: this file owns the module, its options, and parsing game events into entries. LootFeedRows.lua (loaded first, ns.LootFeedRows)
-- owns the frame, row drawing, animation and expiry; see its header for the entry format.
--
-- Events: CHAT_MSG_LOOT, PLAYER_MONEY, CURRENCY_DISPLAY_UPDATE, CHAT_MSG_COMBAT_FACTION_CHANGE,
-- PLAYER_XP_UPDATE, CHAT_MSG_SKILL, UI_INFO_MESSAGE (objectives), BAG_UPDATE_DELAYED (junk and bag
-- space), PLAYER_REGEN_DISABLED/ENABLED (click-through in combat).
-- Settings: items, quality, money, currency, reputation, showCount, experience, skills, objectives,
-- junkSummary, bagWarn, questGlow, junkCoin, rareDuration (read here); duration, lines, fontSize,
-- background, side, look, compact, icons, growUp, tooltips, dismiss (read by LootFeedRows);
-- x, y, scale (written by Edit Mode). The module key stays "ExtrasLootLog" so saved settings persist.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit
local Rows = ns.LootFeedRows

local module = ns.Register("ExtrasLootLog", L.LOOTFEED_DESC, {
    enabled = true,
    items = true,
    quality = "0",
    money = true,
    currency = true,
    reputation = true,
    showCount = true,
    experience = true,
    skills = true,
    objectives = false,
    junkSummary = true,
    bagWarn = 4,
    questGlow = true,
    junkCoin = true,
    rareDuration = 0,
    dismiss = true,
    duration = 5,
    lines = 6,
    fontSize = 12,
    background = 100,
    side = "auto",      -- where rows fade out to: "auto" (the nearer screen edge), "left", "right"
    look = "card",
    compact = false,
    icons = "game",
    growUp = true,
    tooltips = false,
    party = true,
    hideChat = true,
    x = 330,
    y = 0,
    scale = 100,
})
if not module then
    return
end

module.title = ns.Title(L.LOOTFEED_TITLE)
module.category = "items"
local feed = Rows.New(module)

local SHOW, LOOK = L.LOOTFEED_SECTION_SHOW, L.LOOTFEED_SECTION_LOOK
module.options = {
    { key = "items", name = L.LOOTFEED_ITEMS, description = L.LOOTFEED_ITEMS_DESC, section = SHOW },
    { key = "quality", name = L.LOOTFEED_QUALITY, description = L.LOOTFEED_QUALITY_DESC, section = SHOW,
      requires = "items", choices = {
          { "0", L.LOOTFEED_QUALITY_POOR }, { "1", L.LOOTFEED_QUALITY_COMMON }, { "2", L.LOOTFEED_QUALITY_UNCOMMON },
          { "3", L.LOOTFEED_QUALITY_RARE }, { "4", L.LOOTFEED_QUALITY_EPIC } } },
    { key = "party", name = L.LOOTFEED_PARTY, description = L.LOOTFEED_PARTY_DESC, section = SHOW, requires = "items" },
    { key = "hideChat", name = L.LOOTFEED_HIDECHAT, description = L.LOOTFEED_HIDECHAT_DESC, section = SHOW },
    { key = "money", name = L.LOOTFEED_MONEY, description = L.LOOTFEED_MONEY_DESC, section = SHOW },
    { key = "currency", advanced = true, name = L.LOOTFEED_CURRENCY, description = L.LOOTFEED_CURRENCY_DESC, section = SHOW },
    { key = "reputation", name = L.LOOTFEED_REP, description = L.LOOTFEED_REP_DESC, section = SHOW },
    { key = "showCount", advanced = true, name = L.LOOTFEED_COUNT, description = L.LOOTFEED_COUNT_DESC, section = SHOW },
    { key = "experience", name = L.LOOTFEED_XP, description = L.LOOTFEED_XP_DESC, section = SHOW },
    { key = "skills", advanced = true, name = L.LOOTFEED_SKILLS, description = L.LOOTFEED_SKILLS_DESC, section = SHOW },
    { key = "objectives", advanced = true, name = L.LOOTFEED_OBJECTIVES, description = L.LOOTFEED_OBJECTIVES_DESC, section = SHOW },
    { key = "junkSummary", advanced = true, name = L.LOOTFEED_JUNK, description = L.LOOTFEED_JUNK_DESC, section = SHOW },
    { key = "bagWarn", advanced = true, name = L.LOOTFEED_BAGWARN, description = L.LOOTFEED_BAGWARN_DESC, section = SHOW,
      min = 0, max = 20, step = 1, format = "%d", zero = L.SLIDER_OFF },
    { key = "questGlow", advanced = true, name = L.LOOTFEED_QUESTGLOW, description = L.LOOTFEED_QUESTGLOW_DESC, section = SHOW,
      requires = "items" },
    { key = "junkCoin", advanced = true, name = L.LOOTFEED_JUNKCOIN, description = L.LOOTFEED_JUNKCOIN_DESC, section = SHOW,
      requires = "items" },
    { key = "duration", name = L.LOOTFEED_DURATION, description = L.LOOTFEED_DURATION_DESC, section = LOOK,
      min = 3, max = 20, step = 1, format = L.LOOTFEED_SECONDS },
    { key = "rareDuration", advanced = true, name = L.LOOTFEED_RARE_DURATION, description = L.LOOTFEED_RARE_DURATION_DESC,
      section = LOOK, min = 0, max = 30, step = 1, format = L.LOOTFEED_SECONDS, zero = L.LOOTFEED_RARE_SAME },
    { key = "lines", editMode = true, advanced = true, name = L.LOOTFEED_LINES, description = L.LOOTFEED_LINES_DESC, section = LOOK,
      min = 3, max = 12, step = 1, format = "%d" },
    { key = "fontSize", editMode = true, advanced = true, name = L.LOOTFEED_FONT, description = L.LOOTFEED_FONT_DESC, section = LOOK,
      min = 10, max = 16, step = 1, format = "%d" },
    { key = "background", editMode = true, advanced = true, name = L.LOOTFEED_BACKGROUND, description = L.LOOTFEED_BACKGROUND_DESC, section = LOOK,
      min = 0, max = 100, step = 5, format = "%d%%" },
    { key = "side", editMode = true, advanced = true, name = L.LOOTFEED_SIDE, description = L.LOOTFEED_SIDE_DESC, section = LOOK,
      choices = { { "auto", L.LOOTFEED_SIDE_AUTO }, { "right", L.LOOTFEED_SIDE_RIGHT }, { "left", L.LOOTFEED_SIDE_LEFT } } },
    { key = "compact", editMode = true, name = L.LOOTFEED_COMPACT, description = L.LOOTFEED_COMPACT_DESC, section = LOOK },
    { key = "look", editMode = true, name = L.LOOTFEED_LOOK, description = L.LOOTFEED_LOOK_DESC, section = LOOK,
      choices = { { "card", L.LOOTFEED_LOOK_CARD }, { "dark", L.LOOTFEED_LOOK_DARK }, { "band", L.LOOTFEED_LOOK_BAND },
          { "clean", L.LOOTFEED_LOOK_CLEAN } } },
    { key = "icons", advanced = true, name = L.LOOTFEED_ICONS, description = L.LOOTFEED_ICONS_DESC, section = LOOK,
      choices = { { "game", L.LOOTFEED_ICONS_GAME }, { "none", L.LOOTFEED_ICONS_NONE } } },
    { key = "growUp", editMode = true, advanced = true, name = L.LOOTFEED_GROW_UP, description = L.LOOTFEED_GROW_UP_DESC, section = LOOK },
    { key = "tooltips", advanced = true, name = L.LOOTFEED_TOOLTIPS, description = L.LOOTFEED_TOOLTIPS_DESC, section = LOOK },
    { key = "dismiss", advanced = true, name = L.LOOTFEED_DISMISS, description = L.LOOTFEED_DISMISS_DESC, section = LOOK },
}

-- RPGLootFeed does the same job; while it is loaded the feed waits (its settings are too different
-- to take over).
local replaced = ns.Replaces(module, { addon = "RPGLootFeed", notice = { L.LOOTFEED_RPG, L.LOOTFEED_RPG_DESC } })

local REP = "Interface\\Icons\\Achievement_Reputation_01"
local XP = "Interface\\Icons\\Spell_Holy_SurgeOfLight"
local SKILL = "Interface\\Icons\\INV_Misc_Note_01"
local QUEST = "Interface\\GossipFrame\\AvailableQuestIcon"
local BAG = "Interface\\Icons\\INV_Misc_Bag_08"
local XP_COLOR = { 0.58, 0.42, 1 }   -- the experience bar's purple
local SKILL_COLOR = { 0.25, 0.75, 1 }
local QUEST_GLOW = { 1, 0.82, 0 }
local DONE = { 0.25, 1, 0.25 }
local GREY = { 0.62, 0.62, 0.62 }
local RED = { 1, 0.3, 0.3 }
local RARE = 3 -- item quality from which `rareDuration` applies
local UP, DOWN = { 0.25, 1, 0.25 }, { 1, 0.3, 0.3 }

-- Chat message parsing ----------------------------------------------------------------------------
-- Loot and reputation have no structured event here, so the localized GlobalStrings format strings
-- (LOOT_ITEM_SELF etc.) are turned into Lua patterns and matched against the chat text.

-- Converts a printf-style format string into an anchored Lua pattern. Returns the pattern and
-- `order`, mapping capture index -> argument position, since translations may reorder arguments
-- with positional specifiers like "%2$s". %d captures digits, %f (e.g. "%.1f" bonus values)
-- captures digits and dots, %s captures lazily.
local function compile(fmt)
    local order, kinds, n = {}, {}, 0
    local s = fmt:gsub("%%(%d?)%$?[%.%d]*([sdf])", function(pos, kind)
        n = n + 1
        order[n], kinds[n] = tonumber(pos) or n, kind
        return "\001"
    end)
    -- Placeholders are swapped for \001 first so escaping magic characters can't touch them.
    s = s:gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0")
    local i = 0
    s = s:gsub("\001", function()
        i = i + 1
        return kinds[i] == "d" and "(%d+)" or kinds[i] == "f" and "([%d%.]+)" or "(.-)"
    end)
    return "^" .. s .. "$", order
end

-- Builds a matcher from a list of GlobalStrings names (missing ones are skipped). The matcher tries
-- them in order and returns the arguments in their original positions, or nil.
local function reader(names)
    local list = {}
    for _, name in ipairs(names) do
        local fmt = _G[name]
        if type(fmt) == "string" then
            local pattern, order = compile(fmt)
            list[#list + 1] = { pattern = pattern, order = order }
        end
    end
    return function(text)
        for _, entry in ipairs(list) do
            local caps = { text:match(entry.pattern) }
            if caps[1] then
                local args = {}
                for k, pos in ipairs(entry.order) do args[pos] = caps[k] end
                return args
            end
        end
    end
end

-- Self-only loot strings. Each _MULTIPLE variant must precede its single form: the single form's
-- trailing lazy capture would otherwise swallow the "x5" count.
local readItem = reader({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE",
    "LOOT_ITEM_PUSHED_SELF", "LOOT_ITEM_CREATED_SELF_MULTIPLE", "LOOT_ITEM_CREATED_SELF",
    "LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE", "LOOT_ITEM_BONUS_ROLL_SELF" })
-- Other players' loot (party and raid members): who, item link, count.
local readPartyItem = reader({ "LOOT_ITEM_MULTIPLE", "LOOT_ITEM", "LOOT_ITEM_PUSHED_MULTIPLE", "LOOT_ITEM_PUSHED" })
-- Self money lines (CHAT_MSG_MONEY), only to take them out of chat.
local readMoney = reader({ "YOU_LOOT_MONEY", "LOOT_MONEY_SPLIT" })

-- Bonus variants (achievement, Recruit-a-Friend) differ only in trailing text; args 1 and 2 are
-- still faction name and amount.
local readRepUp = reader({ "FACTION_STANDING_INCREASED", "FACTION_STANDING_INCREASED_ACH_BONUS",
    "FACTION_STANDING_INCREASED_BONUS", "FACTION_STANDING_INCREASED_DOUBLE_BONUS" })
local readRepDown = reader({ "FACTION_STANDING_DECREASED" })
local readSkill = reader({ "SKILL_RANK_UP" })
-- Objective progress the game prints at the top of the screen: name, count, needed.
local readObjective = reader({ "ERR_QUEST_ADD_KILL_SII", "ERR_QUEST_ADD_PLAYER_KILL_SII", "ERR_QUEST_ADD_FOUND_SII",
    "ERR_QUEST_ADD_ITEM_SII" })
local readObjectiveDone = reader({ "ERR_QUEST_OBJECTIVE_COMPLETE_S" })

-- Event handlers -> feed entries ------------------------------------------------------------------

-- Sub-line for item rows: total owned (bags + bank). Evaluated at draw time so it stays current.
local function ownedText(e)
    if not module.db.showCount then return "" end
    local have = C_Item.GetItemCount(e.id, true)
    return Kit.IsNumber(have) and L.LOOTFEED_HAVE:format(have) or ""
end

-- The same, short, for Compact Lines: "17x".
local function ownedShort(e)
    if not module.db.showCount then return "" end
    local have = C_Item.GetItemCount(e.id, true)
    return Kit.IsNumber(have) and L.LOOTFEED_HAVE_SHORT:format(have) or ""
end

-- Minimum item quality to show. The option is a choice control, so it is saved as a string.
local function lowestQuality()
    return tonumber(module.db.quality) or 0
end

-- Quality from the link itself, for items not yet in the client cache. Newer links carry
-- "|cnIQ<n>:" color tags; older ones a hex color matched against ITEM_QUALITY_COLORS.
local function qualityFromLink(link)
    local q = tonumber(link:match("|cnIQ(%d):"))
    if q then return q end
    local hex = link:match("|c(%x%x%x%x%x%x%x%x)")
    if hex and ITEM_QUALITY_COLORS then
        hex = hex:lower()
        for quality, color in pairs(ITEM_QUALITY_COLORS) do
            if color.hex and color.hex:lower():find(hex, 1, true) then return quality end
        end
    end
end

-- Whether an item is junk: poor quality.
local function isJunk(_, quality)
    return quality == 0
end

-- Whether the item's tooltip says it starts a quest (ITEM_STARTS_QUEST), from the tooltip data.
local function startsQuest(link)
    local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink(link)
    if type(data) ~= "table" or type(data.lines) ~= "table" or not ITEM_STARTS_QUEST then return false end
    for _, line in ipairs(data.lines) do
        if line.leftText == ITEM_STARTS_QUEST then return true end
    end
    return false
end

local junkPending = false -- junk was looted; the summary waits for the bags to settle

-- Session history (this login only, not saved): what the player gained, for /loot
-- (LootHistory.lua). Each record: { time, kind, id, link, name, icon, quality, count }; money and
-- experience also add to the totals. Listeners get (record) after each one.
local History = { records = {}, money = 0, xp = 0, listeners = {} }
ns.LootHistory = History
local MAX_RECORDS = 500
function History.Add(record)
    record.time = time()
    local list = History.records
    list[#list + 1] = record
    if #list > MAX_RECORDS then table.remove(list, 1) end
    if record.kind == "money" then History.money = History.money + record.count end
    if record.kind == "xp" then History.xp = History.xp + record.count end
    for _, fn in ipairs(History.listeners) do
        local ok, err = pcall(fn, record)
        if not ok then geterrorhandler()(err) end
    end
end
function History.Watch(fn)
    History.listeners[#History.listeners + 1] = fn
end

-- Another group member's loot, as a dimmer row with who looted it under the name.
local function onPartyItem(text, who)
    if not (module.db.party and IsInGroup()) then return end
    local args = readPartyItem(text)
    if not (args and args[1] and args[2]) then return end
    local looter, link = args[1], args[2]
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return end
    local quality = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(link)
    if not Kit.IsNumber(quality) then quality = qualityFromLink(link) end
    if not Kit.IsNumber(quality) then quality = nil end
    if quality and quality < math.max(lowestQuality(), 1) then return end -- never others' junk
    local name = Kit.IsText(who) and who ~= "" and who or looter
    feed.Add({ kind = "item", key = "party:" .. name .. ":" .. id, id = id, link = link,
        count = tonumber(args[3]) or 1, quality = quality, minor = true,
        name = link:match("%[(.-)%]") or link, icon = C_Item.GetItemIconByID(id),
        color = quality and Rows.QualityColor(quality) or Rows.WHITE,
        sub = function() return Ambiguate and Ambiguate(name, "short") or name end })
end

local function onItem(_, text, who)
    if not module.db.items or not Kit.IsText(text) then return end
    local args = readItem(text)
    local link = args and args[1]
    if not link then
        onPartyItem(text, who)
        return
    end
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return end
    local quality = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(link)
    if not Kit.IsNumber(quality) then quality = qualityFromLink(link) end -- not cached yet
    if not Kit.IsNumber(quality) then quality = nil end
    local junk = isJunk(id, quality)
    if junk and module.db.junkSummary then junkPending = true end
    History.Add({ kind = "item", id = id, link = link, name = link:match("%[(.-)%]") or link,
        icon = C_Item.GetItemIconByID(id), quality = quality, count = tonumber(args[2]) or 1 })
    if quality and quality < lowestQuality() then return end
    local color = quality and Rows.QualityColor(quality) or Rows.WHITE
    local db = module.db
    feed.Add({ kind = "item", key = "item:" .. id, id = id, link = link, count = tonumber(args[2]) or 1,
        quality = quality, name = link:match("%[(.-)%]") or link, icon = C_Item.GetItemIconByID(id), color = color,
        sub = ownedText, short = ownedShort, junk = db.junkCoin and junk or nil,
        glow = db.questGlow and startsQuest(link) and QUEST_GLOW or nil,
        duration = quality and quality >= RARE and db.rareDuration > 0 and db.rareDuration or nil })
end

-- PLAYER_MONEY gives no delta, so the previous balance is tracked. Gains while a vendor, mailbox,
-- trade or auction window is open are not loot and are skipped (Mailbox has its own summary).
local lastMoney
local function busyWithMoney()
    for _, name in ipairs({ "MerchantFrame", "MailFrame", "TradeFrame", "AuctionHouseFrame", "AuctionFrame" }) do
        local f = _G[name]
        if f and f:IsShown() then return true end
    end
    return false
end

local function onMoney()
    local money = GetMoney()
    local gained = lastMoney and money - lastMoney or 0
    lastMoney = money
    if gained <= 0 or busyWithMoney() then return end
    History.Add({ kind = "money", count = gained, name = GetMoneyString(gained, true), icon = Rows.COIN })
    if not module.db.money then return end
    feed.Add({ kind = "money", key = "money", count = gained, name = GetMoneyString(gained, true), icon = Rows.COIN,
        color = Rows.GOLD, nameColor = Rows.WHITE,
        onMerge = function(e) e.name = GetMoneyString(e.count, true) end })
end

-- CURRENCY_DISPLAY_UPDATE payload: currencyID, quantity, quantityChange, ... Losses are ignored.
local function onCurrency(_, currencyID, _, change)
    if not module.db.currency or not (Kit.IsNumber(currencyID) and Kit.IsNumber(change)) or change <= 0 then return end
    local info = C_CurrencyInfo.GetCurrencyInfo(currencyID)
    if not info then return end
    local link = C_CurrencyInfo.GetCurrencyLink and C_CurrencyInfo.GetCurrencyLink(currencyID, change)
    feed.Add({ kind = "currency", key = "currency:" .. currencyID, id = currencyID, link = link, count = change,
        name = info.name, icon = info.iconFileID, color = Rows.QualityColor(info.quality or 1), quality = info.quality,
        sub = function()
            if not module.db.showCount then return "" end
            local now = C_CurrencyInfo.GetCurrencyInfo(currencyID)
            return now and L.LOOTFEED_HAVE:format(now.quantity) or ""
        end,
        short = function()
            if not module.db.showCount then return "" end
            local now = C_CurrencyInfo.GetCurrencyInfo(currencyID)
            return now and L.LOOTFEED_HAVE_SHORT:format(now.quantity) or ""
        end })
end

-- Recolors a reputation row from its merged net total: green when net positive, red when negative.
-- Also used as onMerge so the color flips if gains and losses cancel out.
local function tintReputation(e)
    local color = e.count >= 0 and UP or DOWN
    e.color, e.subColor = color, color
end

local function reputationLine(e)
    return L.LOOTFEED_REP_LINE:format(e.count > 0 and "+" or "", e.count)
end

local function onFaction(_, text)
    if not module.db.reputation or not Kit.IsText(text) then return end
    local args, sign = readRepUp(text), 1
    if not args then args, sign = readRepDown(text), -1 end
    if not (args and args[1] and tonumber(args[2])) then return end
    local faction = args[1]
    local entry = { kind = "rep", key = "rep:" .. faction, count = tonumber(args[2]) * sign, icon = REP,
        name = faction, nameColor = Rows.WHITE, sub = reputationLine, onMerge = tintReputation,
        short = function(e) return ("%s%d"):format(e.count > 0 and "+" or "", e.count) end }
    tintReputation(entry)
    feed.Add(entry)
end

-- Experience: PLAYER_XP_UPDATE carries no amount, so the last reading is kept. A level-up adds
-- what was left of the old level to what the new one already has.
local lastXP, lastMax, lastLevel
local function readXP()
    local xp, max, level = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
    if Kit.IsNumber(xp) and Kit.IsNumber(max) and Kit.IsNumber(level) then return xp, max, level end
end

local function xpLine(e) return L.LOOTFEED_XP_LINE:format(e.count) end

local function xpProgress()
    if not module.db.showCount then return "" end
    local xp, max, level = readXP()
    if not xp or max <= 0 then return "" end
    return L.LOOTFEED_XP_PROGRESS:format(math.floor(xp / max * 100), level + 1)
end

local function onXP(_, unit)
    if unit and unit ~= "player" then return end
    local xp, max, level = readXP()
    if not xp then return end
    local gained
    if lastXP and level == lastLevel then
        gained = xp - lastXP
    elseif lastXP and level > lastLevel then
        gained = (lastMax - lastXP) + xp
    end
    lastXP, lastMax, lastLevel = xp, max, level
    if not gained or gained <= 0 then return end
    History.Add({ kind = "xp", count = gained, name = L.LOOTFEED_XP_LINE:format(gained), icon = XP })
    if not module.db.experience then return end
    feed.Add({ kind = "xp", key = "xp", count = gained, name = L.LOOTFEED_XP_LINE:format(gained), icon = XP,
        color = XP_COLOR, nameColor = Rows.WHITE, sub = xpProgress, onMerge = function(e) e.name = xpLine(e) end })
end

-- Skill-ups (SKILL_RANK_UP): one row per skill, showing its new rank.
local function onSkill(_, text)
    if not module.db.skills or not Kit.IsText(text) then return end
    local args = readSkill(text)
    local skill, rank = args and args[1], args and tonumber(args[2])
    if not (skill and rank) then return end
    local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(skill)
    feed.Add({ kind = "skill", key = "skill:" .. skill, replace = true, count = rank, name = skill,
        icon = icon or SKILL, color = SKILL_COLOR, nameColor = Rows.WHITE,
        sub = function() return L.LOOTFEED_SKILL_LINE:format(rank) end })
end

-- Quest objective progress, from the messages at the top of the screen.
local function onInfo(_, _, message)
    if not module.db.objectives or not Kit.IsText(message) then return end
    local args = readObjective(message)
    if args and args[1] and tonumber(args[2]) and tonumber(args[3]) then
        local have, need = tonumber(args[2]), tonumber(args[3])
        local done = have >= need
        feed.Add({ kind = "objective", key = "obj:" .. args[1], replace = true, count = have, name = args[1],
            icon = QUEST, color = Rows.GOLD, nameColor = Rows.WHITE, subColor = done and DONE or nil,
            sub = function() return L.LOOTFEED_OBJECTIVE_LINE:format(have, need) end })
        return
    end
    args = readObjectiveDone(message)
    if args and args[1] then
        feed.Add({ kind = "objective", key = "obj:" .. args[1], replace = true, count = 1, name = args[1],
            icon = QUEST, color = Rows.GOLD, nameColor = Rows.WHITE, subColor = DONE,
            sub = function() return L.LOOTFEED_OBJECTIVE_DONE end })
    end
end

-- Bags: the general-purpose bags only (family 0); quivers and profession bags hold one kind of thing.
local function eachBagSlot(fn)
    local Container = C_Container
    if not (Container and Container.GetContainerNumSlots and Container.GetContainerItemInfo) then return end
    for bag = BACKPACK_CONTAINER or 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, Container.GetContainerNumSlots(bag) or 0 do
            local info = Container.GetContainerItemInfo(bag, slot)
            if info then fn(info) end
        end
    end
end

local function freeSlots()
    local Container = C_Container
    if not (Container and Container.GetContainerNumFreeSlots) then return end
    local free = 0
    for bag = BACKPACK_CONTAINER or 0, NUM_BAG_SLOTS or 4 do
        local n, family = Container.GetContainerNumFreeSlots(bag)
        if Kit.IsNumber(n) and (not Kit.IsNumber(family) or family == 0) then free = free + n end
    end
    return free
end

-- Junk summary: how many bag slots junk fills and what a vendor pays for all of it.
local function showJunk()
    local slots, value = 0, 0
    eachBagSlot(function(info)
        local id = info.itemID
        if id and isJunk(id, info.quality) then
            slots = slots + 1
            local price = select(11, C_Item.GetItemInfo(info.hyperlink or id))
            if Kit.IsNumber(price) then value = value + price * (info.stackCount or 1) end
        end
    end)
    if slots == 0 then return end
    feed.Add({ kind = "junk", key = "junk", replace = true, count = slots, icon = Rows.COIN, color = GREY,
        nameColor = Rows.WHITE, name = L.LOOTFEED_JUNK_LINE:format(slots),
        sub = function() return value > 0 and L.LOOTFEED_JUNK_VALUE:format(GetMoneyString(value, true)) or "" end })
end

-- Bag space: a row when free slots drop to `bagWarn` or fewer, and again when the bags are full.
local lastFree
local function checkBags()
    local free = freeSlots()
    if not free then return end
    local before, warn = lastFree, module.db.bagWarn
    lastFree = free
    if warn <= 0 or not before or free >= before then return end
    local full = free == 0
    if not full and not (free <= warn and before > warn) then return end
    feed.Add({ kind = "bags", key = "bags", replace = true, count = free, icon = BAG,
        color = full and RED or Rows.GOLD, nameColor = full and RED or Rows.WHITE,
        name = full and L.LOOTFEED_BAGS_FULL or L.LOOTFEED_BAGS_LOW:format(free), sub = function() return "" end })
end

local function onBags()
    if junkPending then
        junkPending = false
        showJunk()
    end
    checkBags()
end

-- Hide Loot in Chat ---------------------------------------------------------------------------------
-- A chat filter takes out the lines the feed shows instead: your own loot (when Items is on),
-- others' loot (when Party Loot is on), your money (Money) and currencies (Currency). Lines the
-- feed doesn't show, such as rolls, stay in chat.
local addFilter = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
local removeFilter = ChatFrameUtil and ChatFrameUtil.RemoveMessageEventFilter or ChatFrame_RemoveMessageEventFilter

local function shownInFeed(event, text)
    if not (module.enabled and module.db.hideChat and Kit.IsText(text)) then return false end
    local db = module.db
    if event == "CHAT_MSG_LOOT" then
        if readItem(text) then return db.items end
        if readPartyItem(text) then return db.items and db.party and IsInGroup() end
        return false
    end
    if event == "CHAT_MSG_MONEY" then return db.money and readMoney(text) ~= nil end
    if event == "CHAT_MSG_CURRENCY" then return db.currency end
    return false
end

local function chatFilter(_, event, text)
    return shownInFeed(event, text)
end
local FILTERED = { "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "CHAT_MSG_CURRENCY" }
local filtering = false

local function setFilters(on)
    if on == filtering or not (addFilter and removeFilter) then return end
    for _, event in ipairs(FILTERED) do
        if on then addFilter(event, chatFilter) else removeFilter(event, chatFilter) end
    end
    filtering = on
end
module.ShownInFeed = shownInFeed -- for the checks

-- Lifecycle -----------------------------------------------------------------------------------------

module.OnEnable = function(self)
    if not replaced.Enable() then return end
    setFilters(module.db.hideChat)
    local frame = feed.Show()
    lastMoney = GetMoney() -- baseline; without it the first gain after enabling is dropped
    lastXP, lastMax, lastLevel = readXP()
    lastFree, junkPending = freeSlots(), false
    self:On("CHAT_MSG_LOOT", onItem)
    self:On("PLAYER_MONEY", onMoney)
    self:On("CURRENCY_DISPLAY_UPDATE", onCurrency)
    self:On("CHAT_MSG_COMBAT_FACTION_CHANGE", onFaction)
    self:On("PLAYER_XP_UPDATE", onXP)
    self:On("CHAT_MSG_SKILL", onSkill)
    self:On("UI_INFO_MESSAGE", onInfo)
    self:On("BAG_UPDATE_DELAYED", onBags)
    -- Rows let the mouse through in combat : redraw as combat starts and ends.
    self:On("PLAYER_REGEN_DISABLED", feed.Redraw)
    self:On("PLAYER_REGEN_ENABLED", feed.Redraw)
    Kit.EditMode.Register(self, frame, L.LOOTFEED_TITLE, feed.Place, feed.Preview)
end

module.OnDisable = function()
    replaced.Stop()
    setFilters(false)
    feed.Hide()
end

module.OnOptionChanged = function()
    if module.enabled then
        setFilters(module.db.hideChat)
        feed.Redraw()
    end
end
