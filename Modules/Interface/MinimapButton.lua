-- Minimap Button (module GearboxMinimapButton): a gear button on the minimap edge. Left-click opens
-- ForeverGearbox's settings, right-click the Loot History window (what you looted this login).
-- Dragged around the minimap edge like any minimap button (option `angle`, degrees); on a square
-- minimap it follows the square's edge. Its global name lets Button Bag collect it with the rest.
--
-- Our own Button, parented to Minimap (an unprotected Blizzard frame we only anchor to, never
-- change); shown and hidden with the module.
local _, ns = ...
local L = ns.L

local module = ns.Register("GearboxMinimapButton", L.MINIMAPBTN_DESC, {
    enabled = true,
    angle = 200,
})
if not module then return end
module.title = L.MINIMAPBTN_TITLE
module.category = "interface"

local button

local function square()
    return GetMinimapShape and GetMinimapShape() == "SQUARE"
end

local function place()
    local angle = math.rad(module.db.angle)
    local radius = Minimap:GetWidth() / 2 + 5
    local x, y = math.cos(angle), math.sin(angle)
    if square() then
        x = math.max(-1, math.min(1, x * 1.4142))
        y = math.max(-1, math.min(1, y * 1.4142))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
end

-- While dragging: the angle from the minimap's centre to the cursor (screen pixels over its scale).
local function dragUpdate()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    module.db.angle = math.floor(math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360 + 0.5)
    place()
end

local function onClick(_, which)
    if which == "RightButton" then
        if ns.LootHistory and ns.LootHistory.Toggle then ns.LootHistory.Toggle() end
    else
        ns.OpenSettings()
    end
end

local function create()
    button = CreateFrame("Button", "ForeverGearboxMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(50, 50)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")
    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(24, 24)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetPoint("CENTER")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    icon:SetPoint("CENTER")
    -- The pressed look of the game's minimap buttons: the icon 1 px right and down while held.
    local function press(down)
        icon:ClearAllPoints()
        if down then icon:SetPoint("CENTER", 1, -1) else icon:SetPoint("CENTER") end
    end
    button:SetScript("OnMouseDown", function() press(true) end)
    button:SetScript("OnMouseUp", function() press(false) end)
    button:SetScript("OnHide", function() press(false) end)
    button:SetScript("OnClick", onClick)
    button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", dragUpdate) end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function(self)
        if GameTooltip:IsForbidden() then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L.ADDON_TITLE)
        ns.Hint(GameTooltip, L.MINIMAPBTN_LEFT)
        ns.Hint(GameTooltip, L.MINIMAPBTN_RIGHT)
        ns.Hint(GameTooltip, L.MINIMAPBTN_DRAG)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        if not GameTooltip:IsForbidden() then GameTooltip:Hide() end
    end)
end

module.OnEnable = function()
    if not Minimap then return end -- always there in game
    if not button then create() end
    place()
    button:Show()
end

module.OnDisable = function()
    if button then
        button:SetScript("OnUpdate", nil)
        button:Hide()
    end
end

ns.MinimapButton = { Click = onClick, Button = function() return button end } -- for the checks
