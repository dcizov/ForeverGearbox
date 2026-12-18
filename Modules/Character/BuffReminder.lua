-- Buff Reminder: shows a clickable reminder for self-buffs. It covers:
--   * temporary weapon buffs per hand (oils, sharpening stones/weightstones, rogue poisons,
--     shaman imbues), when missing or below the "soon" threshold;
--   * Well Fed;
--   * a Paladin aura, Righteous Fury (opt-in, for tanks) and a Hunter aspect;
--   * Hunter aspect mistakes (one switch, `aspects`): Cheetah/Pack with a hostile target before a
--     pull, Pack inside a dungeon, and a red error-text alert when combat starts with Cheetah or
--     Pack active (both daze on hit; Pack dazes the group). Their four separate switches and the
--     Cheetah-for-travel suggestion went on 2026-12-17.
--
-- One button: tooltip-style box, icon, gold title,
-- grey action text. It shows the most pressing thing missing (weapons, then food, then the class
-- buff, then an aspect mistake); its tooltip lists the rest, and the next one shows once that is
-- fixed or right-clicked away. (Up to 2026-12-17 every missing buff had a row of its own.)
-- Left click applies the fix through SecureActionButtonTemplate: items use type="item" plus the
-- "target-slot" attribute so the item is applied to that weapon slot; spells are cast by name so
-- the client picks the highest known rank. Right click dismisses the row for `dismiss` minutes.
--
-- Combat lockdown: the rows are secure buttons parented to a SecureHandlerStateTemplate holder that
-- a state driver hides in combat. Attributes can only change out of combat, and auras are not
-- readable by addons in combat on this client anyway, so all evaluation happens out of combat.
-- The aspect used for the combat-start warning is therefore the last one read before the fight.
--
-- Settings (module.db): enabled, weapons/food/class (where to show: "never", "instance", "group",
-- "always"), soon, fury, aspects, dismiss, x/y/scale
-- (Edit Mode position), and lastMain/lastOff/lastAura/lastAspect/lastImbue (last choice, offered
-- first next time).
-- Events: UNIT_AURA, UNIT_INVENTORY_CHANGED, UNIT_SPELLCAST_SUCCEEDED (player), combat start/end,
-- equipment/bag/zone/group/spell/mount/target/resting changes.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasBuffReminder", L.BUFFREM_DESC, {
    enabled = true,
    weapons = "always", -- where each reminder kind is shown: "never", "instance", "group" or "always"
    soon = 3,           -- minutes remaining at which a weapon buff is reported as running out
    food = "instance",
    class = "always",
    fury = false,       -- remind about Righteous Fury (tanking Paladins only)
    aspects = true,     -- Hunter: Cheetah/Pack before a pull, Pack in a dungeon, alert as a fight starts
    dismiss = 10,       -- minutes a right-click dismissal lasts
    x = 0,
    y = -180,
    scale = 100,
    -- Last choice applied, preferred next time: item IDs per weapon slot, and the rank-1 spell ID
    -- of the Paladin aura, Hunter aspect and Shaman imbue.
    lastMain = 0,
    lastOff = 0,
    lastAura = 0,
    lastAspect = 0,
    lastImbue = 0,
})
if not module then
    return
end

module.title = ns.Title(L.BUFFREM_TITLE)
module.category = "character"

local function isHunter()
    return select(2, UnitClass("player")) == "HUNTER"
end

local WHERE = { { "always", L.BUFFREM_WHERE_ALWAYS }, { "group", L.BUFFREM_WHERE_GROUP },
    { "instance", L.BUFFREM_WHERE_INSTANCE }, { "never", L.BUFFREM_WHERE_NEVER } }

module.options = {
    { key = "weapons", name = L.BUFFREM_WEAPONS, description = L.BUFFREM_WEAPONS_DESC, choices = WHERE },
    { key = "soon", name = L.BUFFREM_SOON, description = L.BUFFREM_SOON_DESC, min = 0, max = 10, step = 1,
      zero = L.BUFFREM_SOON_ZERO },
    { key = "food", name = L.BUFFREM_FOOD, description = L.BUFFREM_FOOD_DESC, choices = WHERE },
    { key = "class", name = L.BUFFREM_CLASS, description = L.BUFFREM_CLASS_DESC, choices = WHERE },
    { key = "fury", name = L.BUFFREM_FURY, description = L.BUFFREM_FURY_DESC },
    { key = "aspects", name = L.BUFFREM_ASPECTS, description = L.BUFFREM_ASPECTS_DESC, shown = isHunter },
    { key = "dismiss", name = L.BUFFREM_DISMISS, description = L.BUFFREM_DISMISS_DESC, min = 1, max = 60, step = 1 },
}

