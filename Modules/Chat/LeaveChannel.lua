-- Leave Channel: adds a Leave Channel button to the context menu opened by right-clicking a
-- channel name in chat, instead of typing /leave. Channels the game won't let the player leave
-- (Newcomer Chat) show it greyed out.
--
-- Extends the Blizzard menu "MENU_CHAT_FRAME_CHANNEL" with Menu.ModifyMenu and post-hooks
-- ChatFrameUtil.GetColoredChatName / ShowChatChannelContextMenu to learn which channel the menu
-- belongs to. No events, no settings beyond enabled.
local _, ns = ...
local L = ns.L

local module = ns.Register("ExtrasLeaveChannel", L.LEAVECHAN_DESC, {
    enabled = true,
})
if not module then
    return
end

module.title = L.LEAVECHAN_TITLE
module.category = "chat"

function module:IsAvailable()
    return Menu ~= nil and Menu.ModifyMenu ~= nil and ChatFrameUtil ~= nil
        and ChatFrameUtil.ShowChatChannelContextMenu ~= nil
end

-- zoneChannelIDs the game won't let players leave: 32 is Newcomer Chat.
local UNLEAVABLE = { [32] = true }
local target -- the channel (local number or name) the menu was opened for
-- The chat type and target of the link being clicked, captured just before Blizzard builds the
-- menu: the channel link handler calls GetColoredChatName on its way to ShowChatChannelContextMenu
-- (ItemRefHandlers.lua). `at` is the GetTime() of the capture; GetTime() is constant within one
-- frame, so `clicked.at == GetTime()` means "captured for this very menu".
local clicked = {}

-- Only player-joinable channels (types None and Custom) with a zone channel ID can be left;
-- other types (e.g. communities) are managed elsewhere.
local function canLeave()
    local info = target and C_ChatInfo.GetChannelInfoFromIdentifier(target)
    local types = Enum.ChatChannelType
    return info ~= nil and (info.channelType == types.None or info.channelType == types.Custom)
        and info.zoneChannelID ~= nil and not UNLEAVABLE[info.zoneChannelID]
end

local menuAdded = false
local function addToMenu()
    if menuAdded then return end
    menuAdded = true
    -- Menu.ModifyMenu callbacks can't be removed, so this is registered once and checks
    -- module.enabled each time the menu is built.
    Menu.ModifyMenu("MENU_CHAT_FRAME_CHANNEL", function(_, root)
        if not module.enabled then return end
        local known = clicked.at == GetTime() -- read this frame, for this menu
        if known then
            if clicked.type ~= "CHANNEL" then return end -- Say, Guild, Party etc.: nothing to leave
            target = tonumber(clicked.target) or clicked.target
        end
        root:CreateDivider()
        local button = root:CreateButton(L.LEAVECHAN_BUTTON, function()
            if canLeave() then LeaveChannelByLocalID(target) end
        end)
        button:AddInitializer(function(frame)
            if known then
                local can = canLeave()
                frame.fontString:SetTextColor(can and 1 or 0.5, can and 0.282 or 0.5, can and 0 or 0.5)
                frame:SetEnabled(can)
                return
            end
            frame.fontString:SetTextColor(unpack(ns.Kit.Colors.disabled))
            frame:Disable()
            -- No capture for this menu: the target arrives via the ShowChatChannelContextMenu hook,
            -- which runs after the menu is built. Start disabled and re-check on the next frame.
            C_Timer.After(0, function()
                if frame:IsVisible() and canLeave() then
                    frame.fontString:SetTextColor(1, 0.282, 0)
                    frame:Enable()
                end
            end)
        end)
    end)
end

module.OnEnable = function(self)
    if ChatFrameUtil.GetColoredChatName then
        self:Hook(ChatFrameUtil, "GetColoredChatName", function(chatType, chatTarget)
            clicked.type, clicked.target, clicked.at = chatType, chatTarget, GetTime()
        end)
    end
    -- Fallback for opening paths that don't go through GetColoredChatName.
    self:Hook(ChatFrameUtil, "ShowChatChannelContextMenu", function(_, _, chatTarget)
        target = tonumber(chatTarget) or chatTarget
    end)
    addToMenu()
end
