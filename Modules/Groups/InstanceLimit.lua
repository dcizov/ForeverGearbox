-- Instance Limit: tracks dungeon entries against Forever's instance cap (default 5 entries per
-- dungeon per hour), reports the count in chat on each new entry, warns at the last one, and
-- says when the next entry frees up when the game refuses entry. /instances lists the entries.
--
-- The cap is per dungeon. Whether it counts per account or per character, and exactly when the
-- hour starts, are not documented, so cap, window and scope are advanced settings (account-wide
-- and "from entering" by default). Entries are always stored account-wide, each tagged with its
-- character, so switching scope needs no migration. The scope is also learned: refused while no
-- dungeon is full for this character alone but one is for the account -> account; let into a
-- dungeon the account has already filled -> character (learnScope).
--
-- An entry is one instance copy. Re-entering the copy you left (ghost run, vendor trip) is not
-- a new entry, so the latest entry of the same dungeon within the window, with no reset seen
-- since, is assumed to be the same copy. Creature GUIDs identify the copy
-- ("Creature-0-server-map-copy-npc-spawn": the 5th field differs between copies), so the first
-- mob seen confirms or corrects that guess: an unknown copy number creates a new entry, and a
-- copy already recorded folds this visit into it. Resets are read from the INSTANCE_RESET_SUCCESS
-- system message; a reset done by another group leader isn't announced to us, but the next
-- copy's mob GUIDs reveal it.
--
-- Events: PLAYER_ENTERING_WORLD, ZONE_CHANGED_NEW_AREA, NAME_PLATE_UNIT_ADDED,
-- PLAYER_TARGET_CHANGED, UPDATE_MOUSEOVER_UNIT (copy detection), CHAT_MSG_SYSTEM and
-- UI_ERROR_MESSAGE (resets, TRANSFER_ABORT_TOO_MANY_INSTANCES).
-- Settings: cap, window (minutes), scope ("account"/"character"), chat.
-- Saved: ForeverGearboxDB.instances = list of { t, id, name, copy, char, reset }.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasInstanceLimit", L.INSTLIMIT_DESC, {
    enabled = true,
    cap = 5,
    window = 60,       -- minutes an entry counts for
    scope = "account", -- "account" or "character": whose entries count together
    chat = true,
})

module.title = L.INSTLIMIT_TITLE
module.category = "groups"

module.options = {
    { key = "cap", advanced = true, name = L.INSTLIMIT_CAP, description = L.INSTLIMIT_CAP_DESC, min = 1, max = 30, step = 1 },
    { key = "window", advanced = true, name = L.INSTLIMIT_WINDOW, description = L.INSTLIMIT_WINDOW_DESC, min = 30, max = 1440, step = 30, format = L.MINUTES },
    { key = "scope", advanced = true, name = L.INSTLIMIT_SCOPE, description = L.INSTLIMIT_SCOPE_DESC,
      choices = { { "account", L.INSTLIMIT_SCOPE_ACCOUNT }, { "character", L.INSTLIMIT_SCOPE_CHARACTER } } },
    Kit.Options.Chat(L.INSTLIMIT_CHAT_DESC),
}

function module:IsAvailable()
    return GetInstanceInfo ~= nil and IsInInstance ~= nil
end

local current   -- the entry for the dungeon the player is in, or nil outside one
local created   -- whether `current` was created on this visit (and may be folded into another)
local me        -- the character's first name and surname, set in OnEnable, stored on each entry as `char`

-- Server time, so stored timestamps survive relogs and match the server's own hour.
local function now() return GetServerTime and GetServerTime() or time() end

local function list()
    local db = ns.DB()
    if type(db.instances) ~= "table" then db.instances = {} end
    return db.instances
end

-- Drops entries older than the window and returns the (shared, mutable) saved list.
local function prune()
    local entries, cutoff = list(), now() - module.db.window * 60
    for i = #entries, 1, -1 do
        if entries[i].t < cutoff then table.remove(entries, i) end
    end
    return entries
end

-- Whether an entry counts toward the cap under the current scope setting.
local function counts(entry)
    return module.db.scope == "account" or entry.char == me
end

