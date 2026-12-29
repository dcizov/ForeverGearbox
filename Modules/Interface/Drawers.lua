-- Drawer Macros: a macro whose first line is #drawer (or Plumber's #plumber:drawer) opens a flyout
-- of buttons at the mouse cursor, one per #/cast, #/use or #/macro line:
--
--     #drawer
--     #/cast spell:13165        spell by ID or name (cast by name, so the highest rank is used)
--     #/use item:6948           item by ID or name
--     #/macro FeedPet           another macro, by name
--     /click FGBDrawer1         appended and maintained by this module
--
-- Works in combat: the trailing /click hits a SecureHandlerClickTemplate handler whose restricted
-- snippet (OPEN) positions and shows the drawer's box at the mouse. The drawer buttons are secure
-- action buttons whose attributes are set out of combat; a wrapped OnClick (PRE/POST) hides the
-- root afterwards when closeAfterClick is on. Drawer contents and macro bodies (EditMacro) can only
-- change out of combat, so rebuilds are queued with Kit.AfterCombat.
--
-- Drawer N is bound to the Nth drawer macro in GetMacroInfo order (account macros, then character
-- macros); build() rewrites each macro's /click line to match, so reordering macros is handled.
-- Frames are only ever added, never destroyed, since secure frames cannot be released.
--
-- Plumber reads only #plumber:drawer macros. While drawers are left to Plumber (Leave This to
-- Plumber, its notice) this module still runs #drawer macros, which Plumber ignores, and takes its
-- /click out of #plumber:drawer ones. No Blizzard frames are modified here; DrawerEditor.lua adds the editing strip
-- under the macro window, DrawerPresets.lua the ready-made drawers of each class; both use the helpers
-- exported via ns.Drawers at the bottom.
--
-- Settings (module.db): enabled, closeAfterClick, hideUnusable. A drawer is one line of
-- action-bar-sized buttons in the action bars' frame (Core/Flyout.lua), above the cursor.
-- Events: UPDATE_MACROS, SPELLS_CHANGED, SPELL_DATA_LOAD_RESULT for a rank waited for (rebuild), BAG_UPDATE_DELAYED (rebuild when an item of a drawer
-- came or ran out), and while a drawer is open SPELL_UPDATE_COOLDOWN, BAG_UPDATE_COOLDOWN and
-- SPELL_UPDATE_USABLE (refresh it).
-- XML: Drawers.xml defines the root template (must load before this file).
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("ExtrasDrawers", L.DRAWERS_DESC, {
    enabled = true,
    closeAfterClick = true,
    hideUnusable = true,
})

module.title = L.DRAWERS_TITLE
module.category = "interface"
module.options = {
    { key = "closeAfterClick", name = L.DRAWERS_CLOSE, description = L.DRAWERS_CLOSE_DESC },
    { key = "hideUnusable", name = L.DRAWERS_HIDE_UNUSABLE, description = L.DRAWERS_HIDE_UNUSABLE_DESC },
}

local function plumberLoaded()
    return ns.AddonLoaded("Plumber")
end
-- Plumber's drawers are in use and the player left drawers to it (Leave This to Plumber).
local function plumberOwns()
    return plumberLoaded() and ns.LeftTo(module, "Plumber")
end
module.notice = {
    { text = L.DRAWERS_HOWTO, description = L.DRAWERS_HOWTO_DESC },
    { text = L.DRAWERS_PLUMBER, description = L.DRAWERS_PLUMBER_DESC, shown = plumberLoaded, addon = "Plumber", waits = true },
}

local HANDLER = "FGBDrawer"     -- global name prefix; handler N is FGBDrawerN, the macro's /click target
local OLD_HANDLER = "FPPXDrawer" -- the prefix older versions wrote into macros; replaced on rebuild
local MAX_BUTTONS = 16
local DIRECTION = "RIGHT" -- a drawer's line runs left to right above the cursor
local Flyout = ns.Flyout          -- shared flyout box/button helpers (Flyout.lua)
local MAX_BODY = 255             -- macro body character limit
local QUESTION = 134400          -- INV_Misc_QuestionMark file ID, for actions without an icon

-- Macro parsing -------------------------------------------------------------------------------------

