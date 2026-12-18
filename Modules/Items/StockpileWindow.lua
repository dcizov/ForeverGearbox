-- Stockpile window: the UI half of the Stockpile module. Stockpile.lua (ns.Stockpile) owns the data
-- and purchasing; this file renders it and reports failures, and owns every entry point: the
-- module's actions, /stockpile (/sp), the addon compartment, and a side tab on the MerchantFrame.
--
-- Window: ButtonFrameTemplate ("ForeverGearboxStockpile", in UISpecialFrames so Escape
-- closes it), the vendor window's size (MerchantFrame: 336 x 444), with the add box in the strip
-- under the title, a WowScrollBoxList using ForeverGearboxRowTemplate from Stockpile.xml with the
-- Copy From (only while another character has a list) / cost / Buy Now in a 36 high button bar, with room
-- around the buttons. Items can be dropped from the cursor
-- anywhere on the window. While a vendor is open the window docks to MerchantFrame's right (to the
-- right of Keep or Toss's Make Room list when that is open beside it); otherwise it uses the free
-- position saved in module.db.window.
--
-- Leveling Route section: while a vendor is open, the list is followed by what Profession Leveling's
-- route (ns.SkillUp.RouteWanted) still has to buy and this vendor sells, each with a Buy button for
-- what the route needs, and Buy All on the section's header. Both go through Stockpile.BuyNow, so
-- whole bundles, the per-visit spending limit and the bag checks are the same as for the list.
-- Nothing of the route is bought without a click.
--
-- Updates are driven by Stockpile.Watch notifications (see the onChange table near the end); the
-- list refresh is coalesced to 0.2 s. If Stockpile.lua returned early (module not registered),
-- ns.Stockpile is nil and this file does nothing.
local _, ns = ...
local L = ns.L
local Stockpile = ns.Stockpile
if not Stockpile then
    return
end
local module = Stockpile.module

local ICON = "Interface\\Icons\\INV_Misc_Bag_10_Black"
local WIDTH, HEIGHT = 336, 444 -- MerchantFrame's size (Blizzard_UIPanels_Game/Mainline/MerchantFrame.xml)
local DOCK_GAP = 4 -- past the side tab on the vendor window's right edge
local FOOTER = 36 -- the button bar under the list, buttons with room around them
local FOOTER_PAD = 8
local ROW_HEIGHT = 44
-- PlayerTitleButtonTemplate's stripe (Blizzard_UIPanels_Game/Camelot/PaperDollFrame.xml).
local ROW_STRIPE = "UI-Character-Info-Line-Bounce2"

local frame, dataProvider, scrollBox, addBox, buyButton, shopButton, copyButton, costText, emptyText -- created by create()
local docked = false  -- window is anchored to MerchantFrame (opened from the vendor)
local merchantButton -- the side tab on MerchantFrame; made on the first vendor visit
local merchantIDs = {} -- item IDs the open vendor sells, for the "sold here" hint; see readMerchant

local function tooltip(owner, title, line)
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    if line then GameTooltip:AddLine(line, 1, 1, 1, true) end
    GameTooltip:Show()
end

-- +/- step size: Ctrl = 100, Shift = 10, otherwise 1 (shown to the player in STOCKPILE_STEP_HINT).
local function stepFor()
    return IsControlKeyDown() and 100 or IsShiftKeyDown() and 10 or 1
end

-- Adds the item on the cursor. Bound to both OnReceiveDrag and OnMouseUp so drag-release and
-- click-to-place both work.
local function acceptDrop()
    local kind, itemID = GetCursorInfo()
    if kind == "item" and itemID then
        ClearCursor()
        local _, reason = Stockpile.AddItem(itemID)
        Stockpile.SayReason(reason)
    end
end

-- Rebuilds merchantIDs from the open vendor (empty when no vendor is open).
local function readMerchant()
    wipe(merchantIDs)
    if Stockpile.MerchantOpen() then
        for i = 1, GetMerchantNumItems() do
            local id = Stockpile.MerchantItemID(i)
            if id then merchantIDs[id] = true end
        end
    end
end

-- What Profession Leveling's route still has to buy (itemID -> count), or nil.
local function routeWanted()
    return ns.SkillUp and ns.SkillUp.RouteWanted and ns.SkillUp.RouteWanted() or nil
end

-- Rows -------------------------------------------------------------------------------------------

