-- Five Second Rule: after a successful spell that costs mana, a spark sweeps across the player
-- frame's mana bar for five seconds, the time before spirit-based mana regeneration resumes at
-- full rate. Only shown while the player's display power is mana (not in druid bear/cat form).
--
-- Draws an overlay on PlayerFrame_GetManaBar(); never touches the secure bar itself.
-- Events: UNIT_SPELLCAST_SUCCEEDED (unit, castGUID, spellID), UNIT_DISPLAYPOWER,
-- PLAYER_ENTERING_WORLD. No settings beyond enabled.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasFiveSecondRule", L.FIVESEC_DESC, {
    enabled = true, -- class specific: IsAvailable keeps it idle for other classes
})
if not module then
    return
end

module.title = L.FIVESEC_TITLE
module.category = "combat"

-- Classes with a mana bar on this client; others never see the module.
local MANA_CLASSES = { DRUID = true, HUNTER = true, MAGE = true, PALADIN = true, PRIEST = true,
    SHAMAN = true, WARLOCK = true }

function module:IsAvailable()
    return MANA_CLASSES[select(2, UnitClass("player"))] or false
end

local RULE = 5 -- seconds
local MANA = Enum.PowerType.Mana
local overlay, spark, sweep, move

-- The player cast bar's spark (atlas ui-castingbar-pip at 8 x 20, CastingBarFrameBaseTemplate's
-- Spark in Blizzard_UIPanels_Game/Mainline/CastingBarFrame.xml), moved across the bar by a
-- Translation animation whose offset is set to the bar's width at play time (the bar can be
-- resized). The classic spark file stands in on a client without that atlas.
local PIP = "ui-castingbar-pip"
local function createSpark(host)
    overlay = CreateFrame("Frame", nil, host)
    spark = overlay:CreateTexture(nil, "OVERLAY")
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(PIP) then
        spark:SetAtlas(PIP)
        spark:SetSize(8, 20)
    else
        spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
        spark:SetBlendMode("ADD")
        spark:SetSize(16, 28)
    end
    spark:SetPoint("CENTER", overlay, "LEFT")
    spark:Hide()
    sweep = spark:CreateAnimationGroup()
    move = sweep:CreateAnimation("Translation")
    move:SetDuration(RULE)
    move:SetSmoothing("NONE")
    sweep:SetScript("OnFinished", function() spark:Hide() end)
    sweep:SetScript("OnStop", function() spark:Hide() end)
end

-- Re-attaches the overlay to the current mana bar and hides it (alpha 0) when the display power
-- isn't mana. Run on login/zone and whenever the player's display power changes.
local function sync()
    local host = PlayerFrame_GetManaBar() -- the same lookup Hide Player Power Bar uses
    if not host then return end
    if not overlay then createSpark(host) end
    if overlay:GetParent() ~= host then overlay:SetParent(host) end
    overlay:ClearAllPoints()
    overlay:SetAllPoints(host)
    overlay:SetFrameLevel(host:GetFrameLevel() + 5)
    overlay:SetAlpha(UnitPowerType("player") == MANA and 1 or 0)
    overlay:Show()
end

-- Whether the spell has a mana cost (flat or per second). Kit.IsNumber guards against
-- unreadable spell IDs.
local function costsMana(spellID)
    local costs = Kit.IsNumber(spellID) and C_Spell.GetSpellPowerCost(spellID)
    for _, cost in ipairs(costs or {}) do
        if cost.type == MANA and ((cost.cost or 0) > 0 or (cost.costPerSec or 0) > 0) then return true end
    end
    return false
end

-- Restarts the sweep on every mana-costing cast, since each cast resets the five seconds.
local function onManaSpent(_, _, _, spellID)
    if not (overlay and costsMana(spellID)) then return end
    sweep:Stop()
    move:SetOffset(overlay:GetWidth(), 0)
    spark:Show()
    sweep:Play()
end

module.OnEnable = function(self)
    self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", { "player" }, onManaSpent)
    self:OnUnit("UNIT_DISPLAYPOWER", { "player" }, sync)
    self:On("PLAYER_ENTERING_WORLD", sync)
    sync()
end

module.OnDisable = function()
    if overlay then
        sweep:Stop()
        overlay:Hide()
    end
end
