-- Buff Reminder, the buttons (part of the ExtrasBuffReminder module; BuffReminder.lua decides what
-- is missing): one secure icon button per row, in the action bars' frame art, on a holder that a
-- state driver hides in combat; the hidden secure button the player's key clicks; samples on the Edit Mode box while it is being moved; the module's
-- events. See BuffReminder.lua's header for what shows and why.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit
local Needs = ns.BuffReminder
local module = ns.Module("ExtrasBuffReminder")
assert(Needs and module, "BuffReminderButtons.lua loads after BuffReminder.lua (ForeverGearbox.toc)")
local spellName = Needs.SpellName

local WELL_FED = Needs.WELL_FED -- the Edit Mode sample's icon
local ICON = 45       -- an icon button's size: the action bars' (their frame art is made for it)
local GAP = 3         -- between two; the action bars' own Icon Padding goes from 2 to 10
local CELL = ICON + GAP -- the room each one takes across;
                      -- what a button is for is in its tooltip, as on the action bars
-- The Edit Mode box: three buttons' room, whatever shows, so it never changes size; the buttons
-- line up on its centre.
local BOX_W, BOX_H = 3 * CELL - GAP, ICON

local anchor          -- insecure frame registered with Edit Mode; the holder mirrors its position
local holder          -- secure parent of the rows, hidden by a state driver in combat
local rows = {}       -- the secure buttons, one per thing missing, made on first use
local samples = {}    -- the insecure previews on the anchor while Edit Mode is active
local editing = false
local timer = Kit.Timer(module)

-- The key: a hidden secure button (named in Bindings.xml) that does what the icon Needs.KeyRow picks
-- does. It has nothing to do in combat, while seated, and for a moment after it used an item: a second
-- press would use up another before the game shows the first one's buff.
local KEY_NAME = "ForeverGearboxBuffKey"
local BINDING = "CLICK " .. KEY_NAME .. ":LeftButton"
_G["BINDING_NAME_" .. BINDING] = L.BUFFREM_KEY
local KEY_WAIT = 2 -- seconds
local keyButton
local keyWaits = 0 -- GetTime() until which the key does nothing
local refresh, refreshSoon -- forward declarations, defined below

-- Drawing ---------------------------------------------------------------------------------------------

-- The action bars' own frame art (Blizzard_ActionBar ActionButtonTemplate: slot, frame, pushed and
-- mouseover atlases), drawn on our button rather than inheriting the template, whose mixin acts as
-- an action slot.

-- Builds a button's visuals (slot, icon, frame, red border, minutes). Shared by the
-- secure buttons and the insecure Edit Mode samples; runs out of combat.
local function buildFace(frame)
    local face = CreateFrame("Frame", nil, frame)
    face:SetAllPoints(frame)
    frame.face = face
    face.slot = face:CreateTexture(nil, "BACKGROUND")
    face.slot:SetAllPoints(frame)
    face.slot:SetAtlas("UI-HUD-ActionBar-IconFrame-Background")
    face.icon = face:CreateTexture(nil, "ARTWORK")
    face.icon:SetPoint("TOPLEFT", 2, -2)
    face.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    face.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    face.frame = face:CreateTexture(nil, "OVERLAY")
    face.border = face:CreateTexture(nil, "OVERLAY", nil, 1)
    face.highlight = face:CreateTexture(nil, "OVERLAY", nil, 2)
    face.highlight:SetBlendMode("ADD")
    face.highlight:Hide()
    -- The atlases are 46 x 45 for a 45 button: the same share of ours.
    for _, t in ipairs({ face.frame, face.border, face.highlight }) do
        t:SetPoint("TOPLEFT", frame, "TOPLEFT")
        t:SetSize(ICON * 46 / 45, ICON)
    end
    face.frame:SetAtlas("UI-HUD-ActionBar-IconFrame")
    face.border:SetAtlas("UI-HUD-ActionBar-IconFrame-Border")
    face.highlight:SetAtlas("UI-HUD-ActionBar-IconFrame-Mouseover")
    face.border:SetVertexColor(unpack(Kit.Colors.red))
    face.border:Hide()
    -- A buff running out: the time it has left, as a clock sweep over the icon (no numbers: the
    -- minutes are in the corner).
    face.sweep = CreateFrame("Cooldown", nil, face, "CooldownFrameTemplate")
    face.sweep:SetAllPoints(face.icon)
    face.sweep:SetHideCountdownNumbers(true)
    face.sweep:SetReverse(true)
    -- A ready check: the icon's mouseover glow pulses.
    face.glow = face:CreateTexture(nil, "OVERLAY", nil, 3)
    face.glow:SetAllPoints(face.highlight)
    face.glow:SetAtlas("UI-HUD-ActionBar-IconFrame-Mouseover")
    face.glow:SetBlendMode("ADD")
    face.glow:SetAlpha(0)
    face.pulse = face:CreateAnimationGroup()
    face.pulse:SetLooping("BOUNCE")
    local fadeIn = face.pulse:CreateAnimation("Alpha")
    fadeIn:SetTarget(face.glow)
    fadeIn:SetFromAlpha(0)
    fadeIn:SetToAlpha(1)
    fadeIn:SetDuration(0.6)
    face.left = face:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    face.left:SetPoint("BOTTOMRIGHT", -3, 3)
    face.key = face:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray") -- on the icon the key does
    face.key:SetPoint("TOPRIGHT", -4, -5)
    frame:SetSize(ICON, ICON)
