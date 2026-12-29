-- Ammo Count (module ExtrasAmmoCount).
--
-- Draws the carried count of the ammo in the ammo slot (inventory slot 0) on the bag-bar button of
-- the first quiver or ammo pouch (CharacterBag0Slot..CharacterBag3Slot), colored by the high/mid
-- thresholds. When the count drops to warnAt or below, a centered warning frame shows and the chosen
-- sound plays: each time the count changes while low (`soundWhen` "each"), or
-- once per low stretch ("once"). Choosing a sound in the options plays it. The warning frame is
-- positioned through Kit.EditMode.
--
-- Events: BAG_UPDATE, PLAYER_ENTERING_WORLD, UNIT_INVENTORY_CHANGED (player), coalesced to 0.1 s.
-- Settings: size, colors, high, mid, warnAt, sound, soundKey, soundWhen, showSpace, buy, buyTo,
-- buyAmount, chat, x, y, scale (x/y/scale are written by Edit Mode).
--
-- Quiver space: the quivers and ammo pouches' slots times the ammo's stack size, less the ammo in
-- them. Shown on the bag button ("820/1600" with showSpace "both") and always in its tooltip.
-- Buying: at a merchant who sells the ammo in the ammo slot, buys up to the quiver's room ("fill",
-- whole stacks so nothing spills into the bags) or until you carry buyAmount ("amount"). Through
-- Stockpile's buyer when that module is on (its spend limit and summary), else lot by lot here, as
-- much as the money allows. Ammo Count decides how much; Stockpile only does the buying.
-- While QuiverCount is loaded the module stays idle and shows a notice (ns.Replaces in Core.lua);
-- QuiverCountDB is imported once per account.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasAmmoCount", L.AMMO_DESC, {
    enabled = false, -- class specific: off until the player turns it on
    size = 13,
    colors = true,
    high = 400, -- white at this many or more
    mid = 150,  -- yellow at this many or more, red below
    warnAt = 200,
    sound = true,
    soundKey = "RAID_WARNING",
    soundWhen = "each",
    showSpace = "count", -- the bag button: "count", or "both" (count/room in the quiver)
    buy = false,         -- buy the equipped ammo at merchants
    buyTo = "fill",      -- "fill" the quiver or pouch, or up to buyAmount
    buyAmount = 1000,
    chat = true,         -- "Bought N arrows." after buying here
    x = 0,
    y = 250,
    scale = 100,
})

module.title = L.AMMO_TITLE
module.category = "items"

module.options = {
    { key = "size", name = L.AMMO_SIZE, description = L.AMMO_SIZE_DESC, min = 10, max = 18, step = 1, format = "%d" },
    { key = "colors", advanced = true, name = L.AMMO_COLORS, description = L.AMMO_COLORS_DESC },
    { key = "warnAt", editMode = true, name = L.AMMO_WARN, description = L.AMMO_WARN_DESC, section = L.AMMO_SECTION_WARNING,
      min = 0, max = 1000, step = 50, zero = L.SLIDER_OFF },
    { key = "sound", name = L.AMMO_SOUND, description = L.AMMO_SOUND_DESC, section = L.AMMO_SECTION_WARNING },
    { key = "soundKey", advanced = true, name = L.WHICH_SOUND, description = L.AMMO_SOUND_KEY_DESC, section = L.AMMO_SECTION_WARNING,
      requires = "sound",
      choices = { { "RAID_WARNING", L.AMMO_SOUND_RAID }, { "READY_CHECK", L.AMMO_SOUND_READY } } },
    { key = "showSpace", advanced = true, name = L.AMMO_SHOW_SPACE, description = L.AMMO_SHOW_SPACE_DESC,
      choices = { { "count", L.AMMO_SHOW_COUNT }, { "both", L.AMMO_SHOW_BOTH } } },
    { key = "buy", name = L.AMMO_BUY, description = L.AMMO_BUY_DESC, section = L.AMMO_SECTION_BUY },
    { key = "buyTo", advanced = true, name = L.AMMO_BUY_TO, description = L.AMMO_BUY_TO_DESC, section = L.AMMO_SECTION_BUY,
      requires = "buy", choices = { { "fill", L.AMMO_BUY_FILL }, { "amount", L.AMMO_BUY_AMOUNT } } },
    { key = "buyAmount", advanced = true, name = L.AMMO_BUY_COUNT, description = L.AMMO_BUY_COUNT_DESC, section = L.AMMO_SECTION_BUY,
      requires = "buy", min = 200, max = 6000, step = 200 },
    { key = "chat", advanced = true, name = L.CHAT_MESSAGES, description = L.AMMO_CHAT_DESC, section = L.AMMO_SECTION_BUY,
      requires = "buy" },
    { key = "soundWhen", advanced = true, name = L.AMMO_SOUND_WHEN, description = L.AMMO_SOUND_WHEN_DESC, section = L.AMMO_SECTION_WARNING,
      requires = "sound", choices = { { "each", L.AMMO_SOUND_EACH }, { "once", L.AMMO_SOUND_ONCE } } },
}

