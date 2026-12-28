-- Soulstone Timer (module GearboxSoulstone, Warlock): an icon while your Soulstone is on someone, with
-- the time it has left and whose it is. Placed in Edit Mode; also seen in combat. Making a stone and
-- putting it on someone is Buff Reminder's job.
--
-- The time comes from your own cast (30 minutes, Forever's client tables, build 1.60.1): auras are
-- hidden from addons in combat. Out of combat the holder's auras are read: the exact end, and whether
-- the stone is gone (used, lost, clicked off). A holder out of sight keeps the time from the cast.
-- Whose it is: UNIT_SPELLCAST_SENT names the target, SUCCEEDED makes it count.
--
-- Settings: x, y, scale (Edit Mode); `holder` and `ends` (GetServerTime, so it outlives a /reload) per
-- character.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("GearboxSoulstone", L.SOULSTONE_DESC, {
    enabled = true, -- class specific: IsAvailable keeps it idle for other classes
    x = -200,
    y = -180, -- left of Buff Reminder's row
    scale = 100,
    holder = "",
    ends = 0,
})

module.title = L.SOULSTONE_TITLE
module.category = "character"
module.perCharacter = { holder = true, ends = true }

function module:IsAvailable()
    return select(2, UnitClass("player")) == "WARLOCK"
end

-- Soulstone Resurrection, one per rank of stone; all share a name.
local SPELLS = { [20707] = true, [20762] = true, [20763] = true, [20764] = true, [20765] = true }
local ANY = 20707
local LASTS = 30 * 60
local SETTLE = 2 -- seconds after the cast before a missing aura counts as gone
local SIZE = 36

local frame, icon, sweep, label
local preview = false
local sentTo         -- the target of the cast under way
local castAt = 0     -- GetTime() of the last cast
local ending = Kit.Timer(module)

local function secondsLeft() return module.db.ends - GetServerTime() end

local function create()
    frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(SIZE, SIZE)
    frame:SetFrameStrata("MEDIUM")
    icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(frame)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    sweep = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
    sweep:SetAllPoints(frame)
    sweep:SetReverse(true)
    label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOP", frame, "BOTTOM", 0, -2)
    frame:Hide()
end

local function place()
    Kit.EditMode.Place(frame, module.db.x, module.db.y)
end

local function draw(who, left)
    icon:SetTexture(C_Spell.GetSpellTexture(ANY))
    label:SetText(who)
    sweep:SetCooldown(GetTime() - (LASTS - left), LASTS)
    frame:Show()
end

local function show()
    ending:Cancel()
    if not frame or preview then return end
    local left = secondsLeft()
    if left <= 0 then return frame:Hide() end
    draw(module.db.holder, math.min(left, LASTS))
    ending:Start(left, show)
end

local function set(who, ends)
    module.db.holder, module.db.ends = who, ends
    show()
end

-- The holder's unit in your group (you included), or nil.
local function holderUnit()
    local who = module.db.holder
    if who == "" then return nil end
    local function isHolder(unit)
        local name = UnitName(unit)
        return Kit.FullName(unit) == who or (Kit.IsText(name) and name == who)
    end
    if isHolder("player") then return "player" end
    local raid = IsInRaid()
    if not raid and not IsInGroup() then return nil end
    for i = 1, raid and 40 or 4 do
        local unit = (raid and "raid" or "party") .. i
        if isHolder(unit) then return unit end
    end
end

-- Out of combat: what the holder's auras say. Nothing changes where they can't be read.
local function look()
    if not frame or secondsLeft() <= 0 then return end
    local unit = holderUnit()
    local visible = unit and UnitIsVisible(unit)
    if not unit or not Kit.IsReadable(visible) or not visible then return end
    local have, complete = ns.BuffReminder.Buffs(unit)
    local name = ns.BuffReminder.SpellName(ANY)
    local on = name and have[name]
    if on and on.mine then
        local ends = module.db.ends
        if on.expires and on.expires > 0 then ends = math.floor(GetServerTime() + on.expires - GetTime() + 0.5) end
        set(Kit.FullName(unit) or module.db.holder, ends)
    elseif complete and name and GetTime() - castAt > SETTLE then
        set("", 0)
    end
end

local lookSoon = Kit.Coalesce(module, 0.5, look)

local function onSent(_, _, target, _, spellID)
    if not Kit.IsNumber(spellID) or not SPELLS[spellID] then return end
    sentTo = Kit.IsText(target, true) and target or nil
end

local function onCast(_, _, _, spellID)
    if not Kit.IsNumber(spellID) or not SPELLS[spellID] then return end
    castAt = GetTime()
    set(sentTo or "", GetServerTime() + LASTS)
    sentTo = nil
    Kit.After(module, SETTLE + 1, look)
end

-- Edit Mode: a full icon with your own name as the sample.
local function showPreview(active)
    preview = active and true or false
    if preview then draw(Kit.FullName("player") or "", LASTS) else show() end
end

ns.Test.SoulstoneTimer = { Parts = function() return frame, label, sweep end, Look = look }

module.OnEnable = function(self)
    if not frame then create() end
    place()
    self:OnUnit("UNIT_SPELLCAST_SENT", { "player" }, onSent)
    self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", { "player" }, onCast)
    self:On("UNIT_AURA", function(_, unit)
        if module.db.ends > 0 and Kit.IsText(unit) and (unit == "player" or unit:find("^party%d") or unit:find("^raid%d")) then
            lookSoon()
        end
    end)
    self:On("PLAYER_REGEN_ENABLED", lookSoon)
    self:On("PLAYER_ENTERING_WORLD", lookSoon)
    Kit.EditMode.Register(self, frame, L.SOULSTONE_TITLE, place, showPreview)
    show()
end

module.OnDisable = function()
    preview = false
    if frame then frame:Hide() end
end
