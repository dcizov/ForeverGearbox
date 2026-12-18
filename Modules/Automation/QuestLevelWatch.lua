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
-- the map follows are never untracked.
--
-- Taint: AddQuestWatch and RemoveQuestWatch carry no restriction in Forever's QuestLogDocumentation
-- (only AllowedWhenUntainted secret arguments: our quest IDs are plain numbers). Still, as quest
-- tracker addons do, nothing changes in combat (one pass after PLAYER_REGEN_ENABLED)
-- or while the world map is open (one pass when it hides), so the tracker and the map's quest log
-- never rebuild from our call in those states. Nothing of Blizzard's is written; the map is only
-- hooked (OnHide).
--
-- With Gearbox's own Quest Tracker (Modules/Interface/QuestTracker.lua) the two hand quests to each
-- other through ns.QuestWatch instead of undoing each other's work: a quest it tracks again counts
-- as its, not the player's; one we would track again in a zone Current Zone Only hides goes to its
-- list (ZoneTakes); one it would track again while out of range comes to ours (LevelTakes).
-- Settings: high (and highLevels), trivial, chat; per character: paused (untracked by us), kept.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

-- Shared by the two quest watch modules (this file loads first):
--   added[questID]       GetTime() when a Gearbox module tracked the quest (Track)
--   Track(questID)       AddQuestWatch, noting it as ours; returns whether it went on the list
--   LevelTakes(questID)  set below: takes an out-of-range quest into our paused list instead
--   ZoneTakes(questID)   set by QuestTracker.lua: takes a quest Current Zone Only hides here
local QW = { added = {} }
ns.QuestWatch = QW
function QW.Track(questID)
    if C_QuestLog.AddQuestWatch(questID) then
        QW.added[questID] = GetTime()
        return true
    end
    return false
end

