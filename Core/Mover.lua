-- Kit.EditMode: our own frames placed while Blizzard's Edit Mode is open. Forever's Edit Mode has no
-- way for an addon to add a system, so we only listen to it opening and closing (EventRegistry's
-- EditMode.Enter / EditMode.Exit) and put a box of our own over each of our frames, in Blizzard's
-- look and layer (blue, gold once clicked, the name on hover). Drag it to move the frame, or click
-- it and nudge it with the arrow keys (1 px, 10 with Shift), as Blizzard's boxes; right-click for
-- its scale and a reset. Keys work as in Blizzard's Edit Mode (EditModeDialogs.lua's dialog
-- OnKeyDown): the settings dialog takes the keyboard while a frame is picked and keeps every key,
-- arrows nudge, Escape lets go (instead of closing Edit Mode), Print Screen still takes a picture;
-- nothing is picked, the dialog is hidden and the keyboard is the game's again. Only one frame is
-- picked at a time: picking ours clears Blizzard's selection (ClearSelectedSystem, out of combat
-- only, where it runs through Blizzard's secure delegate), picking one of Blizzard's lets go of ours
-- (post-hooks on SelectSystem / SetSelectedSystem, installed once the manager exists). Other
-- addons' Edit Mode boxes keep a selection of their own that Blizzard's manager doesn't know of, so
-- a click anywhere but on our box, our dialog, an open menu or the Edit Mode window
-- (GLOBAL_MOUSE_DOWN, while Edit Mode is open; GetMouseFoci says what was clicked) lets go of ours
-- too; a click on the empty world keeps it, as Blizzard's does. Combat starting lets go and stops
-- a drag. Our boxes are as bright as Blizzard's: while Edit Mode is open, the alpha of a shown
-- Blizzard box's pieces (a system frame's `Selection`, read only) is copied onto ours a few times
-- a second, so an addon that dims or hides Blizzard's boxes dims or hides ours too. A click also opens a settings dialog beside it, in the look of Blizzard's
-- own (EditModeSystemSettingsDialog, Blizzard_EditMode/Shared/EditModeDialogs.xml): the frame's
-- name, Scale, the module's options marked `editMode = true`, and Reset Position. It is built from
-- the same stock pieces (DialogBorderTranslucentTemplate, MinimalSliderWithSteppersTemplate,
-- WowStyle1DropdownTemplate, UICheckButtonTemplate), never from Blizzard's Edit Mode templates,
-- whose mixins report to its own dialog. Blizzard's Edit Mode frames are never touched.
--
-- A module placed this way has the defaults x, y (offset of the frame's center from the screen's
-- center, in UIParent units; nil = the module's default spot) and scale (50 to 200, percent).
--
--   Kit.EditMode.Register(module, frame, label, apply, onChange)
--       From OnEnable. apply() places the frame from module.db; onChange(active) is told when Edit
--       Mode opens (true) and closes (false), to show a sample. The box goes when the module
--       turns off.
--   Kit.EditMode.Unregister(frame)    takes the frame's box away (it can be registered again), for a
--                                     frame only placed this way some of the time (Button Bag)
--   Kit.EditMode.Place(frame, x, y)   centers the frame at that offset, whatever its scale
--   Kit.EditMode.PlaceWithSecure(anchor, secure, db)   places a plain anchor and the secure frame it
--                                     stands for (nil: not made yet) at db.x, db.y in db.scale percent
--   Kit.EditMode.IsActive()           whether Edit Mode is open
--   Kit.EditMode.Options(module)      the options its dialog lists (`editMode = true`), as model rows
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local EditMode = {}
Kit.EditMode = EditMode

local registered = {} -- frame -> { module, label, apply, onChange, box }
local active = false
local away = false -- Blizzard's own boxes are put away though Edit Mode is open
local refreshDialog -- the settings dialog, below

function EditMode.IsActive()
    local manager = EditModeManagerFrame
    if not (manager and manager.IsEditModeActive) then return false end
    return manager:IsEditModeActive() and true or false
end

function EditMode.Place(frame, x, y)
    local scale = frame:GetScale()
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", x / scale, y / scale)
end

-- Edit Mode can't move protected frames, so it moves `anchor`, a plain frame, and the secure frame
-- gets the same numbers once out of combat. Not an anchor to the plain one: anchoring a secure
-- frame to another makes that one protected too.
function EditMode.PlaceWithSecure(anchor, secure, db)
    local scale, x, y = db.scale / 100, db.x, db.y
    anchor:SetScale(scale)
    EditMode.Place(anchor, x, y)
    if not secure then return end
    Kit.AfterCombat(function()
        secure:SetScale(scale)
        EditMode.Place(secure, x, y)
    end)
end

-- The frame's center as an offset from the screen's center, in UIParent units.
local function offset(frame)
    local cx, cy = frame:GetCenter()
    if not cx then return nil end
    local ratio = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local ux, uy = UIParent:GetCenter()
    return cx * ratio - ux, cy * ratio - uy
end

local function showMenu(info)
    local module = info.module
    MenuUtil.CreateContextMenu(info.box, function(_, root)
        root:CreateTitle(info.label)
        -- A few sizes, as the game's own scale steps; a value saved from the old 10 % steps is
        -- listed too, so it stays checked.
        local values, current = { 50, 75, 100, 125, 150, 200 }, module.db.scale
        if not tContains(values, current) then
            values[#values + 1] = current
            table.sort(values)
        end
        for _, value in ipairs(values) do
            root:CreateRadio(("%d%%"):format(value), function()
                return module.db.scale == value
            end, function()
                module.db.scale = value
                Kit.Call(info.apply)
                refreshDialog() -- its Scale slider
            end)
        end
        root:CreateDivider()
        root:CreateButton(L.EDITMODE_RESET, function()
            module.db.x, module.db.y = nil, nil
            module.db.scale = nil
            Kit.Call(info.apply)
            refreshDialog()
        end)
    end)
end

-- Blizzard's look for a frame in Edit Mode (EditModeSystemSelectionLayout and its two texture kits,
-- Blizzard_EditMode/Shared/EditModeSystemTemplates): blue while it can be picked, gold once picked.
-- Their layout table is a local of Blizzard's, so the same pieces are named here and laid out on
-- our own box by NineSliceUtil.ApplyLayout (it only makes textures on the frame it's given). Their
-- template itself isn't used: its scripts select the frame in Blizzard's Edit Mode manager.
local LAYOUT = {
    TopRightCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = 8 },
    TopLeftCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = 8 },
    BottomLeftCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = -8 },
    BottomRightCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = -8 },
    TopEdge = { atlas = "_%s-NineSlice-EdgeTop" },
    BottomEdge = { atlas = "_%s-NineSlice-EdgeBottom" },
    LeftEdge = { atlas = "!%s-NineSlice-EdgeLeft" },
    RightEdge = { atlas = "!%s-NineSlice-EdgeRight" },
    Center = { atlas = "%s-NineSlice-Center", x = -8, y = 8, x1 = 8, y1 = -8 },
}
local HIGHLIGHT, SELECTED = "editmode-actionbar-highlight", "editmode-actionbar-selected"