-- Counted entries of a dungeon within the window, oldest first.
local function entriesOf(id)
    local found = {}
    for _, e in ipairs(prune()) do
        if e.id == id and counts(e) then found[#found + 1] = e end
    end
    table.sort(found, function(a, b) return a.t < b.t end)
    return found
end

local function clock(t)
    return date("%H:%M", t)
end

-- Clock time at which the oldest of `found` leaves the window.
local function nextFree(found)
    return found[1] and clock(found[1].t + module.db.window * 60) or nil
end

local function sayNow(entry)
    local found = entriesOf(entry.id)
    local count, cap = #found, module.db.cap
    if count >= cap then
        module:Print(L.INSTLIMIT_LAST:format(Kit.Gold(entry.name), count, cap, nextFree(found)))
    elseif count == cap - 1 then
        module:Print(L.INSTLIMIT_ONE_LEFT:format(Kit.Gold(entry.name), count, cap))
    else
        module:Print(L.INSTLIMIT_ENTRY:format(Kit.Gold(entry.name), count, cap))
    end
end

local function say(entry)
    Kit.WhenQuiet(module, function() sayNow(entry) end)
end

-- Sets the scope the game's answer proves, and says so once.
local function learnScope(scope)
    if module.db.scope == scope then return end
    ns.SetOption(module, "scope", scope)
    Kit.Log(module, "learned", { scope = scope }) -- Troubleshooting Log
    Kit.WhenQuiet(module, function()
        ns.Say(module, scope == "account" and L.INSTLIMIT_LEARNED_ACCOUNT or L.INSTLIMIT_LEARNED_CHARACTER)
    end)
end

-- Entries of a dungeon within the window: the account's and this character's.
local function countBoth(id)
    local all, mine = 0, 0
    for _, e in ipairs(prune()) do
        if e.id == id then
            all = all + 1
            if e.char == me then mine = mine + 1 end
        end
    end
    return all, mine
end

local function newEntry(id, name, copy)
    local all, mine = countBoth(id)
    if all >= module.db.cap and mine < module.db.cap then learnScope("character") end -- let in anyway
    local entry = { t = now(), id = id, name = name, copy = copy, char = me }
    local entries = list()
    entries[#entries + 1] = entry
    return entry
end

local function remove(entry)
    local entries = list()
    for i = #entries, 1, -1 do
        if entries[i] == entry then table.remove(entries, i) end
    end
end

-- Runs on every zone change: opens or resumes an entry inside a 5-player dungeon ("party"),
-- clears the current entry anywhere else.
local function onZone()
    local inside, kind = IsInInstance()
    if not (inside and kind == "party") then
        current, created = nil, false
        return
    end
    local name, _, _, _, _, _, _, id = GetInstanceInfo()
    if not Kit.IsNumber(id) then return end
    if current and current.id == id then return end -- a loading screen inside the same dungeon
    local found = entriesOf(id)
    local last = found[#found]
    if last and not last.reset then
        current, created = last, false -- back into the copy you left
        return
    end
    current, created = newEntry(id, Kit.IsText(name) and name or "?"), true
    say(current)
end

-- A mob's instance copy number: the 5th field of a Creature or Vehicle GUID.
local function copyOf(unit)
    local guid = UnitGUID(unit)
    if not Kit.IsText(guid) then return nil end
    local kind, _, _, _, copy = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return Kit.IsText(copy, true) and copy or nil
end

-- Confirms or corrects which copy the current entry refers to, from the first mob seen.
local function onUnit(unit)
    if not current then return end
    local copy = copyOf(unit)
    if not copy or current.copy == copy then return end
    if not current.copy then
        -- First mob of this visit: is it a copy already counted?
        for _, e in ipairs(entriesOf(current.id)) do
            if e ~= current and e.copy == copy then
                if created then remove(current) end
                current, created = e, false
                return
            end
        end
        current.copy = copy
        return
    end
    -- A different copy from the one recorded: the dungeon was reset without our seeing it, so this
    -- is either a known entry or a new one.
    for _, e in ipairs(entriesOf(current.id)) do
        if e.copy == copy then
            current, created = e, false
            return
        end
    end
    current, created = newEntry(current.id, current.name, copy), true
    say(current)
end

-- Turns a GlobalStrings format such as "%s has been reset." into an anchored Lua pattern that
-- captures the %s, escaping Lua magic characters first.
local function pattern(text)
    if not Kit.IsText(text, true) then return nil end
    local escaped = text:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    return "^" .. escaped:gsub("%%s", "(.+)") .. "$"
end

-- Counted entries grouped by dungeon: byId[id] = entries, plus the ids in first-seen order.
local function summary()
    local byId, order = {}, {}
    for _, e in ipairs(prune()) do
        if counts(e) then
            if not byId[e.id] then byId[e.id] = {}; order[#order + 1] = e.id end
            local group = byId[e.id]
            group[#group + 1] = e
        end
    end
    return byId, order
end

-- The game refused entry: report when the soonest capped dungeon frees an entry.
local function onTooMany()
    -- Full for the account somewhere but nowhere for this character alone: the account counts.
    local accountFull, mineFull = false, false
    local seen = {}
    for _, e in ipairs(prune()) do
        if not seen[e.id] then
            seen[e.id] = true
            local all, mine = countBoth(e.id)
            if all >= module.db.cap then accountFull = true end
            if mine >= module.db.cap then mineFull = true end
        end
    end
    if accountFull and not mineFull then learnScope("account") end
    local byId, order = summary()
    local soonest
    for _, id in ipairs(order) do
        local found = byId[id]
        table.sort(found, function(a, b) return a.t < b.t end)
        if #found >= module.db.cap then
            local free = found[1].t + module.db.window * 60
            if not soonest or free < soonest then soonest = free end
        end
    end
    if soonest then
        ns.Say(module, L.INSTLIMIT_TOO_MANY:format(clock(soonest)))
    end
end

-- CHAT_MSG_SYSTEM (text, ...): watches for reset announcements and the "too many instances" text.
local function onSystem(_, text)
    if not Kit.IsText(text, true) then return end
    local reset = pattern(INSTANCE_RESET_SUCCESS)
    local name = reset and text:match(reset)
    if name then
        for _, e in ipairs(prune()) do
            if e.name == name then e.reset = true end
        end
        return
    end
    if Kit.IsText(TRANSFER_ABORT_TOO_MANY_INSTANCES) and text == TRANSFER_ABORT_TOO_MANY_INSTANCES then onTooMany() end
end

-- UI_ERROR_MESSAGE (errorType, message): the refusal may arrive here instead of in system chat.
local function onError(_, _, text)
    if Kit.IsText(text) and Kit.IsText(TRANSFER_ABORT_TOO_MANY_INSTANCES) and text == TRANSFER_ABORT_TOO_MANY_INSTANCES then
        onTooMany()
    end
end

-- /instances: each dungeon entered within the window, its count, and when the next entry frees up.
local function report()
    if not module.enabled then
        ns.RefuseOff(module)
        return
    end
    local byId, order = summary()
    if #order == 0 then
        ns.Say(module, L.INSTLIMIT_NONE)
        return
    end
    for _, id in ipairs(order) do
        local found = byId[id]
        table.sort(found, function(a, b) return a.t < b.t end)
        ns.Say(module, L.INSTLIMIT_LINE:format(Kit.Gold(found[1].name), #found, module.db.cap, nextFree(found)))
    end
end

module.actions = {
    { name = L.INSTLIMIT_LIST, button = L.INSTLIMIT_LIST_BUTTON, description = L.INSTLIMIT_LIST_DESC, fn = function() report() end },
}

SLASH_FGBINSTANCES1 = "/instances"
SlashCmdList.FGBINSTANCES = report

module.OnEnable = function(self)
    me = Kit.FullName("player") or "?"
    -- Entries saved as "First-", before the surname counted: this character's, for the hour they last.
    local old = (UnitName("player") or "?") .. "-"
    for _, entry in ipairs(list()) do
        if entry.char == old then entry.char = me end
    end
    self:On("PLAYER_ENTERING_WORLD", onZone)
    self:On("ZONE_CHANGED_NEW_AREA", onZone)
    -- Any unit that may be a dungeon mob: nameplates, target, mouseover.
    self:On("NAME_PLATE_UNIT_ADDED", function(_, unit) onUnit(unit) end)
    self:On("PLAYER_TARGET_CHANGED", function() onUnit("target") end)
    self:On("UPDATE_MOUSEOVER_UNIT", function() onUnit("mouseover") end)
    self:On("CHAT_MSG_SYSTEM", onSystem)
    self:On("UI_ERROR_MESSAGE", onError)
    onZone()
end

module.OnDisable = function()
    current, created = nil, false
end