-- Two warning sounds; any other saved choice reads as the raid warning.
local SOUND_KITS = { RAID_WARNING = "RAID_WARNING", READY_CHECK = "READY_CHECK" }

local function playWarning()
    PlaySound(SOUNDKIT[SOUND_KITS[module.db.soundKey] or "RAID_WARNING"]) -- the sound effects channel, as the game's own warnings
end

local AMMO_SLOT = 0
local QUIVER, POUCH = 1, 2 -- bag families
local BAG_BUTTONS = { "CharacterBag0Slot", "CharacterBag1Slot", "CharacterBag2Slot", "CharacterBag3Slot" }
local RED, YELLOW, WHITE = Kit.Colors.red, Kit.Colors.gold, Kit.Colors.white

local labels = {}   -- bag button -> our FontString
local muted = {}    -- label we hid -> its original alpha, restored by mute(button, false)
local warning       -- the low-ammo frame, created on first enable
local warned = false -- sound already played for the current low stretch; reset once above warnAt
local lastCount     -- the count the last sound was for ("each" mode)

-- Copies QuiverCountDB into our settings. Run through ns.ImportOnce by ns.Replaces; returning
-- false (QuiverCount not loaded, so its saved variable is absent) makes it retry next session.
local function importQuiverCount()
    local old, db = QuiverCountDB, module.db
    if type(old) ~= "table" then return false end
    local clamp = ns.ClampInt
    db.size = clamp(old.fontSize, 10, 18) or db.size
    if type(old.thresholds) == "table" then
        db.high = clamp(old.thresholds.high, 0, 10000) or db.high
        db.mid = clamp(old.thresholds.mid, 0, 10000) or db.mid
    end
    if old.useSolidColor == true then db.colors = false end
    if old.lowAmmoEnabled == false then
        db.warnAt = 0
    else
        db.warnAt = clamp(old.lowAmmoThreshold, 0, 1000) or db.warnAt
    end
    if type(old.lowAmmoSoundEnabled) == "boolean" then db.sound = old.lowAmmoSoundEnabled end
    if type(old.lowAmmoSoundKey) == "string" and SOUND_KITS[old.lowAmmoSoundKey] then db.soundKey = old.lowAmmoSoundKey end
    module:Print(L.AMMO_TAKEN_OVER)
end

-- Localized ammo word for the warning. Projectile subclass 2 = arrow, 3 = bullet.
local function noun(itemID)
    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
    if classID == Enum.ItemClass.Projectile then
        if subclassID == 2 then return L.AMMO_ARROWS end
        if subclassID == 3 then return L.AMMO_BULLETS end
    end
    return L.AMMO_AMMO
end

local function colorFor(count)
    if not module.db.colors then return WHITE end
    if count >= module.db.high then return WHITE end
    if count >= module.db.mid then return YELLOW end
    return RED
end

-- Hides (alpha 0) or restores the bag button's own count labels so ours is readable. Alpha is used
-- instead of Hide() because Blizzard code and Bag Slot Counter call Show() on these labels freely.
local function mute(button, hide)
    for _, label in ipairs({ button.Count, button.FreeSlotCount, button.Stock }) do
        if type(label) == "table" then -- not every client/skin creates all three
            if hide and not muted[label] then
                muted[label] = label:GetAlpha() or 1
                label:SetAlpha(0)
            elseif not hide and muted[label] then
                label:SetAlpha(muted[label])
                muted[label] = nil
            end
        end
    end
end

-- Our count label on `button`, created once and re-fonted on every call so size changes apply.
local function labelFor(button)
    local text = labels[button]
    if not text then
        text = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        labels[button] = text
    end
    local file = NumberFontNormal:GetFont()
    if file then text:SetFont(file, module.db.size, "OUTLINE") end
    text:ClearAllPoints()
    text:SetPoint("CENTER", button, "CENTER", 0, -11)
    return text
end

-- The outer frame is what Edit Mode moves; scale goes on `inner` so scaling keeps the center fixed.
local function createWarningFrame()
    warning = CreateFrame("Frame", nil, UIParent)
    warning:SetSize(420, 40)
    warning:SetFrameStrata("HIGH")
    warning.inner = CreateFrame("Frame", nil, warning)
    warning.inner:SetSize(420, 40)
    warning.inner:SetPoint("CENTER")
    -- The game's red error text: its font (ErrorFont, UIErrorsFrame.xml) and colour.
    warning.text = warning.inner:CreateFontString(nil, "OVERLAY", "ErrorFont")
    warning.text:SetPoint("CENTER")
    warning.text:SetTextColor(unpack(Kit.Colors.red))
    warning:Hide()
