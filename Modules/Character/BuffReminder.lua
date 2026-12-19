-- Buff Reminder: shows a clickable reminder for self-buffs. It covers:
--   * temporary weapon buffs per hand (oils, sharpening stones/weightstones, rogue poisons,
--     shaman imbues), when missing or below the "soon" threshold;
--   * Well Fed;
--   * every class's own buffs (CLASS): a Paladin aura and Blessing, Righteous Fury (opt-in, for
--     tanks), a Hunter aspect and Trueshot Aura, a Mage's Intellect and armor, a Priest's
--     Fortitude, Inner Fire and Divine Spirit, a Druid's Mark and Omen of Clarity, a Warlock's
--     armor, a Shaman's Lightning Shield; missing, or (`timed` ones) under the "soon" minutes, with
--     the time left as a clock sweep on the icon;
--   * a Hunter's or Warlock's pet: Call Pet, Revive Pet (once it was seen dead), a demon;
--   * buffs you can give your group (GROUP: Fortitude, Divine Spirit, Arcane Intellect, Mark of the
--     Wild) on party members (raid: your subgroup) who lack them, alive and in range: one icon per
--     buff, cast on the first of them, how many lack it in its corner;
--   * a ready check shows everything missing (anything not set to Never, dismissed ones too) and
--     makes the icons pulse until it ends;
--   * Hunter aspect mistakes (one switch, `aspects`): Cheetah/Pack with a hostile target before a
--     pull, Pack inside a dungeon, and a red error-text alert when combat starts with Cheetah or
--     Pack active (both daze on hit; Pack dazes the group). Their four separate switches and the
--     Cheetah-for-travel suggestion went on 2026-12-17.
--
-- A row of icon buttons in the action bars' frame art, one per thing missing, in order (weapons,
-- food, the class buff, an aspect mistake), centred on its Edit Mode box: the minutes left in the
-- corner of a weapon running out, a red border on an aspect mistake. Each one's tooltip says what
-- it is for and what a click puts on. (Until 2026-12-18 one
-- text box showed the most pressing and listed the rest in its tooltip.)
-- Left click applies the fix through SecureActionButtonTemplate: items use type="item" plus the
-- "target-slot" attribute so the item is applied to that weapon slot; spells are cast by name so
-- the client picks the highest known rank. Right click dismisses the row for `dismiss` minutes.
--
-- Combat lockdown: the rows are secure buttons parented to a SecureHandlerStateTemplate holder that
-- a state driver hides in combat. Attributes can only change out of combat, and auras are not
-- readable by addons in combat on this client anyway, so all evaluation happens out of combat.
-- The aspect used for the combat-start warning is therefore the last one read before the fight.
--
-- Settings (module.db): enabled, weapons/food/class/pet/group (where to show: "never", "instance",
-- "group", "always"), xpFood/sleepingBag (while leveling, below the level cap: Well Fed must be
-- Nutritious food's, outdoors too; Well-Rested from the Cozy Sleeping Bag), soon, fury, aspects,
-- dismiss, x/y/scale
-- (Edit Mode position), and lastMain/lastOff/lastAura/lastAspect/lastImbue/lastArmor/lastBlessing/
-- lastDemon (last choice, offered first next time).
-- Events: UNIT_AURA (player; group members while group buffs apply), UNIT_INVENTORY_CHANGED,
-- UNIT_SPELLCAST_SUCCEEDED (player), UNIT_PET, UNIT_HEALTH (pet), READY_CHECK(_FINISHED), combat start/end,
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
    class = "always",
    pet = "always",     -- a Hunter's or Warlock's missing or dead pet
    group = "group",    -- buffs you can give party members who lack them
    fury = false,       -- remind about Righteous Fury (tanking Paladins only)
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
})
if not module then
    return
end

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
local function givesBuffs()
    local class = select(2, UnitClass("player"))
    return class == "PRIEST" or class == "MAGE" or class == "DRUID"
end

-- Below the level cap, earning experience (not turned off at an Experience Eliminator).
local function leveling()
    local max = GetMaxPlayerLevel and GetMaxPlayerLevel()
    if not (Kit.IsNumber(max) and UnitLevel("player") < max) then return false end
    return not (IsXPUserDisabled and IsXPUserDisabled())
end

local WHERE = { { "always", L.BUFFREM_WHERE_ALWAYS }, { "group", L.BUFFREM_WHERE_GROUP },
    { "instance", L.BUFFREM_WHERE_INSTANCE }, { "never", L.BUFFREM_WHERE_NEVER } }

