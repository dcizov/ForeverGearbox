-- Trinkets (module GearboxTrinkets): the two worn trinkets on a small bar of our own. A click uses
-- one (secure item buttons, so it works in combat); a right click (or hovering, with the option)
-- opens a menu of the trinkets in the bags and the other slot's, and a click there equips it.
-- The game refuses equipping in combat, and a swap during a cast would cancel it, so a trinket
-- chosen then is queued (the slot shows checked, as an action waiting to go off does) and goes on
-- as soon as nothing is in the way. The bar is two bare action-bar-sized buttons; the menu is the
-- shared flyout (Core/Flyout.lua), opening upward from the slot as Blizzard's spell flyouts do.
--
-- Rotation: an Alt-click in the menu adds the trinket to that slot's list (or takes it off); the
-- list's order is its priority. Out of combat the module looks at each slot:
--   * the worn trinket has a Use that is cooling down (more than 30 s left) and its effect is over:
--     the first trinket on the list that is ready goes on. One with 30 s or less left counts as
--     ready, since equipping starts a 30 s cooldown anyway. A list trinket without a Use is always
--     ready, so a stat trinket fills in while the others cool down;
--   * the worn trinket is on the list and has no Use: a ready one above it takes its place;
--   * one the player put on (from the menu or the character window) stays until it is used, or until a
--     trinket that wasn't ready when it was picked gets ready; what was ready then was passed over.
--     Changing the slot's list or priorities, turning a rotation option, or a /reload ends that;
--   * anything else stays: a ready Use trinket until it is used, a trinket put on by hand that is not
--     on the list and has no Use until the player swaps it.
-- Optional priority mode groups listed trinkets into five per-slot priorities (1 is highest).
-- A ready higher priority replaces a lower one after its active effect ends; equal priorities keep
-- the ready one worn. Right-click a listed trinket in the menu to cycle its priority.
-- Optional post-combat and after-use delays hold rotation only, not the player's picks or place
-- swaps. A long item cooldown is only a guess at when it was used; shared cooldowns can fool it.
-- Matching a short buff or totem by time is also a guess, and not every effect can be detected.
--
-- Places come first, each owning its slot while it applies (the rotation leaves that slot alone):
--   * Mounted (option `mount`; `mountPvP` also in battlegrounds and arenas): each slot's mount
--     trinket goes on, and the trinket it replaced comes back on dismounting (after combat, if
--     need be). Carrot on a Stick and The Desert Rose are found by themselves (Carrot in slot 2,
--     the Rose in slot 1, unless already worn in the other slot, where it stays); a Ctrl-click in a slot's menu makes any trinket that slot's mount trinket.
--   * Inside Stratholme or Scholomance (option `dawn`; "plaguelands" also in the two Plaguelands):
--     an Argent Dawn trinket in slot `dawnSlot`, so the undead drop Scourgestones: the Rune of the
--     Dawn for casters, else the Seal, else the Commission. The old one comes back on leaving.
-- What a place replaced is saved per character (`saved`), so a /reload while mounted still knows.
-- A trinket the player puts on by hand while a place applies is kept: the place lets go of it. The
-- replaced one comes back only from the bags: moved to the other slot meanwhile, it stays there.
-- A swap takes a moment to land: places wait while one is on its way (the slot's item locked, or
-- the asked-for trinket not shown yet, up to 2 s), and a trinket this module put on in the last
-- 10 s (the rotation's) is not the player's choice: it becomes the one that comes back.
-- What comes back stays in `saved` until it is seen in its slot: a refused swap is tried again (up
-- to RETURN_TRIES times), and one not in the bags is waited for (up to FIND_WAIT s), since the game
-- shows bags and gear a moment late around a loading screen. A flight is not riding.
--
-- Automatic swaps leave out a trinket the game would ask about first: one that binds when equipped
-- and isn't bound yet, or one a swap brought up a question for (loot that can still be traded or
-- refunded). Once the player has put it on, it counts like any other.
-- The rotation says what it put on once the trinket shows in its slot. One that doesn't get there
-- in ROTATE_TRIES tries (stunned, say) is left out of the rotation for REFUSED_FOR s.
--
-- No automatic swap (rotation, places) while dead (Feign Death is not), casting, targeting a spell, holding something
-- on the cursor, or under the Night Watchman's Torch buff: changing gear puts the torch out. The
-- player's own picks still go on then.
--
-- Keys: Bindings.xml lists one per slot in the game's Keybindings. Each clicks a hidden secure button of
-- its own, which uses the slot on the press or the release as the player's action bars do (the bar's buttons
-- act on the mouse's release only). The key shows on the bar's button. Off, those buttons do nothing.
--
-- Ready alert (option `ready`, with `readySound`): the bar's button pulses when a trinket that was used is
-- ready again in its slot. Used = seen worn with a cooldown longer than the 30 s one equipping starts, so
-- merely putting one on is no alert. One the rotation puts back for its last 30 s still counts; one that got
-- ready in the bags does not. The game's Cooldown Manager can alert for worn trinkets too, on its own icons.
--
-- The bar is placed in Edit Mode (Kit.EditMode moves a plain anchor; the secure bar follows out of
-- combat). Secure buttons: made, shown, hidden and moved only out of combat. The menu is plain
-- buttons, so it opens in combat too.
--
-- Events: BAG_UPDATE_COOLDOWN, BAG_UPDATE_DELAYED, PLAYER_EQUIPMENT_CHANGED, UNIT_AURA, PLAYER_TOTEM_UPDATE, the
-- player's UNIT_SPELLCAST_STOP / _SUCCEEDED / _CHANNEL_STOP, PLAYER_REGEN_ENABLED,
-- PLAYER_REGEN_DISABLED, PLAYER_MOUNT_DISPLAY_CHANGED, ZONE_CHANGED_NEW_AREA, PLAYER_ENTERING_WORLD, PLAYER_ALIVE,
-- PLAYER_UNGHOST, coalesced to 0.2 s; EQUIP_BIND_CONFIRM and its TRADEABLE and REFUNDABLE kin; a timer for when the next trinket gets ready, and a look again
-- after 1 s while something out of combat is in the way; GLOBAL_MOUSE_DOWN and Escape
-- (CloseSpecialWindows, hooked) close the menu; UPDATE_BINDINGS for the keys shown on the bar.
-- Settings: rotation, priorityMode, rotationDelay, useDelay, hover, mount, mountPvP, dawn, dawnSlot, ready,
-- readySound, chat,
-- x, y, scale; per character: list13, list14, priorities13, priorities14, mount13, mount14, saved.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit
local Flyout = ns.Flyout

local module = ns.Register("GearboxTrinkets", L.TRINKETS_DESC, {
    enabled = false,
    rotation = true,
    priorityMode = false,
    rotationDelay = 0,
    useDelay = 0,
    hover = false,
    mount = true,
    mountPvP = true,
    dawn = "dungeons", -- "off", "dungeons" or "plaguelands" (the dungeons and both Plaguelands)
    dawnSlot = 14,
    ready = true,
    readySound = false,
    chat = true,
    list13 = {}, -- item IDs, in priority order (per character)
    list14 = {},
    priorities13 = {}, -- item ID -> priority (per character; missing means 1)
    priorities14 = {},
    mount13 = 0, -- the slot's own mount trinket, 0 = found by itself (per character)
    mount14 = 0,
    saved = {}, -- "mount13" etc. -> the item ID a place replaced (per character)
    x = 0,
    y = -180,
    scale = 100,
})

