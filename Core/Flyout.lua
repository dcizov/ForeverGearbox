-- Shared pop-up grid of secure action buttons, used by Drawer Macros and Pet Food: full-size
-- action buttons (45 px, the main action bar's size) or small ones (30 px, SmallActionButtonTemplate,
-- as Blizzard's spell flyouts: Blizzard_ActionBar/Shared/SpellFlyout.xml), 2 px apart, on a dark box.
--
-- Only game art is used. Buttons are ActionButtonTemplate followed by SecureActionButtonTemplate,
-- the minimal combination Blizzard's ActionButton.lua supports, which gives the action bar frame,
-- highlight, pushed state, cooldown and count. The box is TooltipBackdropTemplate
-- (Blizzard_SharedXML) darkened like TooltipBorderedFrameTemplate.
--
-- Secure buttons can only be created, shown, hidden or re-attributed out of combat; callers must
-- check InCombatLockdown() before building or opening a flyout.
local _, ns = ...

local Flyout = {}
ns.Flyout = Flyout

Flyout.BUTTON = 45         -- ActionButtonTemplate
Flyout.GAP = 2             -- between buttons
Flyout.PADDING = 6         -- from the box's edge to the buttons, inside the tooltip border
Flyout.TEMPLATE = "ActionButtonTemplate, SecureActionButtonTemplate"
Flyout.SMALL = 30          -- SmallActionButtonTemplate
Flyout.SMALL_TEMPLATE = "SmallActionButtonTemplate, SecureActionButtonTemplate"

-- The dark box behind a flyout, covering `parent` and drawn under its buttons. SetBackdropColor is
-- guarded because it only exists once the template's BackdropTemplateMixin is applied.
function Flyout.Box(parent)
    local box = CreateFrame("Frame", nil, parent, "TooltipBackdropTemplate")
    box:SetAllPoints()
    box:SetFrameLevel(parent:GetFrameLevel())
    if box.SetBackdropColor then box:SetBackdropColor(0, 0, 0, 0.8) end
    return box
end

-- How big a flyout is around `cols` by `rows` buttons of `size` (default Flyout.BUTTON).
function Flyout.Size(cols, rows, size)
    size = size or Flyout.BUTTON
    local function span(n)
        return Flyout.PADDING * 2 + n * size + math.max(0, n - 1) * Flyout.GAP
    end
    return span(cols), span(rows)
end

-- Where the button in column `col`, row `row` (both from 1) sits, from the flyout's top left.
function Flyout.Point(col, row, size)
    local step = (size or Flyout.BUTTON) + Flyout.GAP
    return Flyout.PADDING + (col - 1) * step, -(Flyout.PADDING + (row - 1) * step)
end

-- A secure action button styled like an action bar slot. Out of combat only, like any secure frame.
-- The caller sets its "type" attribute and the matching action attributes. `size` Flyout.SMALL makes
-- a small one.
function Flyout.Button(parent, size)
    local small = size == Flyout.SMALL
    local button = CreateFrame("CheckButton", nil, parent, small and Flyout.SMALL_TEMPLATE or Flyout.TEMPLATE)
    button:SetSize(small and Flyout.SMALL or Flyout.BUTTON, small and Flyout.SMALL or Flyout.BUTTON)
    button:SetFrameLevel(parent:GetFrameLevel() + 2)
    -- Act on mouse release regardless of the "cast on key down" CVar. SecureActionButton_OnClick
    -- acts on the press while that CVar is on (the default), and only Blizzard's own buttons can
    -- flag a click as coming from the mouse; a button registered for "AnyUp" only must therefore
    -- set useOnKeyDown = false, or clicks do nothing. Release rather than press because callers
    -- hide the flyout in PostClick, which on the press would happen before the action fires.
    button:RegisterForClicks("AnyUp")
    button:SetAttribute("useOnKeyDown", false)
    -- A CheckButton stays checked after a click; an action button doesn't.
    button:SetScript("PostClick", function(self) self:SetChecked(false) end)
    return button
end

-- Darkens the icon for an unusable action, matching ActionButton's usable/unusable shading.
function Flyout.SetUsable(button, usable)
    local shade = usable and 1 or 0.4
    button.icon:SetVertexColor(shade, shade, shade)
end