local module = ns.Register("QuestLevelWatch", L.QUESTLEVEL_DESC, {
    enabled = true,
    high = true,
    highLevels = 5, -- untrack at this many levels above you, or more (5: the game's red quests)
    trivial = true,
    chat = true,
    paused = {}, -- questID -> true: untracked by us, tracked again once in range (per character)
    kept = {}, -- questID -> true: tracked by hand while out of range, left alone (per character)
})
if not module then return end

module.title = L.QUESTLEVEL_TITLE
module.category = "quests"
module.perCharacter = { paused = true, kept = true }

module.options = {
    { key = "high", name = L.QUESTLEVEL_HIGH, description = L.QUESTLEVEL_HIGH_DESC },
    { key = "highLevels", name = L.QUESTLEVEL_HIGH_LEVELS, description = L.QUESTLEVEL_HIGH_LEVELS_DESC,
      min = 1, max = 10, step = 1, requires = "high" },
    { key = "trivial", name = L.QUESTLEVEL_TRIVIAL, description = L.QUESTLEVEL_TRIVIAL_DESC },
    Kit.Options.Chat(L.QUESTLEVEL_CHAT_DESC),
}

local Q = C_QuestLog
local MAX_WATCHES = Constants and Constants.QuestWatchConsts and Constants.QuestWatchConsts.MAX_QUEST_WATCHES or 25
local DELAY = 0.5 -- seconds: one pass after a burst of quest log events (tracker addons sort after 0.2)
local ZONE_WINDOW = 3 -- seconds after a zone change in which new tracked quests aren't the player's

function module:IsAvailable()
    return Q ~= nil and Q.AddQuestWatch ~= nil and Q.RemoveQuestWatch ~= nil
        and Q.GetQuestDifficultyLevel ~= nil and Q.GetNumQuestWatches ~= nil
end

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
local levelUp -- PLAYER_LEVEL_UP's level, until UnitLevel catches up with it
local waiting = false -- a pass is due after combat or once the map closes
local zoneAt -- GetTime() of the last zone change
local lastPassAt = 0 -- GetTime() of the last pass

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
    return C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID() or nil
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
    if InCombatLockdown() then return true end
    return WorldMapFrame ~= nil and WorldMapFrame:IsShown() and true or false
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
    local byZone = zoneAt ~= nil and GetTime() - zoneAt <= ZONE_WINDOW
    for _, questID in ipairs(list) do
        local isNew = last ~= nil and not last[questID]
        local ours = (QW.added[questID] or -1) >= lastPassAt
        if isNew and not accepted[questID] and not byZone and not ours then
            paused[questID] = nil
            if outOfRange(questID, level) then kept[questID] = true end
        elseif not kept[questID] and (sweep or isNew or accepted[questID]) then
            candidates[#candidates + 1] = questID
        end
    end

    local super = followed()
    local untracked, tracked = 0, 0
    for _, questID in ipairs(candidates) do
        local out = outOfRange(questID, level)
        if out == nil then
            -- Level not known yet: look again at the next quest log update.
        else
            accepted[questID] = nil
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

    -- Paused quests back in range go back on the list, lowest quest ID first, while there's room.
    local back = {}
    for questID in pairs(paused) do
        if outOfRange(questID, level) == false then back[#back + 1] = questID end
    end
    table.sort(back)
    for _, questID in ipairs(back) do
        if QW.ZoneTakes and QW.ZoneTakes(questID) then
            paused[questID] = nil -- Current Zone Only tracks it again in its zone
        elseif Q.GetNumQuestWatches() >= MAX_WATCHES then
            break
        elseif Q.AddQuestWatch(questID) then
            paused[questID] = nil
            tracked = tracked + 1
        end
    end

    sweep = false
    local _, now = watchList()
    last = now
    lastPassAt = GetTime()
    for questID, at in pairs(QW.added) do
        if at < lastPassAt then QW.added[questID] = nil end
    end
    if untracked > 0 then module:Print(L.QUESTLEVEL_UNTRACKED:format(untracked)) end
    if tracked > 0 then module:Print(L.QUESTLEVEL_TRACKED:format(tracked)) end
end

local queue, cancel = Kit.Coalesce(pass, DELAY, module)

-- Gearbox's Quest Tracker is about to track a quest again: an out-of-range one stays ours instead.
function QW.LevelTakes(questID)
    if not module.enabled or replaced.On() or module.db.kept[questID] then return false end
    if outOfRange(questID, playerLevel()) and not readyToTurnIn(questID) then
        module.db.paused[questID] = true
        return true
    end
    return false
end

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

module.actions = {
    { name = L.QUESTLEVEL_RESTORE, button = L.QUESTLEVEL_RESTORE_BUTTON, description = L.QUESTLEVEL_RESTORE_DESC,
      fn = function() restoreAll(true) end },
}

module.OnEnable = function(self)
    replaced.Enable()
    last, sweep, waiting, levelUp, zoneAt = nil, true, false, nil, nil
    accepted = {}
    self:On("QUEST_ACCEPTED", function(_, questID)
        if type(questID) == "number" then accepted[questID] = true end
        queue()
    end)
    self:On("QUEST_WATCH_LIST_CHANGED", queue)
    self:On("QUEST_LOG_UPDATE", queue)
    self:On("QUEST_REMOVED", queue)
    local function onZone()
        zoneAt = GetTime()
        queue()
    end
    self:On("ZONE_CHANGED_NEW_AREA", onZone)
    self:On("PLAYER_ENTERING_WORLD", function()
        zoneAt = GetTime()
        requestSweep()
    end)
    self:On("PLAYER_LEVEL_UP", function(_, level)
        if type(level) == "number" then levelUp = level end
        requestSweep()
    end)
    self:On("PLAYER_REGEN_ENABLED", function()
        if waiting then queue() end
    end)
    if WorldMapFrame then
        self:HookScript(WorldMapFrame, "OnHide", function()
            if module.enabled and waiting then queue() end
        end)
    end
    queue()
end

module.OnOptionChanged = function(self)
    requestSweep()
end

module.OnDisable = function(self)
    cancel()
    replaced.Stop()
    last, waiting = nil, false
    restoreAll(false)
end
