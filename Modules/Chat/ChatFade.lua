-- Fade Chat Messages (from the earlier ForeverGearbox, with its saved time of 5 seconds): chat
-- lines fade out a few seconds after they arrive, instead of Blizzard's two minutes. Scrolling up
-- or moving the mouse over the chat shows them again, as Blizzard's own fade does.
--
-- Each window's own SetFading and SetTimeVisible (ScrollingMessageFrameMixin); the window's values
-- are kept and put back when the module turns off. Temporary whisper windows get it as they open.
local _, ns = ...
local L = ns.L
local Chat = ns.Chat

local module = ns.Register("ChatFade", L.CHATFADE_DESC, {
    enabled = true,
    seconds = 5,
})
if not module then return end

module.title = L.CHATFADE_TITLE
module.category = "chat"

module.options = {
    { key = "seconds", name = L.CHATFADE_SECONDS, description = L.CHATFADE_SECONDS_DESC, min = 2, max = 120, step = 1, format = L.SECONDS },
}

local saved = setmetatable({}, { __mode = "k" }) -- window -> { timeVisible, fading }

local function apply(frame)
    if not (frame.SetTimeVisible and frame.GetTimeVisible) then return end
    if not saved[frame] then saved[frame] = { frame:GetTimeVisible(), frame:GetFading() } end
    frame:SetFading(true)
    frame:SetTimeVisible(module.db.seconds)
end

local function restore()
    for frame, old in pairs(saved) do
        if old[1] then frame:SetTimeVisible(old[1]) end
        frame:SetFading(old[2] and true or false)
        saved[frame] = nil
    end
end

Chat.OnNewFrame(module, apply)

module.OnEnable = function()
    for _, frame in ipairs(Chat.Frames()) do apply(frame) end
end

module.OnDisable = restore

module.OnOptionChanged = function()
    if module.enabled then module.OnEnable() end
end