module.options = {
    { key = "weapons", name = L.BUFFREM_WEAPONS, description = L.BUFFREM_WEAPONS_DESC, choices = WHERE },
    { key = "soon", advanced = true, name = L.BUFFREM_SOON, description = L.BUFFREM_SOON_DESC, min = 0, max = 10, step = 1,
      zero = L.BUFFREM_SOON_ZERO },
    { key = "food", name = L.BUFFREM_FOOD, description = L.BUFFREM_FOOD_DESC, choices = WHERE },
    { key = "xpFood", name = L.BUFFREM_XP_FOOD, description = L.BUFFREM_XP_FOOD_DESC, shown = function() return leveling() end },
    { key = "sleepingBag", name = L.BUFFREM_SLEEP, description = L.BUFFREM_SLEEP_DESC, shown = function() return leveling() end },
    { key = "class", name = L.BUFFREM_CLASS, description = L.BUFFREM_CLASS_DESC, choices = WHERE },
    { key = "pet", name = L.BUFFREM_PET, description = L.BUFFREM_PET_DESC, choices = WHERE, shown = hasPet },
    { key = "group", name = L.BUFFREM_GROUP, description = L.BUFFREM_GROUP_DESC, choices = WHERE, shown = givesBuffs },
    { key = "fury", name = L.BUFFREM_FURY, description = L.BUFFREM_FURY_DESC, shown = isPaladin },
    { key = "aspects", name = L.BUFFREM_ASPECTS, description = L.BUFFREM_ASPECTS_DESC, shown = isHunter },
    { key = "dismiss", advanced = true, name = L.BUFFREM_DISMISS, description = L.BUFFREM_DISMISS_DESC, min = 1, max = 60, step = 1 },
}

function module:IsAvailable()
    return C_UnitAuras ~= nil and C_UnitAuras.GetAuraDataByIndex ~= nil and GetWeaponEnchantInfo ~= nil
end

-- Static data -------------------------------------------------------------------------------------

local MAINHAND, OFFHAND = 16, 17
local WEAPON = 2 -- Enum.ItemClass.Weapon
-- Weapon subclasses (Enum.ItemWeaponSubclass): bladed weapons take sharpening stones, blunt ones
-- weightstones. Ranged weapons take no temporary enchant at all (no stone, oil or poison).
local SHARP = { [0] = true, [1] = true, [6] = true, [7] = true, [8] = true, [15] = true }
local BLUNT = { [4] = true, [5] = true, [10] = true }
local RANGED = { [2] = true, [3] = true, [16] = true, [18] = true, [19] = true, [20] = true }

-- Temporary weapon enchant items by item ID (Classic IDs), mapped to the melee weapon kind they
-- accept: "sharp", "blunt" or "any".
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
local DEMONS = { 688, 697, 712, 691 } -- Imp, Voidwalker, Succubus, Felhunter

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

local SOON_EVERY = 15 -- minimum seconds between re-checks while a buff counts down (not group range)
local ICON = 40       -- an icon button's size
local CELL = ICON + 4 -- the room each one takes across (the icon and the spell flyout's gap);
                      -- what a button is for is in its tooltip, as on the action bars
-- The Edit Mode box: three buttons' room, whatever shows, so it never changes size; the buttons
-- line up on its centre.
local BOX_W, BOX_H = 3 * CELL - 4, ICON

local playerClass
local dismissed = {}  -- row key -> GetTime() when the row may show again
local anchor          -- insecure frame registered with Edit Mode; the holder mirrors its position
local holder          -- secure parent of the rows, hidden by a state driver in combat
local rows = {}       -- the secure buttons, one per thing missing, made on first use
local samples = {}    -- the insecure previews on the anchor while Edit Mode is active
local editing = false
local timer = Kit.Timer(module)
local refresh -- forward declaration, defined in the drawing section
local aspectOn       -- player's own aspect (rank-1 ID) as last read out of combat, or nil
local petDead = false -- the pet was seen dead and hasn't come back alive yet (Revive Pet, not Call Pet)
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

-- A unit's helpful auras keyed by localized name: name -> { mine = cast by the player, expires =
-- GetTime() it ends (0: never), duration }. A secret (unreadable) or missing sourceUnit counts as
-- the player's own; unreadable times as lasting. Auras with unreadable names are skipped, so the
-- table is empty when auras cannot be read.
-- Whether the client lets addons read auras right now. Where it doesn't (C_Secrets.ShouldAurasBeSecret),
-- GetAuraDataByIndex raises an error from addon code ("RequiresUnitAuraAccess", FailureMode Error,
-- UnitAuraDocumentation) and names this addon as the taint: logged 2026-12-17 from a refresh timer.
local function aurasReadable()
    local secrets = C_Secrets
    if secrets and secrets.ShouldAurasBeSecret then
        local ok, hidden = pcall(secrets.ShouldAurasBeSecret)
        if not ok or hidden ~= false then return false end
    end
    return true
