-- Selling: what can be listed, at which price to start, listing it, and your own listings.

local AT = AdvancedTrader
local Store = AT.Store

local EVENT_NAME = AT.name .. "StoreSales"
local MOVE_TIMEOUT_NAME = AT.name .. "StoreMove"
local MOVE_TIMEOUT_MS = 10000
local MAX_PRICE = 2100000000

-- The last price and quantity of an item ---------------------------------------------------------------

-- Kinds of items where the same item id comes in several strengths.
local HAS_QUALITIES = {
    [ITEMTYPE_FOOD] = true, [ITEMTYPE_DRINK] = true, [ITEMTYPE_GLYPH_ARMOR] = true,
    [ITEMTYPE_GLYPH_JEWELRY] = true, [ITEMTYPE_GLYPH_WEAPON] = true,
}

-- Under which name an item's last price is remembered. AwesomeGuildStore's names, so that its prices can
-- be taken over and stay valid in both.
function Store.GetPriceName(itemLink)
    local data = { zo_strsplit(":", itemLink:match("|H(.-)|h")) }
    local itemType, itemId = GetItemLinkItemType(itemLink), data[3]
    local level, championPoints = GetItemLinkRequiredLevel(itemLink), GetItemLinkRequiredChampionPoints(itemLink)
    if itemType == ITEMTYPE_WEAPON or itemType == ITEMTYPE_ARMOR then
        return string.format("%s,%s,%d,%d,%d", itemId, data[4], (GetItemLinkTraitInfo(itemLink)), level, championPoints)
    elseif itemType == ITEMTYPE_POTION or itemType == ITEMTYPE_POISON then
        return string.format("%s,%d,%d,%s", itemId, level, championPoints, data[23])
    elseif HAS_QUALITIES[itemType] then
        return itemId .. "," .. data[4]
    end
    return itemId
end

local function GetRemembered(list)
    local world = GetWorldName()
    AT.sv[list][world] = AT.sv[list][world] or {}
    return AT.sv[list][world]
end

function Store.GetLastPrice(itemLink)
    return GetRemembered("lastPrices")[Store.GetPriceName(itemLink)]
end

-- AdvancedTrader's price each; for a master writ, per voucher.
function Store.GetOurUnitPrice(itemLink)
    local price = AT.GetReferencePrice(itemLink)
    return price and AT.RoundPrice(price / Store.GetUnitCount(itemLink, 1)) or nil
end

-- What to list it for: the lowest, average or highest price, some percent over or under, as chosen in the settings.
-- Each, or per voucher.
function Store.GetListingPrice(itemLink)
    local price = AT.GetPriceOfType(itemLink, AT.sv.listingPriceType)
    if not price then return nil end
    price = price * (1 + AT.sv.listingPricePercent / 100) / Store.GetUnitCount(itemLink, 1)
    return math.max(AT.RoundPrice(price), 0.01)
end

-- "5% under lowest", "highest", or nil for the average itself.
function Store.DescribeListingPrice()
    local priceType, percent = AT.sv.listingPriceType, AT.sv.listingPricePercent
    if percent == 0 then return priceType ~= "average" and priceType or nil end
    return string.format("%d%% %s %s", math.abs(percent), percent > 0 and "over" or "under", priceType)
end

-- What people buy many of at once, besides crafting materials.
local BULK_TYPES = {
    [ITEMTYPE_FOOD] = true, [ITEMTYPE_DRINK] = true, [ITEMTYPE_POTION] = true, [ITEMTYPE_POISON] = true,
    [ITEMTYPE_SOUL_GEM] = true, [ITEMTYPE_LURE] = true, [ITEMTYPE_FISH] = true, [ITEMTYPE_SIEGE] = true,
    [ITEMTYPE_AVA_REPAIR] = true, [ITEMTYPE_TOOL] = true,
}

-- Crafting materials are whatever goes into the craft bag.
function Store.IsBulkItem(itemLink)
    return CanItemLinkBeVirtual(itemLink) or BULK_TYPES[GetItemLinkItemType(itemLink)] == true
end

