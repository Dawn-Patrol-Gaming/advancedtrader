-- Search results: fetching them page by page, remembering them, and the list shown for a search.
--
-- Results are remembered per guild and per set of server filters until the game is closed or the
-- interface reloaded, so going back to an earlier search, changing the order or walking to the next
-- trader and back doesn't fetch everything again. What's filtered here (deal, price each, not known
-- yet) is applied to what was fetched, at once.

local AT = AdvancedTrader
local Store = AT.Store

local EVENT_NAME = AT.name .. "StoreNames"
local MAX_AGE_S = 30 * 60 -- older results are fetched again: too many of them would be gone by now

local pages = {}      -- [guildId][serverKey] = { items, byId, orders, complete, startedAt }
local nameHashes = {} -- [serverKey] = { hashes }, item names matching the text of a search

local function GetPages(guildId, search, create)
    local key = Store.GetServerKey(search)
    local guild = pages[guildId]
    local entry = guild and guild[key]
    if entry and GetTimeStamp() - entry.startedAt > MAX_AGE_S then entry = nil end
    if not entry and create then
        entry = { items = {}, byId = {}, orders = {}, complete = false, startedAt = GetTimeStamp() }
        pages[guildId] = guild or {}
        pages[guildId][key] = entry
    end
    return entry
end

-- Forgets what's known of this search at this guild, to fetch it anew.
function Store.ForgetResults(guildId, search)
    if pages[guildId] then pages[guildId][Store.GetServerKey(search)] = nil end
end

local function GetOrderKey(search)
    local field, ascending = Store.GetServerSort(search)
    return field .. (ascending and "+" or "-")
end

-- A listing in the store, someone else's or your own.
function Store.MakeListedItem(link, guildId, icon, name, quality, stackCount, price, timeRemaining, uniqueId)
    local deal, margin, profit = AT.GetDealInformation(link, price, stackCount)
    return {
        id = Id64ToString(uniqueId), uniqueId = uniqueId, link = link,
        name = zo_strformat(SI_TOOLTIP_ITEM_NAME, name), icon = icon, quality = quality, stackCount = stackCount,
        price = price, unitPrice = price / Store.GetUnitCount(link, stackCount),
        expiresAt = GetTimeStamp() + timeRemaining, guildId = guildId,
        deal = deal, margin = margin, profit = profit,
    }
end

local function ReadResult(index, guildId, guildName)
    local icon, name, quality, stackCount, seller, timeRemaining, price, currencyType, uniqueId =
        GetTradingHouseSearchResultItemInfo(index)
    if name == "" or stackCount == 0 then return nil end -- bought or gone since
    if currencyType ~= CURT_MONEY then return nil end
    local link = GetTradingHouseSearchResultItemLink(index, LINK_STYLE_DEFAULT)
    local item = Store.MakeListedItem(link, guildId, icon, name, quality, stackCount, price, timeRemaining, uniqueId)
    item.seller, item.guildName = seller, guildName
    return item
end

