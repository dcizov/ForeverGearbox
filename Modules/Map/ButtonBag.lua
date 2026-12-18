-- Button Bag: collects other addons' minimap buttons into a single
-- bag button on the minimap edge. Clicking it fans the buttons out beside it; they fold away
-- closeAfter seconds after the mouse leaves. The bag is dragged around the minimap like any
-- minimap button.
--
-- A child of Minimap or MinimapBackdrop is collected when it is a named, unprotected Button whose
-- global name was set by addon code (issecurevariable is false) and whose centre is on or beyond
-- the minimap edge. LibDBIcon buttons are also collected from LibDBIcon's own list. HereBeDragons
-- map pins and unnamed buttons are left alone. A collected button still shows and hides as its addon decides; we only
-- own its parent and position, and restore both when the module is disabled.
--
-- Scans run every RESCAN seconds and after combat, never in combat: reparenting and moving a
-- frame that later becomes protected would be blocked or taint.
--
-- Right-click the bag for a menu of the collected buttons, where
-- each can be kept on the minimap or moved earlier or later; buttons scale with `buttonScale`; the
-- bag can be detached from the minimap (`detached`) and is then placed in Edit Mode like the
-- addon's other frames (Kit.EditMode: x, y, scale); LibDBIcon's fade-on-mouseover is paused while
-- a button is in the bag.
--
-- Settings: angle (bag position in degrees), direction, perLine (0 = single line), closeAfter,
-- buttonScale, detached, x, y, scale.
-- Saved: ForeverGearboxDB.buttonOrder (button global names in display order),
-- ForeverGearboxDB.bagKeep (names of buttons left on the minimap).
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasButtonBag", L.BAG_DESC, {
    enabled = true,
    angle = 225,
    direction = "left",
    perLine = 0,
    closeAfter = 1,
    buttonScale = 100,
    detached = false,
    x = -200,
    y = 200,
    scale = 100, -- detached only, set in Edit Mode
})
if not module then
    return
end

module.title = ns.Title(L.BAG_TITLE)
module.category = "map"

module.options = {
    { key = "direction", editMode = true, name = L.BAG_DIRECTION, description = L.BAG_DIRECTION_DESC,
      choices = { { "left", L.BAG_LEFT }, { "right", L.BAG_RIGHT }, { "up", L.BAG_UP }, { "down", L.BAG_DOWN } } },
    { key = "perLine", editMode = true, name = L.BAG_PER_LINE, description = L.BAG_PER_LINE_DESC, min = 0, max = 12, step = 1,
      zero = L.BAG_ONE_ROW },
    { key = "closeAfter", name = L.BAG_CLOSE, description = L.BAG_CLOSE_DESC, min = 0, max = 5, step = 0.5,
      format = L.BAG_SECONDS, zero = L.BAG_STAY_OPEN },
    { key = "buttonScale", editMode = true, name = L.BAG_SCALE, description = L.BAG_SCALE_DESC, min = 50, max = 150, step = 5,
      format = "%d%%" },
    { key = "detached", name = L.BAG_DETACH, description = L.BAG_DETACH_DESC },
}


function module:IsAvailable()
    return Minimap ~= nil
end