local selected -- the info whose box is picked (gold), or nil
local glow = 1  -- how bright our boxes are: Blizzard's boxes' alpha, read while Edit Mode is open

local function dim(box)
    for piece in pairs(LAYOUT) do
        local texture = box[piece]
        if type(texture) == "table" and texture.SetAlpha then texture:SetAlpha(glow) end
    end
end

local function look(info, picked)
    local box = info.box
    local kit = picked and SELECTED or HIGHLIGHT
    if box.kit ~= kit then
        NineSliceUtil.ApplyLayout(box, LAYOUT, kit)
        box.kit = kit
    end
    box.text:SetShown(picked or box:IsMouseOver())
    dim(box)
end

-- The alpha of the first shown Blizzard Edit Mode box, or nil when none shows.
local function blizzardGlow()
    local manager = EditModeManagerFrame
    local systems = manager and manager.registeredSystemFrames
    if type(systems) ~= "table" then return nil end
    for _, system in ipairs(systems) do
        local selection = type(system) == "table" and system.Selection
        if type(selection) == "table" and selection.IsShown and selection:IsShown() then
            for _, piece in ipairs({ "Center", "TopEdge", "TopLeftCorner" }) do
                local texture = selection[piece]
                if type(texture) == "table" and texture.GetAlpha then return texture:GetAlpha() end
            end
        end
    end
    return nil
end

