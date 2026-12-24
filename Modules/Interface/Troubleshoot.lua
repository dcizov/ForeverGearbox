-- Troubleshooting Log (module GearboxTroubleshoot): while on, modules note what they guessed and how
-- it turned out (Kit.Log), and every module's events, hooks and timers are timed (the /fgb profile
-- timing, saved at logout). Kept only in the saved settings file on this computer
-- (ForeverGearboxDB.troubleshoot, one log per character, carried on across /reload and logins),
-- never sent anywhere, nothing shown in game. Off (the default), or off at login: nothing is noted and the log is deleted.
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

module.OnEnable = function(self)
    Kit.LogSwitch(true)
    self:On("PLAYER_LOGOUT", Kit.LogSave) -- /reload too
end

module.OnDisable = function()
    Kit.LogSwitch(false)
end

-- Off at login: a log left from a session it was on in goes. This asks the saved choice, not whether
-- the module has started yet: after a /reload in combat Host starts it only once combat ends.
local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function()
    if module.db.enabled ~= true then ns.DB().troubleshoot = nil end
end)