local CELL = 31   -- minimap button size (LibDBIcon's), also the fan-out grid step
local EDGE = 2    -- how far inside the minimap's edge a middle may be and still count as on it
local RESCAN = 3  -- seconds between looks for new buttons
local POLL = 0.2  -- seconds between looks at where the mouse is, while open

local bag, tray
-- button -> what giveBack restores: { parent, points, setPoint, clearAllPoints, alpha, level }.
-- setPoint/clearAllPoints are the button's own instance fields (rawget), usually nil.
local taken = {}
local order = {}  -- the buttons, in the order they show
-- Buttons already post-hooked (Show/Hide/SetShown). Hooks are permanent, so each button is
-- hooked once and the hooks check `taken` before acting. Weak keys let discarded frames go.
local hooked = setmetatable({}, { __mode = "k" })
local open = false
local away = 0    -- seconds the mouse has been off the bag and its buttons while open
local scanTimer = Kit.Timer(module)
local pollTimer = Kit.Timer(module)

-- Sort key for buttons not in the saved order: the global name minus common prefixes/suffixes.
local function buttonLabel(name)
    return (name:gsub("^LibDBIcon10_", ""):gsub("MinimapButton$", ""):gsub("^%s+", ""))
end

-- The saved display order: imported from MinimapButtonBag once, then extended with each new
-- button in the order it is collected.
local function savedOrder()
    local db = ns.DB()
    if type(db.buttonOrder) ~= "table" then db.buttonOrder = {} end
    return db.buttonOrder
end

-- Buttons the player keeps on the minimap (by global name), account-wide.
local function kept()
    local db = ns.DB()
    if type(db.bagKeep) ~= "table" then db.bagKeep = {} end
    return db.bagKeep
end

local function remember(name)
    local list = savedOrder()
    for _, known in ipairs(list) do
        if known == name then return end
    end
    list[#list + 1] = name
end

-- Imports MinimapButtonBag's order and settings once per account (via ns.ImportOnce). Its saved
-- variables (MBB_DB, MBB_Options) only exist while MBB is loaded; returning false retries later.
local function importMBB()
    if not ns.AddonLoaded("MBB") then return false end
    local list = type(MBB_DB) == "table" and MBB_DB.ButtonOrder
    if type(list) == "table" then
        wipe(savedOrder())
        for _, name in ipairs(list) do
            if type(name) == "string" then remember(name) end
        end
    end
    local options = type(MBB_Options) == "table" and MBB_Options
    if options then
        local pos = options.ButtonPos
        if options.AttachToMinimap == 1 and type(pos) == "table" and type(pos[1]) == "number" and type(pos[2]) == "number" then
            -- MBB stores the TOPLEFT offset of its 32 px button from the minimap's TOPLEFT;
            -- convert to the button centre relative to the minimap centre, then to an angle.
            local half = Minimap:GetWidth() / 2
            local dx, dy = pos[1] + 16 - half, pos[2] - 16 + half
            module.db.angle = math.floor(math.deg(math.atan2(dy, dx)) % 360 + 0.5)
        end
        local directions = { "left", "up", "right", "down" }
        if directions[options.ExpandDirection] then module.db.direction = directions[options.ExpandDirection] end
        module.db.perLine = ns.ClampInt(options.MaxButtonsPerLine, 0, 12) or module.db.perLine
        local closeAfter = tonumber(options.CollapseTimeout)
        if closeAfter and closeAfter == closeAfter then
            -- rounded to the option's 0.5 s step
            module.db.closeAfter = math.floor(math.max(0, math.min(5, closeAfter)) * 2 + 0.5) / 2
        end
    end
    module:Print(L.BAG_TAKEN_OVER)
end

-- The bag button ----------------------------------------------------------------------------------

local function square()
    return GetMinimapShape and GetMinimapShape() == "SQUARE"
end

-- Puts the bag just outside the minimap edge at module.db.angle. On a square minimap the unit
-- vector is stretched by sqrt(2) and clamped so the bag follows the square's edge.
local function placeBag()
    if module.db.detached then
        bag:SetParent(UIParent)
        bag:SetScale(module.db.scale / 100)
        Kit.EditMode.Place(bag, module.db.x, module.db.y)
        return
    end
    bag:SetParent(Minimap)
    bag:SetScale(1)
    bag:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    local angle = math.rad(module.db.angle)
    local radius = Minimap:GetWidth() / 2 + 5
    local x, y = math.cos(angle), math.sin(angle)
    if square() then
        x = math.max(-1, math.min(1, x * 1.4142))
        y = math.max(-1, math.min(1, y * 1.4142))
    end
    bag:ClearAllPoints()
    bag:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
end

-- OnUpdate while dragging: angle from minimap centre to cursor (cursor position is in screen
-- pixels, so divide by the minimap's effective scale first).
local function dragUpdate()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    module.db.angle = math.floor(math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360 + 0.5)
    placeBag()
end

local function close()
    open = false
    pollTimer:Cancel()
    if tray then tray:Hide() end
end

local function mouseOver()
    if bag:IsMouseOver() then return true end
    for _, button in ipairs(order) do
        if button:IsVisible() and button:IsMouseOver() then return true end
    end
    return false
end

-- Auto-close timer. Polling instead of OnLeave because the collected buttons' scripts belong to
-- their addons and moving between buttons would fire spurious leaves.
local function poll()
    if not open then return end
    if mouseOver() or module.db.closeAfter == 0 then
        away = 0
    else
        away = away + POLL
        if away >= module.db.closeAfter then
            close()
            return
        end
    end
    pollTimer:Start(POLL, poll)
end

-- Taking and giving back buttons ------------------------------------------------------------------

-- Installed over a collected button's SetPoint/ClearAllPoints so its addon can't move it back.
local function nothing() end

-- Sorts `order` by saved position, then by label for buttons with no saved position.
local function rank()
    local index = {}
    for i, name in ipairs(savedOrder()) do index[name] = i end
    table.sort(order, function(a, b)
        local ia, ib = index[a:GetName()] or math.huge, index[b:GetName()] or math.huge
        if ia ~= ib then return ia < ib end
        return buttonLabel(a:GetName()):lower() < buttonLabel(b:GetName()):lower()
    end)
end

local function layout()
    if not (tray and module.enabled) then return end
    local db = module.db
    local perLine = db.perLine > 0 and db.perLine or 1000 -- one line (x % math.huge is NaN)
    -- Collected buttons carry no-op SetPoint/ClearAllPoints, so call the real Region methods,
    -- taken from the bag (which is never collected) and applied to each button.
    local setPoint, clearAllPoints = bag.SetPoint, bag.ClearAllPoints
    local i = 0
    for _, button in ipairs(order) do
        if button:IsShown() then
            local along, across = i % perLine + 1, math.floor(i / perLine)
            local x, y
            if db.direction == "left" then x, y = -along, -across
            elseif db.direction == "right" then x, y = along, -across
            elseif db.direction == "up" then x, y = -across, along
            else x, y = -across, -along end
            clearAllPoints(button)
            setPoint(button, "CENTER", bag, "CENTER", x * CELL, y * CELL)
            i = i + 1
        end
    end
end

-- Collapses bursts of Show/Hide from collected buttons into one layout on the next frame.
local layoutSoon = Kit.Coalesce(function() layout() end, 0, module)

local function takeButton(button)
    if taken[button] or button:IsProtected() then return end
    local saved = {
        parent = button:GetParent(),
        points = {},
        setPoint = rawget(button, "SetPoint"),
        clearAllPoints = rawget(button, "ClearAllPoints"),
        alpha = button:GetAlpha(),
        level = button:GetFrameLevel(),
    }
    for i = 1, button:GetNumPoints() do saved.points[i] = { button:GetPoint(i) } end
    -- LibDBIcon fades a button out when the mouse leaves it (showOnMouseover); in the bag the
    -- button would vanish under the cursor, so pause that while we hold it.
    saved.showOnMouseover = rawget(button, "showOnMouseover")
    if saved.showOnMouseover then
        button.showOnMouseover = false
        if button.fadeOut then button.fadeOut:Stop() end
    end
    taken[button] = saved
    order[#order + 1] = button
    remember(button:GetName())
    button:SetParent(tray)
    button:SetFrameLevel(tray:GetFrameLevel() + 2)
    button:SetAlpha(1)
    -- Addons re-anchor their buttons around the minimap when their settings change; shadow the
    -- methods with instance-level no-ops so the button stays in the tray. giveBack restores them.
    button.SetPoint, button.ClearAllPoints = nothing, nothing
    if not hooked[button] then
        hooked[button] = true
        hooksecurefunc(button, "Show", function() if taken[button] then layoutSoon() end end)
        hooksecurefunc(button, "Hide", function() if taken[button] then layoutSoon() end end)
        -- SetShown is a separate C method and doesn't call Show or Hide.
        hooksecurefunc(button, "SetShown", function() if taken[button] then layoutSoon() end end)
    end
end

local function giveBack(button)
    local saved = taken[button]
    if not saved then return end
    taken[button] = nil
    button.SetPoint, button.ClearAllPoints = saved.setPoint, saved.clearAllPoints
    button:SetParent(saved.parent)
    button:SetFrameLevel(saved.level)
    button:SetAlpha(saved.alpha)
    if saved.showOnMouseover then button.showOnMouseover = saved.showOnMouseover end
    button:ClearAllPoints()
    for _, p in ipairs(saved.points) do button:SetPoint(unpack(p)) end
end

-- Gives one button back and drops it from the order (Keep on Minimap).
local function release(button)
    giveBack(button)
    for i, b in ipairs(order) do
        if b == button then table.remove(order, i) break end
    end
end

-- Whether the frame's centre lies on or beyond the minimap edge (within EDGE px inside it),
-- comparing in the minimap's coordinate space.
local function onEdge(frame)
    local fx, fy = frame:GetCenter()
    local mx, my = Minimap:GetCenter()
    if not (fx and mx) then return false end
    local ratio = frame:GetEffectiveScale() / Minimap:GetEffectiveScale()
    local dx, dy = fx * ratio - mx, fy * ratio - my
    local half = Minimap:GetWidth() / 2
    if square() then return math.max(math.abs(dx), math.abs(dy)) >= half - EDGE end
    return math.sqrt(dx * dx + dy * dy) >= half - EDGE
end

-- HereBeDragons' minimap pins (frame -> data), which are map markers rather than buttons.
local function libraryPins()
    local pins = LibStub and LibStub("HereBeDragons-Pins-2.0", true)
    return pins and type(pins.minimapPins) == "table" and pins.minimapPins or nil
end

local function addonButton(frame, pins)
    if frame == bag or taken[frame] or (pins and pins[frame]) then return false end
    if not frame:IsObjectType("Button") or frame:IsProtected() then return false end
    local name = frame:GetName()
    if not name or issecurevariable(name) then return false end -- nameless, or Blizzard's own
    if kept()[name] then return false end
    return onEdge(frame)
end

-- Collects new buttons; re-sorts and lays out only when something was added.
local function scan()
    if not module.enabled or InCombatLockdown() then return end
    local before = #order
    local pins = libraryPins()
    for _, parent in ipairs({ Minimap, MinimapBackdrop }) do
        if parent then
            for _, child in ipairs({ parent:GetChildren() }) do
                if addonButton(child, pins) then takeButton(child) end
            end
        end
    end
    local icons = LibStub and LibStub("LibDBIcon-1.0", true)
    if icons and icons.GetButtonList then
        for _, name in ipairs(icons:GetButtonList()) do
            local button = icons:GetMinimapButton(name)
            if button and not taken[button] and button:GetName() and not button:IsProtected()
                and not kept()[button:GetName()] then
                takeButton(button)
            end
        end
    end
    if #order ~= before then
        rank()
        layout()
    end
end

-- The bag ------------------------------------------------------------------------------------------

-- Moves a button one place earlier (-1) or later (+1) in the saved order.
local function move(name, step)
    local list = savedOrder()
    for i, known in ipairs(list) do
        if known == name then
            local j = i + step
            if list[j] then list[i], list[j] = list[j], list[i] end
            break
        end
    end
    rank()
    layout()
end

local function setKept(name, keep)
    kept()[name] = keep or nil
    if InCombatLockdown() then return end -- the next scan after combat sorts it out
    if keep then
        for _, button in ipairs(order) do
            if button:GetName() == name then release(button) break end
        end
        layout()
    else
        scan()
    end
end

-- Right-click menu: every collected or kept button, each with Keep on Minimap and Move
-- Earlier/Later.
local function showMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    local names = {}
    for _, button in ipairs(order) do names[#names + 1] = button:GetName() end
    for name in pairs(kept()) do names[#names + 1] = name end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L.BAG_TITLE)
        if #names == 0 then root:CreateButton(L.BAG_MENU_NONE, function() end) end
        for _, name in ipairs(names) do
            local entry = root:CreateButton(buttonLabel(name))
            entry:CreateCheckbox(L.BAG_MENU_KEEP, function() return kept()[name] == true end,
                function() setKept(name, not kept()[name]) end)
            if not kept()[name] then
                entry:CreateButton(L.BAG_MENU_EARLIER, function() move(name, -1) end)
                entry:CreateButton(L.BAG_MENU_LATER, function() move(name, 1) end)
            end
        end
    end)
end

local function toggle()
    if open then
        close()
        return
    end
    scan()
    open, away = true, 0
    tray:Show()
    layout()
    pollTimer:Start(POLL, poll)
end

-- Builds the bag in the standard minimap-button style (MiniMap-TrackingBorder ring, round
-- UI-Minimap-Background, icon, the zoom buttons' highlight, the pressed-icon nudge),
-- plus `tray`, the parent the collected buttons are moved into, shown only while the bag is open.
local function createBag()
    bag = CreateFrame("Button", nil, Minimap)
    bag:SetSize(CELL, CELL)
    bag:SetFrameStrata("MEDIUM")
    bag:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    bag:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    bag:RegisterForDrag("LeftButton")
    bag:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local border = bag:CreateTexture(nil, "OVERLAY")
    border:SetSize(50, 50)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")
    local background = bag:CreateTexture(nil, "BACKGROUND")
    background:SetSize(24, 24)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetPoint("CENTER")
    local icon = bag:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    icon:SetPoint("CENTER")
    bag.icon = icon
    -- Pressed look of Blizzard's minimap buttons (MiniMapButtonTemplate, Blizzard_Minimap/Shared/
    -- MinimapButtonTemplate.lua): the icon moves 1 px right and down while held. Done here on our
    -- own icon, since Blizzard's handlers look the icon up by a global name the bag doesn't have.
    local function press(down)
        icon:ClearAllPoints()
        if down then icon:SetPoint("CENTER", 1, -1) else icon:SetPoint("CENTER") end
    end
    bag:SetScript("OnMouseDown", function() press(true) end)
    bag:SetScript("OnMouseUp", function() press(false) end)
    bag:SetScript("OnHide", function() press(false) end)
    bag:SetMovable(true)
    bag:SetClampedToScreen(true)
    bag:SetScript("OnClick", function(self, button)
        if button == "RightButton" then showMenu(self) else toggle() end
    end)
    -- On the minimap: drag around its edge, as any minimap button. Detached, Edit Mode places it.
    bag:SetScript("OnDragStart", function(self)
        if not module.db.detached then self:SetScript("OnUpdate", dragUpdate) end
    end)
    bag:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    bag:SetScript("OnEnter", function(self)
        if GameTooltip:IsForbidden() then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L.BAG_TITLE)
        ns.Hint(GameTooltip, L.BAG_HINT)
        ns.Hint(GameTooltip, module.db.detached and L.BAG_HINT_EDITMODE or L.BAG_HINT_DRAG)
        GameTooltip:Show()
    end)
    bag:SetScript("OnLeave", GameTooltip_Hide)

    tray = CreateFrame("Frame", nil, bag)
    tray:SetSize(1, 1)
    tray:SetPoint("CENTER")
    tray:SetFrameStrata("MEDIUM")
    tray:SetFrameLevel(bag:GetFrameLevel() + 1)
    tray:Hide()
end

-- Collected buttons are sized through the tray; the grid step grows with them, so the layout
-- (in tray coordinates) stays the same.
local function applyScale()
    if tray then tray:SetScale(module.db.buttonScale / 100) end
end

-- Every RESCAN seconds, but the minimap's children are only gone through when their number
-- changed (a new button is a new child), or every FULL_EVERY rescans in case one moved onto the
-- edge: going through them every time (map pins included) took up to 5 ms (/fgb profile, 2026-12-18).
local FULL_EVERY = 10
local lastCount, sinceFull = nil, 0
local function childCount()
    local n = 0
    for _, parent in ipairs({ Minimap, MinimapBackdrop }) do
        if parent and parent.GetNumChildren then n = n + (parent:GetNumChildren() or 0) end
    end
    local icons = LibStub and LibStub("LibDBIcon-1.0", true)
    if icons and icons.GetButtonList then n = n + #icons:GetButtonList() end
    return n
end

local function rescan()
    local count = childCount()
    sinceFull = sinceFull + 1
    if count ~= lastCount or sinceFull >= FULL_EVERY then
        if not InCombatLockdown() then lastCount, sinceFull = count, 0 end
        scan()
    end
    scanTimer:Start(RESCAN, rescan)
end

-- Returns every collected button to its addon, newest first.
local function releaseAll()
    close()
    for i = #order, 1, -1 do
        giveBack(order[i])
        order[i] = nil
    end
end

-- Detached, the bag gets an Edit Mode box like the addon's other frames; on the minimap it has none.
local function placeInEditMode()
    if module.db.detached then
        Kit.EditMode.Register(module, bag, L.BAG_TITLE, placeBag)
    else
        Kit.EditMode.Unregister(bag)
    end
end

local replaced = ns.Replaces(module, {
    addon = "MBB", import = importMBB, notice = { L.BAG_OLD, L.BAG_OLD_DESC },
})

module.OnEnable = function(self)
    if not replaced.Enable() then return end
    if not bag then createBag() end
    bag:Show()
    placeBag()
    applyScale()
    placeInEditMode()
    self:On("PLAYER_REGEN_ENABLED", scan)
    lastCount = nil -- a full look when turned on
    rescan()
end

module.OnDisable = function()
    replaced.Stop()
    scanTimer:Cancel()
    releaseAll()
    if bag then
        bag:Hide()
        bag:SetParent(Minimap)
    end
end

module.OnOptionChanged = function()
    if replaced.Running() and bag then
        placeBag()
        applyScale()
        placeInEditMode()
        layout()
    end
end
