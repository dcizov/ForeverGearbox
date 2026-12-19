-- ForeverGearbox's settings, in Blizzard's own Options window (Esc > Options > AddOns), built
-- from Core/Settings.lua's model with Blizzard's Settings API:
--
--   AddOns
--     ForeverGearbox        a canvas page: what ForeverGearbox is in a line, and the chat commands
--       Automation          one page per group: Show Advanced Options, each module a section
--       Character           header, its description as a visible text row (Core/SettingsText.xml),
--       ...                 "Enable <module>", then its options and buttons
--       Other Addons        a canvas page: the addons it works with (Core/OtherAddons.lua: icon,
--                           name, whether installed, what ForeverGearbox leaves to it)
--
-- Every value is a proxy setting read and written through the model (Model.Get/Set, so Host's
-- ns.SetOption; ns.SetEnabled for a module's on/off). An option sits under the option it `requires`
-- (or the module's Enable) and is greyed out while Model.RowUsable says no; advanced options and
-- ones whose `shown()` says no are hidden (Model.RowShown); Blizzard re-checks both whenever a
-- setting changes. Notices (another addon doing the job) are in the
-- Enable checkbox's tooltip. Blizzard's own Defaults button and search cover what our window did.
-- A change made in combat is applied when combat ends. Only Blizzard's API is called; no Blizzard frame or table is touched.
--
--   ns.OpenSettings(name)   opens Options at the module's page (or Gearbox's first page); false in
--                           combat
--   ns.SettingsPages        for the checks: root, pages (group key -> category), settings (variable
--                           -> setting), inits[module][key], about (the first page's frame), other
--                           (the Other Addons page's frame: its Refresh(), and addons: one entry
--                           frame per other addon)
local ADDON, ns = ...
local L = ns.L
local Model = ns.SettingsModel

local Pages = { pages = {}, settings = {}, inits = {}, colors = {} }
ns.SettingsPages = Pages

local NOTICE = "|cffff9933%s|r"

-- A change made in combat waits for combat to end (modules own secure frames), and says so once.
local told = false
local function apply(fn)
    if InCombatLockdown() and not told then
        told = true
        ns.Say(nil, L.SETTINGS_AFTER_COMBAT)
    end
    ns.Kit.AfterCombat(function()
        told = false
        fn()
    end)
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
        function() return Model.ModuleOn(module) end,
        function(value) apply(function() ns.SetEnabled(module, value and true or false) end) end)
    Pages.settings[var] = setting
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
        function() return Model.Get(module, row) end,
        function(value) apply(function()
            Model.Set(module, row, value)
            -- An option can change the colors shown (Threat Plates' palette): show them again.
            for _, color in ipairs(Pages.colors[module] or {}) do
                if color.NotifyUpdate then color:NotifyUpdate() end
            end
        end) end)
    Pages.settings[var] = setting
    return setting
end

-- One row of a module on `category`: an option's control or an action's button. nil for rows that
-- have no place here (description, notices).
local function addRow(category, module, row, parents)
    local option, action = row.option, row.action
    local init
    if option then
        local title = option.name or option.key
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
                apply(function()
                    local ok, err = pcall(action.fn)
                    if not ok then geterrorhandler()(err) end
                end)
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
            function() return "FF" .. row.get() end,
            function(value) apply(function() row.set(tostring(value):sub(-6):upper()) end) end)
        Pages.settings[var] = setting
        Pages.colors[module] = Pages.colors[module] or {}
        table.insert(Pages.colors[module], setting)
    end
    local init = Settings.CreateColorSwatch(category, setting, row.description)
    if init and init.SetParentInitializer and parents.enabled then
        init:SetParentInitializer(parents.enabled, function() return Model.ModuleOn(module) end)
    end
    if init and init.AddShownPredicate and row.advanced then
        init:AddShownPredicate(function() return Model.ShowAdvanced() end)
    end
    return init
end

-- Visible text on a vertical page: our template (Core/SettingsText.xml), as tall as the text wraps.
ForeverGearboxSettingsTextMixin = {}
function ForeverGearboxSettingsTextMixin:Init(initializer)
    local data = initializer.GetData and initializer:GetData() or initializer.data or {}
    self.Text:SetText(data.text or "")
end

local TEXT_WIDTH = 560 -- the text's width on a page (the list is ~620 wide, less the indents)
local measure
local function textHeight(words)
    if not measure then
        local holder = CreateFrame("Frame")
        holder:Hide()
        measure = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        measure:SetWidth(TEXT_WIDTH)
    end
    measure:SetText(words)
    local h = measure.GetStringHeight and measure:GetStringHeight() or 12
    return math.max(12, type(h) == "number" and h or 12)
end

local function addText(category, words)
    if not (Settings.CreateElementInitializer and words and words ~= "") then return nil end
    local init = Settings.CreateElementInitializer("ForeverGearboxSettingsTextTemplate", { name = words, text = words })
    local extent = textHeight(words) + 10
    init.GetExtent = function() return extent end
    return addElement(category, init)
end
Pages.AddText = addText

