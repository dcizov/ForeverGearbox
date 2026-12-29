-- Buff Reminder: quiet in Stealth, the dead of your group, and debuffs you can remove.
local br = GB.modules.ExtrasBuffReminder
local Needs = ns.BuffReminder
local saved, savedDB = { inst = INSTANCE, group = INGROUP, auras = AURAS, raid = IsInRaid, roster = GetRaidRosterInfo,
  range = C_Spell.IsSpellInRange, aura = C_UnitAuras.GetAuraDataByIndex, known = KNOWN }, {}
for _, k in ipairs({ "weapons", "food", "elixirs", "class", "pet", "group", "camp", "sleepingBag", "xpFood", "cleanse", "resurrect", "lastMain" }) do savedDB[k] = br.db[k] end
for _, k in ipairs({ "food", "elixirs", "class", "pet", "group" }) do br.db[k] = "never" end
br.db.camp, br.db.sleepingBag, br.db.xpFood = false, false, false

local class, stealth, casting, flagged, incoming = "PRIEST", false, nil, {}, {}
local people = {} -- unit -> { guid, name, dead, ghost, far, away, harm, help }
local function person(u) return people[u] or {} end
UnitClass = function() return class, class end
IsStealthed = function() return stealth end
UnitCastingInfo = function() return casting end
UnitExists = function(u) return people[u] ~= nil end
UnitIsVisible = function(u) return not person(u).away end
UnitIsConnected = function(u) return not person(u).offline end
UnitIsDead = function(u) return person(u).dead == true end
UnitIsGhost = function(u) return person(u).ghost == true end
UnitIsDeadOrGhost = function(u) return person(u).dead == true or person(u).ghost == true end
UnitIsFeignDeath = function(u) return person(u).feign == true end
UnitIsPVP = function(u) return flagged[u] == true end
UnitHasIncomingResurrection = function(u) return incoming[u] == true end
UnitGUID = function(u) return person(u).guid end
UnitName = function(u) return person(u).name end
UnitIsUnit = function(a, b) return person(a).guid == person(b).guid end
C_Spell.IsSpellInRange = function(_, u) if u == "player" then return nil end if person(u).far then return false end if person(u).unsure ~= nil then return person(u).unsure[1] end return true end
C_UnitAuras.GetAuraDataByIndex = function(u, i, filter)
  if person(u).secret then error("no access") end
  return ((filter == "HARMFUL" and person(u).harm or filter == "HELPFUL" and person(u).help) or {})[i]
end
KNOWN = {}
local function learn(id, name) SPELLNAMES[id], KNOWN[id] = name, true end
local function group()
  people = { player = { guid = "P0", name = "Me" }, party1 = { guid = "P1", name = "Ada" }, party2 = { guid = "P2", name = "Bo" } }
  flagged, incoming, INGROUP, INSTANCE, IsInRaid = {}, {}, true, { true, "party", 33 }, function() return false end
end
local function start(who, spells)
  class, stealth, casting = who, false, nil; group(); KNOWN = {}
  for id, name in pairs(spells or {}) do learn(id, name) end
  disable(br); enable(br); fire("SPELLS_CHANGED"); br.db.cleanse, br.db.resurrect = "always", true
