-- Hide Chat Input: with the game's IM chat style (Options > Social > Chat Style), the box you type
-- in stays on screen at 35 % while you aren't typing; this fades it out and brings it back while
-- you type or while the mouse is over the chat, gone Hide Delay seconds after the mouse leaves.
-- The Classic style already hides the box while you aren't typing (ChatFrameEditBoxMixin
-- ClearChat / Deactivate, Blizzard_ChatFrameBase/Shared/ChatFrameEditBox.lua): then this does
-- nothing and a notice says so. (A "while typing only" mode went: that is the Classic style.)
--
-- Fades the edit box (alpha 0, never hidden: Enter and a click still find it). "Mouse over the
-- chat" is Blizzard's own: it fades a chat window in (FCF_FadeInChatFrame) when the mouse rests on
-- it and out (FCF_FadeOutChatFrame) after it left; both are post-hooked, so nothing polls. Focus
-- changes are hooked on each box, including those of whisper windows opened later
-- (Chat.OnNewFrame). Alpha 1 is put back when the module turns off.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit
local Chat = ns.Chat

local module = ns.Register("ChatInput", L.CHATINPUT_DESC, {
    enabled = true,
    hideDelay = 0.5,
})
if not module then return end

module.title = L.CHATINPUT_TITLE
module.category = "chat"

function module:IsAvailable()
    return FCF_FadeInChatFrame ~= nil and FCF_FadeOutChatFrame ~= nil
end

-- Only the IM style leaves the box on screen; the others hide it themselves.
local function imStyle()
    return GetCVar ~= nil and GetCVar("chatStyle") == "im"
end

module.notice = { { text = L.CHATINPUT_CLASSIC, description = L.CHATINPUT_CLASSIC_DESC,
    shown = function() return not imStyle() end } }

module.options = {
    { key = "hideDelay", name = L.CHATINPUT_DELAY, description = L.CHATINPUT_DELAY_DESC, min = 0, max = 5, step = 0.5,
      format = L.SECONDS_TENTHS },
}

local hideLater = Kit.Timer(module)
local over = false -- Blizzard has a chat window faded in (the mouse is on the chat)

local function boxOf(frame)
    return frame.editBox or (frame.GetName and _G[(frame:GetName() or "") .. "EditBox"])
end

local function boxes()
    local list = {}
    for _, frame in ipairs(Chat.Frames()) do
        local box = boxOf(frame)
        if box then list[#list + 1] = box end
    end
    return list
end

local function update()
    if not module.enabled then return end
    local im = imStyle()
    local hover = over or hideLater:IsPending()
    for _, box in ipairs(boxes()) do
        -- Another style: left as the game has it (it hides the box itself).
        box:SetAlpha((not im or box:HasFocus() or hover) and 1 or 0)
    end
end
module.Update = update -- for the checks

local function onFadeIn()
    if not module.enabled then return end
    over = true
    hideLater:Cancel()
    update()
end

local function onFadeOut()
    if not (module.enabled and over) then return end
    over = false
    hideLater:Start(module.db.hideDelay, update)
    update()
end

-- Shows the box when typing starts and fades it when typing stops. Host hooks each box once, so a
-- whisper window the game opens again (it reuses closed ones) isn't hooked twice.
local function watch(box)
    module:HookScript(box, "OnEditFocusGained", update)
    module:HookScript(box, "OnEditFocusLost", update)
end

-- Whisper windows opened after the module turned on: their boxes are watched too, and faded.
Chat.OnNewFrame(module, function(frame)
    local box = boxOf(frame)
    if not box then return end
    watch(box)
    update()
end)

module.OnEnable = function(self)
    over = false
    for _, box in ipairs(boxes()) do watch(box) end
    self:Hook("FCF_FadeInChatFrame", onFadeIn)
    self:Hook("FCF_FadeOutChatFrame", onFadeOut)
    self:On("CVAR_UPDATE", function(_, name) if name == "chatStyle" then update() end end)
    update()
end

module.OnDisable = function()
    for _, box in ipairs(boxes()) do box:SetAlpha(1) end
end

module.OnOptionChanged = update
