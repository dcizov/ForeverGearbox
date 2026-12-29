-- Buff Reminder: shows a clickable reminder for self-buffs. It covers:
--   * temporary weapon buffs per hand (oils, sharpening stones/weightstones, rogue poisons, a
--     Mage's imbue scrolls, shaman imbues), when missing or below the "soon" threshold;
--   * Well Fed;
--   * an elixir or flask you drank in the last hours, once it runs out and you carry another;
--   * your own reminders (`own`): spells and items you picked, while the buff each gives is missing;
--   * every class's own buffs (CLASS): a Paladin aura and Blessing, Righteous Fury (opt-in, for
--     tanks), a Hunter aspect and Trueshot Aura, a Mage's Intellect and armor, a Priest's
--     Fortitude, Inner Fire and Divine Spirit, a Druid's Mark (Omen of Clarity is passive on Forever), a Warlock's
--     armor, a Shaman's Lightning Shield; missing, or (`timed` ones) under the "soon" minutes, with
--     the time left as a clock sweep on the icon;
--   * a Hunter's or Warlock's pet: Call Pet, Revive Pet (once it was seen dead, or the game said so
--     when it was called), a demon;
--   * a Warlock's stones (`stones`), while there is a Soul Shard: a Healthstone to carry, a Soulstone
--     to make and to put on someone, a Spellstone or Firestone for the weapon (one in the bags goes
--     on the main hand like an oil, whatever `stones` says);
--   * a mana gem for a Mage who carries none (`gem`): a click conjures the best one known;
--   * a Paladin's Oath of Light (`oath`), an hour on one ally at a time, while nobody in the group has
--     yours: on the group member you target, else on a tank (by role); with neither, no icon;
--   * Camp Benefits (an hour of stats from a camp): with a campfire kit and a camp object in the bags,
--     both ready, a click places the fire, then the object, then sits down by it;
--   * a Hunter's pet with Growl on autocast in a dungeon group (it pulls mobs off the tank): a click
--     turns it off; outside again, a reminder to turn it back on;
--   * Defensive Stance for a Warrior who tanks a dungeon group (the tank role, or a shield while no
--     role is set) in another stance;
--   * buffs you can give your group (GROUP: Fortitude, Divine Spirit, Arcane Intellect, Mark of the
--     Wild) on party members (raid: your subgroup) who lack them, alive and in range: one icon per
--     buff, cast on the first of them, how many lack it in its corner. Outdoors not on a member flagged
--     for PvP while you aren't: helping them would flag you;
--   * a dead group member your class can resurrect (RESURRECT), body still there, in range, with no
--     resurrection on its way or waiting for their answer;
--   * a poison, disease, curse or magic effect your class can remove (CURES) from you, the party or your subgroup;
--   * a ready check shows everything missing (anything not set to Never, dismissed ones too) and
--     makes the icons pulse until it ends;
--   * Hunter aspect mistakes (one switch, `aspects`): Cheetah/Pack with a hostile target before a
--     pull, Pack inside a dungeon, and a red error-text alert when combat starts with Cheetah or
--     Pack active (both daze on hit; Pack dazes the group).
--
-- A row of icon buttons in the action bars' frame art, one per thing missing, in order (weapons,
-- food, the class buff, an aspect mistake), centred on its Edit Mode box: the minutes left in the
-- corner of a weapon running out, a red border on an aspect mistake. Each one's tooltip says what
-- it is for and what a click puts on.
-- Left click applies the fix through SecureActionButtonTemplate: items use type="item" plus the
-- "target-slot" attribute so the item is applied to that weapon slot; spells are cast by name so
-- the client picks the highest known rank. In Stealth (Prowl, Shadowmeld) nothing shows but a Rogue's
-- poisons: anything else would end it. Right click dismisses the row for `dismiss` minutes.
-- One key (Bindings.xml) does the same as clicking the most pressing icon, see keyRow.
--
-- Combat lockdown: the rows are secure buttons parented to a SecureHandlerStateTemplate holder that
-- a state driver hides in combat. Attributes can only change out of combat, and auras are not
-- readable by addons in combat on this client anyway, so all evaluation happens out of combat.
-- The aspect used for the combat-start warning is therefore the last one read before the fight.
--
-- Settings (module.db): enabled, weapons/food/elixirs/class/pet/stones/gem/group/cleanse (where to
-- show: "never", "instance", "group", "always"), resurrect, oath, xpFood/sleepingBag (while leveling, below the level cap: Well Fed must be
-- Nutritious food's, outdoors too; Well-Rested from the Cozy Sleeping Bag), soon, fury, aspects,
-- dismiss, x/y/scale
-- (Edit Mode position), and lastMain/lastOff/lastAura/lastAspect/lastImbue/lastArmor/lastBlessing/
-- lastDemon/lastStone (last choice, offered first next time).
-- Files: this one decides what is missing (settings, the game's state, the rows to show) and shares it
-- as ns.BuffReminder; BuffReminderButtons.lua draws the secure buttons, places them (Edit Mode) and
-- turns the module on and off; BuffReminderOwn.lua is the window your own reminders are picked in.
-- Events: UNIT_AURA (player; group members for a class that helps them), INCOMING_RESURRECT_CHANGED, UPDATE_STEALTH, UNIT_INVENTORY_CHANGED,
-- UNIT_SPELLCAST_SUCCEEDED (player), UNIT_PET, UNIT_HEALTH and UNIT_FLAGS (pet), UI_ERROR_MESSAGE (what
-- the game says of the pet), PET_BAR_UPDATE (Growl's autocast), READY_CHECK(_FINISHED), combat start/end, death, taxi and vehicle,
-- equipment/bag/zone/group/role/stance/spell/mount/target/resting changes.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasBuffReminder", L.BUFFREM_DESC, {
    enabled = true,
    weapons = "always", -- where each reminder kind is shown: "never", "instance", "group" or "always"
    soon = 3,           -- minutes remaining at which a weapon buff is reported as running out
    food = "instance",
    xpFood = true,      -- while leveling: Well Fed from food without the kill experience bonus is missing
    sleepingBag = true, -- while leveling: Well-Rested from the Cozy Sleeping Bag, missing or running out
    camp = true,        -- Camp Benefits, with what a camp takes in the bags
    elixirs = "instance",
    class = "always",
    pet = "always",     -- a Hunter's or Warlock's missing or dead pet
    stones = "group",   -- a Warlock's Healthstone, Soulstone and weapon stone
    gem = "group",      -- a Mage's mana gem
    oath = true,        -- a Paladin's Oath of Light, on nobody in the group
    group = "group",    -- buffs you can give party members who lack them
    resurrect = true,   -- dead group members, for a class that can resurrect
    cleanse = "always", -- what your class can remove from you and your party
    fury = false,       -- remind about Righteous Fury (tanking Paladins only)
    stance = true,      -- Warrior: Defensive Stance while tanking a dungeon group
    growl = true,       -- Hunter: the pet's Growl on autocast in a dungeon group, and still off after it
    aspects = true,     -- Hunter: Cheetah/Pack before a pull, Pack in a dungeon, alert as a fight starts
    dismiss = 10,       -- minutes a right-click dismissal lasts
    x = 0,
    y = -180,
    scale = 100,
    -- Last choice applied, preferred next time: item IDs per weapon slot, and the rank-1 spell ID
    -- of the Paladin aura, Hunter aspect and Shaman imbue.
    lastMain = 0,
    lastOff = 0,
    lastAura = 0,
    lastAspect = 0,
    lastImbue = 0,
    lastArmor = 0,
    lastBlessing = 0,
    lastDemon = 0,
    lastStone = 0,      -- the Warlock's weapon stone, as the rank-1 spell that makes it
    petDead = false,    -- the pet is dead, as last known: nothing says so once its body is gone
    growlBack = false,  -- Growl was on in a dungeon group: it belongs back on outside
    oathOn = "",        -- GUID of who had your Oath of Light when last seen, and
    oathUntil = 0,      -- GetServerTime() it lasts: someone out of sight still has it
    drunk = {},         -- elixirs and flasks you drank: their spell -> GetServerTime() of the last one
    own = {},           -- your own reminders in order: { spell = ID } or { item = ID }
})
module.perCharacter = { petDead = true, growlBack = true, oathOn = true, oathUntil = true, drunk = true, own = true }

module.title = L.BUFFREM_TITLE
module.category = "character"

local function isHunter()
    return select(2, UnitClass("player")) == "HUNTER"
end

local function isPaladin()
    return select(2, UnitClass("player")) == "PALADIN"
end

local function hasPet()
    local class = select(2, UnitClass("player"))
    return class == "HUNTER" or class == "WARLOCK"
end
local function isWarlock()
    return select(2, UnitClass("player")) == "WARLOCK"
end

local function isMage()
    return select(2, UnitClass("player")) == "MAGE"
end

local function isWarrior()
    return select(2, UnitClass("player")) == "WARRIOR"
end

local function givesBuffs()
    local class = select(2, UnitClass("player"))
    return class == "PRIEST" or class == "MAGE" or class == "DRUID"
end

local function resurrects()
    local class = select(2, UnitClass("player"))
    return class == "PRIEST" or class == "PALADIN" or class == "SHAMAN" or class == "DRUID"
end

local function cleanses() return resurrects() or select(2, UnitClass("player")) == "MAGE" end

-- Below the level cap, earning experience (not turned off at an Experience Eliminator).
local function leveling()
    return UnitLevel("player") < GetMaxPlayerLevel() and not IsXPUserDisabled()
end

local WHERE = { { "always", L.BUFFREM_WHERE_ALWAYS }, { "group", L.BUFFREM_WHERE_GROUP },
    { "instance", L.BUFFREM_WHERE_INSTANCE }, { "never", L.BUFFREM_WHERE_NEVER } }

module.options = {
    { key = "weapons", name = L.BUFFREM_WEAPONS, description = L.BUFFREM_WEAPONS_DESC, choices = WHERE },
    { key = "soon", advanced = true, name = L.BUFFREM_SOON, description = L.BUFFREM_SOON_DESC, min = 0, max = 10, step = 1,
      format = L.MINUTES, zero = L.BUFFREM_SOON_ZERO },
    { key = "food", name = L.BUFFREM_FOOD, description = L.BUFFREM_FOOD_DESC, choices = WHERE },
    { key = "elixirs", name = L.BUFFREM_ELIXIRS, description = L.BUFFREM_ELIXIRS_DESC, choices = WHERE },
    { key = "xpFood", name = L.BUFFREM_XP_FOOD, description = L.BUFFREM_XP_FOOD_DESC, shown = function() return leveling() end },
    { key = "sleepingBag", name = L.BUFFREM_SLEEP, description = L.BUFFREM_SLEEP_DESC, shown = function() return leveling() end },
    { key = "camp", name = L.BUFFREM_CAMP, description = L.BUFFREM_CAMP_DESC },
    { key = "class", name = L.BUFFREM_CLASS, description = L.BUFFREM_CLASS_DESC, choices = WHERE },
    { key = "pet", name = L.BUFFREM_PET, description = L.BUFFREM_PET_DESC, choices = WHERE, shown = hasPet },
    { key = "stones", name = L.BUFFREM_STONES, description = L.BUFFREM_STONES_DESC, choices = WHERE, shown = isWarlock },
    { key = "gem", name = L.BUFFREM_GEM, description = L.BUFFREM_GEM_DESC, choices = WHERE, shown = isMage },
    { key = "oath", name = L.BUFFREM_OATH, description = L.BUFFREM_OATH_DESC, shown = isPaladin },
    { key = "growl", name = L.BUFFREM_GROWL, description = L.BUFFREM_GROWL_DESC, shown = isHunter },
    { key = "group", name = L.BUFFREM_GROUP, description = L.BUFFREM_GROUP_DESC, choices = WHERE, shown = givesBuffs },
    { key = "resurrect", name = L.BUFFREM_RESURRECT, description = L.BUFFREM_RESURRECT_DESC, shown = resurrects },
    { key = "cleanse", name = L.BUFFREM_CLEANSE, description = L.BUFFREM_CLEANSE_DESC, choices = WHERE, shown = cleanses },
    { key = "fury", name = L.BUFFREM_FURY, description = L.BUFFREM_FURY_DESC, shown = isPaladin },
    { key = "stance", name = L.BUFFREM_STANCE, description = L.BUFFREM_STANCE_DESC, shown = isWarrior },
    { key = "aspects", name = L.BUFFREM_ASPECTS, description = L.BUFFREM_ASPECTS_DESC, shown = isHunter },
    { key = "dismiss", advanced = true, name = L.BUFFREM_DISMISS, description = L.BUFFREM_DISMISS_DESC, min = 1, max = 60, step = 1, format = L.MINUTES },
}

-- Static data -------------------------------------------------------------------------------------

local MAINHAND, OFFHAND = 16, 17
-- Weapon subclasses: bladed weapons take sharpening stones, blunt ones
-- weightstones. Ranged weapons take no temporary enchant at all (no stone, oil or poison).
local KIND = Enum.ItemWeaponSubclass
local SHARP = { [KIND.Axe1H] = true, [KIND.Axe2H] = true, [KIND.Polearm] = true, [KIND.Sword1H] = true,
    [KIND.Sword2H] = true, [KIND.Dagger] = true }
local BLUNT = { [KIND.Mace1H] = true, [KIND.Mace2H] = true, [KIND.Staff] = true, [KIND.Unarmed] = true } -- Unarmed: fist weapons
local RANGED = { [KIND.Bows] = true, [KIND.Guns] = true, [KIND.Thrown] = true, [KIND.Crossbow] = true,
    [KIND.Wand] = true, [KIND.Fishingpole] = true }

-- Temporary weapon enchant items by item ID (Classic IDs), mapped to the melee weapon kind they
-- accept: "sharp", "blunt" or "any"; "main" only ever goes on the main hand. What fits what is the
-- client's (SpellEquippedItems, build 1.60.1.71619).
local ITEMS = {
    -- Sharpening stones
    [2862] = "sharp", [2863] = "sharp", [2871] = "sharp", [7964] = "sharp", [12404] = "sharp",
    -- Elemental and Consecrated Sharpening Stones, for blunt weapons too
    [18262] = "any", [23122] = "any",
    -- Weightstones
    [3239] = "blunt", [3240] = "blunt", [3241] = "blunt", [7965] = "blunt", [12643] = "blunt",
    -- Oils: wizard, mana, shadow, frost, blessed
    [20744] = "any", [20746] = "any", [20750] = "any", [20749] = "any", [20745] = "any",
    [20747] = "any", [20748] = "any", [3824] = "any", [3829] = "any", [23123] = "any",
    -- Rogue poisons: instant, deadly, crippling, mind-numbing, wound
    [6947] = "any", [6949] = "any", [6950] = "any", [8926] = "any", [8927] = "any", [8928] = "any",
    [2892] = "any", [2893] = "any", [8984] = "any", [8985] = "any", [20844] = "any",
    [3775] = "any", [3776] = "any", [5237] = "any", [6951] = "any", [9186] = "any",
    [10918] = "any", [10920] = "any", [10921] = "any", [10922] = "any",
    -- Warlock: Spellstones and Firestones, a weapon imbue for 2 hours on Forever (as a Shaman's, the
    -- spell effect 360, which puts it on the main hand by itself)
    [5522] = "main", [13602] = "main", [13603] = "main",
    [1254] = "main", [13699] = "main", [13700] = "main", [13701] = "main",
}

-- The poisons among them: putting one on doesn't end Stealth.
local IS_POISON = {}
for _, id in ipairs({ 6947, 6949, 6950, 8926, 8927, 8928, 2892, 2893, 8984, 8985, 20844,
    3775, 3776, 5237, 6951, 9186, 10918, 10920, 10921, 10922 }) do IS_POISON[id] = true end

-- A Mage's Scrolls of Imbue (an hour), each for one kind of weapon (same tables).
local SCROLLS = {
    -- Lesser Flame, Frost, Striking, Baleflame, Accuracy, Quickening, Balefrost, Flame
    [274947] = KIND.Staff, [277485] = KIND.Staff, [277486] = KIND.Staff, [277487] = KIND.Staff,
    [277494] = KIND.Staff, [277495] = KIND.Staff, [277496] = KIND.Staff, [277497] = KIND.Staff,
    -- Greater Flame, Greater Frost, Precision, Spellbreak
    [277500] = KIND.Staff, [277501] = KIND.Staff, [277502] = KIND.Staff, [277503] = KIND.Staff,
    [275067] = KIND.Dagger, [277488] = KIND.Dagger, [277498] = KIND.Dagger, -- Chillknife, Iceknife, Manablade
    [277489] = KIND.Sword1H, -- Spark
}

-- Shaman weapon imbues (rank-1 IDs) in preference order, used when no lastImbue is remembered.
local IMBUES = { 8232, 8024, 8033, 8017 } -- Windfury, Flametongue, Frostbrand, Rockbiter

-- Class buffs, in groups: any member of a group satisfies it, so each
-- group yields at most one row. Spells are listed by rank-1 ID; matching is done by localized name
-- so every rank counts. `last` is the setting key remembering the last cast; `mine` requires the
-- aura to be cast by the player (another Paladin's aura does not replace your own); `option` is a
-- boolean setting that must be on for the group to be checked.
-- `stronger`: other buffs (any caster's) that count as having it, its group versions; `timed`: it
-- runs out, so it is also shown under the "soon" minutes (auras, aspects and armors that last
-- until cancelled are not).
local CLASS = {
    PALADIN = {
        { key = "aura", label = L.BUFFREM_AURA, last = "lastAura", mine = true,
          spells = { 465, 7294, 19746, 19876, 19888, 19891, 20218 } },
        { key = "blessing", label = L.BUFFREM_BLESSING, last = "lastBlessing", timed = true,
          -- Might, Wisdom, Kings and their Greater versions: Salvation, Light and Sanctuary are not
          -- in Forever's spell table (build 1.60.1.71542), so a Paladin can't have them.
          spells = { 19740, 19742, 20217 },
          stronger = { 25782, 25894, 25898 } },
        { key = "fury", label = nil, short = L.BUFFREM_FURY_SHORT, option = "fury", timed = true, spells = { 25780 } },
    },
    HUNTER = {
        { key = "aspect", label = L.BUFFREM_ASPECT, last = "lastAspect",
          mine = true, -- another Hunter's Pack or Wild on you isn't your aspect
          spells = { 13165, 13163, 5118, 13159, 20043, 13161, 415423, 469145 } }, -- the last two: Viper, Falcon
        { key = "trueshot", label = L.BUFFREM_TRUESHOT, timed = true, spells = { 19506 } },
    },
    MAGE = {
        { key = "intellect", label = L.BUFFREM_INTELLECT, timed = true, spells = { 1459 }, stronger = { 23028 } },
        { key = "armor", label = L.BUFFREM_ARMOR, last = "lastArmor", timed = true, spells = { 6117, 7302, 168 } },
    },
    PRIEST = {
        { key = "fortitude", label = L.BUFFREM_FORTITUDE, timed = true, spells = { 1243 }, stronger = { 21562 } },
        { key = "innerFire", label = L.BUFFREM_INNER_FIRE, timed = true, spells = { 588 } },
        { key = "spirit", label = L.BUFFREM_SPIRIT, timed = true, spells = { 14752 }, stronger = { 27681 } },
    },
    DRUID = {
        { key = "wild", label = L.BUFFREM_WILD, timed = true, spells = { 1126 }, stronger = { 21849 } },
    },
    WARLOCK = {
        { key = "armor", label = L.BUFFREM_ARMOR, last = "lastArmor", timed = true, spells = { 706, 687 } },
    },
    SHAMAN = {
        { key = "shield", label = L.BUFFREM_SHIELD, timed = true, spells = { 324 } },
    },
}

-- Buffs you can give others (GROUP rows): `who` "mana" goes only to those who use mana.
local GROUP = {
    PRIEST = {
        { key = "groupFortitude", label = L.BUFFREM_FORTITUDE, spell = 1243, stronger = { 21562 }, who = "any" },
        { key = "groupSpirit", label = L.BUFFREM_SPIRIT, spell = 14752, stronger = { 27681 }, who = "mana" },
    },
    MAGE = { { key = "groupIntellect", label = L.BUFFREM_INTELLECT, spell = 1459, stronger = { 23028 }, who = "mana" } },
    DRUID = { { key = "groupWild", label = L.BUFFREM_WILD, spell = 1126, stronger = { 21849 }, who = "any" } },
}
-- What brings the dead back, by rank-1 ID (a Druid's Revive; not Rebirth, which is kept for fights), and what
-- removes which kind of debuff, best first (Forever client tables, build 1.60.1.71619: SpellEffect 329 and
-- 38). `lasts`: goes on removing them for a while, as a buff.
local RESURRECT = { PRIEST = 2006, PALADIN = 7328, SHAMAN = 2008, DRUID = 437138 }
local CURES = {
    PRIEST = { { spell = 552, Disease = true, lasts = true }, { spell = 528, Disease = true }, { spell = 527, Magic = true } },
    PALADIN = { { spell = 4987, Poison = true, Disease = true, Magic = true }, { spell = 1152, Poison = true, Disease = true } },
    SHAMAN = { { spell = 526, Poison = true }, { spell = 2870, Disease = true } },
    DRUID = { { spell = 2893, Poison = true, lasts = true }, { spell = 8946, Poison = true }, { spell = 2782, Curse = true } },
    MAGE = { { spell = 475, Curse = true } },
}
local ANSWER_TIME = 60 -- seconds the game gives the dead to answer a resurrection
local GROUP_EVERY = 5 -- seconds between looks while group buffs apply: range changes with no event

-- Pets: Call Pet and Revive Pet; a Warlock's demons (rank-1 IDs), Imp first.
local CALL_PET, REVIVE_PET = 883, 982
local GROWL = 2649 -- rank 1; every rank has its name
local IMP, SOUL_SHARD = 688, 6265
local DEMONS = { IMP, 697, 712, 713, 691 } -- Imp, Voidwalker, Succubus, Incubus, Felhunter; all but the Imp cost a shard
-- Warlock stones (Forever client tables, build 1.60.1.71619): each costs a Soul Shard to make, and you
-- carry one of a kind. The spells that make them, highest rank first (all ranks share a name).
local MAKE_HEALTHSTONE = { 11730, 11729, 5699, 6202, 6201 }
local MAKE_SOULSTONE = { 20757, 20756, 20755, 20752, 693 }
local MAKE_SPELLSTONE, MAKE_FIRESTONE = { 17728, 17727, 2362 }, { 17953, 17952, 17951, 6366 }
-- The stones themselves. Healthstones: each rank plain and with either rank of Improved Healthstone.
local HEALTHSTONES = { 5512, 19004, 19005, 5511, 19006, 19007, 5509, 19008, 19009, 5510, 19010, 19011,
    9421, 19012, 19013 }
local SOULSTONES = { 16896, 16895, 16893, 16892, 5232 } -- highest first; one 30 min cooldown for all
-- A Mage's gems, one of a kind carried: the spells that make them, best first, and the gems (Ruby,
-- Citrine, Jade, Agate). A Paladin's Oath of Light has one rank. (Same tables, build 1.60.1.71542.)
local MAKE_GEM, GEMS = { 10054, 10053, 3552, 759 }, { 8008, 8007, 5513, 5514 }
local OATH = 1328548
-- What Demonic Sacrifice leaves on the Warlock, and the demons it comes from. Summoning any demon
-- ends it, so the Warlock does without one on purpose; with the talent Demonic Pact only the
-- sacrificed one ends it.
local SACRIFICED = { [18789] = { [688] = true }, [18792] = { [697] = true }, -- Imp, Voidwalker
    [18791] = { [712] = true, [713] = true }, [18790] = { [691] = true } } -- Succubus or Incubus, Felhunter
local DEMONIC_PACT = 425464

-- Hunter aspects by rank-1 ID. Cheetah and Pack daze when hit; Hawk and Monkey are the combat
-- aspects suggested instead. ASPECTS also includes the others for detecting "any aspect".
local CHEETAH, PACK, HAWK, MONKEY = 5118, 13159, 13165, 13163
local ASPECTS = { CHEETAH, PACK, HAWK, MONKEY, 13161, 20043, 415423, 469145 } -- Beast, Wild, Viper, Falcon

-- Spell IDs used only to get localized aura names: "Well Fed", and "Food" (eating in progress
-- suppresses the Well Fed reminder).
local WELL_FED, EATING = 19705, 433
-- What you sit or lie down for, and the key must not interrupt: food, drink, a camp's fire, the
-- sleeping bag ("Resting").
local DRINKING = 430
local SEATED = { EATING, DRINKING, 1229739, 1331671 }

-- Leveling buffs (Forever client tables, build 1.60.1.71542: ItemEffect, SpellEffect, Spell).
-- Cozy Sleeping Bag (item) casts Unroll Bag: resting inside for a minute gives Well-Rested, more
-- experience for 2 hours, stacking to 3. The bag has a 1 hour cooldown.
local SLEEPING_BAG, WELL_RESTED = 211527, 429959
-- Well Fed auras of Nutritious Food and Drink: these also raise experience from kills.
local XP_FED = { 1248406, 1248420, 1248421, 1248422, 1248688, 1249519, 1249520, 1249521, 1249523,
    1249907, 1249926, 1249927, 1319310 }
-- The foods and drinks that give one of them (their eating spell triggers an XP_FED aura).
local XP_FOODS = { 724, 733, 787, 1017, 1082, 2680, 2681, 2682, 2683, 2684, 2685, 2687, 2888, 3220,
    3662, 3663, 3664, 3665, 3666, 3726, 3727, 3728, 3729, 4457, 4592, 4593, 4594, 5095, 5472, 5474,
    5476, 5477, 5479, 5480, 5525, 5526, 5527, 6038, 6290, 6316, 6887, 6888, 6890, 8364, 8957, 10841,
    12209, 12210, 12212, 12213, 12214, 12215, 12216, 12218, 12224, 13851, 13927, 13928, 13929, 13930,
    13931, 13932, 13933, 13934, 13935, 16766, 17222, 18045, 18254, 20074, 20452, 21072, 21217,
    249865, 249866, 249867, 249868, 249869, 249870, 249871, 249872, 249873, 249874, 249875, 249876,
    250065, 250066, 250067, 250068, 250069, 250070, 250071, 250072, 250073, 250074, 250075, 250076,
    250077, 250078, 250079, 250080, 250081, 263509, 263512, 268912, 268913, 274971, 274976, 286152,
    287973, 287974 }

-- Elixirs and flasks that help in a fight for half an hour or more, item -> the spell that is also its
-- buff (Forever client tables, build 1.60.1.71619). By ID: many a buff is only called "Agility" or
-- "Armor". Left out: water breathing, detection, sizes and other oddities.
local ELIXIRS = {
    [2454] = 2367, [2457] = 2374, [2458] = 2378, [3382] = 3219, [3383] = 3166, [3388] = 3222, [3389] = 3220,
    [3390] = 3160, [3391] = 3164, [3825] = 3593, [3826] = 3223, [5997] = 673, [6373] = 7844, [8949] = 11328,
    [8951] = 11349, [9088] = 11371, [9155] = 11390, [9179] = 11396, [9187] = 11334, [9206] = 11405,
    [9264] = 11474, [12820] = 17038, [246948] = 17038, [13445] = 11348, [13447] = 17535, [13452] = 17538,
    [13453] = 17537, [13454] = 17539, [17708] = 21920, [20004] = 24361, [20007] = 24363, [21546] = 1310077,
    [217398] = 439959, [247754] = 1245244, [247755] = 1245249, [250328] = 1250918, [250329] = 1250920,
    [250330] = 1250922, [250331] = 1250924, [250332] = 1250925, [250333] = 1250926, [250334] = 1250928,
    [250335] = 1250931, [250336] = 1250932, [250337] = 1250940, [250338] = 1250941, [250339] = 1250942,
    [250340] = 1250944, [250341] = 1250948, [250342] = 1250971, [250343] = 1250972, [250344] = 1250974,
    [250345] = 1250976, [250346] = 1250978, [250347] = 1250979, [250348] = 1250981, [250349] = 1250984,
    [250350] = 1250985, [250351] = 1250986, [250353] = 1250988, [250354] = 1250989,
}
-- Flasks: only one's effect at a time.
local FLASKS = { [13510] = 17626, [13511] = 17627, [13512] = 17628, [13513] = 17629,
    [274273] = 1293740, [274274] = 1293741, [274275] = 1293742, [274276] = 1293743 }
local DRINKS, IS_FLASK = {}, {} -- spell -> the items that cast it; the flasks' spells
for _, items in ipairs({ ELIXIRS, FLASKS }) do
    for id, spell in pairs(items) do
        DRINKS[spell] = DRINKS[spell] or {}
        table.insert(DRINKS[spell], id)
        if items == FLASKS then IS_FLASK[spell] = true end
    end
end
local DRUNK_KEEP = 4 * 3600 -- seconds an elixir is reminded of after the last one you drank

-- Camps (same tables). A campfire kit makes a fire; by it (Campfire Nearby) each player may add one
-- camp object an hour (one shared cooldown), standing 15 minutes. A minute sitting by the fire
-- (Welcoming Campfire) gives Camp Benefits for an hour: the stats of the objects there, nothing from
-- a bare fire.
local CAMP_BENEFITS, BY_THE_FIRE, FIRE_NEARBY = 1229741, 1229739, 1283391
local CAMP_STANDS = 15 * 60
local CAMP_KITS = { 279981, 279961, 279974 } -- Basic, Journeyman, Expert
-- The objects that give stats, item -> the spell that places it. Tents (rested experience), bots,
-- workbenches and Cooking's give none. MANA_CAMP: only of use to those with mana.
local CAMP_OBJECTS = {
    [279979] = 1307229, [279969] = 1307243, [279938] = 1307397, -- Camp Chair, Field Guide, Trapper's Workbench
    [279968] = 1307244, [279940] = 1307396, [279951] = 1307265, -- First Aid Kit, Toxin Study, Plague Doctor's Laboratory
    [279967] = 1307245, [279965] = 1307247, [279966] = 1307246, -- Fish Bowl, Fishing Rack, Fishing Hut
    [279960] = 1307254, [279948] = 1307386, [279952] = 1307264, -- Lodestone, Rock Garden, Molten Foundry
    [279944] = 1307392, [279988] = 1307175, [279955] = 1307261, -- Sharpening Wheel, Anvil, Master Forge
    [279976] = 1307234, [279985] = 1307223, [279987] = 1307176, -- Enchanted Lute, Arcane Salvager, Arcane Forge
}
local MANA_CAMP = {
    [279956] = 1307259, [279970] = 1307242, [279990] = 1307172, -- Mana Well, Fermenter, Alchemy Laboratory
    [279962] = 1307251, [279964] = 1307248, [279947] = 1307387, -- Incense Candle, Greenhouse, Seed Hybridizer
    [279972] = 1307240, [279973] = 1307239, [279943] = 1307393, [279959] = 1307255, -- Faction Banners, Spinning Wheel, Loom
}
local CAMP_PLACING = {} -- the placing spells of both
for _, objects in ipairs({ CAMP_OBJECTS, MANA_CAMP }) do
    for _, spell in pairs(objects) do CAMP_PLACING[spell] = true end
end

local SOON_EVERY = 15 -- minimum seconds between re-checks while a buff counts down (not group range)

local playerClass
local dismissed = {}  -- row key -> GetTime() when the row may show again
local aspectOn       -- player's own aspect (rank-1 ID) as last read out of combat, or nil
local noPet = false  -- the game said there is no pet to call; until one is seen
local campUntil = 0   -- GetTime() your own camp object stands until
local readyUntil = 0  -- GetTime() a ready check ends by: everything shows meanwhile, pulsing

local function spellName(id)
    local name = C_Spell.GetSpellName(id)
    return Kit.IsText(name) and name or nil
end

-- Evaluates a "where" setting against the current context. "instance" means a party or raid
-- instance; "group" means such an instance or being in any group.
local function where(setting)
    if setting == "always" then return true end
    if setting == "never" then return false end
    if readyUntil > GetTime() then return true end -- a ready check: everything not set to Never
    local inside, kind = IsInInstance()
    local instance = inside and (kind == "party" or kind == "raid") or false
    if setting == "instance" then return instance end
    return instance or IsInGroup() -- "group"
end

-- Whether the client lets addons read auras right now. Where it doesn't (C_Secrets.ShouldAurasBeSecret),
-- GetAuraDataByIndex raises an error from addon code ("RequiresUnitAuraAccess", FailureMode Error,
-- UnitAuraDocumentation) and names this addon as the taint: logged 2026-12-17 from a refresh timer.
local function aurasReadable()
    return not C_Secrets.ShouldAurasBeSecret()
end

-- A unit's helpful auras keyed by localized name: name -> { mine = cast by the player, expires =
-- GetTime() it ends (0: never), duration }. A secret (unreadable) or missing sourceUnit counts as
-- the player's own; unreadable times as lasting. Auras with unreadable names are skipped, so the
-- table is empty when auras cannot be read. Second value: whether every aura could be read; when
-- not, one that isn't in the table may still be on.
local function buffs(unit)
    unit = unit or "player"
    local found = {}
    if not aurasReadable() then return found, false end
    local complete = true
    for i = 1, 255 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
        if not ok then return found, false end
        if not aura then break end
        if not Kit.IsText(aura.name) then complete = false end
        if Kit.IsText(aura.name) then
            local source = aura.sourceUnit
            local mine = not Kit.IsReadable(source) or source == nil or source == "player"
            local entry = found[aura.name] or {}
            entry.mine = entry.mine or mine
            local expires, duration = aura.expirationTime, aura.duration
            if Kit.IsNumber(expires) and Kit.IsNumber(duration) and expires > 0 then
                if not entry.expires or entry.expires == 0 or expires > entry.expires then
                    entry.expires, entry.duration = expires, duration
                end
            else
                entry.expires, entry.duration = 0, 0
            end
            found[aura.name] = entry
        end
    end
    return found, complete
end

-- The aura in `have` that satisfies a buff: one of `spells` (yours only when `mine`), else one of
-- `stronger` from anyone. Nil when none is on.
local function holding(have, spells, stronger, mine)
    for _, id in ipairs(spells) do
        local found = spellName(id) and have[spellName(id)]
        if found and (found.mine or not mine) then return found end
    end
    for _, id in ipairs(stronger or {}) do
        local found = spellName(id) and have[spellName(id)]
        if found then return found end
    end
end

local function itemLevel(id)
    local level = select(4, C_Item.GetItemInfo(id))
    return Kit.IsNumber(level) and level or 0
end

-- Seconds left on an aura that runs out, nil for one that lasts.
local function timeLeft(entry)
    if entry and entry.expires and entry.expires > 0 then return entry.expires - GetTime() end
end

-- A row for something running out: its minutes left (at least 1) in the corner and the title, and
-- the seconds until that number changes (`turns`; no event tells).
local function withTimeLeft(row, seconds)
    row.turns = seconds > 0 and seconds % 60 + 0.1 or nil
    row.left = math.max(1, math.ceil(seconds / 60))
    row.title = L.BUFFREM_LEFT:format(row.title, row.left)
    return row
end

-- Of the carried, usable items that `fits` accepts, `last` if it is one, else the highest item
-- level (ties: higher ID). Item level may be 0 until item info is cached; that only affects order.
local function bestCarried(ids, fits, last)
    local best, bestLevel
    for _, id in ipairs(ids) do
        if fits(id) and C_Item.GetItemCount(id) > 0 and C_Item.IsUsableItem(id) ~= false then
            if id == last then return id end
            local level = itemLevel(id)
            if not best or level > bestLevel or (level == bestLevel and id > best) then
                best, bestLevel = id, level
            end
        end
    end
    return best
end

-- Weapons -------------------------------------------------------------------------------------------

-- Kind of melee weapon in the slot: "sharp", "blunt" or "other", and its subclass. Nil for an empty slot, a
-- non-weapon (shield, held-in-off-hand) or a ranged weapon.
local function weaponKind(slot)
    local id = GetInventoryItemID("player", slot)
    if not id then return nil end
    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(id)
    if classID ~= Enum.ItemClass.Weapon or RANGED[subclassID] then return nil end
    return SHARP[subclassID] and "sharp" or BLUNT[subclassID] and "blunt" or "other", subclassID
end

-- Item to apply to the weapon in `slot`: the item last applied to that slot if still carried,
-- otherwise the best carried one that fits (bestCarried). Nil if none is carried.
local ITEM_IDS = {}
for _, items in ipairs({ ITEMS, SCROLLS }) do
    for id in pairs(items) do ITEM_IDS[#ITEM_IDS + 1] = id end
end
local function itemFor(slot, kind, subclass)
    local last = module.db[slot == MAINHAND and "lastMain" or "lastOff"]
    return bestCarried(ITEM_IDS, function(id)
        if SCROLLS[id] then return playerClass == "MAGE" and SCROLLS[id] == subclass end
        local goes = ITEMS[id]
        return goes == "any" or goes == kind or (goes == "main" and slot == MAINHAND)
    end, last)
end

-- First known spell: `last` if the player still knows it, otherwise the first known in `list`.
local function firstKnown(list, last)
    if last and last > 0 and C_SpellBook.IsSpellKnown(last) then return last end
    for _, id in ipairs(list) do
        if C_SpellBook.IsSpellKnown(id) then return id end
    end
end

local function hasShard() return C_Item.GetItemCount(SOUL_SHARD) > 0 end

-- The spell for a new weapon stone: the kind made last, else a Spellstone, else a Firestone. Nil
-- without a Soul Shard, or where the stones setting says no.
local function weaponStone()
    if playerClass ~= "WARLOCK" or not where(module.db.stones) or not hasShard() then return nil end
    local fire = module.db.lastStone == MAKE_FIRESTONE[#MAKE_FIRESTONE]
    return firstKnown(fire and MAKE_FIRESTONE or MAKE_SPELLSTONE) or firstKnown(fire and MAKE_SPELLSTONE or MAKE_FIRESTONE)
end

-- Weapon buff state for the slot: whether it needs one (missing, or within the "soon" threshold),
-- and the seconds left when it has one (to show, and to schedule the next check).
-- C_PaperDollInfo's enchant info is nil without one; its time is in milliseconds. Secret values are treated as "fine" to avoid false reminders.
local function weaponNeed(slot)
    local info = C_PaperDollInfo.GetTemporaryEnchantmentInfo(slot)
    if not Kit.IsReadable(info) then return false, nil end
    if not info then return true, nil end
    local expires, ends = info.remainingTimeMs, info.hasExpirationTime
    if not Kit.IsReadable(expires) or not Kit.IsReadable(ends) then return false, nil end
    local left = ends ~= false and Kit.IsNumber(expires) and expires / 1000 or math.huge
    return left <= module.db.soon * 60, left
end

-- The row for one weapon slot whose buff is missing (left nil) or running out (seconds left):
-- a Shaman's imbue on the main hand, else a carried item, else a Warlock's new weapon stone. Nil when there is nothing to put on:
-- only actionable rows show.
local function weaponRow(slot, kind, subclass, left)
    local title = slot == MAINHAND and L.BUFFREM_MAINHAND or L.BUFFREM_OFFHAND
    local row = { key = "weapon" .. slot, slot = slot, title = title, label = title }
    if left then withTimeLeft(row, left) end
    local imbue = playerClass == "SHAMAN" and slot == MAINHAND and firstKnown(IMBUES, module.db.lastImbue)
    if imbue then
        row.spell, row.icon, row.text = imbue, C_Spell.GetSpellTexture(imbue), spellName(imbue)
        return row
    end
    local item = itemFor(slot, kind, subclass)
    local make = not item and slot == MAINHAND and weaponStone()
    if make then
        row.spell, row.icon, row.text = make, C_Spell.GetSpellTexture(make), spellName(make)
        row.hint, row.click = L.BUFFREM_STONE_WEAPON, L.BUFFREM_STONE_MAKE_CLICK
        return row
    end
    if not item then return nil end
    row.item, row.icon = item, C_Item.GetItemIconByID(item)
    row.text = C_Item.GetItemNameByID(item) or L.BUFFREM_ITEM
    return row
end

-- Appends weapon rows to `list` and returns seconds until the earliest weapon buff crosses the
-- "soon" threshold (math.huge if none), since no event fires when a buff merely runs low.
-- Shamans get an imbue for the main hand; everyone else gets a carried item.
local function weaponRows(list)
    local nextLook = math.huge
    for _, slot in ipairs({ MAINHAND, OFFHAND }) do
        local kind, subclass = weaponKind(slot)
        if kind then
            local need, left = weaponNeed(slot)
            if left and not need then nextLook = math.min(nextLook, left - module.db.soon * 60) end
            local row = need and weaponRow(slot, kind, subclass, left)
            if row then list[#list + 1] = row end
        end
    end
    return nextLook
end

-- Well Fed and class buffs --------------------------------------------------------------------------

local function hasAura(id)
    if not aurasReadable() then return false end
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
    return ok and aura ~= nil
end

-- Elixirs and flasks --------------------------------------------------------------------------------

local drinkOn = {}          -- spell -> its buff was on when last looked at
local lastDrink, lastDrinkAt -- the spell of the elixir drunk last, and when (GetTime)

-- An elixir or flask was drunk: remembered for DRUNK_KEEP; a flask takes the place of any other.
local function onDrink(spell)
    local drunk = module.db.drunk
    if IS_FLASK[spell] then
        for other in pairs(drunk) do
            if IS_FLASK[other] then drunk[other] = nil end
        end
    end
    drunk[spell] = GetServerTime()
    lastDrink, lastDrinkAt = spell, GetTime()
end

-- One row per remembered elixir whose buff is missing or under the "soon" minutes, with another in the
-- bags. One whose buff went just as you drank another was replaced by it (a stronger one of its
-- kind), and is forgotten. Returns seconds until the next one crosses "soon".
local function elixirRows(list)
    local drunk, soon, nextLook = module.db.drunk, module.db.soon * 60, math.huge
    local spells = {}
    for spell, at in pairs(drunk) do
        if GetServerTime() - at > DRUNK_KEEP then drunk[spell] = nil else spells[#spells + 1] = spell end
    end
    table.sort(spells)
    for _, spell in ipairs(spells) do
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spell)
        if not ok then return math.huge end
        local expires, duration = aura and aura.expirationTime, aura and aura.duration
        local left = Kit.IsNumber(expires) and expires > 0 and expires - GetTime() or nil
        local replaced = not aura and drinkOn[spell] and lastDrink ~= spell and lastDrinkAt
            and GetTime() - lastDrinkAt < 3
        drinkOn[spell] = aura ~= nil
        if replaced then
            drunk[spell] = nil
        elseif aura and not (left and left <= soon) then
            if left then nextLook = math.min(nextLook, left - soon) end
        else
            for _, id in ipairs(DRINKS[spell] or {}) do
                if C_Item.GetItemCount(id) > 0 then
                    local row = { key = "elixir" .. spell, item = id, icon = C_Item.GetItemIconByID(id),
                        title = L.BUFFREM_ELIXIR, label = L.BUFFREM_ELIXIR,
                        text = C_Item.GetItemNameByID(id) or L.BUFFREM_ITEM, click = L.BUFFREM_ELIXIR_CLICK }
                    if left then
                        withTimeLeft(row, left)
                        if Kit.IsNumber(duration) then row.sweep = { expires - duration, duration } end
                    end
                    list[#list + 1] = row
                    break
                end
            end
        end
    end
    return nextLook
end

-- The experience food in the bags to offer: usable, the highest item level (ties: higher ID).
-- Kept until the bags change or the player levels (a food's level can make it usable): asking for
-- the count of each of ~120 foods took ~1 ms a refresh (/fgb profile, 2026-12-18).
local foodKnown, foodBest = false, nil
local campBags -- camp things in the bags: { kits, objects }, kept as long
local function forgetFood() foodKnown, campBags = false, nil end

local function any() return true end
local function xpFood()
    if not foodKnown then foodKnown, foodBest = true, bestCarried(XP_FOODS, any) end
    return foodBest
end

-- Not Well Fed; or (`xp`, while leveling) Well Fed from food without the experience bonus. While
-- leveling, a click eats the experience food in the bags, if there is one. `outside`: shown only for
-- the experience (where the Well Fed setting doesn't apply), so only with such food to eat.
local function foodRow(list, have, xp, outside)
    local fed, eating = spellName(WELL_FED), spellName(EATING)
    if not fed or (eating and have[eating]) then return end
    local plain = false
    if have[fed] then
        if not xp then return end
        for _, id in ipairs(XP_FED) do
            if hasAura(id) then return end
        end
        plain = true
    end
    local row = { key = "food", last = true, title = fed, label = L.BUFFREM_FOOD_SHORT, text = L.BUFFREM_EAT,
        icon = C_Spell.GetSpellTexture(WELL_FED) }
    if plain then row.title, row.text = L.BUFFREM_NO_XP, L.BUFFREM_EAT_XP end
    local food = xp and xpFood()
    if food then
        row.item, row.icon = food, C_Item.GetItemIconByID(food)
        row.text = C_Item.GetItemNameByID(food) or L.BUFFREM_ITEM
    elseif plain or outside then
        return -- nothing in the bags to fix it with: no reminder
    end
    list[#list + 1] = row
end

-- Seconds until an item can be used again (at least 1 while the game reports a cooldown), 0 when it
-- can be now.
local function cooldownLeft(id)
    local start, duration = C_Item.GetItemCooldown(id)
    if Kit.IsNumber(start) and Kit.IsNumber(duration) and start > 0 and duration > 1.5 then
        return math.max(1, start + duration - GetTime())
    end
    return 0
end

-- Well-Rested missing or running out, the Cozy Sleeping Bag in the bags and ready, outdoors.
-- Returns seconds until something changes (the buff crosses "soon", the bag's cooldown ends).
local function sleepRow(list, have)
    if C_Item.GetItemCount(SLEEPING_BAG) == 0 or IsInInstance() then return math.huge end
    local name = spellName(WELL_RESTED)
    local left = name and timeLeft(have[name])
    local soon = module.db.soon * 60
    if name and have[name] and not (left and left <= soon) then
        return left and left - soon or math.huge
    end
    local wait = cooldownLeft(SLEEPING_BAG)
    if wait > 0 then return wait end
    local row = { key = "sleep", item = SLEEPING_BAG, icon = C_Item.GetItemIconByID(SLEEPING_BAG),
        clickOnly = true, title = name or L.BUFFREM_SLEEP, label = L.BUFFREM_SLEEP, text = L.BUFFREM_SLEEP_HINT,
        hint = L.BUFFREM_SLEEP_HINT }
    if left then withTimeLeft(row, left) end
    list[#list + 1] = row
    return math.huge
end

local function campCarried()
    if campBags then return campBags end
    campBags = { kits = {}, objects = {} }
    local function add(list, id)
        if C_Item.GetItemCount(id) > 0 then list[#list + 1] = id end
    end
    for _, id in ipairs(CAMP_KITS) do add(campBags.kits, id) end
    for id in pairs(CAMP_OBJECTS) do add(campBags.objects, id) end
    local mana = UnitPowerMax("player", Enum.PowerType.Mana)
    if Kit.IsNumber(mana) and mana > 0 then
        for id in pairs(MANA_CAMP) do add(campBags.objects, id) end
    end
    return campBags
end

-- Camp Benefits missing or running out: the next step of your own camp, when there is one to take.
-- Someone else's fire alone shows nothing: whether it has objects can't be told. Outdoors, away from
-- inns and cities. Returns seconds until something changes with no event.
local function campRow(list, have)
    if IsInInstance() or IsResting() then return math.huge end
    local name, sitting, nearby = spellName(CAMP_BENEFITS), spellName(BY_THE_FIRE), spellName(FIRE_NEARBY)
    if not (name and sitting and nearby) or have[sitting] then return math.huge end
    local left, soon = timeLeft(have[name]), module.db.soon * 60
    if have[name] and not (left and left <= soon) then return left and left - soon or math.huge end
    local row = { key = "camp", clickOnly = true, title = name, label = L.BUFFREM_CAMP, text = name }
    local fire, nextLook = have[nearby] ~= nil, math.huge
    if fire and campUntil > GetTime() then
        row.spell, row.icon, row.macro = BY_THE_FIRE, C_Spell.GetSpellTexture(BY_THE_FIRE), "/sit"
        row.hint, row.click = L.BUFFREM_CAMP_SIT, L.BUFFREM_CAMP_SIT_CLICK
        nextLook = campUntil - GetTime()
    else
        local bags = campCarried()
        -- Away from a fire an object may not count as usable, so that is asked only by one.
        local object
        for _, id in ipairs(bags.objects) do
            if (not fire or C_Item.IsUsableItem(id) ~= false)
                and (not object or itemLevel(id) > itemLevel(object)
                    or (itemLevel(id) == itemLevel(object) and id > object)) then
                object = id
            end
        end
        local kit = not fire and bestCarried(bags.kits, any)
        if not object or not (fire or kit) then return math.huge end
        local wait = math.max(cooldownLeft(object), kit and cooldownLeft(kit) or 0)
        if wait > 0 then return wait end
        row.item = kit or object
        row.icon = C_Item.GetItemIconByID(row.item)
        row.hint = kit and L.BUFFREM_CAMP_FIRE:format(C_Item.GetItemNameByID(object) or L.BUFFREM_ITEM)
            or L.BUFFREM_CAMP_OBJECT
        row.click = L.BUFFREM_CAMP_PLACE_CLICK
    end
    if left then withTimeLeft(row, left) end
    list[#list + 1] = row
    return nextLook
end

-- One row per CLASS group with nothing of it on, or (`timed`) under the "soon" minutes; offers
-- the remembered or first known spell. Returns seconds until the next one crosses "soon".
local function classRows(list, have)
    local nextLook = math.huge
    local soon = module.db.soon * 60
    for _, group in ipairs(CLASS[playerClass] or {}) do
        if group.option == nil or module.db[group.option] then
            local on = holding(have, group.spells, group.stronger, group.mine)
            local left = group.timed and timeLeft(on)
            local low = left and left <= soon
            if left and not low then nextLook = math.min(nextLook, left - soon) end
            local cast = (not on or low) and firstKnown(group.spells, group.last and module.db[group.last])
            if cast then
                -- On you, whoever is targeted: without a unit a Fortitude goes to a friendly target.
                local row = { key = group.key, spell = cast, unit = "player", icon = C_Spell.GetSpellTexture(cast),
                    title = group.label or spellName(cast), label = group.short or group.label,
                    text = spellName(cast) }
                if low then
                    withTimeLeft(row, left)
                    row.sweep = { on.expires - on.duration, on.duration }
                end
                list[#list + 1] = row
            end
        end
    end
    return nextLook
end

-- Your own reminders -------------------------------------------------------------------------------

local MAX_OWN = 8
local tried = {} -- row key -> GetTime() you clicked an own reminder's icon (or the key did)
local ownRanks   -- the spellbook's names, read when first needed; nil after SPELLS_CHANGED

local function ownKey(entry) return entry.item and "ownitem" .. entry.item or "ownspell" .. entry.spell end

-- The name of the buff an own reminder gives and, for an item, its spell's ID. Nil while unknown.
local function ownGives(entry)
    if entry.spell then return spellName(entry.spell) end
    local name, id = C_Item.GetItemSpell(entry.item)
    if Kit.IsText(name, true) then return name, id end
end

-- The group of class buffs a spell is in, by name, or nil.
local function classGroup(name)
    for _, group in ipairs(CLASS[playerClass] or {}) do
        for _, spell in ipairs(group.spells) do
            if spellName(spell) == name then return group end
        end
    end
end

-- The buff itself if it is on: by name, by an item's spell ID (an elixir's buff may have another
-- name), or a class buff's stronger version (Gift of the Wild for Mark of the Wild).
local function ownBuff(have, name, id)
    if have[name] then return have[name] end
    if id then
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
        if ok and aura then
            return { expires = Kit.IsNumber(aura.expirationTime) and aura.expirationTime or 0,
                duration = Kit.IsNumber(aura.duration) and aura.duration or 0 }
        end
        return nil
    end
    local group = classGroup(name)
    return group and group.stronger and holding(have, {}, group.stronger) or nil
end

-- When the class reminder asks for any of a kind (an aspect, a Blessing) and you picked one of them, its
-- icon casts your pick: one icon, not two. The first of several picks wins. True when it does.
local function pickForClass(list, name, spell)
    local group = classGroup(name)
    for _, row in ipairs(list) do
        if group and row.key == group.key then
            if not row.picked then
                row.picked, row.spell, row.text, row.icon = true, spell, name, C_Spell.GetSpellTexture(spell)
            end
            return true
        end
    end
    return false
end

-- Seconds until a spell is ready, 0 when it is (the global cooldown doesn't count) or can't be read.
local function spellWait(id)
    local info = C_Spell.GetSpellCooldown(id)
    if info and Kit.IsNumber(info.startTime) and Kit.IsNumber(info.duration) and info.startTime > 0
        and info.duration > 1.5 then
        return math.max(1, info.startTime + info.duration - GetTime())
    end
    return 0
end

-- Known now, also when a higher rank took the picked one's place.
local function ownKnown(id, name)
    if C_SpellBook.IsSpellKnown(id) then return true end
    ownRanks = ownRanks or Kit.SpellbookRanks()
    return ownRanks[name] ~= nil
end

-- One row per own reminder whose buff is missing or running out and that can be used right now, unless
-- a row already in `list` offers the same. A buff shorter than twice the "soon" minutes only shows once
-- it is gone. Returns seconds until something changes.
local function ownRows(list, have)
    local nextLook, soon = math.huge, module.db.soon * 60
    local offered = {}
    for _, row in ipairs(list) do
        if row.item then offered["item" .. row.item] = true end
        if row.spell and (not row.unit or row.unit == "player") then offered[spellName(row.spell) or ""] = true end
    end
    for _, entry in ipairs(module.db.own) do
        local item, spell = entry.item, entry.spell
        local name, id = ownGives(entry)
        local usable = name and (item and C_Item.GetItemCount(item) > 0 or spell and ownKnown(spell, name))
        if usable then
            local on = ownBuff(have, name, id)
            local left = on and on.duration > soon * 2 and timeLeft(on) or nil
            if on and not (left and left <= soon) then
                if left then nextLook = math.min(nextLook, left - soon) end
            else
                local wait = item and cooldownLeft(item) or spell and spellWait(spell) or 0
                if wait > 0 then
                    nextLook = math.min(nextLook, wait)
                elseif not (spell and pickForClass(list, name, spell)) and not offered[item and "item" .. item or name] then
                    local row = { key = ownKey(entry), own = true, item = item, spell = spell,
                        unit = spell and "player" or nil, title = L.BUFFREM_OWN_ROW, label = L.BUFFREM_OWN_ROW,
                        icon = item and C_Item.GetItemIconByID(item) or spell and C_Spell.GetSpellTexture(spell),
                        text = item and C_Item.GetItemNameByID(item) or name }
                    if left then
                        withTimeLeft(row, left)
                        row.sweep = { on.expires - on.duration, on.duration }
                    end
                    list[#list + 1] = row
                end
            end
        end
    end
    return nextLook
end

local Own = {} -- shared below as Needs.*

function Own.List() return module.db.own end

function Own.Remove(entry)
    for i, other in ipairs(module.db.own) do
        if other == entry then
            table.remove(module.db.own, i)
            Own.Changed()
            return
        end
    end
end

-- Whether a picked spell or item can give a buff to look for. Food and drink are left out: the buff of
-- their name ends with the meal (Well Fed has its own reminder). So is what must be worn to be used.
local function canRemind(kind, id)
    if kind == "spell" then
        return spellName(id) ~= nil and not C_Spell.IsSpellPassive(id)
            and (not C_Spell.IsSpellHarmful(id) or C_Spell.IsSpellHelpful(id))
    end
    local name = ownGives({ item = id })
    local equipLoc = select(4, C_Item.GetItemInfoInstant(id))
    return name ~= nil and name ~= spellName(EATING) and name ~= spellName(DRINKING)
        and (equipLoc == nil or equipLoc == "" or equipLoc == "INVTYPE_NON_EQUIP_IGNORE")
end

---Adds a spell or item ("spell"/"item", ID). False and the reason to show when it can't.
function Own.Add(kind, id)
    local own = module.db.own
    if not Kit.IsNumber(id) or not canRemind(kind, id) then return false, L.BUFFREM_OWN_NO_BUFF end
    local entry = { [kind] = id }
    local name = kind == "spell" and spellName(id)
    for _, other in ipairs(own) do
        if ownKey(other) == ownKey(entry) or name and other.spell and spellName(other.spell) == name then
            return false, L.BUFFREM_OWN_TWICE
        end
    end
    if #own >= MAX_OWN then return false, L.BUFFREM_OWN_FULL:format(MAX_OWN) end
    own[#own + 1] = entry
    Own.Changed()
    return true
end

-- An own reminder's icon was clicked and its spell went off: with no buff to see a moment later it
-- gives none (a healing potion) and would be asked for forever, so it is taken out. Only after our own
-- click, which casts on you: a spell you cast on a friend leaves no buff on you either.
local OWN_CLICK, OWN_LOOK = 15, 3 -- seconds from the click to the cast's end; from there to the buff
local function onOwnCast(spellID)
    for _, entry in ipairs(module.db.own) do
        local key, name, id = ownKey(entry), ownGives(entry)
        local clicked = tried[key]
        if clicked and name and (spellID == id or entry.spell and spellName(spellID) == name) then
            tried[key] = nil
            if GetTime() - clicked <= OWN_CLICK then
                Kit.After(module, OWN_LOOK, function()
                    if InCombatLockdown() or UnitIsDeadOrGhost("player") then return end
                    local have, complete = buffs()
                    if not complete or ownBuff(have, name, id) then return end
                    module:Print(L.BUFFREM_OWN_REMOVED:format(Kit.Gold(name)))
                    Own.Remove(entry)
                end)
            end
        end
    end
end

-- Whether a unit API answers a readable true; a secret value counts as false.
local function yes(fn, ...)
    local value = fn(...)
    return Kit.IsReadable(value) and value == true
end

-- Pets ---------------------------------------------------------------------------------------------

-- What the game says when a pet spell is refused (GlobalStrings) and what that tells about the pet.
-- It is the only word on a pet that died unseen: before a /reload or login, or out of sight.
local REFUSALS = {
    PETTAME_DEAD = "dead", -- "Your pet is dead. Use Revive Pet"
    ERR_PET_SPELL_DEAD = "dead",
    SPELL_FAILED_CUSTOM_ERROR_63 = "dead",
    PETTAME_NOTDEAD = "alive",
    PETTAME_NOPETAVAILABLE = "none", -- "You do not have a pet to summon"
}

-- Whether a pet is out and alive. Also keeps what is known of it (petDead, noPet), which only a
-- clear answer changes.
local function petAlive()
    if not yes(UnitExists, "pet") then return false end
    noPet = false
    local dead = UnitIsDead("pet")
    if not Kit.IsReadable(dead) then return true end -- can't tell: no reminder
    dead = dead and true or false
    if module.db.petDead ~= dead then module.db.petDead = dead end
    return not dead
end

-- Pet events: looked at right away, also in combat, since the body may be gone by the next look.
-- Whether the pet died or came back to life.
local function onPet()
    local before = module.db.petDead
    petAlive()
    return module.db.petDead ~= before
end

-- UI_ERROR_MESSAGE (errorType, message): whether it told something new about a Hunter's pet.
local function onPetError(_, _, message)
    if playerClass ~= "HUNTER" or not Kit.IsText(message, true) then return false end
    for name, state in pairs(REFUSALS) do
        if message == _G[name] then
            local dead, none = state == "dead", state == "none"
            if module.db.petDead == dead and noPet == none then return false end
            module.db.petDead, noPet = dead, none
            return true
        end
    end
    return false
end

-- The demon to summon: the last one, else the first known; without a Soul Shard only the Imp. Never
-- one of `except`.
local function demon(except)
    local list, last = {}, nil
    for _, id in ipairs(hasShard() and DEMONS or { IMP }) do
        if not except[id] then
            list[#list + 1] = id
            if id == module.db.lastDemon then last = id end
        end
    end
    return firstKnown(list, last)
end

-- The demons whose sacrifice is on the Warlock now; nil without one.
local function sacrificed()
    for id, demons in pairs(SACRIFICED) do
        if hasAura(id) then return demons end
    end
end

local function petRow(list)
    if petAlive() then return end
    local spell
    local revive = playerClass == "HUNTER" and module.db.petDead
    if playerClass == "WARLOCK" then
        local gone = sacrificed()
        if not gone or C_SpellBook.IsSpellKnown(DEMONIC_PACT) then spell = demon(gone or {}) end
    elseif not noPet then
        spell = firstKnown({ revive and REVIVE_PET or CALL_PET })
    end
    if not spell then return end
    list[#list + 1] = { key = "pet", spell = spell, icon = C_Spell.GetSpellTexture(spell),
        title = spellName(spell), label = revive and L.BUFFREM_REVIVE or L.BUFFREM_PET_SHORT,
        text = spellName(spell) }
end

-- Warlock stones --------------------------------------------------------------------------------------

-- A Healthstone (anyone's) and a Soulstone to make when none is carried, and a carried Soulstone to
-- put on someone while its cooldown is over: your target if that is someone in your group, else you.
-- The cooldown is as long as the stored soul, so one that is ready has nobody. Returns seconds until
-- it is, as no event tells.
local function stoneRows(list)
    local function make(key, spells)
        local spell = hasShard() and firstKnown(spells)
        if not spell then return end
        list[#list + 1] = { key = key, spell = spell, icon = C_Spell.GetSpellTexture(spell), title = spellName(spell),
            label = L.BUFFREM_STONES, text = spellName(spell), click = L.BUFFREM_STONE_MAKE_CLICK }
    end
    local function carried(ids)
        for _, id in ipairs(ids) do
            if C_Item.GetItemCount(id) > 0 then return id end
        end
    end
    if not carried(HEALTHSTONES) then make("healthstone", MAKE_HEALTHSTONE) end
    local stone, wait = carried(SOULSTONES), 0
    for _, id in ipairs(SOULSTONES) do wait = math.max(wait, cooldownLeft(id)) end
    if wait > 0 then return wait end
    if not stone then
        make("soulstone", MAKE_SOULSTONE)
        return math.huge
    end
    local name = C_Item.GetItemNameByID(stone) or L.BUFFREM_ITEM
    list[#list + 1] = { key = "soulstone", item = stone, icon = C_Item.GetItemIconByID(stone), title = L.BUFFREM_SOULSTONE_READY,
        clickOnly = true, label = L.BUFFREM_STONES, text = name, hint = L.BUFFREM_SOULSTONE_HINT, click = L.BUFFREM_SOULSTONE_CLICK,
        macro = "/use [@target,raid,nodead][@player] item:" .. stone }
    return math.huge
end

-- Mage: the best mana gem you know to make, while you carry none of any kind.
local function gemRow(list)
    for _, id in ipairs(GEMS) do
        if C_Item.GetItemCount(id) > 0 then return end
    end
    local spell = firstKnown(MAKE_GEM)
    if not spell then return end
    list[#list + 1] = { key = "gem", spell = spell, icon = C_Spell.GetSpellTexture(spell), title = L.BUFFREM_GEM_ROW,
        label = L.BUFFREM_GEM, text = spellName(spell), click = L.BUFFREM_STONE_MAKE_CLICK }
end

-- Whether the pet casts Growl by itself; nil when it has none or the game doesn't say.
-- C_Spell.GetSpellAutoCast answers nothing for a spell it doesn't find, so the pet bar is asked too.
local function growlOn(name)
    local allowed, on = C_Spell.GetSpellAutoCast(name)
    if Kit.IsReadable(allowed) and Kit.IsReadable(on) and allowed then return on == true end
    for i = 1, NUM_PET_ACTION_SLOTS do
        local _, _, isToken, _, can, auto, spellID = GetPetActionInfo(i)
        if Kit.IsReadable(isToken) and not isToken and Kit.IsNumber(spellID) and spellName(spellID) == name
            and Kit.IsReadable(can) and Kit.IsReadable(auto) and can then
            return auto == true
        end
    end
end

-- In a dungeon or raid with a group: Growl on autocast, off with a click. Outside again: back on
-- with a click, if it was on in there. A player who always keeps it off is never told anything.
local function growlRow(list)
    local name = spellName(GROWL)
    if not name or not petAlive() then return end
    local on = growlOn(name)
    if on == nil then return end
    local inside, kind = IsInInstance() -- not where(): a ready check outside is no dungeon
    local dungeon = inside and (kind == "party" or kind == "raid") and IsInGroup()
    local back = module.db.growlBack
    if on and dungeon and not back then module.db.growlBack = true end
    if on and not inside and back then module.db.growlBack = false end
    local row = { key = "growl", spell = GROWL, icon = C_Spell.GetSpellTexture(GROWL), label = name, text = name }
    if on and dungeon then
        row.title, row.click, row.warn = L.BUFFREM_DUNGEON_ROW:format(name), L.BUFFREM_GROWL_OFF, true
        row.macro = "/petautocastoff " .. name
    elseif not on and not inside and back then
        row.title, row.click = L.BUFFREM_GROWL_STILL_OFF:format(name), L.BUFFREM_GROWL_ON
        row.macro = "/petautocaston " .. name
    else
        return
    end
    list[#list + 1] = row
end

-- Defensive Stance (Warrior) ---------------------------------------------------------------------------

local DEFENSIVE_STANCE, DEFENSIVE_FORM = 71, 18 -- the spell; GetShapeshiftFormID's answer in it

-- Whether you tank: your group role, or a shield on your arm while no role is set.
local function tanks()
    local role = UnitGroupRolesAssigned("player")
    if not Kit.IsText(role) then return false end
    if role ~= "NONE" then return role == "TANK" end
    local id = GetInventoryItemID("player", OFFHAND)
    if not id then return false end
    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(id)
    return classID == Enum.ItemClass.Armor and subclassID == Enum.ItemArmorSubclass.Shield
end

-- In a dungeon or raid with a group, tanking in another stance.
local function stanceRow(list)
    local inside, kind = IsInInstance()
    if not (inside and (kind == "party" or kind == "raid") and IsInGroup()) then return end
    if not C_SpellBook.IsSpellKnown(DEFENSIVE_STANCE) or not tanks() then return end
    local form, name = GetShapeshiftFormID(), spellName(DEFENSIVE_STANCE)
    if not name or not Kit.IsReadable(form) or form == DEFENSIVE_FORM then return end
    list[#list + 1] = { key = "stance", spell = DEFENSIVE_STANCE, icon = C_Spell.GetSpellTexture(DEFENSIVE_STANCE),
        title = L.BUFFREM_STANCE_ROW:format(name), label = name, text = name, warn = true }
end

-- Group buffs --------------------------------------------------------------------------------------

-- Who else is in your group: party1-4, or in a raid those of your subgroup (`all`: of the whole raid).
local function groupUnits(all)
    local units = {}
    if IsInRaid() then
        local mine
        for i = 1, 40 do
            local name, _, subgroup = GetRaidRosterInfo(i)
            if name and yes(UnitIsUnit, "raid" .. i, "player") then mine = subgroup end
        end
        for i = 1, 40 do
            local name, _, subgroup = GetRaidRosterInfo(i)
            if name and (all or subgroup == mine) and not yes(UnitIsUnit, "raid" .. i, "player") then
                units[#units + 1] = "raid" .. i
            end
        end
    elseif IsInGroup() then
        for i = 1, 4 do
            if yes(UnitExists, "party" .. i) then units[#units + 1] = "party" .. i end
        end
    end
    return units
end

-- Whether helping `unit` would flag you for PvP: they are flagged and you aren't. Outdoors only: in a
-- dungeon there is nobody to fight.
local function wouldFlag(unit)
    return not IsInInstance() and yes(UnitIsPVP, unit) and not yes(UnitIsPVP, "player")
end

-- Whether `unit` can take this buff from you now: there, alive, in reach, of the right kind.
local function canTake(unit, buff, name)
    if not (yes(UnitIsConnected, unit) and yes(UnitIsVisible, unit)) or yes(UnitIsDeadOrGhost, unit) then return false end
    if wouldFlag(unit) then return false end
    if buff.who == "mana" then
        local power = UnitPowerType(unit)
        if not (Kit.IsNumber(power) and power == Enum.PowerType.Mana) then return false end
    end
    return yes(C_Spell.IsSpellInRange, name, unit)
end

-- One row per GROUP buff some group member lacks (or has under "soon"): cast on the first of them,
-- with how many there are. Nothing while their auras can't be read.
local function groupRows(list)
    local units = groupUnits()
    if #units == 0 then return end
    local soon = module.db.soon * 60
    local seen, known = {}, {}
    for _, buff in ipairs(GROUP[playerClass] or {}) do
        local name = C_SpellBook.IsSpellKnown(buff.spell) and spellName(buff.spell)
        if name then
            local first, count = nil, 0
            for _, unit in ipairs(units) do
                if not seen[unit] then seen[unit], known[unit] = buffs(unit) end
                local on = holding(seen[unit], { buff.spell }, buff.stronger, false)
                local left = timeLeft(on)
                if ((not on and known[unit]) or (left and left <= soon)) and canTake(unit, buff, name) then
                    count = count + 1
                    first = first or unit
                end
            end
            if first then
                local who = UnitName(first)
                list[#list + 1] = { key = buff.key, spell = buff.spell, unit = first, count = count,
                    icon = C_Spell.GetSpellTexture(buff.spell), label = buff.label, text = name,
                    title = count > 1 and L.BUFFREM_GROUP_MANY:format(who or "", count - 1)
                        or L.BUFFREM_GROUP_ONE:format(who or "") }
            end
        end
    end
end

-- Paladin: who in the group has your Oath of Light, and its aura; true instead when it can't be told: whoever
-- had it last is out of sight, and it still lasts.
local function oathHolder(units, name)
    local db, unsure = module.db, nil
    -- The last one first: while they have it nobody else's auras are read (a raid has many).
    local order = {}
    for _, unit in ipairs(units) do
        local guid = UnitGUID(unit)
        if Kit.IsText(guid) and guid == db.oathOn then table.insert(order, 1, unit) else order[#order + 1] = unit end
    end
    for _, unit in ipairs(order) do
        local have, complete = buffs(unit)
        local on, guid = have[name], UnitGUID(unit)
        if on and on.mine then
            if Kit.IsText(guid) then
                db.oathOn = guid
                db.oathUntil = GetServerTime() + math.floor(timeLeft(on) or 3600)
            end
            return unit, on
        end
        local seen = complete and (unit == "player" or yes(UnitIsConnected, unit) and yes(UnitIsVisible, unit))
        if not seen and Kit.IsText(guid) and guid == db.oathOn and GetServerTime() < db.oathUntil then unsure = true end
    end
    return unsure
end

-- Your Oath of Light is on nobody in the group, or running out: one row, on who has it, the member you
-- target, or a tank. Never while someone has it: moving it is the player's choice. Returns seconds until
-- it crosses "soon".
local function oathRow(list)
    local name = spellName(OATH)
    if not name or not ownKnown(OATH, name) then return math.huge end
    local units, soon = groupUnits(true), module.db.soon * 60
    table.insert(units, 1, "player")
    local holder, on = oathHolder(units, name)
    if holder == true then return math.huge end
    local left = timeLeft(on)
    if holder and not (left and left <= soon) then return left and left - soon or math.huge end
    local function can(unit) return unit == "player" or canTake(unit, {}, name) end
    local unit = holder and can(holder) and holder
    if not holder then
        for i = 2, #units do -- not yourself
            if yes(UnitIsUnit, units[i], "target") and can(units[i]) then unit = units[i] end
        end
        for i = 2, #units do
            local role = not unit and UnitGroupRolesAssigned(units[i])
            if Kit.IsText(role) and role == "TANK" and can(units[i]) then unit = units[i] end
        end
    end
    if not unit then return math.huge end
    local row = { key = "oath", spell = OATH, unit = unit, icon = C_Spell.GetSpellTexture(OATH), label = name, text = name,
        title = holder and name or L.BUFFREM_OATH_ROW:format(name),
        click = L.BUFFREM_CAST_ON_CLICK:format(UnitName(unit) or "") }
    if holder then withTimeLeft(row, left) end
    list[#list + 1] = row
    return math.huge
end

-- The dead and what can be removed ------------------------------------------------------------------

-- Right-clicked away; a ready check shows it anyway.
local function hushed(key)
    return (dismissed[key] or 0) > GetTime() and readyUntil <= GetTime()
end

-- Whether you can help `unit` from here: you, or someone there whom helping wouldn't flag you, unless the
-- game says out of range. It may give no answer (nil), for the dead above all: then the cast will tell.
local function inReach(unit, name)
    if unit == "player" then return true end
    if not (yes(UnitIsConnected, unit) and yes(UnitIsVisible, unit) and not wouldFlag(unit)) then
        return false
    end
    local range = C_Spell.IsSpellInRange(name, unit)
    return not Kit.IsReadable(range) or range ~= false
end

local answering = {} -- GUID -> GetTime() until which your resurrection waits for their answer
local raising        -- the last one clicked: { guid, GetTime() }

-- One row for the dead: the first of them, how many there are in its corner. Not those who released
-- (their body can't be cast on), nor those with a resurrection on its way.
local function resurrectRow(list)
    local spell = RESURRECT[playerClass]
    local name = spell and spellName(spell)
    if not name or not ownKnown(spell, name) then return end
    local first, guid, count = nil, nil, 0
    for _, unit in ipairs(groupUnits(true)) do
        local id = UnitGUID(unit)
        if Kit.IsText(id) then
            if not yes(UnitIsDead, unit) or yes(UnitIsGhost, unit) or yes(UnitIsFeignDeath, unit) then
                answering[id] = nil
            elseif (answering[id] or 0) <= GetTime() and not yes(UnitHasIncomingResurrection, unit)
                and not hushed("resurrect" .. id) and inReach(unit, name) then
                count = count + 1
                if not first then first, guid = unit, id end
            end
        end
    end
    if not first then return end
    local who = UnitName(first) or ""
    list[#list + 1] = { key = "resurrect" .. guid, spell = spell, unit = first, count = count, raises = guid,
        icon = C_Spell.GetSpellTexture(spell), label = name, text = name, click = L.BUFFREM_CAST_CLICK,
        title = count > 1 and L.BUFFREM_DEAD_MANY:format(who, count - 1) or L.BUFFREM_DEAD_ONE:format(who) }
end

-- Your resurrection went off: the one it was for has it in front of them now.
local function onRaised()
    if raising and GetTime() - raising[2] < 15 then answering[raising[1]] = GetTime() + ANSWER_TIME end
    raising = nil
end

-- The debuffs on `unit` that some spell could remove: kind ("Poison", ...) -> name of one.
local function ailments(unit)
    local found = {}
    for i = 1, 255 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL")
        if not ok or not aura then break end
        if Kit.IsText(aura.dispelName, true) and Kit.IsText(aura.name) then found[aura.dispelName] = aura.name end
    end
    return found
end

-- One row per cure that you or your party need: you first. A kind an earlier cure removes is left to it.
local function cleanseRows(list)
    local units, seen, covered = groupUnits(), {}, {}
    table.insert(units, 1, "player")
    for _, cure in ipairs(CURES[playerClass] or {}) do
        local name = spellName(cure.spell)
        if name and ownKnown(cure.spell, name) then
            local first, guid, what, count = nil, nil, nil, 0
            for _, unit in ipairs(units) do
                seen[unit] = seen[unit] or ailments(unit)
                local ill
                for kind, debuff in pairs(seen[unit]) do
                    if cure[kind] and not covered[kind] then ill = debuff end
                end
                local id = ill and UnitGUID(unit)
                if Kit.IsText(id) and not yes(UnitIsDeadOrGhost, unit) and not hushed("cleanse" .. cure.spell .. id)
                    and inReach(unit, name) and not (cure.lasts and buffs(unit)[name]) then
                    count = count + 1
                    if not first then first, guid, what = unit, id, ill end
                end
            end
            for _, kind in ipairs({ "Poison", "Disease", "Curse", "Magic" }) do covered[kind] = covered[kind] or cure[kind] end
            if first then
                local who = UnitName(first) or ""
                list[#list + 1] = { key = "cleanse" .. cure.spell .. guid, spell = cure.spell, unit = first, count = count,
                    icon = C_Spell.GetSpellTexture(cure.spell), label = name, text = name, click = L.BUFFREM_CAST_CLICK,
                    title = count > 1 and L.BUFFREM_CLEANSE_MANY:format(who, count - 1) or L.BUFFREM_CLEANSE_ONE:format(who, what) }
            end
        end
    end
end

-- Aspect mistakes (Hunter) ---------------------------------------------------------------------------

-- Player's own active aspect as its rank-1 ID, or nil. Another hunter's Pack on you is ignored.
local function currentAspect(have)
    for _, id in ipairs(ASPECTS) do
        local entry = spellName(id) and have[spellName(id)]
        if entry and entry.mine then return id end
    end
end

local function hostileTarget()
    return yes(UnitExists, "target") and yes(UnitCanAttack, "player", "target")
        and not yes(UnitIsDeadOrGhost, "target")
end

-- Combat aspect to suggest: Monkey when the target is close (CheckInteractDistance index 3, duel
-- range, roughly 10 yards) and known, otherwise Hawk, falling back to Monkey.
local function fightAspect(close)
    if close and C_SpellBook.IsSpellKnown(MONKEY) then return MONKEY end
    if C_SpellBook.IsSpellKnown(HAWK) then return HAWK end
    if C_SpellBook.IsSpellKnown(MONKEY) then return MONKEY end
end

local function aspectRow(list, key, title, spell)
    list[#list + 1] = { key = key, spell = spell, icon = C_Spell.GetSpellTexture(spell),
        title = title, label = L.BUFFREM_ASPECT, warn = true, text = spellName(spell) }
end

-- Adds at most one aspect-correction row. Nothing when no aspect is active; the CLASS aspect row
-- handles that case.
local function aspectRows(list)
    local on = aspectOn
    if not (module.db.aspects and (on == CHEETAH or on == PACK)) then return end
    local onName = spellName(on) or ""
    if hostileTarget() then
        local fight = fightAspect(yes(CheckInteractDistance, "target", 3))
        if fight then aspectRow(list, "aspectPull", L.BUFFREM_PULL_ROW:format(onName), fight) end
        return
    end
    local inside, kind = IsInInstance() -- not where(): a ready check outside is no dungeon
    if on == PACK and inside and (kind == "party" or kind == "raid") then
        local fight = fightAspect(false)
        if fight then aspectRow(list, "aspectDungeon", L.BUFFREM_DUNGEON_ROW:format(onName), fight) end
    end
end

-- PLAYER_REGEN_DISABLED: warn if combat starts with a dazing aspect. Uses aspectOn from before
-- combat because auras are not readable once in combat. Shown as red error text (UIErrorsFrame),
-- not on the raid-warning banner: in a group that banner and its sound are the leader's /rw.
local function onCombat()
    if not (module.db.aspects and (aspectOn == CHEETAH or aspectOn == PACK)) then return end
    local text = L.BUFFREM_ASPECT_WARNING:format(spellName(aspectOn) or "")
    UIErrorsFrame:AddMessage(text, RED_FONT_COLOR:GetRGB())
    PlaySound(SOUNDKIT.ALARM_CLOCK_WARNING_3)
end

-- Suppress reminders while dead, on a taxi, in a vehicle or mounted.
local function away()
    return UnitIsDeadOrGhost("player") or UnitOnTaxi("player") or UnitInVehicle("player") or IsMounted()
end

-- Builds the ordered list of rows to show (minus dismissed ones) and the seconds until the next
-- weapon buff check; third, whether you are eating, drinking or resting. The aspect is read even while mounted so the combat warning stays current.
local function wanted()
    local list = {}
    -- Auras hidden from addons: nothing can be told missing, so nothing is shown.
    if not aurasReadable() then return list, math.huge end
    local have, complete = buffs()
    if playerClass == "HUNTER" then aspectOn = currentAspect(have) end -- for the warning, even mounted
    if away() or not complete then return list, math.huge end
    local nextLook = math.huge
    if yes(IsStealthed) then -- what is offered must not end it
        if playerClass == "ROGUE" and where(module.db.weapons) then
            local rows = {}
            nextLook = math.max(SOON_EVERY, weaponRows(rows))
            for _, row in ipairs(rows) do
                if IS_POISON[row.item] and not hushed(row.key) then list[#list + 1] = row end
            end
        end
        return list, nextLook, false
    end
    -- First: with nobody dead or ill these add nothing. Range and deaths change with no event of ours.
    local raise = module.db.resurrect and RESURRECT[playerClass] and IsInGroup()
    local cleanse = CURES[playerClass] and where(module.db.cleanse)
    if raise then resurrectRow(list) end
    if cleanse then cleanseRows(list) end
    if raise or (cleanse and IsInGroup()) then nextLook = GROUP_EVERY end
    -- Buffs running down are looked at no more often than SOON_EVERY (their minutes change slowly);
    -- group range and a ready check's end keep their own, shorter times.
    if where(module.db.weapons) then nextLook = math.min(nextLook, math.max(SOON_EVERY, weaponRows(list))) end
    if where(module.db.elixirs) then
        nextLook = math.min(nextLook, math.max(SOON_EVERY, elixirRows(list)))
    elseif module.db.elixirs ~= "never" then
        elixirRows({}) -- shows nothing here, but one replaced by another is noticed anywhere
    end
    local up = leveling()
    local xp = up and module.db.xpFood
    local here = where(module.db.food)
    if here or (xp and not IsInInstance()) then foodRow(list, have, xp, not here) end
    if up and module.db.sleepingBag then nextLook = math.min(nextLook, math.max(SOON_EVERY, sleepRow(list, have))) end
    if module.db.camp then nextLook = math.min(nextLook, math.max(SOON_EVERY, campRow(list, have))) end
    if where(module.db.class) then nextLook = math.min(nextLook, math.max(SOON_EVERY, classRows(list, have))) end
    if playerClass == "HUNTER" then aspectRows(list) end
    if hasPet() and where(module.db.pet) then petRow(list) end
    if playerClass == "WARLOCK" and where(module.db.stones) then
        nextLook = math.min(nextLook, math.max(SOON_EVERY, stoneRows(list)))
    end
    if playerClass == "MAGE" and where(module.db.gem) then gemRow(list) end
    if playerClass == "PALADIN" and module.db.oath and IsInGroup() then
        nextLook = math.min(nextLook, GROUP_EVERY, math.max(SOON_EVERY, oathRow(list)))
    end
    if playerClass == "HUNTER" and module.db.growl then growlRow(list) end
    if playerClass == "WARRIOR" and module.db.stance then stanceRow(list) end
    if GROUP[playerClass] and where(module.db.group) and IsInGroup() then
        groupRows(list)
        nextLook = math.min(nextLook, GROUP_EVERY)
    end
    if #module.db.own > 0 then nextLook = math.min(nextLook, math.max(SOON_EVERY, ownRows(list, have))) end
    local now, shown = GetTime(), {}
    local ready = readyUntil > now
    if ready then nextLook = math.min(nextLook, readyUntil - now + 0.1) end -- the pulse ends with it
    for _, row in ipairs(list) do
        local until_ = dismissed[row.key]
        if ready or not until_ or until_ <= now then
            shown[#shown + 1] = row
            if row.turns then nextLook = math.min(nextLook, row.turns) end
        end
    end
    local seated = false
    for _, id in ipairs(SEATED) do
        local name = spellName(id)
        if name and have[name] then seated = true end
    end
    return shown, nextLook, seated
end

-- The row of `list` the key takes care of: a mistake (red border) first, then in order, food last, as
-- anything cast after it would interrupt the meal. Nil when there is nothing for it. Left to a click:
-- what needs a good spot (`clickOnly`: camp, sleeping bag) or the right target (a Soulstone).
local function keyRow(list)
    local best, bestRank
    for _, row in ipairs(list) do
        if not row.clickOnly and (row.item or row.spell or row.macro) then
            local rank = row.warn and 1 or row.last and 3 or 2
            if not best or rank < bestRank then best, bestRank = row, rank end
        end
    end
    return best
end

local remember = {}
local function rememberCasts()
    wipe(remember)
    for _, group in ipairs(CLASS[playerClass] or {}) do
        if group.last then
            for _, id in ipairs(group.spells) do
                local name = spellName(id)
                if name then remember[name] = { setting = group.last, id = id } end
            end
        end
    end
    for _, id in ipairs(IMBUES) do
        local name = spellName(id)
        if name then remember[name] = { setting = "lastImbue", id = id } end
    end
    for _, id in ipairs(DEMONS) do
        local name = spellName(id)
        if name then remember[name] = { setting = "lastDemon", id = id } end
    end
    for _, spells in ipairs({ MAKE_SPELLSTONE, MAKE_FIRESTONE }) do
        local first = spells[#spells]
        local name = spellName(first)
        if name then remember[name] = { setting = "lastStone", id = first } end
    end
end

-- UNIT_SPELLCAST_SUCCEEDED (player): matches by name so every rank maps to its rank-1 ID.
local function onCast(_, _, _, spellID)
    if not Kit.IsNumber(spellID) then return end
    if DRINKS[spellID] then onDrink(spellID) end
    onOwnCast(spellID)
    if CAMP_PLACING[spellID] then campUntil = GetTime() + CAMP_STANDS end
    local name = spellName(spellID)
    if name and name == spellName(RESURRECT[playerClass] or 0) then onRaised() end
    local entry = name and remember[name]
    if entry then module.db[entry.setting] = entry.id end
    -- Update aspectOn immediately: if combat starts before the coalesced UNIT_AURA refresh, the
    -- combat warning must still see the new aspect.
    if playerClass == "HUNTER" and name then
        for _, id in ipairs(ASPECTS) do
            if spellName(id) == name then aspectOn = id end
        end
    end
end

-- What BuffReminderButtons.lua uses ----------------------------------------------------------------

local Needs = {}
ns.BuffReminder = Needs

Needs.SpellName = spellName
Needs.Wanted = wanted
Needs.KeyRow = keyRow
Needs.Buffs = buffs -- also for the Soulstone Timer
Needs.HasPet = hasPet
Needs.OnCast = onCast
Needs.OnCombat = onCombat
Needs.OnPet = onPet
Needs.OnPetError = onPetError
Needs.ForgetFood = forgetFood
Needs.MAX_OWN, Needs.Own, Needs.AddOwn, Needs.RemoveOwn = MAX_OWN, Own.List, Own.Add, Own.Remove
function Needs.ForgetSpells() ownRanks = nil end
Needs.OnOwnChanged = nil -- set by BuffReminderOwn.lua: the list changed
Own.Changed = function() if Needs.OnOwnChanged then Needs.OnOwnChanged() end end

---Reads the player's class and the spells to remember; once per enable.
function Needs.Start()
    playerClass = select(2, UnitClass("player"))
    rememberCasts()
    forgetFood()
end

---Whether the player's class has something for the group: buffs, a cure, a resurrection.
function Needs.HelpsGroup() return (GROUP[playerClass] or CURES[playerClass] or RESURRECT[playerClass]) ~= nil end

---Right-click on a row: hidden for `dismiss` minutes (a ready check shows it anyway).
function Needs.Dismiss(key) dismissed[key] = GetTime() + module.db.dismiss * 60 end

---A ready check runs for `seconds` (35 when the event gives none): everything missing shows.
function Needs.ReadyCheck(seconds)
    readyUntil = GetTime() + (Kit.IsNumber(seconds) and seconds > 0 and seconds or 35)
end
function Needs.ReadyCheckEnded() readyUntil = 0 end
function Needs.InReadyCheck() return readyUntil > GetTime() end

---A row for a group member, as things are at this moment: they may have moved to another place in the group,
---been raised or cured since it was drawn. Nil when it is no longer there to do.
function Needs.Fresh(row)
    for _, now in ipairs((wanted())) do
        if now.key == row.key then return now end
    end
end

---A row's icon was clicked, or the key did it. A weapon's item is offered first next time; an own
---reminder is watched for the buff it should give.
function Needs.Used(row)
    if row.own then tried[row.key] = GetTime() end
    -- Not a click while one is still being cast: that one changes nothing.
    if row.raises and not UnitCastingInfo("player") then raising = { row.raises, GetTime() } end
    if row.item and row.slot then module.db[row.slot == MAINHAND and "lastMain" or "lastOff"] = row.item end
end

Needs.WELL_FED = WELL_FED