function module:IsAvailable()
    return C_UnitAuras ~= nil and C_UnitAuras.GetAuraDataByIndex ~= nil and GetWeaponEnchantInfo ~= nil
end

-- Static data -------------------------------------------------------------------------------------

local MAINHAND, OFFHAND = 16, 17
local WEAPON = 2 -- Enum.ItemClass.Weapon
-- Weapon subclasses (Enum.ItemWeaponSubclass): bladed weapons take sharpening stones, blunt ones
-- weightstones. Ranged weapons take no temporary enchant at all (no stone, oil or poison).
local SHARP = { [0] = true, [1] = true, [6] = true, [7] = true, [8] = true, [15] = true }
local BLUNT = { [4] = true, [5] = true, [10] = true }
local RANGED = { [2] = true, [3] = true, [16] = true, [18] = true, [19] = true, [20] = true }

-- Temporary weapon enchant items by item ID (Classic IDs), mapped to the melee weapon kind they
-- accept: "sharp", "blunt" or "any".
local ITEMS = {
    -- Sharpening stones
    [2862] = "sharp", [2863] = "sharp", [2871] = "sharp", [7964] = "sharp", [12404] = "sharp",
    [18262] = "sharp", [23122] = "sharp",
    -- Weightstones
    [3239] = "blunt", [3240] = "blunt", [3241] = "blunt", [7965] = "blunt", [12643] = "blunt",
    -- Oils: wizard, mana, shadow, frost, blessed
    [20744] = "any", [20746] = "any", [20750] = "any", [20749] = "any", [20745] = "any",
    [20747] = "any", [20748] = "any", [3824] = "any", [3829] = "any", [23123] = "any",
    -- Rogue poisons: instant, deadly, crippling, mind-numbing, wound
    [6947] = "any", [6949] = "any", [6950] = "any", [8926] = "any", [8927] = "any", [8928] = "any",
    [2892] = "any", [2893] = "any", [8984] = "any", [8985] = "any", [20844] = "any",
    [3775] = "any", [3776] = "any", [5237] = "any", [6951] = "any", [9186] = "any",
    [10918] = "any", [10920] = "any", [10921] = "any", [10922] = "any",
}

-- Shaman weapon imbues (rank-1 IDs) in preference order, used when no lastImbue is remembered.
local IMBUES = { 8232, 8024, 8033, 8017 } -- Windfury, Flametongue, Frostbrand, Rockbiter

