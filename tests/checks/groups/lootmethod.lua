-- Loot Method Warning: free-for-all and master loot in a group someone else leads, said once per
-- method; nothing while you lead, nothing for harmless methods.
local lm = GB.modules.GearboxLootMethod
local LM = ns.Test.LootMethod
local L = ns.L
check(lm and lm.category == "groups" and lm.enabled, "lootmethod: registered, on")

local LEADER = false
local oldLeader, oldGet, oldEnum = UnitIsGroupLeader, C_PartyInfo.GetLootMethod, Enum.LootMethod
function UnitIsGroupLeader() return LEADER end
Enum.LootMethod = { Freeforall = 0, Roundrobin = 1, Masterlooter = 2, Group = 3, Needbeforegreed = 4, Personal = 5 }
local METHOD, PARTY = 3, nil
C_PartyInfo.GetLootMethod = function() return METHOD, PARTY, nil end
local oldName = UnitName
function UnitName(u) if u == "party2" then return "Garr" end return oldName(u) end

local function said(text) for i = #log, math.max(1, #log - 3), -1 do if log[i]:find(text, 1, true) then return true end end end
local sounds = #SOUNDS
INGROUP = true

local n = #log; LM.Check(); check(#log == n, "lootmethod: group loot is fine")
METHOD = 0; LM.Check()
check(said(L.LOOTMETHOD_FFA) and #SOUNDS == sounds + 1, "lootmethod: free for all warned, with a sound")
n = #log; LM.Check(); check(#log == n, "lootmethod: once per method")
METHOD, PARTY = 2, 2; LM.Check()
check(said(L.LOOTMETHOD_MASTER_NAMED:format("Garr")), "lootmethod: master loot names the looter")
PARTY = 0; METHOD = 3; LM.Check(); METHOD = 2; n = #log; LM.Check()
check(#log == n, "lootmethod: not when you are the master looter")
METHOD = 0; LEADER = true; n = #log; LM.Check()
check(#log == n, "lootmethod: not when you lead (you chose it)")
LEADER = false; LM.Check(); check(said(L.LOOTMETHOD_FFA), "lootmethod: warned again after a change")
ns.SetOption(lm, "master", false); METHOD, PARTY = 2, 2; n = #log; LM.Check()
check(#log == n, "lootmethod: master loot left out when turned off")
ns.SetOption(lm, "master", true)
INGROUP = false; LM.Check(); INGROUP = true; METHOD = 0; LM.Check()
check(said(L.LOOTMETHOD_FFA), "lootmethod: a new group warns again")

-- Someone with your first name and another surname hands it out: not you, and named in full.
function UnitName(u) if u == "party2" then return "Ivayi", "Stone" end return "Ivayi", "Dawnfield" end
METHOD, PARTY = 3, nil; LM.Check(); METHOD, PARTY = 2, 2; LM.Check()
check(said(L.LOOTMETHOD_MASTER_NAMED:format("Ivayi Stone")), "lootmethod: a master looter sharing your first name is not you")

INGROUP = nil
UnitIsGroupLeader, C_PartyInfo.GetLootMethod, Enum.LootMethod, UnitName = oldLeader, oldGet, oldEnum, oldName
