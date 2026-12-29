-- Kit.NewItemMarks(module, test, texture): a small icon in the corner of the merchant's item buttons
-- whose item passes test(link).
--
-- The marks are textures in frames of our own, laid over the buttons; nothing is written onto
-- Blizzard's buttons. The merchant window is followed through MerchantFrame_UpdateMerchantInfo and, for
-- its buyback tab, MerchantFrame_UpdateBuybackInfo (hooksecurefunc). Made once while the module's file loads; Enable from OnEnable. The marks come
-- off when the module turns off.
--
-- Returns { Enable, Refresh }; Refresh after what `test` answers changed.
local _, ns = ...
local Kit = ns.Kit

local SIZE, PADDING = 14, 1

function Kit.NewItemMarks(module, test, texture)
    assert(type(module) == "table" and type(test) == "function" and type(texture) == "string",
        "Kit.NewItemMarks(module, test, texture)")
    local overlays = setmetatable({}, { __mode = "k" }) -- button -> our frame

    local function mark(button, on)
        local overlay = overlays[button]
        if not on then
            if overlay then overlay:Hide() end
            return
        end
        if not overlay then
            overlay = CreateFrame("Frame", nil, button)
            overlay:SetAllPoints(button)
            overlay:SetFrameLevel(button:GetFrameLevel() + 3)
            local icon = overlay:CreateTexture(nil, "OVERLAY")
            icon:SetSize(SIZE, SIZE)
            icon:SetPoint("TOPLEFT", PADDING, -PADDING)
            icon:SetTexture(texture)
            overlays[button] = overlay
        end
        overlay:Show()
    end

    local function refresh()
        if not (module.enabled and MerchantFrame:IsShown()) then return end
        local perPage = MERCHANT_ITEMS_PER_PAGE
        local page = MerchantFrame.page or 1
        local count = GetMerchantNumItems()
        -- The buyback tab reuses these buttons; marks are for the merchant's own items.
        local selling = MerchantFrame.selectedTab == nil or MerchantFrame.selectedTab == 1
        for i = 1, perPage do
            local button = _G["MerchantItem" .. i .. "ItemButton"]
            if button then
                local index = (page - 1) * perPage + i
                local link = selling and index <= count and GetMerchantItemLink(index)
                mark(button, link and test(link))
            end
        end
    end

    -- A merchant's links arrive after its items load; look again once they have.
    local refreshSoon = Kit.Coalesce(module, 0.5, refresh)

    ns.OnModuleStop(module, function()
        for _, overlay in pairs(overlays) do overlay:Hide() end
    end)

    return {
        Enable = function()
            module:Hook("MerchantFrame_UpdateMerchantInfo", refresh)
            module:Hook("MerchantFrame_UpdateBuybackInfo", refresh)
            module:On("GET_ITEM_INFO_RECEIVED", function()
                if MerchantFrame:IsShown() then refreshSoon() end
            end)
            refresh()
        end,
        Refresh = refresh,
    }
end
