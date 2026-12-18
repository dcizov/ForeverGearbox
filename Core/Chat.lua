-- ns.Chat: what the chat modules share.
--
--   Chat.Frames()                 every chat window (ChatFrame1..n and temporary whisper windows)
--   Chat.OnNewFrame(module, fn)   fn(frame) for a temporary window opened while the module is on
--   Chat.Rewrite(module, fn)      fn(text) -> new text or nil: rewrites each new chat line once it
--                                 is in the window (see below)
--   Chat.Column()                 our column of small buttons beside the main chat window, under
--                                 Blizzard's; Chat.AddToColumn(button, order) stacks one in it,
--                                 Chat.RemoveFromColumn(button) takes it out
--   Chat.LayingOut()              true while the column moves its buttons (after combat)
--   Chat.IsReadable(text)         a line's text that may be read (not secret)
--
-- Rewriting lines: Blizzard builds a chat line (channel, [Guild], the player link) itself, so a line
-- is changed after it is added. Each window's AddMessage is post-hooked (hooksecurefunc) to note
-- the text; on the next frame the window's own TransformMessages (ScrollingMessageFrameMixin,
-- Blizzard_SharedXML) rewrites the noted lines, with every rewriter in .toc order. A line the game
-- marks secret is never read. Our own lines (DEFAULT_CHAT_FRAME:AddMessage from addons) pass the
-- same way, which is harmless: rewriters only touch the patterns they know.
local _, ns = ...
local Kit = ns.Kit

local Chat = {}
ns.Chat = Chat

function Chat.IsReadable(text)
    return Kit.IsText(text)
end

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

-- Rewriting lines -------------------------------------------------------------------------------------

local rewriters = {}
local pending = setmetatable({}, { __mode = "k" }) -- window -> { [text] = true }
local hookedFrames = setmetatable({}, { __mode = "k" })
local flushQueued = false

local function anyRewriter()
    for _, rewriter in ipairs(rewriters) do
        if rewriter.module.enabled then return true end
    end
    return false
end

local function rewrite(text)
    local changed = false
    for _, rewriter in ipairs(rewriters) do
        if rewriter.module.enabled then
            local ok, result = pcall(rewriter.fn, text)
            if not ok then
                local handler = geterrorhandler and geterrorhandler()
                if handler then handler(result) end
            elseif type(result) == "string" and result ~= text then
                text, changed = result, true
            end
        end
    end
    return text, changed
end
Chat.RewriteText = rewrite -- for the checks

local function flush()
    flushQueued = false
    for frame, texts in pairs(pending) do
        pending[frame] = nil
        if frame.TransformMessages then
            local results = {}
            for text in pairs(texts) do
                local new, changed = rewrite(text)
                if changed then results[text] = new end
            end
            if next(results) then
                frame:TransformMessages(function(message)
                    return Kit.IsText(message) and results[message] ~= nil
                end, function(message, ...)
                    return results[message], ...
                end)
            end
        end
    end
end

local function onAdded(frame, text)
    if not (Kit.IsText(text, true) and anyRewriter()) then return end
    pending[frame] = pending[frame] or {}
    pending[frame][text] = true
    if not flushQueued then
        flushQueued = true
        C_Timer.After(0, flush)
    end
end

local function hookFrame(frame)
    if hookedFrames[frame] or not frame.AddMessage then return end
    hookedFrames[frame] = true
    hooksecurefunc(frame, "AddMessage", onAdded)
end

local rewriteHost = { enabled = true } -- stands in for "any rewriter" for new windows
function Chat.Rewrite(module, fn)
    rewriters[#rewriters + 1] = { module = module, fn = fn }
end

-- Hooks the windows once a module that rewrites turns on (hooks stay; they do nothing while no
-- rewriter is on).
local rewriteStarted = false
function Chat.StartRewriting()
    for _, frame in ipairs(Chat.Frames()) do hookFrame(frame) end
    if not rewriteStarted then
        rewriteStarted = true
        Chat.OnNewFrame(rewriteHost, hookFrame)
    end
end

-- The button column -------------------------------------------------------------------------------------

local column
local stacked = {} -- { button, order }
local layingOut = false
local layout

-- The lowest of Blizzard's buttons at the top of the strip, which the column hangs under: the voice
-- mute or deafen button while one shows, else the channel button (the speaker). Blizzard's menu
-- button sits at the strip's bottom (FloatingChatFrame.xml), so it is only the last resort.
local voiceWatched = false
local function topButton()
    local mute, deafen = ChatFrameToggleVoiceMuteButton, ChatFrameToggleVoiceDeafenButton
    if not voiceWatched then
        voiceWatched = true
        for _, button in ipairs({ mute or false, deafen or false }) do
            if button and button.HookScript then
                button:HookScript("OnShow", function() if column then layout() end end)
                button:HookScript("OnHide", function() if column then layout() end end)
            end
        end
    end
    if mute and mute:IsShown() then return mute end
    if deafen and deafen:IsShown() then return deafen end
    return ChatFrameChannelButton or ChatFrameMenuButton
end

-- Our column's own anchor (our frame: no combat guard needed).
local function anchorColumn()
    local strip = column:GetParent()
    local anchor = topButton()
    column:ClearAllPoints()
    if anchor then -- it may be in another tab's strip with ours (Chat Buttons on Every Tab)
        column:SetPoint("TOP", anchor, "BOTTOM", 0, -2)
    else
        column:SetPoint("TOP", strip, "TOP", 0, -2)
    end
end

-- Moves Blizzard's social button among others, so it waits for the end of combat.
local function place()
    layingOut = true
    anchorColumn()
    table.sort(stacked, function(a, b) return a.order < b.order end)
    local previous
    for _, entry in ipairs(stacked) do
        local button = entry.button
        if button:IsShown() then
            button:ClearAllPoints()
            if previous then
                button:SetPoint("TOP", previous, "BOTTOM", 0, -2)
            else
                button:SetPoint("TOP", column, "TOP", 0, 0)
            end
            previous = button
        end
    end
    layingOut = false
end

function layout()
    Kit.AfterCombat(place)
end

-- Whether the column is moving its buttons now (Social Button ignores its own SetPoint then).
function Chat.LayingOut()
    return layingOut
end

function Chat.Column()
    if column then return column end
    local main = ChatFrame1
    local strip = main and (main.buttonFrame or _G["ChatFrame1ButtonFrame"]) or UIParent
    column = CreateFrame("Frame", nil, strip)
    column:SetSize(26, 60)
    anchorColumn()
    return column
end

-- Puts a button in the column; `order` sorts them (Social Button 1, Chat Copy 2). Call again
-- after showing or hiding one so the rest close up.
function Chat.AddToColumn(button, order)
    local known = false
    for _, entry in ipairs(stacked) do
        if entry.button == button then known = true end
    end
    if not known then stacked[#stacked + 1] = { button = button, order = order or 10 } end
    Chat.Column()
    layout()
end

-- Takes a button out of the column (its module turned off); the rest close up.
function Chat.RemoveFromColumn(button)
    for i, entry in ipairs(stacked) do
        if entry.button == button then table.remove(stacked, i) break end
    end
    if column then layout() end
end

Chat.LayoutColumn = function() if column then layout() end end
