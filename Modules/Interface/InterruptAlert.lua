-- Interrupt Alert: big red "interrupt failed" text when the player's interrupt (or the pet's Spell
-- Lock) goes off against a casting target but no cast is interrupted, e.g. the target was immune or
-- the cast finished first.
--
-- How it decides: UNIT_SPELLCAST_SUCCEEDED for an interrupt starts a short WINDOW. If a matching
-- UNIT_SPELLCAST_INTERRUPTED or UNIT_SPELLCAST_CHANNEL_STOP arrives inside it, the interrupt
-- worked; if the window runs out, the alert shows for SHOW_FOR seconds and fades.
--
-- A sound of the player's choice plays with the alert (`playSound`, then `sound`; picking one plays it). No resisted-dispel alert: the only
-- source for it is the combat log, which this addon doesn't use.
--
-- Settings: playSound, sound; x, y, scale (position and size, set through Edit Mode via Kit.EditMode).
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasInterruptAlert", L.INTERRUPT_DESC, {
    enabled = true,
    playSound = false,
    sound = "warning",
    x = 0,
    y = 60, -- under the raid-warning band (RaidWarningFrame: TOP -182, 100 high)
    scale = 100,
})
if not module then
    return
end

module.title = L.INTERRUPT_TITLE
module.category = "interface"

-- Sound choices: key -> SOUNDKIT name. Looked up when played, so a name missing on this client
-- simply plays nothing.
local SOUNDS = { warning = "RAID_WARNING", alarm = "ALARM_CLOCK_WARNING_3", error = "IG_PLAYER_INVITE_DECLINE" }
module.options = {
    { key = "playSound", editMode = true, name = L.INTERRUPT_SOUND, description = L.INTERRUPT_SOUND_DESC },
    { key = "sound", editMode = true, requires = "playSound", name = L.WHICH_SOUND, description = L.INTERRUPT_WHICH_SOUND_DESC,
      choices = { { "warning", L.INTERRUPT_SOUND_WARNING }, { "alarm", L.INTERRUPT_SOUND_ALARM },
          { "error", L.INTERRUPT_SOUND_ERROR } } },
}

-- Interrupt spells by rank-1 ID: Kick, Pummel, Shield Bash, Counterspell, Earth Shock, Spell Lock,
-- Silence. Matched by localized name (see isInterrupt) so every rank and client language counts.
local INTERRUPTS = { 1766, 6552, 72, 2139, 8042, 19244, 15487 }
local WINDOW = 0.1 -- seconds after our cast within which the interrupt event arrives if it worked
local SHOW_FOR = 2 -- seconds the alert stays fully visible before its 0.5 s fade

local names -- set of interrupt spell names, built on first use
local frame, fade
local confirm = Kit.Timer(module) -- the WINDOW timer; shows the alert when it runs out
local hideTimer = Kit.Timer(module)
local pending = false -- an interrupt went out and no interrupt event has confirmed it yet
local pendingTarget -- GUID of the unit we aimed at, or nil when unknown or secret

-- Whether spellID is one of INTERRUPTS, compared by name.
local function isInterrupt(spellID)
    if not Kit.IsNumber(spellID) then return false end
    if not names then
        names = {}
        for _, id in ipairs(INTERRUPTS) do
            local name = C_Spell.GetSpellName(id)
            if name then names[name] = true end
        end
    end
    local name = C_Spell.GetSpellName(spellID)
    return name ~= nil and names[name] == true
end

-- The alert frame. `frame` is what Edit Mode positions; `frame.inner` carries the scale, so
-- scaling doesn't shift the saved anchor offsets. The fade leaves the frame up in Edit Mode, where
-- it serves as the preview.
local function createAlert()
    frame = CreateFrame("Frame", nil, UIParent)
    frame:SetSize(400, 50)
    frame:SetFrameStrata("HIGH")
    frame.inner = CreateFrame("Frame", nil, frame)
    frame.inner:SetSize(400, 50)
    frame.inner:SetPoint("CENTER")
    -- The game's own font objects: GameFontNormalHugeOutline (Blizzard_Fonts_Shared/Mainline/
    -- FontStyles.xml: 20 pt outlined Friz Quadrata), else GameFontNormalHuge.
    frame.text = frame.inner:CreateFontString(nil, "OVERLAY", GameFontNormalHugeOutline and "GameFontNormalHugeOutline" or "GameFontNormalHuge")
    frame.text:SetPoint("CENTER")
    frame.text:SetTextColor(unpack(Kit.Colors.red))
    frame.text:SetText(L.INTERRUPT_FAILED)
    fade = frame:CreateAnimationGroup()
    local alpha = fade:CreateAnimation("Alpha")
    alpha:SetFromAlpha(1)
    alpha:SetToAlpha(0)
    alpha:SetDuration(0.5)
    fade:SetScript("OnFinished", function()
        if not Kit.EditMode.IsActive() then frame:Hide() end
    end)
    frame:Hide()