local function followGlow()
    local alpha = blizzardGlow()
    if not alpha or math.abs(alpha - glow) < 0.01 then return end
    glow = alpha
    for _, info in pairs(registered) do
        if info.box then dim(info.box) end
    end
end

local inCombat = false  -- from PLAYER_REGEN_*: InCombatLockdown() is still false in REGEN_DISABLED
local downKeys = {}     -- keys held over the dialog, for Shift (cleared when it hides)

local function combat()
    return inCombat or InCombatLockdown()
end

-- Picks `info`'s box (nil: none). Picking the one already picked changes nothing, so the dialog
-- stays where the player dragged it.
local function pick(info)
    if info and combat() then return end
    if info == selected then return end
    local before = selected
    selected = info
    if before and before.box then look(before, false) end
    -- Blizzard's own selection is left as it is: calling EditModeManagerFrame:ClearSelectedSystem
    -- from here ran Edit Mode's code tainted, and its systems then failed on secret values "while
    -- execution tainted by ForeverGearbox" (the Cooldown Manager, logged 2026-12-12, 431 times).
    if info then look(info, true) end
    refreshDialog(true)
end

local NUDGE = { LEFT = { -1, 0 }, RIGHT = { 1, 0 }, UP = { 0, 1 }, DOWN = { 0, -1 } }

local function nudge(info, key)
    local step = NUDGE[key]
    if not (info and step) or combat() then return false end
    local db = info.module.db
    local by = (downKeys.LSHIFT or downKeys.RSHIFT or IsShiftKeyDown()) and 10 or 1
    local x, y = db.x, db.y
    if type(x) ~= "number" or type(y) ~= "number" then
        x, y = offset(info.frame)
        if not x then return false end
    end
    db.x, db.y = math.floor(x + step[1] * by + 0.5), math.floor(y + step[2] * by + 0.5)
    Kit.Call(info.apply) -- the module places it, and redraws what depends on where it is
    return true
end

local function newBox(info)
    -- As Blizzard's boxes: MEDIUM strata at a high level, under its Edit Mode window (DIALOG).
    local box = CreateFrame("Frame", nil, UIParent)
    box:SetFrameStrata("MEDIUM")
    box:SetFrameLevel(1000)
    box:SetToplevel(true)
    box:SetAllPoints(info.frame)
    box:EnableMouse(true)
    box:RegisterForDrag("LeftButton")
    box:Hide()
    info.box = box

    -- The name as EditModeSystemSelectionTemplate's Label: GameFontHighlightLarge over the whole box,
    -- stepping down to Medium and Small (ShrinkUntilTruncateFontStringMixin, Blizzard_SharedXML/
    -- SecureUtil.lua) when it doesn't fit. The mixin goes on our own font string only.
    local text = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    text:SetAllPoints()
    Mixin(text, ShrinkUntilTruncateFontStringMixin)
    text:SetFontObjectsToTry("GameFontHighlightLarge", "GameFontHighlightMedium", "GameFontHighlightSmall")
    text:SetText(info.label)
    text:Hide()
    box.text = text
    look(info, false)

    box:SetScript("OnEnter", function() text:Show() end)
    box:SetScript("OnLeave", function() text:SetShown(selected == info) end)
    -- Picked on the press, as Blizzard's boxes (EditModeSystemSelectionBaseMixin:OnMouseDown).
    box:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" or button == "RightButton" then pick(info) end
    end)
    box:SetScript("OnDragStart", function()
        if combat() then return end
        pick(info)
        info.dragging = true
        info.frame:SetMovable(true)
        info.frame:StartMoving()
    end)
    box:SetScript("OnDragStop", function()
        local frame = info.frame
        if not info.dragging then return end
        info.dragging = false
        frame:StopMovingOrSizing()
        local x, y = offset(frame)
        if not x then return end
        x, y = math.floor(x + 0.5), math.floor(y + 0.5)
        info.module.db.x, info.module.db.y = x, y
        EditMode.Place(frame, x, y)
        Kit.Call(info.apply) -- the module places it, and redraws what depends on where it is
        refreshDialog()
    end)
    box:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and not combat() then showMenu(info) end
    end)
    return box
end

-- Tells the module only of a real change, so a module turned off outside Edit Mode isn't asked