module.title = L.TRINKETS_TITLE
module.category = "character"
module.perCharacter = { list13 = true, list14 = true, priorities13 = true, priorities14 = true,
    mount13 = true, mount14 = true, saved = true }

module.options = {
    { key = "rotation", name = L.TRINKETS_ROTATION, description = L.TRINKETS_ROTATION_DESC },
        { key = "priorityMode", name = L.TRINKETS_PRIORITY, description = L.TRINKETS_PRIORITY_DESC, requires = "rotation",
            added = "0.5.0" },
        { key = "rotationDelay", name = L.TRINKETS_DELAY, description = L.TRINKETS_DELAY_DESC, added = "0.5.0",
            requires = "rotation", min = 0, max = 60, step = 1, format = L.SECONDS, zero = L.SLIDER_OFF },
        { key = "useDelay", name = L.TRINKETS_USE_DELAY, description = L.TRINKETS_USE_DELAY_DESC, added = "0.5.0",
            requires = "rotation", min = 0, max = 60, step = 1, format = L.SECONDS, zero = L.SLIDER_OFF },
    { key = "mount", name = L.TRINKETS_MOUNT, description = L.TRINKETS_MOUNT_DESC },
    { key = "mountPvP", name = L.TRINKETS_MOUNT_PVP, description = L.TRINKETS_MOUNT_PVP_DESC, requires = "mount" },
    { key = "dawn", name = L.TRINKETS_DAWN, description = L.TRINKETS_DAWN_DESC, choices = {
        { "off", L.TRINKETS_DAWN_OFF }, { "dungeons", L.TRINKETS_DAWN_DUNGEONS }, { "plaguelands", L.TRINKETS_DAWN_PLAGUELANDS },
    } },
    { key = "dawnSlot", name = L.TRINKETS_DAWN_SLOT, description = L.TRINKETS_DAWN_SLOT_DESC, choices = {
        { 13, L.TRINKETS_SLOT:format(1) }, { 14, L.TRINKETS_SLOT:format(2) },
    }, shown = function(db) return db.dawn ~= "off" end },
    { key = "hover", name = L.TRINKETS_HOVER, description = L.TRINKETS_HOVER_DESC, editMode = true },
    { key = "ready", name = L.TRINKETS_READY, description = L.TRINKETS_READY_DESC, added = "0.5.0" },
        { key = "readySound", name = L.TRINKETS_READY_SOUND, description = L.TRINKETS_READY_SOUND_DESC, added = "0.5.0",
            requires = "ready" },
    Kit.Options.Chat(L.TRINKETS_CHAT_DESC),
}

local SLOTS = { 13, 14 } -- INVSLOT_TRINKET1, INVSLOT_TRINKET2
local OTHER = { [13] = 14, [14] = 13 }
local READY_WITHIN = 30 -- seconds: equipping starts a cooldown this long anyway
local EFFECT_WINDOW = 180 -- bound guesses and unavailable data; exact spell auras still wait
local EFFECT_GRACE = 1.5 -- a use's effect may appear after its cooldown starts
local MAX_PRIORITY = 5
local SIZE = Flyout.BUTTON -- the bar's buttons
local BAR_GAP = 2 -- between them, the action bars' default padding
local MENU = Flyout.BUTTON -- the menu's buttons, as big as the bar's

-- Item IDs. Carrot on a Stick and The Desert Rose (Forever: mount speed in desert zones) as
-- Forever's dungeon data lists them. All five are in the client's Item table
-- (build 1.60.1.71542) as trinkets; ItemSparse, which holds names, lacks many of them, so a name
-- may come late from the server.
local CARROT, DESERT_ROSE = 11122, 274648
local AUTO_MOUNT = { { CARROT, 14 }, { DESERT_ROSE, 13 } } -- item, the slot it goes in
local COMMISSION, SEAL, RUNE = 12846, 13209, 19812
local DAWN = { [COMMISSION] = true, [SEAL] = true, [RUNE] = true }
local CASTERS = { MAGE = true, WARLOCK = true, PRIEST = true }
local DAWN_INSTANCES = { [289] = true, [329] = true } -- Scholomance, Stratholme (GetInstanceInfo)
local PLAGUELANDS = { [1422] = true, [1423] = true } -- Western, Eastern (uiMapID)
-- Night Watchman's Torch buff (spell ID read in game). The torch does not replace a worn weapon.
local TORCH_AURA = 1309410

local bar, buttons = nil, {} -- slot -> secure button
local keyButtons = {} -- slot -> the hidden secure button its key clicks
local KEY_BUTTON = { [13] = "ForeverGearboxTrinketKey1", [14] = "ForeverGearboxTrinketKey2" } -- as in Bindings.xml

-- What the game's Keybindings page calls the section and the two keys: it reads these globals.
_G.BINDING_HEADER_FOREVERGEARBOX = "ForeverGearbox"
for i, slot in ipairs(SLOTS) do
    _G["BINDING_NAME_CLICK " .. KEY_BUTTON[slot] .. ":LeftButton"] = L.TRINKETS_KEY:format(i)
end
local menu, entries = nil, {}
local queued = {} -- slot -> item ID chosen while it couldn't go on yet

-- Reading the game ------------------------------------------------------------------------------

local function worn(slot)
    local id = GetInventoryItemID("player", slot)
    return Kit.IsNumber(id) and id or nil
end

local function hasUse(id)
    local name, spellID = C_Item.GetItemSpell(id)
    if not Kit.IsReadable(spellID) then return nil end
    return spellID ~= nil, spellID, name
end

local function isTrinket(id)
    local _, _, _, equipLoc = C_Item.GetItemInfoInstant(id)
    return equipLoc == "INVTYPE_TRINKET"
end

-- Seconds until the item's cooldown ends (0 when ready), or nil while the game won't say.
local function remaining(id)
    local start, duration = C_Item.GetItemCooldown(id)
    if not (Kit.IsNumber(start) and Kit.IsNumber(duration)) then return nil end
    if start <= 0 or duration <= 0 then return 0 end
    -- Never more than the whole cooldown: one that starts a moment ahead of our clock would make the
    -- 30 s equip cooldown read as longer, and a trinket just put on as used.
    return math.min(duration, math.max(0, start + duration - GetTime()))
end

-- A long cooldown's start is only a possible use: a shared cooldown can look the same, and a
-- use with a short cooldown may be missed. Never mistake the usual equip cooldown for a use.
local function possibleUse(id)
    local start, duration = C_Item.GetItemCooldown(id)
    local now = GetTime()
    if not (Kit.IsNumber(start) and Kit.IsNumber(duration)) then return nil end
    if start <= 0 or duration <= READY_WITHIN or start > now or start + duration <= now then return nil end
    return start
end

-- AuraData and totem fields may be secret even out of combat. An unknown value is not evidence
-- that an effect ended; bound that uncertainty so rotation cannot remain blocked indefinitely.
local unknownSince = {} -- item ID -> first unreadable effect check this enable

local function uncertainEffect(id, usedAt)
    local now = GetTime()
    local since = unknownSince[id] or now
    unknownSince[id] = since
    local elapsed = now - (usedAt or since)
    if elapsed < EFFECT_WINDOW then return "unknown", math.min(1, EFFECT_WINDOW - elapsed) end
