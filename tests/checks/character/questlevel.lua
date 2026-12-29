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

-- A zone change in a fight: the pass comes long after, and still knows it wasn't the player.
ql.db.paused[8] = nil
COMBAT = true; fire("ZONE_CHANGED_NEW_AREA"); C_QuestLog.AddQuestWatch(8); fire("QUEST_WATCH_LIST_CHANGED", 8, true); settle()
now = now + 20; COMBAT = false; fire("PLAYER_REGEN_ENABLED"); gameEvent("PLAYER_REGEN_ENABLED"); settle()
check(not watched(8) and not ql.db.kept[8], "quest level: put back on a zone change in combat is untracked after it")
C_QuestLog.AddQuestWatch(8); fire("QUEST_WATCH_LIST_CHANGED", 8, true); fire("ZONE_CHANGED_NEW_AREA"); settle()
check(not watched(8) and not ql.db.kept[8], "quest level: also when the tracker heard of the zone first")
now = now + 10
COMBAT = true; C_QuestLog.AddQuestWatch(8); fire("QUEST_WATCH_LIST_CHANGED", 8, true); fire("ZONE_CHANGED_NEW_AREA"); settle()
now = now + 20; COMBAT = false; fire("PLAYER_REGEN_ENABLED"); gameEvent("PLAYER_REGEN_ENABLED"); settle()
check(not watched(8) and not ql.db.kept[8], "quest level: and when both came in a fight")
now = now + 10
COMBAT = true; C_QuestLog.AddQuestWatch(8); fire("QUEST_WATCH_LIST_CHANGED", 8, true); now = now + 5; fire("ZONE_CHANGED_NEW_AREA"); settle()
now = now + 20; COMBAT = false; fire("PLAYER_REGEN_ENABLED"); gameEvent("PLAYER_REGEN_ENABLED"); settle()
check(watched(8) and ql.db.kept[8], "quest level: tracked by hand in a fight, before a zone change, stays")
C_QuestLog.RemoveQuestWatch(8); ql.db.kept[8] = nil; ql.db.paused[8] = true
fire("QUEST_WATCH_LIST_CHANGED", 8, false); settle()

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

-- A level the client doesn't know at login: decided once it is there, by who tracked the quest.
LEVEL = 20
QUESTS = { [1] = { level = 20 }, [2] = { level = 0 }, [3] = { level = 0 } }; WATCHES = { 1, 2, 3 }; SUPERTRACK = nil
enable(ql); settle(); now = now + 10
check(watched(2) and watched(3), "quest level: an unknown level leaves the quest tracked")
QUESTS[2].level, QUESTS[3].level = 30, 21
fire("QUEST_DATA_LOAD_RESULT", 2, true); settle()
check(not watched(2) and ql.db.paused[2], "quest level: untracked once its level is known")
check(watched(3), "quest level: and one in range stays")
QUESTS[4] = { level = 0 }; C_QuestLog.AddQuestWatch(4); fire("QUEST_WATCH_LIST_CHANGED", 4, true); settle()
QUESTS[4].level = 30; fire("QUEST_LOG_UPDATE"); settle()
check(watched(4) and ql.db.kept[4], "quest level: tracked by hand before its level was known stays")
fire("PLAYER_ENTERING_WORLD"); settle(); now = now + 10
check(watched(4), "quest level: after a sweep too")
QUESTS[5] = { level = 0 }; C_QuestLog.AddQuestWatch(5); fire("QUEST_ACCEPTED", 5); settle()
C_QuestLog.RemoveQuestWatch(5); fire("QUEST_WATCH_LIST_CHANGED", 5, false); settle()
C_QuestLog.AddQuestWatch(5); fire("QUEST_WATCH_LIST_CHANGED", 5, true); settle()
QUESTS[5].level = 30; fire("QUEST_LOG_UPDATE"); settle()
check(watched(5) and ql.db.kept[5], "quest level: untracked and tracked by hand meanwhile counts as by hand")

-- Decided once: a followed quest whose level came late is treated like any other followed one.
QUESTS[7] = { level = 0 }; SUPERTRACK = 7; C_QuestLog.AddQuestWatch(7); fire("QUEST_ACCEPTED", 7); settle()
QUESTS[7].level = 30; fire("QUEST_LOG_UPDATE"); settle()
SUPERTRACK = nil; fire("QUEST_LOG_UPDATE"); settle()
check(watched(7), "quest level: a late level is decided once, not at every quest update")
C_QuestLog.RemoveQuestWatch(7); QUESTS[7] = nil

-- The button's tooltip on the settings page: how many are untracked now, and which.
local tip
for _, page in pairs(ns.Test.SettingsPages.pages) do
  for _, init in ipairs(page.elements) do
    if init.kind == "button" and init.data.name == ns.L.QUESTLEVEL_RESTORE then tip = init.data.tooltip end
  end
end
local function lines() local t = {}; for line in (tip() .. "\n"):gmatch("(.-)\n") do t[#t + 1] = line end return t end
QUESTS[2].title = "Zeta"; QUESTS[6] = { level = 30, title = "Alpha" }; ql.db.paused[6] = true
ql.db.paused[99] = true -- no longer in the log
local t = lines()
check(t[1] == ns.L.QUESTLEVEL_RESTORE_DESC and t[3] == "Untracked now: 2" and t[4] == "Alpha" and t[5] == "Zeta" and #t == 5,
  "quest level: the tooltip counts and names the untracked quests")
QUESTS[6].title = nil
check(lines()[3] == "Untracked now: 2" and lines()[5] == "and 1 more", "quest level: a name not known yet is only counted")
QUESTS[2].title = nil
check(lines()[3] == "Untracked now: 2" and #lines() == 3, "quest level: no names known, only the count")
for i = 101, 112 do QUESTS[i] = { level = 30, title = "Q" .. i }; ql.db.paused[i] = true end
check(#lines() == 14 and lines()[3] == "Untracked now: 14" and lines()[14] == "and 4 more", "quest level: ten names at most")
ql.actions[1].fn(); settle()
check(tip():find(ns.L.QUESTLEVEL_RESTORE_NONE, 1, true) and not tip():find("Untracked now", 1, true),
  "quest level: none after Track Again")
disable(ql)

UnitLevel, WorldMapFrame._shown = savedLevel, mapShown
QUESTS, WATCHES, SUPERTRACK = {}, {}, nil