end

local function placeWarning()
    warning.inner:SetScale(module.db.scale / 100)
    warning:ClearAllPoints()
    warning:SetPoint("CENTER", UIParent, "CENTER", module.db.x, module.db.y)
end

local update -- forward declaration; assigned below
local hookTooltip -- below, with the quiver space

-- Edit Mode preview callback: shows a sample warning while editing; on exit, update() restores the
-- real state (shown only if actually low).
local function showEditModePreview(active)
    if not active then return update() end
    warning.text:SetText(L.AMMO_WARNING:format(module.db.warnAt, L.AMMO_ARROWS))
    warning:Show()
end

local function clearLabels()
    for button, text in pairs(labels) do
        text:Hide()
        mute(button, false)
    end
end

-- The quivers and ammo pouches: their bags, slots, and how much of `itemID` they hold. Room is
-- the empty slots times the stack size plus what the part-filled stacks can still take.
local function quiverSpace(itemID)
    local stack = itemID and C_Item.GetItemMaxStackSizeByID(itemID) -- nil until the item is loaded
    if not (Kit.IsNumber(stack) and stack > 0) then stack = 200 end
    local space = { bags = {}, slots = 0, free = 0, held = 0, room = 0, stack = stack }
    for bag = 1, 4 do
        local _, family = C_Container.GetContainerNumFreeSlots(bag)
        if family == QUIVER or family == POUCH then
            space.bags[#space.bags + 1] = bag
            local slots = C_Container.GetContainerNumSlots(bag) or 0
            space.slots = space.slots + slots
            for slot = 1, slots do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if not info then
                    space.free = space.free + 1
                    space.room = space.room + stack
                elseif info.itemID == itemID then
                    space.held = space.held + (info.stackCount or 0)
                    space.room = space.room + math.max(0, stack - (info.stackCount or 0))
                end
            end
        end
    end
    space.capacity = space.held + space.room
    return space
end
ns.Test.AmmoCount = { Space = quiverSpace } -- for the checks

local replaced -- ns.Replaces handle, assigned after importQuiverCount and update exist

-- The bag button's tooltip gets the ammo and the room left.
local tipHooked = {}
hookTooltip = function(button)
    if tipHooked[button] then return end
    tipHooked[button] = true
    button:HookScript("OnEnter", function(self)
        local itemID = replaced.Running() and labels[self] and labels[self]:IsShown() and GetInventoryItemID("player", AMMO_SLOT)
        if not itemID or GameTooltip:IsForbidden() then return end
        local space = quiverSpace(itemID)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.AMMO_TIP_HEAD, 1, 0.82, 0)
        GameTooltip:AddDoubleLine(L.AMMO_TIP_CARRIED, tostring(C_Item.GetItemCount(itemID, false) or 0), 1, 1, 1, 1, 1, 1)
        GameTooltip:AddDoubleLine(L.AMMO_TIP_ROOM, L.AMMO_TIP_ROOM_VALUE:format(space.room, space.free, space.slots),
            1, 1, 1, 1, 1, 1)
        GameTooltip:Show()
    end)
end

-- Buying ---------------------------------------------------------------------------------------------

-- How many to buy of the equipped ammo, exactly: the quiver's room ("fill"), or what's missing to
-- buyAmount ("amount"). Merchants sell single arrows out of a bundle (BuyMerchantItem counts
-- items), so nothing spills into the other bags and nothing goes over. 0 when nothing is needed.
local function wantedAmmo(itemID)
    local count = C_Item.GetItemCount(itemID, false) or 0
    if module.db.buyTo == "fill" then
        local space = quiverSpace(itemID)
        return #space.bags > 0 and space.room or math.max(0, module.db.buyAmount - count)
    end
    return math.max(0, module.db.buyAmount - count)
end

local function merchantSlot(itemID)
    for index = 1, GetMerchantNumItems() do
        if GetMerchantItemID(index) == itemID then
            local info = C_MerchantFrame.GetItemInfo(index)
            if info and info.isPurchasable ~= false and not info.hasExtendedCost then
                return index, math.max(info.stackCount or 1, 1), info.price or 0, info.numAvailable
            end
        end
    end
end

local ARRIVED = 3 -- seconds after buying, when what came is counted