local function addModule(category, module)
    local title = module.title or module.name
    addElement(category, CreateSettingsListSectionHeaderInitializer(title, module.description))
    Pages.descriptions = Pages.descriptions or {}
    Pages.descriptions[module] = addText(category, module.description)
    local parents = {}
    parents.enabled = Settings.CreateCheckbox(category, enableSetting(module, category), moduleTooltip(module))
    for _, row in ipairs(Model.Rows(module)) do addRow(category, module, row, parents) end
    for _, row in ipairs(module.colorRows or {}) do addColor(category, module, row, parents) end
    Pages.inits[module] = parents
end

local function advancedSetting(category)
    if Pages.advanced then return Pages.advanced end
    Pages.advanced = Settings.RegisterProxySetting(category, "ForeverGearbox_advanced", Settings.VarType.Boolean,
        L.SETTINGS_ADVANCED, false, Model.ShowAdvanced, function(value) Model.SetShowAdvanced(value) end)
    Pages.settings.ForeverGearbox_advanced = Pages.advanced
    return Pages.advanced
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
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Options_HorizontalDivider") then
        local divider = page:CreateTexture(nil, "ARTWORK")
        divider:SetAtlas("Options_HorizontalDivider", true)
        divider:SetPoint("TOP", 0, -50)
    end
    return page
end

-- The first page: one line on what ForeverGearbox is, then the chat commands. What each feature does
-- is on its group's page, under its heading.
local function aboutPage()
    local page = canvas(L.ADDON_TITLE)
    local WIDTH = 560
    local intro = text(page, "GameFontHighlight", WIDTH)
    intro:SetPoint("TOPLEFT", 37, -70)
    intro:SetText(L.SETTINGS_PANEL_TEXT)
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

-- Other Addons, a page of its own after the groups (Core/OtherAddons.lua): each addon its icon, name,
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
        Settings.CreateCheckbox(page, advancedSetting(page), L.SETTINGS_ADVANCED_DESC)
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
    if not ready or InCombatLockdown() or not Pages.root then return false end
    local module = name and ns.Module(name)
    local page = module and Pages.pages[Model.GroupOf(module)] or Pages.root
    local id = page.GetID and page:GetID() or page.ID
    Settings.OpenToCategory(id, module and (module.title or module.name) or nil)
    return true
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_LOGIN" then
        -- Once per account: say where to find out what ForeverGearbox does.
        local db = ns.DB()
        if not db.welcomed then
            db.welcomed = true
            C_Timer.After(8, function() ns.Say(nil, L.WELCOME) end)
        end
        return
    end
    if name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    build()
    ready = true
end)

SLASH_FOREVERGEARBOX1 = "/fgb"
SLASH_FOREVERGEARBOX2 = "/gearbox"
-- "/fgb profile" (or "perf"): start timing every module's events, hooks and timers; again: what
-- they cost, slowest first, with the slowest frame we made and how many frames we kept over 5 ms.
-- Both times it lists what starting up cost (loading the files, each module's OnEnable), noted at
-- every login and /reload, when no profile can be running yet.
local PERF_SHOWN, STARTUP_SHOWN = 10, 6
local function startupLine()
    local list = ns.Kit.Startup()
    if #list == 0 then return end
    local parts = {}
    for i = 1, math.min(STARTUP_SHOWN, #list) do
        local e = list[i]
        parts[i] = L.PERF_STARTUP_PART:format(e[1] == "files" and L.PERF_STARTUP_FILES or e[1], e[2])
    end
    ns.Say(nil, L.PERF_STARTUP:format(table.concat(parts, ", ")))
end

local function perf()
    return ns.Profile()
end
-- Also the Troubleshooting Log page's Profile button.
function ns.Profile()
    local Kit = ns.Kit
    if not Kit.PerfOn() then
        Kit.PerfStart()
        ns.Say(nil, L.PERF_TIMING_ON)
        startupLine()
        return
    end
    local seconds = math.floor(GetTime() - (Kit.perfStarted or GetTime()) + 0.5)
    local list, sum = Kit.PerfStop()
    Kit.LogResume() -- the Troubleshooting Log keeps timing
    if #list == 0 then
        ns.Say(nil, L.PERF_TIMING_NONE:format(seconds))
    else
        local worst = sum.worst
        ns.Say(nil, L.PERF_TIMING_RESULT:format(seconds, worst and worst.ms or 0, worst and worst.key or "-", sum.slowFrames))
    end
    for i = 1, math.min(PERF_SHOWN, #list) do
        local e = list[i]
        ns.Say(nil, L.PERF_TIMING_LINE:format(e[1], e[4], e[2], e[3], e[5]))
    end
    startupLine()
end
ns.PerfCommand = perf -- for the checks

-- Everything has loaded once this last file runs: note what loading took.
if ns.loadStarted and debugprofilestop then ns.Kit.NoteStartup("files", debugprofilestop() - ns.loadStarted) end

SlashCmdList.FOREVERGEARBOX = function(text)
    local word = tostring(text or ""):lower():match("^%s*(%a+)")
    if word == "profile" or word == "perf" then return perf() end
    if not ns.OpenSettings() then ns.Refuse(L.SETTINGS_NOT_IN_COMBAT) end
end
