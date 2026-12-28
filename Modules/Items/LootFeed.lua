-- Loot Feed (module ExtrasLootLog): a stack of rows near screen center showing items, money,
-- currency and reputation gained. Repeat gains of the same thing merge into the existing row.
-- Also: experience, skill-ups and a warning as the bags fill. Item rows can carry a glow for an item
-- that starts a quest; rare and better loot can stay longer. Only what you gain: others' loot stays in chat (who got what in a group), and junk is left to junk addons.
--
-- Paired files: this file owns the module, its options, and parsing game events into entries. LootFeedRows.lua (loaded first, ns.LootFeedRows)
-- owns the frame, row drawing, animation and expiry; see its header for the entry format.
--
-- Events: CHAT_MSG_LOOT, PLAYER_MONEY, CURRENCY_DISPLAY_UPDATE, CHAT_MSG_COMBAT_FACTION_CHANGE,
-- PLAYER_XP_UPDATE, CHAT_MSG_SKILL, BAG_UPDATE_DELAYED (bag space), PLAYER_REGEN_DISABLED/ENABLED (click-through in combat).
-- Settings: items, quality, money, currency, reputation, showCount, experience, skills,
-- bagWarn, questGlow, rareDuration, hideChat (read here); duration, lines, fontSize,
-- background, side, look, compact, icons, growUp, tooltips, dismiss (read by LootFeedRows);
-- x, y, scale (written by Edit Mode). The module key stays "ExtrasLootLog" so saved settings persist.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit
local Rows = ns.LootFeedRows
assert(Rows, "LootFeed.lua loads after LootFeedRows.lua (ForeverGearbox.toc)")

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
    bagWarn = 4,
    questGlow = true,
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
    hideChat = true,
    historyWindow = {}, -- where the history window was dragged: { point, relPoint, x, y } (LootHistory.lua)
    x = 330,
    y = 0,
    scale = 100,
})

module.title = L.LOOTFEED_TITLE
module.category = "items"