local buyTimer = Kit.Timer(module)
local function buyAmmo(tries)
    if not (module.db.buy and replaced.Running()) then return end
    local itemID = GetInventoryItemID("player", AMMO_SLOT)
    if not itemID then return end
    local index, bundle, price, available = merchantSlot(itemID)
    if not index then return end
    local amount = wantedAmmo(itemID, bundle)
    if amount <= 0 then return end
    local Stockpile = ns.Stockpile
    if Stockpile.Ready() then
        local ok, reason = Stockpile.BuyNow({ [itemID] = amount }, true) -- exactly: nothing may spill
        if not ok and reason == "STOCKPILE_BUSY" and (tries or 0) < 10 then
            buyTimer:Start(1, function() buyAmmo((tries or 0) + 1) end)
        end
        return
    end
    -- Stockpile is off: buy here, as much as the stock (-1: endless) and the money allow, in lots the
    -- merchant accepts.
    if Kit.IsNumber(available) and available >= 0 then amount = math.min(amount, available * bundle) end
    if price > 0 then amount = math.min(amount, math.floor(GetMoney() * bundle / price)) end
    local lot = math.max(1, GetMerchantItemMaxStack(index) or bundle)
    local left, before = amount, C_Item.GetItemCount(itemID, false) or 0
    while left > 0 do
        local n = math.min(lot, left)
        BuyMerchantItem(index, n)
        left = left - n
    end
    if amount <= 0 then return end
    -- What came, not what was asked for: full bags or an empty merchant send nothing.
    Kit.After(module, ARRIVED, function()
        local got = math.min(amount, (C_Item.GetItemCount(itemID, false) or 0) - before)
        if got > 0 then module:Print(L.AMMO_BOUGHT:format(got)) end
    end)
end
ns.Test.AmmoCount.Buy = buyAmmo
ns.Test.AmmoCount.Wanted = wantedAmmo

update = function()
    clearLabels()
    if not replaced.Running() then -- module off, or idle because QuiverCount is loaded
        if warning then warning:Hide() end
        return
    end
    local itemID = GetInventoryItemID("player", AMMO_SLOT)
    local count = itemID and C_Item.GetItemCount(itemID, false) or 0
    if itemID then
        for bag = 1, 4 do
            local _, family = C_Container.GetContainerNumFreeSlots(bag)
            local button = _G[BAG_BUTTONS[bag]]
            -- Label the first quiver/pouch found; the count is the same on any of them.
            if button and (family == QUIVER or family == POUCH) then
                mute(button, true)
                local text = labelFor(button)
                local color = colorFor(count)
                text:SetTextColor(color[1], color[2], color[3])
                if module.db.showSpace == "both" then
                    text:SetText(count .. "/" .. quiverSpace(itemID).capacity)
                else
                    text:SetText(count)
                end
                text:Show()
                hookTooltip(button)
                break
            end
        end
    end
    local low = itemID ~= nil and module.db.warnAt > 0 and count <= module.db.warnAt
    warning.low = low
    if low then
        warning.text:SetText(L.AMMO_WARNING:format(count, noun(itemID)))
        warning:Show()
        local again = module.db.soundWhen == "each" and lastCount ~= nil and count < lastCount
        if module.db.sound and (not warned or again) then playWarning() end
        warned, lastCount = true, count
    else
        warned, lastCount = false, nil
        if not Kit.EditMode.IsActive() then warning:Hide() end
    end
end

local updateSoon = Kit.Coalesce(module, 0.1, update)

replaced = ns.Replaces(module, {
    addon = "QuiverCount", import = importQuiverCount, notice = { L.AMMO_OLD, L.AMMO_OLD_DESC },
})

module.OnEnable = function(self)
    if not replaced.Enable() then return end
    if not warning then createWarningFrame() end
    placeWarning()
    self:On("BAG_UPDATE", updateSoon)
    self:On("PLAYER_ENTERING_WORLD", updateSoon)
    self:OnUnit("UNIT_INVENTORY_CHANGED", { "player" }, updateSoon)
    -- After the merchant's list is in (and after Stockpile's own run starts).
    self:On("MERCHANT_SHOW", function() buyTimer:Start(0.5, function() buyAmmo(0) end) end)
    Kit.EditMode.Register(self, warning, L.AMMO_WARNING_LABEL, placeWarning, showEditModePreview)
    update()
end

module.OnDisable = function()
    replaced.Stop()
    clearLabels()
    if warning then
        warning.low = false
        warning:Hide()
    end
    warned, lastCount = false, nil
end

module.OnOptionChanged = function(_, key)
    if key == "soundKey" then playWarning() end -- a preview
    if replaced.Running() then
        warned = true -- moving a threshold in the options must not trigger the sound
        lastCount = nil
        update()
    end
end