-- The settings dialog -------------------------------------------------------------------------------
-- Sizes as Blizzard's: rows 32 high, labels 100 wide in GameFontHighlightMedium, controls 5 px
-- after them (sliders 200 wide, dropdowns 225), 20 px of room at the sides.

local dialog
local SCALE = { key = "scale", min = 50, max = 200, step = 5, format = "%d%%" }

-- The module's options for the dialog: those marked `editMode`, with Settings' model rows (kind).
-- ns.SettingsModel comes from Core/Settings/Settings.lua, which loads after this file; the dialog
-- opens only in Edit Mode, after login, so it is there by then.
function EditMode.Options(module)
    local list = {}
    for _, row in ipairs(ns.SettingsModel.Rows(module)) do
        if row.option and row.option.editMode then list[#list + 1] = row end
    end
    return list
end

-- Blizzard_SharedXML/Shared/Slider/MinimalSlider.xml and .lua.
local function formatters(option)
    local labels = MinimalSliderWithSteppersMixin.Label
    return { [labels.Right] = CreateMinimalSliderFormatter(labels.Right, function(value)
        return ns.SettingsModel.SliderText(option, value)
    end) }
end

-- One row: a label and a slider or dropdown, or a checkbox with its name after it. row.update
-- shows the value now and greys the row out when it can't be used (an option it needs is off).
local function newRow(kind, option, get, set, usable)
    local row = CreateFrame("Frame", nil, dialog)
    row:SetSize(330, 32)
    row.update = function() end
    if kind == "checkbox" then
        local box = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
        box:SetSize(32, 32)
        box:SetPoint("LEFT", -5, 0)
        local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        text:SetPoint("LEFT", box, "RIGHT", 5, 0)
        text:SetText(option.name or option.key)
        box:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
        row.update = function()
            box:SetChecked(get() == true)
            local on = usable()
            box:SetEnabled(on)
            text:SetTextColor(unpack(on and Kit.Colors.white or Kit.Colors.disabled))
        end
        return row
    end
    local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
    label:SetSize(100, 32)
    label:SetPoint("LEFT")
    label:SetJustifyH("LEFT")
    label:SetText(option.name or option.key)
    if kind == "dropdown" then
        local dropdown = CreateFrame("DropdownButton", nil, row, "WowStyle1DropdownTemplate")
        dropdown:SetWidth(200)
        dropdown:SetPoint("LEFT", label, "RIGHT", 5, 0)
        dropdown:SetupMenu(function(_, root)
            for _, choice in ipairs(option.choices) do
                root:CreateRadio(choice[2], function() return get() == choice[1] end, function() set(choice[1]) end)
            end
        end)
        row.update = function()
            dropdown:GenerateMenu()
            dropdown:SetEnabled(usable())
        end
        return row
    end
    local slider = CreateFrame("Frame", nil, row, "MinimalSliderWithSteppersTemplate")
    slider:SetSize(200, 32)
    slider:SetPoint("LEFT", label, "RIGHT", 5, 0)
    slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
        if not row.initializing then set(value) end
    end, row)
    row.update = function()
        if row.dragging then return end
        row.initializing = true
        slider:Init(get(), option.min, option.max, (option.max - option.min) / (option.step or 1), formatters(option))
        row.initializing = false
        if slider.SetEnabled then slider:SetEnabled(usable()) end
    end
    slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnInteractStart, function() row.dragging = true end, row)
    slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnInteractEnd, function() row.dragging = false end, row)
    return row
end

