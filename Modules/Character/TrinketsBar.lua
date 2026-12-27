-- Trinkets, the bar (part of the GearboxTrinkets module; Trinkets.lua decides what is worn, listed and
-- put on): the bar's two buttons, the menu a right click opens, the buttons the keys click, and the
-- pulse when a used trinket is ready.
--
-- The bar is two bare action-bar-sized buttons; the menu is the shared flyout (Core/Flyout.lua),
-- opening upward from the slot as Blizzard's spell flyouts do. In the menu a click equips, an Alt-click
-- lists the trinket, a Ctrl-click makes it the slot's mount trinket, a right click cycles its priority.
--
-- Keys: Bindings.xml lists one per slot in the game's Keybindings. Each clicks a hidden secure button of
-- its own, which uses the slot on the press or the release as the player's action bars do (the bar's buttons
-- act on the mouse's release only). The key shows on the bar's button. Off, those buttons do nothing.
--
-- The bar is placed in Edit Mode (Kit.EditMode moves a plain anchor; the secure bar follows out of
-- combat). Secure buttons: made, shown, hidden and moved only out of combat. The menu is plain
-- buttons, so it opens in combat too.
--
-- Events: UPDATE_BINDINGS for the keys shown on the bar; GLOBAL_MOUSE_DOWN and Escape
-- (CloseSpecialWindows, hooked) close the menu.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit
local Flyout = ns.Flyout
local Trinkets = ns.Trinkets
local module = ns.Module("GearboxTrinkets")
assert(Trinkets and module, "TrinketsBar.lua loads after Trinkets.lua (ForeverGearbox.toc)")
local Bar = Trinkets.Bar
local SLOTS, worn = Trinkets.SLOTS, Trinkets.Worn

local SIZE = Flyout.BUTTON -- the bar's buttons
local BAR_GAP = 2 -- between them, the action bars' default padding
local MENU = Flyout.BUTTON -- the menu's buttons, as big as the bar's

local bar, buttons = nil, {} -- slot -> secure button
local keyButtons = {} -- slot -> the hidden secure button its key clicks
local KEY_BUTTON = { [13] = "ForeverGearboxTrinketKey1", [14] = "ForeverGearboxTrinketKey2" } -- as in Bindings.xml

-- What the game's Keybindings page calls the section and the two keys: it reads these globals.
_G.BINDING_HEADER_FOREVERGEARBOX = "ForeverGearbox"
for i, slot in ipairs(SLOTS) do
    _G["BINDING_NAME_CLICK " .. KEY_BUTTON[slot] .. ":LeftButton"] = L.TRINKETS_KEY:format(i)
end
local menu, entries = nil, {}
local refresh, openMenu, closeMenu, markSlots -- below

-- The bar -----------------------------------------------------------------------------------------

-- Edit Mode moves `anchor`, a plain frame of the bar's size; the secure bar gets the same numbers
-- rather than an anchor to it: anchoring a secure frame to another makes that one protected, and
-- Edit Mode can't move protected frames. Out of combat only for the bar.
local anchor

local function placeBar()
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
    if not active then placeBar() end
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
            self:SetChecked(Trinkets.Queued(self.slot) ~= nil)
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
            local status = Trinkets.Status(self.slot)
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
        button:SetChecked(Trinkets.Queued(slot) ~= nil)
    end
end

-- The ready pulse ---------------------------------------------------------------------------------

local PULSE_FOR = 2.1 -- seconds: three of the template's 0.7 s pulses
local pulseEnd = { [13] = Kit.Timer(module), [14] = Kit.Timer(module) }

local function stopPulse(slot)
    pulseEnd[slot]:Cancel()
    local button = buttons[slot]
    if not button then return end
    button.SpellHighlightAnim:Stop()
    button.SpellHighlightTexture:Hide()
end

-- Whether there was a button to pulse.
local function pulse(slot)
    local button = buttons[slot]
    if not button then return false end
    button.SpellHighlightTexture:Show()
    button.SpellHighlightAnim:Play()
    pulseEnd[slot]:Start(PULSE_FOR, function() stopPulse(slot) end)
    return true
end

