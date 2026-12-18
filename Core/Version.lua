-- Tells you when a newer ForeverGearbox is out: players who have it tell each other their version
-- (the .toc's ## Version) in hidden addon messages, and the one with the older copy is told once a
-- session, in chat. Sent to your guild at login, to your group when it changes, and to anyone you
-- whisper or who whispers you (once a session each). A player with an older copy gets ours back, so
-- both sides learn of it. Nothing is saved. Only Blizzard's C_ChatInfo addon messages are used.
--
--   ns.Version.Mine()          our version string
--   ns.Version.Newer(a, b)     whether version a is newer than b ("0.10.0" > "0.9.2")
--   ns.Version.OnMessage(...)  CHAT_MSG_ADDON's payload, for the checks
local ADDON, ns = ...
local L = ns.L

local PREFIX = "ForeverGearbox"   -- at most 16 characters
local GROUP_EVERY = 60            -- at most one message to the group per this many seconds

local Version = { told = false, sentTo = {}, groupAt = -math.huge }
ns.Version = Version

function Version.Mine()
    local v = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")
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

local function send(chatType, target)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, "v1:" .. Version.Mine(), chatType, target)
end

local function me()
    return UnitName and UnitName("player") or ""
end

local function short(name)
    return (tostring(name or ""):match("^([^%-]+)")) or ""
end

local function toPerson(name)
    if not name or name == "" or short(name) == me() or Version.sentTo[name] then return end
    Version.sentTo[name] = true
    send("WHISPER", name)
end

local function toGroup()
    if not (IsInGroup and IsInGroup()) then return end
    local now = GetTime()
    if now - Version.groupAt < GROUP_EVERY then return end
    Version.groupAt = now
    send(IsInRaid and IsInRaid() and "RAID" or "PARTY")
end

function Version.OnMessage(prefix, text, channel, sender)
    if prefix ~= PREFIX or short(sender) == me() then return end
    local theirs = tostring(text or ""):match("^v1:(.+)$")
    if not theirs then return end
    local mine = Version.Mine()
    if Version.Newer(theirs, mine) then
        if not Version.told then
            Version.told = true
            ns.Say(nil, L.UPDATE_AVAILABLE:format(theirs, mine))
        end
    elseif Version.Newer(mine, theirs) then
        toPerson(sender) -- an older copy: let them know (once)
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
            C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        end
        self:RegisterEvent("CHAT_MSG_ADDON")
        self:RegisterEvent("GROUP_ROSTER_UPDATE")
        self:RegisterEvent("CHAT_MSG_WHISPER")
        self:RegisterEvent("CHAT_MSG_WHISPER_INFORM")
        C_Timer.After(15, function()
            if IsInGuild and IsInGuild() then send("GUILD") end
            toGroup()
        end)
    elseif event == "CHAT_MSG_ADDON" then
        Version.OnMessage(...)
    elseif event == "GROUP_ROSTER_UPDATE" then
        toGroup()
    elseif event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_WHISPER_INFORM" then
        toPerson(select(2, ...))
    end
end)
