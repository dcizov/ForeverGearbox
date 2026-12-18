-- Instance Limit: entry counting, re-entry, resets, telling copies apart, warnings, the window.

il = GB.modules.ExtrasInstanceLimit
check(il and il.category == "map" and option(il, "cap") and option(il, "scope"), "instance limit: registered with its options")
ns.DB().instances = {}
INSTANCE_RESET_SUCCESS = "%s has been reset."
TRANSFER_ABORT_TOO_MANY_INSTANCES = "You have entered too many instances recently."
local NAME = "Deadmines"
function GetInstanceInfo() return NAME, INSTANCE[2], 1, "", 5, 0, false, INSTANCE[3] end
local mobGUID
local oldGUID = UnitGUID
function UnitGUID(u) if u == "target" and mobGUID then return mobGUID end return oldGUID(u) end
local function enter() INSTANCE = { true, "party", 36 }; fire("PLAYER_ENTERING_WORLD") end
local function leave() INSTANCE = { false }; fire("PLAYER_ENTERING_WORLD") end
local function mob(copy) mobGUID = "Creature-0-1-36-" .. copy .. "-644-0000AB"; fire("PLAYER_TARGET_CHANGED") end
local function reset() fire("CHAT_MSG_SYSTEM", "Deadmines has been reset.") end
local function last() return log[#log] or "" end
local function count() return #ns.DB().instances end

leave(); local before = #log
enter()
check(count() == 1 and last():find("Deadmines: entry 1 of 5", 1, true), "instance limit: a new entry, said in chat")
mob("111"); leave(); enter()
check(count() == 1 and #log == before + 1, "instance limit: going back into the same copy isn't one")
reset(); leave(); enter(); mob("222")
check(count() == 2 and last():find("entry 2 of 5", 1, true), "instance limit: after a reset it's a new one")
leave(); enter(); mob("333")
check(count() == 3 and last():find("entry 3 of 5", 1, true), "instance limit: another copy's mobs make a new one (a reset we didn't see)")
reset(); leave(); enter()
check(count() == 4 and last():find("one left", 1, true), "instance limit: warns at the one before the last")
mob("333")
check(count() == 3, "instance limit: mobs of a copy already counted fold the visit into it")
reset(); leave(); enter(); mob("444")
reset(); leave(); enter(); mob("555")
check(count() == 5 and last():find("this hour", 1, true) and last():find("frees up at", 1, true),
  "instance limit: the last entry says when the next frees up")

local chat = {}
local oldAdd = DEFAULT_CHAT_FRAME.AddMessage
DEFAULT_CHAT_FRAME.AddMessage = function(_, m) chat[#chat + 1] = m end
fire("UI_ERROR_MESSAGE", 1, TRANSFER_ABORT_TOO_MANY_INSTANCES)
check(chat[1] and chat[1]:find("frees up at", 1, true), "instance limit: when the game turns you away, when it frees up")
chat = {}; SlashCmdList.FGBINSTANCES("")
check(chat[1] and chat[1]:find("Deadmines: 5 of 5", 1, true), "instance limit: /instances lists them")

for _, e in ipairs(ns.DB().instances) do e.char = "Alt-Realm" end
il.db.scope = "character"; chat = {}; SlashCmdList.FGBINSTANCES("")
check(chat[1] and chat[1]:find("No dungeon entries", 1, true), "instance limit: Each Character Alone leaves an alt's out")
il.db.scope = "account"

leave(); runUntil(now + 3700); chat = {}; SlashCmdList.FGBINSTANCES("")
check(chat[1] and chat[1]:find("No dungeon entries", 1, true) and count() == 0, "instance limit: gone after the hour")
DEFAULT_CHAT_FRAME.AddMessage = oldAdd
UnitGUID = oldGUID; mobGUID = nil; INSTANCE = { false }
