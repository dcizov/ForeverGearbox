-- Instant Loot: with auto loot on,
-- requests every slot as soon as the loot is ready, each slot once, and again when the game
-- reports a slot changed (a busy item, a second stack), so a corpse is usually empty before the
-- loot window would have drawn. Money and currency go first, then items from the last slot to the
-- first, one every PACE seconds (the first at once), so a big loot isn't sent to the server in one
-- burst, and full bags never leave the coins behind.
-- The window is kept invisible meanwhile and is made visible again if anything is left over:
-- full bags, a bind confirmation, a locked slot.
--
-- An item is only asked for when it has room (fits()): a part-filled stack
-- with space, or a free slot in a bag that takes it (bag family, keyring). Items that won't fit are
-- left in the window instead of being sent to the server to fail. In a group, items at or above the
-- loot threshold under group loot or need-before-greed are left for the roll.
--
-- Events: LOOT_READY / LOOT_OPENED (payload: isAutoLoot), LOOT_SLOT_CHANGED / LOOT_SLOT_CLEARED
-- (slot), UI_ERROR_MESSAGE (errorType, message), LOOT_BIND_CONFIRM, LOOT_CLOSED. Touches
-- LootFrame's alpha only. Settings: speed ("instant" on LOOT_READY, "window" on LOOT_OPENED),
-- always (loot everything whenever auto loot is on), hideWindow, fullSound (a sound once per
-- loot when something doesn't fit) and which sound, autoLootOn (turns the game's Auto Loot on at
-- login, for every character). While SpeedyAutoLoot is loaded the module stays idle with a notice
-- (ns.Replaces) and takes its settings over once.
--
-- Fishing: we only make the loot window invisible (alpha), so Blizzard's own loot window still
-- plays the reel-in sound.
--
-- The window's open fade (ScrollingFlatPanel's ShowAnim, 0.1 s, setToFinalAlpha) sets its alpha
-- back to 1 when it ends: while we keep the window invisible the fade is stopped as it starts
-- (and alpha 0 put back if it ends anyway), else the window showed for the rest of a slow loot.
-- Slots asked for but not yet cleared by the server don't count as left over until LATE: on a
-- laggy server the window came back for a moment just before the loot closed.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasFastLoot", L.FASTLOOT_DESC, {
    enabled = true,
    speed = "instant",
    always = true,
    hideWindow = true,
    fullSound = true,
    sound = "chime",     -- "chime", "alarm" or "raid": see SOUNDS
    autoLootOn = false,
})
if not module then
    return
end

module.title = L.FASTLOOT_TITLE
module.category = "automation"

module.options = {
    { key = "speed", name = L.FASTLOOT_SPEED, description = L.FASTLOOT_SPEED_DESC,
      choices = { { "instant", L.FASTLOOT_SPEED_INSTANT }, { "window", L.FASTLOOT_SPEED_WINDOW } } },
    { key = "always", name = L.FASTLOOT_ALWAYS, description = L.FASTLOOT_ALWAYS_DESC },
    { key = "hideWindow", name = L.FASTLOOT_HIDE, description = L.FASTLOOT_HIDE_DESC },
    { key = "fullSound", name = L.FASTLOOT_SOUND, description = L.FASTLOOT_SOUND_DESC },
    { key = "sound", requires = "fullSound", advanced = true, name = L.WHICH_SOUND,
      description = L.FASTLOOT_WHICH_SOUND_DESC,
      choices = { { "chime", L.FASTLOOT_SOUND_CHIME }, { "alarm", L.FASTLOOT_SOUND_ALARM }, { "raid", L.FASTLOOT_SOUND_RAID } } },
    { key = "autoLootOn", name = L.FASTLOOT_AUTOLOOT_ON, description = L.FASTLOOT_AUTOLOOT_ON_DESC },
}

-- Plumber's loot UI or fast loot already takes the loot; two looters would request the same
-- slots, so we stand down while either is on (read from PlumberDB).
local function plumberLoots()
    return ns.AddonLoaded("Plumber") and type(PlumberDB) == "table"
        and (PlumberDB.LootUI == true or PlumberDB.FastLoot == true)
end

module.notice = {
    { text = L.FASTLOOT_AUTOLOOT_OFF, description = L.FASTLOOT_AUTOLOOT_OFF_DESC,
      shown = function() return not C_CVar.GetCVarBool("autoLootDefault") end },
    { text = L.FASTLOOT_PLUMBER, description = L.FASTLOOT_PLUMBER_DESC, shown = plumberLoots, addon = "Plumber", waits = true },
}