end

local function buffs(unit)
    unit = unit or "player"
    local found = {}
    if not aurasReadable() then return found end
    for i = 1, 255 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
        if not ok or not aura then break end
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
    return found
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

-- Seconds left on an aura that runs out, nil for one that lasts.
local function timeLeft(entry)
    if entry and entry.expires and entry.expires > 0 then return entry.expires - GetTime() end
end

-- Weapons -------------------------------------------------------------------------------------------

-- Kind of melee weapon in the slot: "sharp", "blunt" or "other". Nil for an empty slot, a
-- non-weapon (shield, held-in-off-hand) or a ranged weapon.
local function weaponKind(slot)
    local id = GetInventoryItemID("player", slot)
    if not id then return nil end
    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(id)
    if classID ~= WEAPON or RANGED[subclassID] then return nil end
    return SHARP[subclassID] and "sharp" or BLUNT[subclassID] and "blunt" or "other"
end

local function itemLevel(id)
    local level = select(4, C_Item.GetItemInfo(id))
    return Kit.IsNumber(level) and level or 0
end

-- Item to apply to the weapon in `slot`: the item last applied to that slot if still carried,
-- otherwise the highest item level usable item that fits (ties broken by higher item ID). Nil if
-- none is carried. Item level may be 0 until item info is cached; that only affects the order.
local function itemFor(slot, kind)
    local last = module.db[slot == MAINHAND and "lastMain" or "lastOff"]
    local best, bestLevel
    for id, fits in pairs(ITEMS) do
        if (fits == "any" or fits == kind) and (C_Item.GetItemCount(id) or 0) > 0
            and C_Item.IsUsableItem(id) ~= false then
            if id == last then return id end
            local level = itemLevel(id)
            if not best or level > bestLevel or (level == bestLevel and id > best) then
                best, bestLevel = id, level
            end
        end
    end
    return best
end

-- First known spell: `last` if the player still knows it, otherwise the first known in `list`.
local function firstKnown(list, last)
    if last and last > 0 and IsPlayerSpell(last) then return last end
    for _, id in ipairs(list) do
        if IsPlayerSpell(id) then return id end
    end
end