-- What a new listing starts with: quantity, price each, and where the price is from ("last", "ours" or
-- "vendor"). An item that was never listed starts with one, or with the whole stack if it's bought in bulk.
function Store.GetStartingOffer(item)
    local quantity = GetRemembered("lastQuantities")[Store.GetPriceName(item.link)]
        or Store.IsBulkItem(item.link) and item.maxQuantity or 1
    quantity = zo_clamp(quantity, 1, item.maxQuantity)
    local last = Store.GetLastPrice(item.link)
    if last then return quantity, last, "last" end
    local ours = AT.sv.prefillListingPrice and Store.GetListingPrice(item.link)
    if ours then return quantity, ours, "ours" end
    local vendorPrice = GetItemLinkValue(item.link, false) * 3 / Store.GetUnitCount(item.link, 1)
    return quantity, AT.RoundPrice(vendorPrice), "vendor"
end

-- The whole price of a listing. At least 1: the store doesn't take items for free.
function Store.GetTotal(itemLink, quantity, unitPrice)
    return zo_clamp(zo_round(unitPrice * Store.GetUnitCount(itemLink, quantity)), 1, MAX_PRICE)
end

-- What can be listed --------------------------------------------------------------------------------

local function MakeSellItem(bagId, slotIndex)
    local stackCount, maxStack = GetSlotStackSize(bagId, slotIndex)
    if stackCount == 0 or IsItemPlayerLocked(bagId, slotIndex) or IsItemJunk(bagId, slotIndex) then return nil end
    -- Items are only listed from the backpack; what's in the bank or the craft bag is moved there first.
    if bagId ~= BAG_BACKPACK then
        if IsItemBound(bagId, slotIndex) or IsItemStolen(bagId, slotIndex) then return nil end
    elseif not IsItemSellableOnTradingHouse(bagId, slotIndex) then
        return nil
    end
    local icon, _, _, _, _, _, _, _, quality = GetItemInfo(bagId, slotIndex)
    local link = GetItemLink(bagId, slotIndex, LINK_STYLE_DEFAULT)
    local unitPrice = Store.GetOurUnitPrice(link)
    return {
        id = bagId .. ":" .. slotIndex, bagId = bagId, slotIndex = slotIndex,
        link = link, name = zo_strformat(SI_TOOLTIP_ITEM_NAME, GetItemName(bagId, slotIndex)), icon = icon,
        quality = quality, stackCount = stackCount, maxQuantity = math.min(stackCount, maxStack),
        unitPrice = unitPrice, total = unitPrice and Store.GetTotal(link, stackCount, unitPrice),
    }
end