-- Session history (this login only, not saved): what the player gained, for /loothistory
-- (LootHistory.lua). Each record: { time, kind, id, link, name, icon, quality, count }. Only the last
-- MAX_RECORDS are kept, so the sums stand apart: money, xp, itemCount, and byItem (key -> one entry
-- with the count of all of that item; the key is History.ItemKey, the feed's rows use it too). Listeners get
-- (record) after each one.
local History = { records = {}, byItem = {}, itemCount = 0, money = 0, xp = 0, listeners = {} }
ns.LootHistory = History
local MAX_RECORDS = 500
-- One item ID can come with different suffixes ("of the Bear", "of the Owl"): the name tells them apart.
function History.ItemKey(id, name)
    return "item:" .. id .. ":" .. name
end
local function addItem(record)
    local key = History.ItemKey(record.id, record.name)
    local sum = History.byItem[key]
    if not sum then
        sum = { kind = "item", id = record.id, link = record.link, name = record.name, icon = record.icon,
            quality = record.quality, count = 0 }
        History.byItem[key] = sum
    end
    sum.count = sum.count + record.count
    History.itemCount = History.itemCount + record.count
end
function History.Clear()
    wipe(History.records)
    wipe(History.byItem)
    History.itemCount, History.money, History.xp = 0, 0, 0
end
function History.Add(record)
    record.time = time()
    local list = History.records
    list[#list + 1] = record
    if #list > MAX_RECORDS then table.remove(list, 1) end
    if record.kind == "item" then addItem(record) end
    if record.kind == "money" then History.money = History.money + record.count end
    if record.kind == "xp" then History.xp = History.xp + record.count end
    for _, fn in ipairs(History.listeners) do Kit.Call(fn, record) end
end
function History.Watch(fn)
    History.listeners[#History.listeners + 1] = fn
end
-- The history window's toggle, which LootHistory.lua hands over once its window code has loaded.
-- Callers ask CanToggle and call Toggle; neither looks into this table for a field another file set.
local openWindow
function History.SetToggle(fn) openWindow = fn end
function History.CanToggle() return openWindow ~= nil end
function History.Toggle()
    if openWindow then return openWindow() end
    return false
end

local feed = Rows.New(module, History)

local SHOW, LOOK = L.LOOTFEED_SECTION_SHOW, L.LOOTFEED_SECTION_LOOK
module.options = {
    { key = "items", name = L.LOOTFEED_ITEMS, description = L.LOOTFEED_ITEMS_DESC, section = SHOW },
    { key = "quality", name = L.LOOTFEED_QUALITY, description = L.LOOTFEED_QUALITY_DESC, section = SHOW,
      requires = "items", choices = {
          { "0", L.LOOTFEED_QUALITY_POOR }, { "1", L.LOOTFEED_QUALITY_COMMON }, { "2", L.LOOTFEED_QUALITY_UNCOMMON },
          { "3", L.LOOTFEED_QUALITY_RARE }, { "4", L.LOOTFEED_QUALITY_EPIC } } },
    { key = "hideChat", name = L.LOOTFEED_HIDECHAT, description = L.LOOTFEED_HIDECHAT_DESC, section = SHOW },
    { key = "money", name = L.LOOTFEED_MONEY, description = L.LOOTFEED_MONEY_DESC, section = SHOW },
    { key = "currency", advanced = true, name = L.LOOTFEED_CURRENCY, description = L.LOOTFEED_CURRENCY_DESC, section = SHOW },
    { key = "reputation", name = L.LOOTFEED_REP, description = L.LOOTFEED_REP_DESC, section = SHOW },
    { key = "showCount", advanced = true, name = L.LOOTFEED_COUNT, description = L.LOOTFEED_COUNT_DESC, section = SHOW },
    { key = "experience", name = L.LOOTFEED_XP, description = L.LOOTFEED_XP_DESC, section = SHOW },
    { key = "skills", advanced = true, name = L.LOOTFEED_SKILLS, description = L.LOOTFEED_SKILLS_DESC, section = SHOW },
    { key = "bagWarn", advanced = true, name = L.LOOTFEED_BAGWARN, description = L.LOOTFEED_BAGWARN_DESC, section = SHOW,
      min = 0, max = 20, step = 1, format = "%d", zero = L.SLIDER_OFF },
    { key = "questGlow", advanced = true, name = L.LOOTFEED_QUESTGLOW, description = L.LOOTFEED_QUESTGLOW_DESC, section = SHOW,
      requires = "items" },
    { key = "duration", name = L.LOOTFEED_DURATION, description = L.LOOTFEED_DURATION_DESC, section = LOOK,
      min = 3, max = 20, step = 1, format = L.SECONDS },
    { key = "rareDuration", advanced = true, name = L.LOOTFEED_RARE_DURATION, description = L.LOOTFEED_RARE_DURATION_DESC,
      section = LOOK, min = 0, max = 30, step = 1, format = L.SECONDS, zero = L.LOOTFEED_RARE_SAME },
    { key = "lines", editMode = true, advanced = true, name = L.LOOTFEED_LINES, description = L.LOOTFEED_LINES_DESC, section = LOOK,
      min = 3, max = 12, step = 1, format = "%d" },
    { key = "fontSize", advanced = true, name = L.LOOTFEED_FONT, description = L.LOOTFEED_FONT_DESC, section = LOOK,
      min = 10, max = 16, step = 1, format = "%d" },
    { key = "background", advanced = true, name = L.LOOTFEED_BACKGROUND, description = L.LOOTFEED_BACKGROUND_DESC, section = LOOK,
      min = 0, max = 100, step = 5, format = "%d%%" },
    { key = "side", editMode = true, advanced = true, name = L.LOOTFEED_SIDE, description = L.LOOTFEED_SIDE_DESC, section = LOOK,
      choices = { { "auto", L.LOOTFEED_SIDE_AUTO }, { "right", L.LOOTFEED_SIDE_RIGHT }, { "left", L.LOOTFEED_SIDE_LEFT } } },
    { key = "compact", name = L.LOOTFEED_COMPACT, description = L.LOOTFEED_COMPACT_DESC, section = LOOK },
    { key = "look", name = L.LOOTFEED_LOOK, description = L.LOOTFEED_LOOK_DESC, section = LOOK,
      choices = { { "card", L.LOOTFEED_LOOK_CARD }, { "clean", L.LOOTFEED_LOOK_CLEAN } } },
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
local BAG = "Interface\\Icons\\INV_Misc_Bag_08"
local XP_COLOR = { 0.58, 0.42, 1 }   -- the experience bar's purple
local SKILL_COLOR = { 0.25, 0.75, 1 }
local QUEST_GLOW = Kit.Colors.gold
local RED = Kit.Colors.red
local RARE = 3 -- item quality from which `rareDuration` applies
local UP, DOWN = Kit.Colors.green, Kit.Colors.red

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
-- Self money lines (CHAT_MSG_MONEY), only to take them out of chat.
local readMoney = reader({ "YOU_LOOT_MONEY", "YOU_LOOT_MONEY_MOD", "YOU_LOOT_MONEY_GUILD",
    "LOOT_MONEY_SPLIT", "LOOT_MONEY_SPLIT_MOD", "LOOT_MONEY_SPLIT_GUILD" })
-- Currency gained (CHAT_MSG_CURRENCY), only to take it out of chat; a loss is no gain and stays there.
local readCurrency = reader({ "CURRENCY_GAINED_MULTIPLE", "CURRENCY_GAINED_MULTIPLE_BONUS", "CURRENCY_GAINED" })

-- Bonus variants (achievement, Recruit-a-Friend) differ only in trailing text; args 1 and 2 are
-- still faction name and amount.
local readRepUp = reader({ "FACTION_STANDING_INCREASED", "FACTION_STANDING_INCREASED_ACH_BONUS",
    "FACTION_STANDING_INCREASED_BONUS", "FACTION_STANDING_INCREASED_DOUBLE_BONUS" })
local readRepDown = reader({ "FACTION_STANDING_DECREASED" })
local readSkill = reader({ "SKILL_RANK_UP" })

-- Event handlers -> feed entries ------------------------------------------------------------------

-- Sub-line for item rows: total owned (bags + bank). Evaluated at draw time, and drawn again after
-- each bag update (onBags): the loot line can arrive before the item counts as in the bags. Nothing
-- when you have none (used up or sold since).
local function owned(e)
    if not module.db.showCount then return nil end
    local have = C_Item.GetItemCount(e.id, true)
    return Kit.IsNumber(have) and have > 0 and have or nil
end

local function ownedText(e)
    local have = owned(e)
    return have and L.LOOTFEED_HAVE:format(have) or ""
end

-- The same, short, for Compact Lines: "17x".
local function ownedShort(e)
    local have = owned(e)
    return have and L.LOOTFEED_HAVE_SHORT:format(have) or ""
end

-- Minimum item quality to show. The option is a choice control, so it is saved as a string.
local function lowestQuality()
    return tonumber(module.db.quality) or 0
end

-- Quality from the link itself, for items not yet in the client cache. Most links carry
-- "|cnIQ<n>:" color tags; some still a hex color, matched against ITEM_QUALITY_COLORS.
local function qualityFromLink(link)
    local q = tonumber(link:match("|cnIQ(%d):"))
    if q then return q end
    local hex = link:match("|c(%x%x%x%x%x%x%x%x)")
    if hex then
        hex = hex:lower()
        for quality, color in pairs(ITEM_QUALITY_COLORS) do
            if color.hex and color.hex:lower():find(hex, 1, true) then return quality end
        end
    end
end

-- An item's quality, or nil when neither the client nor the link tells.
local function qualityOf(link)
    local quality = C_Item.GetItemQualityByID(link)
    if not Kit.IsNumber(quality) then quality = qualityFromLink(link) end -- not cached yet
    return Kit.IsNumber(quality) and quality or nil
end

-- Whether the feed shows an item of this quality (an unknown one is shown).
local function goodEnough(quality)
    return not quality or quality >= lowestQuality()
end

-- Whether the item's tooltip says it starts a quest (ITEM_STARTS_QUEST), from the tooltip data.
local function startsQuest(link)
    local data = C_TooltipInfo.GetHyperlink(link)
    if type(data) ~= "table" or type(data.lines) ~= "table" or not ITEM_STARTS_QUEST then return false end
    for _, line in ipairs(data.lines) do
        if line.leftText == ITEM_STARTS_QUEST then return true end
    end
    return false
end

local function onItem(_, text)
    if not Kit.IsText(text) then return end
    local args = readItem(text)
    local link = args and args[1]
    if not link then return end -- someone else's loot: it stays in chat
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return end
    local quality, name = qualityOf(link), link:match("%[(.-)%]") or link
    local icon, count = C_Item.GetItemIconByID(id), tonumber(args[2]) or 1
    History.Add({ kind = "item", id = id, link = link, name = name, icon = icon, quality = quality, count = count })
    if not module.db.items or not goodEnough(quality) then return end
    local color = quality and Rows.QualityColor(quality) or Rows.WHITE
    local db = module.db
    feed.Add({ kind = "item", key = History.ItemKey(id, name), id = id, link = link, count = count,
        quality = quality, name = name, icon = icon, color = color,
        sub = ownedText, short = ownedShort,
        glow = db.questGlow and startsQuest(link) and QUEST_GLOW or nil,
        duration = quality and quality >= RARE and db.rareDuration > 0 and db.rareDuration or nil })
end

-- PLAYER_MONEY gives no delta, so the previous balance is tracked. Gains while a vendor, mailbox,
-- trade or auction window is open are not loot and are skipped (Mailbox has its own summary); nor is
-- gold taken out of a bank. The banks are asked for by the kind of NPC, not their window: bag addons
-- put their own in its place.
local lastMoney
local function atBank()
    local kinds = Enum.PlayerInteractionType
    for _, kind in ipairs({ kinds.Banker, kinds.CharacterBanker, kinds.AccountBanker, kinds.GuildBanker }) do
        if C_PlayerInteractionManager.IsInteractingWithNpcOfType(kind) then return true end
    end
    return false
end
local function busyWithMoney()
    if atBank() then return true end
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

-- Currencies the game only counts with (talent resets, renown ranks): the client's tables leave their
-- description empty or mark them [DNT], in every language.
local function isInternal(info)
    if info.description == "" then return true end
    return (info.name .. (info.description or "")):find("[DNT]", 1, true) ~= nil
end

-- CURRENCY_DISPLAY_UPDATE payload: currencyID, quantity, quantityChange, ... Losses are ignored.
local function onCurrency(_, currencyID, _, change)
    if not module.db.currency or not (Kit.IsNumber(currencyID) and Kit.IsNumber(change)) or change <= 0 then return end
    local info = C_CurrencyInfo.GetCurrencyInfo(currencyID)
    if not info or isInternal(info) then return end
    local link = C_CurrencyInfo.GetCurrencyLink(currencyID, change)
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
-- what was left of the old level to what the new one already has. A new level shows in the experience
-- itself (less than before, or another amount to reach): UnitLevel can still give the old one here.
local lastXP, lastMax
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
    local xp, max = readXP()
    if not xp then return end
    local gained
    if lastXP then
        local newLevel = xp < lastXP or max ~= lastMax
        gained = newLevel and (lastMax - lastXP) + xp or xp - lastXP
    end
    lastXP, lastMax = xp, max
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
    local icon = C_Spell.GetSpellTexture(skill)
    feed.Add({ kind = "skill", key = "skill:" .. skill, replace = true, count = rank, name = skill,
        icon = icon or SKILL, color = SKILL_COLOR, nameColor = Rows.WHITE,
        sub = function() return L.LOOTFEED_SKILL_LINE:format(rank) end })
end

-- Bags: the general-purpose bags only (family 0); quivers and profession bags hold one kind of thing.
local function freeSlots()
    local free = 0
    for bag = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
        local n, family = C_Container.GetContainerNumFreeSlots(bag)
        if Kit.IsNumber(n) and (not Kit.IsNumber(family) or family == 0) then free = free + n end
    end
    return free
end

-- Bag space: a row when free slots drop to `bagWarn` or fewer, and again when the bags are full.
local lastFree
local function checkBags()
    local free = freeSlots()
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
    checkBags()
    feed.Redraw() -- the "You have" counts
end

-- Hide Loot in Chat ---------------------------------------------------------------------------------
-- A chat filter takes out the lines the feed shows instead: your own loot (when Items is on, and from
-- Lowest Quality up), your money (Money) and currencies you gain (Currency). It moves your loot from chat to the feed; it deletes
-- nothing: lines the feed doesn't show, others' loot and rolls, stay in chat.
local function shownInFeed(event, text)
    if not (module.enabled and module.db.hideChat and Kit.IsText(text)) then return false end
    local db = module.db
    if event == "CHAT_MSG_LOOT" then
        local args = db.items and readItem(text)
        return args and args[1] ~= nil and goodEnough(qualityOf(args[1])) or false
    end
    if event == "CHAT_MSG_MONEY" then return db.money and readMoney(text) ~= nil end
    if event == "CHAT_MSG_CURRENCY" then return db.currency and readCurrency(text) ~= nil end
    return false
end

local function chatFilter(_, event, text)
    return shownInFeed(event, text)
end
local FILTERED = { "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "CHAT_MSG_CURRENCY" }
local filtering = false

local function setFilters(on)
    if on == filtering then return end
    local change = on and ChatFrameUtil.AddMessageEventFilter or ChatFrameUtil.RemoveMessageEventFilter
    for _, event in ipairs(FILTERED) do change(event, chatFilter) end
    filtering = on
end
ns.Test.LootFeed = { ShownInFeed = shownInFeed }

-- Lifecycle -----------------------------------------------------------------------------------------

module.OnEnable = function(self)
    if not replaced.Enable() then return end
    setFilters(module.db.hideChat)
    local frame = feed.Show()
    lastMoney = GetMoney() -- baseline; without it the first gain after enabling is dropped
    lastXP, lastMax = readXP()
    lastFree = freeSlots()
    self:On("CHAT_MSG_LOOT", onItem)
    self:On("PLAYER_MONEY", onMoney)
    self:On("CURRENCY_DISPLAY_UPDATE", onCurrency)
    self:On("CHAT_MSG_COMBAT_FACTION_CHANGE", onFaction)
    self:On("PLAYER_XP_UPDATE", onXP)
    self:On("CHAT_MSG_SKILL", onSkill)
    self:On("BAG_UPDATE_DELAYED", onBags)
    -- Rows let the mouse through in combat.
    self:On("PLAYER_REGEN_DISABLED", function() feed.SetFighting(true) end)
    self:On("PLAYER_REGEN_ENABLED", function() feed.SetFighting(false) end)
    Kit.EditMode.Register(self, frame, L.LOOTFEED_TITLE, feed.Place, feed.Preview)
end

module.OnDisable = function()
    replaced.Stop()
    setFilters(false)
    feed.Hide()
end

module.OnOptionChanged = function()
    if replaced.Running() then -- idle: the other addon shows the loot, so chat keeps its lines
        setFilters(module.db.hideChat)
        feed.Redraw()
    end
end