-- Class buffs, in groups: any member of a group satisfies it, so each
-- group yields at most one row. Spells are listed by rank-1 ID; matching is done by localized name
-- so every rank counts. `last` is the setting key remembering the last cast; `mine` requires the
-- aura to be cast by the player (another Paladin's aura does not replace your own); `option` is a
-- boolean setting that must be on for the group to be checked.
local CLASS = {
    PALADIN = {
        { key = "aura", label = L.BUFFREM_AURA, last = "lastAura", mine = true,
          spells = { 465, 7294, 19746, 19876, 19888, 19891, 20218 } },
        { key = "fury", label = nil, option = "fury", spells = { 25780 } },
    },
    HUNTER = {
        { key = "aspect", label = L.BUFFREM_ASPECT, last = "lastAspect",
          spells = { 13165, 13163, 5118, 13159, 20043, 13161 } },
    },
}

-- Hunter aspects by rank-1 ID. Cheetah and Pack daze when hit; Hawk and Monkey are the combat
-- aspects suggested instead. ASPECTS also includes Beast and Wild for detecting "any aspect".
local CHEETAH, PACK, HAWK, MONKEY = 5118, 13159, 13165, 13163
local ASPECTS = { CHEETAH, PACK, HAWK, MONKEY, 13161, 20043 } -- 13161 Beast, 20043 Wild

-- Spell IDs used only to get localized aura names: "Well Fed", and "Food" (eating in progress
-- suppresses the Well Fed reminder).
local WELL_FED, EATING = 19705, 433

local SOON_EVERY = 15 -- minimum seconds between re-checks while a weapon buff counts down
local ICON = 28       -- layout constants
local PAD = 7
local GAP = 8
local MIN_WIDTH = 150  -- minimum width, also keeps the Edit Mode selection usable

local playerClass
local dismissed = {}  -- row key -> GetTime() when the row may show again
local anchor          -- insecure frame registered with Edit Mode; the holder mirrors its position
local holder          -- secure parent of the rows, hidden by a state driver in combat
local rows = {}       -- the secure button (rows[1]), made on first use
local samples = {}    -- the insecure preview on the anchor while Edit Mode is active (samples[1])
local editing = false
local timer = Kit.Timer(module)
local refresh -- forward declaration, defined in the drawing section
local aspectOn       -- player's own aspect (rank-1 ID) as last read out of combat, or nil

local function spellName(id)
    local name = C_Spell.GetSpellName(id)
    return Kit.IsText(name) and name or nil
end

-- Evaluates a "where" setting against the current context. "instance" means a party or raid
-- instance; "group" means such an instance or being in any group.
local function where(setting)
    if setting == "always" then return true end
    if setting == "never" then return false end
    local inside, kind = IsInInstance()
    local instance = inside and (kind == "party" or kind == "raid") or false
    if setting == "instance" then return instance end
    return instance or IsInGroup() -- "group"
end

-- Player's helpful auras keyed by localized name: name -> { mine = cast by the player }. A secret
-- (unreadable) or missing sourceUnit counts as the player's own. Auras with unreadable names are
-- skipped, so the table is empty when auras cannot be read.
local function buffs()
    local found = {}
    for i = 1, 255 do
        local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not aura then break end
        if Kit.IsText(aura.name) then
            local source = aura.sourceUnit
            local mine = not Kit.IsReadable(source) or source == nil or source == "player"
            local entry = found[aura.name] or {}
            entry.mine = entry.mine or mine
            found[aura.name] = entry
        end
    end
    return found
end

-- Weapons -------------------------------------------------------------------------------------------

-- Kind of melee weapon in the slot: "sharp", "blunt" or "other". Nil for an empty slot, a
-- non-weapon (shield, held-in-off-hand) or a ranged weapon.
local function weaponKind(slot)
    local id = GetInventoryItemID("player", slot)
    if not id then return nil end
    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(id)
    if classID ~= WEAPON or RANGED[subclassID] then return nil end
    return SHARP[subclassID] and "sharp" or BLUNT[subclassID] and "blunt" or "other"
end

local function itemLevel(id)
    local level = select(4, C_Item.GetItemInfo(id))
    return Kit.IsNumber(level) and level or 0
end

-- Item to apply to the weapon in `slot`: the item last applied to that slot if still carried,
-- otherwise the highest item level usable item that fits (ties broken by higher item ID). Nil if
-- none is carried. Item level may be 0 until item info is cached; that only affects the order.
local function itemFor(slot, kind)
    local last = module.db[slot == MAINHAND and "lastMain" or "lastOff"]
    local best, bestLevel
    for id, fits in pairs(ITEMS) do
        if (fits == "any" or fits == kind) and (C_Item.GetItemCount(id) or 0) > 0
            and C_Item.IsUsableItem(id) ~= false then
            if id == last then return id end
            local level = itemLevel(id)
            if not best or level > bestLevel or (level == bestLevel and id > best) then
                best, bestLevel = id, level
            end
        end
    end
    return best
end

-- First known spell: `last` if the player still knows it, otherwise the first known in `list`.
local function firstKnown(list, last)
    if last and last > 0 and IsPlayerSpell(last) then return last end
    for _, id in ipairs(list) do
        if IsPlayerSpell(id) then return id end
    end
end

-- Weapon buff state for the slot: true when missing, seconds left when within the "soon"
-- threshold, otherwise false plus the seconds left (used to schedule the next check).
-- GetWeaponEnchantInfo returns main hand values first and off hand values from position 5; the
-- expiration is in milliseconds. Secret values are treated as "fine" to avoid false reminders.
local function weaponNeed(slot)
    local has, expires
    if slot == MAINHAND then
        has, expires = GetWeaponEnchantInfo()
    else
        has, expires = select(5, GetWeaponEnchantInfo())
    end
    if not Kit.IsReadable(has) or not Kit.IsReadable(expires) then return false end
    if not has then return true end
    local left = Kit.IsNumber(expires) and expires / 1000 or math.huge
    if left <= module.db.soon * 60 then return left end
    return false, left
end

-- Appends weapon rows to `list` and returns seconds until the earliest weapon buff crosses the
-- "soon" threshold (math.huge if none), since no event fires when a buff merely runs low.
-- Shamans get an imbue for the main hand; everyone else gets a carried item.
local function weaponRows(list)
    local nextLook = math.huge
    for _, slot in ipairs({ MAINHAND, OFFHAND }) do
        local kind = weaponKind(slot)
        if kind then
            local need, left = weaponNeed(slot)
            if left then nextLook = math.min(nextLook, left - module.db.soon * 60) end
            if need then
                local row = { key = "weapon" .. slot, slot = slot,
                    title = slot == MAINHAND and L.BUFFREM_MAINHAND or L.BUFFREM_OFFHAND }
                if need ~= true then
                    row.title = L.BUFFREM_LEFT:format(row.title, math.max(1, math.ceil(need / 60)))
                end
                local imbue = playerClass == "SHAMAN" and slot == MAINHAND
                    and firstKnown(IMBUES, module.db.lastImbue)
                local item = not imbue and itemFor(slot, kind)
                if imbue then
                    row.spell, row.icon, row.text = imbue, C_Spell.GetSpellTexture(imbue), spellName(imbue)
                elseif item then
                    row.item, row.icon = item, C_Item.GetItemIconByID(item)
                    row.text = C_Item.GetItemNameByID(item) or L.BUFFREM_ITEM
                end
                -- Show only actionable rows: no item or imbue available means no reminder.
                if row.spell or row.item then list[#list + 1] = row end
            end
        end
    end
    return nextLook
end

-- Well Fed and class buffs --------------------------------------------------------------------------

local function foodRow(list, have)
    local fed, eating = spellName(WELL_FED), spellName(EATING)
    if not fed or have[fed] or (eating and have[eating]) then return end
    list[#list + 1] = { key = "food", title = fed, text = L.BUFFREM_EAT,
        icon = C_Spell.GetSpellTexture(WELL_FED) }
end

-- One row per CLASS group with no member active; offers the remembered or first known spell.
local function classRows(list, have)
    for _, group in ipairs(CLASS[playerClass] or {}) do
        if group.option == nil or module.db[group.option] then
            local present = false
            for _, id in ipairs(group.spells) do
                local found = spellName(id) and have[spellName(id)]
                if found and (found.mine or not group.mine) then present = true end
            end
            local cast = not present and firstKnown(group.spells, group.last and module.db[group.last])
            if cast then
                list[#list + 1] = { key = group.key, spell = cast, icon = C_Spell.GetSpellTexture(cast),
                    title = group.label or spellName(cast), text = spellName(cast) }
            end
        end
    end
end

-- Aspect mistakes (Hunter) ---------------------------------------------------------------------------

-- Player's own active aspect as its rank-1 ID, or nil. Another hunter's Pack on you is ignored.
local function currentAspect(have)
    for _, id in ipairs(ASPECTS) do
        local entry = spellName(id) and have[spellName(id)]
        if entry and entry.mine then return id end
    end
end

-- Calls a unit API safely and returns true only for a readable boolean true; errors and secret
-- values count as false.
local function yes(fn, ...)
    local ok, value = pcall(fn, ...)
    return ok and Kit.IsReadable(value) and value == true
end

local function hostileTarget()
    return yes(UnitExists, "target") and yes(UnitCanAttack, "player", "target")
        and not yes(UnitIsDeadOrGhost, "target")
end

-- Combat aspect to suggest: Monkey when the target is close (CheckInteractDistance index 3, duel
-- range, roughly 10 yards) and known, otherwise Hawk, falling back to Monkey.
local function fightAspect(close)
    if close and IsPlayerSpell(MONKEY) then return MONKEY end
    if IsPlayerSpell(HAWK) then return HAWK end
    if IsPlayerSpell(MONKEY) then return MONKEY end
end

local function aspectRow(list, key, title, spell)
    list[#list + 1] = { key = key, spell = spell, icon = C_Spell.GetSpellTexture(spell),
        title = title, text = spellName(spell) }
end

-- Adds at most one aspect-correction row. Nothing when no aspect is active; the CLASS aspect row
-- handles that case.
local function aspectRows(list)
    local on = aspectOn
    if not (module.db.aspects and (on == CHEETAH or on == PACK)) then return end
    local onName = spellName(on) or ""
    if hostileTarget() then
        local fight = fightAspect(yes(CheckInteractDistance, "target", 3))
        if fight then aspectRow(list, "aspectPull", L.BUFFREM_PULL_ROW:format(onName), fight) end
    elseif on == PACK and where("instance") then
        local fight = fightAspect(false)
        if fight then aspectRow(list, "aspectDungeon", L.BUFFREM_DUNGEON_ROW:format(onName), fight) end
    end
end

-- PLAYER_REGEN_DISABLED: warn if combat starts with a dazing aspect. Uses aspectOn from before
-- combat because auras are not readable once in combat. Shown as red error text (UIErrorsFrame),
-- not on the raid-warning banner: in a group that banner and its sound are the leader's /rw.
local function onCombat()
    if not (module.db.aspects and (aspectOn == CHEETAH or aspectOn == PACK)) then return end
    local text = L.BUFFREM_ASPECT_WARNING:format(spellName(aspectOn) or "")
    local red = RED_FONT_COLOR
    UIErrorsFrame:AddMessage(text, red and red.r or 1, red and red.g or 0.1, red and red.b or 0.1)
    if SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3 then PlaySound(SOUNDKIT.ALARM_CLOCK_WARNING_3) end
end

-- Suppress reminders while dead, on a taxi, in a vehicle or mounted.
local function away()
    return UnitIsDeadOrGhost("player") or UnitOnTaxi("player") or UnitInVehicle("player") or IsMounted()
end

-- Builds the ordered list of rows to show (minus dismissed ones) and the seconds until the next
-- weapon buff check. The aspect is read even while mounted so the combat warning stays current.
local function wanted()
    local list = {}
    local have = buffs()
    if playerClass == "HUNTER" then aspectOn = currentAspect(have) end -- for the warning, even mounted
    if away() then return list, math.huge end
    local nextLook = math.huge
    if where(module.db.weapons) then nextLook = weaponRows(list) end
    if where(module.db.food) then foodRow(list, have) end
    if where(module.db.class) then classRows(list, have) end
    if playerClass == "HUNTER" then aspectRows(list) end
    local now, shown = GetTime(), {}
    for _, row in ipairs(list) do
        local until_ = dismissed[row.key]
        if not until_ or until_ <= now then shown[#shown + 1] = row end
    end
    return shown, nextLook
end

-- Drawing ---------------------------------------------------------------------------------------------

-- Row background: TooltipBorderedFrameTemplate. The template
-- anchors itself to its parent with offsets, so points are reset to fit the frame exactly. Falls
-- back to the Flyout box (Core/Flyout.lua) if the template is missing.
local function newBox(frame)
    local ok, box = pcall(CreateFrame, "Frame", nil, frame, "TooltipBorderedFrameTemplate")
    if not (ok and box) then return ns.Flyout.Box(frame) end
    box:ClearAllPoints()
    box:SetAllPoints(frame)
    box:SetFrameLevel(frame:GetFrameLevel())
    return box
end

-- Builds a row's visuals (box, icon, highlight, title, text). Shared by secure buttons and the
-- insecure Edit Mode samples; frame size changes here are safe because it runs out of combat.
local function buildFace(frame)
    frame.box = newBox(frame)
    local face = CreateFrame("Frame", nil, frame)
    face:SetAllPoints(frame)
    face:SetFrameLevel(frame.box:GetFrameLevel() + 1)
    frame.face = face
    face.icon = face:CreateTexture(nil, "ARTWORK")
    face.icon:SetSize(ICON, ICON)
    face.icon:SetPoint("LEFT", PAD, 0)
    face.highlight = face:CreateTexture(nil, "OVERLAY")
    face.highlight:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    face.highlight:SetBlendMode("ADD")
    face.highlight:SetAllPoints(face.icon)
    face.highlight:Hide()
    face.title = face:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    face.title:SetPoint("TOPLEFT", face.icon, "TOPRIGHT", GAP, -1)
    face.text = face:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall") -- the game's grey small text
    face.text:SetPoint("BOTTOMLEFT", face.icon, "BOTTOMRIGHT", GAP, 2)
    frame:SetSize(MIN_WIDTH, ICON + 2 * PAD)
end

-- Fills a row's visuals and returns the width it needs.
local function drawFace(frame, row)
    local face = frame.face
    face.icon:SetTexture(row.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    face.title:SetText(row.title or "")
    face.text:SetText(row.text or "")
    local width = math.max(face.title:GetStringWidth() or 0, face.text:GetStringWidth() or 0)
    return PAD + ICON + GAP + width + PAD + 2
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
    if self.rest and #self.rest > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.BUFFREM_ALSO, 1, 0.82, 0)
        for _, other in ipairs(self.rest) do GameTooltip:AddLine(other.title or "", 1, 1, 1) end
    end
    if row.item or row.spell then ns.Hint(GameTooltip, L.BUFFREM_CLICK) end
    ns.Hint(GameTooltip, L.BUFFREM_DISMISS_HINT:format(module.db.dismiss))
    GameTooltip:Show()
end

local function onLeave(self)
    self.face.highlight:Hide()
    GameTooltip:Hide()
end

-- PostClick handler (runs after the secure action). Right click dismisses the row on release;
-- left click on an item row remembers the item for that slot.
local function onClick(self, button, down)
    local row = self.row
    if not row then return end
    if button == "RightButton" then
        if down then return end -- registered for both down and up; act once, on release
        dismissed[row.key] = GetTime() + module.db.dismiss * 60
        refresh()
    elseif row.item and row.slot then
        module.db[row.slot == MAINHAND and "lastMain" or "lastOff"] = row.item
    end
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
    button:SetScript("PostClick", onClick)
    rows[i] = button
    return button
end

-- Sets the secure action for a row (out of combat only): an item applied to its weapon slot via
-- "target-slot", or a spell cast by name (highest known rank). Nil row clears the action.
local function setAction(button, row)
    local item, spell = row and row.item, row and row.spell
    button:SetAttribute("type", (item and "item") or (spell and "spell") or nil)
    button:SetAttribute("item", item and ("item:" .. item) or nil)
    button:SetAttribute("target-slot", item and row.slot or nil)
    button:SetAttribute("spell", spell and spellName(spell) or nil)
end

-- Positions the Edit Mode anchor and puts the secure holder at the same spot and scale (out of
-- combat only), both as Kit.EditMode places frames: the center at x, y from the screen's center,
-- in UIParent units whatever the scale. The holder gets the same numbers rather than an anchor to
-- the anchor: anchoring a secure frame to another frame makes that frame protected, and Edit Mode
-- cannot move protected frames. The button sits on the holder's center, so it stays centered on
-- the box whatever its width.
local function placeAnchor()
    local scale, x, y = module.db.scale / 100, module.db.x, module.db.y
    anchor:SetScale(scale)
    Kit.EditMode.Place(anchor, x, y)
    if holder and not InCombatLockdown() then
        holder:SetScale(scale)
        holder:ClearAllPoints()
        holder:SetPoint("CENTER", UIParent, "CENTER", x / scale, y / scale)
    end
end

-- Shows the first entry of `list` on the button (the rest go in its tooltip), or hides it.
local function show(list)
    if not holder then return end
    local first = list[1]
    if not first then
        if rows[1] then
            rows[1].row, rows[1].rest = nil, nil
            setAction(rows[1], nil)
            rows[1]:Hide()
        end
        return
    end
    local button = rowAt(1)
    button.row = first
    button.rest = { unpack(list, 2) }
    setAction(button, first)
    button:SetWidth(math.max(MIN_WIDTH, drawFace(button, first)))
    button:ClearAllPoints()
    button:SetPoint("CENTER", holder, "CENTER", 0, 0)
    button:Show()
end

-- Re-evaluates and redraws out of combat; schedules a re-check while a weapon buff runs down.
refresh = function()
    timer:Cancel()
    if not module.enabled or not holder then return end
    if InCombatLockdown() then return end -- PLAYER_REGEN_ENABLED triggers a refresh afterwards
    local list, nextLook = wanted()
    if editing then list = {} end
    show(list)
    if nextLook < math.huge then timer:Start(math.max(SOON_EVERY, nextLook), refresh) end
end

local refreshSoon = Kit.Coalesce(function() refresh() end, 0.2, module)

-- Edit Mode -----------------------------------------------------------------------------------------

-- Edit Mode toggle: one sample on the anchor (a main hand oil), the anchor sized to it, and the
-- real button hidden while editing.
local function onEditMode(active)
    editing = active and true or false
    local sample = samples[1]
    if editing then
        if not sample then
            sample = CreateFrame("Frame", nil, anchor)
            buildFace(sample)
            samples[1] = sample
        end
        local oil = 20749
        local width = math.max(MIN_WIDTH, drawFace(sample, { title = L.BUFFREM_MAINHAND,
            text = C_Item.GetItemNameByID(oil) or L.BUFFREM_ITEM, icon = C_Item.GetItemIconByID(oil) }))
        sample:SetWidth(width)
        sample:ClearAllPoints()
        sample:SetPoint("CENTER")
        sample:Show()
        anchor:SetWidth(width)
        placeAnchor()
    elseif sample then
        sample:Hide()
    end
    refresh()
end

-- Lifecycle -------------------------------------------------------------------------------------------

local function createAnchor()
    anchor = CreateFrame("Frame", nil, UIParent)
    anchor:SetSize(MIN_WIDTH, ICON + 2 * PAD) -- the button's size; Edit Mode's sample sets the width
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
local remember = {}
local function rememberCasts()
    wipe(remember)
    for _, group in ipairs(CLASS[playerClass] or {}) do
        if group.last then
            for _, id in ipairs(group.spells) do
                local name = spellName(id)
                if name then remember[name] = { setting = group.last, id = id } end
            end
        end
    end
    for _, id in ipairs(IMBUES) do
        local name = spellName(id)
        if name then remember[name] = { setting = "lastImbue", id = id } end
    end
end

-- UNIT_SPELLCAST_SUCCEEDED (player): matches by name so every rank maps to its rank-1 ID.
local function onCast(_, _, _, spellID)
    if not Kit.IsNumber(spellID) then return end
    local name = spellName(spellID)
    local entry = name and remember[name]
    if entry then module.db[entry.setting] = entry.id end
    -- Update aspectOn immediately: if combat starts before the coalesced UNIT_AURA refresh, the
    -- combat warning must still see the new aspect.
    if playerClass == "HUNTER" and name then
        for _, id in ipairs(ASPECTS) do
            if spellName(id) == name then aspectOn = id end
        end
    end
end

module.OnEnable = function(self)
    playerClass = select(2, UnitClass("player"))
    rememberCasts()
    -- The insecure anchor is created immediately for Edit Mode; the secure holder waits until out
    -- of combat (for example after a /reload in combat).
    if not anchor then createAnchor() end
    placeAnchor()
    Kit.AfterCombat(function()
        if not module.enabled then return end
        if not holder then createHolder() end
        placeAnchor()
        holder:Show()
        refresh()
    end)
    Kit.EditMode.Register(self, anchor, L.BUFFREM_TITLE, placeAnchor, onEditMode)
    self:OnUnit("UNIT_AURA", { "player" }, refreshSoon)
    self:OnUnit("UNIT_INVENTORY_CHANGED", { "player" }, refreshSoon) -- fires when a weapon enchant is applied or expires
    self:OnUnit("UNIT_SPELLCAST_SUCCEEDED", { "player" }, onCast)
    self:On("PLAYER_REGEN_DISABLED", onCombat)
    for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED",
        "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE", "SPELLS_CHANGED",
        "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_TARGET_CHANGED",
        "PLAYER_UPDATE_RESTING" }) do
        self:On(event, refreshSoon)
    end
end

-- Clears secure actions and hides rows once out of combat (secure attributes cannot change in it).
module.OnDisable = function()
    timer:Cancel()
    Kit.AfterCombat(function()
        if module.enabled then return end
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
