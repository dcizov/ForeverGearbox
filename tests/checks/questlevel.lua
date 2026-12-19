-- Track Quests by Level: untracks quests far above you and gray ones, tracks them again in range,
-- leaves hand-tracked quests alone, survives a sort that untracks and tracks again, waits in combat
-- and while the map is open, and gives everything back when turned off.

ql = GB.modules.QuestLevelWatch
check(ql and ql.category == "character" and ql.enabled and option(ql, "highLevels") and option(ql, "trivial"),
  "quest level: registered, on, options")
check(ql.perCharacter.paused and ql.perCharacter.kept, "quest level: paused and kept per character")

local savedLevel, mapShown = UnitLevel, WorldMapFrame._shown
WorldMapFrame._shown = false -- an earlier check left the map open
local LEVEL = 20
UnitLevel = function(u) if u == "player" then return LEVEL end return savedLevel(u) end
local function watched(id) for _, w in ipairs(WATCHES) do if w == id then return true end end return false end
local function settle() runTimers() end

-- 1 in range, 2 red (+5), 3 gray, 4 red but ready to turn in, 5 red but followed on the map.
QUESTS = { [1] = { level = 20 }, [2] = { level = 25 }, [3] = { level = 12, trivial = true },
  [4] = { level = 26, complete = true }, [5] = { level = 27 } }
WATCHES = { 1, 2, 3, 4, 5 }
SUPERTRACK = 5
disable(ql); enable(ql); settle()
check(watched(1) and not watched(2) and not watched(3), "quest level: red and gray quests untracked, in-range kept")
check(watched(4) and watched(5), "quest level: a quest ready to turn in and the followed one stay")
check(ql.db.paused[2] and ql.db.paused[3] and not ql.db.paused[1], "quest level: untracked quests remembered")

-- A sort that untracks and tracks again in one go (a tracker addon's sorting) changes nothing.
C_QuestLog.RemoveQuestWatch(1); C_QuestLog.RemoveQuestWatch(4)
C_QuestLog.AddQuestWatch(4); C_QuestLog.AddQuestWatch(1)
fire("QUEST_WATCH_LIST_CHANGED", 1, true); settle()
check(watched(1) and watched(4) and not watched(2) and not next(ql.db.kept), "quest level: a reorder isn't taken as hand-tracking")

-- Tracked by hand while out of range: left alone, even on a later sweep.
C_QuestLog.AddQuestWatch(2); fire("QUEST_WATCH_LIST_CHANGED", 2, true); settle()
check(watched(2) and ql.db.kept[2] and not ql.db.paused[2], "quest level: a hand-tracked red quest stays")
fire("PLAYER_ENTERING_WORLD"); settle(); now = now + 10 -- past the zone-change moment
check(watched(2), "quest level: and stays after a sweep")

-- Accepting a red quest the game tracks itself: untracked.
QUESTS[6] = { level = 30 }; C_QuestLog.AddQuestWatch(6)
fire("QUEST_ACCEPTED", 6); fire("QUEST_WATCH_LIST_CHANGED", 6, true); settle()
check(not watched(6) and ql.db.paused[6], "quest level: a newly accepted red quest is untracked")
-- Accepted untracked (auto-track off), then tracked by hand: the player's.
QUESTS[7] = { level = 30 }; fire("QUEST_ACCEPTED", 7); settle()
C_QuestLog.AddQuestWatch(7); fire("QUEST_WATCH_LIST_CHANGED", 7, true); settle()
check(watched(7) and ql.db.kept[7], "quest level: tracked by hand after accepting stays")

-- Brought back right after a zone change (a tracker's current-zone-only setting): not the player's.
QUESTS[8] = { level = 29 }
fire("ZONE_CHANGED_NEW_AREA"); C_QuestLog.AddQuestWatch(8); fire("QUEST_WATCH_LIST_CHANGED", 8, true); settle()
check(not watched(8) and ql.db.paused[8] and not ql.db.kept[8], "quest level: put back on a zone change is untracked")
now = now + 10

-- Level up: red quests come back once in range (6 at 30 needs 26+; 8 at 29 needs 25+).
LEVEL = 24; fire("PLAYER_LEVEL_UP", 25); settle()
check(watched(8) and not ql.db.paused[8] and not watched(6), "quest level: back in range after a level-up, others wait")
check(not ql.db.kept[2], "quest level: a kept quest in range is a normal quest again")
check(not watched(3), "quest level: gray stays untracked")

-- Combat and the open map hold every change until they end.
LEVEL = 26
COMBAT = true; fire("PLAYER_LEVEL_UP", 26); settle()
check(not watched(6), "quest level: nothing in combat")
COMBAT = false; fire("PLAYER_REGEN_ENABLED"); settle()
check(watched(6), "quest level: after combat")
QUESTS[9] = { level = 40 }; C_QuestLog.AddQuestWatch(9)
WorldMapFrame:Show(); fire("QUEST_ACCEPTED", 9); settle()
check(watched(9), "quest level: nothing while the map is open")
WorldMapFrame:Hide(); WorldMapFrame._scripts.OnHide(WorldMapFrame); settle()
check(not watched(9), "quest level: once the map closes")

-- Settings: gray off brings gray quests back; a lower threshold untracks more.
ns.SetOption(ql, "trivial", false); settle()
check(watched(3), "quest level: gray off tracks gray quests again")
ns.SetOption(ql, "trivial", true); settle()
check(not watched(3), "quest level: and on untracks them")

-- Chat says what happened.
local before = #log
QUESTS[10] = { level = 50 }; C_QuestLog.AddQuestWatch(10); fire("QUEST_ACCEPTED", 10); settle()
local said = false
for i = before + 1, #log do if log[i]:find("Untracked 1 ", 1, true) and true then said = true end end
check(said, "quest level: chat line")

-- BetterTracker's own watch management on: ours waits.
LOADED.BetterTracker = true; BetterTrackerWatchDB = { enabled = true }
QUESTS[11] = { level = 50 }; C_QuestLog.AddQuestWatch(11); fire("QUEST_ACCEPTED", 11); settle()
check(watched(11), "quest level: waits while BetterTracker manages watches")
LOADED.BetterTracker = nil; BetterTrackerWatchDB = nil
C_QuestLog.RemoveQuestWatch(11)

-- The button tracks everything back and keeps it.
ql.actions[1].fn(); settle()
check(watched(3) and watched(9) and ql.db.kept[3] and next(ql.db.paused) == nil, "quest level: Track Again restores and keeps")

-- Turning off gives back what it untracked.
ns.SetOption(ql, "trivial", true); C_QuestLog.RemoveQuestWatch(3); ql.db.kept[3] = nil; ql.db.paused[3] = true
disable(ql)
check(watched(3) and next(ql.db.paused) == nil, "quest level: off tracks paused quests again")

UnitLevel, WorldMapFrame._shown = savedLevel, mapShown
QUESTS, WATCHES, SUPERTRACK = {}, {}, nil
