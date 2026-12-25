-- Core/Version.lua: telling each other the version in hidden addon messages.
local V, T = ns.Version, ns.Test.Version
local L = ns.L
check(V.Mine() == "0.2.0" and V.Newer("0.10.0", "0.9.2") and V.Newer("1.0", "0.9.9") and not V.Newer("0.2.0", "0.2")
  and not V.Newer("0.1.9", "0.2.0"), "version: compares by number, not as text")
check(ADDON_PREFIX == "ForeverGearbox" and #ADDON_PREFIX <= 16, "version: its addon-message prefix is registered at login")

local db = ns.DB()
local realLeader = UnitIsGroupLeader
function UnitIsGroupLeader() return true end -- Loot Method Warning hears the same events: nothing to warn about
local realGroup, realRaid, realGuild, realSize, realSend = IsInGroup, IsInRaid, IsInGuild, GetNumGroupMembers, C_ChatInfo.SendAddonMessage
local group, raid, instance, guild, size = false, false, false, true, 0
IsInGroup = function(category) if category == LE_PARTY_CATEGORY_INSTANCE then return instance end return group or instance end
IsInRaid = function() return raid end
IsInGuild = function() return guild end
GetNumGroupMembers = function() return size end
local function fresh() -- a new session, nothing remembered
  runUntil(now + 400); T.Reset()
  group, raid, instance, guild, size = false, false, false, true, 0
  db.newerVersion, db.newerAt, ADDON_SENT = nil, nil, {}
end
local function hear(text, channel, sender) V.OnMessage("ForeverGearbox", text, channel, sender or "Friend-Realm") end
local function roster(n) size = n; group = n > 0; gameEvent("GROUP_ROSTER_UPDATE") end
local function lastChat() return log[#log] or "" end

fresh()
COMBAT = true
hear("v1:0.9.0", "GUILD")
check(not lastChat():find("0.9.0", 1, true), "version: not said in the middle of a fight")
COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED"); runUntil(now + 4)
check(lastChat():find("0.9.0", 1, true), "version: said after it")
fresh()
local before = #log
hear("v1:0.2.0", "GUILD")
V.OnMessage("SomethingElse", "v1:9.9.9", "GUILD", "Friend-Realm")
check(#log == before, "version: the same version, or another addon's message, says nothing")
hear("v1:0.3.1", "GUILD")
check(#log == before + 1 and lastChat():find(L.UPDATE_AVAILABLE:format("0.3.1", "0.2.0"), 1, true),
  "version: a newer version is said in chat")
hear("v1:0.4.0", "PARTY", "Other")
check(#log == before + 1 and db.newerVersion == "0.4.0", "version: only once a session, the newest kept")

-- What others send is shown only if it is a plain version, and not absurdly new.
fresh(); before = #log
for _, text in ipairs({ "v1:0.9 |cffff0000Get it at evil.example|r", "v1:0.9.0 now", "v1:|Hurl:x|h0.9.0|h", "v1:99.0.0", "v1:2.0.0",
  "v1:0.9999.0", "v1:0.9.0.1", "v1:", "0.9.0" }) do hear(text, "PARTY", "Stranger") end
check(#log == before and db.newerVersion == nil, "version: anything but a believable version number is ignored")
hear("v1:1.0.0", "PARTY")
check(#log == before + 1, "version: the next major version is believed")

-- Remembered over a logout.
T.Reset(); before = #log; T.Remind()
check(#log == before + 1 and lastChat():find("1.0.0", 1, true), "version: said again at the next login")
hear("v1:1.0.0", "GUILD")
check(#log == before + 1, "version: but not twice in that session")
T.Reset(); db.newerAt = GetServerTime() - 15 * 86400; before = #log; T.Remind()
check(#log == before and db.newerVersion == nil, "version: forgotten after 14 days")
db.newerVersion, db.newerAt = "0.2.0", GetServerTime(); T.Remind()
check(#log == before and db.newerVersion == nil, "version: and once you have it")
db.newerVersion, db.newerAt = "|cffff0000x", GetServerTime(); T.Remind()
check(#log == before and db.newerVersion == nil, "version: a saved one is checked the same way")

-- An older copy is answered on its channel, once, and not when someone else was faster.
fresh()
for i = 1, 5 do hear("v1:0.1.0", "GUILD", "Old" .. i .. "-Realm") end
check(#ADDON_SENT == 0, "version: an answer waits a moment")
runUntil(now + 6)
check(#ADDON_SENT == 1 and ADDON_SENT[1][3] == "GUILD" and ADDON_SENT[1][2] == "v1:0.2.0",
  "version: one answer to the guild serves every older copy there")
fresh(); hear("v1:0.1.0", "GUILD", "Oldtimer-Realm"); hear("v1:0.2.0", "GUILD", "Fast-Realm"); runUntil(now + 6)
check(#ADDON_SENT == 0, "version: none when someone else answered first")
fresh(); hear("v1:0.1.0", "WHISPER", "Oldtimer-Realm"); hear("v1:0.1.0", "WHISPER", "Oldtimer-Realm")
check(#ADDON_SENT == 1 and ADDON_SENT[1][3] == "WHISPER" and ADDON_SENT[1][4] == "Oldtimer-Realm",
  "version: an older copy that whispered gets ours back, once")

-- The group: whoever joins is told, also soon after the last message.
fresh(); roster(2); runUntil(now + 6)
check(#ADDON_SENT == 1 and ADDON_SENT[1][3] == "PARTY", "version: a new group is told")
runUntil(now + 10); roster(3); runUntil(now + 20)
check(#ADDON_SENT == 1, "version: not more than one message a minute")
runUntil(now + 40)
check(#ADDON_SENT == 2, "version: but someone who joined within that minute is told when it is over")
runUntil(now + 100); roster(3); roster(2); runUntil(now + 100)
check(#ADDON_SENT == 2, "version: nothing when the group changes without growing")
fresh(); raid = true; roster(6); runUntil(now + 6)
check(ADDON_SENT[1][3] == "RAID", "version: a raid is told on its channel")
fresh(); instance = true; roster(6); runUntil(now + 6)
check(#ADDON_SENT == 1 and ADDON_SENT[1][3] == "INSTANCE_CHAT", "version: a battleground group on the instance's")
fresh(); roster(2); roster(0); runUntil(now + 6)
check(#ADDON_SENT == 0, "version: nothing after leaving the group")

-- Refused for now (messages are locked during some fights): tried again, a few times.
fresh()
local tries, answer = 0, Enum.SendAddonMessageResult.AddOnMessageLockdown
C_ChatInfo.SendAddonMessage = function(...) tries = tries + 1; if answer ~= 0 then return answer end return realSend(...) end
roster(2); runUntil(now + 6)
check(tries == 1 and #ADDON_SENT == 0, "version: a locked message is not sent")
answer = 0; runUntil(now + 61)
check(#ADDON_SENT == 1, "version: and tried again a minute later")
fresh(); tries, answer = 0, Enum.SendAddonMessageResult.AddOnMessageLockdown
roster(2); runUntil(now + 1000)
check(tries == 5, "version: at most 5 times (" .. tries .. ")")
C_ChatInfo.SendAddonMessage = realSend

-- Whispers: told once; a sender the game keeps secret (in some fights) is left alone.
fresh()
gameEvent("CHAT_MSG_WHISPER", "hi", "Pal-Realm")
gameEvent("CHAT_MSG_WHISPER_INFORM", "hi", "Pal-Realm")
check(#ADDON_SENT == 1 and ADDON_SENT[1][4] == "Pal-Realm", "version: whispering someone tells them ours, once")
SECRET["Hidden-Realm"] = true
gameEvent("CHAT_MSG_WHISPER", "hi", "Hidden-Realm")
SECRET["Hidden-Realm"] = nil
check(#ADDON_SENT == 1, "version: a secret sender is not whispered")
-- A secret is no string to work with: any use of it is an error in game.
local secret = setmetatable({}, { __tostring = function() error("used a secret value") end, __index = function() error("used a secret value") end })
SECRET[secret] = true
check(pcall(gameEvent, "CHAT_MSG_WHISPER", secret, secret) and pcall(V.OnMessage, "ForeverGearbox", secret, "PARTY", secret),
  "version: and causes no error")
SECRET[secret] = nil
-- Someone with your first name and another surname counts as someone else.
before = #log; hear("v1:0.3.0", "GUILD", UnitName("player") .. "-Stone")
check(#log == before + 1, "version: a namesake's newer version is told too")

-- After an update: one line, naming the new options if there are any.
do
  local Model, mine = ns.SettingsModel, V.Mine
  local welcomed, last, since, mark = db.welcomed, db.lastVersion, db.newSince, Model.NewMark
  local marks
  Model.NewMark = function() return marks end
  local function login(version)
    V.Mine = function() return version end
    local n = #log; ns.Test.SettingsPages.Login(); runUntil(now + 10)
    return table.concat(log, "\n", n + 1)
  end
  db.welcomed, db.lastVersion, marks = true, "0.4.0", "options"
  check(login("0.5.0"):find(L.UPDATED_NEW:format("0.5.0"), 1, true) and db.lastVersion == "0.5.0", "version: an update is said at login, with its new options")
  check(login("0.5.0") == "", "version: only the first time")
  marks = nil
  local text = login("0.5.1")
  check(text:find(L.UPDATED:format("0.5.1"), 1, true) and not text:find("/fgb", 1, true), "version: without a word on options when none are new")
  check(login("0.5.0") == "" and db.lastVersion == "0.5.0", "version: going back says nothing")
  db.lastVersion, db.newSince = nil, "0.4.0"
  check(login("0.5.0"):find("0.5.0", 1, true), "version: also when updating from a copy that didn't keep its version")
  db.welcomed, db.lastVersion = nil, nil
  text = login("0.5.0")
  check(text:find(L.WELCOME, 1, true) and not text:find("Updated", 1, true), "version: a first install gets the welcome only")
  V.Mine, Model.NewMark = mine, mark
  db.welcomed, db.lastVersion, db.newSince = welcomed, last, since
end

fresh()
IsInGroup, IsInRaid, IsInGuild, GetNumGroupMembers = realGroup, realRaid, realGuild, realSize
UnitIsGroupLeader = realLeader
