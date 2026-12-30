-- AwesomeGuildStore integration: a deal range filter and a "deal percent" sort order.
--
-- Ported from Master Merchant's AGS_Integration (DealFilter.lua, DealFilterFragment.lua,
-- SortOrderDealPercent.lua; BSD-3-Clause, see LICENSES/), using our deal rating instead of MM's.
-- AwesomeGuildStore reserves the filter ids MASTER_MERCHANT_DEAL_FILTER (101) and sort order id 100
-- for this; Master Merchant is no longer installed, so we take them over.

local AT = AdvancedTrader

local SUPPORTED_AGS_API = 4
local DEAL_PERCENT_SORT_ORDER = 100

-- The filter's steps count from 1, so each is the deal level + 1.
local DEAL_STEPS = {}
for deal = AT.DEAL_OVERPRICED, AT.DEAL_BUYIT do
    local level = AT.DEAL_LEVELS[deal]
    DEAL_STEPS[deal + 1] = { id = deal + 1, label = level.name, icon = level.icon }
end

local function GetResultDeal(result)
    local itemLink = GetTradingHouseSearchResultItemLink(result.itemUniqueId)
    return AT.GetDealInformation(itemLink, result.purchasePrice, result.stackCount)
end

local function CreateDealFilterClass(AGS)
    local FilterBase = AGS.class.FilterBase
    local ValueRangeFilterBase = AGS.class.ValueRangeFilterBase
    local FILTER_ID = AGS:GetFilterIds()

    local DealFilter = ValueRangeFilterBase:Subclass()

    function DealFilter:New(...)
        return ValueRangeFilterBase.New(self, ...)
    end

    function DealFilter:Initialize()
        ValueRangeFilterBase.Initialize(self, FILTER_ID.MASTER_MERCHANT_DEAL_FILTER, FilterBase.GROUP_SERVER, {
            label = "Deal Range",
            min = 1,
            max = #DEAL_STEPS,
            steps = DEAL_STEPS,
        })
    end

    function DealFilter:CanFilter(subcategory)
        return true
    end

    -- Results without a price are hidden while the filter is in use, as Master Merchant's filter did.
    function DealFilter:FilterLocalResult(result)
        local deal = GetResultDeal(result)
        if deal == AT.DEAL_DONT_SHOW then return false end
        local step = deal + 1
        return step >= self.localMin and step <= self.localMax
    end

    function DealFilter:GetTooltipText(min, max)
        if min ~= self.config.min or max ~= self.config.max then
            local out = {}
            for id = min, max do
                out[#out + 1] = DEAL_STEPS[id].label
            end
            return table.concat(out, ", ")
        end
        return ""
    end

    return DealFilter
end

local function CreateDealFilterFragmentClass(AGS)
    local ValueRangeFilterFragmentBase = AGS.class.ValueRangeFilterFragmentBase
    local SimpleIconButton = AGS.class.SimpleIconButton

    local BUTTON_SIZE = 36
    local BUTTON_OFFSET_X = -6
    local BUTTON_OFFSET_Y = 2
    local BUTTON_OVER_ICON = "AwesomeGuildStore/images/qualitybuttons/over.dds"

    local DealFilterFragment = ValueRangeFilterFragmentBase:Subclass()

    function DealFilterFragment:New(...)
        return ValueRangeFilterFragmentBase.New(self, ...)
    end

    function DealFilterFragment:Initialize(filterId)
        ValueRangeFilterFragmentBase.Initialize(self, filterId)

        local filter = self.filter
        local container = self:GetContainer()
        local config = filter:GetConfig()
        self.steps = config.steps

        -- Left click: only this level (shift: from this level up). Right click: up to this level.
        local function SetMinDeal(button, ctrl, alt, shift)
            local _, max = filter:GetValues()
            if not shift then max = button.value end
            filter:SetValues(button.value, max)
        end

        local function SetMaxDeal(button, ctrl, alt, shift)
            local min = filter:GetValues()
            if not shift then min = button.value end
            filter:SetValues(min, button.value)
        end

        local buttons = {}
        local width = container:GetWidth() - BUTTON_OFFSET_X * 2
        local valueCount = #config.steps
        local spacing = width / valueCount
        for i = 1, valueCount do
            local button = self:CreateButton(container, i, config.steps[i])
            button:SetAnchor(TOP, self.slider.control, BOTTOM, 0, BUTTON_OFFSET_Y, ANCHOR_CONSTRAINS_Y)
            button:SetAnchor(CENTER, container, LEFT, BUTTON_OFFSET_X + spacing * (i - 0.5), 0, ANCHOR_CONSTRAINS_X)
            button:SetClickHandler(MOUSE_BUTTON_INDEX_LEFT, SetMinDeal)
            button:SetClickHandler(MOUSE_BUTTON_INDEX_RIGHT, SetMaxDeal)
            buttons[#buttons + 1] = button
        end
        self.buttons = buttons
    end

    function DealFilterFragment:ToNearestValue(value)
        return self.steps[value].id
    end

    function DealFilterFragment:CreateButton(container, i, data)
        local control = CreateControl("$(parent)AdvancedTraderDealButton" .. i, container, CT_BUTTON)
        local button = SimpleIconButton:New(control)
        button:SetClickSound(SOUNDS.DEFAULT_CLICK)
        button:SetSize(BUTTON_SIZE)
        button:SetTooltipText(data.label)
        button:SetTextureTemplate(data.icon)
        button:SetMouseOverTexture(BUTTON_OVER_ICON)
        button.value = data.id
        return button
    end

    function DealFilterFragment:SetEnabled(enabled)
        ValueRangeFilterFragmentBase.SetEnabled(self, enabled)
        for i = 1, #self.buttons do
            self.buttons[i]:SetEnabled(enabled)
        end
    end

    return DealFilterFragment
end

local function CreateDealSortOrderClass(AGS)
    local SortOrderBase = AGS.class.SortOrderBase
    local SortOrderDealPercent = SortOrderBase:Subclass()

    function SortOrderDealPercent:New(...)
        return SortOrderBase.New(self, ...)
    end

    function SortOrderDealPercent:Initialize()
        SortOrderBase.Initialize(self, DEAL_PERCENT_SORT_ORDER, "Deal Percent", function(a, b)
            local _, marginA = GetResultDeal(a)
            local _, marginB = GetResultDeal(b)
            marginA = marginA or 0.0001
            marginB = marginB or 0.0001
            if marginA == marginB then return 0 end
            return marginA < marginB and 1 or -1
        end)
        -- The sort direction button flips this order.
        self.useLocalDirection = true
    end

    return SortOrderDealPercent
end

function AT.InitializeAGS()
    local AGS = AwesomeGuildStore
    if not AGS or not AGS.GetAPIVersion or AGS.GetAPIVersion() ~= SUPPORTED_AGS_API then return false end
    if IsConsoleUI() then return false end

    local DealFilter = CreateDealFilterClass(AGS)
    local DealFilterFragment = CreateDealFilterFragmentClass(AGS)
    local SortOrderDealPercent = CreateDealSortOrderClass(AGS)
    local FILTER_ID = AGS:GetFilterIds()

    AGS:RegisterCallback(AGS.callback.AFTER_FILTER_SETUP, function()
        AGS:RegisterSortOrder(SortOrderDealPercent:New())
        AGS:RegisterFilter(DealFilter:New())
        AGS:RegisterFilterFragment(DealFilterFragment:New(FILTER_ID.MASTER_MERCHANT_DEAL_FILTER))
    end)
    return true
end