local function StorePage(request)
    local count, page, hasMore = GetTradingHouseSearchResultsInfo()
    local entry = GetPages(request.guildId, request.search, true)
    local _, guildName = GetCurrentTradingHouseGuildDetails()
    for i = 1, count do
        local item = ReadResult(i, request.guildId, guildName)
        if item then
            local known = entry.byId[item.id]
            if not known then
                entry.items[#entry.items + 1] = item
                entry.byId[item.id] = item
            elseif known.price ~= item.price then
                known.price, known.unitPrice = item.price, item.unitPrice
                known.deal, known.margin, known.profit = item.deal, item.margin, item.profit
            end
        end
    end
    entry.orders[GetOrderKey(request.search)] = { nextPage = page + 1, hasMore = hasMore }
    if not hasMore then entry.complete = true end -- every item has been seen, in whatever order
end

-- Item names ----------------------------------------------------------------------------------------

-- The game searches its own list of item names first; the server is then asked for those items.
local function FindNames(request, OnFound)
    local key = Store.GetServerKey(request.search)
    if nameHashes[key] then
        OnFound(nameHashes[key])
        return
    end
    Store.ApplyToServer(request.search) -- the name search only offers names that pass the other filters
    local taskId
    EVENT_MANAGER:RegisterForEvent(EVENT_NAME, EVENT_MATCH_TRADING_HOUSE_ITEM_NAMES_COMPLETE, function(_, id, count)
        if id ~= taskId then return end
        EVENT_MANAGER:UnregisterForEvent(EVENT_NAME, EVENT_MATCH_TRADING_HOUSE_ITEM_NAMES_COMPLETE)
        local hashes = {}
        for i = 1, math.min(count, GetMaxTradingHouseFilterExactTerms(TRADING_HOUSE_FILTER_TYPE_NAME_HASH)) do
            local _, hash = GetMatchTradingHouseItemNamesResult(id, i)
            hashes[i] = hash
        end
        hashes.tooMany = count > #hashes
        nameHashes[key] = hashes
        OnFound(hashes)
    end)
    request.Cleanup = function()
        EVENT_MANAGER:UnregisterForEvent(EVENT_NAME, EVENT_MATCH_TRADING_HOUSE_ITEM_NAMES_COMPLETE)
    end
    taskId = MatchTradingHouseItemNames(request.search.text)
    if not taskId then Store.FailRequest(request, "the game's list of item names isn't available") end
end

function Store.IsTextTooShort(search)
    local text = search.text
    if not text or text == "" then return false end
    return ZoUTF8StringLength(text) < GetMinLettersInTradingHouseItemNameForCurrentLanguage()
end

-- Fetching -----------------------------------------------------------------------------------------

local function StartSearch(request)
    local function Execute(hashes)
        Store.ApplyToServer(request.search, hashes)
        local field, ascending = Store.GetServerSort(request.search)
        ExecuteTradingHouseSearch(request.page, field, ascending, false)
    end
    if not request.search.text or request.search.text == "" then
        Execute()
        return
    end
    FindNames(request, function(hashes)
        if #hashes == 0 then
            Store.FailRequest(request, "no item has this name")
        else
            Execute(hashes)
        end
    end)
end

-- Fetches the next page of a search, unless everything is known already. A search still waiting is
-- replaced: only the latest one matters. OnDone(success, errorText) is called afterwards.
function Store.FetchResults(guildId, search, OnDone)
    Store.DropRequests("search")
    if Store.IsTextTooShort(search) or not Store.GetCategory(search.category) then return false end
    local entry = GetPages(guildId, search)
    local order = entry and entry.orders[GetOrderKey(search)]
    if entry and (entry.complete or order and not order.hasMore) then return false end
    Store.QueueRequest({
        kind = "search", guildId = guildId, search = Store.CopySearch(search), page = order and order.nextPage or 0,
        response = TRADING_HOUSE_RESULT_SEARCH_PENDING,
        Start = StartSearch,
        Done = function(request, success, errorText)
            if success then StorePage(request) end
            OnDone(success, errorText)
        end,
    })
    return true
end

-- The list -----------------------------------------------------------------------------------------

local GetSortValue = {
    time = function(item) return item.expiresAt end,
    price = function(item) return item.price end,
    unitPrice = function(item) return item.unitPrice end,
    stackCount = function(item) return item.stackCount end,
    -- Ascending here means the best deal first, as you'd expect from a first click. No price known counts as 0%.
    deal = function(item) return -(item.margin or 0) end,
}

-- For table.sort: by GetValue(item), and by ComesFirst(a, b) where that's the same.
function Store.MakeComparison(GetValue, descending, ComesFirst)
    return function(a, b)
        local valueA, valueB = GetValue(a), GetValue(b)
        if valueA == valueB then return ComesFirst(a, b) end
        if descending then return valueA > valueB end
        return valueA < valueB
    end
end

local function IsCheaper(a, b)
    if a.price ~= b.price then return a.price < b.price end
    return a.id < b.id
end

-- What to show for a search: the items that pass it in its order, and
--   known      how many were fetched, before filtering here
--   started    false when this order hasn't been fetched at all
--   hasMore    whether the server has more pages
--   tooMany    more item names match the text than the server can be asked for at once
function Store.GetResults(guildId, search)
    local entry = GetPages(guildId, search)
    local hashes = nameHashes[Store.GetServerKey(search)]
    local results = { items = {}, known = 0, started = false, hasMore = true, tooMany = hashes and hashes.tooMany }
    if not entry then return results end
    local now = GetTimeStamp()
    for _, item in ipairs(entry.items) do
        if item.expiresAt > now then
            results.known = results.known + 1
            if Store.PassesLocalFilters(search, item) then results.items[#results.items + 1] = item end
        end
    end
    table.sort(results.items, Store.MakeComparison(GetSortValue[search.sort] or GetSortValue.unitPrice, search.descending,
        IsCheaper))
    local order = entry.orders[GetOrderKey(search)]
    results.started = entry.complete or order ~= nil
    results.hasMore = not entry.complete and (not order or order.hasMore)
    return results
end

-- Buying -------------------------------------------------------------------------------------------

function Store.CanBuy(item)
    if item.state then return false, item.state == "bought" and "already bought" or "no longer for sale" end
    if item.seller == GetDisplayName() then return false, "it's yours" end
    if item.price > GetCurrencyAmount(CURT_MONEY, CURRENCY_LOCATION_CHARACTER) then return false, "not enough gold" end
    return true
end

-- item.state: "buying" while waiting, then "bought", or "gone" when someone else was faster.
function Store.BuyItem(item, OnDone)
    if not Store.CanBuy(item) then return false end
    item.state = "buying"
    Store.QueueRequest({
        kind = "buy", guildId = item.guildId, response = TRADING_HOUSE_RESULT_PURCHASE_PENDING,
        Start = function(request)
            EVENT_MANAGER:RegisterForEvent(EVENT_NAME, EVENT_TRADING_HOUSE_CONFIRM_ITEM_PURCHASE, function()
                request:Cleanup()
                ConfirmPendingItemPurchase()
            end)
            SetPendingItemPurchaseByItemUniqueId(item.uniqueId, item.price)
        end,
        Cleanup = function()
            EVENT_MANAGER:UnregisterForEvent(EVENT_NAME, EVENT_TRADING_HOUSE_CONFIRM_ITEM_PURCHASE)
        end,
        Done = function(_, success, errorText)
            if success then
                item.state = "bought"
            elseif errorText == GetString("SI_TRADINGHOUSERESULT", TRADING_HOUSE_RESULT_ITEM_NOT_FOUND) then
                item.state = "gone"
            else
                item.state = nil
            end
            OnDone(success, errorText)
        end,
    })
    return true
end
