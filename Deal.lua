-- Deal rating for guild trader search results.
--
-- The rating tiers are Master Merchant's DealCalculator (MasterMerchant_DealCalc.lua, BSD-3-Clause,
-- see LICENSES/), with our reference price in place of MM's own sales average. The label on
-- each result row follows MM's AddBuyingAdvice hook on TRADING_HOUSE.searchResultsList.

local AT = AdvancedTrader

local MAX_CACHE_ENTRIES = 5000
local dealCache = {}
local dealCacheSize = 0

-- Margin is how far below the reference price the listing is, in percent of the reference price;
-- profit is what you'd make reselling the stack at the reference price. Returns deal, margin, profit.
local function Calculate(referencePrice, salesCount, purchasePrice, stackCount)
    if not referencePrice or not stackCount or stackCount <= 0 then
        return AT.DEAL_DONT_SHOW, nil, nil
    end

    local unitPrice = purchasePrice / stackCount
    local profit = (referencePrice - unitPrice) * stackCount
    local margin = ((referencePrice - unitPrice) / referencePrice) * 100

    local deal
    if salesCount > 15 then
        if margin >= 85 then deal = AT.DEAL_BUYIT
        elseif margin >= 65 and profit >= 1000 then deal = AT.DEAL_BUYIT
        elseif margin >= 50 and profit >= 3000 then deal = AT.DEAL_BUYIT
        elseif margin >= 50 and profit >= 500 then deal = AT.DEAL_GREAT
        elseif margin >= 35 and profit >= 3000 then deal = AT.DEAL_GREAT
        elseif margin >= 35 and profit >= 100 then deal = AT.DEAL_GOOD
        elseif margin >= 20 then deal = AT.DEAL_REASONABLE
        elseif margin >= -2.5 then deal = AT.DEAL_OKAY
        else deal = AT.DEAL_OVERPRICED end
    elseif salesCount > 5 then
        if margin >= 85 then deal = AT.DEAL_BUYIT
        elseif margin >= 80 and profit >= 1000 then deal = AT.DEAL_BUYIT
        elseif margin >= 65 and profit >= 3000 then deal = AT.DEAL_BUYIT
        elseif margin >= 65 and profit >= 500 then deal = AT.DEAL_GREAT
        elseif margin >= 50 and profit >= 3000 then deal = AT.DEAL_GREAT
        elseif margin >= 50 and profit >= 100 then deal = AT.DEAL_GOOD
        elseif margin >= 30 then deal = AT.DEAL_REASONABLE
        elseif margin >= -5.0 then deal = AT.DEAL_OKAY
        else deal = AT.DEAL_OVERPRICED end
    else
        if margin >= 90 and profit >= 1000 then deal = AT.DEAL_BUYIT
        elseif margin >= 75 and profit >= 500 then deal = AT.DEAL_GREAT
        elseif margin >= 60 and profit >= 100 then deal = AT.DEAL_GOOD
        elseif margin >= 30 then deal = AT.DEAL_REASONABLE
        elseif margin >= -7.5 then deal = AT.DEAL_OKAY
        else deal = AT.DEAL_OVERPRICED end
    end

    return deal, margin, profit
end

-- Returns deal level (AT.DEAL_*), margin %, profit; DEAL_DONT_SHOW with nils when there's no price.
function AT.GetDealInformation(itemLink, purchasePrice, stackCount)
    if not itemLink or itemLink == "" or not purchasePrice then
        return AT.DEAL_DONT_SHOW, nil, nil
    end
    local key = string.format("%s_%s_%s", itemLink, tostring(purchasePrice), tostring(stackCount))
    local entry = dealCache[key]
    if not entry then
        local referencePrice, salesCount = AT.GetReferencePrice(itemLink)
        entry = { Calculate(referencePrice, salesCount or 0, purchasePrice, stackCount) }
        if dealCacheSize >= MAX_CACHE_ENTRIES then
            dealCache = {}
            dealCacheSize = 0
        end
        dealCache[key] = entry
        dealCacheSize = dealCacheSize + 1
    end
    return entry[1], entry[2], entry[3]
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

local GOLD_ICON = " |t16:16:EsoUI/Art/currency/currency_gold.dds|t"

function AT.FormatDeal(margin, profit)
    if AT.sv.showProfit then
        return ZO_CommaDelimitNumber(zo_round(profit)) .. GOLD_ICON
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
