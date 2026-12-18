-- Drawer Macros editor: a strip docked under Blizzard's macro window (Blizzard_MacroUI, MacroFrame)
-- shown while the selected macro is a drawer. It lists the drawer's buttons and supports:
--   * dropping a spell, item, mount or macro onto the strip (append) or onto a button (insert);
--   * dragging a button to reorder it, or off the strip to remove it;
--   * right-clicking a button to remove it.
-- Edits are written as #/cast spell:ID, #/use item:ID or #/macro Name lines and saved with
-- EditMacro; the macro window shows the new text by itself (UPDATE_MACROS).
--
-- Depends on Drawers.lua (ns.Drawers) for parsing and limits; loads after it. Only MacroFrameText's
-- contents and addon-owned frames are changed; MacroFrame is only hooked (HookScript), never
-- replaced, to avoid tainting Blizzard's macro UI. Blizzard_MacroUI is load-on-demand, so creation
-- waits for its ADDON_LOADED.
local _, ns = ...
local Drawers = ns.Drawers
if not Drawers then
    return
end

local L = ns.L
local Flyout = ns.Flyout
local module = Drawers.module

local SCALE = 0.8        -- scales ActionButtonTemplate to about the size of the macro window's icons
local SIZE = Flyout.BUTTON * SCALE
local GAP = 4
local PAD = 10

local strip, hint, ghost
local slots = {}
local dragging -- index of the slot being dragged, nil otherwise

