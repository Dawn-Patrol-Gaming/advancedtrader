-- Listing price suggestion in AwesomeGuildStore's sell tab.
--
-- AwesomeGuildStore's SellTabWrapper:SetPendingItem picks the unit price from the price you last
-- listed that item for, then Master Merchant, then vendor price x3. With Master Merchant gone that
-- last fallback is nearly always wrong, so when there's no last listed price we replace it with the
-- blended reference price. Master writs are left alone (their price is per writ, the slider per voucher).

local AT = AdvancedTrader

local function OnSetPendingItem(sellTab)
    if not AT.sv.prefillListingPrice then return end
    if not sellTab.pendingItemLink or sellTab.isMasterWrit then return end
    if (sellTab.pendingStackCount or 0) <= 0 then return end

    local lastPrices = sellTab.lastSoldPricePerUnit
    if lastPrices and sellTab.pendingItemIdentifier and lastPrices[sellTab.pendingItemIdentifier] then
        return -- you listed this before; keep your own price
    end

    local price = AT.GetReferencePrice(sellTab.pendingItemLink)
    if not price then return end
    price = AT.RoundPrice(price)

    -- SetPendingItem sized the slider for its own (vendor x3) price; widen it for ours.
    if sellTab.ppuSlider and sellTab.ppuSlider.SetMinMax then
        sellTab.ppuSlider:SetMinMax(0, math.max(math.ceil(price * 3), 100))
    end
    sellTab:SetUnitPrice(price)
end

function AT.InitializeSuggestions()
    local AGS = AwesomeGuildStore
    local SellTabWrapper = AGS and AGS.class and AGS.class.SellTabWrapper
    if not SellTabWrapper or not SellTabWrapper.SetPendingItem then return false end
    -- Hooking the class works for the sell tab instance too: it looks the method up through its metatable.
    SecurePostHook(SellTabWrapper, "SetPendingItem", OnSetPendingItem)
    return true
end
