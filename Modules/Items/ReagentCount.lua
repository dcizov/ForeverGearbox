-- Reagent Counts (module ExtrasReagentCount): item tooltip lines for items whose use-spell is a
-- trade-skill recipe (recipe items, bundles you open). Lists each required reagent as have/need
-- (bags + bank + reagent bank), red when short, plus a "can make N" line when N > 1.
--
-- The recipe is resolved via C_Item.GetItemSpell -> C_TradeSkillUI.GetRecipeSchematic and cached
-- per item ID for the session. Only the first reagent option of each required slot is counted.
-- Hooks: module:OnItemInfo (Kit's item tooltip pipeline). Settings: enabled only.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasReagentCount", L.REAGENTS_DESC, {
    enabled = true,
})
if not module then
    return
end

module.title = ns.Title(L.REAGENTS_TITLE)
module.category = "professions"

-- Hidden from the module list on clients without the recipe schematic API.
function module:IsAvailable()
    return C_TradeSkillUI ~= nil and C_TradeSkillUI.GetRecipeSchematic ~= nil and C_Item.GetItemSpell ~= nil
end

local RED = { 1, 0.125, 0.125 }
local CLASS_ENHANCEMENT = 8 -- enchant scrolls: their spell is the enchant, not a recipe
local cache = {} -- item ID -> { reagents = { {itemID|currencyID, need} }, output }, or false for "no recipe"

-- The cached recipe info for an item, or false. Uncached item data returns false without caching,
-- so the next tooltip after the data arrives gets a real answer.
local function reagentsOf(itemID)
    if cache[itemID] ~= nil then return cache[itemID] end
    if C_Item.IsItemDataCachedByID and not C_Item.IsItemDataCachedByID(itemID) then
        if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
        return false
    end
    local info = false
    local classID = select(6, C_Item.GetItemInfoInstant(itemID))
    local _, spellID = C_Item.GetItemSpell(itemID)
    local schematic = spellID and classID ~= CLASS_ENHANCEMENT
        and select(2, pcall(C_TradeSkillUI.GetRecipeSchematic, spellID, false))
    -- GetRecipeSchematic throws for spells that are not recipes, hence the pcall above.
    if type(schematic) ~= "table" then schematic = nil end
    if schematic and schematic.reagentSlotSchematics then
        local reagents = {}
        for _, slot in ipairs(schematic.reagentSlotSchematics) do
            local first = slot.required and slot.reagents and slot.reagents[1]
            if first and (first.itemID or first.currencyID) then
                reagents[#reagents + 1] = { itemID = first.itemID, currencyID = first.currencyID,
                    need = slot.quantityRequired or 1 }
            end
        end
        if #reagents > 0 then info = { reagents = reagents, output = schematic.outputItemID } end
    end
    cache[itemID] = info
    return info
end

-- Tooltip callback. canMake is the minimum over reagents of floor(have / need).
local function addLines(tooltip, data)
    local itemID = Kit.ItemTooltip.ItemID(data)
    local info = itemID and reagentsOf(itemID)
    if not info then return end
    local canMake
    for _, reagent in ipairs(info.reagents) do
        local name, have
        if reagent.itemID then
            name = C_Item.GetItemNameByID(reagent.itemID) or L.STOCKPILE_ITEM_N:format(reagent.itemID)
            have = C_Item.GetItemCount(reagent.itemID, true, false, true)
        else
            local currency = C_CurrencyInfo.GetCurrencyInfo(reagent.currencyID)
            name, have = currency and currency.name, currency and currency.quantity
        end
        if name and have then
            local enough = have >= reagent.need
            Kit.ItemTooltip.AddInfo(tooltip, name, have .. "/" .. reagent.need, enough and "white" or RED)
            local makes = math.floor(have / reagent.need)
            canMake = canMake and math.min(canMake, makes) or makes
        end
    end
    if info.output and canMake and canMake > 1 then
        Kit.ItemTooltip.AddInfo(tooltip, L.REAGENTS_CAN_MAKE:format(canMake), "", "gold", "inline")
    end
end

module.OnEnable = function(self)
    self:OnItemInfo(addLines)
end