-- The menu ----------------------------------------------------------------------------------------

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
            if module.db.priorityMode then
                Trinkets.CyclePriority(slot, self.itemID)
                Trinkets.CheckSoon()
                refresh()
            end
        elseif IsAltKeyDown() then
            Trinkets.ToggleList(slot, self.itemID)
            Trinkets.CheckSoon()
            refresh()
        elseif IsControlKeyDown() then
            Trinkets.ToggleMount(slot, self.itemID)
            Trinkets.CheckSoon()
            refresh()
        else
            closeMenu()
            Trinkets.Choose(slot, self.itemID)
        end
    end)
    button:SetScript("OnEnter", function(self)
        if GameTooltip:IsForbidden() then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.itemID)
        local pos, priority = Trinkets.Listed(menu.slot, self.itemID)
        if pos then
            local label = module.db.priorityMode and L.TRINKETS_PRIORITY_VALUE or L.TRINKETS_ROTATION_VALUE
            GameTooltip:AddLine(label:format(module.db.priorityMode and priority or pos), 1, 1, 1, true)
            if Trinkets.Asks(self.itemID) then GameTooltip:AddLine(L.TRINKETS_ASKS, 0.8, 0.8, 0.8, true) end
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

local function drawMenu()
    if not (menu and menu:IsShown()) then return end
    local slot = menu.slot
    local list = Trinkets.Choices(slot)
    if #list == 0 then return closeMenu() end
    local direction = menu.direction or "UP"
    Flyout.SetDirection(menu.background, direction, MENU)
    menu:SetSize(Flyout.LineSize(#list, direction, MENU))
    Flyout.SetCount(menu.background, #list)
    local mountID = Trinkets.MountIn(slot, list)
    for i, id in ipairs(list) do
        local button = entry(i)
        button.itemID = id
        button:ClearAllPoints()
        button:SetPoint(Flyout.LinePoint(i, direction, MENU))
        button.icon:SetTexture(C_Item.GetItemIconByID(id))
        setCooldown(button.cooldown, id)
        local pos, priority = Trinkets.Listed(slot, id)
        local mark = module.db.priorityMode and L.TRINKETS_PRIORITY_MARK or L.TRINKETS_ROTATION_MARK
        button.rank:SetText(pos and mark:format(module.db.priorityMode and priority or pos) or "")
        button.mount:SetText(mountID == id and L.TRINKETS_MOUNT_MARK or "")
        button:SetChecked(Trinkets.Queued(slot) == id)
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
    if #Trinkets.Choices(button.slot) == 0 then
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

-- What Trinkets.lua asks of the bar ---------------------------------------------------------------

Bar.Refresh = refresh -- redraws the bar and an open menu
Bar.CloseMenu = closeMenu
Bar.Pulse = pulse
Bar.StopPulse = stopPulse

-- The module turned on: the bar shows, once out of combat.
function Bar.Enable()
    Kit.AfterCombat(function()
        if not module.enabled then return end
        if not bar then createBar() end
        setKeyButtons(true)
        drawKeys()
        placeBar()
        bar:Show()
        Kit.EditMode.Register(module, anchor, L.TRINKETS_TITLE, placeBar, onEditMode)
        refresh()
    end)
    module:On("UPDATE_BINDINGS", drawKeys)
    -- Escape closes the menu. Not through UISpecialFrames: the menu opens in combat, and a table
    -- entry of ours would be read by the game's own Escape handling there.
    module:Hook("CloseSpecialWindows", function() closeMenu() end)
    -- A click anywhere but the menu or the bar closes the menu, as Blizzard's flyouts do.
    module:On("GLOBAL_MOUSE_DOWN", function()
        if not (menu and menu:IsShown()) then return end
        if menu:IsMouseOver() or (bar and bar:IsMouseOver()) then return end
        closeMenu()
    end)
end

-- The module turned off: the bar goes, once out of combat.
function Bar.Disable()
    for _, slot in ipairs(SLOTS) do stopPulse(slot) end
    closeMenu()
    Kit.AfterCombat(function()
        if module.enabled then return end
        if bar then bar:Hide() end
        setKeyButtons(false)
    end)
end

local Test = ns.Test.Trinkets
Test.OpenMenu = function(slot) if buttons[slot] then openMenu(buttons[slot], true) end end
Test.Entries = entries
Test.KeyButtons = keyButtons
Test.Buttons = buttons
