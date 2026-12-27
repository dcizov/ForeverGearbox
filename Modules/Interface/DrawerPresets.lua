-- Drawer Macros' ready-made drawers: a button per drawer of the player's class on the settings page. A
-- click makes the character macro and puts it on the cursor, to drop on an action bar; once it is
-- there, a click only picks it up. It is a plain #drawer macro from then on, the player's to change
-- (DrawerEditor.lua) or delete.
--
-- Every spell of the list goes in, learned or not: Hide What You Can't Use leaves out those not
-- known, and one learned later shows up by itself. A macro holds 255 characters: 12 spells.
--
-- Uses ns.Drawers (Drawers.lua), loads after it.
local _, ns = ...
local Drawers = ns.Drawers
assert(Drawers, "DrawerPresets.lua loads after Drawers.lua (ForeverGearbox.toc)")

local L = ns.L
local module = Drawers.module

local MAX_MACROS = Constants.MacroConsts.MAX_CHARACTER_MACROS

-- By class, in the order listed: `name` is the macro's (16 characters at most), `spells` rank-1 IDs
-- (Forever's client tables, build 1.60.1; cast by name, so the highest rank), `items` item IDs;
-- `Alliance` and `Horde` hold the spells only that side has, put before `spells`.
local PRESETS = {
    WARRIOR = {
        -- Battle, Defensive, Berserker Stance; Battle, Demoralizing, Intimidating, Challenging Shout
        { name = L.DRAWERS_SET_STANCES, spells = { 2457, 71, 2458, 6673, 1160, 5246, 1161 } },
    },
    PALADIN = {
        -- Devotion, Retribution, Concentration, Shadow, Frost, Fire Resistance; Righteous Fury
        { name = L.DRAWERS_SET_AURAS, spells = { 465, 7294, 19746, 19876, 19888, 19891, 25780 } },
        -- Might, Wisdom, Kings, their Greater versions; Protection, Freedom, Sacrifice
        { name = L.DRAWERS_SET_BLESSINGS, spells = { 19740, 19742, 20217, 25782, 25894, 25898, 1022, 1044, 6940 } },
    },
    HUNTER = {
        -- Hawk, Monkey, Cheetah, Pack, Wild, Beast, Viper, Falcon
        { name = L.DRAWERS_SET_ASPECTS, spells = { 13165, 13163, 5118, 13159, 20043, 13161, 415423, 469145 } },
        -- Freezing, Frost, Immolation, Explosive
        { name = L.DRAWERS_SET_TRAPS, spells = { 1499, 13809, 13795, 13813 } },
    },
    ROGUE = {
        -- Instant VI to I, Deadly V to I
        { name = L.DRAWERS_SET_POISONS, items = { 8928, 8927, 8926, 6950, 6949, 6947, 20844, 8985, 8984, 2893, 2892 } },
        -- Crippling II, I; Mind-numbing III to I; Wound IV to I
        { name = L.DRAWERS_SET_POISONS_2, items = { 3776, 3775, 9186, 6951, 5237, 10922, 10921, 10920, 10918 } },
    },
    PRIEST = {
        -- Fortitude, Divine Spirit, Shadow Protection, their Prayers; Inner Fire, Fear Ward, Levitate
        { name = L.DRAWERS_SET_BUFFS, spells = { 1243, 14752, 976, 21562, 27681, 27683, 588, 6346, 1706 } },
    },
    SHAMAN = {
        -- Strength of Earth, Stoneskin, Earthbind, Tremor, Stoneclaw
        { name = L.DRAWERS_SET_EARTH, spells = { 8075, 8071, 2484, 8143, 5730 } },
        -- Searing, Magma, Flametongue, Frost Resistance
        { name = L.DRAWERS_SET_FIRE, spells = { 3599, 8190, 8227, 8181 } },
        -- Healing Stream, Mana Spring, Mana Tide, Poison and Disease Cleansing, Fire Resistance
        { name = L.DRAWERS_SET_WATER, spells = { 5394, 5675, 16190, 8166, 8170, 8184 } },
        -- Windfury, Grace of Air, Grounding, Windwall, Nature Resistance, Sentry
        { name = L.DRAWERS_SET_AIR, spells = { 8512, 8835, 8177, 15107, 10595, 6495 } },
        -- Rockbiter, Flametongue, Frostbrand, Windfury
        { name = L.DRAWERS_SET_IMBUES, spells = { 8017, 8024, 8033, 8232 } },
    },
    MAGE = {
        { name = L.DRAWERS_SET_PORTALS,
          -- Teleports, then portals: Stormwind, Ironforge, Darnassus or Orgrimmar, Undercity, Thunder Bluff
          Alliance = { 3561, 3562, 3565, 10059, 11416, 11419 },
          Horde = { 3567, 3563, 3566, 11417, 11418, 11420 },
          spells = { 1297659 } }, -- Teleport: Dalaran
    },
    WARLOCK = {
        -- Imp, Voidwalker, Succubus, Incubus, Felhunter
        { name = L.DRAWERS_SET_DEMONS, spells = { 688, 697, 712, 713, 691 } },
        -- Create Healthstone, Soulstone, Spellstone, Firestone
        { name = L.DRAWERS_SET_STONES, spells = { 6201, 693, 2362, 6366 } },
    },
    DRUID = {
        -- Bear, Dire Bear, Aquatic, Cat, Travel, Moonkin
        { name = L.DRAWERS_SET_FORMS, spells = { 5487, 9634, 1066, 768, 783, 24858 } },
    },
}

-- The drawer's lines without their "#", and the icon of the first thing the player can use now (nil:
-- nothing yet).
local function contents(preset)
    local lines, icon = {}, nil
    local function add(list, form, usable)
        for _, id in ipairs(list or {}) do
            local line = form:format(id)
            lines[#lines + 1] = line
            if not icon and usable(id) then icon = Drawers.ParseLine(line).icon or Drawers.QUESTION end
        end
    end
    local side = UnitFactionGroup("player")
    local known = Drawers.KnownSpells()
    add(side and preset[side], "/cast spell:%d", known)
    add(preset.spells, "/cast spell:%d", known)
    add(preset.items, "/use item:%d", function(id) return C_Item.GetItemCount(id) > 0 end)
    return lines, icon
end

-- The character's drawer macro of that name: its index, or nil.
local function existing(name)
    for _, macro in ipairs(Drawers.Macros()) do
        if macro.name == name and macro.index >= Drawers.FIRST_CHARACTER_MACRO then return macro.index end
    end
end

-- The button: the macro, made if it isn't there yet, on the cursor. Out of combat only (the settings
-- page waits for that).
local function take(preset)
    if InCombatLockdown() or not module.enabled then return end
    local index = existing(preset.name)
    if not index then
        local lines, icon = contents(preset)
        if not icon then
            return ns.Refuse((preset.items and L.DRAWERS_SET_NO_ITEMS or L.DRAWERS_SET_NO_SPELLS):format(preset.name))
        end
        local _, made = GetNumMacros()
        if made >= MAX_MACROS then return ns.Refuse(L.DRAWERS_SET_FULL) end
        index = CreateMacro(preset.name, icon, "#drawer\n#" .. table.concat(lines, "\n#"), true)
        if not index then return end
        Drawers.Build() -- its /click now, so it works as soon as it is on a bar
    end
    PickupMacro(index)
end

module.actions = {}
for _, preset in ipairs(PRESETS[select(2, UnitClass("player"))] or {}) do
    table.insert(module.actions, { name = L.DRAWERS_SET:format(preset.name), button = L.DRAWERS_SET_BUTTON,
        description = L.DRAWERS_SET_DESC, fn = function() take(preset) end })
end

ns.Test.DrawerPresets = { Presets = PRESETS, Contents = contents, Take = take }
