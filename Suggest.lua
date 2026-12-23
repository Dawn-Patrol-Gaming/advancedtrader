-- Listing price in AwesomeGuildStore's sell tab.
--
-- An item starts at the price you last asked for it. Only when there is none it starts at
-- AdvancedTrader's price (Price.lua), and at vendor price x3 when that's unknown too. A button in the
-- row above the price sets AdvancedTrader's price at any time; AwesomeGuildStore has one like it, but
-- only while Master Merchant is installed.
--
-- AwesomeGuildStore keeps the last prices itself. A copy is kept here as well (sv.lastPrices), so they
-- survive if its data gets lost.

local AT = AdvancedTrader

local BUTTON_SIZE = 24
local BUTTON_TEXTURE = "EsoUI/Art/Guild/tabIcon_roster_%s.dds"

-- Per unit, or per voucher for a master writ: that's what the sell tab's unit price means for those.
local function GetUnitPrice(sellTab)
    local price = AT.GetReferencePrice(sellTab.pendingItemLink)
    if not price then return nil end
    if sellTab.isMasterWrit then
        price = price * sellTab.pendingStackCount / math.max(sellTab.currentStackCount, 1)
    end
    return AT.RoundPrice(price)
end

local function SetPrice(sellTab, price)
    -- The slider was sized for the previous price; widen it for this one.
    if sellTab.ppuSlider and sellTab.ppuSlider.SetMinMax then
        sellTab.ppuSlider:SetMinMax(0, math.max(math.ceil(price * 3), 100))
    end
    sellTab:SetUnitPrice(price)
end

local function GetLastPrices()
    local world = GetWorldName()
    AT.sv.lastPrices[world] = AT.sv.lastPrices[world] or {}
    return AT.sv.lastPrices[world]
end

-- Both lists end up with every item. AwesomeGuildStore's price wins: it's the one updated on listing.
local function SyncLastPrices(sellTab)
    local theirs, ours = sellTab.lastSoldPricePerUnit, GetLastPrices()
    if not theirs then return end
    for item, price in pairs(theirs) do
        ours[item] = price
    end
    for item, price in pairs(ours) do
        if theirs[item] == nil then theirs[item] = price end
    end
end

local function GetOrCreateButton(sellTab)
    if sellTab.advancedTraderButton then return sellTab.advancedTraderButton end
    local container = sellTab.priceButtonContainer
    local ToggleButton = AwesomeGuildStore.class.ToggleButton
    if not container or not ToggleButton then return nil end

    local button = ToggleButton:New(container, "$(parent)AdvancedTraderPriceButton", BUTTON_TEXTURE, 0, 0,
        BUTTON_SIZE, BUTTON_SIZE)
    button.control:ClearAnchors()
    -- Left of the leftmost of AwesomeGuildStore's own buttons.
    local neighbour = container:GetNamedChild("AveragePriceButton") or container:GetNamedChild("LastSellPriceButton")
    if neighbour then
        button.control:SetAnchor(RIGHT, neighbour, LEFT, 0, 0)
    else
        button.control:SetAnchor(TOPRIGHT, container, TOPRIGHT, -2 * BUTTON_SIZE, 0)
    end
    button.control:SetDrawLayer(DL_OVERLAY)
    -- Returning nothing keeps it from staying pressed, like the buttons next to it.
    button.HandlePress = function()
        local price = GetUnitPrice(sellTab)
        if price then SetPrice(sellTab, price) end
    end
    sellTab.advancedTraderButton = button
    return button
end

local function UpdateButton(sellTab)
    local button = GetOrCreateButton(sellTab)
    if not button then return end
    local price = GetUnitPrice(sellTab)
    if price then
        button:SetTooltipText(string.format("AdvancedTrader price: %s%s (%s)", AT.FormatGold(price),
            sellTab.isMasterWrit and " per voucher" or "", AT.DescribePrice(sellTab.pendingItemLink)))
    else
        button:SetTooltipText("AdvancedTrader price: not known for this item")
    end
end

local function OnSetPendingItem(sellTab)
    if not sellTab.pendingItemLink or (sellTab.pendingStackCount or 0) <= 0 then return end
    UpdateButton(sellTab)

    if not AT.sv.prefillListingPrice then return end
    local lastPrices = sellTab.lastSoldPricePerUnit
    if lastPrices and sellTab.pendingItemIdentifier and lastPrices[sellTab.pendingItemIdentifier] then
        return -- you listed this before; keep your own price
    end
    local price = GetUnitPrice(sellTab)
    if price then SetPrice(sellTab, price) end
end

function AT.InitializeSuggestions()
    local AGS = AwesomeGuildStore
    local SellTabWrapper = AGS and AGS.class and AGS.class.SellTabWrapper
    if not SellTabWrapper or not SellTabWrapper.SetPendingItem then return false end
    -- Hooking the class works for the sell tab instance too: it looks the method up through its metatable.
    SecurePostHook(SellTabWrapper, "SetPendingItem", OnSetPendingItem)

    if AGS.callback and AGS.callback.AFTER_INITIAL_SETUP then
        AGS:RegisterCallback(AGS.callback.AFTER_INITIAL_SETUP, function(tradingHouseWrapper)
            local sellTab = tradingHouseWrapper and tradingHouseWrapper.sellTab
            if not sellTab then return end
            SyncLastPrices(sellTab)
            EVENT_MANAGER:RegisterForEvent(AT.name .. "LastPrices", EVENT_CLOSE_TRADING_HOUSE, function()
                SyncLastPrices(sellTab)
            end)
        end)
    end
    return true
end
