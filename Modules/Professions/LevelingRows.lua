-- Profession Leveling, the panel's rows (part of the ExtrasSkillUp module): one recycled row frame
-- (ns.LevelingRows.Init) draws every kind of line the panel's list holds, from the description
-- SkillUp.Rows makes (LevelingPanel.lua): header (a category bar that folds), note and compare (a
-- line of text), line and ready (a small line, with a glyph or a check), step and next (a route
-- step), material and thing (an item under a step or a stop), stop (a trip stop), craft (a line
-- with a button) and toggle (a line with a checkbox). Blizzard's own atlases where the client has
-- them (the recipe list's bars, reagent slot frames, the active and hover highlights), flat colors
-- without them. Our frames only.
local _, ns = ...
local SkillUp = ns.SkillUp
local Text = ns.LevelingText
assert(SkillUp and Text, "LevelingRows.lua loads after Leveling.lua and LevelingText.lua (ForeverGearbox.toc)")

local Kit = ns.Kit
local L = ns.L
local SOFT, STOP_ICONS = Text.SOFT, Text.STOP_ICONS
local GOLD = Kit.Colors.gold
local coins, itemQuality, stepFigure, stepIcon, simpleTip =
    SkillUp.Coins, Text.ItemQuality, SkillUp.StepFigure, Text.StepIcon, Text.SimpleTip

local MERCHANT_ICON = 132060  -- a merchant's bag
local NO_ICON = 134400        -- the question mark
local SLOT_FRAMES = { [1] = "Professions-Slot-Frame", [2] = "Professions-Slot-Frame-Green",
    [3] = "Professions-Slot-Frame-Blue", [4] = "Professions-Slot-Frame-Epic", [5] = "Professions-Slot-Frame-Legendary" }

local Rows = {}
ns.LevelingRows = Rows

-- Art -----------------------------------------------------------------------------------------------

local function hasAtlas(name)
    return C_Texture.GetAtlasInfo(name) ~= nil
end
Rows.HasAtlas = hasAtlas

local function setAtlas(texture, name, r, g, b, a)
    if hasAtlas(name) then texture:SetAtlas(name) else texture:SetColorTexture(r, g, b, a) end
end
Rows.SetAtlas = setAtlas

-- A bar from one atlas whose ends keep their shape: left cap, stretched middle, right cap.
local function threeSlice(parent, name, cap)
    local info = C_Texture.GetAtlasInfo(name)
    if not (info and Kit.IsNumber(info.width) and info.width > cap * 2) then return false end
    local file = info.file or info.filename
    local l, r, t, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local edge = (r - l) * cap / info.width
    local function piece(from, to)
        local tex = parent:CreateTexture(nil, "BACKGROUND")
        tex:SetTexture(file)
        tex:SetTexCoord(from, to, t, b)
        return tex
    end
    local left, middle, right = piece(l, l + edge), piece(l + edge, r - edge), piece(r - edge, r)
    left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(cap)
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(cap)
    middle:SetPoint("TOPLEFT", left, "TOPRIGHT"); middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    return true
end

-- An item icon framed as Blizzard's reagent slots frame theirs (ProfessionsButtonTemplate): the
-- slot background, the icon, the quality's slot frame. A thin dark edge without the atlases.
local function frameIcon(owner, icon)
    local edge = owner:CreateTexture(nil, "OVERLAY")
    edge.bg = owner:CreateTexture(nil, "BACKGROUND", nil, 2)
    edge.bg:SetAllPoints(icon)
    if hasAtlas(SLOT_FRAMES[1]) then
        edge.native = true
        edge:SetPoint("TOPLEFT", icon, "TOPLEFT")
        edge:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -1)
        edge:SetAtlas(SLOT_FRAMES[1])
        if hasAtlas("Professions-Slot-bg") then edge.bg:SetAtlas("Professions-Slot-bg") else edge.bg:Hide() end
    else
        edge:SetDrawLayer("BORDER")
        edge:SetPoint("TOPLEFT", icon, "TOPLEFT", -1, 1)
        edge:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -1)
        edge:SetColorTexture(0, 0, 0, 1)
        edge.bg:Hide()
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    return edge
end

-- Building a row's parts (once per row frame) -------------------------------------------------------

