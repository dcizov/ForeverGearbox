-- Player Notes (module GearboxPlayerNotes): a short note on a player of your side, written from
-- their right-click menu, shown in their tooltip and in chat when they join your group.
--
-- The game has notes for friends and recent allies, but shows them only in their lists; here they
-- show in the tooltip and in chat too, where you wrote none of your own. The friends list keeps its own
-- Set Note, so the menu there gets nothing from us. Notes are account-wide, by full name.
--
-- Menus: Menu.ModifyMenu on the unit menus (it can't be undone, so each checks module.enabled). The
-- note's box is a small window of our own. Events: GROUP_ROSTER_UPDATE.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("GearboxPlayerNotes", L.NOTES_DESC, {
    enabled = true,
    tooltip = true,
    chat = true, -- a line when someone with a note joins your group
    notes = {},  -- full name -> note
})

module.title = L.NOTES_TITLE
module.category = "groups"
module.options = {
    { key = "tooltip", name = L.NOTES_TOOLTIP, description = L.NOTES_TOOLTIP_DESC },
    Kit.Options.Chat(L.NOTES_CHAT_DESC),
}

local MAX_LETTERS = 120
local MENUS = { "MENU_UNIT_PLAYER", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER", "MENU_UNIT_FRIEND" }

-- Notes ------------------------------------------------------------------------------------------

local function setNote(name, text)
    text = strtrim(text or "")
    module.db.notes[name] = text ~= "" and text or nil
end

-- The game's own note on a friend or recent ally, or nil.
local function gameNote(name, guid)
    local ok, friend = pcall(C_FriendList.GetFriendInfo, name)
    if ok and friend and Kit.IsText(friend.notes, true) then return friend.notes end
    if not (Kit.IsText(guid, true) and C_RecentAllies.IsSystemEnabled() and C_RecentAllies.IsRecentAllyDataReady()) then
        return nil
    end
    local found, ally = pcall(C_RecentAllies.GetRecentAllyByGUID, guid)
    local note = found and ally and ally.interactionData and ally.interactionData.note
    return Kit.IsText(note, true) and note or nil
end

local function noteOn(unit)
    local name = Kit.FullName(unit)
    if not name then return nil end
    return module.db.notes[name] or gameNote(name, UnitGUID(unit)), name
end

-- The note's window -------------------------------------------------------------------------------

local window
local function createWindow()
    window = CreateFrame("Frame", "ForeverGearboxPlayerNote", UIParent)
    window:SetSize(360, 120)
    window:SetPoint("TOP", 0, -135) -- where the game's own dialogs open
    window:SetFrameStrata("DIALOG")
    window:EnableMouse(true)
    window:Hide()
    tinsert(UISpecialFrames, window:GetName()) -- Escape closes it
    CreateFrame("Frame", nil, window, "DialogBorderTemplate")
    window.text = window:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    window.text:SetPoint("TOP", 0, -20)
    window.text:SetWidth(320)
    window.box = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
    window.box:SetSize(300, 22)
    window.box:SetPoint("TOP", 0, -46)
    window.box:SetMaxLetters(MAX_LETTERS)
    window.box:SetAutoFocus(false)
    local function save()
        setNote(window.name, window.box:GetText())
        window:Hide()
    end
    local function close() window:Hide() end
    window.box:SetScript("OnEnterPressed", save)
    window.box:SetScript("OnEscapePressed", close)
    window.save = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    window.save:SetSize(120, 22)
    window.save:SetPoint("BOTTOMRIGHT", window, "BOTTOM", -4, 16)
    window.save:SetText(L.NOTES_SAVE)
    window.save:SetScript("OnClick", save)
    local cancel = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    cancel:SetSize(120, 22)
    cancel:SetPoint("BOTTOMLEFT", window, "BOTTOM", 4, 16)
    cancel:SetText(L.NOTES_CANCEL)
    cancel:SetScript("OnClick", close)
end

local function edit(name)
    if not window then createWindow() end
    window.name = name
    window.text:SetText(L.NOTES_PROMPT:format(name))
    window.box:SetText(module.db.notes[name] or "")
    window:Show()
    window.box:SetFocus()
end

-- The menu -----------------------------------------------------------------------------------------

-- Whom a unit menu is about, or nil for yourself and the other side. A name from chat may come with a
-- hyphen before the surname.
local function menuName(context)
    if type(context) ~= "table" or context.friendsList then return nil end
    local unit = context.unit
    if unit then
        local isPlayer, side = UnitIsPlayer(unit), UnitFactionGroup(unit)
        if not Kit.IsReadable(isPlayer) or not isPlayer then return nil end
        if not Kit.IsText(side) or side ~= UnitFactionGroup("player") then return nil end
    end
    local name = unit and Kit.FullName(unit)
    if not unit and Kit.IsText(context.name, true) then
        local separator = Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
        name = context.name:gsub("%-", separator, 1)
        if Kit.IsText(context.surname, true) then name = name .. separator .. context.surname end
    end
    if name and name ~= Kit.FullName("player") then return name end
end

local menusAdded = false
local function addToMenus()
    if menusAdded then return end
    menusAdded = true
    for _, menu in ipairs(MENUS) do
        Menu.ModifyMenu(menu, function(_, root, context)
            local name = module.enabled and menuName(context)
            if not name then return end
            root:CreateDivider()
            root:CreateButton(module.db.notes[name] and L.NOTES_EDIT or L.NOTES_ADD, function() edit(name) end)
        end)
    end
end

-- Tooltip and group -------------------------------------------------------------------------------

local function onTooltip(tooltip, data)
    if tooltip ~= GameTooltip or not module.db.tooltip then return end
    local guid = type(data) == "table" and data.guid
    if not Kit.IsText(guid, true) then return end
    local unit = UnitTokenFromGUID(guid)
    if not Kit.IsText(unit, true) then return end
    local isPlayer = UnitIsPlayer(unit)
    if not Kit.IsReadable(isPlayer) or not isPlayer then return end
    local note = noteOn(unit)
    if note then tooltip:AddLine(L.NOTES_LINE:format(note), 1, 0.82, 0, true) end
end

local met = nil -- full name -> true for those in the group already looked at; nil until the first look

-- A line for each newcomer with a note. Those there when the module starts (a /reload) are only noted.
local function lookAtGroup()
    local first, now = met == nil, {}
    if IsInGroup() then
        local raid = IsInRaid()
        for i = 1, raid and 40 or 4 do
            local unit = (raid and "raid" or "party") .. i
            local exists, isMe = UnitExists(unit), UnitIsUnit(unit, "player")
            if Kit.IsReadable(exists) and exists and Kit.IsReadable(isMe) and not isMe then
                local note, name = noteOn(unit)
                if name then
                    now[name] = true
                    if note and not first and not met[name] then module:Print(L.NOTES_JOINED:format(name, note)) end
                end
            end
        end
    end
    met = now
end

local lookSoon = Kit.Coalesce(module, 1, lookAtGroup)

ns.Test.PlayerNotes = { Look = lookAtGroup, Tooltip = onTooltip, Window = function() return window end }

module.OnEnable = function(self)
    met = nil
    addToMenus()
    self:TooltipPostCall(Enum.TooltipDataType.Unit, onTooltip)
    self:On("GROUP_ROSTER_UPDATE", lookSoon)
    lookSoon()
end

module.OnDisable = function()
    if window then window:Hide() end
end
