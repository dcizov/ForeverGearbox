-- Mana Cost Preview: shades on the player frame's mana bar the part a spell will use, while it is
-- being cast and (option `hover`) while a spell's tooltip is shown (action bars, spellbook). The
-- shade covers the end of the current fill, from mana - cost to mana; when the mana isn't enough it
-- turns red over the whole fill. Only while the display power is mana.
--
-- Draws an overlay on PlayerFrame_GetManaBar(), as Five Second Rule does (one level below its
-- spark); never touches the bar itself. The cost is C_Spell.GetSpellPowerCost's flat mana cost
-- (channels pay theirs as they start, so only casts are previewed).
-- Events: UNIT_SPELLCAST_START (unit, castGUID, spellID), UNIT_SPELLCAST_STOP/INTERRUPTED/FAILED,
-- UNIT_POWER_FREQUENT and UNIT_MAXPOWER while a preview shows, UNIT_DISPLAYPOWER,
-- PLAYER_ENTERING_WORLD. Spell tooltips through the Spell tooltip post call; GameTooltip's OnHide
-- ends the hover preview.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("GearboxManaCost", L.MANACOST_DESC, {
    enabled = false, -- class specific: off until the player turns it on, like Five Second Rule
    hover = true,
})
if not module then
    return
end

module.title = L.MANACOST_TITLE
module.category = "units"

module.options = {
    { key = "hover", name = L.MANACOST_HOVER, description = L.MANACOST_HOVER_DESC },
}

local MANA_CLASSES = { DRUID = true, HUNTER = true, MAGE = true, PALADIN = true, PRIEST = true,
    SHAMAN = true, WARLOCK = true }

function module:IsAvailable()
    return MANA_CLASSES[select(2, UnitClass("player"))] or false
end

local MANA = Enum.PowerType.Mana
local overlay, shade
local casting, hovered -- spell IDs previewed; the cast wins over the hover

-- The flat mana cost of a spell, or nil.
local function manaCost(spellID)
    if not Kit.IsNumber(spellID) then return nil end
    local costs = C_Spell.GetSpellPowerCost(spellID)
    for _, cost in ipairs(costs or {}) do
        if cost.type == MANA and Kit.IsNumber(cost.cost) and cost.cost > 0 then return cost.cost end
    end
end

local function attach()
    local host = PlayerFrame_GetManaBar and PlayerFrame_GetManaBar()
    if not host then return nil end
    if not overlay then
        overlay = CreateFrame("Frame", nil, host)
        shade = overlay:CreateTexture(nil, "OVERLAY")
        shade:SetColorTexture(1, 1, 1, 1)
        shade:Hide()
    end
    if overlay:GetParent() ~= host then overlay:SetParent(host) end
    overlay:ClearAllPoints()
    overlay:SetAllPoints(host)
    overlay:SetFrameLevel(host:GetFrameLevel() + 4)
    overlay:Show()
    return overlay
end

local function hide()
    if shade then shade:Hide() end
end

-- Draws the preview for the cast, else the hovered spell, else nothing.
local function draw()
    local cost = manaCost(casting) or (module.db.hover and manaCost(hovered))
    if not cost or UnitPowerType("player") ~= MANA or not attach() then return hide() end
    local mana, most = UnitPower("player", MANA), UnitPowerMax("player", MANA)
    local width = overlay:GetWidth()
    if not (Kit.IsNumber(mana) and Kit.IsNumber(most) and most > 0 and Kit.IsNumber(width) and width > 0) then
        return hide()
    end
    local from, to
    if cost > mana then
        from, to = 0, mana
        shade:SetVertexColor(1, 0.15, 0.1, 0.55) -- not enough: the whole fill in red
    else
        from, to = mana - cost, mana
        shade:SetVertexColor(1, 1, 1, 0.35) -- the part that goes
    end
    local left, right = width * from / most, width * to / most
    shade:ClearAllPoints()
    shade:SetPoint("TOPLEFT", overlay, "TOPLEFT", left, 0)
    shade:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", left, 0)
    shade:SetWidth(math.max(1, right - left))
    shade:Show()
end

local function onCastStart(_, _, _, spellID)
    casting = manaCost(spellID) and spellID or nil
    draw()
end

local function onCastEnd()
    if casting then
        casting = nil
        draw()
    end
end

local function onPower()
    if casting or hovered then draw() end
end

-- A spell tooltip on GameTooltip: data.id is the spell (that rank's) ID.
local function onSpellTooltip(tooltip, data)
    if tooltip ~= GameTooltip or not module.db.hover or type(data) ~= "table" then return end
    local spellID = Kit.IsNumber(data.id) and data.id or nil
    if spellID == hovered then return end
    hovered = spellID
    draw()
end

local function onTooltipHide()
    if hovered then
        hovered = nil
        draw()
    end
end

ns.ManaCost = { Cost = manaCost, Spell = onSpellTooltip, Hide = onTooltipHide } -- for the checks

module.OnEnable = function(self)
    self:OnUnit("UNIT_SPELLCAST_START", { "player" }, onCastStart)
    for _, event in ipairs({ "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED" }) do
        self:OnUnit(event, { "player" }, onCastEnd)
    end
    self:OnUnit("UNIT_POWER_FREQUENT", { "player" }, onPower)
    self:OnUnit("UNIT_MAXPOWER", { "player" }, onPower)
    self:OnUnit("UNIT_DISPLAYPOWER", { "player" }, draw)
    self:On("PLAYER_ENTERING_WORLD", draw)
    if Enum.TooltipDataType and Enum.TooltipDataType.Spell then
        self:TooltipPostCall(Enum.TooltipDataType.Spell, onSpellTooltip)
    end
    if GameTooltip then self:HookScript(GameTooltip, "OnHide", onTooltipHide) end
end

module.OnDisable = function()
    casting, hovered = nil, nil
    hide()
    if overlay then overlay:Hide() end
end

module.OnOptionChanged = function()
    if module.enabled then draw() end
end
