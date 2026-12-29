-- Track Quests by Level: untracks quests
-- that are too far above your level, and gray (trivial) ones, and tracks them again once they
-- come into range (a level-up, or a changed setting). Works on the watch list only, through
-- C_QuestLog, so Blizzard's tracker and quest tracker addons (sorting, current zone only, hiding
-- completed quests) keep doing their own jobs on whatever stays tracked.
--
-- Who decides: a quest is only untracked when the game tracked it for you (just accepted), at
-- login or when this turns on, after a level-up, or after a setting here changed. A quest that
-- turns up on the watch list any other way was tracked by hand (or by another addon) and is left
-- alone, saved per character in `kept`, until it leaves the log or comes into range. Quests that
-- turn up within a moment of a zone change count as the game's or an addon's, not yours: a tracker's
-- current-zone-only setting tracks the quests of the zone you arrive in again then. That is
-- decided by comparing the watch list between passes, never by single QUEST_WATCH_LIST_CHANGED
-- events: a tracker that sorts quests untracks and tracks them again to reorder them, all in one
-- call, so the list is the same set by the time a pass looks. Quests ready to turn in and the quest
-- the map follows are never untracked. A quest whose level the client doesn't know yet (at login) is
-- noted in `unsure` with who tracked it, and decided once its level is there.
--
-- Taint: AddQuestWatch and RemoveQuestWatch carry no restriction in Forever's QuestLogDocumentation
-- (only AllowedWhenUntainted secret arguments: our quest IDs are plain numbers). Still, as quest
-- tracker addons do, nothing changes in combat (one pass after PLAYER_REGEN_ENABLED)
-- or while the world map is open (one pass when it hides), so the tracker and the map's quest log
-- never rebuild from our call in those states. Nothing of Blizzard's is written; the map is only
-- hooked (OnHide).
--
-- Settings: high (and highLevels), trivial, chat; per character: paused (untracked by us), kept.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("QuestLevelWatch", L.QUESTLEVEL_DESC, {
    enabled = true,
    high = true,
    highLevels = 5, -- untrack at this many levels above you, or more (5: the game's red quests)
    trivial = true,
    chat = true,
    paused = {}, -- questID -> true: untracked by us, tracked again once in range (per character)
    kept = {}, -- questID -> true: tracked by hand while out of range, left alone (per character)
})

module.title = L.QUESTLEVEL_TITLE
module.category = "character"
module.perCharacter = { paused = true, kept = true }

module.options = {
    { key = "high", name = L.QUESTLEVEL_HIGH, description = L.QUESTLEVEL_HIGH_DESC },
    { key = "highLevels", name = L.QUESTLEVEL_HIGH_LEVELS, description = L.QUESTLEVEL_HIGH_LEVELS_DESC,
      min = 1, max = 10, step = 1, requires = "high" },
    { key = "trivial", name = L.QUESTLEVEL_TRIVIAL, description = L.QUESTLEVEL_TRIVIAL_DESC },
    Kit.Options.Chat(L.QUESTLEVEL_CHAT_DESC),
}

local Q = C_QuestLog
local MAX_WATCHES = Constants.QuestWatchConsts.MAX_QUEST_WATCHES
local DELAY = 0.5 -- seconds: one pass after a burst of quest log events (tracker addons sort after 0.2)
local NAMES = 10 -- the most quest names the Track Again button's tooltip lists
local ZONE_WINDOW = 3 -- seconds after a zone change in which new tracked quests aren't the player's

-- Another tracker's watch management (BetterTracker) does the same job; it can be switched on and
-- off without a reload, so ours checks before each pass instead of idling for good.
local replaced = ns.Replaces(module, {
    addon = "BetterTracker",
    isOn = function() return type(BetterTrackerWatchDB) == "table" and BetterTrackerWatchDB.enabled == true end,
    notice = { L.QUESTLEVEL_BETTERTRACKER, L.QUESTLEVEL_BETTERTRACKER_DESC },
})

-- Session state (not saved).
local last -- the watch list after our last pass (questID -> true), nil until the first one
local sweep = true -- the next pass looks at every tracked quest, not only new ones
local accepted = {} -- questID -> true: accepted since the last pass (the game tracks those itself)
local unsure = {} -- questID -> "hand" or "game" (who tracked it): level not known at the last pass
local levelUp -- PLAYER_LEVEL_UP's level, until UnitLevel catches up with it
local waiting = false -- a pass is due after combat or once the map closes
local zoneAt -- GetTime() of the last zone change
local addedAt = {} -- questID -> GetTime() it was put on the list, since the last pass
local byZone = {} -- questID -> true: put there by a zone change (a tracker addon), not by hand

local function playerLevel()
    local level = UnitLevel("player")
    if type(level) ~= "number" then level = 0 end
    if levelUp and levelUp > level then return levelUp end
    levelUp = nil
    return level
end

-- The quest's level as its colors use it, or nil while the client doesn't know it yet.
local function questLevel(questID)
    local level = Q.GetQuestDifficultyLevel(questID)
    if type(level) == "number" and level > 0 then return level end
end

-- Whether a quest is out of range under the current settings; nil when its level isn't known yet.
local function outOfRange(questID, level)
    local ql = questLevel(questID)
    if not ql then return nil end
    if module.db.high and ql >= level + module.db.highLevels then return true end
    if module.db.trivial and Q.IsQuestTrivial and Q.IsQuestTrivial(questID) then return true end
    return false
end

local function readyToTurnIn(questID)
    return (Q.IsComplete and Q.IsComplete(questID)) or (Q.ReadyForTurnIn and Q.ReadyForTurnIn(questID)) or false
end

local function followed()
    return C_SuperTrack.GetSuperTrackedQuestID() or nil
end

local function watchList()
    local list, set = {}, {}
    for i = 1, Q.GetNumQuestWatches() do
        local questID = Q.GetQuestIDForQuestWatchIndex(i)
        if questID then
            list[#list + 1] = questID
            set[questID] = true
        end
    end
    return list, set
end

local function blocked()
    return InCombatLockdown() or WorldMapFrame:IsShown()
end

local function pass()
    if replaced.On() then return end
    if blocked() then
        waiting = true
        return
    end
    waiting = false
    local level = playerLevel()
    if level <= 0 or (Q.GetNumQuestLogEntries()) == 0 then return end -- the log isn't ready yet
    local paused, kept = module.db.paused, module.db.kept
    local list, watched = watchList()

    -- Forget quests that left the log, and kept ones now in range (normal quests again).
    for questID in pairs(paused) do
        if not Q.IsOnQuest(questID) then paused[questID] = nil end
    end
    for questID in pairs(kept) do
        if not Q.IsOnQuest(questID) or outOfRange(questID, level) == false then kept[questID] = nil end
    end

    -- Who put each tracked quest there. New on the list and not just accepted: by hand.
    local candidates = {}
    local zoneNow = zoneAt ~= nil and GetTime() - zoneAt <= ZONE_WINDOW
    for _, questID in ipairs(list) do
        local isNew = last ~= nil and not last[questID]
        local byHand = isNew and not accepted[questID] and not zoneNow and not byZone[questID]
        if byHand or (unsure[questID] == "hand" and not isNew) then
            paused[questID] = nil
            local out = outOfRange(questID, level)
            if out then kept[questID] = true end
            unsure[questID] = out == nil and "hand" or nil
        elseif not kept[questID] and (sweep or isNew or accepted[questID] or unsure[questID]) then
            candidates[#candidates + 1] = questID
        end
    end

    local super = followed()
    local untracked, tracked = 0, 0
    for _, questID in ipairs(candidates) do
        local out = outOfRange(questID, level)
        if out == nil then
            unsure[questID] = "game"
        else
            unsure[questID], accepted[questID] = nil, nil
            if out and questID ~= super and not readyToTurnIn(questID) and Q.RemoveQuestWatch(questID) then
                paused[questID] = true
                untracked = untracked + 1
            end
        end
    end
    -- Accepted but not tracked by the game (its auto-track is off): a later track is the player's.
    for questID in pairs(accepted) do
        if not watched[questID] then accepted[questID] = nil end
    end
    for questID in pairs(unsure) do
        if not watched[questID] then unsure[questID] = nil end
    end

    -- Paused quests back in range go back on the list, lowest quest ID first, while there's room.
    local back = {}
    for questID in pairs(paused) do
        if outOfRange(questID, level) == false then back[#back + 1] = questID end
    end
    table.sort(back)
    for _, questID in ipairs(back) do
        if Q.GetNumQuestWatches() >= MAX_WATCHES then
            break
        elseif Q.AddQuestWatch(questID) then
            paused[questID] = nil
            tracked = tracked + 1
        end
    end

    sweep = false
    wipe(addedAt)
    wipe(byZone)
    local _, now = watchList()
    last = now
    if untracked == 0 and tracked == 0 then return end
    Kit.WhenQuiet(module, function()
        if untracked > 0 then module:Print(L.QUESTLEVEL_UNTRACKED:format(untracked)) end
        if tracked > 0 then module:Print(L.QUESTLEVEL_TRACKED:format(tracked)) end
    end)
end

local queue, cancel = Kit.Coalesce(module, DELAY, pass)

local function requestSweep()
    sweep = true
    queue()
end

-- Tracks every quest we untracked again; used when turning off and by the button.
local function restoreAll(keep)
    Kit.AfterCombat(function()
        local paused, count = module.db.paused, 0
        local ids = {}
        for questID in pairs(paused) do ids[#ids + 1] = questID end
        table.sort(ids)
        for _, questID in ipairs(ids) do
            if Q.IsOnQuest(questID) and Q.GetNumQuestWatches() < MAX_WATCHES and Q.AddQuestWatch(questID) then
                count = count + 1
                if keep then module.db.kept[questID] = true end
            end
            paused[questID] = nil
        end
        if keep then
            if last then
                local _, now = watchList()
                last = now
            end
            ns.Say(module, L.QUESTLEVEL_RESTORED:format(count))
        end
    end)
end

-- The button's tooltip: what it does, then how many quests are untracked now, and which.
local function restoreTooltip()
    local count, names = 0, {}
    for questID in pairs(module.db.paused) do
        if Q.IsOnQuest(questID) then
            count = count + 1
            names[#names + 1] = Q.GetTitleForQuestID(questID) -- nil while the client doesn't know it
        end
    end
    if count == 0 then return L.QUESTLEVEL_RESTORE_DESC .. "\n\n" .. L.QUESTLEVEL_RESTORE_NONE end
    table.sort(names)
    local lines = { L.QUESTLEVEL_RESTORE_COUNT:format(count) }
    for i = 1, math.min(#names, NAMES) do lines[#lines + 1] = names[i] end
    local more = count - (#lines - 1)
    if more > 0 and more < count then lines[#lines + 1] = L.QUESTLEVEL_RESTORE_MORE:format(more) end
    return L.QUESTLEVEL_RESTORE_DESC .. "\n\n" .. table.concat(lines, "\n")
end

module.actions = {
    { name = L.QUESTLEVEL_RESTORE, button = L.QUESTLEVEL_RESTORE_BUTTON, description = restoreTooltip,
      fn = function() restoreAll(true) end },
}

module.OnEnable = function(self)
    if not replaced.Enable() then return end
    last, sweep, waiting, levelUp, zoneAt = nil, true, false, nil, nil
    accepted, unsure = {}, {}
    wipe(addedAt)
    wipe(byZone)
    self:On("QUEST_ACCEPTED", function(_, questID)
        if type(questID) == "number" then accepted[questID] = true end
        queue()
    end)
    -- Whose doing it was is noted now: in a fight or with the map open the pass comes much later.
    self:On("QUEST_WATCH_LIST_CHANGED", function(_, questID, added)
        if added and questID then
            addedAt[questID] = GetTime()
            byZone[questID] = zoneAt ~= nil and GetTime() - zoneAt <= ZONE_WINDOW or nil
        end
        queue()
    end)
    self:On("QUEST_LOG_UPDATE", queue)
    self:On("QUEST_REMOVED", queue)
    self:On("QUEST_DATA_LOAD_RESULT", function()
        if next(unsure) then queue() end
    end)
    local function zoneChanged()
        zoneAt = GetTime()
        -- A tracker addon may have heard of the change before us.
        for questID, at in pairs(addedAt) do
            if zoneAt - at < 0.1 then byZone[questID] = true end
        end
    end
    local function onZone()
        zoneChanged()
        queue()
    end
    self:On("ZONE_CHANGED_NEW_AREA", onZone)
    self:On("PLAYER_ENTERING_WORLD", function()
        zoneChanged()
        requestSweep()
    end)
    self:On("PLAYER_LEVEL_UP", function(_, level)
        if type(level) == "number" then levelUp = level end
        requestSweep()
    end)
    self:On("PLAYER_REGEN_ENABLED", function()
        if waiting then queue() end
    end)
    self:HookScript(WorldMapFrame, "OnHide", function()
        if module.enabled and waiting then queue() end
    end)
    queue()
end

module.OnOptionChanged = function()
    requestSweep()
end

module.OnDisable = function()
    cancel()
    replaced.Stop()
    last, waiting = nil, false
    restoreAll(false)
end
