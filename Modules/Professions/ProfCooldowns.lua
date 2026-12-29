-- Profession Cooldowns (module GearboxProfCooldowns): says in chat when a long profession cooldown
-- is ready again, on this character or another one of the account, so it isn't left unused for
-- days. At login: the ones ready now; while playing: each one the moment it comes ready.
-- On demand (/cooldowns, or the button on the settings page): every one known, ready or when.
--
-- Tracked (Forever's SpellCooldowns, build 1.60.1.71542; a spell's own or its category's time):
--   * Transmute: every transmute with a long cooldown shares category 310 ("Transmute - Alchemy"),
--     so one ID on cooldown means all are: Arcanite and Forever's Legionite 47 h, the elemental
--     ones 23 h, Refined Scale of Onyxia. (Iron to Gold, Mithril to Truesilver: 1 h, own, left out.)
--   * Mooncloth (Tailoring) 95 h.
--   * Salt Shaker (item 15846, Leatherworking's tool) 71 h, read while it is in the bags.
--
-- A character counts for a cooldown once the game shows it running or the spell is known
-- (C_SpellBook.IsSpellKnown; recipes may not count as known, so the first use teaches it).
-- C_Spell.GetSpellCooldown is SecretWhenCooldownsRestricted: an unreadable answer keeps what was
-- saved. Times are saved as server time (GetServerTime), so other characters' cooldowns count down
-- while they are logged out. Kept account-wide in module.db.chars, by player GUID.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("GearboxProfCooldowns", L.PROFCD_DESC, {
    enabled = true,
    others = true, -- also other characters' cooldowns
    sound = true,
    chars = {}, -- GUID -> { name (with surname), realm, ready = { key -> server time it is ready } }
})

module.title = L.PROFCD_TITLE
module.category = "professions"
module.options = {
    { key = "others", name = L.PROFCD_OTHERS, description = L.PROFCD_OTHERS_DESC },
    { key = "sound", name = L.PROFCD_SOUND, description = L.PROFCD_SOUND_DESC },
}

local TRACKED = {
    { key = "transmute", line = 171, label = L.PROFCD_TRANSMUTE, -- line: the profession's skill line
      spells = { 17187, 1317279, 17559, 17560, 17561, 17562, 17563, 17564, 17565, 17566, 22430 } },
    { key = "mooncloth", line = 197, label = L.PROFCD_MOONCLOTH, spells = { 18560 } },
    { key = "salt", line = 165, label = L.PROFCD_SALT, item = 15846 },
}
local LONG = 600 -- seconds; anything shorter is the global cooldown or a short one, not these
local LOGIN_WAIT = 5 -- seconds after login before the summary (cooldowns arrive late)

local me -- this character's entry in module.db.chars
local alarm, scanSoon

local function say(text) ns.Say(module, text) end

-- Seconds left on a tracked cooldown: 0 when ready, nil when this character can't use it or the
-- game won't say.
local function secondsLeft(entry)
    if entry.item then
        if (C_Item.GetItemCount(entry.item) or 0) == 0 then return nil end
        local start, duration = C_Item.GetItemCooldown(entry.item)
        if not (Kit.IsNumber(start) and Kit.IsNumber(duration)) then return nil end
        if duration > LONG then return math.max(0, start + duration - GetTime()) end
        return 0
    end
    local known = false
    for _, id in ipairs(entry.spells) do
        local info = C_Spell.GetSpellCooldown(id)
        local start, duration = type(info) == "table" and info.startTime, type(info) == "table" and info.duration
        if Kit.IsNumber(start) and Kit.IsNumber(duration) and duration > LONG then
            return math.max(0, start + duration - GetTime())
        end
        if type(info) == "table" and not Kit.IsNumber(info.startTime) then return nil end -- the game won't say: keep what was saved
        if C_SpellBook.IsSpellKnown(id) == true then known = true end
    end
    return known and 0 or nil
end

-- The cooldowns of the open profession this character can use right now, for the leveling panel: their
-- names. The window's own recipe list says which are learned (the spellbook may not). One still running
-- is not named: the recipe's own page counts it down.
local function readyFor(line)
    local out = {}
    if not module.enabled then return out end
    for _, entry in ipairs(TRACKED) do
        if entry.line == line then
            local left, readable = secondsLeft(entry), true
            for _, id in ipairs(not left and entry.spells or {}) do
                local info, cd = C_TradeSkillUI.GetRecipeInfo(id), C_Spell.GetSpellCooldown(id)
                if type(cd) == "table" and not Kit.IsNumber(cd.startTime) then readable = false end
                if type(info) == "table" and info.learned == true then left = 0 end
            end
            if left == 0 and readable then out[#out + 1] = entry.label end
        end
    end
    return out
end
ns.ProfCooldowns = { Ready = readyFor }

local function displayName(char)
    local realm = GetRealmName() or ""
    if char.realm and char.realm ~= "" and char.realm ~= realm then return char.name .. " - " .. char.realm end
    return char.name or "?"
end

-- The character's name as chat shows it (class color once its class was saved).
local function nameText(char) return Kit.ClassText(displayName(char), char.class) end

-- Lines sorted by what they read as: color codes don't count.
local function sortLines(lines)
    local plain = {}
    for _, line in ipairs(lines) do plain[line] = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    table.sort(lines, function(a, b)
        if plain[a] ~= plain[b] then return plain[a] < plain[b] end
        return a < b
    end)
end

local function labelOf(key)
    for _, entry in ipairs(TRACKED) do
        if entry.key == key then return entry.label end
    end
end

-- Characters to report on: this one, and the others if the option says so.
local function eachChar(fn)
    for guid, char in pairs(module.db.chars) do
        if type(char) == "table" and type(char.ready) == "table" and (char == me or module.db.others) then fn(guid, char) end
    end
end

-- The next time any tracked cooldown comes ready; an alarm set for it.
local function schedule()
    local now, soonest = GetServerTime(), nil
    eachChar(function(_, char)
        for _, at in pairs(char.ready) do
            if Kit.IsNumber(at) and at > now and (not soonest or at < soonest) then soonest = at end
        end
    end)
    if soonest then alarm:Start(soonest - now, function() module:Ring() end) else alarm:Cancel() end
end

-- Says each cooldown that came ready since the last look (`said` marks them).
function module:Ring()
    local now, lines = GetServerTime(), {}
    eachChar(function(_, char)
        char.said = type(char.said) == "table" and char.said or {}
        for key, at in pairs(char.ready) do
            if Kit.IsNumber(at) and at <= now and char.said[key] ~= at then
                char.said[key] = at
                local label = labelOf(key)
                if label then
                    lines[#lines + 1] = L.PROFCD_READY:format(Kit.Gold(label), nameText(char))
                end
            end
        end
    end)
    if #lines > 0 then
        Kit.WhenQuiet(module, function()
            for _, line in ipairs(lines) do say(line) end
            if module.db.sound then PlaySound(SOUNDKIT.READY_CHECK) end
        end)
    end
    schedule()
end

-- Whether this character no longer has a profession. Only when the game names others it does have: at
-- login it can still answer none.
local function dropped(line)
    local info = C_TradeSkillUI.GetProfessionInfoBySkillLineID(line)
    if type(info) == "table" and Kit.IsNumber(info.skillLevel) and info.skillLevel > 0 then return false end
    local others = false
    for _, index in pairs({ GetProfessions() }) do
        local skillLine = select(7, GetProfessionInfo(index))
        if skillLine == line then return false end
        if Kit.IsNumber(skillLine) then others = true end
    end
    return others
end

local SAME = 3 -- seconds: the time left read again gives a moment slightly off, still the same cooldown

local function scan()
    if not me then return end
    local now = GetServerTime()
    for _, entry in ipairs(TRACKED) do
        local left = secondsLeft(entry)
        local saved = me.ready[entry.key]
        if left and left > 0 then
            local at = math.floor(now + left + 0.5)
            if not (Kit.IsNumber(saved) and math.abs(saved - at) <= SAME) then me.ready[entry.key] = at end
        elseif not left and saved and dropped(entry.line) then
            me.ready[entry.key] = nil
        elseif left == 0 and not (Kit.IsNumber(saved) and saved <= now) then
            me.ready[entry.key] = now -- a ready one keeps the time it came ready: said only once
        end
    end
    schedule()
end

-- At login: one line with every cooldown ready now; all of them count as said.
local function summary()
    scan()
    local now, parts = GetServerTime(), {}
    eachChar(function(_, char)
        char.said = type(char.said) == "table" and char.said or {}
        for _, entry in ipairs(TRACKED) do
            local at = char.ready[entry.key]
            if Kit.IsNumber(at) and at <= now then
                char.said[entry.key] = at
                parts[#parts + 1] = L.PROFCD_ITEM:format(Kit.Gold(entry.label), nameText(char))
            end
        end
    end)
    if #parts == 0 then return end
    sortLines(parts)
    Kit.WhenQuiet(module, function() say(L.PROFCD_SUMMARY:format(table.concat(parts, ", "))) end)
end

local function prepare()
    local guid = UnitGUID("player")
    if not Kit.IsText(guid, true) then return end
    local char = module.db.chars[guid]
    if type(char) ~= "table" then char = {} end
    char.name, char.realm = Kit.FullName("player"), GetRealmName()
    char.class = select(2, UnitClass("player"))
    char.ready = type(char.ready) == "table" and char.ready or {}
    module.db.chars[guid] = char
    me = char
end

-- "5 hr 12 min" / "12 min".
local function duration(seconds)
    local minutes = math.max(1, math.ceil(seconds / 60))
    if minutes < 60 then return L.MINUTES:format(minutes) end
    return L.PROFCD_HOURS:format(math.floor(minutes / 60), minutes % 60)
end

-- Every tracked cooldown known, on each character: ready, or how long until it is.
local function list()
    if not module.enabled then
        ns.RefuseOff(module)
        return
    end
    scan()
    local now, lines = GetServerTime(), {}
    eachChar(function(_, char)
        for _, entry in ipairs(TRACKED) do
            local at = char.ready[entry.key]
            if Kit.IsNumber(at) then
                local who = L.PROFCD_ITEM:format(Kit.Gold(entry.label), nameText(char))
                lines[#lines + 1] = at <= now and L.PROFCD_LIST_READY:format(who)
                    or L.PROFCD_LIST_IN:format(who, duration(at - now))
            end
        end
    end)
    sortLines(lines)
    if #lines == 0 then say(L.PROFCD_NONE) end
    for _, line in ipairs(lines) do say(line) end
end

module.actions = {
    { name = L.PROFCD_LIST, button = L.PROFCD_LIST_BUTTON, description = L.PROFCD_LIST_DESC, fn = function() list() end },
}

SLASH_FGBPROFCD1 = "/cooldowns"
SlashCmdList.FGBPROFCD = function() list() end

ns.Test.ProfCooldowns = { Scan = scan, Summary = summary, List = list }

-- Made once, here: Host cancels them whenever the module turns off.
alarm = Kit.Timer(module)
local login = Kit.Timer(module)
scanSoon = Kit.Coalesce(module, 1, scan)

-- Cooldown events come all through a fight, and these cooldowns last hours: one look after it will do.
local afterFight = false
local function onCooldowns()
    if InCombatLockdown() then afterFight = true else scanSoon() end
end
local function onCombatEnd()
    if afterFight then
        afterFight = false
        scanSoon()
    end
end

module.OnEnable = function(self)
    prepare()
    login:Start(LOGIN_WAIT, summary)
    self:On("SPELL_UPDATE_COOLDOWN", onCooldowns)
    self:On("BAG_UPDATE_COOLDOWN", onCooldowns)
    self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", { "player" }, onCooldowns)
    self:On("PLAYER_REGEN_ENABLED", onCombatEnd)
end

module.OnOptionChanged = function(self, key)
    if key == "others" and self.enabled then schedule() end
end

module.OnDisable = function()
    me = nil
end
