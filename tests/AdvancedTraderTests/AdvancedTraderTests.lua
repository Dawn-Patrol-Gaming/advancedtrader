-- Tells Addon Test Log what AdvancedTrader does. What counts as passed is in tests\rules.lua. Never part of a download.

local ADDON_NAME = "AdvancedTraderTests"
local AT, Store = AdvancedTrader, AdvancedTrader.Store
local log = AddonTestLog:New(AT.name, AT.version)

local SETTINGS = { "showDealOnResults", "showProfit", "prefillListingPrice", "useStore", "storeSkipTraderDialog", "storeBankerTab",
    "storeSellBag", "storeWindowPosition", "storeConfirmBuy", "storeNotifyBuy", "storeNotifyCancel", "storeNotifyList",
    "showTooltipPrice", "showTooltipSpreads", "showTooltipSources", "hideOtherTooltips", "showInventoryPrice",
    "inventoryPriceType", "downloadHistory", "listingPriceType", "listingPricePercent" }

local scene = nil
local page = nil -- "browse", "sell" or "listings"

local function IsOpen()
    return scene ~= nil and scene:IsShowing()
end

local function CountOf(list)
    local count = 0
    for _ in pairs(list or {}) do count = count + 1 end
    return count
end

local function GetGold()
    return GetCurrencyAmount(CURT_MONEY, CURRENCY_LOCATION_CHARACTER)
end

local function CountEverywhere(link)
    local backpack, bank, craftBag = GetItemLinkStacks(link)
    return { backpack = backpack, bank = bank, craftBag = craftBag, all = backpack + bank + craftBag }
end

-- The window ---------------------------------------------------------------------------------------------