local function newDialog()
    dialog = CreateFrame("Frame", nil, UIParent)
    dialog:SetFrameStrata("DIALOG")
    dialog:SetFrameLevel(200)
    dialog:SetClampedToScreen(true)
    dialog:SetMovable(true)
    dialog:EnableMouse(true)
    dialog:RegisterForDrag("LeftButton")
    dialog:SetScript("OnDragStart", dialog.StartMoving)
    dialog:SetScript("OnDragStop", dialog.StopMovingOrSizing)
    -- The keyboard is the dialog's while it shows (a frame is picked), and every key stays here.
    dialog:EnableKeyboard(true)
    dialog:SetScript("OnKeyDown", function(_, key)
        downKeys[key] = true
        if key == "PRINTSCREEN" then
            Screenshot()
        elseif key == "ESCAPE" then
            pick(nil)
        else
            nudge(selected, key)
        end
    end)
    dialog:SetScript("OnKeyUp", function(_, key) downKeys[key] = nil end)
    dialog:SetScript("OnHide", function() wipe(downKeys) end)
    CreateFrame("Frame", nil, dialog, "DialogBorderTranslucentTemplate"):SetAllPoints()
    dialog.title = dialog:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
    dialog.title:SetPoint("TOP", 0, -15)
    local close = CreateFrame("Button", nil, dialog, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT")
    close:SetScript("OnClick", function() pick(nil) end)
    dialog.reset = CreateFrame("Button", nil, dialog, "UIPanelButtonTemplate")
    dialog.reset:SetSize(180, 28)
    dialog.reset:SetText(L.EDITMODE_RESET)
    dialog.reset:SetScript("OnClick", function()
        local info = selected
        if not info then return end
        info.module.db.x, info.module.db.y, info.module.db.scale = nil, nil, nil
        Kit.Call(info.apply)
        refreshDialog()
    end)
    dialog:Hide()
end

-- The rows of one frame, made once: Scale, then the module's Edit Mode options.
local function rowsOf(info)
    if info.rows then return info.rows end
    local module, rows = info.module, {}
    local function update()
        for _, row in ipairs(rows) do row.update() end
    end
    rows[1] = newRow("slider", { name = L.EDITMODE_SCALE, min = SCALE.min, max = SCALE.max, step = SCALE.step,
        format = SCALE.format }, function() return module.db.scale end, function(value)
            module.db.scale = value
            Kit.Call(info.apply)
        end, function() return true end)
    for _, model in ipairs(EditMode.Options(module)) do
        local Model = ns.SettingsModel
        rows[#rows + 1] = newRow(model.kind, model.option, function() return Model.Get(module, model) end,
            function(value)
                if Model.Set(module, model, value) then update() end
            end, function() return Model.RowUsable(module, model) end)
    end
    info.rows = rows
    return rows
end


-- Shows the dialog for the picked frame, or hides it. `place`: put it beside the frame, on the side
-- with more room (a new pick); otherwise it stays where it is.
function refreshDialog(place)
    local info = selected
    if dialog then
        for _, other in pairs(registered) do
            for _, row in ipairs(other.rows or {}) do if other ~= info then row:Hide() end end
        end
    end
    if not info then
        if dialog then dialog:Hide() end
        return
    end
    if combat() then return end
    if not dialog then
        newDialog()
        place = true
    end
    dialog.title:SetText(info.label)
    local y = 50
    for _, row in ipairs(rowsOf(info)) do
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 20, -y)
        row.update()
        row:Show()
        y = y + 34
    end
    dialog.reset:ClearAllPoints()
    dialog.reset:SetPoint("TOP", 0, -(y + 8))
    dialog:SetSize(370, y + 56)
    if not place and dialog:IsShown() then return end
    -- The box covers the frame in UIParent's units, so its center and width say where the frame is.
    local cx, cy = info.box:GetCenter()
    local width = info.box:GetWidth()
    dialog:ClearAllPoints()
    if cx and cy then
        if cx < UIParent:GetWidth() / 2 then
            dialog:SetPoint("LEFT", UIParent, "BOTTOMLEFT", cx + width / 2 + 10, cy)
        else
            dialog:SetPoint("RIGHT", UIParent, "BOTTOMLEFT", cx - width / 2 - 10, cy)
        end
    else
        dialog:SetPoint("CENTER")
    end
    dialog:Show()
end

-- to redraw after its OnDisable.
local function show(info, on)
    if not on and selected == info then pick(nil) end
    if on then look(info, selected == info) end
    info.box:SetShown(on)
    if (info.shown or false) == on then return end
    info.shown = on
    if info.onChange then Kit.Call(info.onChange, on) end
end

-- Blizzard's Edit Mode loads after us on Forever, so the hooks go in once its manager exists: from
-- Register and from Edit Mode opening.
local hooked = false
local setEditModeOpen -- below
local function install()
    local manager = EditModeManagerFrame
    if hooked or not manager then return end
    hooked = true
    -- Picking one of Blizzard's frames lets go of ours. Post-hooks only.
    for _, name in ipairs({ "SelectSystem", "SetSelectedSystem" }) do
        if type(manager[name]) == "function" then
            hooksecurefunc(manager, name, function()
                pick(nil)
            end)
        end
    end
    -- Blizzard puts its boxes away and back without leaving Edit Mode (while a window opened from it shows):
    -- ours go along. Leaving and entering call these too, just before the events below.
    for name, on in pairs({ ShowSystemSelections = true, HideSystemSelections = false }) do
        if type(manager[name]) == "function" then
            hooksecurefunc(manager, name, function()
                away = not on
                if not on then pick(nil) end
                setEditModeOpen(on)
            end)
        end
    end
