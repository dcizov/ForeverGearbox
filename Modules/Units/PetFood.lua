-- Pet Food (hunters): clicking the pet's happiness icon (PetFrameHappiness) opens a row of the
-- foods in the bags that the pet will eat; clicking one feeds it. Feeding is a spell cast, so the
-- row is secure action buttons, configured out of combat only (the game doesn't allow feeding in
-- combat anyway). It is the shared flyout (Core/Flyout.lua), as Blizzard's spell flyouts, opening
-- upward from the icon. Escape (UISpecialFrames) or a click anywhere else closes it.
--
-- Events: PLAYER_REGEN_DISABLED (closes the row before lockdown starts), GLOBAL_MOUSE_DOWN (a
-- click outside the row closes it). No settings beyond enabled.
local _, ns = ...
local L = ns.L

local module = ns.Register("ExtrasPetFood", L.PETFOOD_DESC, {
    enabled = true, -- class specific: IsAvailable keeps it idle for other classes
})
if not module then
    return
end

module.title = L.PETFOOD_TITLE
module.category = "character"

function module:IsAvailable()
    return select(2, UnitClass("player")) == "HUNTER" and C_PetInfo and C_PetInfo.CanPetEatItem ~= nil or false
end

local FEED_PET = 6991 -- Feed Pet spell ID; its localized name goes into the macro
local MAX_FOODS = 12 -- buttons in the row; extra food kinds are not shown
local Flyout = ns.Flyout

local overlay, bar

-- Item IDs of foods in the bags the current pet will eat (C_PetInfo.CanPetEatItem), each kind
-- once, in bag order. Reagent bag excluded: food can't go there.
local function foods()
    local found, seen = {}, {}
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local id = C_Container.GetContainerItemID(bag, slot)
            if id and not seen[id] and C_PetInfo.CanPetEatItem(id) then
                seen[id] = true
                found[#found + 1] = id
                if #found == MAX_FOODS then return found end
            end
        end
    end
    return found
end

-- Builds the row once. Each button runs a macro set in toggle(): "/cast Feed Pet" puts the spell
-- on the cursor and "/use item:<id>" applies it to that food.
local function createBar()
    bar = CreateFrame("Frame", "ForeverGearboxPetFood", UIParent)
    -- Escape closes it. Safe: it is only ever shown out of combat (closed at PLAYER_REGEN_DISABLED).
    tinsert(UISpecialFrames, "ForeverGearboxPetFood")
    bar:SetFrameStrata("DIALOG")
    bar:SetClampedToScreen(true)
    bar:Hide()
    -- The open border around the happiness icon the row comes out of, as an action button shows
    -- while its flyout is open; the strip's end tucks into it (Flyout.OFFSET).
    bar.opener = Flyout.Border(bar, PetFrameHappiness)
    bar.background = Flyout.Strip(bar)
    bar.buttons = {}
    for i = 1, MAX_FOODS do
        local button = Flyout.Button(bar, Flyout.BUTTON)
        button:SetAttribute("type", "macro")
        button:SetScript("OnEnter", function(self)
            if GameTooltip:IsForbidden() then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(self.itemID)
            ns.Hint(GameTooltip, L.PETFOOD_CLICK_TO_FEED)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", GameTooltip_Hide)
        -- Replaces Flyout.Button's PostClick: also closes the row. Hiding a frame with secure
        -- children is blocked in combat, hence the guard.
        button:SetScript("PostClick", function(self)
            self:SetChecked(false)
            if not InCombatLockdown() then bar:Hide() end
        end)
        bar.buttons[i] = button
    end
end

-- Opens or closes the row. Every attribute change happens here, out of combat.
local function toggle()
    if InCombatLockdown() then
        ns.Refuse(L.PETFOOD_IN_COMBAT)
        return
    end
    if bar and bar:IsShown() then
        bar:Hide()
        return
    end
    local list = foods()
    if #list == 0 then
        ns.Refuse(L.PETFOOD_NONE)
        return
    end
    if not bar then createBar() end
    local spell = C_Spell.GetSpellName(FEED_PET) or "Feed Pet"
    for i, button in ipairs(bar.buttons) do
        local id = list[i]
        button.itemID = id
        if id then
            button.icon:SetTexture(C_Item.GetItemIconByID(id))
            local count = C_Item.GetItemCount(id)
            button.Count:SetText(count > 1 and count or "")
            button:SetAttribute("macrotext", ("/cast %s\n/use item:%d"):format(spell, id))
            button:Show()
        else
            button:Hide()
        end
    end
    -- Sideways from the pet frame where it usually sits; up or down near the screen's bottom or top.
    local direction = Flyout.DirectionFor(PetFrameHappiness)
    Flyout.SetDirection(bar.background, direction, Flyout.BUTTON)
    for i, button in ipairs(bar.buttons) do
        button:ClearAllPoints()
        button:SetPoint(Flyout.LinePoint(i, direction, Flyout.BUTTON))
    end
    bar:SetSize(Flyout.LineSize(#list, direction, Flyout.BUTTON))
    Flyout.SetCount(bar.background, #list)
    Flyout.Attach(bar, PetFrameHappiness, direction)
    bar:Show()
end

-- A clickable layer over Blizzard's happiness icon, which keeps showing its own tooltip.
local function createOverlay()
    local icon = PetFrameHappiness
    overlay = CreateFrame("Button", nil, icon)
    overlay:SetAllPoints(icon)
    overlay:SetFrameLevel(icon:GetFrameLevel() + 2)
    overlay:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    overlay:SetScript("OnClick", toggle)
    overlay:SetScript("OnEnter", function(self)
        local onEnter = icon:GetScript("OnEnter")
        if onEnter then onEnter(icon) elseif not GameTooltip:IsForbidden() then GameTooltip:SetOwner(self, "ANCHOR_RIGHT") end
        ns.Hint(GameTooltip, L.PETFOOD_HINT)
        GameTooltip:Show()
    end)
    overlay:SetScript("OnLeave", GameTooltip_Hide)
end

module.OnEnable = function(self)
    if not PetFrameHappiness then return end
    if not overlay then createOverlay() end
    overlay:Show()
    self:On("PLAYER_REGEN_DISABLED", function() if bar then bar:Hide() end end)
    -- A click anywhere but the row or the icon closes it, as Blizzard's flyouts do.
    self:On("GLOBAL_MOUSE_DOWN", function()
        if not (bar and bar:IsShown()) or InCombatLockdown() then return end
        if bar:IsMouseOver() or (overlay and overlay:IsMouseOver()) then return end
        bar:Hide()
    end)
end

module.OnDisable = function()
    if overlay then overlay:Hide() end
    if bar and not InCombatLockdown() then bar:Hide() end
end