-- The bags-full sounds: a short error chime (sound kit 139, which SOUNDKIT has no name for), the
-- alarm clock and the raid warning, by their SOUNDKIT names. They play on the game's sound effects
-- channel, so the player's own volume settings apply.
local SOUNDS = { chime = 139, alarm = "ALARM_CLOCK_WARNING_3", raid = "RAID_WARNING" }
local function soundKit(key)
    local kit = SOUNDS[key] or SOUNDS.chime
    if type(kit) == "string" then kit = SOUNDKIT and SOUNDKIT[kit] or 139 end
    return kit
end
local KEY_FAMILY = 256 -- C_Item.GetItemFamily bit for keys, which go on the keyring

local RETRY = 0.4  -- after a slot changes, before trying it again
local PACE = 0.033 -- between two slot requests
local CHECK = 0.6  -- after starting, when anything still there brings the window back
local LATE = 3     -- how long a slot asked for may stay before it counts as left over
-- Errors that mean looting more now would only fail again (and could flood the server).
local STOP_ERRORS = { "ERR_INV_FULL", "ERR_LOOT_CANT_LOOT_THAT", "ERR_LOOT_CANT_LOOT_THAT_NOW",
    "ERR_LOOT_ROLL_PENDING", "ERR_ITEM_MAX_COUNT" }

local retry = Kit.Timer(module)
local pace = Kit.Timer(module)
local queue = {}       -- slots still to request this round, in order
local check = Kit.Timer(module)
local active = false   -- we are looting the current loot session
local stopped = false  -- a STOP_ERRORS message arrived; do nothing more until LOOT_CLOSED
local taken = {}       -- slot -> LootSlot already requested
local hidden = false   -- we set LootFrame's alpha to 0 and must restore it
local sounded = false  -- the bags-full sound has played for this loot
local waited = 0       -- seconds the leftover check has waited on slots asked for

local function showWindow()
    if hidden and LootFrame then
        LootFrame:SetAlpha(1)
        hidden = false
    end
end

-- The window's open fade, when this client has it.
local function fade()
    local anim = LootFrame and LootFrame.ShowAnim
    if type(anim) == "table" and anim.IsPlaying and anim.Stop then return anim end
end

-- Alpha only: hiding LootFrame would end the loot session, and its contents must stay
-- clickable the moment we hand control back. A fade already running would undo it: stopped.
local function hideWindow()
    if module.db.hideWindow and LootFrame and not hidden then
        hidden = true
        local anim = fade()
        if anim and anim:IsPlaying() then anim:Stop() end
        LootFrame:SetAlpha(0)
    end
end

-- The open fade starting or ending while the window is to stay invisible.
local function onFadePlay(anim)
    if hidden and module.enabled then
        anim:Stop()
        LootFrame:SetAlpha(0)
    end
end
local function onFadeEnd()
    if hidden and module.enabled then LootFrame:SetAlpha(0) end
end

-- The master looter distributes loot from the window, so never take it automatically.
-- GetLootMethod returns (method, partyIndex, raidIndex); partyIndex 0 means the player.
local function isMasterLooter()
    local GetLootMethod = C_PartyInfo and C_PartyInfo.GetLootMethod
    local master = Enum.LootMethod and Enum.LootMethod.Masterlooter
    if not (GetLootMethod and master) then return false end
    local method, partyID, raidID = GetLootMethod()
    if method ~= master then return false end
    if raidID then return UnitIsUnit("raid" .. raidID, "player") end
    return partyID == 0
end

-- Whether to take this loot: when the game says it's auto loot, or (the `always` option) whenever
-- the autoLootDefault CVar is on and the AUTOLOOTTOGGLE modifier isn't held. The second case also
-- covers containers and objects the game opens as manual loot.
local function wanted(isAutoLoot)
    if (plumberLoots() and ns.LeftTo(module, "Plumber")) or isMasterLooter() then return false end
    if isAutoLoot then return true end
    return module.db.always and C_CVar.GetCVarBool("autoLootDefault") and not IsModifiedClick("AUTOLOOTTOGGLE")
end

-- Plays the bags-full sound, once per loot.
local function bagsFull()
    if sounded or not module.db.fullSound then return end
    sounded = true
    PlaySound(soundKit(module.db.sound))
end

-- Whether an item at or above the group's loot threshold would go to a roll. Master looter never
-- gets here (wanted() stands down), so only group loot and need before greed count.
local function forRoll(quality)
    if not (IsInGroup() and GetLootThreshold and Kit.IsNumber(quality)) then return false end
    local GetLootMethod = C_PartyInfo and C_PartyInfo.GetLootMethod
    local methods = Enum.LootMethod
    if not (GetLootMethod and methods) then return false end
    local method = GetLootMethod()
    if method ~= methods.Group and method ~= methods.Needbeforegreed then return false end
    local threshold = GetLootThreshold()
    return Kit.IsNumber(threshold) and quality >= threshold