end

local function placeAlert()
    frame.inner:SetScale(module.db.scale / 100)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", module.db.x, module.db.y)
end

-- The sound-effects channel, as RaidWarning.lua plays it.
local function playSound()
    local kit = SOUNDKIT and SOUNDKIT[SOUNDS[module.db.sound] or ""]
    if kit then PlaySound(kit) end
end

local function show(text)
    fade:Stop()
    frame.text:SetText(text or L.INTERRUPT_FAILED)
    frame:SetAlpha(1)
    frame:Show()
    if module.db.playSound then playSound() end
    hideTimer:Start(SHOW_FOR, function() fade:Play() end)
end

-- Edit Mode callback: show the alert as a static preview while Edit Mode is open.
local function showPreview(active)
    fade:Stop()
    frame.text:SetText(L.INTERRUPT_FAILED)
    frame:SetAlpha(1)
    frame:SetShown(active)
end

-- Whether a stopped cast was our interrupt landing. `by` is the event's interruptedBy GUID.
-- When it is secret (restricted encounters) we can't tell, so assume it was ours. A nil `by`
-- counts only for UNIT_SPELLCAST_INTERRUPTED: a CHANNEL_STOP without one is a channel that simply
-- ended.
local function isOwnInterrupt(event, by)
    if not Kit.IsReadable(by) then return true end
    if by == nil then return event == "UNIT_SPELLCAST_INTERRUPTED" end
    return by == UnitGUID("player") or by == UnitGUID("pet")
end

-- Whether the unit whose cast stopped is the one we interrupted. When the target was unknown at
-- cast time (e.g. a focus macro) or the GUID is secret, any unit is accepted.
local function isPendingTarget(unit)
    if not pendingTarget then return true end
    local guid = UnitGUID(unit)
    if not Kit.IsReadable(guid) then return true end
    return guid == pendingTarget
end

-- Whether a unit is casting or channelling. Answers true when the cast info is secret, since it
-- may be.
local function casting(unit)
    local cast, channel = UnitCastingInfo(unit), UnitChannelInfo(unit)
    if not (Kit.IsReadable(cast) and Kit.IsReadable(channel)) then return true end
    return cast ~= nil or channel ~= nil
end

local function onCastSucceeded(_, unit, _, spellID)
    if not isInterrupt(spellID) then return end
    -- Earth Shock, Kick and the like are also used just for damage, so only a cast at a target that
    -- is casting can count as a failed interrupt. The pet's Spell Lock goes at the pet's target.
    local targetUnit = unit == "pet" and "pettarget" or "target"
    if not casting(targetUnit) then return end
    local target = UnitGUID(targetUnit)
    pendingTarget = Kit.IsReadable(target) and target or nil
    pending = true
    confirm:Start(WINDOW, function()
        if pending then
            pending = false
            show()
        end
    end)
end

-- UNIT_SPELLCAST_INTERRUPTED / UNIT_SPELLCAST_CHANNEL_STOP for any unit: (unit, castGUID, spellID,
-- interruptedBy). A match cancels the pending alert.
local function onCastStopped(event, unit, _, _, by)
    if pending and isPendingTarget(unit) and isOwnInterrupt(event, by) then
        pending = false
        confirm:Cancel()
    end
end

module.OnEnable = function(self)
    -- The sound was one dropdown with None (the default, so often not saved) until 2026-12-19; now
    -- a checkbox and the sound. Once: a saved sound turns the checkbox on; None or nothing saved
    -- leaves it off. Read from the saved table itself, since db.sound now answers the new default.
    ns.ImportOnce("InterruptAlertSound", function()
        local saved = ns.DB().modules[self.name]
        local old = type(saved) == "table" and saved.sound or nil
        if SOUNDS[old] then
            self.db.playSound = true
        elseif old ~= nil then
            self.db.playSound, self.db.sound = false, "warning"
        end
    end)
    if not frame then createAlert() end
    placeAlert()
    self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", { "player", "pet" }, onCastSucceeded)
    self:On("UNIT_SPELLCAST_INTERRUPTED", onCastStopped)
    self:On("UNIT_SPELLCAST_CHANNEL_STOP", onCastStopped)
    Kit.EditMode.Register(self, frame, L.INTERRUPT_TITLE, placeAlert, showPreview)
end

module.OnDisable = function()
    pending = false
    if frame then
        fade:Stop()
        frame:Hide()
    end
end

module.OnOptionChanged = function(_, key)
    if key == "sound" then playSound() end -- picking a sound plays it, so you can hear it
end