end

function EditMode.Register(module, frame, label, apply, onChange)
    install()
    local defaults = module.defaults
    assert(type(defaults.x) == "number" and type(defaults.y) == "number" and type(defaults.scale) == "number",
        "Kit.EditMode.Register needs the defaults x, y and scale")
    assert(not frame:IsProtected(), "Kit.EditMode.Register is for a frame of our own that isn't protected")
    if not module.enabled then return false end
    local info = registered[frame]
    if not info then
        info = { frame = frame, label = label }
        newBox(info)
        registered[frame] = info
        ns.OnModuleStop(module, function()
            if registered[frame] == info and info.module == module then
                info.live = false
                show(info, false)
            end
        end)
    end
    info.module, info.label, info.apply, info.onChange, info.live = module, label, apply, onChange, true
    if active or (EditMode.IsActive() and not away) then show(info, true) end
    return true
end

function EditMode.Unregister(frame)
    local info = registered[frame]
    if not (info and info.live) then return end
    info.live = false
    show(info, false)
end

-- Whether `frame` is `root` or inside it.
local function within(frame, root)
    local seen = 0
    while frame and seen < 50 do
        if frame == root then return true end
        frame = frame.GetParent and frame:GetParent() or nil
        seen = seen + 1
    end
    return false
end

-- A click while one of ours is picked: on something that isn't ours, another box (another addon's,
-- or one of Blizzard's frames) takes over, so ours lets go.
local function clickedElsewhere()
    if not selected then return end
    local menu = Menu.GetManager():GetOpenMenu()
    if menu and menu:IsMouseOver() then return end
    local focus = GetMouseFoci()[1]
    if focus == nil or focus == WorldFrame then return end
    if within(focus, dialog) or within(focus, EditModeManagerFrame) then return end
    for _, info in pairs(registered) do
        if info.box and within(focus, info.box) then return end
    end
    pick(nil)
end

local watcher -- the event frame, below

local GLOW_EVERY = 0.25 -- seconds between looks at Blizzard's boxes while Edit Mode is open

function setEditModeOpen(on)
    active = on
    if watcher then
        if on then watcher:RegisterEvent("GLOBAL_MOUSE_DOWN") else watcher:UnregisterEvent("GLOBAL_MOUSE_DOWN") end
        if on then
            followGlow()
            local since = 0
            watcher:SetScript("OnUpdate", function(_, elapsed)
                since = since + elapsed
                if since < GLOW_EVERY then return end
                since = 0
                followGlow()
            end)
        else
            watcher:SetScript("OnUpdate", nil)
        end
    end
    for _, info in pairs(registered) do
        if info.live then show(info, on) end
    end
end

local owner = {}
EventRegistry:RegisterCallback("EditMode.Enter", function() install(); setEditModeOpen(true) end, owner)
EventRegistry:RegisterCallback("EditMode.Exit", function() pick(nil); setEditModeOpen(false) end, owner)
install()

-- Combat: let go of the picked frame and stop a drag (Edit Mode itself closes in combat).
watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
watcher:SetScript("OnEvent", function(_, event)
    if event == "GLOBAL_MOUSE_DOWN" then
        clickedElsewhere()
        return
    end
    inCombat = event == "PLAYER_REGEN_DISABLED"
    if not inCombat then return end
    for _, info in pairs(registered) do
        if info.dragging then
            info.dragging = false
            info.frame:StopMovingOrSizing()
            Kit.Call(info.apply)
        end
    end
    pick(nil)
end)

ns.Test.Mover = {
    Offset = offset,
    Nudge = nudge,
    Select = function(frame) -- picks the frame's box as a click does (nil: none)
        local info = frame and registered[frame]
        pick(info and info.live and info or nil)
    end,
    Dialog = function() return dialog end, -- the dialog, once made
    Glow = function() return glow end, -- how bright our boxes are now (Blizzard's boxes' alpha)
}