end

-- Whether a used trinket's effect is still on: "effect" (and the seconds to wait, when known),
-- "unknown" when the game won't say, or nil.
local function readEffect(id, usedAt)
    local _, spellID, spellName = hasUse(id)
    local age = usedAt and GetTime() - usedAt
    local recent = age and age >= 0 and age < EFFECT_WINDOW
    local unknown = false
    local auras = C_UnitAuras
    local get = auras and auras.GetPlayerAuraBySpellID
    if Kit.IsNumber(spellID) and get then
        local ok, aura = pcall(get, spellID)
        if not ok or not Kit.IsReadable(aura) then
            unknown = true
        elseif aura ~= nil then
            return "effect"
        end
    else
        unknown = true
    end
    if not recent then
        return unknown and "unknown" or nil
    end
    if age < EFFECT_GRACE then return "effect", EFFECT_GRACE - age end

    local getBuff = auras and auras.GetBuffDataByIndex
    if getBuff then
        for i = 1, 40 do
            local ok, aura = pcall(getBuff, "player", i)
            if not ok or not Kit.IsReadable(aura) then unknown = true; break end
            if aura == nil then break end
            if type(aura) ~= "table" then unknown = true; break end
            local name, auraID, source, duration, expires = aura.name, aura.spellId, aura.sourceUnit, aura.duration, aura.expirationTime
            if not (Kit.IsReadable(name) and Kit.IsReadable(auraID) and Kit.IsReadable(source)
                and Kit.IsReadable(duration) and Kit.IsReadable(expires)) then
                unknown = true
            else
                if Kit.IsText(spellName, true) and name == spellName or Kit.IsNumber(spellID) and auraID == spellID then
                    return "effect", 1
                end
                if source == "player" and Kit.IsNumber(duration) and Kit.IsNumber(expires)
                    and duration > 0 and duration <= 60 and math.abs(expires - duration - usedAt) <= 0.5 then
                    return "effect", 1
                end
            end
        end
    else
        unknown = true
    end

    if GetNumTotemSlots and GetTotemInfo then
        local ok, count = pcall(GetNumTotemSlots)
        if not ok or not Kit.IsNumber(count) then
            unknown = true
        else
            for i = 1, math.min(8, math.max(0, count)) do
                local good, present, _, start, duration = pcall(GetTotemInfo, i)
                if not good or not (Kit.IsReadable(present) and Kit.IsReadable(start) and Kit.IsReadable(duration)) then
                    unknown = true
                elseif present and Kit.IsNumber(start) and Kit.IsNumber(duration) and start > 0 and duration > 0
                    and math.abs(start - usedAt) <= 3 and start + duration > GetTime() then
                    return "effect", 1
                end
            end
        end
    else
        unknown = true
    end
    return unknown and "unknown" or nil
end

local function effectState(id, usedAt)
    local state, wait = readEffect(id, usedAt)
    if state == "unknown" then return uncertainEffect(id, usedAt) end
    unknownSince[id] = nil
    return state, wait
end

local function trinketWait(id)
    local usedAt = possibleUse(id)
    if usedAt then
        local delay = module.db.useDelay - (GetTime() - usedAt)
        if delay > 0 then return "useDelay", delay end
    end
    return effectState(id, usedAt)
end

-- Trinkets a swap brought up the game's bind, trade or refund question for: item ID -> true until worn.
local asked = {}

-- Whether equipping the trinket in this bag slot makes the game ask first. A binding it hasn't told
-- us yet counts as asking: better a late swap than a question out of nowhere.
local function wouldAsk(id, bag, slot)
    if asked[id] then return true end
    local ok, bound = pcall(C_Item.IsBound, ItemLocation:CreateFromBagAndSlot(bag, slot))
    if not (ok and Kit.IsReadable(bound)) or bound then return false end
    local bindType = select(14, C_Item.GetItemInfo(id))
    return not Kit.IsNumber(bindType) or bindType == Enum.ItemBind.OnEquip
end