-- Creates a row's widgets the first time the ScrollBox initializes it; frames are recycled, so
-- every handler reads row.itemID at call time rather than capturing an item.
-- Layout: icon at the left; on the top line, right to left, remove, +, target box, -, then the name
-- filling the rest; the have/target line under it gets the row's whole width (the window is only
-- the vendor window's width).
local function buildRow(row)
    -- Odd-row stripe of Forever's own lists (the character frame's title list).
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetAtlas(ROW_STRIPE)

    -- ItemButton like MerchantFrame's: slot art, quality border, highlight; modified click links.
    row.icon = CreateFrame("ItemButton", nil, row)
    row.icon:SetPoint("LEFT", 4, 0)
    row.icon:SetScript("OnEnter", function(self)
        if GameTooltip:IsForbidden() then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(row.itemID)
        GameTooltip:Show()
    end)
    row.icon:SetScript("OnLeave", GameTooltip_Hide)
    -- At the auction house a plain click opens the item in Blizzard's Buy tab.
    row.icon:SetScript("OnClick", function()
        local _, link = Stockpile.ItemInfo(row.itemID)
        if link and IsModifiedClick() then HandleModifiedItemClick(link)
        elseif ns.Kit.AuctionHouseOpen() then ns.Kit.SearchAuctionHouse(row.itemID) end
    end)

    -- The client's red-X reset button (UIResetButtonTemplate, hidden by default); the loot-roll
    -- pass button's art where the template is missing.
    local ok, remove = pcall(CreateFrame, "Button", nil, row, "UIResetButtonTemplate")
    if ok and remove then
        row.remove = remove
    else
        row.remove = CreateFrame("Button", nil, row)
        row.remove:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
        row.remove:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Highlight", "ADD")
    end
    row.remove:SetSize(18, 18)
    row.remove:SetPoint("TOPRIGHT", -6, -5)
    row.remove:Show()
    row.remove:SetScript("OnClick", function() Stockpile.RemoveItem(row.itemID) end)
    row.remove:SetScript("OnEnter", function(self) tooltip(self, L.STOCKPILE_REMOVE) end)
    row.remove:SetScript("OnLeave", GameTooltip_Hide)

    -- Arrow buttons with the art of the client's number spinner (NumericInputSpinnerTemplate);
    -- that template itself steps by 1 only, these keep the Shift/Ctrl steps.
    local function stepper(art, sign)
        local b = CreateFrame("Button", nil, row)
        b:SetSize(23, 22)
        b:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. art .. "-Up")
        b:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. art .. "-Down")
        b:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. art .. "-Disabled")
        b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        b:SetScript("OnClick", function()
            Stockpile.SetTarget(row.itemID, (Stockpile.Items()[row.itemID] or 0) + sign * stepFor())
        end)
        b:SetScript("OnEnter", function(self)
            tooltip(self, sign > 0 and L.STOCKPILE_RAISE or L.STOCKPILE_LOWER)
            if not GameTooltip:IsForbidden() then ns.Hint(GameTooltip, L.STOCKPILE_STEP_HINT); GameTooltip:Show() end
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        return b
    end
    row.plus = stepper("NextPage", 1)
    row.plus:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)

    row.target = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
    row.target:SetSize(46, 20)
    row.target:SetPoint("RIGHT", row.plus, "LEFT", 0, 0)
    row.target:SetAutoFocus(false)
    row.target:SetNumeric(true)
    row.target:SetMaxLetters(5)
    row.target:SetJustifyH("CENTER")
    row.target:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    -- Capture the item when editing starts. Committing on focus loss uses the captured ID, so the
    -- value can't land on a different item if the recycled row was rebound meanwhile. refresh()
    -- also skips redrawing while any target box has focus.
    row.target:SetScript("OnEditFocusGained", function(self) self.itemID = row.itemID end)
    row.target:SetScript("OnEditFocusLost", function(self)
        local itemID = self.itemID or row.itemID
        self.itemID = nil
        Stockpile.SetTarget(itemID, self:GetNumber())
    end)
    row.target:SetScript("OnEscapePressed", function(self)
        self:SetNumber(Stockpile.Items()[row.itemID] or 0)
        self:ClearFocus()
    end)

    row.minus = stepper("PrevPage", -1)
    row.minus:SetPoint("RIGHT", row.target, "LEFT", -6, 0)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -1)
    row.name:SetPoint("RIGHT", row.minus, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetJustifyV("TOP") -- its box runs from the icon's top to the controls' middle
    row.name:SetWordWrap(false)

    row.status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.status:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 1)
    row.status:SetPoint("RIGHT", -8, 0)
    row.status:SetJustifyH("LEFT")
    row.status:SetJustifyV("BOTTOM") -- level with the icon's bottom
    row.status:SetWordWrap(false)

    -- Leveling Route rows and header: one Buy button where list rows have their target controls.
    row.buy = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.buy:SetSize(80, 22)
    row.buy:SetPoint("RIGHT", -8, 0)
    row.buy:SetScript("OnClick", function()
        local d = row.data
        local fresh = d and d.route and routeWanted()
        local wanted = d and (d.header and routeWanted() or d.route and { [d.itemID] = fresh and fresh[d.itemID] or 0 })
        if not wanted then return end
        local _, reason = Stockpile.BuyNow(wanted)
        Stockpile.SayReason(reason)
    end)
    row.buy:SetScript("OnEnter", function(self)
        local d = row.data
        if not d then return end
        if d.header then
            tooltip(self, L.STOCKPILE_ROUTE_BUY_ALL, L.STOCKPILE_ROUTE_BUY_ALL_TIP:format(Stockpile.FormatMoney(d.cost)))
        else
            tooltip(self, L.STOCKPILE_ROUTE_BUY, L.STOCKPILE_ROUTE_BUY_TIP:format(d.amount, Stockpile.FormatMoney(d.cost)))
        end
    end)
    row.buy:SetScript("OnLeave", GameTooltip_Hide)
    row.header = row:CreateFontString(nil, "OVERLAY", _G.Game15Font_Shadow and "Game15Font_Shadow" or "GameFontNormal")
    row.header:SetPoint("LEFT", 10, 0)
    row.headerNote = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.headerNote:SetPoint("RIGHT", row.buy, "LEFT", -8, 0)

    row:EnableMouse(true)
    row:SetScript("OnReceiveDrag", acceptDrop)
    row:SetScript("OnMouseUp", acceptDrop)
    row.built = true
