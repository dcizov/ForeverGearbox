-- Loot Method Warning (module GearboxLootMethod): a chat line, in red, when a group someone else
-- leads uses free-for-all (anyone may take anything from a corpse) or master loot (the master
-- looter hands it out), when you join it and when its leader switches to one of them. Said once
-- per method: again only after it changed to something else or you left the group.
--
-- Not when you lead the group: then you chose it. C_PartyInfo.GetLootMethod returns (method,
-- masterLootPartyID, masterLooterRaidID); partyID 0 is the player (as Instant Loot reads it).
-- Events: GROUP_JOINED, PARTY_LOOT_METHOD_CHANGED, GROUP_ROSTER_UPDATE (the method may arrive
-- after the join), GROUP_LEFT; coalesced, since a join fires several of them.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("GearboxLootMethod", L.LOOTMETHOD_DESC, {
    enabled = true,
    master = true, -- also master loot
    sound = true,
})

module.title = L.LOOTMETHOD_TITLE
module.category = "groups"
module.options = {
    { key = "master", name = L.LOOTMETHOD_MASTER, description = L.LOOTMETHOD_MASTER_DESC },
    { key = "sound", name = L.LOOTMETHOD_SOUND, description = L.LOOTMETHOD_SOUND_DESC },
}

local SOUND = "RAID_WARNING"
local warned -- the method last warned about in this group

local function masterUnit(partyID, raidID)
    return Kit.IsNumber(raidID) and ("raid" .. raidID)
        or (Kit.IsNumber(partyID) and (partyID == 0 and "player" or ("party" .. partyID))) or nil
end

-- The warning for the group's method now, or nil.
local function warningNow()
    if not IsInGroup() or UnitIsGroupLeader("player") then return nil end
    local methods = Enum.LootMethod
    if not methods then return nil end
    local method, partyID, raidID = C_PartyInfo.GetLootMethod()
    if not Kit.IsNumber(method) then return nil end
    if method == methods.Freeforall then return method, L.LOOTMETHOD_FFA end
    if method == methods.Masterlooter and module.db.master then
        local unit = masterUnit(partyID, raidID)
        -- By unit, not by name: someone else in the group can have your first name.
        if unit and UnitIsUnit(unit, "player") then return nil end -- you hand it out
        local name = unit and Kit.FullName(unit)
        return method, name and L.LOOTMETHOD_MASTER_NAMED:format(name) or L.LOOTMETHOD_MASTER_SOMEONE
    end
    return method, nil
end

local function check()
    if not IsInGroup() then
        warned = nil
        return
    end
    local method, text = warningNow()
    if method == nil then return end
    if not text then
        warned = nil -- a harmless method: a later switch back is warned about again
        return
    end
    if warned == method then return end
    warned = method
    local red = Kit.Colors.red
    ns.Say(module, ("|cff%02x%02x%02x%s|r"):format(red[1] * 255, red[2] * 255, red[3] * 255, text))
    if module.db.sound and SOUNDKIT and SOUNDKIT[SOUND] then PlaySound(SOUNDKIT[SOUND]) end
end

ns.Test.LootMethod = { Check = check }

local soon = Kit.Coalesce(module, 0.5, check) -- made once; Host cancels it when the module turns off

module.OnEnable = function(self)
    warned = nil
    self:On("GROUP_JOINED", soon)
    self:On("GROUP_ROSTER_UPDATE", soon)
    self:On("PARTY_LOOT_METHOD_CHANGED", soon)
    self:On("GROUP_LEFT", function() warned = nil end)
    soon() -- a /reload while in a group: warned again, once
end

module.OnDisable = function()
    warned = nil
end
