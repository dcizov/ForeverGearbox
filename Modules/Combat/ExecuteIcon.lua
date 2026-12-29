-- Execute Icon (module GearboxExecute): your class's finishing blow (Execute, Hammer of Wrath,
-- Shadowburn, Shadow Word: Death, Ferocious Bite, Eviscerate) shown as an icon while its hit would
-- kill your target. Placed in Edit Mode.
--
-- The target's health is secret on Forever (UnitHealth: SecretReturns), so Lua never compares it.
-- A StatusBar takes secret values (SetMinMaxValues / SetValue: SecretArguments AllowedWhenTainted)
-- and does the comparing: a bar LONG icons wide, max = the target's health, value = the estimated
-- hit, sits in a frame one icon wide that clips its children, flush with the bar's right end. The
-- icon rides the right end of the (invisible) fill, so it's inside the frame only when the fill
-- reaches the end: hit >= health (it slides in over the last 1 / LONG of the health).
--
-- The hit is estimated low on purpose (a missing icon costs a global cooldown, a wrong one the
-- fight):
--   * the low end of the spell's description: "X to Y" or "X-Y", a finisher's row for your combo
--     points ("3 points: 394-502 damage"), else its first number; plus "each extra point of rage
--     (energy) into N" times the rage or energy beyond the cost, where readable. Combo points that
--     can't be read count as 1.
--   * times a ratio learned from the game's damage meter after each fight (C_DamageMeter, readable
--     out of combat): the spell's damage over what its casts were estimated at, crits taken out with
--     your crit chance. Misses and overkill stay out of the damage, which only lowers it. Until a
--     fight has taught it: 1 for spells (spell power isn't counted), PHYSICAL_GUESS for melee
--     (armor isn't known).
-- C_Spell.IsSpellUsable, when readable, hides the icon while the spell can't be cast (Execute and
-- Hammer of Wrath above 20% health, not enough rage).
--
-- Troubleshooting Log (Kit.Log, while the player has it on): each finisher cast (its estimate and
-- whether the target was dead KILL_CHECK seconds later), and each learned ratio. Whether the icon
-- showed can't be logged: measuring its bar, laid out from secret health, is blocked.
--
-- Events: PLAYER_TARGET_CHANGED, UNIT_HEALTH (target), UNIT_POWER_FREQUENT (player: rage, energy,
-- combo points), SPELL_UPDATE_USABLE, SPELLS_CHANGED, UNIT_SPELLCAST_SUCCEEDED (player: the casts
-- a fight's ratio is learned from), PLAYER_REGEN_ENABLED (learning). Settings: x, y, scale (Edit
-- Mode); ratios per character (spell ID -> { ratio, weight }).
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("GearboxExecute", L.EXECUTE_DESC, {
    enabled = true, -- class specific: IsAvailable keeps it idle for other classes
    x = 0,
    y = 130, -- above your character
    scale = 100,
    ratios = {},
})

module.title = L.EXECUTE_TITLE
module.category = "combat"
module.perCharacter = { ratios = true }

-- Per class: a spell ID of the finishing blow (any rank: only its name is used, the best rank you
-- know is found in your spellbook), whether it's a melee hit, and the power its extra points
-- turn into damage. IDs from Forever's SpellName table, build 1.60.1.71542.
local RAGE, ENERGY = 1, 3 -- Enum.PowerType
local ABILITIES = {
    WARRIOR = { id = 5308, melee = true, power = RAGE },          -- Execute
    PALADIN = { id = 24275 },                                     -- Hammer of Wrath
    WARLOCK = { id = 17877, school = 6 },                         -- Shadowburn
    PRIEST = { id = 401955, school = 6 },                         -- Shadow Word: Death (Forever's)
    DRUID = { id = 22568, melee = true, power = ENERGY, combo = true }, -- Ferocious Bite
    ROGUE = { id = 2098, melee = true, combo = true },            -- Eviscerate
}
local HOLY = 2 -- GetSpellCritChance's school index for Hammer of Wrath

function module:IsAvailable()
    return ABILITIES[select(2, UnitClass("player"))] ~= nil
end

local SIZE = 40
local LONG = 1000
local PHYSICAL_GUESS = 0.65 -- melee hits against armor, until a fight teaches the real ratio
-- A fight's ratio outside [min, max]: something else got counted. Older fights count as at most
-- `cap` casts, so new gear catches up.
local RATIO_BOUNDS = { min = 0.3, max = 2, cap = 10 }
local MELEE_CRIT, SPELL_CRIT = 2, 1.5
local METER_TRIES, METER_WAIT = 6, 0.5

local frame, bar, icon
local ability -- { id, info } for the best rank known, or nil
local fight = {} -- spell ID -> { casts, expected } this fight
local preview = false
local meterRetry = Kit.Timer(module)

-- Reading the description ------------------------------------------------------------------------------

-- Thousands separators out ("1,020", "1.020", "1 020"); decimals ("2.5") stay.
local function plain(text)
    text = text:gsub("(%d)\194\160(%d%d%d)%f[%D]", "%1%2")
    return (text:gsub("(%d)[,. ](%d%d%d)%f[%D]", "%1%2"))
end

-- The low end of a hit for `points` combo points, and the damage per extra rage or energy point.
local function parse(desc, points)
    if not Kit.IsText(desc, true) then return nil end
    desc = plain(desc)
    local perPoint = tonumber(desc:match("extra point of %a+ into (%d+%.?%d*)")) or 0
    local rows, top = {}, 0
    for line in desc:gmatch("[^\n]+") do
        local n, low = line:match("^%s*(%d+)[^%d:]*:%s*(%d+)")
        n, low = tonumber(n), tonumber(low)
        if n and low then
            rows[n] = low
            top = math.max(top, n)
        end
    end
    if top > 0 then
        for n = math.min(points or 1, top), 1, -1 do
            if rows[n] then return rows[n], perPoint end
        end
        return nil
    end
    local low = desc:match("(%d+)%s*%-%s*%d+") or desc:match("(%d+)%s+%a+%s+%d+")
    if not low then
        for number, after in desc:gmatch("(%d+%.?%d*)(%s*%%?)") do
            if not after:find("%%") then
                low = number
                break
            end
        end
    end
    return tonumber(low), perPoint
end

-- The ability ------------------------------------------------------------------------------------------

local function findAbility()
    ability = nil
    local info = ABILITIES[select(2, UnitClass("player"))]
    local name = info and C_Spell.GetSpellName(info.id)
    if not Kit.IsText(name, true) then return end
    local best = Kit.SpellbookRanks()[name]
    if best then ability = { id = best.id, info = info } end
end

local function comboPoints()
    local points = GetComboPoints("player", "target")
    return Kit.IsNumber(points) and points > 0 and points or 1
end

-- Rage or energy beyond the spell's cost; 0 when it can't be read.
local function extraPower()
    local info = ability.info
    if not info.power then return 0 end
    local have = UnitPower("player", info.power)
    if not Kit.IsNumber(have) then return 0 end
    local cost = 0
    for _, c in ipairs(C_Spell.GetSpellPowerCost(ability.id) or {}) do
        if c.type == info.power and Kit.IsNumber(c.cost) then cost = c.cost end
    end
    return math.max(0, have - cost)
end

-- The spell's hit and damage per extra point, read again only when the description or the combo points
-- changed: the same text comes back many times a second in a fight.
local readText, readPoints, readLow, readPerPoint
local function describedHit()
    local desc = C_Spell.GetSpellDescription(ability.id)
    if not Kit.IsText(desc, true) then return nil end -- also a secret one, which can't be compared
    local points = ability.info.combo and comboPoints() or 1
    if desc ~= readText or points ~= readPoints then
        readText, readPoints = desc, points
        readLow, readPerPoint = parse(desc, points)
    end
    return readLow, readPerPoint
end

-- The hit before the learned ratio (what a fight's damage is compared with), or nil.
local function rawHit()
    local low, perPoint = describedHit()
    if not low then return nil end
    return low + perPoint * extraPower()
end

local function ratio()
    local saved = type(module.db.ratios) == "table" and module.db.ratios[ability.id]
    if type(saved) == "table" and Kit.IsNumber(saved.ratio) then return saved.ratio end
    return ability.info.melee and PHYSICAL_GUESS or 1
end

-- Learning ---------------------------------------------------------------------------------------------

local function critFactor()
    local info = ability.info
    local chance
    if info.melee then
        chance = GetCritChance()
    else
        chance = GetSpellCritChance(info.school or HOLY)
    end
    chance = Kit.IsNumber(chance) and math.max(0, math.min(100, chance)) or 0
    return 1 + chance / 100 * ((info.melee and MELEE_CRIT or SPELL_CRIT) - 1)
end

local function learn(tries)
    if not ability or not next(fight) then return end
    if InCombatLockdown() then
        wipe(fight)
        return
    end
    local totals = Kit.MeterTotals()
    if not totals then
        if tries > 1 then meterRetry:Start(METER_WAIT, function() learn(tries - 1) end) else wipe(fight) end
        return
    end
    if type(module.db.ratios) ~= "table" then module.db.ratios = {} end
    for id, tally in pairs(fight) do
        local total = totals[id]
        if total and total > 0 and tally.expected > 0 then
            Kit.BlendRatio(module.db.ratios, id, total / critFactor() / tally.expected, tally.casts, RATIO_BOUNDS)
            local r = module.db.ratios[id]
            Kit.Log(module, "learned", { spell = id, fight = math.floor(total / critFactor() / tally.expected * 100 + 0.5) / 100,
                ratio = r and r.ratio, weight = r and r.weight })
        end
    end
    wipe(fight)
end

local KILL_CHECK = 0.5
local function logCast(spellID, hit)
    if not Kit.Logging() then return end
    local entry = { spell = spellID, estimate = math.floor(hit * ratio() + 0.5) }
    local guid = UnitGUID("target")
    Kit.After(module, KILL_CHECK, function()
        local dead = UnitIsDead("target")
        if UnitGUID("target") == guid and Kit.IsReadable(dead) then entry.killed = dead == true end
        Kit.Log(module, "casts", entry)
    end)
end

local function onCast(_, _, _, spellID)
    if not (ability and spellID == ability.id) then return end
    local hit = rawHit()
    if not hit or hit <= 0 then return end
    logCast(spellID, hit)
    local tally = fight[spellID] or { casts = 0, expected = 0 }
    tally.casts, tally.expected = tally.casts + 1, tally.expected + hit
    fight[spellID] = tally
end

-- The icon ---------------------------------------------------------------------------------------------

-- `frame` is what Edit Mode positions; `frame.inner` carries the scale (so scaling doesn't shift the
-- saved offsets) and clips the bar.
local function create()
    frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(SIZE, SIZE)
    frame:SetFrameStrata("MEDIUM")
    local inner = CreateFrame("Frame", nil, frame)
    inner:SetSize(SIZE, SIZE)
    inner:SetPoint("CENTER")
    inner:SetClipsChildren(true)
    frame.inner = inner
    bar = CreateFrame("StatusBar", nil, inner)
    bar:SetSize(SIZE * LONG, SIZE)
    bar:SetPoint("RIGHT", inner, "RIGHT")
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetStatusBarColor(0, 0, 0, 0)
    icon = bar:CreateTexture(nil, "ARTWORK")
    icon:SetSize(SIZE, SIZE)
    icon:SetPoint("RIGHT", bar:GetStatusBarTexture(), "RIGHT")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- the icon art without its baked-in edge, as action buttons crop it
    frame:Hide()
end

local function place()
    frame.inner:SetScale(module.db.scale / 100)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", module.db.x, module.db.y)
end

local function known(v)
    if not Kit.IsReadable(v) then return nil end
    return v
end

local function update()
    if not frame or preview then return end
    if not ability then return frame:Hide() end
    if not known(UnitExists("target")) or known(UnitCanAttack("player", "target")) ~= true
        or known(UnitIsDead("target")) then
        return frame:Hide()
    end
    local usable = C_Spell.IsSpellUsable(ability.id)
    if Kit.IsReadable(usable) and usable == false then return frame:Hide() end
    local hit = rawHit()
    if not hit or hit <= 0 then return frame:Hide() end
    icon:SetTexture(C_Spell.GetSpellTexture(ability.id))
    bar:SetMinMaxValues(0, UnitHealth("target")) -- secret: only passed on
    bar:SetValue(hit * ratio())
    frame:Show()
end

-- Health, power and usability change together and many times a second: one update for a burst.
local updateSoon = Kit.Coalesce(module, 0.05, update)

-- Edit Mode: the icon in full as the sample.
local function showPreview(active)
    if not module.enabled then return end -- turned off with Edit Mode open: this comes after OnDisable
    preview = active
    if active then
        icon:SetTexture(ability and C_Spell.GetSpellTexture(ability.id) or "Interface\\Icons\\INV_Sword_48")
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(1)
        frame:Show()
    else
        update()
    end
end

ns.Test.ExecuteIcon = { Parse = parse, Frames = function() return frame, bar end }

local function relearnAbility()
    findAbility()
    update()
end

module.OnEnable = function(self)
    if not frame then create() end
    place()
    findAbility()
    self:On("PLAYER_TARGET_CHANGED", update)
    self:OnUnit("UNIT_HEALTH", { "target" }, updateSoon)
    self:OnUnit("UNIT_POWER_FREQUENT", { "player" }, updateSoon)
    self:On("SPELL_UPDATE_USABLE", updateSoon)
    self:On("SPELLS_CHANGED", relearnAbility)
    self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", { "player" }, onCast)
    self:On("PLAYER_REGEN_ENABLED", function() learn(METER_TRIES) end)
    Kit.EditMode.Register(self, frame, L.EXECUTE_TITLE, place, showPreview)
    update()
end

module.OnDisable = function()
    preview = false
    wipe(fight)
    if frame then frame:Hide() end
end