end

-- Fills a button's visuals.
local function drawFace(frame, row)
    local face = frame.face
    face.icon:SetTexture(row.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    if row.left then face.left:SetText(L.BUFFREM_MINUTES:format(row.left))
    elseif (row.count or 0) > 1 then face.left:SetText(row.count)
    else face.left:SetText("") end
    face.border:SetShown(row.warn == true)
    if row.sweep then
        face.sweep:SetCooldown(row.sweep[1], row.sweep[2])
        face.sweep:Show()
    else
        face.sweep:Hide()
    end
    if row.pulse then
        face.pulse:Play()
    else
        face.pulse:Stop()
        face.glow:SetAlpha(0)
    end
end

local function onEnter(self)
    local row = self.row
    if not row then return end
    self.face.highlight:Show()
    if GameTooltip:IsForbidden() then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if row.item then
        GameTooltip:SetItemByID(row.item)
    elseif row.spell then
        GameTooltip:SetSpellByID(row.spell)
    else
        GameTooltip:AddLine(row.title or "")
        GameTooltip:AddLine(row.text or "", 1, 1, 1, true)
    end
    -- What it's for, above what it puts on: "Main Hand: 2 min left", "Aspect of the Cheetah is on".
    if row.item or row.spell then GameTooltip:AddLine(row.title or "", 1, 0.82, 0, true) end
    if row.hint then GameTooltip:AddLine(row.hint, 1, 1, 1, true) end
    if row.item or row.spell then ns.Hint(GameTooltip, row.click or L.BUFFREM_CLICK) end
    ns.Hint(GameTooltip, L.BUFFREM_DISMISS_HINT:format(module.db.dismiss))
    GameTooltip:Show()
end

local function onLeave(self)
    self.face.highlight:Hide()
    GameTooltip:Hide()
end

-- PostClick handler (runs after the secure action). Right click dismisses the row on release;
-- a left click is passed on to Needs.Used.
local function onClick(self, button, down)
    local row = self.row
    if not row then return end
    if button == "RightButton" then
        if down then return end -- registered for both down and up; act once, on release
        Needs.Dismiss(row.key)
        refresh()
    else
        Needs.Used(row)
    end
end

local setAction -- forward declaration, defined below

-- PreClick handler (runs before the secure action): what is cast on somebody is looked at once more, and
-- the click does nothing when it is no longer needed. Not in combat, where nothing can be changed.
local function onPreClick(self, button)
    local row = self.row
    if not (row and row.unit) or button == "RightButton" or InCombatLockdown() then return end
    self.row = Needs.Fresh(row)
    setAction(self, self.row)
    if not self.row or self.row.unit ~= row.unit then refreshSoon() end
end

-- Returns secure row button i, creating it on first use (out of combat only).
local function rowAt(i)
    if rows[i] then return rows[i] end
    local button = CreateFrame("Button", nil, holder, "SecureActionButtonTemplate")
    -- Register both down and up: SecureActionButton_OnClick only acts on the
    -- edge selected by the ActionButtonUseKeyDown CVar (down by default), so registering only "Up"
    -- leaves the left click without an action.
    button:RegisterForClicks("AnyUp", "AnyDown")
    -- Right click resolves "*type2" before "type"; an empty string means no secure action, leaving
    -- right click to PostClick's dismiss logic.
    button:SetAttribute("*type2", "")
    buildFace(button)
    button:SetScript("OnEnter", onEnter)
    button:SetScript("OnLeave", onLeave)
    button:SetScript("PreClick", onPreClick)
    button:SetScript("PostClick", onClick)
    rows[i] = button
    return button
end

-- Sets the secure action for a row (out of combat only): an item applied to its weapon slot via
-- "target-slot", a macro line (`macro`: Growl's autocast, a Soulstone's target), or a spell cast by name (highest known
-- rank). Nil row clears the action.
setAction = function(button, row)
    local item, spell = row and row.item, row and row.spell
    local macro = row and row.macro
    button:SetAttribute("type", (macro and "macro") or (item and "item") or (spell and "spell") or nil)
    button:SetAttribute("macrotext", macro or nil)
    button:SetAttribute("item", item and ("item:" .. item) or nil)
    button:SetAttribute("target-slot", item and row.slot or nil)
    button:SetAttribute("spell", spell and spellName(spell) or nil)
    button:SetAttribute("unit", row and row.unit or nil) -- a group member's buff: on them
end

-- After the key's secure action, on the press or the release, whichever the game acts on: what went on
-- a weapon is remembered, and the key rests a moment after an item.
local function onKey(self, _, down)
    local row = self.row
    if not row or (down and true or false) ~= C_CVar.GetCVarBool("ActionButtonUseKeyDown") then return end
    Needs.Used(row)
    if not row.item then return end
    keyWaits = GetTime() + KEY_WAIT
    refresh()
end

-- Gives the key `row` to do, or nothing. Out of combat only.
local function setKey(row)
    if not keyButton or InCombatLockdown() then return end
    keyButton.row = row
    setAction(keyButton, row)
end

-- Out of combat only.
local function createKey()
    keyButton = CreateFrame("Button", KEY_NAME, UIParent, "SecureActionButtonTemplate")
    keyButton:Hide()
    keyButton:RegisterForClicks("AnyUp", "AnyDown")
    keyButton:SetScript("PreClick", onPreClick)
    keyButton:SetScript("PostClick", onKey)
end

-- The Edit Mode box and the secure holder at the same spot and scale. The buttons line up on the
-- holder's center, so the row stays centered on the box however many show.
local function placeAnchor()
    Kit.EditMode.PlaceWithSecure(anchor, holder, module.db)
end

-- Where button i of n sits: in a row across the holder's (the box's) centre.
local function cellX(i, n) return (i - (n + 1) / 2) * CELL end
local CELL_Y = 0

