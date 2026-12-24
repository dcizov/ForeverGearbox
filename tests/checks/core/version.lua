-- Core/Version.lua: telling each other the version in hidden addon messages.
local V = ns.Version
local L = ns.L
check(V.Mine() == "0.2.0" and V.Newer("0.10.0", "0.9.2") and V.Newer("1.0", "0.9.9") and not V.Newer("0.2.0", "0.2")
  and not V.Newer("0.1.9", "0.2.0"), "version: compares by number, not as text")
check(ADDON_PREFIX == "ForeverGearbox" and #ADDON_PREFIX <= 16, "version: its addon-message prefix is registered at login")

local function lastChat() return log[#log] or "" end
local before = #log
V.OnMessage("ForeverGearbox", "v1:0.2.0", "GUILD", "Friend-Realm")
V.OnMessage("SomethingElse", "v1:9.9.9", "GUILD", "Friend-Realm")
check(#log == before, "version: the same version, or another addon's message, says nothing")

V.OnMessage("ForeverGearbox", "v1:0.3.1", "GUILD", "Friend-Realm")
check(#log == before + 1 and lastChat():find(L.UPDATE_AVAILABLE:format("0.3.1", "0.2.0"), 1, true),
  "version: a newer version is said in chat")
V.OnMessage("ForeverGearbox", "v1:0.4.0", "PARTY", "Other")
check(#log == before + 1, "version: only once a session")

local sent = #ADDON_SENT
V.OnMessage("ForeverGearbox", "v1:0.1.0", "GUILD", "Oldtimer-Realm")
V.OnMessage("ForeverGearbox", "v1:0.1.0", "PARTY", "Oldtimer-Realm")
check(#ADDON_SENT == sent + 1 and ADDON_SENT[#ADDON_SENT][3] == "WHISPER" and ADDON_SENT[#ADDON_SENT][4] == "Oldtimer-Realm"
  and ADDON_SENT[#ADDON_SENT][2] == "v1:0.2.0", "version: an older copy gets ours back, once")
gameEvent("CHAT_MSG_WHISPER", "hi", "Pal-Realm")
gameEvent("CHAT_MSG_WHISPER_INFORM", "hi", "Pal-Realm")
check(#ADDON_SENT == sent + 2 and ADDON_SENT[#ADDON_SENT][4] == "Pal-Realm", "version: whispering someone tells them ours, once")