end

-- Whether `quantity` of the item `link` has room in the bags: space on a stack already carried, a
-- free keyring slot for a key, or a free slot in a bag whose family takes it (0 takes anything).
-- Unknown answers (item not cached, API missing) count as room, so the server has the last word.
local function hasRoom(link, quantity)
    local GetInfo, GetFamily = C_Item and C_Item.GetItemInfo, C_Item and C_Item.GetItemFamily
    local Container = C_Container
    if not (GetInfo and GetFamily and Container and Container.GetContainerNumFreeSlots) then return true end
    local stack = select(8, GetInfo(link))
    if not Kit.IsNumber(stack) then return true end
    quantity = Kit.IsNumber(quantity) and quantity > 0 and quantity or 1
    local family = GetFamily(link)
    family = Kit.IsNumber(family) and family or 0
    if stack > 1 then
        local have = C_Item.GetItemCount(link)
        if Kit.IsNumber(have) and have > 0 and (stack - have % stack) % stack >= quantity then return true end
    end
    local keyring = Enum.BagIndex and Enum.BagIndex.Keyring
    if keyring and bit.band(family, KEY_FAMILY) > 0 then
        local free = Container.GetContainerNumFreeSlots(keyring)
        if Kit.IsNumber(free) and free > 0 then return true end
    end
    for bag = BACKPACK_CONTAINER or 0, NUM_BAG_SLOTS or 4 do
        local free, bagFamily = Container.GetContainerNumFreeSlots(bag)
        if Kit.IsNumber(free) and free > 0
            and (not Kit.IsNumber(bagFamily) or bagFamily == 0 or bit.band(family, bagFamily) > 0) then
            return true
        end
    end
    return false
end

-- Whether to ask for `slot` now. Money and currency always; an item when it isn't for a roll and
-- has room. A full-bags miss plays the sound and brings the window back, so it can be dealt with.
local function takeable(slot)
    local itemType = Enum.LootSlotType and Enum.LootSlotType.Item
    if not (GetLootSlotType and GetLootSlotInfo and GetLootSlotLink and itemType) then return true end
    if GetLootSlotType(slot) ~= itemType then return true end
    local _, _, quantity, _, quality = GetLootSlotInfo(slot)
    if forRoll(quality) then return false end
    local link = GetLootSlotLink(slot)
    if not Kit.IsText(link) or hasRoom(link, quantity) then return true end
    bagsFull()
    showWindow()
    return false
end

-- What is still in the loot: slots not asked for (left for a roll, no room), and slots asked
-- for that the server hasn't cleared yet.
local function left()
    local mine, waiting = false, false
    for slot = 1, GetNumLootItems() do
        if LootSlotHasItem(slot) then
            if taken[slot] then waiting = true else mine = true end
        end
    end
    return mine, waiting
end

-- Shortly after taking, anything still in the loot makes the window visible again, so loot is
-- never stranded in an invisible window. Slots only waiting on the server get until LATE.
local function watch()
    check:Start(CHECK, function()
        if not active then return end
        local mine, waiting = left()
        waited = waited + CHECK
        if mine or (waiting and waited >= LATE) then
            showWindow()
        elseif waiting then
            watch()
        end
    end)
end

-- Requests the next slot in the queue that can be taken, then waits PACE for the one after it.
-- Room is checked at request time, so an earlier slot filling the bags counts. Once the queue is
-- empty, the leftover check starts.
local function step()
    if not active or stopped then
        wipe(queue)
        return
    end
    while #queue > 0 do
        local slot = table.remove(queue, 1)
        if LootSlotHasItem(slot) and not taken[slot] and takeable(slot) then
            taken[slot] = true
            LootSlot(slot)
            if #queue > 0 then
                pace:Start(PACE, step)
                return
            end
        end
    end
    watch()
end

-- Whether a slot holds money or currency, which never needs bag room.
local function notItem(slot)
    local itemType = Enum.LootSlotType and Enum.LootSlotType.Item
    return GetLootSlotType ~= nil and itemType ~= nil and GetLootSlotType(slot) ~= itemType
end