-- The category bar: its label, the fold mark (the recipe list's own minus and plus glyphs, a text
-- one without them), its figure and a link at its right after the figure ("2 skipped", which lists
-- them; "Start Trip" on the trip's bar), with its own click; the rest of the bar folds.
local function buildBar(row, w)
    w.bar = CreateFrame("Frame", nil, row)
    w.bar:SetPoint("TOPLEFT", 0, -1)
    w.bar:SetPoint("BOTTOMRIGHT", 0, 3)
    if not threeSlice(w.bar, "common-button-list-collapseexpand", 10) then
        local flat = w.bar:CreateTexture(nil, "BACKGROUND")
        flat:SetAllPoints()
        flat:SetColorTexture(0.3, 0.2, 0.05, 0.6)
    end
    w.label = w.bar:CreateFontString(nil, "OVERLAY", _G.Game15Font_Shadow and "Game15Font_Shadow" or "GameFontNormal")
    w.label:SetPoint("LEFT", 10, 0)
    w.label:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    w.minus = w.bar:CreateTexture(nil, "ARTWORK")
    w.minus:SetSize(13, 4)
    w.minus:SetPoint("RIGHT", -10, 0)
    w.plus = w.bar:CreateTexture(nil, "ARTWORK")
    w.plus:SetSize(13, 13)
    w.plus:SetPoint("RIGHT", -10, 0)
    w.glyphs = hasAtlas("common-button-list-minus") and hasAtlas("common-button-list-plus")
    if w.glyphs then
        w.minus:SetAtlas("common-button-list-minus")
        w.plus:SetAtlas("common-button-list-plus")
    end
    w.fold = w.bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    w.fold:SetPoint("RIGHT", -10, 0)
    w.figure = w.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.figure:SetPoint("RIGHT", -28, 0)
    w.link = CreateFrame("Button", nil, w.bar)
    w.link:SetHeight(16)
    w.link:SetPoint("RIGHT", -28, 0)
    w.link:SetFrameLevel(row:GetFrameLevel() + 5)
    w.link.text = w.link:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    w.link.text:SetPoint("RIGHT")
    w.link:SetScript("OnClick", function(self) if self.data then self.data.click(self) end end)
    w.link:SetScript("OnEnter", function(self)
        self.text:SetTextColor(1, 1, 1)
        if self.data then simpleTip(self, self.data.title, self.data.tip) end
    end)
    w.link:SetScript("OnLeave", function(self)
        local c = self.data and self.data.color or SOFT
        self.text:SetTextColor(c[1], c[2], c[3])
        GameTooltip_Hide()
    end)
end

-- The icon and what sits on it: the active highlight behind the row, the number, the framed icon,
-- the merchant badge and the followed stop's pin on its corner (the right edge stays the figures').
local function buildIcon(row, w)
    w.active = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    w.active:SetAllPoints()
    setAtlas(w.active, "Professions_Recipe_Active", 1, 0.8, 0.2, 0.12)
    w.number = row:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    w.number:SetPoint("LEFT", 6, 0)
    w.number:SetWidth(18)
    w.icon = row:CreateTexture(nil, "ARTWORK")
    w.icon:SetSize(26, 26)
    w.edge = frameIcon(row, w.icon)
    w.badge = row:CreateTexture(nil, "OVERLAY", nil, 2)
    w.badge:SetSize(14, 14)
    w.badge:SetPoint("BOTTOMRIGHT", w.icon, "BOTTOMRIGHT", 3, -3)
    w.badge:SetTexture(MERCHANT_ICON)
    w.pin = row:CreateTexture(nil, "OVERLAY", nil, 3)
    w.pin:SetSize(16, 16)
    w.pin:SetPoint("TOPRIGHT", w.icon, "TOPRIGHT", 6, 6)
    setAtlas(w.pin, "Waypoint-MapPin-Tracked", 1, 0.82, 0, 1)
end

-- The texts: name and sub line, the figure at the right, a two-line note, a small glyph and a check.
local function buildTexts(row, w)
    w.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.name:SetJustifyH("LEFT")
    w.name:SetWordWrap(false)
    w.sub = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    w.sub:SetJustifyH("LEFT")
    w.sub:SetWordWrap(false)
    w.sub:SetTextColor(SOFT[1], SOFT[2], SOFT[3])
    w.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.right:SetJustifyH("RIGHT")
    w.note = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.note:SetPoint("LEFT", 12, 0)
    w.note:SetPoint("RIGHT", -12, 0)
    w.note:SetJustifyH("LEFT")
    w.note:SetWordWrap(true)
    w.note:SetMaxLines(2)
    w.glyph = row:CreateTexture(nil, "ARTWORK")
    w.glyph:SetSize(14, 14)
    w.check = row:CreateTexture(nil, "OVERLAY", nil, 3)
    w.check:SetSize(14, 14)
    setAtlas(w.check, "common-icon-checkmark", 0.25, 0.75, 0.25, 1)
end

