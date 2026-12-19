-- ns.Chat: what the chat modules share.
--
--   Chat.Frames()                 every chat window (ChatFrame1..n and temporary whisper windows)
--   Chat.OnNewFrame(module, fn)   fn(frame) for a temporary window opened while the module is on
local _, ns = ...
local Kit = ns.Kit

local Chat = {}
ns.Chat = Chat

function Chat.Frames()
    local list = {}
    if type(CHAT_FRAMES) == "table" then
        for _, name in ipairs(CHAT_FRAMES) do
            if _G[name] then list[#list + 1] = _G[name] end
        end
    end
    if #list == 0 then
        for i = 1, (NUM_CHAT_WINDOWS or 10) do
            if _G["ChatFrame" .. i] then list[#list + 1] = _G["ChatFrame" .. i] end
        end
    end
    return list
end

-- New windows ---------------------------------------------------------------------------------------

local newFrameUsers = {}
local newFrameHooked = false

local function onNewFrame(frame)
    for _, user in ipairs(newFrameUsers) do
        if user.module.enabled then Kit.Call(user.fn, frame) end
    end
end

function Chat.OnNewFrame(module, fn)
    newFrameUsers[#newFrameUsers + 1] = { module = module, fn = fn }
    if not newFrameHooked and FCF_OpenTemporaryWindow then
        newFrameHooked = true
        hooksecurefunc("FCF_OpenTemporaryWindow", function()
            local frames = Chat.Frames()
            local frame = frames[#frames]
            if frame then onNewFrame(frame) end
        end)
    end
end