-- Weapon buff state for the slot: true when missing, seconds left when within the "soon"
-- threshold, otherwise false plus the seconds left (used to schedule the next check).
-- GetWeaponEnchantInfo returns main hand values first and off hand values from position 5; the
-- expiration is in milliseconds. Secret values are treated as "fine" to avoid false reminders.
local function weaponNeed(slot)
    local has, expires
    if slot == MAINHAND then
        has, expires = GetWeaponEnchantInfo()
    else
        has, expires = select(5, GetWeaponEnchantInfo())
    end
    if not Kit.IsReadable(has) or not Kit.IsReadable(expires) then return false end
    if not has then return true end
    local left = Kit.IsNumber(expires) and expires / 1000 or math.huge
    if left <= module.db.soon * 60 then return left end
    return false, left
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
            if left then nextLook = math.min(nextLook, left - module.db.soon * 60) end
            if need then
                local row = { key = "weapon" .. slot, slot = slot,
                    title = slot == MAINHAND and L.BUFFREM_MAINHAND or L.BUFFREM_OFFHAND }
                row.label = row.title
                if need ~= true then
                    row.left = math.max(1, math.ceil(need / 60))
                    row.title = L.BUFFREM_LEFT:format(row.title, row.left)
                end
                local imbue = playerClass == "SHAMAN" and slot == MAINHAND
                    and firstKnown(IMBUES, module.db.lastImbue)
                local item = not imbue and itemFor(slot, kind)
                if imbue then
                    row.spell, row.icon, row.text = imbue, C_Spell.GetSpellTexture(imbue), spellName(imbue)
                elseif item then
                    row.item, row.icon = item, C_Item.GetItemIconByID(item)
                    row.text = C_Item.GetItemNameByID(item) or L.BUFFREM_ITEM
                end
                -- Show only actionable rows: no item or imbue available means no reminder.
                if row.spell or row.item then list[#list + 1] = row end
            end
        end
    end
    return nextLook
end

-- Well Fed and class buffs --------------------------------------------------------------------------

local function hasAura(id)
    if not (C_UnitAuras.GetPlayerAuraBySpellID and aurasReadable()) then return false end
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
    return ok and aura ~= nil
end

-- The experience food in the bags to offer: usable, the highest item level (ties: higher ID).
-- Kept until the bags change or the player levels (a food's level can make it usable): asking for
-- the count of each of ~120 foods took ~1 ms a refresh (/fgb profile, 2026-12-18).
local foodKnown, foodBest = false, nil
local function forgetFood() foodKnown = false end

local function xpFood()
    if foodKnown then return foodBest end
    local best, bestLevel
    for _, id in ipairs(XP_FOODS) do
        if (C_Item.GetItemCount(id) or 0) > 0 and C_Item.IsUsableItem(id) ~= false then
            local level = itemLevel(id)
            if not best or level > bestLevel or (level == bestLevel and id > best) then
                best, bestLevel = id, level
            end
        end
    end
    foodKnown, foodBest = true, best
    return best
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

-- Well-Rested missing or running out, the Cozy Sleeping Bag in the bags and ready, outdoors.
-- Returns seconds until something changes (the buff crosses "soon", the bag's cooldown ends).
local function sleepRow(list, have)
    if (C_Item.GetItemCount(SLEEPING_BAG) or 0) == 0 or IsInInstance() then return math.huge end
    local name = spellName(WELL_RESTED)
    local left = name and timeLeft(have[name])
    local soon = module.db.soon * 60
    if name and have[name] and not (left and left <= soon) then
        return left and left - soon or math.huge
    end
    local start, duration = C_Item.GetItemCooldown(SLEEPING_BAG)
    if Kit.IsNumber(start) and Kit.IsNumber(duration) and start > 0 and duration > 1.5 then
        return math.max(1, start + duration - GetTime())
    end
    local row = { key = "sleep", item = SLEEPING_BAG, icon = C_Item.GetItemIconByID(SLEEPING_BAG),
        title = name or L.BUFFREM_SLEEP, label = L.BUFFREM_SLEEP, text = L.BUFFREM_SLEEP_HINT,
        hint = L.BUFFREM_SLEEP_HINT }
    if left then
        row.left = math.max(1, math.ceil(left / 60))
        row.title = L.BUFFREM_LEFT:format(row.title, row.left)
    end
    list[#list + 1] = row
    return math.huge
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
                    row.left = math.max(1, math.ceil(left / 60))
                    row.sweep = { on.expires - on.duration, on.duration }
                    row.title = L.BUFFREM_LEFT:format(row.title, row.left)
                end
                list[#list + 1] = row
            end
        end
    end
    return nextLook
end

-- Calls a unit API safely and returns true only for a readable boolean true; errors and secret
-- values count as false.
local function yes(fn, ...)
    local ok, value = pcall(fn, ...)
    return ok and Kit.IsReadable(value) and value == true
end

-- Pets ---------------------------------------------------------------------------------------------

local function petAlive()
    local ok, exists = pcall(UnitExists, "pet")
    if not (ok and Kit.IsReadable(exists) and exists) then return false end
    local okDead, dead = pcall(UnitIsDead, "pet")
    if okDead and Kit.IsReadable(dead) and dead then
        petDead = true
        return false
    end
    petDead = false
    return true
end

-- UNIT_HEALTH (pet): a pet that dies is remembered, so its row offers Revive Pet even once the body
-- is gone.
local function onPetHealth()
    local ok, dead = pcall(UnitIsDead, "pet")
    if ok and Kit.IsReadable(dead) and dead then petDead = true end
end

local function petRow(list)
    if petAlive() then return end
    local spell
    if playerClass == "HUNTER" then
        spell = petDead and IsPlayerSpell(REVIVE_PET) and REVIVE_PET or (not petDead and IsPlayerSpell(CALL_PET) and CALL_PET)
    elseif playerClass == "WARLOCK" then
        spell = firstKnown(DEMONS, module.db.lastDemon)
    end
    if not spell then return end
    list[#list + 1] = { key = "pet", spell = spell, icon = C_Spell.GetSpellTexture(spell),
        title = spellName(spell), label = playerClass == "HUNTER" and petDead and L.BUFFREM_REVIVE or L.BUFFREM_PET_SHORT,
        text = spellName(spell) }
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
        local ok, power = pcall(UnitPowerType, unit)
        if not (ok and power == 0) then return false end
    end
    return yes(C_Spell.IsSpellInRange, name, unit)
end

-- One row per GROUP buff some group member lacks (or has under "soon"): cast on the first of them,
-- with how many there are. Nothing while their auras can't be read.
local function groupRows(list)
    local units = groupUnits()
    if #units == 0 then return end
    local soon = module.db.soon * 60
    local seen = {}
    for _, buff in ipairs(GROUP[playerClass] or {}) do
        local name = IsPlayerSpell(buff.spell) and spellName(buff.spell)
        if name then
            local first, count = nil, 0
            for _, unit in ipairs(units) do
                seen[unit] = seen[unit] or buffs(unit)
                local on = holding(seen[unit], { buff.spell }, buff.stronger, false)
                local left = timeLeft(on)
                if (not on or (left and left <= soon)) and canTake(unit, buff, name) then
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
    local red = RED_FONT_COLOR
    UIErrorsFrame:AddMessage(text, red and red.r or 1, red and red.g or 0.1, red and red.b or 0.1)
    if SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3 then PlaySound(SOUNDKIT.ALARM_CLOCK_WARNING_3) end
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
    local have = buffs()
    if playerClass == "HUNTER" then aspectOn = currentAspect(have) end -- for the warning, even mounted
    if away() then return list, math.huge end
    local nextLook = math.huge
    -- Buffs running down are looked at no more often than SOON_EVERY (their minutes change slowly);
    -- group range and a ready check's end keep their own, shorter times.
    if where(module.db.weapons) then nextLook = math.max(SOON_EVERY, weaponRows(list)) end
    local up = leveling()
    local xp = up and module.db.xpFood
    local here = where(module.db.food)
    if here or (xp and not IsInInstance()) then foodRow(list, have, xp, not here) end
    if up and module.db.sleepingBag then nextLook = math.min(nextLook, math.max(SOON_EVERY, sleepRow(list, have))) end
    if where(module.db.class) then nextLook = math.min(nextLook, math.max(SOON_EVERY, classRows(list, have))) end
    if playerClass == "HUNTER" then aspectRows(list) end
    if hasPet() and where(module.db.pet) then petRow(list) end
    if GROUP[playerClass] and where(module.db.group) and IsInGroup() then
        groupRows(list)
        nextLook = math.min(nextLook, GROUP_EVERY)
    end
    local now, shown = GetTime(), {}
    local ready = readyUntil > now
    if ready then nextLook = math.min(nextLook, readyUntil - now + 0.1) end -- the pulse ends with it
    for _, row in ipairs(list) do
        local until_ = dismissed[row.key]
        if ready or not until_ or until_ <= now then shown[#shown + 1] = row end
    end
    return shown, nextLook
end

-- Drawing ---------------------------------------------------------------------------------------------

-- The action bars' own frame art (Blizzard_ActionBar ActionButtonTemplate: slot, frame, pushed and
-- mouseover atlases), drawn on our button rather than inheriting the template, whose mixin acts as
-- an action slot. Without those atlases: the classic Quickslot frame.
local function hasAtlas(name)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

-- Builds a button's visuals (slot, icon, frame, red border, minutes). Shared by the
-- secure buttons and the insecure Edit Mode samples; runs out of combat.
local function buildFace(frame)
    local face = CreateFrame("Frame", nil, frame)
    face:SetAllPoints(frame)
    frame.face = face
    local modern = hasAtlas("UI-HUD-ActionBar-IconFrame")
    if modern then
        face.slot = face:CreateTexture(nil, "BACKGROUND")
        face.slot:SetAllPoints(frame)
        face.slot:SetAtlas("UI-HUD-ActionBar-IconFrame-Background")
    end
    face.icon = face:CreateTexture(nil, "ARTWORK")
    face.icon:SetPoint("TOPLEFT", 2, -2)
    face.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    face.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    face.frame = face:CreateTexture(nil, "OVERLAY")
    face.border = face:CreateTexture(nil, "OVERLAY", nil, 1)
    face.highlight = face:CreateTexture(nil, "OVERLAY", nil, 2)
    face.highlight:SetBlendMode("ADD")
    face.highlight:Hide()
    if modern then
        -- The atlases are 46 x 45 for a 45 button: the same share of ours.
        for _, t in ipairs({ face.frame, face.border, face.highlight }) do
            t:SetPoint("TOPLEFT", frame, "TOPLEFT")
            t:SetSize(ICON * 46 / 45, ICON)
        end
        face.frame:SetAtlas("UI-HUD-ActionBar-IconFrame")
        face.border:SetAtlas("UI-HUD-ActionBar-IconFrame-Border")
        face.highlight:SetAtlas("UI-HUD-ActionBar-IconFrame-Mouseover")
    else
        for _, t in ipairs({ face.frame, face.border, face.highlight }) do
            t:SetPoint("CENTER", frame, "CENTER", 0, -1)
            t:SetSize(ICON * 64 / 36, ICON * 64 / 36)
        end
        face.frame:SetTexture("Interface\\Buttons\\UI-Quickslot2")
        face.border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        face.border:SetBlendMode("ADD")
        face.highlight:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
        face.highlight:SetAllPoints(face.icon)
    end
    face.border:SetVertexColor(unpack(Kit.Colors.red))
    face.border:Hide()
    -- A buff running out: the time it has left, as a clock sweep over the icon (no numbers: the
    -- minutes are in the corner).
    face.sweep = CreateFrame("Cooldown", nil, face, "CooldownFrameTemplate")
    face.sweep:SetAllPoints(face.icon)
    if face.sweep.SetHideCountdownNumbers then face.sweep:SetHideCountdownNumbers(true) end
    if face.sweep.SetReverse then face.sweep:SetReverse(true) end
    -- A ready check: the icon's mouseover glow pulses.
    face.glow = face:CreateTexture(nil, "OVERLAY", nil, 3)
    face.glow:SetAllPoints(face.highlight)
    if modern then face.glow:SetAtlas("UI-HUD-ActionBar-IconFrame-Mouseover")
    else face.glow:SetTexture("Interface\\Buttons\\ButtonHilight-Square"); face.glow:SetAllPoints(face.icon) end
    face.glow:SetBlendMode("ADD")
    face.glow:SetAlpha(0)
    face.pulse = face:CreateAnimationGroup()
    face.pulse:SetLooping("BOUNCE")
    local fadeIn = face.pulse:CreateAnimation("Alpha")
    fadeIn:SetTarget(face.glow)
    fadeIn:SetFromAlpha(0)
    fadeIn:SetToAlpha(1)
    fadeIn:SetDuration(0.6)
    face.left = face:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    face.left:SetPoint("BOTTOMRIGHT", -3, 3)
    frame:SetSize(ICON, ICON)
end

-- Fills a button's visuals.
local function drawFace(frame, row)
    local face = frame.face
    face.icon:SetTexture(row.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    if row.left then face.left:SetText(L.BUFFREM_MINUTES:format(row.left))
    elseif (row.count or 0) > 1 then face.left:SetText(row.count)
    else face.left:SetText("") end
    face.border:SetShown(row.warn == true)
    if row.sweep then
        face.sweep:SetCooldown(row.sweep[1], row.sweep[2])
        face.sweep:Show()
    else
        face.sweep:Hide()
    end
    if row.pulse then
        face.pulse:Play()
    else
        face.pulse:Stop()
        face.glow:SetAlpha(0)
    end
end

local function onEnter(self)
    local row = self.row
    if not row then return end
    self.face.highlight:Show()
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if row.item then
        GameTooltip:SetItemByID(row.item)
    elseif row.spell then
        GameTooltip:SetSpellByID(row.spell)
    else
        GameTooltip:AddLine(row.title or "")
        GameTooltip:AddLine(row.text or "", 1, 1, 1, true)
    end
    -- What it's for, above what it puts on: "Main Hand: 2 min left", "Aspect of the Cheetah is on".
    if row.item or row.spell then GameTooltip:AddLine(row.title or "", 1, 0.82, 0, true) end
    if row.hint then GameTooltip:AddLine(row.hint, 1, 1, 1, true) end
    if row.item or row.spell then ns.Hint(GameTooltip, L.BUFFREM_CLICK) end
    ns.Hint(GameTooltip, L.BUFFREM_DISMISS_HINT:format(module.db.dismiss))
    GameTooltip:Show()
end

local function onLeave(self)
    self.face.highlight:Hide()
    GameTooltip:Hide()
end

-- PostClick handler (runs after the secure action). Right click dismisses the row on release;
-- left click on an item row remembers the item for that slot.
local function onClick(self, button, down)
    local row = self.row
    if not row then return end
    if button == "RightButton" then
        if down then return end -- registered for both down and up; act once, on release
        dismissed[row.key] = GetTime() + module.db.dismiss * 60
        refresh()
    elseif row.item and row.slot then
        module.db[row.slot == MAINHAND and "lastMain" or "lastOff"] = row.item
    end
end

-- Returns secure row button i, creating it on first use (out of combat only).
local function rowAt(i)
    if rows[i] then return rows[i] end
    local button = CreateFrame("Button", nil, holder, "SecureActionButtonTemplate")
    -- Register both down and up: SecureActionButton_OnClick only acts on the
    -- edge selected by the ActionButtonUseKeyDown CVar (down by default), so registering only "Up"
    -- leaves the left click without an action.
    button:RegisterForClicks("AnyUp", "AnyDown")
    -- Right click resolves "*type2" before "type"; an empty string means no secure action, leaving
    -- right click to PostClick's dismiss logic.
    button:SetAttribute("*type2", "")
    buildFace(button)
    button:SetScript("OnEnter", onEnter)
    button:SetScript("OnLeave", onLeave)
    button:SetScript("PostClick", onClick)
    rows[i] = button
    return button
end

-- Sets the secure action for a row (out of combat only): an item applied to its weapon slot via
-- "target-slot", or a spell cast by name (highest known rank). Nil row clears the action.
local function setAction(button, row)
    local item, spell = row and row.item, row and row.spell
    button:SetAttribute("type", (item and "item") or (spell and "spell") or nil)
    button:SetAttribute("item", item and ("item:" .. item) or nil)
    button:SetAttribute("target-slot", item and row.slot or nil)
    button:SetAttribute("spell", spell and spellName(spell) or nil)
    button:SetAttribute("unit", row and row.unit or nil) -- a group member's buff: on them
end

-- Positions the Edit Mode anchor and puts the secure holder at the same spot and scale (out of
-- combat only), both as Kit.EditMode places frames: the center at x, y from the screen's center,
-- in UIParent units whatever the scale. The holder gets the same numbers rather than an anchor to
-- the anchor: anchoring a secure frame to another frame makes that frame protected, and Edit Mode
-- cannot move protected frames. The buttons line up on the holder's center, so the row stays
-- centered on the box however many show.
local function placeAnchor()
    local scale, x, y = module.db.scale / 100, module.db.x, module.db.y
    anchor:SetScale(scale)
    Kit.EditMode.Place(anchor, x, y)
    if holder and not InCombatLockdown() then
        holder:SetScale(scale)
        holder:ClearAllPoints()
        holder:SetPoint("CENTER", UIParent, "CENTER", x / scale, y / scale)
    end
end

-- Where button i of n sits: in a row across the holder's (the box's) centre.
local function cellX(i, n) return (i - (n + 1) / 2) * CELL end
local CELL_Y = 0

-- Shows one button per entry of `list`, in order, and hides the rest.
local function show(list)
    if not holder then return end
    local ready = readyUntil > GetTime()
    for i, row in ipairs(list) do
        row.pulse = ready
        local button = rowAt(i)
        button.row = row
        setAction(button, row)
        drawFace(button, row)
        button:ClearAllPoints()
        button:SetPoint("CENTER", holder, "CENTER", cellX(i, #list), CELL_Y)
        button:Show()
    end
    for i = #list + 1, #rows do
        rows[i].row = nil
        setAction(rows[i], nil)
        rows[i]:Hide()
    end
end

-- Re-evaluates and redraws out of combat; schedules a re-check while a weapon buff runs down.
refresh = function()
    timer:Cancel()
    if not module.enabled or not holder then return end
    if InCombatLockdown() then return end -- PLAYER_REGEN_ENABLED triggers a refresh afterwards
    local list, nextLook = wanted()
    if editing then list = {} end
    show(list)
    if nextLook < math.huge then timer:Start(math.max(1, nextLook), refresh) end
end

local refreshSoon = Kit.Coalesce(function() refresh() end, 0.2, module)

-- Edit Mode -----------------------------------------------------------------------------------------

-- Edit Mode toggle: three samples filling the box (an oil on the main hand, food, an aspect), and
-- the real buttons hidden while editing.
local function onEditMode(active)
    editing = active and true or false
    local shown = {
        { label = L.BUFFREM_MAINHAND, icon = C_Item.GetItemIconByID(20749) },
        { label = L.BUFFREM_FOOD_SHORT, icon = C_Spell.GetSpellTexture(WELL_FED) },
        { label = L.BUFFREM_ASPECT, icon = C_Spell.GetSpellTexture(13165) },
    }
    for i, row in ipairs(shown) do
        local sample = samples[i]
        if editing then
            if not sample then
                sample = CreateFrame("Frame", nil, anchor)
                buildFace(sample)
                samples[i] = sample
            end
            drawFace(sample, row)
            sample:ClearAllPoints()
            sample:SetPoint("CENTER", anchor, "CENTER", cellX(i, #shown), CELL_Y)
            sample:Show()
        elseif sample then
            sample:Hide()
        end
    end
    if editing then placeAnchor() end
    refresh()
end

-- Lifecycle -------------------------------------------------------------------------------------------

local function createAnchor()
    anchor = CreateFrame("Frame", nil, UIParent)
    anchor:SetSize(BOX_W, BOX_H) -- three buttons' room
end

-- Creates the secure holder (out of combat only). The state driver hides it in combat.
local function createHolder()
    holder = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
    holder:SetSize(1, 1)
    holder:SetFrameStrata("MEDIUM")
    RegisterStateDriver(holder, "visibility", "[combat] hide; show")
end

-- Maps localized spell names to the setting that remembers them (lastAura/lastAspect/lastImbue),
-- so onCast can record which aura, aspect or imbue was cast last.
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
end

-- UNIT_SPELLCAST_SUCCEEDED (player): matches by name so every rank maps to its rank-1 ID.
local function onCast(_, _, _, spellID)
    if not Kit.IsNumber(spellID) then return end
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

module.OnEnable = function(self)
    playerClass = select(2, UnitClass("player"))
    rememberCasts()
    -- The insecure anchor is created immediately for Edit Mode; the secure holder waits until out
    -- of combat (for example after a /reload in combat).
    if not anchor then createAnchor() end
    placeAnchor()
    Kit.AfterCombat(function()
        if not module.enabled then return end
        if not holder then createHolder() end
        placeAnchor()
        holder:Show()
        refresh()
    end)
    Kit.EditMode.Register(self, anchor, L.BUFFREM_TITLE, placeAnchor, onEditMode)
    self:OnUnit("UNIT_AURA", { "player" }, refreshSoon)
    self:OnUnit("UNIT_INVENTORY_CHANGED", { "player" }, refreshSoon) -- fires when a weapon enchant is applied or expires
    self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", { "player" }, onCast)
    self:On("PLAYER_REGEN_DISABLED", onCombat)
    -- A ready check shows everything missing, pulsing, for as long as it runs.
    self:On("READY_CHECK", function(_, _, seconds)
        readyUntil = GetTime() + (Kit.IsNumber(seconds) and seconds > 0 and seconds or 35)
        refresh()
    end)
    self:On("READY_CHECK_FINISHED", function()
        readyUntil = 0
        refreshSoon()
    end)
    if hasPet() then
        self:OnUnit("UNIT_PET", { "player" }, refreshSoon)
        self:OnUnit("UNIT_HEALTH", { "pet" }, onPetHealth)
    end
    if GROUP[playerClass] then
        -- Group members' auras, while their buffs are looked at.
        self:On("UNIT_AURA", function(_, unit)
            if Kit.IsText(unit) and (unit:find("^party") or unit:find("^raid")) and IsInGroup() then refreshSoon() end
        end)
    end
    forgetFood()
    self:On("BAG_UPDATE_DELAYED", forgetFood)
    self:On("PLAYER_LEVEL_UP", forgetFood)
    for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED",
        "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE", "SPELLS_CHANGED",
        "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_TARGET_CHANGED",
        "PLAYER_UPDATE_RESTING" }) do
        self:On(event, refreshSoon)
    end
end

-- Clears secure actions and hides rows once out of combat (secure attributes cannot change in it).
module.OnDisable = function()
    timer:Cancel()
    Kit.AfterCombat(function()
        if module.enabled then return end
        for _, row in ipairs(rows) do
            row.row = nil
            setAction(row, nil)
            row:Hide()
        end
        for _, sample in ipairs(samples) do sample:Hide() end
    end)
end

module.OnOptionChanged = function()
    if module.enabled then refreshSoon() end
end
