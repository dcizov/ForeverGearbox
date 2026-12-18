-- Auto Need: in a group loot roll, rolls Need on companion pets, mounts and toys the player may
-- Need on and hasn't collected yet. Every other roll is left to the player, and so is Blizzard's
-- "binds when picked up" confirmation: that decision is the player's (since 2026-12-17; it used to
-- be clicked for them).
--
-- Events: START_LOOT_ROLL (rollID, rollTime, lootHandle). Settings: chat.
--
-- Rolls already open when the module starts (a /reload or login mid-roll) are
-- read from GetActiveLootRollIDs, or from Blizzard's GroupLootFrame1..4 on clients without it.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasAutoNeed", L.AUTONEED_DESC, {
    enabled = true,
    chat = true,
})
if not module then
    return
end

module.title = ns.Title(L.AUTONEED_TITLE)
module.category = "automation"

module.options = { Kit.Options.Chat(L.AUTONEED_CHAT_DESC) }

-- Enum.ItemClass.Miscellaneous and its Companion Pets / Mount subclasses.
local MISC, PET, MOUNT = 15, 2, 5
local NEED = 1 -- RollOnLoot roll type: 0 pass, 1 need, 2 greed
local done = {}  -- rolls already handled, so a repeated event doesn't roll twice

-- Whether the player already has it (then leave it for someone else). Unknown counts as not
-- collected. GetMountInfoByID's 11th return is isCollected; GetPetInfoByItemID's 13th is speciesID,
-- and a pet species is "collected" once the per-species limit is reached.
local function collected(itemID, classID, subclassID)
    if classID == MISC and subclassID == MOUNT then
        local mountID = C_MountJournal and C_MountJournal.GetMountFromItem and C_MountJournal.GetMountFromItem(itemID)
        return mountID ~= nil and select(11, C_MountJournal.GetMountInfoByID(mountID)) == true
    elseif classID == MISC and subclassID == PET then
        local speciesID = C_PetJournal and C_PetJournal.GetPetInfoByItemID
            and select(13, C_PetJournal.GetPetInfoByItemID(itemID))
        if not speciesID then return false end
        local have, limit = C_PetJournal.GetNumCollectedInfo(speciesID)
        return Kit.IsNumber(have) and Kit.IsNumber(limit) and limit > 0 and have >= limit
    end
    return PlayerHasToy ~= nil and PlayerHasToy(itemID) == true
end

-- Toys are not an item class of their own, so they are recognised through C_ToyBox.
local function wanted(link)
    local itemID, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(link)
    if not itemID then return false end
    local kind = classID == MISC and (subclassID == PET or subclassID == MOUNT)
        or C_ToyBox ~= nil and C_ToyBox.GetToyInfo(itemID) ~= nil
    return kind and not collected(itemID, classID, subclassID)
end

local function onLootRoll(_, rollID)
    if not rollID or done[rollID] then return end
    -- GetLootRollItemInfo's 6th return is canNeed (class/usage restrictions already applied).
    local canNeed = select(6, GetLootRollItemInfo(rollID))
    local link = GetLootRollItemLink(rollID)
    if not (canNeed and Kit.IsText(link)) then return end
    done[rollID] = true
    if wanted(link) then
        RollOnLoot(rollID, NEED)
        module:Print(L.AUTONEED_ROLLED:format(link))
    end
end

-- The rolls open right now.
local function openRolls()
    if GetActiveLootRollIDs then return GetActiveLootRollIDs() or {} end
    local ids = {}
    for i = 1, NUM_GROUP_LOOT_FRAMES or 4 do
        local frame = _G["GroupLootFrame" .. i]
        if frame and frame:IsShown() and frame.rollID then ids[#ids + 1] = frame.rollID end
    end
    return ids
end

local catchUp = Kit.Timer(module)

module.OnEnable = function(self)
    wipe(done)
    self:On("START_LOOT_ROLL", onLootRoll)
    -- A moment after start, so the roll frames are up after a /reload.
    catchUp:Start(1, function()
        for _, rollID in ipairs(openRolls()) do onLootRoll(nil, rollID) end
    end)
end
