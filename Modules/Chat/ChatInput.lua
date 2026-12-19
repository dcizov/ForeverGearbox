-- Hide Chat Input (from the earlier ForeverGearbox, with its saved settings): the box you type in
-- shows only while you type (While Typing), or also while the mouse is over the chat (On Hover),
-- and is gone Hide Delay seconds after the mouse leaves.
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
    show = "hover",
    hideDelay = 0.5,
})
if not module then return end

module.title = L.CHATINPUT_TITLE
module.category = "chat"

function module:IsAvailable()
    return FCF_FadeInChatFrame ~= nil and FCF_FadeOutChatFrame ~= nil
end

-- The game's IM chat style (Options > Social: chatStyle "im") already hides the box while you
-- aren't typing (ChatFrameEditBox.lua, Blizzard_ChatFrameBase); While Typing then adds nothing.
module.notice = { { text = L.CHATINPUT_IM, description = L.CHATINPUT_IM_DESC,
    shown = function() return GetCVar ~= nil and GetCVar("chatStyle") == "im" end } }

module.options = {
    { key = "show", name = L.CHATINPUT_SHOW, description = L.CHATINPUT_SHOW_DESC,
      choices = { { "typing", L.CHATINPUT_TYPING }, { "hover", L.CHATINPUT_HOVER } } },
    { key = "hideDelay", name = L.CHATINPUT_DELAY, description = L.CHATINPUT_DELAY_DESC, min = 0, max = 5, step = 0.5,
      format = L.SECONDS_TENTHS, shown = function(db) return db.show == "hover" end },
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
    local hover = module.db.show == "hover" and (over or hideLater:IsPending())
    for _, box in ipairs(boxes()) do
        box:SetAlpha((box:HasFocus() or hover) and 1 or 0)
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
    update()
end

module.OnDisable = function()
    for _, box in ipairs(boxes()) do box:SetAlpha(1) end
end

module.OnOptionChanged = update