-- Controls that stick out of the window, and labels whose text doesn't fit. Rows of lists are left out: those scroll,
-- and long names are cut off on purpose.
local function FindMisplaced(window)
    local outside, cutOff = {}, {}
    local left, top, right, bottom = window:GetLeft() - 2, window:GetTop() - 2, window:GetRight() + 2, window:GetBottom() + 2
    local function Look(control)
        for i = 1, control:GetNumChildren() do
            local child = control:GetChild(i)
            if child and not child:IsHidden() then -- some of the game's own can't be reached
                local name = (child:GetName() or ""):gsub("^AdvancedTraderStore", "")
                if child:GetWidth() > 0 and child:GetHeight() > 0 and #outside < 8 and (child:GetLeft() < left
                    or child:GetTop() < top or child:GetRight() > right or child:GetBottom() > bottom) then
                    outside[#outside + 1] = name
                end
                if child:GetType() == CT_LABEL and child:WasTruncated() and #cutOff < 8 then cutOff[#cutOff + 1] = name end
                if not child.GetHovered then Look(child) end
            end
        end
    end
    Look(window)
    return outside, cutOff
end

local function CheckLayout(key)
    if not IsOpen() or page ~= key or Store.IsWindowAside() then return end
    local window = Store.window
    local outside, cutOff = FindMisplaced(window)
    local data = {
        page = key, outside = outside, cutOff = cutOff, wasDragged = AT.sv.storeWindowPosition ~= false,
        left = zo_round(window:GetLeft()), top = zo_round(window:GetTop()), spaceRight = zo_round(GuiRoot:GetWidth() - window:GetRight()),
    }
    if key == "sell" then
        local sell = window:GetNamedChild("PageSell")
        local first = sell.backpack:GetTop()
        data.isRow = math.abs(sell.bank:GetTop() - first) < 12 and math.abs(sell.filter:GetTop() - first) < 12
            and (sell.craftBag:IsHidden() or math.abs(sell.craftBag:GetTop() - first) < 12)
    end
    log:Count("layout", table.concat({ key, #outside, #cutOff, data.left, data.top }, " "), data)
end

local talkedAtMs, talkedWithShift = 0, false
local function OnTalk()
    local _, optionType = GetChatterOption(1)
    if optionType ~= CHATTER_START_TRADINGHOUSE then return end
    talkedAtMs, talkedWithShift = GetGameTimeMilliseconds(), IsShiftKeyDown()
    log:Later(1500, function() log:Add("talked to a trader", { shift = talkedWithShift, isStoreOpen = IsOpen() }) end)
end

local openings = 0
local function OnSceneStateChange(_, newState)
    if newState == SCENE_SHOWN then
        openings = openings + 1
        log:Add("opened", {
            isTrader = IsUnitGuildKiosk("interact"), page = page, firstPage = AT.sv.storeBankerTab, shift = talkedWithShift,
            isStraight = GetGameTimeMilliseconds() - talkedAtMs < 2000, dragged = AT.sv.storeWindowPosition ~= false,
        })
    elseif newState == SCENE_HIDDEN then
        local opening = openings
        page = nil
        local function Look(isLate)
            if opening ~= openings then return end -- open again already
            -- The way back from the bank can take a moment longer.
            if not isLate and GetInteractionType() ~= INTERACTION_NONE then
                log:Later(4000, function() Look(true) end)
                return
            end
            local current = SCENE_MANAGER:GetCurrentScene()
            log:Add("closed", {
                menu = current and current:GetName(), isTalkOver = GetInteractionType() == INTERACTION_NONE,
                isBankOpen = IsBankOpen(), isBankHidden = rawget(PLAYER_INVENTORY, "GetBankInventoryType") ~= nil,
                isPreviewing = Store.IsPreviewing(), waiting = Store.CountRequests("post"),
                isLate = isLate, interaction = GetInteractionType(),
            })
        end
        log:Later(1500, function() Look(false) end)
    end
end

local function WatchWindow()
    log:Watch(Store, "ShowPage", { After = function(_, key)
        page = key
        log:Count("page", key, { page = key })
        log:Later(1000, function() CheckLayout(key) end)
    end })
    log:Watch(Store, "SelectGuild", { After = function(_, guildId) log:Count("guild", guildId, { guild = guildId }) end })
    log:Watch(_G, "ReloadUI", { Before = function() log:Add("reload", { isBankOpen = IsBankOpen(), isStoreOpen = IsOpen() }) end })
end

-- What the store's server answers ------------------------------------------------------------------------

local function WatchAnswers()
    local names = {
        [TRADING_HOUSE_RESULT_SEARCH_PENDING] = "search", [TRADING_HOUSE_RESULT_PURCHASE_PENDING] = "buy",
        [TRADING_HOUSE_RESULT_POST_PENDING] = "post", [TRADING_HOUSE_RESULT_CANCEL_SALE_PENDING] = "cancel",
        [TRADING_HOUSE_RESULT_LISTINGS_PENDING] = "listings",
    }
    EVENT_MANAGER:RegisterForEvent(ADDON_NAME, EVENT_TRADING_HOUSE_RESPONSE_RECEIVED, function(_, responseType, result)
        local data = { to = names[responseType] or tostring(responseType), isGood = result == TRADING_HOUSE_RESULT_SUCCESS,
            result = result }
        -- Of searches there are many.
        if data.to == "search" and data.isGood then log:Count("answer", "search", data) else log:Add("answer", data) end
    end)
end

-- The Buy page -------------------------------------------------------------------------------------------

-- Worked out apart from the addon's own sorting.
local SORT_VALUES = {
    time = function(item) return item.expiresAt end,
    price = function(item) return item.price end,
    unitPrice = function(item) return item.unitPrice end,
    stackCount = function(item) return item.stackCount end,
    deal = function(item) return -(item.margin or 0) end,
}
local function IsSorted(items, search)
    local GetValue = SORT_VALUES[search.sort or "unitPrice"]
    local last = nil
    for i, item in ipairs(items) do
        local value = GetValue(item)
        if i > 1 then
            if value and not last then return false end -- without a price comes last
            if value and last and (search.descending and value > last or not search.descending and value < last) then return false end
        end
        last = value
    end
    return true
end

local function PassAll(items, IsGood)
    for _, item in ipairs(items) do if not IsGood(item) then return false end end
    return true
end

-- The price has the color of the deal beside it.
local function AreColorsRight()
    local list = Store.window:GetNamedChild("PageBrowse").results
    local rows, isRight = 0, true
    for _, entry in ipairs(ZO_ScrollList_GetDataList(list)) do
        local row = entry.control
        if row and row.item and row.item.margin and not row.item.state then
            rows = rows + 1
            local r, g, b = row.price:GetColor()
            local r2, g2, b2 = row.deal:GetColor()
            if math.abs(r - r2) + math.abs(g - g2) + math.abs(b - b2) > 0.02 then isRight = false end
        end
    end
    return isRight, rows
end

local shownSearch, shownResults = nil, nil
local function CheckResults()
    local search, results = shownSearch, shownResults
    shownSearch, shownResults = nil, nil
    if not IsOpen() or page ~= "browse" or not results.started then return end
    local items = results.items
    local colorsRight, coloredRows = AreColorsRight()
    log:Count("results", string.format("%s %d %s", Store.GetSearchKey(search), #items, tostring(Store.guildId)), {
        search = Store.DescribeSearch(search), guild = Store.guildId, category = search.category, subcategory = search.subcategory,
        text = search.text, qualityMin = search.qualityMin, dealMin = search.dealMin, unknown = search.unknown,
        sort = search.sort, isDescending = search.descending == true, shown = #items, known = results.known,
        hasMore = results.hasMore == true, isSorted = IsSorted(items, search), colorsRight = colorsRight, coloredRows = coloredRows,
        isQualityRight = PassAll(items, function(item)
            return item.quality >= (search.qualityMin or 0) and item.quality <= (search.qualityMax or 99)
        end),
        isDealRight = PassAll(items, function(item)
            local deal = item.margin and item.deal or AT.DEAL_OKAY -- no price data counts as 0%
            return deal >= (search.dealMin or -9) and deal <= (search.dealMax or 9)
        end),
    })
end

local function WatchBrowse()
    local Browse = Store.Browse
    log:Watch(Store, "GetResults", { After = function(returned, _, search)
        if not shownSearch then log:Later(400, CheckResults) end
        shownSearch, shownResults = Store.CopySearch(search), returned[1]
    end })
    log:Watch(Browse, "ShowMore", { After = function() log:Count("show more", "", {}) end })
    log:Watch(Browse, "SearchForItem", { After = function(_, item) log:Count("search for item", page, { item = item.name, page = page }) end })
    log:Watch(Store, "OpenSite", { After = function(_, site) log:Count("site opened", site.name, { site = site.name, page = page }) end })
    log:Watch(Browse, "SetSearch", { After = function(_, search)
        for _, entry in ipairs(Store.GetSavedSearches()) do
            if entry == search then
                log:Count("saved search used", entry.name, { name = entry.name,
                    isSame = Store.GetSearchKey(Store.CopySearch(entry)) == Store.GetSearchKey(Store.GetLastSearch()) })
            end
        end
    end })
    for _, name in ipairs({ "SaveSearch", "RenameSavedSearch", "ReplaceSavedSearch", "MoveSavedSearch", "DeleteSavedSearch",
        "ImportSearches", "ExportSearches" }) do
        log:Watch(Store, name, { After = function() log:Add("saved searches", { what = name, count = #Store.GetSavedSearches() }) end })
    end

    log:Watch(Browse, "Buy", { Before = function(item) log:Add("buy asked", { item = item.name, price = item.price, confirm = AT.sv.storeConfirmBuy }) end })
    local goldBefore = 0
    log:Watch(Store, "BuyItem", {
        Before = function() goldBefore = GetGold() end,
        After = function(returned, item) log:Add("buy started", { item = item.name, price = item.price, isStarted = returned[1] == true }) end,
    })
    log:Watch(Store, "OnBought", { After = function(_, item, success, errorText)
        local before = goldBefore
        log:Later(700, function()
            log:Add("bought", { item = item.name, price = item.price, isGood = success == true, error = errorText, paid = before - GetGold(),
                state = item.state })
        end)
    end })
end

-- The Sell page ------------------------------------------------------------------------------------------

local batches = {} -- listings asked for and not over yet

local function OnListed(_, offer, success, errorText)
    local batch, index
    for i, other in ipairs(batches) do
        if other.quantity == offer.quantity and other.total == offer.price then batch, index = other, i break end
    end
    if not batch then
        log:Add("listed", { isUnknown = true, isGood = success == true, error = errorText, quantity = offer.quantity, price = offer.price })
        return
    end
    batch.left = batch.left - 1
    if success then batch.good = batch.good + 1 end
    if errorText and errorText ~= Store.DROPPED or not batch.error then batch.error = errorText end
    if batch.left > 0 then return end
    table.remove(batches, index)
    local ms = GetGameTimeMilliseconds() - batch.atMs
    log:Later(1500, function()
        log:Add("listed", {
            item = batch.item, from = batch.from, quantity = batch.quantity, asked = batch.times, good = batch.good, price = offer.price,
            error = batch.error, ms = ms, before = batch.before, after = CountEverywhere(batch.link), isPart = batch.isPart,
            -- With another one of the same item under way the numbers can't be told apart.
            isAlone = batch.isAlone and #batches == 0, guild = batch.guild, used = Store.GetListingCounts(batch.guild), usedBefore = batch.used,
            isVoucher = batch.isVoucher,
        })
    end)
end

-- Follows the visits to the bank: the window has to stay, and the bank's own mustn't show.
local isFollowing = false
local function FollowBankVisits()
    if isFollowing then return end
    isFollowing = true
    local trip = nil
    EVENT_MANAGER:RegisterForUpdate(ADDON_NAME .. "Bank", 100, function()
        log:Try("bank visit", function()
            if Store.IsAtBank() then
                trip = trip or { atMs = GetGameTimeMilliseconds(), windowStayed = true, bankShown = false }
                if not IsOpen() then trip.windowStayed = false end
                if ZO_PlayerBank and not ZO_PlayerBank:IsHidden() then trip.bankShown = true end
            elseif trip then
                log:Add("bank visit", { ms = GetGameTimeMilliseconds() - trip.atMs, windowStayed = trip.windowStayed, bankShown = trip.bankShown,
                    isStoreBack = GetInteractionType() == INTERACTION_TRADINGHOUSE, isClosed = not IsOpen() })
                trip = nil
            elseif Store.CountRequests("post") == 0 then
                isFollowing = false
                EVENT_MANAGER:UnregisterForUpdate(ADDON_NAME .. "Bank")
            end
        end)
    end)
end

local BAG_NAMES = { [BAG_BACKPACK] = "backpack", [BAG_BANK] = "bank", [BAG_SUBSCRIBER_BANK] = "bank", [BAG_VIRTUAL] = "craft bag" }

local function WatchSell()
    log:Watch(Store, "GetSellItems", { After = function(returned, bagId, text, category, itemType)
        if text and text ~= "" then
            log:Count("bag searched", bagId, { bag = BAG_NAMES[bagId], items = #returned[1] })
        else
            log:Count("bag", string.format("%s %s %s", bagId, tostring(category), tostring(itemType)),
                { bag = BAG_NAMES[bagId], category = category, itemType = itemType, items = #returned[1] })
        end
    end })
    log:Watch(Store, "GetStartingOffer", { After = function(returned, item)
        local quantity, unitPrice, from = unpack(returned, 1, 3)
        local last, ours = Store.GetLastPrice(item.link), item.unitPrice
        local priceType, percent = AT.sv.listingPriceType, AT.sv.listingPricePercent
        local base = AT.GetPriceOfType(item.link, priceType)
        base = base and base / Store.GetUnitCount(item.link, 1)
        if from == "ours" and (priceType ~= "average" or percent ~= 0) then
            log:Count("adjusted price", priceType .. percent, { item = item.name, each = unitPrice, base = base,
                priceType = priceType, percent = percent })
        end
        if item.stackCount > 1 and not AT.sv.lastQuantities[GetWorldName()][Store.GetPriceName(item.link)] then
            log:Count("first quantity", item.name, { item = item.name, quantity = quantity, most = item.maxQuantity,
                isBulk = Store.IsBulkItem(item.link) })
        end
        log:Later(100, function()
            local form = AdvancedTraderStorePageSell.panel.form
            local isStillShown = not form:IsHidden() and form.picked.name:GetText() == item.name
            log:Count("picked", from .. (item.stackCount == 1 and " single" or ""), { item = item.name, from = from, quantity = quantity,
                each = unitPrice, last = last, ours = ours, base = base, percent = percent, stack = item.stackCount, button = Store.Sell.GetListText(),
                lines = #AT.GetSpreadTexts(item.link) + #AT.GetSourceTexts(item.link),
                isRoom = isStillShown and Store.pageHeight >= 700, areDetailsShown = not form.details:IsHidden() })
        end)
    end })
    log:Watch(Store, "ListItem", { Before = function(guildId, item, quantity, unitPrice, times)
        local isAlone = true
        for _, other in ipairs(batches) do if other.link == item.link then isAlone = false end end
        batches[#batches + 1] = {
            item = item.name, link = item.link, from = BAG_NAMES[item.bagId], quantity = quantity, times = times, left = times, good = 0,
            total = Store.GetTotal(item.link, quantity, unitPrice), before = CountEverywhere(item.link), isAlone = isAlone,
            isPart = quantity * times < item.stackCount, atMs = GetGameTimeMilliseconds(), guild = guildId,
            used = Store.GetListingCounts(guildId), isVoucher = Store.GetUnitCount(item.link, 1) > 1,
        }
        log:Add("list", { item = item.name, from = BAG_NAMES[item.bagId], quantity = quantity, times = times, each = unitPrice, waiting = #batches })
    end })
    log:Watch(Store, "OnListed", { After = OnListed })
    log:Watch(Store, "WithdrawFromBank", { Before = FollowBankVisits })
    log:Watch(Store, "ToggleItemGroup", { After = function(_, heading)
        log:Count("group", tostring(heading.isCollapsed), { name = heading.name, wasClosed = heading.isCollapsed == true,
            canClose = heading.canCollapse == true })
    end })
end

-- My listings --------------------------------------------------------------------------------------------

local function WatchListings()
    log:Watch(Store, "RefreshListings", { After = function(_, guildId)
        local list = guildId and Store.GetListings(guildId)
        if not list then return end
        log:Count("listings", string.format("%s %d %s", guildId, #list.items, tostring(page)),
            { guild = guildId, items = #list.items, count = list.count, max = list.max, page = page })
    end })
    log:Watch(Store.Listings, "Cancel", { Before = function(item) log:Add("take down asked", { item = item.name, price = item.price }) end })
    local before = nil
    log:Watch(Store, "CancelListing", { Before = function(item) before = Store.GetListingCounts(item.guildId) end })
    log:Watch(Store, "OnCanceled", { After = function(_, item, success, errorText)
        local used = before
        log:Later(700, function()
            log:Add("taken down", { item = item.name, isGood = success == true, error = errorText, usedBefore = used,
                used = Store.GetListingCounts(item.guildId) })
        end)
    end })
end

-- Tooltips and preview -----------------------------------------------------------------------------------

local function IsGear(link)
    local itemType = GetItemLinkItemType(link)
    return itemType == ITEMTYPE_WEAPON or itemType == ITEMTYPE_ARMOR
end

-- Where a tooltip is: "left" or "right" of the window, or "over" it.
local function GetSide(control)
    if control:GetRight() <= Store.window:GetLeft() + 10 then return "left" end
    if control:GetLeft() >= Store.window:GetRight() - 10 then return "right" end
    return "over"
end

local function CheckTooltip(item, isCompared, ofPage)
    if not IsOpen() or ItemTooltip:IsHidden() then return end
    local left, right = Store.window:GetLeft(), GuiRoot:GetWidth() - Store.window:GetRight()
    local other = ComparativeTooltip1
    local data = {
        page = ofPage, side = GetSide(ItemTooltip), wanted = left >= right and "left" or "right", isGear = IsGear(item.link), item = item.name,
        isOnScreen = ItemTooltip:GetLeft() >= -5 and ItemTooltip:GetRight() <= GuiRoot:GetWidth() + 5,
        isRoomForTwo = math.max(left, right) >= Store.TOOLTIP_SPACE, isCompared = isCompared == true, compared = "none",
    }
    if other and not other:IsHidden() then
        data.compared = GetSide(other)
        data.isComparedApart = other:GetRight() <= ItemTooltip:GetLeft() + 10 or other:GetLeft() >= ItemTooltip:GetRight() - 10
    end
    log:Count("tooltip", table.concat({ ofPage, data.side, data.wanted, tostring(data.isGear), data.compared,
        tostring(data.isComparedApart), tostring(data.isOnScreen) }, " "), data)
end

local function WatchTooltips()
    local wanted = 0
    log:Watch(Store.Widgets, "ShowItemTooltip", { After = function(_, _, item, isCompared)
        wanted = wanted + 1
        local this, ofPage = wanted, page
        log:Later(250, function() if this == wanted and ofPage then CheckTooltip(item, isCompared, ofPage) end end)
    end })
    log:Watch(Store.Widgets, "HideItemTooltip", { Before = function() wanted = wanted + 1 end })
    -- In every menu, once for each way they can look; with the text, to compare the numbers.
    log:Watch(AT, "GetTooltipTexts", { After = function(returned, link)
        local price, blocks = returned[1], returned[2] or {}
        local current = SCENE_MANAGER:GetCurrentScene()
        local menu = current and current:GetName() or "?"
        local has = { spreads = AT.sv.showTooltipSpreads == true, sources = AT.sv.showTooltipSources == true }
        local text = price and table.concat({ price, unpack(blocks) }, "\n"):gsub("|c%x%x%x%x%x%x", ""):gsub("|r", "")
        local guilds = text and text:find("Your guilds", 1, true) ~= nil
        log:Count("price lines", table.concat({ menu, tostring(price ~= nil), tostring(has.spreads), tostring(has.sources), tostring(guilds) }, " "),
            { menu = menu, hasPrice = price ~= nil, spreads = has.spreads, sources = has.sources, hasGuilds = guilds, blocks = #blocks,
              link = link, text = text })
    end })
end

local function WatchPreview()
    log:Watch(Store, "Preview", { After = function(_, item)
        local ofPage = page
        log:Later(1000, function()
            log:Count("preview", string.format("%s %s %s", tostring(ofPage), tostring(Store.IsPreviewing()), tostring(Store.IsWindowAside())), {
                item = item.name, page = ofPage, isPreviewing = Store.IsPreviewing(), isAside = Store.IsWindowAside(),
                isCamera = not IsInteractionUsingInteractCamera(), isWindowHidden = Store.window:IsHidden(),
            })
        end)
    end })
    log:Watch(Store, "ToggleWindow", { After = function()
        if not Store.IsPreviewing() then return end
        local isAside = Store.IsWindowAside()
        log:Later(300, function()
            if not Store.IsPreviewing() or Store.IsWindowAside() ~= isAside then return end
            log:Count("window aside", tostring(isAside), { isAside = isAside, isWindowHidden = Store.window:IsHidden(),
                isHandleHidden = Store.handle:IsHidden(), isCamera = not IsInteractionUsingInteractCamera() })
        end)
    end })
    local wasPreviewing, wasAside = false, false
    log:Watch(Store, "EndPreview", {
        Before = function() wasPreviewing, wasAside = Store.IsPreviewing(), Store.IsWindowAside() end,
        After = function(_, isClosing)
            if not wasPreviewing then return end
            local aside, opening = wasAside, openings
            log:Later(700, function()
                if Store.IsPreviewing() or opening ~= openings then return end -- another one has begun
                log:Add("preview ended", { isClosing = isClosing == true, wasAside = aside, isStoreOpen = IsOpen(),
                    isWindowShown = not Store.window:IsHidden(), isStoreCamera = IsInteractionUsingInteractCamera() })
            end)
        end,
    })
end

-- Start --------------------------------------------------------------------------------------------------

local function OnStarted()
    local world = GetWorldName()
    local saved = AdvancedTraderVars or {}
    log:Add("started", {
        isStoreOn = Store.isInstalled == true, isAgsOn = AwesomeGuildStore ~= nil, isPerServer = saved[world] ~= nil, isOldPlaceEmpty = saved.Default == nil,
        lastPrices = CountOf(AT.sv.lastPrices[world]), savedSearches = #Store.GetSavedSearches(), recentSearches = #Store.GetHistory(),
        hasClientData = AdvancedTraderData ~= nil, historyBlocked = AT.historyBlocked, bankOpen = IsBankOpen(),
    })
end

EVENT_MANAGER:RegisterForEvent(ADDON_NAME, EVENT_ADD_ON_LOADED, function(_, addOnName)
    if addOnName ~= ADDON_NAME then return end
    EVENT_MANAGER:UnregisterForEvent(ADDON_NAME, EVENT_ADD_ON_LOADED)
    EVENT_MANAGER:RegisterForEvent(ADDON_NAME, EVENT_PLAYER_ACTIVATED, function()
        EVENT_MANAGER:UnregisterForEvent(ADDON_NAME, EVENT_PLAYER_ACTIVATED)
        log:Try("start", OnStarted)
    end)
    log:WatchSettings(AT.sv, SETTINGS)
    log:Watch(AT, "Print", { After = function(_, text, ...)
        log:Add("chat", { text = select("#", ...) > 0 and string.format(text, ...) or text })
    end })
    log:Try("tooltips", WatchTooltips)
    if not Store.isInstalled then return end

    scene = SCENE_MANAGER:GetScene("advancedTraderStore")
    scene:RegisterCallback("StateChange", function(...) log:Try("window", OnSceneStateChange, ...) end)
    INTERACT_WINDOW:RegisterCallback("Shown", function() log:Try("talk", OnTalk) end)
    for name, Start in pairs({ window = WatchWindow, answers = WatchAnswers, browse = WatchBrowse, sell = WatchSell,
        listings = WatchListings, preview = WatchPreview }) do
        log:Try(name, Start)
    end
    log:WatchFrames(150, IsOpen)
end)