-- The trinkets in the bags: item IDs in bag order, each once, a set of them, and the set of those
-- the game would ask about before equipping.
local function bagTrinkets()
    local list, set, asks = {}, {}, {}
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local id = C_Container.GetContainerItemID(bag, slot)
            if id and isTrinket(id) then
                if not set[id] then
                    set[id] = true
                    list[#list + 1] = id
                end
                if wouldAsk(id, bag, slot) then asks[id] = true end
            end
        end
    end
    return list, set, asks
end

local function holdingTorch()
    local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    if not get then return true end -- don't risk the torch if its buff can't be checked
    local ok, aura = pcall(get, TORCH_AURA)
    if not ok or not Kit.IsReadable(aura) then return true end
    return aura ~= nil
end

-- Really dead: a hunter feigning death counts as dead for the game's check, but can still swap.
local function dead()
    return UnitIsDeadOrGhost("player") and not UnitIsFeignDeath("player")
end

-- Something the game would refuse a swap for, or that a swap would spoil.
local function busy()
    return InCombatLockdown() or dead() or UnitCastingInfo("player") ~= nil
        or UnitChannelInfo("player") ~= nil or GetCursorInfo() ~= nil
        or (SpellIsTargeting and SpellIsTargeting()) or false
end

local function listOf(slot)
    return module.db["list" .. slot]
end

local function prioritiesOf(slot)
    return module.db["priorities" .. slot]
end

local function priorityOf(slot, id)
    local value = prioritiesOf(slot)[id]
    if type(value) ~= "number" or value < 1 or value > MAX_PRIORITY or value % 1 ~= 0 then return 1 end
    return value
end

local function position(list, id)
    for i, v in ipairs(list) do
        if v == id then return i end
    end
end

-- Places ------------------------------------------------------------------------------------------

local function isMountTrinket(id)
    return id == CARROT or id == DESERT_ROSE or id == module.db.mount13 or id == module.db.mount14
end

-- slot -> its mount trinket, for the trinkets the player has (worn or in the bags). One already
-- worn keeps its slot: it does its job there, and moving it would swap the slots around.
local function mountTrinkets(have)
    local out, used = {}, {}
    for _, slot in ipairs(SLOTS) do
        local id = worn(slot)
        if id and isMountTrinket(id) then out[slot], used[id] = id, true end
    end
    for _, slot in ipairs(SLOTS) do
        local own = module.db["mount" .. slot]
        if own ~= 0 and have[own] and not out[slot] and not used[own] then
            out[slot], used[own] = own, true
        end
    end
    for _, pair in ipairs(AUTO_MOUNT) do
        local id, slot = pair[1], pair[2]
        if have[id] and not used[id] then
            if out[slot] then slot = OTHER[slot] end
            if not out[slot] then out[slot], used[id] = id, true end
        end
    end
    return out
end

local function onMount()
    if not (module.db.mount and IsMounted()) or UnitOnTaxi("player") then return false end
    if not module.db.mountPvP then
        local _, kind = IsInInstance()
        if kind == "pvp" or kind == "arena" then return false end
    end
    return true
end

local function inDawnPlace()
    local where = module.db.dawn
    if where == "off" then return false end
    local _, _, _, _, _, _, _, instanceID = GetInstanceInfo()
    if DAWN_INSTANCES[instanceID] then return true end
    if where == "plaguelands" and C_Map and C_Map.GetBestMapForUnit then
        return PLAGUELANDS[C_Map.GetBestMapForUnit("player")] == true
    end
    return false
end

-- The best Argent Dawn trinket the player has, or nil.
local function dawnTrinket(have)
    local _, class = UnitClass("player")
    local order = CASTERS[class] and { RUNE, SEAL, COMMISSION } or { SEAL, RUNE, COMMISSION }
    for _, id in ipairs(order) do
        if have[id] then return id end
    end
end

-- Swapping ----------------------------------------------------------------------------------------

local refresh -- below: redraws the bar and an open menu
local recheck = Kit.Timer(module) -- when the next trinket gets ready, or something stops being in the way
local delayCheck = Kit.Timer(module) -- rotation's post-combat delay, independent of other checks
local combatEndedAt -- GetTime when combat last ended while this module was enabled
local tick -- below: rotate and redraw
local recheckAt

-- Repeated bag or aura events must not keep pushing an already scheduled check into the future.
local function checkAgain(seconds)
    local due = GetTime() + seconds
    if recheck:IsPending() and recheckAt and recheckAt <= due then return end
    recheckAt = due
    recheck:Start(seconds, function()
        recheckAt = nil
        tick()
    end)
end

-- Swaps reach the server a moment after the call. Until one lands, the slot still shows the old
-- trinket, or one the rotation sent just before; neither is a choice of the player's.
local SETTLE = 2 -- seconds a swap may take to show
local OURS = 10 -- seconds a trinket this module put on still counts as its own
local sent = {} -- slot -> { id =, at = } the last swap asked for there
local ours = { [13] = {}, [14] = {} } -- slot -> item ID -> GetTime this module put it on

local ROTATE_TRIES = 3
local REFUSED_FOR = 60
local rotating = {} -- slot -> { id =, at =, tries = } what the rotation asked for and hasn't seen there yet
local refusedAt = {} -- item ID -> GetTime the rotation gave up on it

-- The player's own picks: slot -> { id =, start = the cooldown it had then (0 = none), over = the
-- listed trinkets that were ready then, which the rotation doesn't put on over it }.
local picked = {}
local lastWorn = {} -- slot -> the trinket last seen there
local moved = {} -- slot -> the trinket a pick for the other slot sends there: not a pick itself

-- `byPlayer`: the player's own pick (a click, or one queued from a click), not ours.
local function equip(slot, id, byPlayer)
    sent[slot] = { id = id, at = GetTime() }
    if worn(OTHER[slot]) == id then moved[OTHER[slot]] = worn(slot) end
    if byPlayer then rotating[slot] = nil end
    if byPlayer then wipe(ours[slot]) else ours[slot][id] = GetTime() end
    C_Item.EquipItemByName(id, slot)
end

local function putByUs(slot, id)
    local at = ours[slot][id]
    return at ~= nil and GetTime() - at < OURS
end

-- Notes each trinket that shows in a slot and that this module didn't put there.
local function notePicks()
    for _, slot in ipairs(SLOTS) do
        local id = worn(slot)
        if id and id ~= lastWorn[slot] then
            if lastWorn[slot] and not putByUs(slot, id) and moved[slot] ~= id then
                local over = {}
                for _, other in ipairs(listOf(slot)) do
                    local left = remaining(other)
                    if not left or left <= READY_WITHIN then over[other] = true end
                end
                picked[slot] = { id = id, start = possibleUse(id) or 0, over = over }
            end
            lastWorn[slot], moved[slot] = id, nil
        end
    end
end

-- The player's pick while it is worn and wasn't used since, or nil.
local function heldPick(slot, current)
    local pick = picked[slot]
    if not pick or pick.id ~= current then return nil end
    local usedAt = possibleUse(current)
    if usedAt and math.abs(usedAt - pick.start) > 1 then
        picked[slot] = nil
        return nil
    end
    return pick
end

-- Whether a swap in `slot` is still on its way (the item locked, or the asked-for one not shown
-- yet); if so, look again shortly.
local function settling(slot)
    local id, last = worn(slot), sent[slot]
    local waiting = last and id ~= last.id and GetTime() - last.at < SETTLE
    if not waiting and id then
        local ok, locked = pcall(C_Item.IsLocked, ItemLocation:CreateFromEquipmentSlot(slot))
        waiting = ok and locked == true
    end
    if waiting then checkAgain(0.5) end
    return waiting or false
end

-- The player picked `id` for `slot`.
local function choose(slot, id)
    if worn(slot) == id then
        queued[slot] = nil
    elseif busy() then
        queued[slot] = id
        module:Print(L.TRINKETS_QUEUED:format(Kit.ItemText(id)))
        if not InCombatLockdown() then checkAgain(1) end -- the cursor or a cast: soon
    else
        queued[slot] = nil
        equip(slot, id, true)
    end
    refresh()
end

-- What the rotation puts in `slot` now, or nil and the seconds until it might. Never one in
-- `taken` (worn, going on elsewhere, or held by a place).
local function pickPriority(slot, bags, taken)
    local list, current = listOf(slot), worn(slot)
    if #list == 0 then return nil end
    local pos = current and position(list, current)
    local own = current and heldPick(slot, current)
    local limit
    if current then
        local use = hasUse(current)
        if use == nil then return nil end
        local left = use and remaining(current)
        if use and not left then return nil end
        if own and use and left <= READY_WITHIN then return nil end -- the player's, until used
        if use then
            local reason, wait = trinketWait(current)
            if reason then return nil, wait end
        end
        local spent = use and left > READY_WITHIN
        if not spent and not pos then return nil end -- a ready, hand-worn trinket is still the player's
        -- Only a strictly higher priority may replace it.
        if pos and (own or not spent) then limit = priorityOf(slot, current) end
    end
    local best, bestPriority, wait
    for _, id in ipairs(list) do
        if id ~= current and bags[id] and not taken[id] and not (own and own.over[id]) then
            local priority = priorityOf(slot, id)
            if not limit or priority < limit then
                local left = remaining(id)
                if left and left <= READY_WITHIN then
                    if not bestPriority or priority < bestPriority then best, bestPriority = id, priority end
                elseif left then
                    wait = math.min(wait or math.huge, left - READY_WITHIN)
                end
            end
        end
    end
    return best, wait
end

local function pick(slot, bags, taken)
    if module.db.priorityMode then return pickPriority(slot, bags, taken) end
    local list = listOf(slot)
    if #list == 0 then return nil end
    local wornID = worn(slot)
    local pos = wornID and position(list, wornID)
    local own = wornID and heldPick(slot, wornID)
    local limit -- only trinkets above this place on the list
    if wornID then
        local use = hasUse(wornID)
        if use == nil then return nil end
        local left = use and remaining(wornID)
        if use and left and left > READY_WITHIN then
            local reason, wait = trinketWait(wornID)
            if reason then return nil, wait end
            limit = own and pos -- spent: anything on the list, unless the player picked it that way
        elseif pos and not use then
            limit = pos -- a filler: gives way to a ready one above it
        else
            return nil
        end
    end
    local wait
    for i, id in ipairs(list) do
        if limit and i >= limit then break end
        if id ~= wornID and bags[id] and not taken[id] and not (own and own.over[id]) then
            local left = remaining(id)
            if left and left <= READY_WITHIN then return id end
            if left then wait = math.min(wait or math.huge, left - READY_WITHIN) end
        end
    end
    return nil, wait
end

-- A place (`key` "mount" or "dawn") wants `id` in `slot`: put it on, remembering what it replaced.
-- Returns whether the slot is the place's now.
local letGo = {} -- "mount13" etc. -> true: the player took that slot back until the place ends
local RETURN_TRIES = 6 -- swaps back asked for before leaving it until the place next ends
local FIND_WAIT = 30 -- seconds to wait for a trinket (or the gear) that doesn't show yet
local returning = {} -- "mount13" etc. -> how often the replaced trinket was asked for since the place ended
local missingSince = {} -- "mount13" etc. -> GetTime it was first not found

local function hold(key, slot, id, bags, taken)
    local saved, k = module.db.saved, key .. slot
    if letGo[k] then return false end
    local current = worn(slot)
    missingSince[k] = nil
    if returning[k] then
        -- The place applies again before the last one was wound up. Its trinket off means the swap
        -- back landed (or the player changed the slot): what is worn now is what comes back next.
        if current ~= id and not settling(slot) then saved[k] = nil end
        returning[k] = nil
    end
    if current == id then
        taken[id] = true
        return true
    end
    if settling(slot) then -- what shows now is not what the slot will hold
        taken[id] = true
        return true
    end
    if saved[k] and current ~= saved[k] and current ~= nil then
        if putByUs(slot, current) then
            saved[k] = current -- our own swap (the rotation's) landed: that one comes back
        else
            -- The player put something else on while the place applied: theirs now.
            saved[k], letGo[k] = nil, true
            return false
        end
    end
    if not (bags[id] and not taken[id]) then return false end
    if not saved[k] then saved[k] = current or 0 end
    equip(slot, id)
    taken[id] = true
    return true
end

-- The place no longer applies: its trinket off, the one it replaced back on. Returns whether the
-- slot is still waiting for that one, so nothing else goes in it.
local function release(key, slot, placeIDs, bags, taken)
    local saved, k = module.db.saved, key .. slot
    letGo[k] = nil
    local back = saved[k]
    if back == nil then return false end
    if settling(slot) then return true end -- e.g. the mount trinket is still going on
    local current = worn(slot)
    local function done()
        saved[k], returning[k], missingSince[k] = nil, nil, nil
        return false
    end
    -- It is back, there was none, or the player changed the slot meanwhile.
    if back == 0 or current and not placeIDs[current] then return done() end
    -- Only from the bags: one worn in the other slot was moved there by the player, and equipping
    -- it here would swap the place's trinket across instead of taking it off.
    if worn(OTHER[slot]) == back then return done() end
    if not (current and bags[back]) then
        missingSince[k] = missingSince[k] or GetTime()
        if GetTime() - missingSince[k] >= FIND_WAIT then return done() end -- sold, banked or taken off
        checkAgain(1)
        return true
    end
    missingSince[k] = nil
    if taken[back] then return true end
    local tries = returning[k] or 0
    if tries >= RETURN_TRIES then return false end -- still saved: tried again after the next ride or visit
    returning[k] = tries + 1
    equip(slot, back)
    taken[back] = true
    checkAgain(SETTLE + 0.1) -- seen in its slot then, or asked for again
    return true
end

-- Says each trinket the rotation put on, once it is there. Seen much later, it was put on by hand.
local function sayLanded()
    for _, slot in ipairs(SLOTS) do
        local ask = rotating[slot]
        if ask and worn(slot) == ask.id then
            rotating[slot] = nil
            if GetTime() - ask.at < OURS then module:Print(L.TRINKETS_ROTATED:format(Kit.ItemText(ask.id))) end
        end
    end
end

-- Asks for the rotation's next trinket. Returns false once it was refused too often.
local function askFor(slot, id)
    local ask = rotating[slot]
    if not ask or ask.id ~= id then ask = { id = id, tries = 0 } end
    if ask.tries >= ROTATE_TRIES then
        rotating[slot], refusedAt[id] = nil, GetTime()
        return false
    end
    ask.tries, ask.at = ask.tries + 1, GetTime()
    rotating[slot] = ask
    picked[slot] = nil
    equip(slot, id)
    checkAgain(SETTLE + 0.1) -- there by then, or asked for again
    return true
end

local function rotate()
    sayLanded()
    notePicks()
    if busy() then
        -- Combat ends with PLAYER_REGEN_ENABLED; the cursor, targeting and death end with nothing we
        -- hear, so look again in a moment.
        if not InCombatLockdown() then checkAgain(1) end
        return
    end
    local taken, nextCheck = {}, nil
    -- The other slot's trinket can't go on here, and neither can one going on there.
    for _, slot in ipairs(SLOTS) do
        local id = worn(slot)
        if id then taken[id], asked[id] = true, nil end
    end
    local _, bags, asks = bagTrinkets()
    local free = {} -- what automatic swaps may take: the bags', less what the game would ask about
    for id in pairs(bags) do free[id] = not asks[id] or nil end
    for _, slot in ipairs(SLOTS) do
        local id = queued[slot]
        if id then
            queued[slot] = nil
            if worn(slot) ~= id and (bags[id] or worn(OTHER[slot]) == id) then
                equip(slot, id, true)
                taken[id] = true
            end
        end
    end
    notePicks() -- a queued one that is there at once
    if holdingTorch() then return end

    -- What the player has, worn or carried, for the places.
    local have = {}
    for id in pairs(free) do have[id] = true end
    for _, slot in ipairs(SLOTS) do
        local id = worn(slot)
        if id then have[id] = true end
    end
    local held = {} -- slot -> true while a place owns it
    local mounts = mountTrinkets(have)
    local mountIDs = {}
    for _, id in pairs(mounts) do mountIDs[id] = true end
    mountIDs[CARROT], mountIDs[DESERT_ROSE] = true, true

    local mounted = onMount()
    for _, slot in ipairs(SLOTS) do
        local id = mounted and mounts[slot]
        if id then
            if hold("mount", slot, id, free, taken) then held[slot] = true end
        elseif release("mount", slot, mountIDs, bags, taken) then
            held[slot] = true
        end
    end
    if mounted then return end -- the rest waits until the player is on foot

    local dawnSlot = module.db.dawnSlot
    local dawnID = inDawnPlace() and dawnTrinket(have)
    if dawnID and not held[dawnSlot] then
        if hold("dawn", dawnSlot, dawnID, free, taken) then held[dawnSlot] = true end
    end
    for _, slot in ipairs(SLOTS) do
        if not (dawnID and slot == dawnSlot) and release("dawn", slot, DAWN, bags, taken) then held[slot] = true end
    end
    if dawnID then taken[dawnID] = true end

    local delay = combatEndedAt and math.max(0, module.db.rotationDelay - (GetTime() - combatEndedAt)) or 0
    if module.db.rotation and delay > 0 then
        delayCheck:Start(delay, tick)
    else
        delayCheck:Cancel()
    end
    if module.db.rotation and delay <= 0 then
        for id, at in pairs(refusedAt) do
            local rest = at + REFUSED_FOR - GetTime()
            if rest > 0 then
                free[id] = nil
                nextCheck = math.min(nextCheck or rest, rest)
            else
                refusedAt[id] = nil
            end
        end
        for _, slot in ipairs(SLOTS) do
            if not held[slot] and not settling(slot) then
                local id, wait = pick(slot, free, taken)
                if id and not askFor(slot, id) then
                    free[id] = nil
                    nextCheck = math.min(nextCheck or REFUSED_FOR, REFUSED_FOR)
                    id, wait = pick(slot, free, taken) -- the next one on the list instead
                    if id then askFor(slot, id) end
                end
                if id then
                    taken[id] = true
                elseif wait then
                    nextCheck = math.min(nextCheck or wait, wait)
                end
            end
        end
    end
    if nextCheck then checkAgain(math.max(1, nextCheck + 0.1)) end
end

-- The ready alert ---------------------------------------------------------------------------------

local PULSE_FOR = 2.1 -- seconds: three of the template's 0.7 s pulses
local used = {} -- item ID -> { ends = when its cooldown is over, worn = it was worn before that }
local readyCheck = Kit.Timer(module) -- when the next used trinket is due
local pulseEnd = { [13] = Kit.Timer(module), [14] = Kit.Timer(module) }

local function stopPulse(slot)
    pulseEnd[slot]:Cancel()
    local button = buttons[slot]
    if not button then return end
    button.SpellHighlightAnim:Stop()
    button.SpellHighlightTexture:Hide()
end

local function alertReady(slot)
    local button = buttons[slot]
    if not button then return end
    button.SpellHighlightTexture:Show()
    button.SpellHighlightAnim:Play()
    pulseEnd[slot]:Start(PULSE_FOR, function() stopPulse(slot) end)
    if module.db.readySound then PlaySound(SOUNDKIT.MAP_PING) end
end

-- Notes the worn trinkets that were used, and alerts for each that is ready again. Works in combat.
local function watchReady()
    if not module.db.ready then return end
    local now, nextLook = GetTime(), nil
    local seen = {}
    for _, slot in ipairs(SLOTS) do
        local id = worn(slot)
        if id then
            seen[id] = true
            local start, left = possibleUse(id), remaining(id)
            if start and left and hasUse(id) then
                used[id] = used[id] or {}
                used[id].ends = now + left
            end
            local use = used[id]
            if use then
                if now < use.ends then use.worn = true end
                if not use.worn then
                    used[id] = nil -- it got ready in the bags
                elseif left == 0 and now >= use.ends then
                    used[id] = nil
                    alertReady(slot)
                else
                    -- Its cooldown, or the 30 s one of putting it back on; unreadable: again in a second.
                    local wait = left and math.max(left, use.ends - now) or 1
                    nextLook = math.min(nextLook or wait, wait)
                end
            end
        end
    end
    for id, use in pairs(used) do
        if not seen[id] then use.worn = nil end
    end
    if nextLook then readyCheck:Start(nextLook + 0.05, watchReady) else readyCheck:Cancel() end
end

tick = function()
    rotate()
    watchReady()
    refresh()
end

local tickSoon = Kit.Coalesce(module, 0.2, tick)

-- The game asks before it equips: the trinket just asked for is left to the player's own click.
local function onQuestion()
    for _, slot in ipairs(SLOTS) do
        local last = sent[slot]
        if last and worn(slot) ~= last.id and GetTime() - last.at < SETTLE then asked[last.id] = true end
    end
end

-- The bar -----------------------------------------------------------------------------------------

-- Status is computed for the hovered slot, not kept on the secure button. It explains a current
-- hold, not a promise that another item is ready to swap in.
local function rotationStatus(slot)
    if not module.db.rotation or #listOf(slot) == 0 then return nil end
    if InCombatLockdown() then return L.TRINKETS_WAIT_COMBAT end
    if busy() then return L.TRINKETS_WAIT_BUSY end
    if holdingTorch() then return L.TRINKETS_WAIT_TORCH end
    if onMount() then return L.TRINKETS_WAIT_PLACE end
    if combatEndedAt and GetTime() - combatEndedAt < module.db.rotationDelay then
        return L.TRINKETS_WAIT_COMBAT_DELAY
    end
    local id = worn(slot)
    if not id then return nil end
    if heldPick(slot, id) then return L.TRINKETS_WAIT_PICK end
    local use = hasUse(id)
    if use == nil then return L.TRINKETS_WAIT_UNKNOWN end
    if not use then return nil end
    local left = remaining(id)
    if not left then return L.TRINKETS_WAIT_UNKNOWN end
    if not module.db.priorityMode and left <= READY_WITHIN then return nil end
    local reason = trinketWait(id)
    if reason == "useDelay" then return L.TRINKETS_WAIT_USE_DELAY end
    if reason == "effect" then return L.TRINKETS_WAIT_EFFECT end
    if reason == "unknown" then return L.TRINKETS_WAIT_UNKNOWN end
end

local openMenu, closeMenu, markSlots -- below

-- Edit Mode moves `anchor`, a plain frame of the bar's size; the secure bar gets the same numbers
-- rather than an anchor to it: anchoring a secure frame to another makes that one protected, and
-- Edit Mode can't move protected frames. Out of combat only for the bar.
local anchor

local function place()
    if not anchor then return end
    local scale, x, y = module.db.scale / 100, module.db.x, module.db.y
    anchor:SetScale(scale)
    Kit.EditMode.Place(anchor, x, y)
    Kit.AfterCombat(function()
        if not bar then return end
        bar:SetScale(scale)
        bar:ClearAllPoints()
        bar:SetPoint("CENTER", UIParent, "CENTER", x / scale, y / scale)
    end)
end

-- While Edit Mode is open the bar follows its box as it is dragged: Edit Mode moves only the anchor
-- and reports the spot when the drag ends. Both have the same scale, so the anchor's center is
-- the bar's center in the bar's own units. Edit Mode never opens in combat.
local followAt

local function follow()
    local x, y = anchor:GetCenter()
    if not x or (followAt and followAt[1] == x and followAt[2] == y) or InCombatLockdown() then return end
    followAt = { x, y }
    bar:ClearAllPoints()
    bar:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
end

local function onEditMode(active)
    followAt = nil
    anchor:SetScript("OnUpdate", active and follow or nil)
    if not active then place() end
end

local function setCooldown(cooldown, id)
    if not cooldown then return end
    local start, duration, enable = 0, 0, true
    if id then start, duration, enable = C_Item.GetItemCooldown(id) end
    if Kit.IsNumber(start) and Kit.IsNumber(duration) and enable and start > 0 and duration > 0 then
        cooldown:SetCooldown(start, duration)
    else
        cooldown:Clear()
    end
end

-- The keys of both slots, on the bar's buttons, sized and placed as ActionButton.lua's UpdateHotkeys does.
local function drawKeys()
    for _, slot in ipairs(SLOTS) do
        local button = buttons[slot]
        if button then
            local key = GetBindingKey("CLICK " .. KEY_BUTTON[slot] .. ":LeftButton")
            local hotkey = button.HotKey
            hotkey:SetText(key and GetBindingText(key, 1) or "")
            hotkey:ClearAllPoints()
            if key and IsBindingForGamePad(key) then
                hotkey:SetSize(SIZE, 16)
                hotkey:SetPoint("TOPRIGHT", button, "TOPRIGHT", 0, 0)
            else
                hotkey:SetSize(SIZE - 8, 10)
                hotkey:SetPoint("TOPRIGHT", button, "TOPRIGHT", -4, -5)
            end
            hotkey:SetShown(key ~= nil)
        end
    end
end

-- Makes the buttons the keys click, or turns them off. Out of combat only.
local function setKeyButtons(on)
    for _, slot in ipairs(SLOTS) do
        local button = keyButtons[slot]
        if on and not button then
            button = CreateFrame("Button", KEY_BUTTON[slot], UIParent, "SecureActionButtonTemplate")
            button:Hide()
            -- Both: the template acts on the one the player's ActionButtonUseKeyDown setting asks for.
            button:RegisterForClicks("AnyDown", "AnyUp")
            button:SetAttribute("item", tostring(slot))
            keyButtons[slot] = button
        end
        if button then button:SetAttribute("type1", on and "item" or nil) end
    end
end

local function createBar()
    anchor = CreateFrame("Frame", nil, UIParent)
    anchor:SetSize(#SLOTS * SIZE + (#SLOTS - 1) * BAR_GAP, SIZE)
    bar = CreateFrame("Frame", "ForeverGearboxTrinketBar", UIParent)
    bar:SetSize(#SLOTS * SIZE + (#SLOTS - 1) * BAR_GAP, SIZE)
    bar:SetClampedToScreen(true)
    for i, slot in ipairs(SLOTS) do
        local button = Flyout.Button(bar, SIZE)
        button:SetPoint("LEFT", (i - 1) * (SIZE + BAR_GAP), 0)
        button.slot = slot
        -- Left click uses the worn trinket; the right button has no secure action.
        button:SetAttribute("type1", "item")
        button:SetAttribute("item", tostring(slot))
        button:SetScript("PostClick", function(self, mouse)
            self:SetChecked(queued[self.slot] ~= nil)
            if mouse == "RightButton" then
                if menu and menu:IsShown() and menu.slot == self.slot then closeMenu() else openMenu(self, true) end
            end
        end)
        button:SetScript("OnEnter", function(self)
            if module.db.hover then openMenu(self, false) end
            if GameTooltip:IsForbidden() then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if worn(self.slot) then
                GameTooltip:SetInventoryItem("player", self.slot)
            else
                GameTooltip:SetText(L.TRINKETS_SLOT:format(i))
            end
            local status = rotationStatus(self.slot)
            if status then GameTooltip:AddLine(status, 0.8, 0.8, 0.8, true) end
            ns.Hint(GameTooltip, L.TRINKETS_HINT_SLOT)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", GameTooltip_Hide)
        buttons[slot] = button
    end
    markSlots()
end

local function drawBar()
    if not bar then return end
    for _, slot in ipairs(SLOTS) do
        local button, id = buttons[slot], worn(slot)
        button.icon:SetTexture(id and C_Item.GetItemIconByID(id) or nil)
        Flyout.SetUsable(button, id ~= nil)
        setCooldown(button.cooldown, id)
        button:SetChecked(queued[slot] ~= nil)
    end
end

-- The menu ----------------------------------------------------------------------------------------

local function toggleMount(slot, id)
    local key = "mount" .. slot
    if module.db[key] == id then
        module.db[key] = 0
        module:Print(L.TRINKETS_MOUNT_OFF:format(Kit.ItemText(id), L.TRINKETS_SLOT:format(slot - 12)))
    else
        module.db[key] = id
        if module.db["mount" .. OTHER[slot]] == id then module.db["mount" .. OTHER[slot]] = 0 end
        module:Print(L.TRINKETS_MOUNT_ON:format(Kit.ItemText(id), L.TRINKETS_SLOT:format(slot - 12)))
    end
end

local function toggleList(slot, id)
    local list = listOf(slot)
    local pos = position(list, id)
    picked[slot] = nil
    if pos then
        table.remove(list, pos)
        prioritiesOf(slot)[id] = nil
        module:Print(L.TRINKETS_REMOVED:format(Kit.ItemText(id), L.TRINKETS_SLOT:format(slot - 12)))
    else
        list[#list + 1] = id
        if module.db.priorityMode then
            module:Print(L.TRINKETS_PRIORITY_ADDED:format(Kit.ItemText(id), L.TRINKETS_SLOT:format(slot - 12)))
        else
            module:Print(L.TRINKETS_ADDED:format(Kit.ItemText(id), #list, L.TRINKETS_SLOT:format(slot - 12)))
        end
    end
end

local function cyclePriority(slot, id)
    if not position(listOf(slot), id) then return end
    local value = priorityOf(slot, id) % MAX_PRIORITY + 1
    prioritiesOf(slot)[id] = value
    picked[slot] = nil
    module:Print(L.TRINKETS_PRIORITY_SET:format(Kit.ItemText(id), value, L.TRINKETS_SLOT:format(slot - 12)))
end

local function entry(i)
    local button = entries[i]
    if button then return button end
    button = CreateFrame("CheckButton", nil, menu, "ActionButtonTemplate")
    button:SetSize(MENU, MENU)
    button:SetFrameLevel(menu:GetFrameLevel() + 2)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button.rank = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    button.rank:SetPoint("TOPLEFT", 3, -3)
    button.mount = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    button.mount:SetPoint("BOTTOMRIGHT", -3, 3)
    button:SetScript("OnClick", function(self, mouse)
        self:SetChecked(false)
        local slot = menu.slot
        if mouse == "RightButton" then
            if module.db.priorityMode then cyclePriority(slot, self.itemID); tickSoon(); refresh() end
        elseif IsAltKeyDown() then
            toggleList(slot, self.itemID)
            tickSoon()
            refresh()
        elseif IsControlKeyDown() then
            toggleMount(slot, self.itemID)
            tickSoon()
            refresh()
        else
            closeMenu()
            choose(slot, self.itemID)
        end
    end)
    button:SetScript("OnEnter", function(self)
        if GameTooltip:IsForbidden() then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.itemID)
        local pos = position(listOf(menu.slot), self.itemID)
        if pos then
            local label = module.db.priorityMode and L.TRINKETS_PRIORITY_VALUE or L.TRINKETS_ROTATION_VALUE
            GameTooltip:AddLine(label:format(module.db.priorityMode and priorityOf(menu.slot, self.itemID) or pos), 1, 1, 1, true)
            local _, _, asks = bagTrinkets()
            if asks[self.itemID] then GameTooltip:AddLine(L.TRINKETS_ASKS, 0.8, 0.8, 0.8, true) end
        end
        ns.Hint(GameTooltip, L.TRINKETS_HINT_ENTRY)
        if module.db.priorityMode and pos then
            ns.Hint(GameTooltip, L.TRINKETS_HINT_PRIORITY)
        end
        ns.Hint(GameTooltip, L.TRINKETS_HINT_MOUNT)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    entries[i] = button
    return button
end

-- What the menu for `slot` lists: that slot's rotation first, in its order, then the rest.
local function choices(slot)
    local bags = bagTrinkets()
    local out, seen = {}, {}
    local function add(id)
        if id and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    local present = {}
    for _, id in ipairs(bags) do present[id] = true end
    local other = worn(OTHER[slot])
    local own = module.db.priorityMode and worn(slot)
    if other then present[other] = true end
    if own then present[own] = true end
    for _, id in ipairs(listOf(slot)) do
        if present[id] then add(id) end
    end
    for _, id in ipairs(bags) do add(id) end
    add(other)
    add(own)
    return out
end

local function drawMenu()
    if not (menu and menu:IsShown()) then return end
    local slot = menu.slot
    local list = choices(slot)
    if #list == 0 then return closeMenu() end
    local direction = menu.direction or "UP"
    Flyout.SetDirection(menu.background, direction, MENU)
    menu:SetSize(Flyout.LineSize(#list, direction, MENU))
    Flyout.SetCount(menu.background, #list)
    local rotation = listOf(slot)
    local have = {}
    for _, id in ipairs(list) do have[id] = true end
    for _, s in ipairs(SLOTS) do
        local id = worn(s)
        if id then have[id] = true end
    end
    local mountID = mountTrinkets(have)[slot]
    for i, id in ipairs(list) do
        local button = entry(i)
        button.itemID = id
        button:ClearAllPoints()
        button:SetPoint(Flyout.LinePoint(i, direction, MENU))
        button.icon:SetTexture(C_Item.GetItemIconByID(id))
        setCooldown(button.cooldown, id)
        local pos = position(rotation, id)
        local mark = module.db.priorityMode and L.TRINKETS_PRIORITY_MARK or L.TRINKETS_ROTATION_MARK
        button.rank:SetText(pos and mark:format(module.db.priorityMode and priorityOf(slot, id) or pos) or "")
        button.mount:SetText(mountID == id and L.TRINKETS_MOUNT_MARK or "")
        button:SetChecked(queued[slot] == id)
        button:Show()
    end
    for i = #list + 1, #entries do entries[i]:Hide() end
end

openMenu = function(button, asked)
    if not menu then
        menu = CreateFrame("Frame", "ForeverGearboxTrinketMenu", UIParent)
        menu:SetFrameStrata("DIALOG")
        menu:SetClampedToScreen(true)
        menu.background = Flyout.Strip(menu)
        -- Opened by hovering, it closes once the mouse is off both the bar and the menu.
        menu:SetScript("OnUpdate", function(self, elapsed)
            self.idle = (self.idle or 0) + elapsed
            if self.idle < 0.3 then return end
            self.idle = 0
            if self.hovered and not self:IsMouseOver() and not (bar and bar:IsMouseOver()) then closeMenu() end
        end)
        menu:Hide()
        menu:SetScript("OnShow", function() markSlots() end)
        menu:SetScript("OnHide", function() markSlots() end)
    end
    if #choices(button.slot) == 0 then
        if asked then ns.Refuse(L.TRINKETS_NONE) end
        return closeMenu()
    end
    menu.slot, menu.hovered, menu.idle = button.slot, not asked, 0
    -- Up from a bar near the bottom of the screen, down near the top, sideways in between.
    menu.direction = Flyout.DirectionFor(button)
    Flyout.Attach(menu, button, menu.direction)
    menu:Show()
    markSlots() -- also when it moves from one slot to the other while shown
    drawMenu()
end

closeMenu = function()
    if menu then menu:Hide() end
end

-- A slot shows the open border while its menu is open, as an action button with a flyout does.
markSlots = function()
    for _, slot in ipairs(SLOTS) do
        local button = buttons[slot]
        if button then Flyout.MarkOpener(button, menu and menu.direction or "UP", menu ~= nil and menu:IsShown() and menu.slot == slot) end
    end
end

refresh = function()
    drawBar()
    drawMenu()
end

-- Turning on and off --------------------------------------------------------------------------------

module.actions = {
    { name = L.TRINKETS_CLEAR, button = L.TRINKETS_CLEAR_BUTTON, description = L.TRINKETS_CLEAR_DESC,
      fn = function()
          wipe(listOf(13))
          wipe(listOf(14))
          wipe(prioritiesOf(13))
          wipe(prioritiesOf(14))
          module:Print(L.TRINKETS_CLEARED)
          refresh()
      end },
}

ns.Test.Trinkets = {
    Pick = pick,
    Rotate = rotate,
    Choose = choose,
    -- What is worn now counts as found there, not as put on by the player.
    AsWorn = function() wipe(picked); wipe(lastWorn) end,
    OpenMenu = function(slot) if buttons[slot] then openMenu(buttons[slot], true) end end,
    Entries = entries,
    KeyButtons = keyButtons,
}
module.Buttons = buttons

module.OnEnable = function(self)
    combatEndedAt = nil -- never infer a combat ending before this enable/reload
    Kit.AfterCombat(function()
        if not module.enabled then return end
        if not bar then createBar() end
        setKeyButtons(true)
        drawKeys()
        place()
        bar:Show()
        Kit.EditMode.Register(module, anchor, L.TRINKETS_TITLE, place, onEditMode)
        refresh()
    end)
    for _, event in ipairs({ "BAG_UPDATE_COOLDOWN", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED",
        "PLAYER_MOUNT_DISPLAY_CHANGED", "ZONE_CHANGED_NEW_AREA",
        "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_TOTEM_UPDATE" }) do
        if Kit.HasEvent(event) then self:On(event, tickSoon) end
    end
    self:On("PLAYER_ENTERING_WORLD", function()
        wipe(missingSince) -- the loading screen's own time doesn't count
        tickSoon()
    end)
    for _, event in ipairs({ "EQUIP_BIND_CONFIRM", "EQUIP_BIND_TRADEABLE_CONFIRM", "EQUIP_BIND_REFUNDABLE_CONFIRM" }) do
        if Kit.HasEvent(event) then self:On(event, onQuestion) end
    end
    self:On("UPDATE_BINDINGS", drawKeys)
    self:On("PLAYER_REGEN_DISABLED", function()
        combatEndedAt = nil
        delayCheck:Cancel()
    end)
    self:On("PLAYER_REGEN_ENABLED", function()
        combatEndedAt = GetTime()
        tickSoon()
    end)
    self:OnUnit("UNIT_AURA", { "player" }, tickSoon)
    for _, event in ipairs({ "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_CHANNEL_STOP" }) do
        if Kit.HasEvent(event) then self:OnUnit(event, { "player" }, tickSoon) end
    end
    -- Escape closes the menu. Not through UISpecialFrames: the menu opens in combat, and a table
    -- entry of ours would be read by the game's own Escape handling there.
    self:Hook("CloseSpecialWindows", function() closeMenu() end)
    -- A click anywhere but the menu or the bar closes the menu, as Blizzard's flyouts do.
    self:On("GLOBAL_MOUSE_DOWN", function()
        if not (menu and menu:IsShown()) then return end
        if menu:IsMouseOver() or (bar and bar:IsMouseOver()) then return end
        closeMenu()
    end)
    tickSoon()
end

module.OnDisable = function()
    wipe(queued)
    wipe(sent)
    wipe(rotating)
    wipe(picked)
    wipe(lastWorn)
    wipe(moved)
    wipe(refusedAt)
    wipe(ours[13])
    wipe(ours[14])
    wipe(unknownSince)
    wipe(asked)
    wipe(returning)
    wipe(missingSince)
    wipe(used)
    for _, slot in ipairs(SLOTS) do stopPulse(slot) end
    recheckAt = nil
    combatEndedAt = nil
    closeMenu()
    Kit.AfterCombat(function()
        if module.enabled then return end
        if bar then bar:Hide() end
        setKeyButtons(false)
    end)
end

module.OnOptionChanged = function(_, key)
    if key == "hover" then closeMenu() end
    if key == "ready" then
        wipe(used)
        for _, slot in ipairs(SLOTS) do stopPulse(slot) end
    end
    if key == "readySound" and module.db.readySound then PlaySound(SOUNDKIT.MAP_PING) end
    if key == "rotation" or key == "priorityMode" then wipe(picked) end
    if key ~= "hover" and key ~= "chat" and key ~= "readySound" then tickSoon() end
end