-- A button and a checkbox, the hover highlight, and the row's own clicks and tooltip (from its data).
local function buildControls(row, w)
    w.button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    w.button:SetSize(110, 22)
    w.button:SetPoint("RIGHT", -8, 0)
    w.toggle = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    w.toggle:SetSize(22, 22)
    w.hover = row:CreateTexture(nil, "HIGHLIGHT")
    w.hover:SetAllPoints()
    if hasAtlas("Professions_Recipe_Hover") then
        w.hover:SetAtlas("Professions_Recipe_Hover")
        w.hover:SetAlpha(0.5)
    else
        w.hover:SetColorTexture(1, 1, 1, 0.08)
    end
    row:EnableMouse(true)
    if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    row:SetScript("OnMouseUp", function(self, button)
        local d = self.data
        if d and d.click then d.click(button) end
    end)
    row:SetScript("OnEnter", function(self)
        local d = self.data
        if d and d.tip then d.tip(self) end
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

local function build(row)
    local w = {}
    row.gb = w
    buildBar(row, w)
    buildIcon(row, w)
    buildTexts(row, w)
    buildControls(row, w)
    return w
end

-- What each kind shows (each starts from a row with every part hidden) ------------------------------

local ALL = { "bar", "active", "number", "icon", "edge", "badge", "pin", "name", "sub", "right", "note", "glyph",
    "check", "button", "toggle", "hover" }

local function setColor(text, c) text:SetTextColor(c[1], c[2], c[3]) end

local function layIcon(w, indent, size)
    w.icon:ClearAllPoints()
    w.icon:SetPoint("LEFT", indent, 0)
    w.icon:SetSize(size, size)
    w.edge.bg:SetShown(w.edge.native == true)
    w.name:ClearAllPoints()
    w.sub:ClearAllPoints()
    w.right:ClearAllPoints()
    w.right:SetPoint("RIGHT", -8, 0)
end

local function setIcon(w, icon, itemID)
    w.icon:SetTexture(icon or NO_ICON)
    if w.edge.native then
        local q = itemID and itemQuality(itemID)
        w.edge:SetAtlas(SLOT_FRAMES[q or 1] or SLOT_FRAMES[1])
    end
    w.icon:Show(); w.edge:Show()
end

-- Name on top and sub line under it, both beside the icon and left of the figure.
local function twoLines(w)
    w.name:SetPoint("TOPLEFT", w.icon, "TOPRIGHT", 8, -1)
    w.name:SetPoint("RIGHT", w.right, "LEFT", -6, 0)
    w.sub:SetPoint("BOTTOMLEFT", w.icon, "BOTTOMRIGHT", 8, 1)
    w.sub:SetPoint("RIGHT", w.right, "LEFT", -6, 0)
    w.name:Show(); w.sub:Show(); w.right:Show()
end

local show = {}

function show.header(w, d)
    w.bar:Show()
    w.label:SetText(d.label)
    w.figure:SetText(d.figure or "")
    w.figure:ClearAllPoints()
    if d.link then
        w.link.data = d.link
        w.link.text:SetText(d.link.text)
        setColor(w.link.text, d.link.color or SOFT)
        w.link:SetWidth(w.link.text:GetStringWidth() + 2)
        w.link:Show()
        w.figure:SetPoint("RIGHT", w.link, "LEFT", -4, 0)
        if d.figure then w.figure:SetText(d.figure .. " ·") end
    else
        w.link.data = nil
        w.link:Hide()
        w.figure:SetPoint("RIGHT", -28, 0)
    end
    w.minus:SetShown(w.glyphs and not d.closed)
    w.plus:SetShown(w.glyphs and d.closed == true)
    w.fold:SetText(w.glyphs and "" or (d.closed and "+" or "-"))
end

function show.note(w, d)
    w.note:Show()
    w.note:SetMaxLines(d.kind == "compare" and 1 or 2)
    w.note:SetText(d.text)
    setColor(w.note, d.color or SOFT)
end
show.compare = show.note

-- A small line: a check before it (ready) or an icon (line with one).
function show.line(w, d)
    local x = d.indent or 12
    if d.kind == "ready" then
        w.check:ClearAllPoints()
        w.check:SetPoint("LEFT", x, 0)
        w.check:Show()
        x = x + 18
    elseif d.icon then
        w.glyph:ClearAllPoints()
        w.glyph:SetPoint("LEFT", x, 0)
        w.glyph:SetTexture(d.icon)
        w.glyph:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        w.glyph:Show()
        x = x + 20
    end
    w.name:ClearAllPoints()
    w.name:SetPoint("LEFT", x, 0)
    w.name:SetPoint("RIGHT", -8, 0)
    w.name:SetFontObject("GameFontNormalSmall")
    w.name:SetText(d.text)
    setColor(w.name, d.color or SOFT)
    w.name:Show()
end
show.ready = show.line

function show.step(w, d)
    local next = d.kind == "next"
    w.name:SetFontObject(next and "GameFontHighlight" or "GameFontHighlightSmall")
    layIcon(w, 8, next and 30 or 26)
    setIcon(w, stepIcon(d.step), d.step.recipe and d.step.recipe.output)
    local title, sub = SkillUp.StepText(d.step)
    local figure, color = stepFigure(d.step)
    w.name:SetText(title); w.sub:SetText(sub); w.right:SetText(figure)
    setColor(w.right, color)
    twoLines(w)
    if next then w.active:Show() end
end
show.next = show.step

function show.material(w, d)
    w.name:SetFontObject("GameFontHighlightSmall")
    layIcon(w, 40, 18) -- under the step's or the stop's name
    setIcon(w, d.icon, d.itemID)
    w.badge:SetShown(d.merchant == true)
    w.badge:SetAlpha(d.merchantUsed and 1 or 0.4)
    w.badge:SetDesaturated(not d.merchantUsed)
    w.name:SetPoint("LEFT", w.icon, "RIGHT", 6, 0)
    w.name:SetPoint("RIGHT", w.right, "LEFT", -6, 0)
    w.name:SetText(d.text)
    w.right:SetText(d.right or "")
    if d.rightColor then setColor(w.right, d.rightColor) end
    w.name:Show(); w.right:Show()
end
show.thing = show.material

function show.stop(w, d)
    local stop = d.stop
    w.name:SetFontObject("GameFontHighlightSmall")
    layIcon(w, 8, 26) -- stops are in the order to walk them; no numbers
    setIcon(w, STOP_ICONS[stop.kind] or MERCHANT_ICON)
    local doneNow = SkillUp.StopDone(stop)
    local title = SkillUp.StopTitle(stop)
    w.name:SetText(doneNow and ("|cff808080" .. title .. "|r") or title)
    local where = Text.StopWhere(stop)
    if not stop.place then
        where = (stop.kind == "mail" and L.SKILLUP_MAIL_SUB) or (stop.kind == "bank" and L.SKILLUP_BANK_SUB) or L.SKILLUP_NO_PIN
    end
    w.sub:SetText(where)
    -- A stop's total only when it adds up more than one thing (else it repeats the line under it).
    local several = #(stop.things or {}) > 1
    w.right:SetText(several and stop.cost and stop.cost > 0 and coins(stop.cost) or "")
    twoLines(w)
    if SkillUp.Following(stop) then w.pin:Show(); w.active:Show() end
    if doneNow then
        w.check:ClearAllPoints()
        w.check:SetPoint("BOTTOMRIGHT", w.icon, "BOTTOMRIGHT", 4, -4)
        w.check:Show()
    end
end

function show.craft(w, d)
    w.button:Show()
    w.button:SetText(d.button)
    w.button:SetEnabled(d.enabled ~= false)
    w.button:SetScript("OnClick", function(...) if d.onButton then d.onButton(...) end end)
    if d.buttonTip then
        w.button:SetScript("OnEnter", function(b) simpleTip(b, d.button, d.buttonTip) end)
        w.button:SetScript("OnLeave", GameTooltip_Hide)
    end
    w.name:ClearAllPoints()
    w.name:SetPoint("LEFT", 40, 0)
    w.name:SetPoint("RIGHT", w.button, "LEFT", -6, 0)
    w.name:SetFontObject("GameFontNormalSmall")
    setColor(w.name, SOFT)
    w.name:SetText(d.text or "")
    w.name:Show()
end

function show.toggle(w, d)
    w.toggle:ClearAllPoints()
    w.toggle:SetPoint("LEFT", 30, 0)
    w.toggle:SetChecked(d.checked)
    w.toggle:SetScript("OnClick", function(b) d.onToggle(b:GetChecked() and true or false) end)
    w.toggle:Show()
    w.name:ClearAllPoints()
    w.name:SetPoint("LEFT", w.toggle, "RIGHT", 2, 0)
    w.name:SetFontObject("GameFontHighlightSmall")
    w.name:SetText(d.text)
    w.name:Show()
end

-- Puts everything a recycled row showed away, then draws d (one of SkillUp.Rows' descriptions).
local function reset(w)
    for _, key in ipairs(ALL) do w[key]:Hide() end
    w.edge.bg:Hide() -- the slot background, shown by layIcon: a recycled row keeps none
    w.right:SetTextColor(1, 1, 1)
    w.name:SetTextColor(1, 1, 1)
    w.button:SetScript("OnClick", nil)
    w.button:SetScript("OnEnter", nil)
    w.button:SetScript("OnLeave", nil)
    w.toggle:SetScript("OnClick", nil)
end

---Draws one list row (the ScrollBox's initializer).
---@param row table the row frame
---@param d table what to draw: d.kind picks the look; click, tip and plain apply to all kinds but header
function Rows.Init(row, d)
    local w = row.gb or build(row)
    row.data = d
    reset(w)
    if d.kind ~= "header" and (d.click or (d.tip and not d.plain)) then w.hover:Show() end -- plain: a tooltip, no highlight
    local draw = show[d.kind]
    if draw then draw(w, d) end
end
