-- Buff Reminder, your own reminders: the window to pick them in (part of the ExtrasBuffReminder module;
-- BuffReminder.lua keeps the list and decides when one shows). A row of slots: a spell or item dropped on
-- the window is added, a right-click on a slot takes it out. Opened from the module's settings page,
-- closed with Escape. The slots only edit our list: nothing here is secure, and it works in combat.
local _, ns = ...
local L = ns.L
local Needs = ns.BuffReminder
local module = ns.Module("ExtrasBuffReminder")
assert(Needs and module, "BuffReminderOwn.lua loads after BuffReminder.lua (ForeverGearbox.toc)")

local SCALE = 0.8 -- ActionButtonTemplate at about the size of the macro window's icons
local SIZE = ns.Flyout.BUTTON * SCALE
local GAP, PAD = 6, 24

local window
local slots = {}

local function draw()
    if not window then return end
    local own = Needs.Own()
    for i, slot in ipairs(slots) do
        local entry = own[i]
        slot.entry = entry
        slot.icon:SetTexture(entry and (entry.item and C_Item.GetItemIconByID(entry.item)
            or entry.spell and C_Spell.GetSpellTexture(entry.spell)) or nil)
    end
end

-- Adds what is on the cursor. A spell's ID is GetCursorInfo's 4th value, an item's the 2nd.
local function receive()
    local kind, id, _, spellID = GetCursorInfo()
    if kind ~= "spell" and kind ~= "item" then return end
    local ok, why = Needs.AddOwn(kind, kind == "spell" and spellID or id)
    if ok then ClearCursor() else ns.Refuse(why) end
end

local function onEnter(slot)
    local entry = slot.entry
    if not entry or GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(slot, "ANCHOR_RIGHT")
    if entry.item then GameTooltip:SetItemByID(entry.item) else GameTooltip:SetSpellByID(entry.spell) end
    ns.Hint(GameTooltip, L.BUFFREM_OWN_REMOVE)
    GameTooltip:Show()
end

local function newSlot(i)
    local slot = CreateFrame("CheckButton", nil, window, "ActionButtonTemplate")
    slot:SetScale(SCALE)
    slot:SetSize(ns.Flyout.BUTTON, ns.Flyout.BUTTON)
    slot:SetPoint("TOPLEFT", window, "TOPLEFT", (PAD + (i - 1) * (SIZE + GAP)) / SCALE, -68 / SCALE)
    slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    slot:SetScript("OnClick", function(self, button)
        self:SetChecked(false)
        if GetCursorInfo() then
            receive()
        elseif button == "RightButton" and self.entry then
            Needs.RemoveOwn(self.entry)
            GameTooltip:Hide()
        end
    end)
    slot:SetScript("OnReceiveDrag", receive)
    slot:SetScript("OnEnter", onEnter)
    slot:SetScript("OnLeave", GameTooltip_Hide)
    slots[i] = slot
end

local function create()
    window = CreateFrame("Frame", "ForeverGearboxOwnReminders", UIParent)
    window:SetSize(PAD * 2 + Needs.MAX_OWN * (SIZE + GAP) - GAP, 156)
    window:SetPoint("TOP", 0, -135) -- where the game's own dialogs open
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:SetMovable(true) -- out of the way of the spellbook or bags
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window:SetScript("OnReceiveDrag", receive)
    window:SetScript("OnMouseUp", receive)
    window:Hide()
    tinsert(UISpecialFrames, window:GetName()) -- Escape closes it
    CreateFrame("Frame", nil, window, "DialogBorderTemplate")
    local title = window:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOP", 0, -18)
    title:SetText(L.BUFFREM_OWN)
    local hint = window:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hint:SetPoint("TOP", 0, -38)
    hint:SetWidth(window:GetWidth() - PAD * 2)
    hint:SetText(L.BUFFREM_OWN_HINT)
    for i = 1, Needs.MAX_OWN do newSlot(i) end
    local close = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    close:SetSize(120, 22)
    close:SetPoint("BOTTOM", 0, 16)
    close:SetText(CLOSE)
    close:SetScript("OnClick", function() window:Hide() end)
end

local function open()
    if not window then create() end
    draw()
    window:Show()
end

Needs.OnOwnChanged = function()
    draw()
    module.OnOptionChanged()
end

module.actions = {
    { name = L.BUFFREM_OWN, button = L.BUFFREM_OWN_BUTTON, description = L.BUFFREM_OWN_DESC, fn = open },
}

ns.OnModuleStop(module, function() if window then window:Hide() end end)

ns.Test.BuffReminderOwn = { Slots = slots, Window = function() return window end }