end

-- Item name in its quality color, or "Item #id" while uncached.
local function coloredName(itemID)
    local name, _, quality = Stockpile.ItemInfo(itemID)
    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    return name and color and color.hex and (color.hex .. name .. "|r") or name or L.STOCKPILE_ITEM_N:format(itemID)
end

-- Shows a list row's target controls, or a Leveling Route row's Buy button, or the route header.
local function layout(row, kind)
    local list, header = kind == "list", kind == "header"
    for _, w in ipairs({ row.plus, row.minus, row.target, row.remove }) do w:SetShown(list) end
    for _, w in ipairs({ row.icon, row.name, row.status }) do w:SetShown(not header) end
    row.header:SetShown(header)
    row.headerNote:SetShown(header)
    row.buy:SetShown(not list)
    row.name:SetPoint("RIGHT", list and row.minus or row.buy, "LEFT", -6, 0)
    row.status:SetPoint("RIGHT", list and -8 or -96, 0)
end

-- ScrollBox element initializer. data is a list row { itemID, target, odd }, the route header
-- { header, cost } or a route row { route, itemID, need, amount, cost, odd }.
local function initRow(row, data)
    if not row.built then buildRow(row) end
    row.data = data
    row.itemID = data.itemID
    if data.header then
        layout(row, "header")
        row.header:SetText(data.header)
        row.headerNote:SetText(Stockpile.FormatMoney(data.cost))
        row.buy:SetText(L.STOCKPILE_ROUTE_BUY_ALL)
        row.buy:SetEnabled(not Stockpile.IsBuying())
        row.bg:Hide()
        return
    end
    if data.route then
        layout(row, "route")
        local _, _, quality, icon = Stockpile.ItemInfo(data.itemID)
        row.icon.icon:SetTexture(icon)
        row.icon:SetItemButtonQuality(quality, data.itemID)
        row.name:SetText(coloredName(data.itemID))
        -- Whole bundles can buy more than the route needs; then both counts show.
        local status = L.STOCKPILE_ROUTE_NEEDS:format(data.need)
        if data.amount ~= data.need then status = status .. "  " .. L.STOCKPILE_ROUTE_BUYS:format(data.amount) end
        row.status:SetText(status .. "  " .. Stockpile.FormatMoney(data.cost))
        row.buy:SetText(L.STOCKPILE_ROUTE_BUY)
        row.buy:SetEnabled(not Stockpile.IsBuying())
        row.bg:SetShown(data.odd)
        return
    end
    layout(row, "list")
    local _, _, quality, icon = Stockpile.ItemInfo(data.itemID)
    row.icon.icon:SetTexture(icon)
    row.icon:SetItemButtonQuality(quality, data.itemID)
    row.name:SetText(coloredName(data.itemID))
    local have, target = Stockpile.Count(data.itemID), data.target
    -- The target is in the box above; the line says how many you have.
    local status = (have >= target and "|cff40ff40" or "|cffffb040") .. L.STOCKPILE_HAVE:format(have) .. "|r"
    if merchantIDs[data.itemID] then
        status = status .. "  |cff7fbfff" .. L.STOCKPILE_SOLD_HERE .. "|r"
    end
    row.status:SetText(status)
    if not row.target:HasFocus() then row.target:SetNumber(target) end -- don't overwrite typing
    row.bg:SetShown(data.odd)
