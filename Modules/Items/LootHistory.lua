-- Loot history window (/loot): everything Loot Feed saw you gain since you logged in, kept in
-- LootFeed.lua's ns.LootHistory (this login only, never saved). Not a module of its own: it belongs to
-- Loot Feed (its action button opens it) and does nothing while ns.LootHistory is missing.
--
-- Two tabs: Latest (each gain, newest first, with the time) and By Item (items added up, most
-- first). A line over the list sums up gold, experience and items. Rows show the item's tooltip on
-- hover; a modified click (Shift to link in chat) goes through HandleModifiedItemClick. Clear empties
-- the history. The window is Blizzard's portrait window (ButtonFrameTemplate), closes with Escape,
-- reopens where it was last dragged (Loot Feed's historyWindow setting), and redraws while open
-- when something new comes in.
local _, ns = ...
local L = ns.L
local History = ns.LootHistory
local feedModule = ns.Module and ns.Module("ExtrasLootLog")
if not (History and feedModule) then
    return
end

local ROW_HEIGHT = 22
local ICON_SIZE = ROW_HEIGHT - 4
local ITEM_BUTTON_SIZE = 37 -- the ItemButton intrinsic's size (Blizzard_ItemButton/Shared/ItemButtonTemplate.xml)
-- PlayerTitleButtonTemplate's hover bar (Blizzard_UIPanels_Game/Camelot/PaperDollFrame.xml).
local ROW_HIGHLIGHT = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue"
local GREY = ns.Kit.Colors.gray
local ICON = "Interface\\Icons\\INV_Misc_Bag_10_Green"

local window, list, provider, tabs, summary
local view = "latest" -- "latest" or "items"

local function qualityColor(quality)
    local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

-- The rows to show for the current tab, as plain tables.
local function rows()
    local out = {}
    if view == "items" then
        local byID, order = {}, {}
        for _, r in ipairs(History.records) do
            if r.kind == "item" and r.id then
                local sum = byID[r.id]
                if not sum then
                    sum = { kind = "item", id = r.id, link = r.link, name = r.name, icon = r.icon,
                        quality = r.quality, count = 0 }
                    byID[r.id] = sum
                    order[#order + 1] = sum
                end
                sum.count = sum.count + (r.count or 1)
            end
        end
        table.sort(order, function(a, b)
            if a.count ~= b.count then return a.count > b.count end
            return (a.name or "") < (b.name or "")
        end)
        return order
    end
    for i = #History.records, 1, -1 do out[#out + 1] = History.records[i] end
    return out
end

local function summaryText()
    local items = 0
    for _, r in ipairs(History.records) do
        if r.kind == "item" then items = items + (r.count or 1) end
    end
    return L.LOOTHISTORY_SUMMARY:format(GetMoneyString(History.money, true), History.xp, items)
end

local function refresh()
    if not (window and window:IsShown()) then return end
    summary:SetText(summaryText())
    provider:Flush()
    provider:InsertTable(rows())
    window.empty:SetShown(#History.records == 0)
end

-- One row: icon, name with count, and the time (Latest) on the right.
local function initRow(row, data)
    if not row.icon then
        -- The client's ItemButton (slot art, quality border), scaled down to the row like a
        -- small loot slot; the row itself takes the mouse.
        local ok, icon = pcall(CreateFrame, "ItemButton", nil, row)
        if ok and icon and type(icon.icon) == "table" then
            icon:SetScale(ICON_SIZE / ITEM_BUTTON_SIZE)
            icon:SetPoint("LEFT", 4 * ITEM_BUTTON_SIZE / ICON_SIZE, 0)
            icon:EnableMouse(false)
            row.icon, row.iconTexture = icon, icon.icon
        else
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(ICON_SIZE, ICON_SIZE)
            row.icon:SetPoint("LEFT", 4, 0)
            row.iconTexture = row.icon
        end
        row.when = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.when:SetPoint("RIGHT", -6, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", row.when, "LEFT", -6, 0)
        row.name:SetJustifyH("LEFT")
        -- Hover bar of Forever's own lists (the character frame's title list).
        row:SetHighlightTexture(ROW_HIGHLIGHT, "ADD")
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            if not self.link or GameTooltip:IsForbidden() then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(self.link)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self)
            if not GameTooltip:IsForbidden() and GameTooltip:GetOwner() == self then GameTooltip:Hide() end
        end)
        row:SetScript("OnMouseUp", function(self)
            if self.link and IsModifiedClick() and HandleModifiedItemClick then HandleModifiedItemClick(self.link) end
        end)
    end
    row.link = data.link
    row.iconTexture:SetTexture(data.icon)
    if row.icon.SetItemButtonQuality then
        row.icon:SetItemButtonQuality(data.kind == "item" and data.quality or nil, data.kind == "item" and data.link or nil)
    end
    local text = data.name or ""
    if data.kind == "item" and (data.count or 1) > 1 then text = L.LOOTHISTORY_COUNT:format(text, data.count) end
    row.name:SetText(text)
    if data.kind == "item" then
        row.name:SetTextColor(qualityColor(data.quality))
    else
        row.name:SetTextColor(1, 1, 1)
    end
    if view == "latest" and data.time then
        row.when:SetText(date("%H:%M", data.time))
        row.when:SetTextColor(GREY[1], GREY[2], GREY[3])
    else
        row.when:SetText("")
    end
end

-- The window: Blizzard's ButtonFrameTemplate with a portrait, as Stockpile, the vendor and the
-- character window; the summary in the strip under the title, the list in the template's Inset,
-- Clear in the button bar (MagicButton offsets), Latest / By Item as bottom tabs
-- (PanelTabButtonTemplate, placed as MerchantFrameTab1/2 in Mainline/MerchantFrame.xml).
local VIEWS = { "latest", "items" }

local function selectTab(id)
    view = VIEWS[id] or "latest"
    if PanelTemplates_SetTab then PanelTemplates_SetTab(window, id) end
    refresh()
end

local function build()
    window = CreateFrame("Frame", "ForeverGearboxLootHistory", UIParent, "ButtonFrameTemplate")
    window:SetSize(338, 424)
    -- Where it was last dragged to (Loot Feed's historyWindow), as the Stockpile window keeps its own.
    local pos = feedModule and feedModule.db.historyWindow
    if pos and pos[1] then
        window:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        window:SetPoint("CENTER")
    end
    window:SetToplevel(true) -- a free panel in UIParent's layer, raised on click, like Blizzard's
    window:SetMovable(true)
    window:SetClampedToScreen(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if not feedModule then return end
        local point, _, relPoint, x, y = self:GetPoint(1)
        local saved = feedModule.db.historyWindow
        saved[1], saved[2], saved[3], saved[4] = point, relPoint, x, y
    end)
    window:SetScript("OnShow", function()
        refresh()
        PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
        if CanAutoSetGamePadCursorControl and CanAutoSetGamePadCursorControl(true) then SetGamePadCursorControl(true) end
    end)
    window:SetScript("OnHide", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end)
    window:Hide()
    tinsert(UISpecialFrames, "ForeverGearboxLootHistory")
    window:SetTitle(L.LOOTHISTORY_TITLE)
    window:SetPortraitToAsset(ICON)

    window.Tabs = {}
    for i, label in ipairs({ L.LOOTHISTORY_LATEST, L.LOOTHISTORY_ITEMS }) do
        local tab = CreateFrame("Button", "ForeverGearboxLootHistoryTab" .. i, window, "PanelTabButtonTemplate")
        tab:SetID(i)
        tab:SetText(label)
        if PanelTemplates_TabResize then PanelTemplates_TabResize(tab, 0) end
        tab:SetScript("OnClick", function(self)
            PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
            selectTab(self:GetID())
        end)
        window.Tabs[i] = tab
    end
    window.Tabs[1]:SetPoint("CENTER", window, "BOTTOMLEFT", 50, -15)
    window.Tabs[2]:SetPoint("LEFT", window.Tabs[1], "RIGHT", -16, 0)
    if PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(window, #window.Tabs) end
    tabs = window.Tabs

    summary = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    summary:SetPoint("TOPLEFT", 70, -36)
    summary:SetPoint("TOPRIGHT", -12, -36)
    summary:SetJustifyH("LEFT")
    summary:SetWordWrap(false)

    local inset = window.Inset
    list = CreateFrame("Frame", nil, inset, "WowScrollBoxList")
    list:SetPoint("TOPLEFT", 4, -4)
    list:SetPoint("BOTTOMRIGHT", -22, 4)
    local bar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", list, "TOPRIGHT", 6, 0)
    bar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 6, 0)
    local lines = CreateScrollBoxListLinearView()
    lines:SetElementExtent(ROW_HEIGHT)
    lines:SetElementInitializer("Button", initRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(list, bar, lines)
    provider = CreateDataProvider()
    list:SetDataProvider(provider)

    window.empty = inset:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    window.empty:SetPoint("CENTER")
    window.empty:SetText(L.LOOTHISTORY_EMPTY)

    local clear = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    clear:SetSize(100, 22)
    clear:SetPoint("BOTTOMRIGHT", -6, 4)
    clear:SetText(L.LOOTHISTORY_CLEAR)
    clear:SetScript("OnClick", function()
        wipe(History.records)
        History.money, History.xp = 0, 0
        refresh()
    end)
    selectTab(view == "items" and 2 or 1)
end

-- Opens the window, or closes it when it is open. It holds nothing protected, so combat is fine.
local function toggle()
    if not window then build() end
    if window:IsShown() then
        window:Hide()
    else
        window:Show()
        refresh()
    end
    return true
end

History.Toggle = toggle   -- for Loot Feed's action button and the checks
History.Rows = rows       -- for the checks
History.SetView = function(value) view = value end
History.SelectTab = function(id) if window then selectTab(id) end end -- for the checks
History.Watch(refresh)

feedModule.actions = feedModule.actions or {}
table.insert(feedModule.actions, { name = L.LOOTHISTORY_TITLE, button = L.LOOTHISTORY_OPEN,
    description = L.LOOTHISTORY_DESC, fn = toggle })

SLASH_FGBLOOTHISTORY1 = "/loot"
SLASH_FGBLOOTHISTORY2 = "/loothistory"
SlashCmdList.FGBLOOTHISTORY = toggle
