-- Tells you when a newer ForeverGearbox is out: players who have it tell each other their version
-- (the .toc's ## Version) in hidden addon messages, and the one with the older copy is told once a
-- session, in chat. Said to your guild at login, to your group when it grows, and to anyone you
-- whisper or who whispers you (once a session each).
--
-- A copy that hears an older version answers on the channel it came from, so the other side learns
-- of it. Everything said to a channel waits a few seconds (random, so not every copy speaks at
-- once), and is dropped when someone else says the same or a newer version there meanwhile. A
-- channel gets at most one message per CHANNEL_EVERY seconds; what comes sooner waits for its turn.
--
-- What others send is not trusted: only a plain version number is read ("0.5.0"), and none more than
-- one major version ahead. A newer version heard is kept (ForeverGearboxDB.newerVersion, newerAt)
-- and said again at login for KEEP seconds, until you have it.
--
--   ns.Version.Mine()          our version string
--   ns.Version.Newer(a, b)     whether version a is newer than b ("0.10.0" > "0.9.2")
--   ns.Version.OnMessage(...)  CHAT_MSG_ADDON's payload
local ADDON, ns = ...
local L = ns.L
local Kit = ns.Kit

local PREFIX = "ForeverGearbox"   -- at most 16 characters
local CHANNEL_EVERY = 60          -- seconds between messages to one channel
local WAIT, SPREAD = 1, 4         -- a message to a channel waits WAIT to WAIT + SPREAD seconds
local LOGIN_WAIT = 15             -- seconds after login before the first
local TRIES = 5                   -- how often a message the game refuses for now is tried
local KEEP = 14 * 86400           -- seconds a newer version is remembered since it was last heard

local Version = {}
ns.Version = Version

local told = false     -- this session's one notice was shown
local sentTo = {}      -- player name -> true: told our version by whisper this session
local lastSent = {}    -- channel -> GetTime of our last message there
local pending = {}     -- channel -> { tries = } the message waiting to go there
local groupSize = 0

function Version.Mine()
    local v = C_AddOns.GetAddOnMetadata(ADDON, "Version")
    return type(v) == "string" and v or "0"
end

local function parts(v)
    local t = {}
    for n in tostring(v):gmatch("%d+") do t[#t + 1] = tonumber(n) end
    return t
end

function Version.Newer(a, b)
    local x, y = parts(a), parts(b)
    for i = 1, math.max(#x, #y) do
        local p, q = x[i] or 0, y[i] or 0
        if p ~= q then return p > q end
    end
    return false
end

-- Whether text another copy sent is a version to go by: two or three short numbers, at most one
-- major version ahead of ours. It is shown in chat, so nothing else may pass.
local function believable(v)
    if not Kit.IsText(v) then return false end
    local major = v:match("^(%d%d?%d?)%.%d%d?%d?$") or v:match("^(%d%d?%d?)%.%d%d?%d?%.%d%d?%d?$")
    return major ~= nil and tonumber(major) <= (parts(Version.Mine())[1] or 0) + 1
end

-- Returns whether the game took it, and if not, whether trying again later can help.
local function send(chatType, target)
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, "v1:" .. Version.Mine(), chatType, target)
    local R = Enum.SendAddonMessageResult
    if ok and result == R.Success then return true, false end
    return false, ok and (result == R.AddonMessageThrottle or result == R.ChannelThrottle or result == R.AddOnMessageLockdown)
end

local function toPerson(name)
    if not Kit.IsText(name, true) or sentTo[name] then return end -- a whisper's sender can be secret
    sentTo[name] = true
    send("WHISPER", name)
end

-- The group's channel: a group the game put together (a battleground) has its own.
local function groupChannel()
    if type(LE_PARTY_CATEGORY_INSTANCE) == "number" and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    return IsInGroup() and "PARTY" or nil
end

local function stillIn(channel)
    if channel == "GUILD" then return IsInGuild() end
    return channel == groupChannel()
end

-- Says our version on a channel soon; one waiting there already covers it.
local function toChannel(channel, wait, tries)
    if not channel or pending[channel] then return end
    local message = { tries = tries or 1 }
    pending[channel] = message
    wait = wait or WAIT + math.random() * SPREAD
    if lastSent[channel] then wait = math.max(wait, lastSent[channel] + CHANNEL_EVERY - GetTime()) end
    C_Timer.After(wait, function()
        if pending[channel] ~= message then return end -- someone else said it
        pending[channel] = nil
        if not stillIn(channel) then return end
        local sent, again = send(channel)
        if sent then
            lastSent[channel] = GetTime()
        elseif again and message.tries < TRIES then
            toChannel(channel, CHANNEL_EVERY, message.tries + 1)
        end
    end)
end

local function tell(version)
    if told then return end
    told = true
    Kit.WhenQuiet(nil, function() ns.Say(nil, L.UPDATE_AVAILABLE:format(version, Version.Mine())) end)
end

function Version.OnMessage(prefix, text, channel, sender)
    if not Kit.IsText(prefix) or prefix ~= PREFIX or not Kit.IsText(text) or not Kit.IsText(channel) then return end
    local theirs = text:match("^v1:(.+)$")
    if not believable(theirs) then return end
    local mine = Version.Mine()
    if Version.Newer(mine, theirs) then -- an older copy: let them know
        if channel == "WHISPER" then toPerson(sender) elseif stillIn(channel) then toChannel(channel) end
        return
    end
    pending[channel] = nil -- everyone there just heard it
    if not Version.Newer(theirs, mine) then return end
    local db = ns.DB()
    if not (believable(db.newerVersion) and Version.Newer(db.newerVersion, theirs)) then
        db.newerVersion, db.newerAt = theirs, GetServerTime()
    end
    tell(theirs)
end

-- At login: a newer version heard in an earlier session, unless you have it now or it was long ago.
local function remind()
    local db = ns.DB()
    local kept = db.newerVersion
    if believable(kept) and Version.Newer(kept, Version.Mine())
        and Kit.IsNumber(db.newerAt) and GetServerTime() - db.newerAt < KEEP then
        tell(kept)
    else
        db.newerVersion, db.newerAt = nil, nil
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        self:RegisterEvent("CHAT_MSG_ADDON")
        self:RegisterEvent("GROUP_ROSTER_UPDATE")
        self:RegisterEvent("CHAT_MSG_WHISPER")
        self:RegisterEvent("CHAT_MSG_WHISPER_INFORM")
        C_Timer.After(LOGIN_WAIT, function()
            remind()
            if IsInGuild() then toChannel("GUILD") end
            toChannel(groupChannel())
        end)
    elseif event == "CHAT_MSG_ADDON" then
        Version.OnMessage(...)
    elseif event == "GROUP_ROSTER_UPDATE" then
        local size = GetNumGroupMembers()
        if size > groupSize then toChannel(groupChannel()) end -- it also fires for roles, deaths, ...
        groupSize = size
    elseif event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_WHISPER_INFORM" then
        toPerson((select(2, ...)))
    end
end)

-- For the checks: a new session, as after a login.
ns.Test.Version = {
    Reset = function()
        told, groupSize = false, 0
        wipe(sentTo)
        wipe(lastSent)
        wipe(pending)
    end,
    Remind = remind,
}
