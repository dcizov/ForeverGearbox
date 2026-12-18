-- Error Text: enlarges the red error messages at the top of the screen ("Out of range", "Not
-- enough mana") by restyling UIErrorsFrame: outlined font at the `size` setting, and 800 px wide
-- so long messages fit on one line (the height stays Blizzard's). No events; the frame's original font size, flags and
-- dimensions are captured on first apply and restored on disable.
local _, ns = ...
local L = ns.L

local module = ns.Register("ExtrasErrorText", L.ERRORTEXT_DESC, {
    enabled = true,
    size = 22,
})
if not module then
    return
end

module.title = ns.Title(L.ERRORTEXT_TITLE)
module.category = "interface"

module.options = {
    { key = "size", name = L.ERRORTEXT_SIZE, description = L.ERRORTEXT_SIZE_DESC,
      min = 12, max = 32, step = 1, format = "%d" },
}

function module:IsAvailable()
    return UIErrorsFrame ~= nil
end

local saved -- UIErrorsFrame's stock size, flags, width and height, captured once

local function applyFont()
    local font, size, flags = UIErrorsFrame:GetFont()
    if not saved then
        saved = { size = size, flags = flags, width = UIErrorsFrame:GetWidth(), height = UIErrorsFrame:GetHeight() }
    end
    if font then UIErrorsFrame:SetFont(font, module.db.size, "OUTLINE") end
    -- Wider for the bigger letters; the height stays Blizzard's, so bigger text shows fewer lines
    -- instead of reaching into the raid-warning band below.
    UIErrorsFrame:SetWidth(800)
end

module.OnEnable = applyFont

module.OnDisable = function()
    if not saved then return end
    local font = UIErrorsFrame:GetFont()
    if font then UIErrorsFrame:SetFont(font, saved.size, saved.flags or "") end
    UIErrorsFrame:SetWidth(saved.width)
    UIErrorsFrame:SetHeight(saved.height)
end

module.OnOptionChanged = function()
    if module.enabled then applyFont() end
end