-- Queues every slot not yet requested and starts on them: money and currency first (they never
-- need room, so full bags stopping the items can't strand them), then items last to first.
local function takeAll()
    if not active or stopped then return end
    pace:Cancel()
    wipe(queue)
    local items = {}
    for slot = GetNumLootItems(), 1, -1 do
        if LootSlotHasItem(slot) and not taken[slot] then
            if notItem(slot) then queue[#queue + 1] = slot else items[#items + 1] = slot end
        end
    end
    for _, slot in ipairs(items) do queue[#queue + 1] = slot end
    step()
end

-- Retry after LOOT_SLOT_CHANGED: re-request reset slots (the leftover check follows the queue).
local function retake()
    takeAll()
end

-- Starts a loot session, or tops up the current one when called again (LOOT_OPENED after
-- LOOT_READY).
local function start(isAutoLoot)
    if active then
        takeAll()
        return
    end
    if not wanted(isAutoLoot) then return end
    active, stopped, waited = true, false, 0
    wipe(taken)
    hideWindow()
    takeAll()
end

local function reset()
    active, stopped, sounded, waited = false, false, false, 0
    wipe(taken)
    wipe(queue)
    retry:Cancel()
    pace:Cancel()
    check:Cancel()
    showWindow()
end

-- Turns the game's Auto Loot on (the setting is account-wide) when the option asks for it.
local function autoLootOn()
    -- A CVar change from addon code can be blocked in combat: wait for it to end.
    if InCombatLockdown() then return Kit.AfterCombat(function() if module.enabled then autoLootOn() end end) end
    if module.db.autoLootOn and C_CVar and C_CVar.GetCVarBool and not C_CVar.GetCVarBool("autoLootDefault") then
        C_CVar.SetCVar("autoLootDefault", "1")
    end
end

-- SpeedyAutoLoot keeps its settings in SpeedyAutoLootDB.global: enableSound (bags-full sound, off
-- by default there), InventoryFullSound (a sound kit ID) and alwaysEnableAutoLoot.
local function importSpeedy()
    local db = type(SpeedyAutoLootDB) == "table" and type(SpeedyAutoLootDB.global) == "table" and SpeedyAutoLootDB.global
    if not db then return false end
    module.db.fullSound = db.enableSound == true
    for name in pairs(SOUNDS) do
        if db.InventoryFullSound == soundKit(name) then module.db.sound = name end
    end
    module.db.autoLootOn = db.alwaysEnableAutoLoot == true
end

local replaced = ns.Replaces(module, {
    addon = "SpeedyAutoLoot", import = importSpeedy, notice = { L.FASTLOOT_SPEEDY, L.FASTLOOT_SPEEDY_DESC },
    notices = module.notice,
})

module.OnEnable = function(self)
    if not replaced.Enable() then return end
    autoLootOn()
    local anim = fade()
    if anim then
        self:HookScript(anim, "OnPlay", onFadePlay)
        self:HookScript(anim, "OnFinished", onFadeEnd)
    end
    self:On("LOOT_READY", function(_, isAutoLoot)
        if module.db.speed == "instant" then start(isAutoLoot) end
    end)
    self:On("LOOT_OPENED", function(_, isAutoLoot)
        -- Entry point for the "window" speed, and a second chance for "instant" because the
        -- client does not always fire LOOT_READY. start() tops up an active session, and checks
        -- wanted() itself for a new one.
        start(isAutoLoot)
        if active and not stopped then hideWindow() end
    end)
    self:On("LOOT_SLOT_CHANGED", function(_, slot)
        if not active or not Kit.IsNumber(slot) then return end
        taken[slot] = nil
        retry:Start(RETRY, retake)
    end)
    self:On("LOOT_SLOT_CLEARED", function(_, slot)
        if active and Kit.IsNumber(slot) then taken[slot] = true end
    end)
    -- Matched by message text against the GlobalStrings named in STOP_ERRORS (looked up in _G so
    -- a string missing on this client is simply skipped).
    self:On("UI_ERROR_MESSAGE", function(_, _, message)
        if not active or not Kit.IsText(message) then return end
        for _, name in ipairs(STOP_ERRORS) do
            if _G[name] and message == _G[name] then
                stopped = true
                retry:Cancel()
                if name == "ERR_INV_FULL" or name == "ERR_ITEM_MAX_COUNT" then bagsFull() end
                showWindow()
                return
            end
        end
    end)
    self:On("LOOT_BIND_CONFIRM", showWindow)
    self:On("LOOT_CLOSED", reset)
end

module.OnDisable = function()
    replaced.Stop()
    reset()
end

module.OnOptionChanged = function(_, key)
    if not module.db.hideWindow then showWindow() end
    if key == "autoLootOn" then autoLootOn() end
    if key == "sound" then PlaySound(soundKit(module.db.sound)) end -- picking a sound plays it
end