-- True when the macro's first line starts with #drawer or #plumber:drawer.
-- Plumber reads only its own syntax (#plumber:drawer), so #drawer macros are always ours; Plumber's
-- are ours too unless they are left to Plumber.
local function firstLine(body)
    return body and body:match("^%s*([^\n]*)")
end

local function isPlumberDrawer(body)
    local first = firstLine(body)
    return first ~= nil and first:find("^#plumber:drawer") ~= nil
end

local function isDrawer(body)
    local first = firstLine(body)
    if first == nil then return false end
    if first:find("^#drawer") then return true end
    return isPlumberDrawer(body) and not plumberOwns()
end

-- Parses one #/ line into an action: { kind, id, label, icon, type, value }, where type/value are
-- the secure button's "type" attribute and its argument. Spells are stored by name when known so
-- SecureActionButton casts the highest rank.
local function parseLine(line)
    local id = tonumber(line:match("^/cast%s+spell:(%d+)"))
    if id then
        local name = C_Spell.GetSpellName(id)
        return { kind = "spell", id = id, label = name, icon = C_Spell.GetSpellTexture(id),
            type = "spell", value = name or id }
    end
    id = tonumber(line:match("^/use%s+item:(%d+)"))
    if id then
        return { kind = "item", id = id, icon = C_Item.GetItemIconByID(id), type = "item", value = "item:" .. id }
    end
    local name = line:match("^/macro%s+(.-)%s*$")
    if name and name ~= "" then
        local _, icon = GetMacroInfo(name)
        return { kind = "macro", label = name, icon = icon, type = "macro", value = name }
    end
    -- Any other slash command (a spell or item by name, etc.) runs verbatim through "macrotext";
    -- the icon is guessed from the argument as an item, then as a spell.
    name = line:match("^/%a+%s+(.-)%s*$")
    local icon = name and (select(5, C_Item.GetItemInfoInstant(name)) or C_Spell.GetSpellTexture(name))
    return { kind = "text", label = name or line, icon = icon, type = "macro", value = line }
end

-- Spell ID -> asked for since its rank wasn't loaded; the drawers are built again once it is. Asked once
-- only: a spell that never loads would go round in circles.
local loading = {}

-- Two lookups that read the spellbook once, so get new ones per build:
--   known(id)  whether the player knows a spell, by its ID or, for a rank 1 whose higher rank took its
--              place, by its name in the spellbook
--   cast(id)   the ID of the rank its button casts: the highest of that name (`id` if not in the book)
local function knownSpells()
    local book, unread
    local function best(id)
        if not book then book, unread = Kit.SpellbookRanks() end
        local name = C_Spell.GetSpellName(id)
        return name ~= nil and book[name] or nil, name
    end
    local function known(id)
        return C_SpellBook.IsSpellKnown(id) or best(id) ~= nil
    end
    local function cast(id)
        local top, name = best(id)
        if not top then return id end
        for spellID, unreadName in pairs(unread) do
            if unreadName == name and not loading[spellID] then
                loading[spellID] = true
                C_Spell.RequestLoadSpellData(spellID)
            end
        end
        return top.id
    end
    return known, cast
end

-- Actions of a drawer body in order, capped at MAX_BUTTONS. With hideUnusable, unknown spells,
-- items not in the bags and missing macros are dropped.
-- Each item asked for is noted in `carried` (item ID -> in the bags now); `known` and `cast` are from
-- knownSpells. A spell's `rankID` is the rank its button casts: what its tooltip, mana and cooldown show.
local function readDrawer(body, carried, known, cast)
    local actions = {}
    for line in body:gmatch("#(/[^\n]+)") do
        local action = parseLine(line)
        local keep = true
        if module.db.hideUnusable then
            if action.kind == "spell" then
                keep = known(action.id)
            elseif action.kind == "item" then
                keep = C_Item.GetItemCount(action.id) > 0
                carried[action.id] = keep
            elseif action.kind == "macro" then
                keep = GetMacroIndexByName(action.value) ~= 0
            end
        end
        if keep and #actions < MAX_BUTTONS then
            if action.kind == "spell" then action.rankID = cast(action.id) end
            actions[#actions + 1] = action
        end
    end
    return actions
end

-- All drawer macros as { index, name, icon, body }: account macros (1..numAccount), then character
-- macros, which start at MAX_ACCOUNT_MACROS + 1.
-- `all`: Plumber's too, even while they are left to it (to take our /click out of them).
local function drawerMacros(all)
    local found = {}
    local numAccount, numChar = GetNumMacros()
    local first = MAX_ACCOUNT_MACROS or 120
    local function look(index)
        local name, icon, body = GetMacroInfo(index)
        if isDrawer(body) or (all and isPlumberDrawer(body)) then
            found[#found + 1] = { index = index, name = name, icon = icon, body = body }
        end
    end
    for i = 1, numAccount do look(i) end
    for i = first + 1, first + numChar do look(i) end
    return found
end

-- Returns the body with our /click line removed and, when `n` is given, Plumber's (PLMR handlers) too and
-- a /click for handler n appended. Nil `n` strips only ours: the macro is left to Plumber.
local function withClick(body, n)
    if n then body = body:gsub("\n?/click%s+PLMR%d+", "") end
    body = body:gsub("\n?/click%s+" .. HANDLER .. "%d+", "")
        :gsub("\n?/click%s+" .. OLD_HANDLER .. "%d+", "")
    body = body:gsub("%s+$", "")
    if n then
        body = body .. "\n/click " .. HANDLER .. n
    end
    return body
end

-- Drawer visuals -------------------------------------------------------------------------------------

-- Start and duration of an active cooldown, or nil. Values that are secret or zero count as none.
local function cooldownOf(action)
    local start, duration, enable
    if action.kind == "spell" then
        local info = C_Spell.GetSpellCooldown(action.rankID)
        if info then start, duration, enable = info.startTime, info.duration, info.isEnabled end
    elseif action.kind == "item" then
        start, duration, enable = C_Container.GetItemCooldown(action.id)
    end
    if Kit.IsReadable(enable) and enable ~= false and enable ~= 0 and Kit.IsNumber(start) and Kit.IsNumber(duration)
        and duration > 0 then
        return start, duration
    end
end

local function usable(action)
    if action.kind == "spell" then
        return C_Spell.IsSpellUsable(action.rankID)
    elseif action.kind == "item" then
        return C_Item.GetItemCount(action.id) > 0
    end
    return true
end

-- Updates icons, counts, usability and cooldowns of a visible drawer. Only touches visuals, so it
-- is safe in combat.
local function updateDrawer(box)
    for _, button in ipairs(box.buttons) do
        local action = button.action
        if action and button:IsShown() then
            button.icon:SetTexture(action.icon or QUESTION)
            local count = action.kind == "item" and C_Item.GetItemCount(action.id) or 0
            button.Count:SetText(Kit.IsNumber(count) and count > 1 and count or "")
            Flyout.SetUsable(button, usable(action))
            local start, duration = cooldownOf(action)
            if start then
                button.cooldown:SetCooldown(start, duration)
            else
                button.cooldown:Clear()
            end
        end
    end
end

-- Secure frames ------------------------------------------------------------------------------------

local root          -- full-screen click catcher (Drawers.xml template); parent of every drawer box
local boxes = {}    -- drawer n -> its box of secure buttons
local handlers = {} -- drawer n -> the named handler button its macro /clicks
local drawersCreated = 0    -- number of drawers with frames created (frames are never destroyed)

-- Restricted snippets for the root. While shown it binds Escape to click itself; any click outside
-- a drawer hides it, which also hides the open box (its child).
local ROOT_SNIPPETS = {
    _onclick = "self:Hide()",      -- Escape via the override binding
    _onmousedown = "self:Hide()",  -- mouse press anywhere outside a drawer
    _onshow = [[self:SetBindingClick(true, "ESCAPE", self)]],
    _onhide = "self:ClearBindings()",
}

-- Handler _onclick (restricted environment): toggles this handler's drawer. Hides other boxes, then
-- places the box above the mouse. GetMousePosition returns 0..1 fractions of the handler, which
-- covers UIParent, so multiplying by its size gives UIParent coordinates.
local OPEN = [[
    local root, box = self:GetFrameRef("root"), self:GetFrameRef("box")
    if root:IsShown() and box:IsShown() then
        root:Hide()
        return
    end
    for i = 1, self:GetAttribute("drawers") or 0 do
        local other = self:GetFrameRef("box" .. i)
        if other then other:Hide() end
    end
    local x, y = self:GetMousePosition()
    if x and y then
        box:ClearAllPoints()
        box:SetPoint("BOTTOM", root, "BOTTOMLEFT", x * self:GetWidth(), y * self:GetHeight() + 8)
    end
    box:Show()
    root:Show()
]]

-- SecureHandlerWrapScript pre/post bodies for each drawer button: the pre body returns a non-nil
-- second value only when closeAfterClick is set, which makes the post body run and hide the root
-- after the secure action. `owner` is the root.
local PRE, POST = [[return nil, owner:GetAttribute("closeAfterClick") and true or nil]], [[owner:Hide()]]

local function createRoot()
    root = CreateFrame("Button", "ForeverGearboxDrawers", UIParent, "ForeverGearboxDrawerRootTemplate")
    root:SetAllPoints(UIParent)
    root:SetFrameStrata("BACKGROUND")
    root:RegisterForClicks("AnyUp")
    for key, snippet in pairs(ROOT_SNIPPETS) do
        root:SetAttribute(key, snippet)
    end
end

-- Adds a tooltip to a flyout button (created by Flyout.Button).
local function decorate(button)
    button:SetScript("OnEnter", function(self)
        local action = self.action
        if not action then return end
        if GameTooltip:IsForbidden() then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if action.kind == "spell" then
            GameTooltip:SetSpellByID(action.rankID)
        elseif action.kind == "item" then
            GameTooltip:SetItemByID(action.id)
        else
            GameTooltip:SetText(action.label or "")
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
end

-- Drawer button i of `box`, made the first time a drawer needs that many (out of combat: fill).
local function buttonAt(box, i)
    local button = box.buttons[i]
    if button then return button end
    button = Flyout.Button(box, Flyout.BUTTON)
    decorate(button)
    SecureHandlerWrapScript(button, "OnClick", root, PRE, POST)
    box.buttons[i] = button
    return button
end

-- Creates drawer n's box and its named handler (out of combat). Its secure buttons come as fill
-- needs them, so a short drawer never makes all MAX_BUTTONS.
local function createDrawer(n)
    local box = CreateFrame("Frame", nil, root, "SecureHandlerBaseTemplate")
    box:SetFrameStrata("FULLSCREEN_DIALOG")
    box:SetClampedToScreen(true)
    box:Hide()
    box.background = Flyout.Strip(box)
    Flyout.SetDirection(box.background, DIRECTION, Flyout.BUTTON)
    box.buttons = {}
    box:HookScript("OnShow", function(self) updateDrawer(self) end)
    boxes[n] = box

    local handler = CreateFrame("Button", HANDLER .. n, UIParent, "SecureHandlerClickTemplate")
    handler:Hide()
    handler:SetAllPoints(UIParent) -- full-screen so GetMousePosition maps directly to UIParent
    handler:RegisterForClicks("AnyUp")
    handler:SetFrameRef("root", root)
    handler:SetFrameRef("box", box)
    handlers[n] = handler
end

-- Visible drawer updates -------------------------------------------------------------------------------

local function updateOpen()
    if module.enabled and root and root:IsShown() then
        for _, box in ipairs(boxes) do
            if box:IsShown() then updateDrawer(box) end
        end
    end
end

-- Cooldowns and usability change many times a second in a fight and only show in an open drawer, so a
-- plain child of the root, shown and hidden with it, listens for them only meanwhile.
local LIVE = { "SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN", "SPELL_UPDATE_USABLE" }
local function createWatcher()
    local watcher = CreateFrame("Frame", nil, root)
    watcher:SetScript("OnShow", function(self)
        for _, event in ipairs(LIVE) do self:RegisterEvent(event) end
    end)
    watcher:SetScript("OnHide", function(self) self:UnregisterAllEvents() end)
    watcher:SetScript("OnEvent", function(_, event) Kit.Timed(module, event, updateOpen) end)
end

-- Building (out of combat only) ------------------------------------------------------------------------

local carried = {} -- item ID -> in the bags at the last build, for the drawers' items (hideUnusable)
local warned = {} -- macro names already reported as too long, to avoid repeating the message

-- Assigns `actions` to drawer n's buttons (making any it lacks), sets their secure attributes and
-- grid positions, and sizes the box (at least one cell so an empty drawer is still visible).
local function fill(n, actions)
    local box = boxes[n]
    for i = 1, math.max(#actions, #box.buttons) do
        local action = actions[i]
        local button = action and buttonAt(box, i) or box.buttons[i]
        button.action = action
        if action then
            button:ClearAllPoints()
            button:SetPoint(Flyout.LinePoint(i, DIRECTION, Flyout.BUTTON))
            button:SetAttribute("type", action.type)
            button:SetAttribute("spell", action.type == "spell" and action.value or nil)
            button:SetAttribute("item", action.type == "item" and action.value or nil)
            button:SetAttribute("macro", action.kind == "macro" and action.value or nil)
            button:SetAttribute("macrotext", action.kind == "text" and action.value or nil)
            button:Show()
        else
            button:SetAttribute("type", nil)
            button:Hide()
        end
    end
    box:SetSize(Flyout.LineSize(#actions, DIRECTION, Flyout.BUTTON))
    Flyout.SetCount(box.background, #actions)
end

-- Creates any missing drawers, fills them from the current macros and keeps each macro's /click
-- line pointing at its handler. Spare handlers lose their _onclick so stale clicks do nothing.
local function build()
    if InCombatLockdown() then return end -- callers queue this through Kit.AfterCombat
    if not root then
        createRoot()
        createWatcher()
    end
    wipe(carried)
    root:SetAttribute("closeAfterClick", module.db.closeAfterClick or nil)
    local macros = drawerMacros()
    local known, cast = knownSpells()
    for n = drawersCreated + 1, #macros do createDrawer(n) end
    drawersCreated = math.max(drawersCreated, #macros)
    for n = 1, drawersCreated do
        local handler = handlers[n]
        handler:SetAttribute("drawers", drawersCreated)
        for i = 1, drawersCreated do handler:SetFrameRef("box" .. i, boxes[i]) end
        local macro = macros[n]
        if macro then
            fill(n, readDrawer(macro.body, carried, known, cast))
            handler:SetAttribute("_onclick", OPEN)
            local body = withClick(macro.body, n)
            if body ~= macro.body then
                if #body <= MAX_BODY then
                    EditMacro(macro.index, macro.name, macro.icon, body)
                elseif not warned[macro.name] then
                    warned[macro.name] = true
                    ns.Say(module, L.DRAWERS_TOO_LONG:format(ns.Kit.Gold(macro.name)))
                end
            end
        else
            fill(n, {})
            handler:SetAttribute("_onclick", nil)
        end
    end
    -- Plumber's own drawers, left to it: our /click out of them.
    if plumberOwns() then
        for _, macro in ipairs(drawerMacros(true)) do
            if isPlumberDrawer(macro.body) then
                local body = withClick(macro.body, nil)
                if body ~= macro.body then EditMacro(macro.index, macro.name, macro.icon, body) end
            end
        end
    end
    updateOpen() -- one open meanwhile shows its new buttons' icons, not what stood there before
end

-- On disable: removes our /click from every drawer macro and disarms handlers, leaving the macros
-- inert (and free for Plumber to claim).
local function release()
    -- If the module was re-enabled before this queued call ran, the pending build wins.
    if InCombatLockdown() or module.enabled then return end
    if root then root:Hide() end
    for _, handler in ipairs(handlers) do handler:SetAttribute("_onclick", nil) end
    for _, macro in ipairs(drawerMacros(true)) do
        local body = withClick(macro.body, nil)
        if body ~= macro.body then
            EditMacro(macro.index, macro.name, macro.icon, body)
        end
    end
end

-- Queues a single build for the next out-of-combat moment; repeated calls while queued are ignored.
local waiting = false
local function rebuildAfterCombat()
    if waiting then return end
    waiting = true
    Kit.AfterCombat(function()
        waiting = false
        if module.enabled then build() end
    end)
end
local rebuild = Kit.Coalesce(module, 0.3, rebuildAfterCombat)

-- Whether an item of the drawers came into the bags or ran out since the last build.
local function carriedChanged()
    for id, had in pairs(carried) do
        if (C_Item.GetItemCount(id) > 0) ~= had then return true end
    end
    return false
end

-- Lifecycle -------------------------------------------------------------------------------------

-- The editor under the macro window (DrawerEditor.lua, loaded later) hands in what starts it.
local startEditor

module.OnEnable = function(self)
    self:On("UPDATE_MACROS", rebuild)
    self:On("SPELLS_CHANGED", rebuild)
    self:On("SPELL_DATA_LOAD_RESULT", function(_, spellID, success)
        if success and Kit.IsNumber(spellID) and loading[spellID] then rebuild() end
    end)
    self:On("BAG_UPDATE_DELAYED", function()
        if module.db.hideUnusable and carriedChanged() then rebuild() end
        updateOpen()
    end)
    rebuildAfterCombat()
    startEditor()
end

module.OnDisable = function()
    wipe(loading)
    Kit.AfterCombat(release)
end

module.OnOptionChanged = function()
    rebuildAfterCombat()
end

-- Shared with DrawerEditor.lua and DrawerPresets.lua, so both parse and validate exactly like the runtime.
ns.Drawers = {
    module = module,
    SetEditor = function(start) startEditor = start end,
    IsDrawer = isDrawer,
    ParseLine = parseLine,
    WithClick = withClick,
    Macros = drawerMacros,
    KnownSpells = knownSpells,
    Build = build, -- out of combat only
    FIRST_CHARACTER_MACRO = (MAX_ACCOUNT_MACROS or 120) + 1,
    HANDLER = HANDLER,
    MAX_BODY = MAX_BODY,
    MAX_BUTTONS = MAX_BUTTONS,
    QUESTION = QUESTION,
}
