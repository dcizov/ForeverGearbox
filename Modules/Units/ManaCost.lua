-- Mana Cost Preview: shades on the player frame's mana bar the part a spell will use while its
-- tooltip is shown (action bars, spellbook), before you cast it. The shade covers the end of the
-- current fill, from mana - cost to mana; when the mana isn't enough it turns red over the whole
-- fill. Only while the display power is mana. While a spell is cast, Blizzard's own player frame
-- shades its cost (ManaCostPredictionBar), so this adds only what comes before: no cast preview.
--
-- Look: Blizzard's own mana cost prediction (ManaCostPredictionBarTemplate on the player frame): the
-- mana bar's status atlas in POWERBAR_PREDICTION_COLOR_MANA (a colour the client sets at run time;
-- 0, 0.447, 1 if absent), no edge; the same atlas in red over the whole fill when the mana isn't
-- enough.
--
-- Draws an overlay on PlayerFrame_GetManaBar(), as Five Second Rule does (one level below its
-- spark); never touches the bar itself. The cost is C_Spell.GetSpellPowerCost's flat mana cost
-- (channels pay theirs as they start, so only casts are previewed).
-- Troubleshooting Log (Kit.Log, while the player has it on): each finished cast's predicted cost and
-- the mana it took (mana at its start minus mana SPENT_CHECK seconds after it succeeded; regen in
-- that time makes it a little low).
--
-- Events: UNIT_SPELLCAST_START and _SUCCEEDED (the log only), UNIT_POWER_FREQUENT and UNIT_MAXPOWER
-- while a preview shows, UNIT_DISPLAYPOWER,
-- PLAYER_ENTERING_WORLD. Spell tooltips through the Spell tooltip post call; GameTooltip's OnHide
-- ends the hover preview.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("GearboxManaCost", L.MANACOST_DESC, {
    enabled = true, -- class specific: IsAvailable keeps it idle for other classes
})
if not module then
    return
end

module.title = L.MANACOST_TITLE
module.category = "combat"


local MANA_CLASSES = { DRUID = true, HUNTER = true, MAGE = true, PALADIN = true, PRIEST = true,
    SHAMAN = true, WARLOCK = true }

function module:IsAvailable()
    return MANA_CLASSES[select(2, UnitClass("player"))] or false
end

local MANA = Enum.PowerType.Mana
local overlay, shade
local ATLAS = "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana-Status"
local FALLBACK = { 0, 0.447, 1, 1 }
local function tint()
    local c = _G.POWERBAR_PREDICTION_COLOR_MANA
    if type(c) == "table" and c.GetRGBA then
        local r, g, b, a = c:GetRGBA()
        if Kit.IsNumber(r) and Kit.IsNumber(g) and Kit.IsNumber(b) then return r, g, b, Kit.IsNumber(a) and a or 1 end
    end
    return FALLBACK[1], FALLBACK[2], FALLBACK[3], FALLBACK[4]
end
local hovered -- the spell ID previewed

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
        if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(ATLAS) and shade:SetAtlas(ATLAS, false) ~= false) then
            shade:SetColorTexture(1, 1, 1, 1) -- no such atlas: a plain fill in the same colour
        end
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

-- Draws the preview for the hovered spell, else nothing.
local function draw()
    local cost = manaCost(hovered)
    if not cost or UnitPowerType("player") ~= MANA or not attach() then return hide() end
    local mana, most = UnitPower("player", MANA), UnitPowerMax("player", MANA)
    local width = overlay:GetWidth()
    if not (Kit.IsNumber(mana) and Kit.IsNumber(most) and most > 0 and Kit.IsNumber(width) and width > 0) then
        return hide()
    end
    local from, to
    if cost > mana then
        from, to = 0, mana
        shade:SetVertexColor(1, 0.15, 0.1, 0.8) -- not enough: the whole fill in red
    else
        from, to = mana - cost, mana
        shade:SetVertexColor(tint()) -- the part that goes
    end
    local left, right = width * from / most, width * to / most
    shade:ClearAllPoints()
    shade:SetPoint("TOPLEFT", overlay, "TOPLEFT", left, 0)
    shade:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", left, 0)
    shade:SetWidth(math.max(1, right - left))
    shade:Show()
end

local SPENT_CHECK = 0.2
local pending -- the cast being logged: { spell, predicted, before }

-- Troubleshooting Log: a cast's predicted cost, to compare with what it took.
local function onCastStart(_, _, _, spellID)
    if not Kit.Logging() then return end
    local predicted = manaCost(spellID)
    local mana = UnitPower("player", MANA)
    pending = predicted and Kit.IsNumber(mana) and { spell = spellID, predicted = predicted, before = mana } or nil
end

local function onPower()
    if hovered then draw() end
end

-- A spell tooltip on GameTooltip: data.id is the spell (that rank's) ID.
local function onSpellTooltip(tooltip, data)
    if tooltip ~= GameTooltip or type(data) ~= "table" then return end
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

-- Troubleshooting Log: the cast finished; what it took, read once the mana has dropped.
local function onCastDone(_, _, _, spellID)
    local entry = pending
    pending = nil
    if not (entry and entry.spell == spellID and Kit.Logging()) then return end
    C_Timer.After(SPENT_CHECK, function()
        local mana = UnitPower("player", MANA)
        if Kit.IsNumber(mana) then entry.took = entry.before - mana end
        Kit.Log(module, "casts", entry)
    end)
end

module.OnEnable = function(self)
    self:OnUnit("UNIT_SPELLCAST_START", { "player" }, onCastStart)
    self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", { "player" }, onCastDone)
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
    hovered, pending = nil, nil
    hide()
    if overlay then overlay:Hide() end
end

module.OnOptionChanged = function()
    if module.enabled then draw() end
end
