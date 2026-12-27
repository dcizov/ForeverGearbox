-- The chat modules Gearbox keeps (Fade Chat Messages, Hide Chat Input) and the shared ns.Chat.
-- The rest of chat is left to the game.
local ids = { "ChatFade", "ChatInput" }
local all = true
for _, id in ipairs(ids) do if not (GB.modules[id] and GB.modules[id].enabled) then all = false; print("  missing " .. id) end end
check(all, "chat: both registered and on")
local M = GB.modules
check(M.ChatFade.db.seconds == 5 and M.ChatInput.db.hideDelay == 0.5,
  "chat: the earlier Gearbox's saved settings are the defaults")

-- Fade Chat Messages.
check(ChatFrame1._visible == 5 and ChatFrame1._fading == true, "fade: lines fade after 5 seconds")
disable(M.ChatFade)
check(ChatFrame1._visible == 120, "fade: Blizzard's time is back when off")
enable(M.ChatFade)

-- Hide Chat Input: in the game's IM chat style, which leaves the box faintly on screen.
local getCVarWas = GetCVar
local chatStyle = "im"
GetCVar = function(n) if n == "chatStyle" then return chatStyle end return getCVarWas and getCVarWas(n) end
ns.Test.ChatInput.Update()
local box = ChatFrame1.editBox
check(box._alpha == 0, "chat input: IM style: hidden while not typing")
FCF_FadeInChatFrame(ChatFrame1)
check(box._alpha == 1, "chat input: shows while the mouse is on the chat")
FCF_FadeOutChatFrame(ChatFrame1)
check(box._alpha == 1, "chat input: stays for the hide delay")
runTimers()
check(box._alpha == 0, "chat input: gone after the delay")
box._focus = true; box._scripts.OnEditFocusGained(box)
check(box._alpha == 1, "chat input: shows while typing")
box._focus = false; box._scripts.OnEditFocusLost(box)
disable(M.ChatInput)
check(box._alpha == 1, "chat input: back to normal when off")
enable(M.ChatInput)

-- A temporary window opened later gets the same.
local whisper = FCF_OpenTemporaryWindow()
check(whisper._visible == 5, "chat: a new window fades its lines too")
local wbox = whisper.editBox
check(wbox._alpha == 0, "chat input: a new window's box is hidden too")
wbox._focus = true
check(wbox._scripts and wbox._scripts.OnEditFocusGained ~= nil, "chat input: a new window's box is watched")
if wbox._scripts and wbox._scripts.OnEditFocusGained then wbox._scripts.OnEditFocusGained(wbox) end
check(wbox._alpha == 1, "chat input: a new window's box shows while typing")
wbox._focus = false
if wbox._scripts and wbox._scripts.OnEditFocusLost then wbox._scripts.OnEditFocusLost(wbox) end
check(wbox._alpha == 0, "chat input: and fades when typing stops")

-- The Classic style hides the box itself: then nothing is faded, and a notice says so.
do
  local ci = GB.modules.ChatInput
  check(noticeShown(ci, ns.L.CHATINPUT_CLASSIC) == false, "chat input: no notice in the IM style")
  chatStyle = "classic"
  fire("CVAR_UPDATE", "chatStyle", "classic")
  check(box._alpha == 1 and noticeShown(ci, ns.L.CHATINPUT_CLASSIC) == true,
    "chat input: Classic style: left to the game (it hides the box), with a notice")
  chatStyle = "im"
  fire("CVAR_UPDATE", "chatStyle", "im")
  check(box._alpha == 0, "chat input: back to IM style: faded again")
  check(ci.defaults.show == nil, "chat input: no While Typing mode (that is the Classic style)")
end
GetCVar = getCVarWas