end

-- Refresh ----------------------------------------------------------------------------------------

-- Rebuilds the list (sorted by item name, falling back to ID text for uncached items) and the
-- bottom bar's cost text and Buy Now state. No-op while hidden; OnShow calls it.
local followMakeRoom -- below
local function refresh()
    if not (frame and frame:IsShown() and Stockpile.Ready()) then return end
    followMakeRoom()
    readMerchant()
    local list = {}
    for itemID, target in pairs(Stockpile.Items()) do
        list[#list + 1] = { itemID = itemID, target = target, sortName = Stockpile.ItemInfo(itemID) or tostring(itemID) }
    end
    table.sort(list, function(a, b) return a.sortName < b.sortName end)
    for i, d in ipairs(list) do d.odd = i % 2 == 1 end
    -- Leveling Route section: Plan() keeps only what this vendor sells for gold, sized to whole
    -- bundles as Buy will.
    local wanted = Stockpile.MerchantOpen() and routeWanted()
    local routeJobs, routeCost
    if wanted then routeJobs, routeCost = Stockpile.Plan(wanted) end
    local listed = #list
    if routeJobs and #routeJobs > 0 then
        list[#list + 1] = { header = L.STOCKPILE_ROUTE_HEADER, cost = routeCost }
        local rows = {}
        for _, job in ipairs(routeJobs) do
            rows[#rows + 1] = { route = true, itemID = job.itemID, need = wanted[job.itemID], amount = job.amount,
                cost = job.amount / job.bundle * job.price, sortName = Stockpile.ItemInfo(job.itemID) or tostring(job.itemID) }
        end
        table.sort(rows, function(a, b) return a.sortName < b.sortName end)
        for i, d in ipairs(rows) do
            d.odd = i % 2 == 1
            list[#list + 1] = d
        end
    end
    -- Skip the data rebuild while a target box has focus: a Flush would recycle the row and drop
    -- the edit. Committing the edit calls SetTarget, whose STATE notification refreshes again.
    local typing = false
    scrollBox:ForEachFrame(function(row)
        if row.target and row.target:HasFocus() then typing = true end
    end)
    if not typing then
        dataProvider:Flush()
        dataProvider:InsertTable(list)
    end
    emptyText:SetShown(listed == 0 and #list == 0)
    copyButton:SetShown(#Stockpile.OtherLists() > 0) -- nothing to copy from until an alt has a list

    -- Away from a merchant the button is Shopping List: to Auctionator, or item by item in the
    -- auction house's Buy tab.
    local shopping = not Stockpile.MerchantOpen()
    buyButton:SetShown(not shopping)
    shopButton:SetShown(shopping)
    if shopping then
        local short = #Stockpile.ShoppingList()
        shopButton:SetEnabled(short > 0 and Stockpile.CanShop())
        shopButton.why = short == 0 and L.STOCKPILE_NOTHING_MISSING
            or not Stockpile.CanShop() and L.STOCKPILE_OPEN_AUCTION_FIRST or nil
        costText:SetText(short > 0 and L.STOCKPILE_SHORT_COUNT:format(short) or "")
        return
    end
    local jobs, total = Stockpile.Plan()
    if jobs then
        -- What Buy Now would spend here; nothing when there's nothing to buy (Buy Now is greyed).
        costText:SetText(#jobs > 0 and Stockpile.FormatMoney(total) or "")
        buyButton:SetEnabled(#jobs > 0 and not Stockpile.IsBuying())
        buyButton.why = #jobs == 0 and L.STOCKPILE_NOTHING_MISSING or nil
    else
        costText:SetText("")
        buyButton:SetEnabled(false)
        buyButton.why = L.STOCKPILE_OPEN_VENDOR_FIRST
    end
end

-- Bag and merchant events arrive in bursts; coalesce them into one refresh per 0.2 s. Cancelled
-- automatically while the module is disabled.
local refreshSoon = ns.Kit.Coalesce(refresh, 0.2, module)

-- Window -----------------------------------------------------------------------------------------

-- Restores the saved free position (written by OnDragStop), or centers the window.
local function placeFree()
    frame:ClearAllPoints()
    local pos = module.db.window
    if pos[1] then
        frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        frame:SetPoint("CENTER")
    end
end

-- Keep or Toss's Make Room list, when that addon has it open beside the vendor window.
local function makeRoom()
    local list = _G.KeepOrTossMakeRoom
    return type(list) == "table" and list.IsShown and list:IsShown() and list or nil
end

local hookedMakeRoom = false
local dock -- below

-- Docks again when Make Room opens or closes, so the two windows stand side by side.
function followMakeRoom()
    local list = _G.KeepOrTossMakeRoom
    if hookedMakeRoom or type(list) ~= "table" or not list.HookScript then return end
    hookedMakeRoom = true
    local function again()
        if docked and frame and frame:IsShown() then dock() end
    end
    list:HookScript("OnShow", again)
    list:HookScript("OnHide", again)
end

-- Anchors the window beside MerchantFrame's right edge (or Make Room's), at the vendor window's
-- height, and marks it docked.
function dock()
    followMakeRoom()
    frame:ClearAllPoints()
    local beside = makeRoom()
    if beside then
        frame:SetPoint("TOPLEFT", beside, "TOPRIGHT", 8, 0)
    else
        local tabWidth = merchantButton and merchantButton:GetWidth() or 40
        frame:SetPoint("TOPLEFT", MerchantFrame, "TOPRIGHT", tabWidth + DOCK_GAP, 0)
    end
    local _, height = MerchantFrame:GetSize()
    frame:SetSize(WIDTH, type(height) == "number" and height > 0 and height or HEIGHT)
    docked = true
end

-- Copy From context menu (MenuUtil): one entry per other character, class-colored, with item count.
local function copyMenu(owner)
    local others = Stockpile.OtherLists()
    if #others == 0 then
        ns.Say(module, L.STOCKPILE_NO_OTHER_LISTS)
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L.STOCKPILE_COPY_TITLE)
        for _, other in ipairs(others) do
            local count = 0
            for _ in pairs(other.list.items) do count = count + 1 end
            local label = ("%s (%d)"):format(other.list.name or "?", count)
            local color = other.list.class and RAID_CLASS_COLORS[other.list.class]
            if color then label = color:WrapTextInColorCode(label) end
            root:CreateButton(label, function()
                local ok, reason, copied = Stockpile.CopyFrom(other.key)
                if ok then
                    ns.Say(module, L.STOCKPILE_COPIED:format(copied.added, copied.name))
                else
                    Stockpile.SayReason(reason)
                end
            end)
        end
    end)
end

-- Builds the window once, on first open.
local function create()
    frame = CreateFrame("Frame", "ForeverGearboxStockpile", UIParent, "ButtonFrameTemplate")
    frame:SetSize(WIDTH, HEIGHT)
    -- MerchantFrame's own layer: MEDIUM (UIParent's), raised on click (toplevel), so bags and other
    -- panels stack with it as they do with the vendor window.
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        docked = false -- dragging undocks; the merchant tab then shows as not selected
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        local pos = module.db.window
        pos[1], pos[2], pos[3], pos[4] = point, relPoint, x, y
    end)
    frame:Hide()
    tinsert(UISpecialFrames, frame:GetName()) -- Escape closes it; requires a global frame name

    frame:SetTitle(L.STOCKPILE_TITLE)
    frame:SetPortraitToAsset(ICON)

    -- Add box above the list: item ID, link, or cached item name. Hint text shows while empty.
    -- InputBoxInstructionsTemplate shows and hides its Instructions text itself.
    local ok, box = pcall(CreateFrame, "EditBox", nil, frame, "InputBoxInstructionsTemplate")
    addBox = ok and box or CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    -- In the strip between the title bar and the list (the template's attic, -24 to -60), clear of
    -- the portrait; InputBoxTemplate's left edge art reaches 5 px past the anchor.
    addBox:SetHeight(22)
    addBox:SetPoint("TOPLEFT", 70, -31)
    addBox:SetAutoFocus(false)
    addBox:SetMaxLetters(100)
    if ok and type(addBox.Instructions) == "table" then
        -- The template leaves room for a search icon this box doesn't have.
        addBox.Instructions:ClearAllPoints()
        addBox.Instructions:SetPoint("TOPLEFT", 0, 0)
        addBox.Instructions:SetPoint("BOTTOMRIGHT", -4, 0)
        addBox.Instructions:SetText(L.STOCKPILE_ADD_HINT)
    else
        addBox.hint = addBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        addBox.hint:SetPoint("LEFT", 2, 0)
        addBox.hint:SetText(L.STOCKPILE_ADD_HINT)
        addBox:SetScript("OnTextChanged", function(self) self.hint:SetShown(self:GetText() == "") end)
    end
    local function add()
        local text = addBox:GetText()
        if text ~= "" then
            local ok, reason = Stockpile.AddItem(text)
            if ok then addBox:SetText("") else Stockpile.SayReason(reason) end
        end
        addBox:ClearFocus()
    end
    addBox:SetScript("OnEnterPressed", add)
    addBox:HookScript("OnEnter", function(self) tooltip(self, L.STOCKPILE_ADD, L.STOCKPILE_ADD_TIP) end)
    addBox:HookScript("OnLeave", GameTooltip_Hide)
    addBox:SetScript("OnEscapePressed", addBox.ClearFocus)

    local addButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    addButton:SetSize(70, 22)
    addButton:SetPoint("TOPRIGHT", -8, -31)
    addBox:SetPoint("RIGHT", addButton, "LEFT", -8, 0)
    addButton:SetText(L.STOCKPILE_ADD)
    addButton:SetScript("OnClick", add)

    -- Shift-click item linking into the add box. ChatEdit_InsertLink is the classic entry point;
    -- ChatFrameUtil.InsertLink is the newer one. Hooks are post-hooks and only fill the box while it
    -- has focus, so normal chat linking is unaffected.
    local function insertLink(link)
        if link and addBox:HasFocus() then addBox:SetText(link) end
    end
    module:Hook("ChatEdit_InsertLink", insertLink)
    if ChatFrameUtil then module:Hook(ChatFrameUtil, "InsertLink", insertLink) end

    -- Item list: WowScrollBoxList + MinimalScrollBar inside the template's Inset.
    local inset = frame.Inset
    -- A taller button bar than the template's 26.
    inset:ClearAllPoints()
    inset:SetPoint("TOPLEFT", 4, -60)
    inset:SetPoint("BOTTOMRIGHT", -6, FOOTER)
    scrollBox = CreateFrame("Frame", nil, inset, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 4, -4)
    scrollBox:SetPoint("BOTTOMRIGHT", -22, 4)
    local scrollBar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, -2)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 2)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("ForeverGearboxRowTemplate", initRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
    dataProvider = CreateDataProvider()
    scrollBox:SetDataProvider(dataProvider)

    emptyText = inset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("CENTER", scrollBox)
    emptyText:SetWidth(WIDTH - 80)
    emptyText:SetText(L.STOCKPILE_EMPTY)

    -- Accept cursor drops on the frame background, the inset and the list area, not just rows.
    -- HookScript for OnMouseUp keeps any template handler intact.
    for _, f in ipairs({ frame, inset, scrollBox }) do
        f:SetScript("OnReceiveDrag", acceptDrop)
        f:HookScript("OnMouseUp", acceptDrop)
    end

    -- Button bar: Copy From at the left, Buy Now at the right with what it would spend before it;
    -- centered in the bar with room around them. Greyed, Buy Now says why on hover.
    buyButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    buyButton:SetSize(100, 22)
    buyButton:SetPoint("BOTTOMRIGHT", -(FOOTER_PAD + 2), (FOOTER - 22) / 2 + 1)
    buyButton:SetText(L.STOCKPILE_BUY_NOW)
    buyButton:SetScript("OnClick", function() Stockpile.BuyNowAndReport() end)
    buyButton:SetMotionScriptsWhileDisabled(true)
    buyButton:SetScript("OnEnter", function(self)
        if not self:IsEnabled() and self.why then tooltip(self, L.STOCKPILE_BUY_NOW, self.why) end
    end)
    buyButton:SetScript("OnLeave", GameTooltip_Hide)

    shopButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    shopButton:SetSize(110, 22)
    shopButton:SetPoint("BOTTOMRIGHT", -(FOOTER_PAD + 2), (FOOTER - 22) / 2 + 1)
    shopButton:SetText(L.STOCKPILE_SHOPPING_LIST)
    shopButton:SetScript("OnClick", function() Stockpile.ShopAndReport() end)
    shopButton:SetMotionScriptsWhileDisabled(true)
    shopButton:SetScript("OnEnter", function(self)
        tooltip(self, L.STOCKPILE_SHOPPING_LIST, self.why or L.STOCKPILE_SHOPPING_LIST_DESC)
    end)
    shopButton:SetScript("OnLeave", GameTooltip_Hide)
    shopButton:Hide()

    copyButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    copyButton:SetSize(100, 22)
    copyButton:SetPoint("BOTTOMLEFT", FOOTER_PAD, (FOOTER - 22) / 2 + 1)
    copyButton:SetText(L.STOCKPILE_COPY_FROM)
    copyButton:SetScript("OnClick", copyMenu)

    costText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    costText:SetPoint("RIGHT", buyButton, "LEFT", -8, 0) -- shopButton is 10 px wider: still clear
    costText:SetPoint("LEFT", copyButton, "RIGHT", 6, 0)
    costText:SetJustifyH("RIGHT")
    costText:SetWordWrap(false)

    frame:HookScript("OnShow", refresh)
    -- Open and close sounds as Blizzard's panels (MerchantFrame.lua); docked, the vendor window and
    -- the side tab already make theirs. The gamepad cursor comes on as for bags (ContainerFrame.lua).
    frame:HookScript("OnShow", function()
        if not docked then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN) end
        if CanAutoSetGamePadCursorControl and CanAutoSetGamePadCursorControl(true) then SetGamePadCursorControl(true) end
    end)
    frame:HookScript("OnHide", function()
        if not docked then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end
    end)
    -- Keep the merchant tab's selected look in sync with the window. MarkTab is defined below, so
    -- it is looked up at call time.
    frame:HookScript("OnShow", function() if Stockpile.MarkTab then Stockpile.MarkTab() end end)
    frame:HookScript("OnHide", function() if Stockpile.MarkTab then Stockpile.MarkTab() end end)
end

-- Buy Now for user-initiated paths (button, slash command, module action): prints why it didn't
-- start. Auto-buy calls Stockpile.BuyNow directly and stays silent.
function Stockpile.BuyNowAndReport()
    local _, reason = Stockpile.BuyNow()
    Stockpile.SayReason(reason)
end

function Stockpile.ShopAndReport()
    local _, reason = Stockpile.Shop()
    Stockpile.SayReason(reason)
end

-- Toggles the window, docked to the vendor if one is open, else at its saved free position.
function Stockpile.ToggleWindow()
    if not Stockpile.Ready() then
        Stockpile.SayReason("STOCKPILE_MODULE_OFF")
        return
    end
    if not frame then create() end
    if frame:IsShown() then
        frame:Hide()
        return
    end
    if Stockpile.MerchantOpen() then
        dock()
    else
        docked = false
        placeFree()
    end
    frame:Show()
end

function Stockpile.OpenOptions()
    -- Blizzard's Options window (HIGH) opens above ours, which stays as it is.
    ns.OpenSettings(module.name)
end

-- Merchant side tab ------------------------------------------------------------------------------
-- A square icon tab on MerchantFrame's right edge, Forever's own side tab (LargeSideTabButtonTemplate,
-- Blizzard_SharedXML/Mainline/SharedUIPanelTemplates.xml; the Character and Bank windows use it,
-- anchored TOPLEFT to the window's TOPRIGHT at y = -30 as CharacterFrame.xml does). Keep or Toss's
-- Make Room tab finds its own free place along the same edge. The template's mixin does the art,
-- press and checked look (SetChecked); our click goes through its SetCustomOnMouseUpHandler.
-- Clicking toggles our window docked beside the vendor; the tab shows checked while it is.
-- Without the template: a plain button with the bag icon.
local function markTab()
    if not merchantButton then return end
    local open = frame and frame:IsShown() and docked or false
    if merchantButton.SetChecked then merchantButton:SetChecked(open) end
end

Stockpile.MarkTab = markTab

local function toggleDocked()
    if frame and frame:IsShown() and docked then
        frame:Hide()
    else
        if not frame then create() end
        dock()
        frame:Show()
    end
    markTab()
end

local function showMerchantButton()
    if not merchantButton then
        local ok, tab = pcall(CreateFrame, "Frame", nil, MerchantFrame, "LargeSideTabButtonTemplate")
        if ok and tab and type(tab.Icon) == "table" then
            merchantButton = tab
            tab.Icon:SetTexture(ICON)
            if tab.SetFillToInterior then tab:SetFillToInterior(true, 40) end
            tab.tooltipText = L.STOCKPILE_TITLE
            -- The template's OnEnter shows tooltipText; this adds the line under it.
            function tab.GetTooltipTextSetupFunction()
                return function(tip)
                    tip:SetText(L.STOCKPILE_TITLE)
                    tip:AddLine(L.STOCKPILE_MERCHANT_BUTTON_DESC, 1, 1, 1, true)
                    return true
                end
            end
            tab:SetCustomOnMouseUpHandler(function(_, button, upInside)
                if button == "LeftButton" and upInside ~= false then toggleDocked() end
            end)
        else
            merchantButton = CreateFrame("Button", nil, MerchantFrame)
            merchantButton:SetSize(36, 36)
            merchantButton:SetNormalTexture(ICON)
            merchantButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
            merchantButton:SetScript("OnClick", toggleDocked)
            merchantButton:SetScript("OnEnter", function(self) tooltip(self, L.STOCKPILE_TITLE, L.STOCKPILE_MERCHANT_BUTTON_DESC) end)
            merchantButton:SetScript("OnLeave", GameTooltip_Hide)
        end
        merchantButton:SetPoint("TOPLEFT", MerchantFrame, "TOPRIGHT", 0, -30)
    end
    merchantButton:Show()
    markTab()
end

local function onMerchantShow()
    showMerchantButton()
    if module.db.openWithMerchant then
        if not frame then create() end
        dock()
        frame:Show()
    end
    markTab()
end

local function onMerchantClosed()
    if frame and docked then frame:Hide() end
    docked = false
    refreshSoon() -- a free-floating window must drop this vendor's cost and "sold here" hints
end

local function onDisabled()
    if frame then frame:Hide() end
    if merchantButton then merchantButton:Hide() end
end

-- Dispatch for Stockpile.Watch. Every CHANGE value must have an entry here, or the watcher errors
-- (reported by notify's pcall).
local CHANGE = Stockpile.CHANGE
local onChange = {
    [CHANGE.STATE] = refreshSoon,
    [CHANGE.COUNTS] = refreshSoon,
    [CHANGE.MERCHANT_SHOW] = onMerchantShow,
    [CHANGE.MERCHANT_CLOSED] = onMerchantClosed,
    [CHANGE.AUCTION] = refreshSoon,
    [CHANGE.DISABLED] = onDisabled,
}
Stockpile.Watch(function(change) onChange[change]() end)

-- Entry points -----------------------------------------------------------------------------------
-- module.actions appear as buttons on the module's settings page.

module.actions = {
    { name = L.STOCKPILE_LIST_ACTION, button = L.STOCKPILE_OPEN, description = L.STOCKPILE_LIST_ACTION_DESC,
        fn = Stockpile.ToggleWindow },
    { name = L.STOCKPILE_BUY_ACTION, button = L.STOCKPILE_BUY, description = L.STOCKPILE_BUY_ACTION_DESC,
        fn = Stockpile.BuyNowAndReport },
    { name = L.STOCKPILE_SHOPPING_LIST, button = L.STOCKPILE_SHOPPING_LIST, description = L.STOCKPILE_SHOPPING_LIST_DESC,
        fn = function() Stockpile.ShopAndReport() end },
}

SLASH_FGBSTOCKPILE1 = "/stockpile"
SLASH_FGBSTOCKPILE2 = "/sp"
SlashCmdList.FGBSTOCKPILE = function(msg)
    msg = strtrim(msg or ""):lower()
    if msg == "buy" then
        Stockpile.BuyNowAndReport()
    elseif msg == "shop" or msg == "list" then
        Stockpile.ShopAndReport()
    elseif msg == "options" or msg == "config" then
        Stockpile.OpenOptions()
    else
        Stockpile.ToggleWindow()
    end
end

-- Addon compartment (Core.lua routes the .toc's compartment callbacks here): left-click toggles the
-- window, right-click opens the options.
ns.SetCompartment({
    click = function(button)
        if button == "RightButton" then Stockpile.OpenOptions() else Stockpile.ToggleWindow() end
    end,
    tooltip = function(tooltip)
        tooltip:AddLine(L.STOCKPILE_TITLE)
        ns.Hint(tooltip, L.STOCKPILE_COMPARTMENT_LEFT)
        ns.Hint(tooltip, L.STOCKPILE_COMPARTMENT_RIGHT)
    end,
})
