-- Troubleshooting Log (module GearboxTroubleshoot): while on, modules note what they guessed and how
-- it turned out (Kit.Log), and every module's events, hooks and timers are timed (the /fgb profile
-- timing, saved at logout). Kept only in the saved settings file on this computer
-- (ForeverGearboxDB.troubleshoot, one log per character, carried on across /reload and logins),
-- never sent anywhere, nothing shown in game. Off (the default), or off at login: nothing is noted and the log is deleted.
--
-- Stalls: a frame that took STALL seconds or more is noted with the addons that used the most time in it
-- (C_AddOnProfiler, which the game keeps anyway), the game's own time, and what had just happened; per
-- addon, how many stalls it took part in with STALL_SHARE ms or more, and their sum. Costs one comparison
-- a frame. Loading screens (the seconds after PLAYER_ENTERING_WORLD) carry that event's name.
--
-- What each module notes is listed in its own header ("Troubleshooting Log: ..."). The log never
-- keeps another player's name, chat or position: mob names, your spells, numbers and times.
local _, ns = ...
local L, Kit = ns.L, ns.Kit

local module = ns.Register("GearboxTroubleshoot", L.TROUBLE_DESC, {
    enabled = false,
})
module.title = L.TROUBLE_TITLE
module.category = "interface"

module.actions = {
    { name = L.TROUBLE_PROFILE, button = L.TROUBLE_PROFILE_BUTTON, description = L.TROUBLE_PROFILE_DESC,
      fn = function() ns.Profile() end },
}

local STALL, STALL_SHARE, TOP = 0.05, 10, 5
local JUST = 1 -- seconds an event counts as what had just happened
local WATCHED = { "LOOT_READY", "LOOT_OPENED", "LOOT_CLOSED", "BAG_UPDATE_DELAYED", "QUEST_ACCEPTED", "QUEST_TURNED_IN",
    "QUEST_LOG_UPDATE", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "MERCHANT_SHOW", "QUEST_DETAIL", "GOSSIP_SHOW", "PLAYER_TARGET_CHANGED" }
local happened = {} -- event -> GetTime() it last fired

local function tenth(ms) return math.floor(ms * 10 + 0.5) / 10 end

-- elapsed is the length of the frame before this one, the last the game's profiler has timed.
local function onFrame(_, elapsed)
    if elapsed < STALL then return end
    local metric = Enum.AddOnProfilerMetric.LastTime
    local busiest, after, now = {}, {}, GetTime()
    for _, r in ipairs(C_AddOnProfiler.GetTopKAddOnsForMetric(metric, TOP)) do
        if r.metricValue >= 1 then busiest[#busiest + 1] = r.addOnName .. " " .. tenth(r.metricValue) end
        if r.metricValue >= STALL_SHARE then
            Kit.LogCount(module, r.addOnName .. ": stalls")
            Kit.LogCount(module, r.addOnName .. ": ms", tenth(r.metricValue))
        end
    end
    for _, event in ipairs(WATCHED) do
        if happened[event] and now - happened[event] <= elapsed + JUST then after[#after + 1] = event end
    end
    Kit.LogCount(module, "stalls")
    Kit.Log(module, "stalls", { ms = tenth(elapsed * 1000), addons = tenth(C_AddOnProfiler.GetOverallMetric(metric)),
        game = tenth(C_AddOnProfiler.GetApplicationMetric(metric)), busiest = table.concat(busiest, ", "),
        after = table.concat(after, " ") })
end

local watch
module.OnEnable = function(self)
    Kit.LogSwitch(true)
    if C_AddOnProfiler.IsEnabled() then
        for _, event in ipairs(WATCHED) do
            self:On(event, function() happened[event] = GetTime() end)
        end
        watch = watch or CreateFrame("Frame")
        watch:SetScript("OnUpdate", onFrame)
    end
    self:On("PLAYER_LOGOUT", Kit.LogSave) -- /reload too
end

module.OnDisable = function()
    if watch then watch:SetScript("OnUpdate", nil) end
    wipe(happened)
    Kit.LogSwitch(false)
end

-- Off at login: a log left from a session it was on in goes. This asks the saved choice, not whether
-- the module has started yet: after a /reload in combat Host starts it only once combat ends.
local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function()
    if module.db.enabled ~= true then ns.DB().troubleshoot = nil end
end)

ns.Test.Troubleshoot = { Watch = function() return watch end }