-- Shows one button per entry of `list`, in order, and hides the rest. `byKey`: the one the key does.
local function show(list, byKey)
    if not holder then return end
    local key = byKey and GetBindingKey(BINDING)
    local ready = Needs.InReadyCheck()
    for i, row in ipairs(list) do
        row.pulse = ready
        local button = rowAt(i)
        button.row = row
        setAction(button, row)
        drawFace(button, row)
        button.face.key:SetText(key and row == byKey and GetBindingText(key, 1) or "")
        button:ClearAllPoints()
        button:SetPoint("CENTER", holder, "CENTER", cellX(i, #list), CELL_Y)
        button:Show()
    end
    for i = #list + 1, #rows do
        rows[i].row = nil
        setAction(rows[i], nil)
        rows[i]:Hide()
    end
end

-- Re-evaluates and redraws out of combat; schedules a re-check while a weapon buff runs down.
refresh = function()
    timer:Cancel()
    if not module.enabled or not holder then return end
    if InCombatLockdown() then return end -- PLAYER_REGEN_ENABLED triggers a refresh afterwards
    local list, nextLook, seated = Needs.Wanted()
    if editing then list = {} end
    local wait = keyWaits - GetTime()
    if wait > 0 then nextLook = math.min(nextLook, wait + 0.1) end
    local byKey = not seated and wait <= 0 and Needs.KeyRow(list) or nil
    setKey(byKey)
    show(list, byKey)
    if nextLook < math.huge then timer:Start(math.max(1, nextLook), refresh) end
end

refreshSoon = Kit.Coalesce(module, 0.2, function() refresh() end)

-- Edit Mode -----------------------------------------------------------------------------------------

-- Edit Mode toggle: three samples filling the box (an oil on the main hand, food, an aspect), and
-- the real buttons hidden while editing.
local function onEditMode(active)
    editing = active and true or false
    local shown = {
        { label = L.BUFFREM_MAINHAND, icon = C_Item.GetItemIconByID(20749) },
        { label = L.BUFFREM_FOOD_SHORT, icon = C_Spell.GetSpellTexture(WELL_FED) },
        { label = L.BUFFREM_ASPECT, icon = C_Spell.GetSpellTexture(13165) },
    }
    for i, row in ipairs(shown) do
        local sample = samples[i]
        if editing then
            if not sample then
                sample = CreateFrame("Frame", nil, anchor)
                buildFace(sample)
                samples[i] = sample
            end
            drawFace(sample, row)
            sample:ClearAllPoints()
            sample:SetPoint("CENTER", anchor, "CENTER", cellX(i, #shown), CELL_Y)
            sample:Show()
        elseif sample then
            sample:Hide()
        end
    end
    if editing then placeAnchor() end
    refresh()
end

-- Lifecycle -------------------------------------------------------------------------------------------

local function createAnchor()
    anchor = CreateFrame("Frame", nil, UIParent)
    anchor:SetSize(BOX_W, BOX_H) -- three buttons' room
end

-- Creates the secure holder (out of combat only). The state driver hides it in combat.
local function createHolder()
    holder = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
    holder:SetSize(1, 1)
    holder:SetFrameStrata("MEDIUM")
    RegisterStateDriver(holder, "visibility", "[combat] hide; show")
end

-- Maps localized spell names to the setting that remembers them (lastAura/lastAspect/lastImbue),
-- so onCast can record which aura, aspect or imbue was cast last.

module.OnEnable = function(self)
    Needs.Start()
    -- The insecure anchor is created immediately for Edit Mode; the secure holder waits until out
    -- of combat (for example after a /reload in combat).
    if not anchor then createAnchor() end
    placeAnchor()
    Kit.AfterCombat(function()
        if not module.enabled then return end
        if not holder then createHolder() end
        if not keyButton then createKey() end
        placeAnchor()
        holder:Show()
        refresh()
    end)
    Kit.EditMode.Register(self, anchor, L.BUFFREM_TITLE, placeAnchor, onEditMode)
    self:OnUnit("UNIT_AURA", { "player" }, refreshSoon)
    self:OnUnit("UNIT_INVENTORY_CHANGED", { "player" }, refreshSoon) -- fires when a weapon enchant is applied or expires
    self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", { "player" }, Needs.OnCast)
    self:On("PLAYER_REGEN_DISABLED", function()
        setKey(nil) -- the last moment it can be changed: in combat it would cast what was missing before
        Needs.OnCombat()
    end)
    self:On("UPDATE_BINDINGS", refreshSoon)
    -- A ready check shows everything missing, pulsing, for as long as it runs.
    self:On("READY_CHECK", function(_, _, seconds)
        Needs.ReadyCheck(seconds)
        refresh()
    end)
    self:On("READY_CHECK_FINISHED", function()
        Needs.ReadyCheckEnded()
        refreshSoon()
    end)
    if Needs.HasPet() then
        self:OnUnit("UNIT_PET", { "player" }, function()
            Needs.OnPet()
            refreshSoon()
        end)
        local function onPet()
            if Needs.OnPet() then refreshSoon() end
        end
        self:OnUnit("UNIT_HEALTH", { "pet" }, onPet)
        self:OnUnit("UNIT_FLAGS", { "pet" }, onPet)
        self:On("PET_BAR_UPDATE", refreshSoon) -- also when a pet spell's autocast is switched
        self:On("UI_ERROR_MESSAGE", function(...)
            if Needs.OnPetError(...) then refreshSoon() end
        end)
    end
    if Needs.HelpsGroup() then
        -- Group members' auras: buffs they lack, debuffs to remove.
        self:On("UNIT_AURA", function(_, unit)
            if Kit.IsText(unit) and (unit:find("^party") or unit:find("^raid")) and IsInGroup() then refreshSoon() end
        end)
        self:On("UNIT_FACTION", function() if IsInGroup() then refreshSoon() end end) -- PvP flags too
        self:On("INCOMING_RESURRECT_CHANGED", refreshSoon)
    end
    self:On("BAG_UPDATE_DELAYED", Needs.ForgetFood)
    self:On("PLAYER_LEVEL_UP", Needs.ForgetFood)
    self:On("SPELLS_CHANGED", Needs.ForgetSpells)
    -- A taxi takes control from the player and gives it back on landing.
    self:OnUnit("UNIT_ENTERED_VEHICLE", { "player" }, refreshSoon)
    self:OnUnit("UNIT_EXITED_VEHICLE", { "player" }, refreshSoon)
    for _, event in ipairs({ "PLAYER_DEAD", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",
        "PLAYER_REGEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED",
        "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE", "SPELLS_CHANGED",
        "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_TARGET_CHANGED",
        "PLAYER_UPDATE_RESTING", "UPDATE_SHAPESHIFT_FORM", "UPDATE_STEALTH", "PLAYER_ROLES_ASSIGNED" }) do
        self:On(event, refreshSoon)
    end
end

-- Clears secure actions and hides rows once out of combat (secure attributes cannot change in it).
module.OnDisable = function()
    timer:Cancel()
    Kit.AfterCombat(function()
        if module.enabled then return end
        setKey(nil)
        for _, row in ipairs(rows) do
            row.row = nil
            setAction(row, nil)
            row:Hide()
        end
        for _, sample in ipairs(samples) do sample:Hide() end
    end)
end

module.OnOptionChanged = function()
    if module.enabled then refreshSoon() end
end