-- Splits a macro body into its header (first line), #/ entries (without the "#") and remaining
-- non-empty lines, each trimmed and in original order.
local function split(body)
    local header, entries, others = nil, {}, {}
    for line in ((body or ""):gsub("\r", "") .. "\n"):gmatch("(.-)\n") do
        local text = line:match("^%s*(.-)%s*$")
        if not header then
            header = text
        else
            local command = text:match("^#%s*(/.+)$")
            if command then
                entries[#entries + 1] = command
            elseif text ~= "" then
                others[#others + 1] = text
            end
        end
    end
    return header or "#drawer", entries, others
end

-- Inverse of split: header, then entries, then other lines. Keeping other lines last keeps the
-- module's /click at the end, where Drawers.lua expects it.
local function join(header, entries, others)
    local lines = { header }
    for _, command in ipairs(entries) do lines[#lines + 1] = "#" .. command end
    for _, line in ipairs(others) do lines[#lines + 1] = line end
    return table.concat(lines, "\n")
end
Drawers.Split, Drawers.Join = split, join

-- Converts the cursor contents (GetCursorInfo) into a drawer line, or nil if unsupported.
-- Spell cursor payloads differ between clients: spellID is normally the 4th value, with a
-- fallback for clients that return the ID first. Mounts are stored as their summon spell.
local function lineFromCursor()
    local kind, a, b, c = GetCursorInfo()
    if kind == "spell" then
        local id = type(c) == "number" and c or (type(a) == "number" and b == nil and a) or nil
        if id then return "/cast spell:" .. id end
    elseif kind == "item" and type(a) == "number" then
        return "/use item:" .. a
    elseif kind == "macro" and a then
        local name = GetMacroInfo(a)
        if name then return "/macro " .. name end
    elseif kind == "mount" and C_MountJournal and C_MountJournal.GetMountInfoByID then
        for _, id in ipairs({ a, b }) do
            if type(id) == "number" then
                local _, spellID = C_MountJournal.GetMountInfoByID(id)
                if type(spellID) == "number" then return "/cast spell:" .. spellID end
            end
        end
    end
end
Drawers.LineFromCursor = lineFromCursor

-- Current macro window text ("" when the edit box does not exist yet).
local function text()
    return MacroFrameText and MacroFrameText:GetText() or ""
end

-- The selected macro's index for EditMacro, read from the macro window (reads only), or nil.
local function selectedMacro()
    local ok, index = pcall(MacroFrame.GetSelectedIndex, MacroFrame)
    local base = MacroFrame.macroBase
    if ok and type(index) == "number" and type(base) == "number" then return base + index end
end

-- Saves the new body with EditMacro; the macro window reloads its text itself on UPDATE_MACROS
-- (MacroFrameMixin:OnEvent), and Drawers.lua rebuilds then. The window's text box and its Save
-- are never touched from here: writing them made the macro window's state ours (taint audit,
-- 2026-12-18). Rejects bodies that would exceed MAX_BODY once the /click line is appended (99 is
-- a stand-in for the widest handler index). Not in combat: EditMacro is blocked there.
local function commit(header, entries, others)
    local body = join(header, entries, others)
    if #Drawers.WithClick(body, 99) > Drawers.MAX_BODY then
        ns.Say(module, L.DRAWERS_EDITOR_TOO_LONG)
        return false
    end
    local index = selectedMacro()
    if InCombatLockdown() or not index then return false end
    EditMacro(index, nil, nil, body)
    return true
end

-- Inserts the cursor contents at `index` (append when nil) and clears the cursor on success.
local function receive(index)
    local line = lineFromCursor()
    if not line then return end
    local header, entries, others = split(text())
    if #entries >= Drawers.MAX_BUTTONS then
        ns.Say(module, L.DRAWERS_EDITOR_FULL:format(Drawers.MAX_BUTTONS))
        return
    end
    index = math.min(index or #entries + 1, #entries + 1)
    table.insert(entries, index, line)
    if commit(header, entries, others) then ClearCursor() end
end

local function remove(index)
    local header, entries, others = split(text())
    if entries[index] then
        table.remove(entries, index)
        commit(header, entries, others)
    end
end

local function move(from, to)
    local header, entries, others = split(text())
    if not entries[from] or from == to then return end
    local line = table.remove(entries, from)
    table.insert(entries, math.min(to, #entries + 1), line)
    commit(header, entries, others)
end

-- Display ----------------------------------------------------------------------------------------

-- Grid-positions the first `count` slots across the strip width and sizes the strip to fit them
-- plus the hint line. Uses a fallback width before the strip has been laid out.
local function layout(count)
    local width = strip:GetWidth()
    if not (width and width > 0) then width = 330 end
    local perRow = math.max(1, math.floor((width - PAD * 2 + GAP) / (SIZE + GAP)))
    local rows = math.max(1, math.ceil(count / perRow))
    for i, slot in ipairs(slots) do
        if i <= count then
            local row, col = math.floor((i - 1) / perRow), (i - 1) % perRow
            slot:ClearAllPoints()
            -- SetPoint offsets are in the slot's scaled coordinates, so divide by SCALE.
            slot:SetPoint("TOPLEFT", strip, "TOPLEFT", (PAD + col * (SIZE + GAP)) / SCALE,
                -(PAD + row * (SIZE + GAP)) / SCALE)
            slot:Show()
        else
            slot:Hide()
        end
    end
    local buttons = count == 0 and 24 or rows * SIZE + (rows - 1) * GAP
    strip:SetHeight(PAD * 2 + buttons + 16)
end

-- Shows the strip only for a visible drawer macro while Drawers is active; reloads slot icons.
local function refresh()
    if not strip then return end
    local body = text()
    if not (Drawers.Active() and MacroFrame:IsShown() and MacroFrameText:IsShown() and Drawers.IsDrawer(body)) then
        strip:Hide()
        return
    end
    local _, entries = split(body)
    local count = math.min(#entries, Drawers.MAX_BUTTONS)
    for i = 1, count do
        local slot = slots[i]
        slot.action = Drawers.ParseLine(entries[i])
        slot.icon:SetTexture(slot.action.icon or Drawers.QUESTION)
        slot.icon:SetAlpha(1)
    end
    for i = count + 1, #slots do slots[i].action = nil end
    hint:SetText(count == 0 and L.DRAWERS_EDITOR_EMPTY or L.DRAWERS_EDITOR_HINT)
    hint:ClearAllPoints()
    if count == 0 then hint:SetPoint("CENTER", 0, 8) else hint:SetPoint("BOTTOM", 0, 8) end
    layout(count)
    strip:Show()
end
Drawers.RefreshEditor = refresh

-- Finishes an internal drag: drop on a slot moves there, on the strip moves to the end, anywhere
-- else removes the entry.
local function endDrag(from)
    if dragging ~= from then return end
    dragging = nil
    ghost:Hide()
    if slots[from] then slots[from].icon:SetAlpha(1) end
    for i, slot in ipairs(slots) do
        if slot:IsShown() and slot:IsMouseOver() then return move(from, i) end
    end
    if strip:IsMouseOver() then
        move(from, math.huge) -- dropped on the strip, not on a button: to the end
    else
        remove(from) -- dragged off: out of the drawer
    end
end

local function tooltip(slot)
    local action = slot.action
    if not action then return end
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(slot, "ANCHOR_RIGHT")
    if action.kind == "spell" then
        GameTooltip:SetSpellByID(action.id)
    elseif action.kind == "item" then
        GameTooltip:SetItemByID(action.id)
    else
        GameTooltip:SetText(action.label or "")
    end
    ns.Hint(GameTooltip, L.DRAWERS_EDITOR_SLOT_TIP)
    GameTooltip:Show()
end

-- Creates an editor slot. ActionButtonTemplate is used only for its look; slots are not secure
-- because they only edit text. Drags of internal slots use a ghost icon instead of the cursor so
-- that nothing is picked up into the game's cursor.
local function newSlot(i)
    local slot = CreateFrame("CheckButton", nil, strip, "ActionButtonTemplate")
    slot:SetScale(SCALE)
    slot:SetSize(Flyout.BUTTON, Flyout.BUTTON)
    slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    slot:RegisterForDrag("LeftButton")
    slot:SetScript("OnClick", function(self, button)
        self:SetChecked(false)
        if GetCursorInfo() then
            receive(i)
        elseif button == "RightButton" then
            remove(i)
        end
    end)
    slot:SetScript("OnReceiveDrag", function() receive(i) end)
    slot:SetScript("OnDragStart", function(self)
        if not self.action or GetCursorInfo() then return end
        dragging = i
        ghost.icon:SetTexture(self.icon:GetTexture())
        ghost:Show()
        self.icon:SetAlpha(0.3)
    end)
    slot:SetScript("OnDragStop", function() endDrag(i) end)
    slot:SetScript("OnEnter", tooltip)
    slot:SetScript("OnLeave", GameTooltip_Hide)
    slot:Hide()
    slots[i] = slot
end

-- Builds the strip, hint, drag ghost and slots once Blizzard_MacroUI exists, and hooks the macro
-- window so the strip follows selection and visibility changes.
local function create()
    if strip or not (MacroFrame and MacroFrameText) then return end
    strip = CreateFrame("Frame", nil, MacroFrame)
    strip:SetPoint("TOPLEFT", MacroFrame, "BOTTOMLEFT", 0, -2)
    strip:SetPoint("TOPRIGHT", MacroFrame, "BOTTOMRIGHT", 0, -2)
    strip:SetHeight(60)
    strip:EnableMouse(true)
    -- The macro window's own text box (MacroFrameTextBackground) is a TooltipBackdropTemplate.
    local box = CreateFrame("Frame", nil, strip, "TooltipBackdropTemplate")
    box:SetAllPoints()
    box:SetFrameLevel(strip:GetFrameLevel())
    strip:SetScript("OnReceiveDrag", function() receive() end)
    strip:SetScript("OnMouseUp", function() if GetCursorInfo() then receive() end end)
    strip:Hide()

    hint = strip:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", PAD, 0)
    hint:SetPoint("RIGHT", -PAD, 0)

    ghost = CreateFrame("Frame", nil, UIParent)
    ghost:SetSize(SIZE, SIZE)
    ghost:SetFrameStrata("TOOLTIP")
    ghost.icon = ghost:CreateTexture(nil, "ARTWORK")
    ghost.icon:SetAllPoints()
    ghost:Hide()
    ghost:SetScript("OnUpdate", function(self)
        local x, y = GetCursorPosition()
        local scale = UIParent:GetEffectiveScale()
        self:ClearAllPoints()
        self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
    end)

    for i = 1, Drawers.MAX_BUTTONS do newSlot(i) end

    MacroFrameText:HookScript("OnTextChanged", refresh)
    MacroFrameText:HookScript("OnShow", refresh)
    MacroFrameText:HookScript("OnHide", refresh)
    MacroFrame:HookScript("OnShow", refresh)
    MacroFrame:HookScript("OnHide", function()
        if dragging then endDrag(dragging) end
    end)
    refresh()
end

Drawers.CreateEditor = create

-- Blizzard_MacroUI is load-on-demand: create on its ADDON_LOADED, or immediately if another addon
-- already loaded it.
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
    if name == "Blizzard_MacroUI" or MacroFrame then
        create()
        if strip then self:UnregisterAllEvents() end
    end
end)
if MacroFrame then create() end
