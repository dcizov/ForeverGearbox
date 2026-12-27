-- Buff Reminder: shows a clickable reminder for self-buffs. It covers:
--   * temporary weapon buffs per hand (oils, sharpening stones/weightstones, rogue poisons,
--     shaman imbues), when missing or below the "soon" threshold;
--   * Well Fed;
--   * every class's own buffs (CLASS): a Paladin aura and Blessing, Righteous Fury (opt-in, for
--     tanks), a Hunter aspect and Trueshot Aura, a Mage's Intellect and armor, a Priest's
--     Fortitude, Inner Fire and Divine Spirit, a Druid's Mark and Omen of Clarity, a Warlock's
--     armor, a Shaman's Lightning Shield; missing, or (`timed` ones) under the "soon" minutes, with
--     the time left as a clock sweep on the icon;
--   * a Hunter's or Warlock's pet: Call Pet, Revive Pet (once it was seen dead, or the game said so
--     when it was called), a demon;
--   * a Warlock's stones (`stones`), while there is a Soul Shard: a Healthstone to carry, a Soulstone
--     to make and to put on someone, a Spellstone or Firestone for the weapon (one in the bags goes
--     on the main hand like an oil, whatever `stones` says);
--   * Camp Benefits (an hour of stats from a camp): with a campfire kit and a camp object in the bags,
--     both ready, a click places the fire, then the object, then sits down by it;
--   * a Hunter's pet with Growl on autocast in a dungeon group (it pulls mobs off the tank): a click
--     turns it off; outside again, a reminder to turn it back on;
--   * buffs you can give your group (GROUP: Fortitude, Divine Spirit, Arcane Intellect, Mark of the
--     Wild) on party members (raid: your subgroup) who lack them, alive and in range: one icon per
--     buff, cast on the first of them, how many lack it in its corner;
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
-- the client picks the highest known rank. Right click dismisses the row for `dismiss` minutes.
--
-- Combat lockdown: the rows are secure buttons parented to a SecureHandlerStateTemplate holder that
-- a state driver hides in combat. Attributes can only change out of combat, and auras are not
-- readable by addons in combat on this client anyway, so all evaluation happens out of combat.
-- The aspect used for the combat-start warning is therefore the last one read before the fight.
--
-- Settings (module.db): enabled, weapons/food/class/pet/stones/group (where to show: "never", "instance",
-- "group", "always"), xpFood/sleepingBag (while leveling, below the level cap: Well Fed must be
-- Nutritious food's, outdoors too; Well-Rested from the Cozy Sleeping Bag), soon, fury, aspects,
-- dismiss, x/y/scale
-- (Edit Mode position), and lastMain/lastOff/lastAura/lastAspect/lastImbue/lastArmor/lastBlessing/
-- lastDemon/lastStone (last choice, offered first next time).
-- Files: this one decides what is missing (settings, the game's state, the rows to show) and shares it
-- as ns.BuffReminder; BuffReminderButtons.lua draws the secure buttons, places them (Edit Mode) and
-- turns the module on and off.
-- Events: UNIT_AURA (player; group members while group buffs apply), UNIT_INVENTORY_CHANGED,
-- UNIT_SPELLCAST_SUCCEEDED (player), UNIT_PET, UNIT_HEALTH and UNIT_FLAGS (pet), UI_ERROR_MESSAGE (what
-- the game says of the pet), PET_BAR_UPDATE (Growl's autocast), READY_CHECK(_FINISHED), combat start/end, death, taxi and vehicle,
-- equipment/bag/zone/group/spell/mount/target/resting changes.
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
    class = "always",
    pet = "always",     -- a Hunter's or Warlock's missing or dead pet
    stones = "group",   -- a Warlock's Healthstone, Soulstone and weapon stone
    group = "group",    -- buffs you can give party members who lack them
    fury = false,       -- remind about Righteous Fury (tanking Paladins only)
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
})
module.perCharacter = { petDead = true, growlBack = true }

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

local function givesBuffs()
    local class = select(2, UnitClass("player"))
    return class == "PRIEST" or class == "MAGE" or class == "DRUID"
end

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
    { key = "xpFood", name = L.BUFFREM_XP_FOOD, description = L.BUFFREM_XP_FOOD_DESC, shown = function() return leveling() end },
    { key = "sleepingBag", name = L.BUFFREM_SLEEP, description = L.BUFFREM_SLEEP_DESC, shown = function() return leveling() end },
    { key = "camp", name = L.BUFFREM_CAMP, description = L.BUFFREM_CAMP_DESC },
    { key = "class", name = L.BUFFREM_CLASS, description = L.BUFFREM_CLASS_DESC, choices = WHERE },
    { key = "pet", name = L.BUFFREM_PET, description = L.BUFFREM_PET_DESC, choices = WHERE, shown = hasPet },
    { key = "stones", name = L.BUFFREM_STONES, description = L.BUFFREM_STONES_DESC, choices = WHERE, shown = isWarlock },
    { key = "growl", name = L.BUFFREM_GROWL, description = L.BUFFREM_GROWL_DESC, shown = isHunter },
    { key = "group", name = L.BUFFREM_GROUP, description = L.BUFFREM_GROUP_DESC, choices = WHERE, shown = givesBuffs },
    { key = "fury", name = L.BUFFREM_FURY, description = L.BUFFREM_FURY_DESC, shown = isPaladin },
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
local BLUNT = { [KIND.Mace1H] = true, [KIND.Mace2H] = true, [KIND.Staff] = true }
local RANGED = { [KIND.Bows] = true, [KIND.Guns] = true, [KIND.Thrown] = true, [KIND.Crossbow] = true,
    [KIND.Wand] = true, [KIND.Fishingpole] = true }

-- Temporary weapon enchant items by item ID (Classic IDs), mapped to the melee weapon kind they
-- accept: "sharp", "blunt" or "any"; "main" only ever goes on the main hand.
local ITEMS = {
    -- Sharpening stones
    [2862] = "sharp", [2863] = "sharp", [2871] = "sharp", [7964] = "sharp", [12404] = "sharp",
    [18262] = "sharp", [23122] = "sharp",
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
          spells = { 13165, 13163, 5118, 13159, 20043, 13161 } },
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
        { key = "clarity", label = L.BUFFREM_CLARITY, timed = true, spells = { 16864 } },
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
-- What Demonic Sacrifice leaves on the Warlock, who then does without a demon on purpose.
local SACRIFICED = { 18789, 18790, 18791, 18792 }

-- Hunter aspects by rank-1 ID. Cheetah and Pack daze when hit; Hawk and Monkey are the combat
-- aspects suggested instead. ASPECTS also includes Beast and Wild for detecting "any aspect".
local CHEETAH, PACK, HAWK, MONKEY = 5118, 13159, 13165, 13163
local ASPECTS = { CHEETAH, PACK, HAWK, MONKEY, 13161, 20043 } -- 13161 Beast, 20043 Wild

-- Spell IDs used only to get localized aura names: "Well Fed", and "Food" (eating in progress
-- suppresses the Well Fed reminder).
local WELL_FED, EATING = 19705, 433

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

-- Kind of melee weapon in the slot: "sharp", "blunt" or "other". Nil for an empty slot, a
-- non-weapon (shield, held-in-off-hand) or a ranged weapon.
local function weaponKind(slot)
    local id = GetInventoryItemID("player", slot)
    if not id then return nil end
    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(id)
    if classID ~= Enum.ItemClass.Weapon or RANGED[subclassID] then return nil end
    return SHARP[subclassID] and "sharp" or BLUNT[subclassID] and "blunt" or "other"
end

-- Item to apply to the weapon in `slot`: the item last applied to that slot if still carried,
-- otherwise the best carried one that fits (bestCarried). Nil if none is carried.
local ITEM_IDS = {}
for id in pairs(ITEMS) do ITEM_IDS[#ITEM_IDS + 1] = id end
local function itemFor(slot, kind)
    local last = module.db[slot == MAINHAND and "lastMain" or "lastOff"]
    return bestCarried(ITEM_IDS, function(id)
        local goes = ITEMS[id]
        return goes == "any" or goes == kind or (goes == "main" and slot == MAINHAND)
    end, last)
end

-- First known spell: `last` if the player still knows it, otherwise the first known in `list`.
local function firstKnown(list, last)
    if last and last > 0 and IsPlayerSpell(last) then return last end
    for _, id in ipairs(list) do
        if IsPlayerSpell(id) then return id end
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
-- GetWeaponEnchantInfo returns main hand values first and off hand values from position 5; the
-- expiration is in milliseconds. Secret values are treated as "fine" to avoid false reminders.
local function weaponNeed(slot)
    local has, expires
    if slot == MAINHAND then
        has, expires = GetWeaponEnchantInfo()
    else
        has, expires = select(5, GetWeaponEnchantInfo())
    end
    if not Kit.IsReadable(has) or not Kit.IsReadable(expires) then return false, nil end
    if not has then return true, nil end
    local left = Kit.IsNumber(expires) and expires / 1000 or math.huge
    return left <= module.db.soon * 60, left
end

-- The row for one weapon slot whose buff is missing (left nil) or running out (seconds left):
-- a Shaman's imbue on the main hand, else a carried item, else a Warlock's new weapon stone. Nil when there is nothing to put on:
-- only actionable rows show.
local function weaponRow(slot, kind, left)
    local title = slot == MAINHAND and L.BUFFREM_MAINHAND or L.BUFFREM_OFFHAND
    local row = { key = "weapon" .. slot, slot = slot, title = title, label = title }
    if left then withTimeLeft(row, left) end
    local imbue = playerClass == "SHAMAN" and slot == MAINHAND and firstKnown(IMBUES, module.db.lastImbue)
    if imbue then
        row.spell, row.icon, row.text = imbue, C_Spell.GetSpellTexture(imbue), spellName(imbue)
        return row
    end
    local item = itemFor(slot, kind)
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
        local kind = weaponKind(slot)
        if kind then
            local need, left = weaponNeed(slot)
            if left and not need then nextLook = math.min(nextLook, left - module.db.soon * 60) end
            local row = need and weaponRow(slot, kind, left)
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
    local row = { key = "food", title = fed, label = L.BUFFREM_FOOD_SHORT, text = L.BUFFREM_EAT,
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
        title = name or L.BUFFREM_SLEEP, label = L.BUFFREM_SLEEP, text = L.BUFFREM_SLEEP_HINT,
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
    local row = { key = "camp", title = name, label = L.BUFFREM_CAMP, text = name }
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
                local row = { key = group.key, spell = cast, icon = C_Spell.GetSpellTexture(cast),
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

-- The demon to summon: the last one, else the first known; without a Soul Shard only the Imp.
local function demon()
    if hasShard() then return firstKnown(DEMONS, module.db.lastDemon) end
    return firstKnown({ IMP })
end

local function sacrificed()
    for _, id in ipairs(SACRIFICED) do
        if hasAura(id) then return true end
    end
    return false
end

local function petRow(list)
    if petAlive() then return end
    local spell
    local revive = playerClass == "HUNTER" and module.db.petDead
    if playerClass == "WARLOCK" then
        spell = not sacrificed() and demon()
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
        label = L.BUFFREM_STONES, text = name, hint = L.BUFFREM_SOULSTONE_HINT, click = L.BUFFREM_SOULSTONE_CLICK,
        macro = "/use [@target,raid,nodead][@player] item:" .. stone }
    return math.huge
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

-- Group buffs --------------------------------------------------------------------------------------

-- Who else is in your group: party1-4, or in a raid those of your subgroup.
local function groupUnits()
    local units = {}
    if IsInRaid() then
        local mine
        for i = 1, 40 do
            local name, _, subgroup = GetRaidRosterInfo(i)
            if name and yes(UnitIsUnit, "raid" .. i, "player") then mine = subgroup end
        end
        for i = 1, 40 do
            local name, _, subgroup = GetRaidRosterInfo(i)
            if name and subgroup == mine and not yes(UnitIsUnit, "raid" .. i, "player") then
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

-- Whether `unit` can take this buff from you now: there, alive, in reach, of the right kind.
local function canTake(unit, buff, name)
    if not (yes(UnitIsConnected, unit) and yes(UnitIsVisible, unit)) or yes(UnitIsDeadOrGhost, unit) then return false end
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
        local name = IsPlayerSpell(buff.spell) and spellName(buff.spell)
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
    if close and IsPlayerSpell(MONKEY) then return MONKEY end
    if IsPlayerSpell(HAWK) then return HAWK end
    if IsPlayerSpell(MONKEY) then return MONKEY end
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
    elseif on == PACK and where("instance") then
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
-- weapon buff check. The aspect is read even while mounted so the combat warning stays current.
local function wanted()
    local list = {}
    -- Auras hidden from addons: nothing can be told missing, so nothing is shown.
    if not aurasReadable() then return list, math.huge end
    local have, complete = buffs()
    if playerClass == "HUNTER" then aspectOn = currentAspect(have) end -- for the warning, even mounted
    if away() or not complete then return list, math.huge end
    local nextLook = math.huge
    -- Buffs running down are looked at no more often than SOON_EVERY (their minutes change slowly);
    -- group range and a ready check's end keep their own, shorter times.
    if where(module.db.weapons) then nextLook = math.max(SOON_EVERY, weaponRows(list)) end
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
    if playerClass == "HUNTER" and module.db.growl then growlRow(list) end
    if GROUP[playerClass] and where(module.db.group) and IsInGroup() then
        groupRows(list)
        nextLook = math.min(nextLook, GROUP_EVERY)
    end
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
    return shown, nextLook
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
    if CAMP_PLACING[spellID] then campUntil = GetTime() + CAMP_STANDS end
    local name = spellName(spellID)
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
Needs.HasPet = hasPet
Needs.OnCast = onCast
Needs.OnCombat = onCombat
Needs.OnPet = onPet
Needs.OnPetError = onPetError
Needs.ForgetFood = forgetFood

---Reads the player's class and the spells to remember; once per enable.
function Needs.Start()
    playerClass = select(2, UnitClass("player"))
    rememberCasts()
    forgetFood()
end

---Whether the player's class has buffs to give the group (group members' auras matter).
function Needs.GivesGroupBuffs() return GROUP[playerClass] ~= nil end

---Right-click on a row: hidden for `dismiss` minutes (a ready check shows it anyway).
function Needs.Dismiss(key) dismissed[key] = GetTime() + module.db.dismiss * 60 end

---A ready check runs for `seconds` (35 when the event gives none): everything missing shows.
function Needs.ReadyCheck(seconds)
    readyUntil = GetTime() + (Kit.IsNumber(seconds) and seconds > 0 and seconds or 35)
end
function Needs.ReadyCheckEnded() readyUntil = 0 end
function Needs.InReadyCheck() return readyUntil > GetTime() end

---Left click on an item row put that item on its weapon: offer it first next time.
function Needs.Used(row)
    if row.item and row.slot then module.db[row.slot == MAINHAND and "lastMain" or "lastOff"] = row.item end
end

Needs.WELL_FED = WELL_FED
