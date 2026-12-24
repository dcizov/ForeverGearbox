-- Leave Channel.
local m = GB.modules.ExtrasLeaveChannel
check(m and m.category == "chat" and m.enabled and m.title, "leave channel: registered, on its page, on and titled")

local BTN
local rootMenu = { CreateDivider = function() end, CreateButton = function(_, text, cb) BTN = { text = text, cb = cb }; return { AddInitializer = function() end } end }
ChatFrameUtil.ShowChatChannelContextMenu(nil, "CHANNEL", 5)
MODIFIED.MENU_CHAT_FRAME_CHANNEL(nil, rootMenu)
check(BTN and BTN.text == "Leave Channel", "leave channel: button in the channel menu")
BTN.cb(); check(LEFT[1] == 5, "leave channel: leaves the clicked channel")
ChatFrameUtil.ShowChatChannelContextMenu(nil, "CHANNEL", 6); BTN.cb()
check(#LEFT == 1, "leave channel: Newcomer Chat can't be left")
BTN = nil; disable(GB.modules.ExtrasLeaveChannel); MODIFIED.MENU_CHAT_FRAME_CHANNEL(nil, rootMenu)
check(BTN == nil, "leave channel: no button while off"); enable(GB.modules.ExtrasLeaveChannel)
-- With the link's chat type read before the menu is built (GetColoredChatName runs first).
ChatFrameUtil.GetColoredChatName = function() return "name" end
disable(GB.modules.ExtrasLeaveChannel); enable(GB.modules.ExtrasLeaveChannel)
BTN = nil; ChatFrameUtil.GetColoredChatName("GUILD", nil); MODIFIED.MENU_CHAT_FRAME_CHANNEL(nil, rootMenu)
check(BTN == nil, "leave channel: no Leave Channel on a Guild or Say menu")
local before = #LEFT
ChatFrameUtil.GetColoredChatName("CHANNEL", "5"); MODIFIED.MENU_CHAT_FRAME_CHANNEL(nil, rootMenu); BTN.cb()
check(#LEFT == before + 1 and LEFT[#LEFT] == 5, "leave channel: knows the channel as the menu is built")