local function AddSellItems(items, bagId, text, category, itemType)
    local slotIndex = ZO_GetNextBagSlotIndex(bagId)
    while slotIndex do
        local isWanted = not category or Store.IsInCategory(bagId, slotIndex, category, itemType)
        local item = isWanted and MakeSellItem(bagId, slotIndex)
        if item and (not text or zo_strlower(item.name):find(text, 1, true)) then items[#items + 1] = item end
        slotIndex = ZO_GetNextBagSlotIndex(bagId, slotIndex)
    end
end

-- bagId: BAG_BACKPACK, BAG_BANK or BAG_VIRTUAL, the craft bag. text: only items with this in their name. category
-- and itemType: only those, see Groups.lua.
function Store.GetSellItems(bagId, text, category, itemType)
    local items = {}
    text = text and text ~= "" and zo_strlower(text) or nil
    AddSellItems(items, bagId, text, category, itemType)
    -- The second half of the bank, which comes with ESO Plus. Things stay in it when that ends.
    if bagId == BAG_BANK then AddSellItems(items, BAG_SUBSCRIBER_BANK, text, category, itemType) end
    return items
end

-- Why an offer can't be listed anymore, or nil. The queue can take a moment, and the bag can have changed meanwhile.
function Store.GetOfferProblem(offer)
    -- One of several from the same stack, and an earlier one failed: that was said already.
    if offer.batch.hasFailed then return Store.DROPPED end
    -- Before it's taken out of the bank for nothing.
    local count, max = Store.GetListingCounts(offer.guildId)
    if count and count >= max then return string.format("all %d of your listings there are taken", max) end
    local isThere = GetItemLink(offer.bagId, offer.slotIndex, LINK_STYLE_DEFAULT) == offer.link
        and (GetSlotStackSize(offer.bagId, offer.slotIndex)) >= offer.quantity
    return not isThere and "the item isn't there anymore" or nil
end

-- Listing -------------------------------------------------------------------------------------------

local listings = {} -- your own: [guildId] = { items, count, max, total }

function Store.StopMoving()
    EVENT_MANAGER:UnregisterForEvent(EVENT_NAME, EVENT_INVENTORY_SINGLE_SLOT_UPDATE)
    EVENT_MANAGER:UnregisterForUpdate(MOVE_TIMEOUT_NAME)
end

-- Puts what's offered into a backpack slot of its own. OnMoved(slotIndex), OnFailed(errorText).
function Store.MoveToBackpack(offer, OnMoved, OnFailed)
    local slotIndex = FindFirstEmptySlotInBag(BAG_BACKPACK)
    if not slotIndex then
        OnFailed("your backpack is full")
        return
    end
    EVENT_MANAGER:RegisterForEvent(EVENT_NAME, EVENT_INVENTORY_SINGLE_SLOT_UPDATE, function(_, bagId, slot)
        if bagId ~= BAG_BACKPACK or slot ~= slotIndex then return end
        if (GetSlotStackSize(bagId, slot)) ~= offer.quantity then return end
        Store.StopMoving()
        OnMoved(slotIndex)
    end)
    EVENT_MANAGER:RegisterForUpdate(MOVE_TIMEOUT_NAME, MOVE_TIMEOUT_MS, function()
        Store.StopMoving()
        OnFailed("the item couldn't be moved")
    end)
    CallSecureProtected("RequestMoveItem", offer.bagId, offer.slotIndex, BAG_BACKPACK, slotIndex, offer.quantity)
end

local function StopWaiting()
    Store.StopMoving()
    EVENT_MANAGER:UnregisterForEvent(EVENT_NAME, EVENT_TRADING_HOUSE_PENDING_ITEM_UPDATE)
end

local function Post(offer, slotIndex)
    EVENT_MANAGER:RegisterForEvent(EVENT_NAME, EVENT_TRADING_HOUSE_PENDING_ITEM_UPDATE, function(_, slot, isPending)
        if slot ~= slotIndex or not isPending then return end
        StopWaiting()
        RequestPostItemOnTradingHouse(BAG_BACKPACK, slotIndex, offer.quantity, offer.price)
    end)
    SetPendingItemPost(BAG_BACKPACK, slotIndex, offer.quantity)
end

local function QueuePost(guildId, offer, OnDone)
    Store.QueueRequest({
        kind = "post", guildId = guildId, response = TRADING_HOUSE_RESULT_POST_PENDING,
        Start = function(request)
            local problem = Store.GetOfferProblem(offer)
            if problem then
                Store.FailRequest(request, problem)
            elseif offer.bagId ~= BAG_BACKPACK or (GetSlotStackSize(offer.bagId, offer.slotIndex)) ~= offer.quantity then
                -- A part of a stack, or anything from the craft bag.
                Store.MoveToBackpack(offer, function(slotIndex) Post(offer, slotIndex) end,
                    function(errorText) Store.FailRequest(request, errorText) end)
            elseif not IsItemSellableOnTradingHouse(offer.bagId, offer.slotIndex) then
                Store.FailRequest(request, "guild stores don't take this item")
            else
                Post(offer, offer.slotIndex)
            end
        end,
        Cleanup = StopWaiting,
        Done = function(_, success, errorText)
            if success then
                -- The game forgets your listings when the store is left for the bank.
                if HasTradingHouseListings() then
                    Store.RefreshListings(guildId)
                else
                    if listings[guildId] then listings[guildId].count = listings[guildId].count + 1 end
                    Store.FetchListings(guildId)
                end
            end
            OnDone(success, errorText, offer)
        end,
    }, offer.isWithdrawn)
end

-- From the bank it takes two steps, and between them the item is in the backpack.
local function WithdrawAndPost(guildId, offer, OnDone)
    local function Done(success, errorText)
        if not success and offer.isWithdrawn then
            errorText = (errorText == Store.DROPPED and "the store was closed" or errorText:gsub("%.$", "")) .. ". It's in your backpack now"
        end
        OnDone(success, errorText, offer)
    end
    Store.WithdrawFromBank(offer, function(success, errorText, slotIndex)
        if slotIndex then
            offer.bagId, offer.slotIndex, offer.isWithdrawn = BAG_BACKPACK, slotIndex, true
            offer.link = GetItemLink(BAG_BACKPACK, slotIndex, LINK_STYLE_DEFAULT)
        end
        if success then QueuePost(guildId, offer, Done) else Done(false, errorText) end
    end)
end

-- item: from GetSellItems. unitPrice: per piece, or per voucher. times: how many listings of that quantity to make, one
-- after the other; when one fails, the rest isn't tried. OnDone(success, errorText, offer, left) is called for each,
-- left being how many are still to come.
function Store.ListItem(guildId, item, quantity, unitPrice, times, OnDone)
    local name = Store.GetPriceName(item.link)
    GetRemembered("lastPrices")[name] = unitPrice
    GetRemembered("lastQuantities")[name] = quantity

    local batch = { left = times, hasFailed = false }
    local function Done(success, errorText, offer)
        batch.left = batch.left - 1
        if not success and errorText ~= Store.DROPPED then
            batch.hasFailed = true
            if batch.left > 0 then errorText = string.format("%s (%d more not listed)", errorText, batch.left) end
        end
        OnDone(success, errorText, offer, batch.left)
    end
    local List = Store.IsBankBag(item.bagId) and WithdrawAndPost or QueuePost
    for _ = 1, times do
        -- Each its own: on the way through the backpack it's in another slot than the rest of the stack.
        List(guildId, {
            guildId = guildId, bagId = item.bagId, slotIndex = item.slotIndex, link = item.link, quantity = quantity,
            price = Store.GetTotal(item.link, quantity, unitPrice), batch = batch,
        }, Done)
    end
end

-- Your listings ------------------------------------------------------------------------------------

local function ReadListings(guildId)
    local count, max = GetTradingHouseListingCounts()
    local list, now = { items = {}, count = count, max = max, total = 0 }, GetTimeStamp()
    for i = 1, GetNumTradingHouseListings() do
        local icon, name, quality, stackCount, _, timeRemaining, price, _, uniqueId = GetTradingHouseListingItemInfo(i)
        if name ~= "" and stackCount > 0 then
            local link = GetTradingHouseListingItemLink(i, LINK_STYLE_DEFAULT)
            local deal, margin, profit = AT.GetDealInformation(link, price, stackCount)
            list.items[#list.items + 1] = {
                id = Id64ToString(uniqueId), uniqueId = uniqueId, link = link, icon = icon, quality = quality,
                name = zo_strformat(SI_TOOLTIP_ITEM_NAME, name), stackCount = stackCount, price = price,
                unitPrice = price / Store.GetUnitCount(link, stackCount), expiresAt = now + timeRemaining,
                guildId = guildId, deal = deal, margin = margin, profit = profit,
            }
            list.total = list.total + price
        end
    end
    listings[guildId] = list
end

-- nil until they were fetched once.
function Store.GetListings(guildId)
    return listings[guildId]
end

-- The game knows them only for the guild whose store is selected, and not just after the store has opened again.
local function GetCurrentCounts(guildId)
    if guildId ~= GetSelectedTradingHouseGuildId() then return nil end
    local count, max = GetTradingHouseListingCounts()
    if not max or max == 0 then return nil end
    return count, max
end

function Store.AreCountsCurrent(guildId)
    return GetCurrentCounts(guildId) ~= nil
end

-- How many you have up and how many you may have: from the game, or else as they were the last time. nil when they
-- were never read.
function Store.GetListingCounts(guildId)
    if not guildId then return nil end
    local count, max = GetCurrentCounts(guildId)
    if count then return count, max end
    local list = listings[guildId]
    if list and list.max and list.max > 0 then return list.count, list.max end
    return nil
end

-- The game keeps the listings of the selected guild up to date itself once it has them.
function Store.RefreshListings(guildId)
    if guildId and guildId == GetSelectedTradingHouseGuildId() and HasTradingHouseListings() then ReadListings(guildId) end
end

function Store.FetchListings(guildId, OnDone)
    Store.DropRequests("listings")
    Store.QueueRequest({
        kind = "listings", guildId = guildId, response = TRADING_HOUSE_RESULT_LISTINGS_PENDING,
        Start = function() RequestTradingHouseListings() end,
        Done = function(_, success, errorText)
            if success then Store.RefreshListings(guildId) end
            if OnDone then OnDone(success, errorText) end
        end,
    })
end

function Store.CancelListing(item, OnDone)
    if item.state then return end
    item.state = "canceling"
    Store.QueueRequest({
        kind = "cancel", guildId = item.guildId, response = TRADING_HOUSE_RESULT_CANCEL_SALE_PENDING,
        Start = function() CancelTradingHouseListingByItemUniqueId(item.uniqueId) end,
        Done = function(_, success, errorText)
            item.state = nil
            if success then Store.RefreshListings(item.guildId) end
            OnDone(success, errorText)
        end,
    })
end
