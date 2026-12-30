-- Deal rating for guild trader search results.
--
-- The rating tiers are Master Merchant's DealCalculator (MasterMerchant_DealCalc.lua, BSD-3-Clause,
-- see LICENSES/), with our reference price in place of MM's own sales average. The label on
-- each result row follows MM's AddBuyingAdvice hook on TRADING_HOUSE.searchResultsList.

local AT = AdvancedTrader

-- What each level is called and looks like, in our own store window and in AwesomeGuildStore's filter. The icons
-- have several states: "up", "down" and so on.
AT.DEAL_LEVELS = {
    [AT.DEAL_OVERPRICED] = { name = "Overpriced", icon = "AdvancedTrader/images/deal/overpriced_%s.dds" },
    [AT.DEAL_OKAY] = { name = "Okay", icon = "AdvancedTrader/images/deal/normal_%s.dds" },
    [AT.DEAL_REASONABLE] = { name = "Reasonable", icon = "AdvancedTrader/images/deal/magic_%s.dds" },
    [AT.DEAL_GOOD] = { name = "Good", icon = "AdvancedTrader/images/deal/arcane_%s.dds" },
    [AT.DEAL_GREAT] = { name = "Great", icon = "AdvancedTrader/images/deal/artifact_%s.dds" },
    [AT.DEAL_BUYIT] = { name = "Buy it!", icon = "AdvancedTrader/images/deal/legendary_%s.dds" },
}

-- { margin, profit, deal }: the first line whose margin and profit are both reached decides. The less is known
-- about a price, the more it takes.
local ANY = -math.huge
local MANY_SALES, SOME_SALES = 15, 5 -- more than this
local TIERS_MANY_SALES = {
    { 85, ANY, AT.DEAL_BUYIT }, { 65, 1000, AT.DEAL_BUYIT }, { 50, 3000, AT.DEAL_BUYIT },
    { 50, 500, AT.DEAL_GREAT }, { 35, 3000, AT.DEAL_GREAT },
    { 35, 100, AT.DEAL_GOOD }, { 20, ANY, AT.DEAL_REASONABLE }, { -2.5, ANY, AT.DEAL_OKAY },
}
local TIERS_SOME_SALES = {
    { 85, ANY, AT.DEAL_BUYIT }, { 80, 1000, AT.DEAL_BUYIT }, { 65, 3000, AT.DEAL_BUYIT },
    { 65, 500, AT.DEAL_GREAT }, { 50, 3000, AT.DEAL_GREAT },
    { 50, 100, AT.DEAL_GOOD }, { 30, ANY, AT.DEAL_REASONABLE }, { -5, ANY, AT.DEAL_OKAY },
}
local TIERS_FEW_SALES = {
    { 90, 1000, AT.DEAL_BUYIT }, { 75, 500, AT.DEAL_GREAT },
    { 60, 100, AT.DEAL_GOOD }, { 30, ANY, AT.DEAL_REASONABLE }, { -7.5, ANY, AT.DEAL_OKAY },
}

local function Rate(margin, profit, salesCount)
    local tiers = salesCount > MANY_SALES and TIERS_MANY_SALES or salesCount > SOME_SALES and TIERS_SOME_SALES
        or TIERS_FEW_SALES
    for _, tier in ipairs(tiers) do
        if margin >= tier[1] and profit >= tier[2] then return tier[3] end
    end
    return AT.DEAL_OVERPRICED
end

-- Returns deal level (AT.DEAL_*), margin and profit; DEAL_DONT_SHOW with nils when there's no price. Margin is how
-- far below the reference price the listing is, in percent of the reference price; profit is what you'd make
-- reselling the stack at the reference price.
function AT.GetDealInformation(itemLink, purchasePrice, stackCount)
    if not itemLink or itemLink == "" or not purchasePrice or not stackCount or stackCount <= 0 then
        return AT.DEAL_DONT_SHOW, nil, nil
    end
    local referencePrice, salesCount = AT.GetReferencePrice(itemLink)
    if not referencePrice then return AT.DEAL_DONT_SHOW, nil, nil end
    local difference = referencePrice - purchasePrice / stackCount
    local margin, profit = difference / referencePrice * 100, difference * stackCount
    return Rate(margin, profit, salesCount or 0), margin, profit
end

local dealColors = {}

