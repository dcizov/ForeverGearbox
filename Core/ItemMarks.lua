-- Kit.NewItemMarks(test, module, look): a small icon on item buttons whose item passes
-- test(link, place). Places: "bags" (Blizzard's bag windows) and "merchant" (the merchant's items).
-- `look` is { atlas } or { texture }, with an optional color { r, g, b }, `crop` (trim an
-- Interface\Icons picture's border), `gray` (desaturated) and `corner` ("TOPLEFT", the default, or
-- "TOPRIGHT"). `test` may return a look table instead of true, for a mark that differs per item
-- (its corner stays the set's); a look's `draw(texture, overlay)` sets the art itself.
--
-- The marks are textures in frames of our own, laid over the buttons; nothing is written onto
-- Blizzard's buttons. Bag windows are followed through a hook on each one's UpdateItems, the
-- merchant through MerchantFrame_UpdateMerchantInfo (both hooksecurefunc). Made once while the
-- module's file loads; Enable from OnEnable. The marks come off when the module turns off.
--
-- Returns { Enable, Disable, Refresh }; Refresh after what `test` answers changed.
local _, ns = ...
local Kit = ns.Kit

local SIZE, PADDING = 14, 1

-- Every set of marks, so one hook per Blizzard function serves them all.
local sets = {}
local hookedBags = setmetatable({}, { __mode = "k" })
local merchantHooked = false

local function bagLink(button)
    local bag, slot = button:GetBagID(), button:GetID()
    return C_Container.GetContainerItemLink(bag, slot)
end

local function markBagFrame(set, frame)
    if not (frame.EnumerateValidItems and frame:IsShown()) then return end
    for _, button in frame:EnumerateValidItems() do
        local link = bagLink(button)
        set.Mark(button, link and set.test(link, "bags"))
    end
end

local function markMerchant(set)
    if not (MerchantFrame and MerchantFrame:IsShown() and GetMerchantNumItems and GetMerchantItemLink) then return end
    local perPage = MERCHANT_ITEMS_PER_PAGE or 10
    local page = MerchantFrame.page or 1
    local count = GetMerchantNumItems()
    for i = 1, perPage do
        local button = _G["MerchantItem" .. i .. "ItemButton"]
        if button then
            local index = (page - 1) * perPage + i
            local link = index <= count and GetMerchantItemLink(index) or nil
            -- The buyback tab reuses these buttons; marks are for the merchant's own items.
            local selling = MerchantFrame.selectedTab == nil or MerchantFrame.selectedTab == 1
            set.Mark(button, selling and link and set.test(link, "merchant"))
        end
    end
end

local function eachActive(fn)
    for _, set in ipairs(sets) do
        if set.active then Kit.Call(fn, set) end
    end
end

local function hookBags()
    if not ContainerFrameUtil_EnumerateContainerFrames then return end
    for _, frame in ContainerFrameUtil_EnumerateContainerFrames() do
        if not hookedBags[frame] and frame.UpdateItems then
            hookedBags[frame] = true
            hooksecurefunc(frame, "UpdateItems", function(self)
                eachActive(function(set) markBagFrame(set, self) end)
            end)
        end
    end
end

local function hookMerchant()
    if merchantHooked or not MerchantFrame_UpdateMerchantInfo then return end
    merchantHooked = true
    hooksecurefunc("MerchantFrame_UpdateMerchantInfo", function()
        eachActive(markMerchant)
    end)
end

function Kit.NewItemMarks(test, module, look)
    assert(type(test) == "function" and type(module) == "table" and type(look) == "table",
        "Kit.NewItemMarks(test, module, look)")
    local overlays = setmetatable({}, { __mode = "k" }) -- button -> our frame
    local set = { test = test, active = false }

    local function draw(mark, shown, overlay)
        if shown.draw then return shown.draw(mark, overlay) end
        if shown.atlas then mark:SetAtlas(shown.atlas) else mark:SetTexture(shown.texture) end
        if shown.crop then mark:SetTexCoord(5 / 64, 59 / 64, 5 / 64, 59 / 64) else mark:SetTexCoord(0, 1, 0, 1) end
        mark:SetDesaturated(shown.gray and true or false)
        local c = shown.color
        if c then mark:SetVertexColor(c[1], c[2], c[3]) else mark:SetVertexColor(1, 1, 1) end
    end

    function set.Mark(button, on)
        local overlay = overlays[button]
        if not on then
            if overlay then overlay:Hide() end
            return
        end
        if not overlay then
            overlay = CreateFrame("Frame", nil, button)
            overlay:SetAllPoints(button)
            overlay:SetFrameLevel(button:GetFrameLevel() + 3)
            local mark = overlay:CreateTexture(nil, "OVERLAY")
            mark:SetSize(SIZE, SIZE)
            if look.corner == "TOPRIGHT" then
                mark:SetPoint("TOPRIGHT", -PADDING, -PADDING)
            else
                mark:SetPoint("TOPLEFT", PADDING, -PADDING)
            end
            overlay.mark = mark
            overlays[button] = overlay
            draw(mark, look, overlay)
        end
        -- A look of its own for this item; the set's look again when the test just says true.
        if type(on) == "table" then
            draw(overlay.mark, on, overlay)
            overlay.custom = true
        elseif overlay.custom then
            draw(overlay.mark, look, overlay)
            overlay.custom = nil
        end
        overlay:Show()
    end

    local function hideAll()
        for _, overlay in pairs(overlays) do overlay:Hide() end
    end

    local function refresh()
        if not set.active then return end
        if ContainerFrameUtil_EnumerateContainerFrames then
            for _, frame in ContainerFrameUtil_EnumerateContainerFrames() do markBagFrame(set, frame) end
        end
        markMerchant(set)
    end

    -- A merchant's links arrive after its items load; look again once they have.
    local refreshSoon = Kit.Coalesce(refresh, 0.5, module)

    sets[#sets + 1] = set
    ns.OnModuleStop(module, function()
        set.active = false
        hideAll()
    end)

    return {
        Enable = function()
            if not module.enabled then return false end
            set.active = true
            hookBags()
            hookMerchant()
            module:On("GET_ITEM_INFO_RECEIVED", function()
                if MerchantFrame and MerchantFrame:IsShown() then refreshSoon() end
            end)
            module:On("BAG_UPDATE_DELAYED", hookBags) -- bag windows made after login
            refresh()
            return true
        end,
        Disable = function()
            set.active = false
            hideAll()
        end,
        Refresh = function()
            refresh()
        end,
    }
end
