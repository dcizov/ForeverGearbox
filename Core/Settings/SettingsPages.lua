-- ForeverGearbox's settings, in Blizzard's own Options window (Esc > Options > AddOns), built
-- from Core/Settings/Settings.lua's model with Blizzard's Settings API:
--
--   AddOns
--     ForeverGearbox        a canvas page: what ForeverGearbox is in a line, and the chat commands
--       Automation          one page per group, each module a section:
--       Character           header, its description as a visible text row (Core/Settings/SettingsText.xml),
--       ...                 "Enable <module>", then its options and buttons, Show Advanced
--                           Options where it has some, and Reset
--       Other Addons        a canvas page: the addons it works with (Core/Settings/OtherAddons.lua: icon,
--                           name, whether installed, what ForeverGearbox leaves to it)
--
-- Every value is a proxy setting read and written through the model (Model.Get/Set, so Host's
-- ns.SetOption; ns.SetEnabled for a module's on/off). An option sits under the option it `requires`
-- (or the module's Enable) and is greyed out while Model.RowUsable says no; a module's options while
-- it is off, advanced options and ones whose `shown()` says no are hidden (Model.RowShown); Blizzard
-- re-checks what is hidden whenever a setting changes. Notices (another addon doing the job) are in
-- the Enable checkbox's tooltip. Blizzard's search looks at names only, and only at what is listed:
-- the header and Enable carry the module's title and its options' names as search tags, so a search
-- shows which module a hit belongs to and finds one that is off. Blizzard's Defaults button resets a
-- whole page, on/off included; each module's last row resets its own options, and then undoes that.
-- A new module or option has "New" after its name (Model.NewMark).
-- A change made in combat is applied when combat ends. Only Blizzard's API is called; no Blizzard frame or table is touched.
--
--   ns.OpenSettings(name)   opens Options at the module's page (or Gearbox's first page); in combat
--                           it says it can't (red error text) and returns false
--   ns.Test.SettingsPages   for the checks: root, pages (group key -> category), settings (variable
--                           -> setting), inits[module][key], about (the first page's frame), other
--                           (the Other Addons page's frame: its Refresh(), and addons: one entry
--                           frame per other addon), Login (the welcome or update line)
local ADDON, ns = ...
local L = ns.L
local Model = ns.SettingsModel

local Pages = { pages = {}, settings = {}, inits = {}, colors = {}, byModule = {}, headers = {},
    descriptions = {}, advanced = {}, resets = {}, undos = {} }
ns.Test.SettingsPages = Pages

local NOTICE = "|cffff9933%s|r"
local NEW = "%s  |cff19ff19%s|r"
local NEW_WORDS = { module = L.SETTINGS_NEW, option = L.SETTINGS_NEW, options = L.SETTINGS_NEW_OPTIONS }

-- A name, with "New" after it while Model.NewMark says so. In the text, not Blizzard's own label: that
-- one follows Blizzard's list of its new settings.
local function marked(name, mark)
    return mark and NEW:format(name, NEW_WORDS[mark]) or name
end

-- Has Blizzard read a module's values again: its controls, and what is listed.
local function refresh(module)
    for _, setting in ipairs(Pages.byModule[module] or {}) do
        if setting.NotifyUpdate then setting:NotifyUpdate() end
    end
end

local function keep(module, setting)
    Pages.byModule[module] = Pages.byModule[module] or {}
    table.insert(Pages.byModule[module], setting)
end

-- A change made in combat waits for combat to end (modules own secure frames), and says so once.
local told = false
local function apply(module, fn)
    if InCombatLockdown() and not told then
        told = true
        ns.Say(nil, L.SETTINGS_AFTER_COMBAT)
    end
    local waited = InCombatLockdown()
    ns.Kit.AfterCombat(function()
        told = false
        fn()
        -- Blizzard redrew the page when the player clicked, before the change was made: again now.
        if waited and module then refresh(module) end
    end)
end

-- What the player set in this fight, by setting variable: { value = ... } until combat ends. The
-- setting reads as that value meanwhile: Blizzard's SettingMixin:ApplyValue skips a value equal to
-- the one read, so changing a setting back would be lost and the first change made after combat.
local pending = {}

-- A proxy setting's getter and setter around `get` and `set`; the last value set in a fight counts.
local function waiting(module, var, get, set)
    return function()
        if pending[var] then return pending[var].value end
        return get()
    end, function(value)
        local mine
        if InCombatLockdown() then
            mine = { value = value }
            pending[var] = mine
        end
        apply(module, function()
            if mine then
                if pending[var] ~= mine then return end -- set again later in the fight
                pending[var] = nil
                if get() == value then return end -- changed back: nothing to do
            end
            set(value)
        end)
    end
end

local function variable(module, key)
    return "ForeverGearbox_" .. module.name .. "_" .. key
end

local function addElement(category, initializer)
    Settings.RegisterInitializer(category, initializer)
    return initializer
end

-- The module's description and, while they apply, its notices: the Enable checkbox's tooltip.
local function moduleTooltip(module)
    return function()
        local lines = { module.description or "" }
        for _, row in ipairs(Model.Rows(module)) do
            if row.kind == "notice" and Model.RowShown(module, row) then
                lines[#lines + 1] = NOTICE:format(row.text)
                if row.description then lines[#lines + 1] = row.description end
            end
        end
        return table.concat(lines, "\n\n")
    end
end

local sliderText = Model.SliderText

-- The proxy setting of a module's on/off or an option row; made once, shown on every page that
-- lists it.
local function enableSetting(module, category)
    local var = variable(module, "enabled")
    local setting = Pages.settings[var]
    if setting then return setting end
    setting = Settings.RegisterProxySetting(category, var, Settings.VarType.Boolean,
        L.SETTINGS_ENABLE, module.defaults.enabled == true, -- under the module's header, so no name
        waiting(module, var, function() return Model.ModuleOn(module) end,
            function(value) ns.SetEnabled(module, value and true or false) end))
    Pages.settings[var] = setting
    keep(module, setting)
    return setting
end

local function rowSetting(module, row, title, category)
    local var = variable(module, row.option.key)
    local setting = Pages.settings[var]
    if setting then return setting end
    local default = module.defaults[row.option.key]
    if row.leave then default = ns.LeaveDefault(module, row.leave) end
    local kind = type(default) == "number" and Settings.VarType.Number
        or type(default) == "string" and Settings.VarType.String or Settings.VarType.Boolean
    setting = Settings.RegisterProxySetting(category, var, kind, title, default,
        waiting(module, var, function() return Model.Get(module, row) end, function(value)
            Model.Set(module, row, value)
            -- An option can change the colors shown (Threat Plates' palette): show them again.
            for _, color in ipairs(Pages.colors[module] or {}) do
                if color.NotifyUpdate then color:NotifyUpdate() end
            end
        end))
    Pages.settings[var] = setting
    keep(module, setting)
    return setting
end

-- One row of a module on `category`: an option's control or an action's button. nil for rows that
-- have no place here (description, notices).
local function addRow(category, module, row, parents)
    local option, action = row.option, row.action
    local init
    if option then
        local title = marked(option.name or option.key, Model.NewMark(module, option))
        local setting = rowSetting(module, row, title, category)
        if row.kind == "checkbox" then
            init = Settings.CreateCheckbox(category, setting, option.description)
        elseif row.kind == "slider" then
            local options = Settings.CreateSliderOptions(option.min, option.max, option.step or 1)
            local labels = MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label
            if labels and options.SetLabelFormatter then
                options:SetLabelFormatter(labels.Right, function(value) return sliderText(option, value) end)
            end
            init = Settings.CreateSlider(category, setting, options, option.description)
        elseif row.kind == "dropdown" then
            local function choices()
                local container = Settings.CreateControlTextContainer()
                for _, choice in ipairs(option.choices) do container:Add(choice[1], choice[2]) end
                return container:GetData()
            end
            init = Settings.CreateDropdown(category, setting, choices, option.description)
        end
    elseif action then
        init = addElement(category, CreateSettingsButtonInitializer(action.name or action.button,
            action.button or action.name, function()
                apply(module, function() ns.Kit.Call(action.fn) end)
            end, action.description, true))
    end
    if not init then return nil end
    local parent = option and option.requires and parents[option.requires] or parents.enabled
    if parent and init.SetParentInitializer then
        init:SetParentInitializer(parent, function() return Model.RowUsable(module, row) end)
    elseif init.AddModifyPredicate then
        init:AddModifyPredicate(function() return Model.RowUsable(module, row) end)
    end
    if init.AddShownPredicate then
        init:AddShownPredicate(function() return Model.RowShown(module, row) end)
    end
    if option then parents[option.key] = init end
    return init
end

-- A color row (module.colorRows: key, name, description, advanced, default, get and set as
-- "RRGGBB"; advanced rows show only with Show Advanced Options): Blizzard's color
-- swatch row, whose setting holds "AARRGGBB" (CreateColorFromHexString, Color:GenerateHexColor).
local function addColor(category, module, row, parents)
    if not Settings.CreateColorSwatch then return end
    local var = variable(module, "color_" .. row.key)
    local setting = Pages.settings[var]
    if not setting then
        setting = Settings.RegisterProxySetting(category, var, Settings.VarType.String, row.name, "FF" .. row.default,
            waiting(module, var, function() return "FF" .. row.get() end,
                function(value) Model.SetColor(module, row, tostring(value):sub(-6):upper()) end))
        Pages.settings[var] = setting
        keep(module, setting)
        Pages.colors[module] = Pages.colors[module] or {}
        table.insert(Pages.colors[module], setting)
    end
    local init = Settings.CreateColorSwatch(category, setting, row.description)
    if init and init.SetParentInitializer and parents.enabled then
        init:SetParentInitializer(parents.enabled, function() return Model.ModuleOn(module) end)
    end
    if init and init.AddShownPredicate then
        init:AddShownPredicate(function()
            return Model.ModuleOn(module) and (not row.advanced or Model.ShowAdvanced(module))
        end)
    end
    return init
end

-- Visible text on a vertical page: our template (Core/Settings/SettingsText.xml), as tall as the text
-- wraps. Its rows are reused, so each sets its own font. `onDraw` runs when the row comes into view.
local TEXT_FONT, SECTION_FONT = "GameFontHighlightSmall", "GameFontHighlight"
ForeverGearboxSettingsTextMixin = {}
function ForeverGearboxSettingsTextMixin:Init(initializer)
    local data = initializer.GetData and initializer:GetData() or initializer.data or {}
    self.Text:SetFontObject(data.font or TEXT_FONT)
    self.Text:SetText(data.text or "")
    if data.onDraw then data.onDraw() end
end

local TEXT_WIDTH = 560 -- the text's width on a page (the list is ~620 wide, less the indents)
local measure
local function textHeight(words, font)
    if not measure then
        local holder = CreateFrame("Frame")
        holder:Hide()
        measure = holder:CreateFontString(nil, "OVERLAY", TEXT_FONT)
        measure:SetWidth(TEXT_WIDTH)
    end
    measure:SetFontObject(font or TEXT_FONT)
    measure:SetText(words)
    local h = measure.GetStringHeight and measure:GetStringHeight() or 12
    return math.max(12, type(h) == "number" and h or 12)
end

local function addText(category, words, font, onDraw)
    if not (Settings.CreateElementInitializer and words and words ~= "") then return nil end
    local init = Settings.CreateElementInitializer("ForeverGearboxSettingsTextTemplate", { name = words, text = words, font = font, onDraw = onDraw })
    local extent = textHeight(words, font) + 10
    init.GetExtent = function() return extent end
    return addElement(category, init)
end
Pages.AddText = addText

local function addSection(category, module, row)
    local init = addText(category, row.text, SECTION_FONT)
    if init and init.AddShownPredicate then
        init:AddShownPredicate(function() return Model.RowShown(module, row) end)
    end
end

-- A module's last row: Reset while an option isn't at its default, then Undo until one changes again
-- (instead of asking first: a question would need Blizzard's table of popups).
local function addReset(category, module, parents)
    local function button(key, name, label, description, fn, shown)
        local init = addElement(category, CreateSettingsButtonInitializer(name, label, function()
            apply(module, function()
                fn(module)
                refresh(module)
            end)
        end, description, false)) -- not found by a search: every module has one
        if init.SetParentInitializer then
            init:SetParentInitializer(parents.enabled, function() return Model.ModuleOn(module) end)
        end
        if init.AddShownPredicate then
            init:AddShownPredicate(function() return Model.ModuleOn(module) and shown(module) end)
        end
        Pages[key][module] = init
    end
    local title = module.title or module.name
    button("resets", L.SETTINGS_RESET, L.SETTINGS_RESET_BUTTON, L.SETTINGS_RESET_DESC:format(title), Model.Reset, Model.Changed)
    button("undos", L.SETTINGS_UNDO, L.SETTINGS_UNDO_BUTTON, L.SETTINGS_UNDO_DESC:format(title), Model.Undo, Model.CanUndo)
end

-- Under the module's other options: lists its advanced ones too. Only while that changes anything.
local function addAdvanced(category, module, parents)
    local var = variable(module, "show_advanced")
    local setting = Settings.RegisterProxySetting(category, var, Settings.VarType.Boolean, L.SETTINGS_ADVANCED, false,
        function() return Model.ShowAdvanced(module) end, function(value) Model.SetShowAdvanced(module, value) end)
    Pages.settings[var] = setting
    local init = Settings.CreateCheckbox(category, setting, L.SETTINGS_ADVANCED_DESC)
    if init.SetParentInitializer then
        init:SetParentInitializer(parents.enabled, function() return Model.ModuleOn(module) end)
    end
    if init.AddShownPredicate then
        init:AddShownPredicate(function() return Model.HasAdvanced(module) end)
    end
    Pages.advanced[module] = init
end

local function addModule(category, module)
    local title = marked(module.title or module.name, Model.NewMark(module))
    local header = addElement(category, CreateSettingsListSectionHeaderInitializer(title, module.description))
    Pages.headers[module] = title -- what ns.OpenSettings scrolls to
    Pages.descriptions[module] = addText(category, module.description, nil, function() Model.MarkSeen(module) end)
    local parents = {}
    parents.enabled = Settings.CreateCheckbox(category, enableSetting(module, category), moduleTooltip(module))
    local words = Model.SearchWords(module)
    for _, init in ipairs({ header, parents.enabled }) do
        if init.AddSearchTags then init:AddSearchTags(unpack(words)) end
    end
    local options = false
    for _, row in ipairs(Model.Rows(module)) do
        if row.kind == "section" then addSection(category, module, row) else addRow(category, module, row, parents) end
        options = options or (row.option ~= nil and not row.leave)
    end
    for _, row in ipairs(module.colorRows or {}) do addColor(category, module, row, parents) end
    if Model.AnyAdvanced(module) then addAdvanced(category, module, parents) end
    if options or module.colorRows then addReset(category, module, parents) end
    Pages.inits[module] = parents
end

local C = ns.Kit.Colors
local OTHER_STATE = { loaded = { L.OTHER_LOADED, C.green }, off = { L.OTHER_OFF, C.orange },
    missing = { L.OTHER_MISSING, C.disabled }, waits = { L.OTHER_WAITING, C.orange },
    both = { L.OTHER_BOTH, C.gold } }

local function text(parent, font, width)
    local t = parent:CreateFontString(nil, "OVERLAY", font)
    t:SetJustifyH("LEFT")
    if width then t:SetWidth(width) end
    return t
end

-- The slash commands the first page lists: command, what it does, and the module it belongs to (listed
-- only while that module exists).
local COMMANDS = {
    { "/fgb", "CMD_FGB" },
    { "/stockpile", "CMD_STOCKPILE", "ExtrasStockpile" },
    { "/loot", "CMD_LOOT", "ExtrasLootLog" },
    { "/instances", "CMD_INSTANCES", "ExtrasInstanceLimit" },
    { "/threatplates", "CMD_THREATPLATES", "ExtrasThreatPlates" },
    { "/cooldowns", "CMD_COOLDOWNS", "GearboxProfCooldowns" },
    { "/dotkill test", "CMD_DOTKILL", "GearboxDotKill" },
    { "/fgb profile", "CMD_PROFILE" },
}

-- A canvas page as Blizzard's look: a title over Options_HorizontalDivider.
local function canvas(heading)
    local page = CreateFrame("Frame")
    page:Hide()
    local title = text(page, "GameFontHighlightHuge")
    title:SetPoint("TOPLEFT", 7, -22)
    title:SetText(heading)
    if C_Texture.GetAtlasInfo("Options_HorizontalDivider") then
        local divider = page:CreateTexture(nil, "ARTWORK")
        divider:SetAtlas("Options_HorizontalDivider", true)
        divider:SetPoint("TOP", 0, -50)
    end
    return page
end

-- The first page: what ForeverGearbox is and which characters the settings are for, then the chat commands. What each feature does
-- is on its group's page, under its heading.
local function aboutPage()
    local page = canvas(L.ADDON_TITLE)
    local WIDTH = 560
    local intro = text(page, "GameFontHighlight", WIDTH)
    intro:SetPoint("TOPLEFT", 37, -70)
    intro:SetText(L.SETTINGS_PANEL_TEXT .. "\n\n" .. L.SETTINGS_SHARED)
    page.intro = intro
    local heading = text(page, "GameFontHighlightLarge")
    heading:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", -30, -24)
    heading:SetText(L.OVERVIEW_COMMANDS)
    page.commands = {}
    local above = heading
    for _, cmd in ipairs(COMMANDS) do
        if not cmd[3] or ns.Module(cmd[3]) then
            local t = text(page, "GameFontHighlightSmall", WIDTH)
            t:SetPoint("TOPLEFT", above, "BOTTOMLEFT", above == heading and 30 or 0, above == heading and -10 or -6)
            t:SetText("|cffffd100" .. cmd[1] .. "|r  " .. (L[cmd[2]] or ""))
            page.commands[#page.commands + 1] = t
            above = t
        end
    end
    return page
end

-- Other Addons, a page of its own after the groups (Core/Settings/OtherAddons.lua): each addon its icon, name,
-- state and what it adds, then what of ForeverGearbox's it is in the way of. Scrolled; laid out
-- again each time the page shows, as what is in the way changes.
local function otherPage()
    local page = canvas(L.OTHER_TITLE)
    local WIDTH = 540
    local scroll = CreateFrame("ScrollFrame", nil, page, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -58)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH + 70, 10)
    if scroll.SetScrollChild then scroll:SetScrollChild(content) end
    local lead = text(content, "GameFontHighlightSmall", WIDTH)
    lead:SetPoint("TOPLEFT", 37, -12)
    lead:SetText(L.OTHER_INTRO)
    page.addons = {}

    local function entry(i)
        local f = page.addons[i]
        if f then return f end
        f = CreateFrame("Frame", nil, content)
        f:SetSize(WIDTH, 1)
        f.icon = f:CreateTexture(nil, "ARTWORK")
        f.icon:SetSize(24, 24)
        f.icon:SetPoint("TOPLEFT", -30, 2)
        f.name = text(f, "GameFontNormal")
        f.name:SetPoint("TOPLEFT")
        f.state = text(f, "GameFontHighlightSmall")
        f.state:SetPoint("LEFT", f.name, "RIGHT", 8, 0)
        f.text = text(f, "GameFontHighlightSmall", WIDTH)
        f.lines = {}
        page.addons[i] = f
        return f
    end

    local function height(region)
        local h = region.GetStringHeight and region:GetStringHeight()
        return type(h) == "number" and h or 12
    end

    function page.Refresh()
        local above, y = lead, 12 + height(lead)
        local list = ns.OtherAddons.List()
        for i, e in ipairs(list) do
            local f = entry(i)
            f.addon = e.addon
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, i == 1 and -16 or -14)
            f.name:SetText(e.name)
            local key = e.state
            for _, line in ipairs(e.lines) do
                if line.left then key = "waits" elseif key ~= "waits" then key = "both" end
            end
            local look = OTHER_STATE[key] or OTHER_STATE.missing
            f.state:SetText(look[1])
            f.state:SetTextColor(look[2][1], look[2][2], look[2][3])
            f.stateKey = e.state
            f.icon:SetTexture(e.icon or "Interface\\Icons\\INV_Misc_Gear_01")
            f.icon:SetDesaturated(e.state ~= "loaded")
            f.text:ClearAllPoints()
            f.text:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -4)
            f.text:SetText(e.text or "")
            f.text:SetShown(e.text ~= nil)
            f.text:SetTextColor(unpack(e.state == "loaded" and C.white or C.disabled))
            local h = height(f.name)
            if e.text then h = h + 4 + height(f.text) end
            local last = e.text and f.text or f.name
            for k, line in ipairs(e.lines) do
                local t = f.lines[k] or text(f, "GameFontHighlightSmall", WIDTH)
                f.lines[k] = t
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -4)
                local words = "|cffffd100" .. (line.module.title or line.module.name) .. ":|r " .. (line.text or "")
                if line.description then words = words .. " " .. line.description end
                t:SetText(words)
                t:Show()
                h = h + 4 + height(t)
                last = t
            end
            for k = #e.lines + 1, #f.lines do f.lines[k]:Hide() end
            f:SetHeight(h)
            f:Show()
            y = y + (i == 1 and 16 or 14) + h
            above = f
        end
        for i = #list + 1, #page.addons do page.addons[i]:Hide() end
        content:SetHeight(y + 20)
    end
    page:SetScript("OnShow", page.Refresh)
    return page
end

local function build()
    if Pages.root or not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnCategory) then
        return
    end
    Model.Build()
    Pages.about = aboutPage()
    local root = Settings.RegisterCanvasLayoutCategory(Pages.about, L.ADDON_TITLE)
    Pages.root = root
    for _, group in ipairs(Model.Groups()) do
        local page = Settings.RegisterVerticalLayoutSubcategory(root, group.name)
        Pages.pages[group.key] = page
        for _, module in ipairs(group.modules) do addModule(page, module) end
    end
    -- Other Addons last, after the groups (Blizzard's canvas subpage; Questie uses it on this client).
    Pages.other = otherPage()
    if Settings.RegisterCanvasLayoutSubcategory then
        Pages.otherCategory = Settings.RegisterCanvasLayoutSubcategory(root, Pages.other, L.OTHER_TITLE)
    end
    Settings.RegisterAddOnCategory(root)
end

local ready = false

-- Opens Blizzard's Options at a module's page, scrolled to it, or at Gearbox's first page.
function ns.OpenSettings(name)
    if not ready or not Pages.root then return false end
    -- Blizzard's Options can't open in combat: say so, for every button and command that asks.
    if InCombatLockdown() then
        ns.Refuse(L.SETTINGS_NOT_IN_COMBAT)
        return false
    end
    local module = name and ns.Module(name)
    local page = module and Pages.pages[Model.GroupOf(module)] or Pages.root
    local id = page.GetID and page:GetID() or page.ID
    Settings.OpenToCategory(id, module and (Pages.headers[module] or module.title or module.name) or nil)
    return true
end

-- Once per account: say where to find out what ForeverGearbox does. After an update: say so,
-- and where its new options are, if it has any. A copy from before `lastVersion` was kept
-- counts from newSince.
local function greet()
    local db, version = ns.DB(), ns.Version.Mine()
    local last = db.lastVersion or db.newSince
    if not db.welcomed then
        db.welcomed = true
        C_Timer.After(8, function() ns.Kit.WhenQuiet(nil, function() ns.Say(nil, L.WELCOME) end) end)
    elseif type(last) == "string" and ns.Version.Newer(version, last) then
        local text = L.UPDATED
        for _, module in ipairs(ns.Modules()) do
            if Model.NewMark(module) then text = L.UPDATED_NEW end
        end
        C_Timer.After(8, function() ns.Kit.WhenQuiet(nil, function() ns.Say(nil, text:format(version)) end) end)
    end
    db.lastVersion = version
end
Pages.Login = greet

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_LOGIN" then
        greet()
        return
    end
    if name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    build()
    ready = true
end)

SLASH_FOREVERGEARBOX1 = "/fgb"
SLASH_FOREVERGEARBOX2 = "/gearbox"
-- "/fgb profile" (or "perf") is ns.Profile (Core/Diagnostics.lua); anything else opens Options.
-- Everything has loaded once this last file runs: note what loading took.
if ns.loadStarted and debugprofilestop then ns.Kit.NoteStartup("files", debugprofilestop() - ns.loadStarted) end

SlashCmdList.FOREVERGEARBOX = function(text)
    local word = tostring(text or ""):lower():match("^%s*(%a+)")
    if word == "profile" or word == "perf" then return ns.Profile() end
    ns.OpenSettings()
end