local function InitializeColors()
    for level = AT.DEAL_OKAY, AT.DEAL_BUYIT do
        dealColors[level] = ZO_ColorDef.FromInterfaceColor(INTERFACE_COLOR_TYPE_ITEM_QUALITY_COLORS, level)
    end
    dealColors[AT.DEAL_OVERPRICED] = ZO_ColorDef:New(0.98, 0.01, 0.01, 1)
end

function AT.GetDealColor(deal)
    return dealColors[deal]
end

AT.GOLD_ICON = " |t16:16:EsoUI/Art/currency/currency_gold.dds|t"

function AT.FormatDeal(margin, profit)
    if AT.sv.showProfit then
        return ZO_CommaDelimitNumber(zo_round(profit)) .. AT.GOLD_ICON
    end
    return string.format("%.2f%%", margin)
end

local function GetOrCreateLabel(rowControl)
    local label = rowControl:GetNamedChild("AdvancedTraderDeal")
    if label then return label end

    label = rowControl:CreateControl(rowControl:GetName() .. "AdvancedTraderDeal", CT_LABEL)
    local anchorControl = rowControl:GetNamedChild("TimeRemaining")
    if anchorControl then
        -- Make room under the time remaining text, as Master Merchant did.
        local _, point, relativeTo, relativePoint, offsetX, offsetY = anchorControl:GetAnchor(0)
        anchorControl:ClearAnchors()
        anchorControl:SetAnchor(point, relativeTo, relativePoint, offsetX, offsetY - 10)
        label:SetAnchor(TOPLEFT, anchorControl, BOTTOMLEFT, 0, 0)
    else
        label:SetAnchor(BOTTOMRIGHT, rowControl, BOTTOMRIGHT, -10, -2)
    end
    label:SetFont("$(MEDIUM_FONT)|14|soft-shadow-thin")
    return label
end

local function AddDealLabel(rowControl, result)
    if not AT.sv.showDealOnResults or not result then return end
    local label = GetOrCreateLabel(rowControl)

    -- With AwesomeGuildStore the results are addressed by their unique id, without it by slot index.
    local index = AwesomeGuildStore and result.itemUniqueId or result.slotIndex
    local itemLink = index and GetTradingHouseSearchResultItemLink(index)
    local deal, margin, profit = AT.GetDealInformation(itemLink, result.purchasePrice, result.stackCount)
    if deal == AT.DEAL_DONT_SHOW or not margin then
        label:SetHidden(true)
        return
    end
    label:SetText(AT.FormatDeal(margin, profit))
    label:SetColor(dealColors[deal]:UnpackRGBA())
    label:SetHidden(false)
end

local resultsHooked = false

-- The results list only exists once the trading house has been set up, so this runs on every
-- trading house response until it succeeds once.
local function HookSearchResults()
    if resultsHooked then return end
    local list = TRADING_HOUSE and TRADING_HOUSE.searchResultsList
    local dataType = list and list.dataTypes and list.dataTypes[1]
    if not dataType or not dataType.setupCallback then return end

    local originalSetup = dataType.setupCallback
    dataType.setupCallback = function(rowControl, result, ...)
        originalSetup(rowControl, result, ...)
        -- After the row's own setup (and AwesomeGuildStore's) has run. Rows are pooled, so skip it
        -- if the row was given another result in the meantime.
        zo_callLater(function()
            local current = rowControl.dataEntry and rowControl.dataEntry.data
            if current == nil or current == result then
                AddDealLabel(rowControl, result)
            end
        end, 1)
    end
    resultsHooked = true
end

-- For our own store window: the game's list never exists then, so there's nothing to wait for.
function AT.StopLabelingResults()
    EVENT_MANAGER:UnregisterForEvent(AT.name .. "Deals", EVENT_OPEN_TRADING_HOUSE)
    EVENT_MANAGER:UnregisterForEvent(AT.name .. "Deals", EVENT_TRADING_HOUSE_RESPONSE_RECEIVED)
end

function AT.InitializeDeals()
    InitializeColors()
    EVENT_MANAGER:RegisterForEvent(AT.name .. "Deals", EVENT_OPEN_TRADING_HOUSE, HookSearchResults)
    EVENT_MANAGER:RegisterForEvent(AT.name .. "Deals", EVENT_TRADING_HOUSE_RESPONSE_RECEIVED, HookSearchResults)
end