end
-- The rows as "spell>unit*count", in order.
local function rows()
  local out = {}
  for _, row in ipairs((Needs.Wanted())) do out[#out + 1] = (row.spell or row.item) .. ">" .. tostring(row.unit) .. "*" .. tostring(row.count) end
  return table.concat(out, " ")
end
local function row(i) return (Needs.Wanted())[i or 1] end

-- The dead ------------------------------------------------------------------------------------------
for who, spell in pairs({ PRIEST = 2006, PALADIN = 7328, SHAMAN = 2008, DRUID = 437138 }) do
  start(who, { [spell] = "Raise" .. who })
  check(rows() == "", "resurrect: nobody dead, nothing (" .. who .. ")")
  people.party2.dead = true
  check(rows() == spell .. ">party2*1", "resurrect: a dead member (" .. who .. ")")
  KNOWN = {}; fire("SPELLS_CHANGED"); check(rows() == "", "resurrect: not before it is learned (" .. who .. ")")
end
start("MAGE", { [2006] = "Resurrection" }); people.party1.dead = true; check(rows() == "", "resurrect: not for a class without one")

start("PRIEST", { [2006] = "Resurrection" })
people.party1.dead, people.party2.dead = true, true
check(rows() == "2006>party1*2" and row().title == ns.L.BUFFREM_DEAD_MANY:format("Ada", 1), "resurrect: two dead: the first, and how many")
for _, case in ipairs({ { "ghost", "released" }, { "far", "out of range" }, { "away", "far away" }, { "offline", "offline" }, { "feign", "feigning" } }) do
  people.party1[case[1]] = true; check(rows() == "2006>party2*1", "resurrect: skips one " .. case[2]); people.party1[case[1]] = nil
end
local hidden = {}; SECRET[hidden] = true
for _, answer in ipairs({ {}, { hidden } }) do -- no answer, or one the game hides
  people.party1.unsure = answer; check(rows() == "2006>party1*2", "resurrect: range not told: offered all the same")
end
people.party1.unsure, SECRET[hidden] = nil, nil
incoming.party1 = true; check(rows() == "2006>party2*1", "resurrect: skips one somebody is raising"); incoming.party1 = nil
INSTANCE = { false, "none", 0 }; flagged.party1 = true; check(rows() == "2006>party2*1", "resurrect: skips one who would flag you for PvP")
flagged.player = true; check(rows() == "2006>party1*2", "resurrect: not once you are flagged too"); flagged = {}
br.db.resurrect = false; check(rows() == "", "resurrect: can be turned off"); br.db.resurrect = true
INGROUP = false; check(rows() == "", "resurrect: not alone"); INGROUP = true

-- Raised: the offer waits for an answer, the next one comes up.
local function raise() Needs.OnCast(nil, "player", "cast", 2006) end
Needs.Used(row()); raise()
check(rows() == "2006>party2*1", "resurrect: yours went off: the next one")
Needs.Used(row()); casting = "Resurrection"; people.party1.dead = nil; rows(); people.party1.dead = true
Needs.Used({ raises = "P1" }); casting = nil; raise()
check(rows() == "2006>party1*1", "resurrect: a click during the cast doesn't mix up whom it was for")
people.party1.dead = nil; now = now + 59; check(rows() == "", "resurrect: a minute to answer")
now = now + 2; check(rows() == "2006>party2*1", "resurrect: unanswered: offered again")
raise(); check(rows() == "2006>party2*1", "resurrect: one cast by hand is nobody's we know")
Needs.Used(row()); raise(); people.party2.dead = nil; rows(); people.party2.dead = true
check(rows() == "2006>party2*1", "resurrect: alive, then dead again: at once")
people.party1.dead = true; Needs.Dismiss(row().key)
check(rows() == "2006>party2*1", "resurrect: right-click hides that one only")
fire("READY_CHECK", "Leader", 30); check(rows() == "2006>party1*2", "resurrect: a ready check shows them again"); fire("READY_CHECK_FINISHED")
people.party2.dead = nil; now = now + br.db.dismiss * 60 + 1

-- A raid: everyone's dead, debuffs of your subgroup only.
learn(528, "Cure Disease"); fire("SPELLS_CHANGED")
people = { player = { guid = "P0", name = "Me" }, raid1 = { guid = "P0", name = "Me" }, raid2 = { guid = "R2", name = "Cy" }, raid3 = { guid = "R3", name = "Di" } }
IsInRaid = function() return true end
GetRaidRosterInfo = function(i) if i <= 3 then return "x" .. i, 0, i == 3 and 2 or 1 end end
people.raid3.dead = true; check(rows() == "2006>raid3*1", "resurrect: in a raid, other subgroups too"); people.raid3.dead = nil
people.raid3.harm = { { name = "Plague", dispelName = "Disease" } }; check(rows() == "", "cleanse: in a raid, not other subgroups")
people.raid2.harm = people.raid3.harm; check(rows() == "528>raid2*1", "cleanse: in a raid, your subgroup")

-- Debuffs -------------------------------------------------------------------------------------------
local ILL = { Poison = "Venom", Disease = "Plague", Curse = "Hex", Magic = "Slow" }
local function harm(...)
  local list = { { name = "Bleed" }, { name = "Odd", dispelName = "" } }
  for _, kind in ipairs({ ... }) do list[#list + 1] = { name = ILL[kind], dispelName = kind } end
  return list
end
local cures = {
  { "PRIEST", { [528] = "Cure Disease", [527] = "Dispel Magic" }, "528>player*1 527>player*1" },
  { "PRIEST", { [552] = "Abolish Disease", [528] = "Cure Disease" }, "552>player*1" },
  { "PALADIN", { [1152] = "Purify" }, "1152>player*1" },
  { "PALADIN", { [1152] = "Purify", [4987] = "Cleanse" }, "4987>player*1" },
  { "SHAMAN", { [526] = "Cure Poison", [2870] = "Cure Disease" }, "526>player*1 2870>player*1" },
  { "DRUID", { [8946] = "Cure Poison", [2782] = "Remove Curse" }, "8946>player*1 2782>player*1" },
  { "DRUID", { [8946] = "Cure Poison", [2893] = "Abolish Poison" }, "2893>player*1" },
  { "MAGE", { [475] = "Remove Lesser Curse" }, "475>player*1" },
  { "WARRIOR", {}, "" },
}
for i, case in ipairs(cures) do
  start(case[1], case[2]); INGROUP = false
  check(rows() == "", "cleanse: nothing on you, nothing (" .. i .. ")")
  people.player.harm = harm("Poison", "Disease", "Curse", "Magic")
  check(rows() == case[3], "cleanse: what a " .. case[1] .. " can remove, the best spell for each (" .. i .. "): " .. rows())
end
start("PALADIN", { [1152] = "Purify" }); people.player.harm = harm("Magic", "Curse"); check(rows() == "", "cleanse: not what the spell can't remove")
start("DRUID", { [2893] = "Abolish Poison", [8946] = "Cure Poison" }); people.party1.harm = harm("Poison")
check(rows() == "2893>party1*1" and row().title == "Ada: Venom", "cleanse: a party member, with the debuff's name")
people.party1.help = { { name = "Abolish Poison" } }; check(rows() == "", "cleanse: not while Abolish Poison is already at it"); people.party1.help = nil
people.player.harm = harm("Poison"); check(rows() == "2893>player*2", "cleanse: you first, and how many"); people.player.harm = nil
for _, k in ipairs({ "far", "away", "offline", "dead", "secret" }) do
  people.party1[k] = true; check(rows() == "", "cleanse: skips a member: " .. k); people.party1[k] = nil
end
INSTANCE = { false, "none", 0 }; flagged.party1 = true; check(rows() == "", "cleanse: skips one who would flag you for PvP"); flagged = {}
br.db.cleanse = "instance"; check(rows() == "", "cleanse: where you want it"); INSTANCE = { true, "party", 33 }
check(rows() == "2893>party1*1", "cleanse: in a dungeon"); br.db.cleanse = "never"; check(rows() == "", "cleanse: can be turned off"); br.db.cleanse = "always"
people.party2.harm = harm("Poison"); Needs.Dismiss(row().key); check(rows() == "2893>party2*1", "cleanse: right-click hides that one only")
now = now + br.db.dismiss * 60 + 1

-- On the buttons and the key; the dead come before the ill, both before buffs.
start("PRIEST", { [2006] = "Resurrection", [528] = "Cure Disease", [588] = "Inner Fire" }); br.db.class = "always"
people.party1.dead, people.party2.harm = true, harm("Disease")
check(rows() == "2006>party1*1 528>party2*1 588>player*nil", "group help: the dead, the ill, then your buffs: " .. rows()); br.db.class = "never"
local key = _G.ForeverGearboxBuffKey
local function does() return key._attr.spell and key._attr.spell .. ">" .. tostring(key._attr.unit) end
fire("INCOMING_RESURRECT_CHANGED", "party1"); runUntil(now + 0.3)
check(does() == "Resurrection>party1", "group help: the key raises them")
incoming.party1 = true; fire("INCOMING_RESURRECT_CHANGED", "party1"); runUntil(now + 0.3)
check(does() == "Cure Disease>party2", "group help: somebody else is raising them: the key goes on")
people.party2.harm = nil; fire("UNIT_AURA", "party2"); runUntil(now + 0.3); check(does() == nil, "group help: cured: nothing left")
people.party2.dead = true; runUntil(now + 5.3); check(does() == "Resurrection>party2", "group help: a death is noticed within 5 s, with no event")

-- The click looks once more -------------------------------------------------------------------------
do
  local function button() for _, f in ipairs(FRAMES) do if f._shown and rawget(f, "row") and f.row.unit and f ~= key then return f end end end
  local function attr(b) return b._attr.type and b._attr.spell .. ">" .. tostring(b._attr.unit) end
  local function draw() fire("GROUP_ROSTER_UPDATE"); runUntil(now + 0.3) end
  -- What the secure action would do, as the game runs a press.
  local function press(b, which) b._scripts.PreClick(b, which or "LeftButton", true); local did = attr(b); b._scripts.PostClick(b, which or "LeftButton", true); return did end
  for name, get in pairs({ icon = button, key = function() return key end }) do
    start("PRIEST", { [2006] = "Resurrection", [1243] = "Power Word: Fortitude" })
    people.party1.dead = true; draw()
    check(press(get()) == "Resurrection>party1", "click: still dead: cast (" .. name .. ")")
    people.party1.dead = nil; check(press(get()) == nil, "click: up again meanwhile: nothing (" .. name .. ")")
    people.party1.dead = true; draw(); now = now + 16; incoming.party1 = true; check(press(get()) == nil, "click: somebody else is raising them: nothing (" .. name .. ")")
    raise(); incoming.party1 = nil; check(rows() == "2006>party1*1", "click: one that did nothing isn't taken for your cast (" .. name .. ")")
    draw(); people.party1, people.party2 = people.party2, people.party1
    check(press(get()) == "Resurrection>party2", "click: moved to another place in the group: still on them (" .. name .. ")")
    people.party2 = { guid = "P9", name = "Eve", dead = true }; draw(); people.party2.guid = "P8"
    check(press(get()) == nil, "click: another person in their place: nothing (" .. name .. ")")
    runUntil(now + 0.3); check(attr(get()) == "Resurrection>party2" and get().row.raises == "P8", "click: and the icon is right a moment later (" .. name .. ")")
    people.party2.dead = nil; br.db.group = "always"; draw()
    check(press(get()) == "Power Word: Fortitude>party1", "click: a group buff too (" .. name .. ")")
    people.party1.help, people.party2.help = { { name = "Power Word: Fortitude" } }, { { name = "Power Word: Fortitude" } }
    check(press(get()) == nil, "click: which they have by now: nothing (" .. name .. ")"); br.db.group = "never"
  end
  start("PRIEST", { [2006] = "Resurrection" }); people.party1.dead = true; draw()
  local b, set = button(), key.SetAttribute
  people.party1.dead = nil; press(b, "RightButton"); check(b.row ~= nil, "click: a right-click only hides")
  COMBAT = true; b._scripts.PreClick(b, "LeftButton", true); key._scripts.PreClick(key, "LeftButton", true); COMBAT = false
  check(attr(b) == "Resurrection>party1" and key.SetAttribute == set, "click: nothing is changed in combat")
  people.party2.dead = true; draw(); check(does() == "Resurrection>party2", "click: back to normal")
end

-- Stealth -------------------------------------------------------------------------------------------
stealth = true; fire("UPDATE_STEALTH"); runUntil(now + 0.3); check(does() == nil and rows() == "", "stealth: no icon, and the key does nothing")
stealth = false; fire("UPDATE_STEALTH"); runUntil(now + 0.3); check(does() == "Resurrection>party2", "stealth: back once out of it")
do
  local list, item, type_ = nil, GetInventoryItemID, C_Item.GetItemInfoInstant
  start("ROGUE"); br.db.weapons = "always"
  GetInventoryItemID = function(_, slot) if slot == 16 then return 25 end end
  C_Item.GetItemInfoInstant = function(id) return id, nil, nil, nil, 1, Enum.ItemClass.Weapon, Enum.ItemWeaponSubclass.Sword1H end
  local bags, need = BAGS, WEAPONBUFF[16]
  WEAPONBUFF[16] = nil
  BAGS = { [6947] = 5 }; list = rows(); check(list == "6947>nil*nil", "stealth: a Rogue lacks a poison: " .. list)
  stealth = true; check(rows() == "6947>nil*nil", "stealth: poisons stay, they don't end it")
  Needs.Dismiss("weapon16"); check(rows() == "", "stealth: a dismissed one stays away"); now = now + br.db.dismiss * 60 + 1
  BAGS = { [2862] = 5 }; stealth = false; check(rows() == "2862>nil*nil", "stealth: a sharpening stone out of it")
  stealth = true; check(rows() == "", "stealth: but not in it")
  class = "DRUID"; disable(br); enable(br); BAGS = { [6947] = 5 }; check(rows() == "", "stealth: nothing for others")
  BAGS, WEAPONBUFF[16], GetInventoryItemID, C_Item.GetItemInfoInstant = bags, need, item, type_
  stealth = false
end

-- A Mage's mana gem: conjured while none is carried.
do
  local bags = BAGS
  start("MAGE", { [759] = "Conjure Mana Agate", [3552] = "Conjure Mana Jade" }); BAGS, br.db.gem = {}, "group"
  check(rows() == "3552>nil*nil" and row().title == ns.L.BUFFREM_GEM_ROW and not row().clickOnly, "gem: none carried: conjure the best one known, by the key too")
  KNOWN[10053], KNOWN[10054], SPELLNAMES[10053], SPELLNAMES[10054] = true, true, "Conjure Mana Citrine", "Conjure Mana Ruby"
  check(rows() == "10054>nil*nil", "gem: a Mana Ruby once learned")
  for _, id in ipairs({ 5514, 5513, 8007, 8008 }) do BAGS = { [id] = 1 }; check(rows() == "", "gem: any one carried is enough (" .. id .. ")") end
  BAGS = {}; INGROUP, INSTANCE = false, { false, "none", 0 }; check(rows() == "", "gem: not alone by default")
  br.db.gem = "always"; check(rows() == "10054>nil*nil", "gem: alone too when set to Always")
  br.db.gem = "never"; INGROUP = true; check(rows() == "", "gem: never"); br.db.gem = "group"
  KNOWN = {}; check(rows() == "", "gem: not before one is learned")
  start("PRIEST", { [759] = "Conjure Mana Agate" }); check(rows() == "", "gem: only for a Mage")
  BAGS = bags
end

-- A Paladin's Oath of Light: on one ally, while nobody has yours.
do
  local OATH, oldRole, roles = 1328548, UnitGroupRolesAssigned, {}
  UnitGroupRolesAssigned = function(u) return roles[u] or "NONE" end
  local function oath(source, left) return { { name = "Oath of Light", sourceUnit = source, expirationTime = now + (left or 3600), duration = 3600 } } end
  local function fresh() start("PALADIN", { [OATH] = "Oath of Light" }); roles = {}; br.db.oathOn, br.db.oathUntil, br.db.oath = "", 0, true end
  fresh(); check(rows() == "", "oath: no target, no tank: no guess")
  roles.party2 = "TANK"; check(rows() == OATH .. ">party2*nil", "oath: on the tank")
  check(row().title == ns.L.BUFFREM_OATH_ROW:format("Oath of Light") and row().click == ns.L.BUFFREM_CAST_ON_CLICK:format("Bo"), "oath: says on whom")
  people.target = people.party1; check(rows() == OATH .. ">party1*nil", "oath: the member you target before the tank")
  people.party1.far = true; check(rows() == OATH .. ">party2*nil", "oath: the tank when your target is out of range"); people.party1.far = nil
  people.target = { guid = "X", name = "Stranger" }; check(rows() == OATH .. ">party2*nil", "oath: not on a stranger")
  people.target = people.player; check(rows() == OATH .. ">party2*nil", "oath: nor offered on yourself"); people.target = nil
  people.party2.dead = true; check(rows() == "", "oath: not on a dead tank"); people.party2.dead = nil

  people.party1.help = oath("party2"); check(rows() == OATH .. ">party2*nil", "oath: another Paladin's isn't yours")
  people.party1.help = oath("player"); people.target = people.party2
  check(rows() == "", "oath: on someone already: not moved, whoever you target"); people.target = nil
  local _, look = Needs.Wanted(); check(look <= 5, "oath: looked at again soon, range has no event")
  people.party1.help = oath("player", 120)
  check(rows() == OATH .. ">party1*nil" and row().left == 2, "oath: running out: renewed on who has it")
  people.party1.far = true; check(rows() == "", "oath: not while they are out of range"); people.party1.far = nil
  people.party1.help = nil; people.player.help = oath("player"); check(rows() == "", "oath: on yourself counts"); people.player.help = nil

  -- Out of sight: who had it still has it, also after a /reload.
  people.party1.help = oath("player"); rows(); people.party1.help, people.party1.away = nil, true
  check(rows() == "", "oath: whoever had it is far away: they still have it")
  disable(br); enable(br); check(rows() == "", "oath: also after a reload")
  people.party1.away = nil; check(rows() == OATH .. ">party2*nil", "oath: back in sight without it: asked for")
  people.party1.away = true; now = now + 3601; check(rows() == OATH .. ">party2*nil", "oath: nor longer than it lasts"); people.party1.away = nil
  people.party1.help = oath("player"); rows(); people.party1 = nil
  check(rows() == OATH .. ">party2*nil", "oath: they left the group: asked for")

  -- While someone is known to have it, nobody else's auras are read.
  fresh(); people.party2.help = oath("player"); rows()
  local read, plain = {}, C_UnitAuras.GetAuraDataByIndex
  C_UnitAuras.GetAuraDataByIndex = function(u, i, filter) if filter == "HELPFUL" then read[u] = true end return plain(u, i, filter) end
  rows(); check(read.party2 and not read.party1, "oath: only the one who has it is looked at")
  C_UnitAuras.GetAuraDataByIndex = plain
  fresh(); roles.party1 = "TANK"; INSTANCE = { false, "none", 0 }; flagged.party1 = true; check(rows() == "", "oath: not where it would flag you for PvP"); flagged = {}
  br.db.oath = false; check(rows() == "", "oath: can be turned off"); br.db.oath = true
  INGROUP = false; check(rows() == "", "oath: not alone"); INGROUP = true
  KNOWN = {}; fire("SPELLS_CHANGED"); check(rows() == "", "oath: not before it is learned")
  br.db.oathOn, br.db.oathUntil = "", 0
  UnitGroupRolesAssigned = oldRole
end
for who, want in pairs({ MAGE = "yn", PALADIN = "ny", PRIEST = "nn" }) do
  class = who
  check((option(br, "gem").shown() and "y" or "n") .. (option(br, "oath").shown() and "y" or "n") == want, "gem and oath: settings for a " .. who)
end

-- Settings: only for the classes they are for.
for who, want in pairs({ PRIEST = "yy", PALADIN = "yy", SHAMAN = "yy", DRUID = "yy", MAGE = "ny", ROGUE = "nn", HUNTER = "nn", WARLOCK = "nn", WARRIOR = "nn" }) do
  class = who
  check((option(br, "resurrect").shown() and "y" or "n") .. (option(br, "cleanse").shown() and "y" or "n") == want, "group help: settings for a " .. who)
end

INSTANCE, INGROUP, AURAS, IsInRaid, GetRaidRosterInfo, KNOWN = saved.inst, saved.group, saved.auras, saved.raid, saved.roster, saved.known
C_Spell.IsSpellInRange, C_UnitAuras.GetAuraDataByIndex = saved.range, saved.aura
for k, v in pairs(savedDB) do br.db[k] = v end
