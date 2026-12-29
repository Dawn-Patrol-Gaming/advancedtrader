-- The page for listing items. Its layout is in Sell.xml.
--
-- One click picks an item, with your last price filled in or, if you never listed it, AdvancedTrader's.
-- After listing it the next item is picked, so a bag can be worked through with the List key.

local AT = AdvancedTrader
local Store = AT.Store
local Widgets = Store.Widgets
local COLORS = Widgets.COLORS

local Sell = {}
Store.Sell = Sell

local REFRESH_TIMER = AT.name .. "StoreBag"
local WIDTH_BESIDE_ICONS = 824 -- in Sell.xml: the form, the three bags, the spaces, and 130 to type a name

local page, form
local BAGS = {
    { key = "backpack", bagId = BAG_BACKPACK, name = "backpack", IsAvailable = function() return true end },
    { key = "bank", bagId = BAG_BANK, name = "bank", IsAvailable = Store.IsBankAvailable },
    { key = "craftBag", bagId = BAG_VIRTUAL, name = "craft bag", IsAvailable = function() return HasCraftBagAccess() end },
}
local bag = BAGS[1]
local filterText = ""
local category, itemType = ITEM_TYPE_DISPLAY_CATEGORY_ALL, nil -- what the icons are set to, see Groups.lua
local sortKey, sortDescending = "total", true
local items = {} -- as shown, so without what's in collapsed groups
local listing = {} -- [item id] = how many listings of it are still to be made

-- The listing being made: item, quantity, unitPrice (not rounded, so that a total typed in stays exact), and
-- times, how many of these listings to make from the stack.
local offer = nil

local function GetUnits()
    return Store.GetUnitCount(offer.item.link, offer.quantity)
end

local PRICE_NOTES = {
    last = "Your last price", ours = "AdvancedTrader's price", vendor = "No price known; three times the vendor price",
}

-- As often as the quantity fits into the stack and there are listings left.
local function GetMaxTimes()
    local max = math.floor(offer.item.stackCount / offer.quantity)
    local count, limit = Store.GetListingCounts(Store.guildId)
    if count then max = math.min(max, limit - count - Store.CountRequests("post")) end
    return math.max(max, 1)
end

local function GetTimes()
    return math.min(offer.times, GetMaxTimes())
end

function Sell.GetListText()
    local times = offer and GetTimes() or 1
    return times > 1 and string.format("List it %d times", times) or "List it"
end

-- The number of listings and what depends on it. What's being typed in the other fields is left alone.
local function UpdateTimes(source)
    if not offer then return end
    local times, max = GetTimes(), GetMaxTimes()
    form.times.SetValue(tostring(times), source == nil)
    if source ~= "timesSlider" or max == 1 then
        form.timesSlider.SetRange(1, math.max(max, 2), 1, times)
        form.timesSlider:SetEnabled(max > 1)
    end
    form.timesCaption:SetText(max > 1 and string.format("Listings of %d, up to %d", offer.quantity, max) or "Listings")
    form.totalCaption:SetText(times > 1 and "Total of each listing" or "Total")

    local fee, cut, profit = GetTradingHousePostPriceInfo(Store.GetTotal(offer.item.link, offer.quantity, offer.unitPrice))
    form.fees:SetText(string.format("Listing fee %s\nStore's cut %s", AT.FormatGold(fee * times), AT.FormatGold(cut * times)))
    form.profit:SetText("You get " .. AT.FormatGold(profit * times)
        .. (times > 1 and string.format(" (%d x %s)", times, AT.FormatGold(profit)) or ""))
    form.list.label:SetText(Sell.GetListText())
end

-- What's known about the item's price, below the form: all sources together, then each of them. The same as on the
-- item's tooltip. A block that doesn't fit into the height of the window is left out.
local DETAILS_TOP, DETAILS_BOTTOM = 560, 40 -- in Sell.xml: where they start, and the listings used below them
local DETAIL_HEIGHT, DETAIL_GAP, FIRST_DETAIL = 22, 8, 32
local detailRows, detailsOf = {}, nil

local function ShowDetails(itemLink)
    if itemLink == detailsOf then return end
    detailsOf = itemLink
    local space = Store.pageHeight - DETAILS_TOP - DETAILS_BOTTOM
    local y, used = FIRST_DETAIL, 0
    for _, block in ipairs({ AT.GetSpreadTexts(itemLink), AT.GetSourceTexts(itemLink) }) do
        if #block > 0 and y + #block * DETAIL_HEIGHT <= space then
            for _, entry in ipairs(block) do
                used = used + 1
                local row = detailRows[used]
                if not row then
                    row = CreateControlFromVirtual("$(parent)Detail", form.details, "AdvancedTrader_PriceDetail", used)
                    Widgets.FindParts(row, "Name", "Text")
                    detailRows[used] = row
                end
                row:ClearAnchors()
                row:SetAnchor(TOPLEFT, form.details, TOPLEFT, 0, y)
                row.name:SetText(entry.name)
                row.text:SetText(entry.text)
                y = y + DETAIL_HEIGHT
            end
            y = y + DETAIL_GAP
        end
    end
    for i, row in ipairs(detailRows) do row:SetHidden(i > used) end
    form.details:SetHidden(used == 0)
    form.details.caption:SetText(Store.GetVoucherCount(itemLink) and "Prices for the whole writ" or "Prices for one")
end

-- "Suggested price, 14,883 sales", or "5% under lowest; suggested price": there's room for one line.
local function DescribeSuggested(itemLink)
    local basis, choice = AT.DescribePrice(itemLink), Store.DescribeListingPrice()
    return basis and choice and choice .. "; " .. basis:match("^[^,]+") or basis
end

-- The number of items a stack counts for and what one costs is shown in three ways that follow each other:
-- price each, total and the sliders. source: the one being changed by hand.
local function UpdateForm(source)
    form:SetHidden(offer == nil)
    page.panel.hint:SetHidden(offer ~= nil)
    if not offer then return end
    local item, units = offer.item, GetUnits()
    local total = Store.GetTotal(item.link, offer.quantity, offer.unitPrice)
    form.quantity.SetValue(tostring(offer.quantity), source ~= "quantity")
    form.unitPrice.SetValue(Widgets.NumberText(offer.unitPrice), source ~= "unitPrice")
    form.total.SetValue(tostring(total), source ~= "total")
    if source ~= "quantitySlider" then
        form.quantitySlider.SetRange(1, math.max(item.maxQuantity, 2), 1, offer.quantity)
        form.quantitySlider:SetEnabled(item.maxQuantity > 1)
    end
    if source ~= "priceSlider" then
        local top = math.max(offer.unitPrice * 2, (item.unitPrice or 0) * 2, 10)
        form.priceSlider.SetRange(0, top, top > 200 and 1 or 0.01, offer.unitPrice)
    end

    UpdateTimes(source)
    ShowDetails(item.link)

    local last, ours, suggested = Store.GetLastPrice(item.link), item.unitPrice, Store.GetListingPrice(item.link)
    form.lastPrice.SetEnabled(last ~= nil)
    form.lastPrice.label:SetText(last and "Last: " .. Widgets.FormatUnitPrice(last) or "Never listed")
    form.ourPrice.SetEnabled(suggested ~= nil)
    form.ourPrice.label:SetText(suggested and "Suggested: " .. Widgets.FormatUnitPrice(suggested) or "No price known")
    local note = offer.from == "ours" and DescribeSuggested(item.link) or PRICE_NOTES[offer.from]
    form.priceNote:SetText(note and note:gsub("^%l", string.upper) or "")

    local difference = ours and ours > 0 and zo_round((offer.unitPrice / ours - 1) * 100)
    form.compare:SetText(not difference and "" or difference == 0 and "At AdvancedTrader's price"
        or string.format("%d%% %s AdvancedTrader's price", math.abs(difference), difference > 0 and "above" or "below"))
    form.compare:SetColor(unpack(difference and math.abs(difference) >= 50 and COLORS.warning or COLORS.dim))
    form.eachCaption:SetText(units ~= offer.quantity and "Price per voucher" or "Price each")
end

local function SetQuantity(quantity, source)
    if not offer or not quantity then return end
    offer.quantity = zo_clamp(zo_round(quantity), 1, offer.item.maxQuantity)
    UpdateForm(source)
end

local function SetTimes(times, source)
    if not offer or not times then return end
    offer.times = zo_clamp(zo_round(times), 1, GetMaxTimes())
    UpdateTimes(source)
    Store.UpdateKeybinds()
end

local function SetUnitPrice(price, source, from)
    if not offer or not price then return end
    offer.unitPrice, offer.from = price, from
    UpdateForm(source)
end

local function SetTotal(total)
    if not offer or not total then return end
    SetUnitPrice(total / GetUnits(), "total")
end

local function CanList()
    if not offer then return false end
    if not Store.CanSell() then return false, "You can't sell in this store" end
    local count, max = Store.GetListingCounts(Store.guildId)
    if count and count + Store.CountRequests("post") >= max then
        return false, string.format("All %d of your listings here are taken", max)
    end
    -- Another guild was just chosen. Without waiting for this an item could leave the bank for nothing.
    if not count and Store.CountRequests("listings") > 0 then return false, "Counting your listings here..." end
    if listing[offer.item.id] then return false, "Being listed..." end
    return true
end

local function UpdateStatus()
    if not Store.IsAtBank() then
        local count, max = Store.GetListingCounts(Store.guildId)
        page.panel.counts:SetText(count and string.format("%d of %d listings used", count, max) or "")
    end
    UpdateTimes("status") -- the number of listings left may have changed
    local canList, reason = CanList()
    form.list.SetEnabled(canList)
    form.problem:SetText(reason or "")
    Store.UpdateKeybinds()
end

local function Pick(item)
    if item then
        local quantity, unitPrice, from = Store.GetStartingOffer(item)
        offer = { item = item, quantity = quantity, unitPrice = unitPrice, from = from, times = 1 }
        Widgets.FillItemCell(form.picked, item,
            string.format("%s in your %s", ZO_CommaDelimitNumber(item.stackCount), bag.name))
        form.picked.name:SetText(item.name) -- the line below it has the count
    else
        offer = nil
    end
    UpdateForm()
    page.items.Refresh()
    UpdateStatus()
end

local SORT_VALUES = {
    name = function(item) return zo_strlower(item.name) end,
    unitPrice = function(item) return item.unitPrice or 0 end,
    stackCount = function(item) return item.stackCount end,
    total = function(item) return item.total or 0 end,
}

local function SortItems(found)
    local GetValue = SORT_VALUES[sortKey]
    table.sort(found, function(a, b)
        local valueA, valueB = GetValue(a), GetValue(b)
        if valueA ~= valueB then
            if sortDescending then return valueA > valueB end
            return valueA < valueB
        end
        if a.bagId ~= b.bagId then return a.bagId < b.bagId end
        return a.slotIndex < b.slotIndex
    end)
end

local function UpdateItems(stayThere)
    EVENT_MANAGER:UnregisterForUpdate(REFRESH_TIMER)
    local found = Store.GetSellItems(bag.bagId, filterText, category, itemType)
    SortItems(found)
    page.header.SetSort(sortKey, sortDescending)
    local rows
    rows, items = Store.GroupItems(found, filterText ~= "")
    page.items.Show(rows, stayThere)
    page.none:SetHidden(#rows > 0)
    -- Keep what's being worked on, unless it's gone or not all of it is left.
    if offer then
        for _, item in ipairs(found) do
            if item.id == offer.item.id and item.link == offer.item.link then
                offer.item = item
                SetQuantity(offer.quantity)
                UpdateStatus()
                return
            end
        end
        Pick(nil)
    end
    UpdateStatus()
end

-- The item after this one in the list that isn't being listed already.
local function NextItem(item)
    local found = false
    for _, other in ipairs(items) do
        if found and not listing[other.id] then return other end
        found = found or other.id == item.id
    end
    return nil
end

function Sell.List()
    if not CanList() then return end
    local item, times = offer.item, GetTimes()
    listing[item.id] = times
    local nextItem = NextItem(item)
    Store.ListItem(Store.guildId, item, offer.quantity, offer.unitPrice, times, function(success, errorText, listed, left)
        listing[item.id] = left > 0 and left or nil
        Store.OnListed(listed, success, errorText)
        if Store.IsPageShown("sell") then UpdateItems(true) end
    end)
    Pick(nextItem)
end

function Sell.GetHovered()
    local item = page and page.items.GetHovered()
    return item and not item.isHeading and item or nil
end

function Sell.CanList()
    return (CanList())
end

-- The choice with this value, or the first one, which is everything.
local function FindChoice(choices, value)
    for _, choice in ipairs(choices) do
        if choice.value == value then return choice end
    end
    return choices[1]
end

-- Shows the types in the chosen category; all of them are wanted unless one is given.
local function SetCategory(newCategory, categoryName, wantedType)
    category = newCategory
    local types = Store.GetItemTypes(category)
    itemType = FindChoice(types, wantedType).value
    page.types.SetChoices(types, itemType, categoryName)
end

local function RememberFilters()
    AT.sv.storeSellFilters[bag.key] = { category = category, itemType = itemType }
end

-- With the category and type it had last; every bag has its own.
local function SetBag(newBag)
    bag = newBag
    for _, other in ipairs(BAGS) do page[other.key].SetOn(other == bag) end
    local categories = Store.GetItemCategories(bag.bagId)
    -- In a small window the icons get closer together, so that there's room to type a name.
    page.categories:SetWidth(zo_clamp(Store.pageWidth - WIDTH_BESIDE_ICONS, 100, #categories * Widgets.ICON_STEP))
    local last = AT.sv.storeSellFilters[bag.key] or {}
    local choice = FindChoice(categories, last.category)
    page.categories.SetChoices(categories, choice.value)
    SetCategory(choice.value, choice.name, last.itemType)
end

local function ShowBag(newBag)
    AT.sv.storeSellBag = newBag.key
    SetBag(newBag)
    Pick(nil)
    UpdateItems()
end

local function SetSort(key)
    if sortKey == key then
        sortDescending = not sortDescending
    else
        sortKey, sortDescending = key, key ~= "name"
    end
    AT.sv.storeSellSort = { key = sortKey, descending = sortDescending }
    UpdateItems()
end

-- Setting it up -------------------------------------------------------------------------------------

local function SetUpItems()
    for _, choice in ipairs(BAGS) do
        Widgets.SetUpButton(page[choice.key], function() ShowBag(choice) end)
    end
    Widgets.AddTooltip(page.bank, function()
        return not Store.IsBankAvailable() and "Your bank can only be reached at a banker, not at a guild trader" or nil
    end)
    Widgets.SetUpIconRow(page.categories, function(value, name)
        SetCategory(value, name)
        RememberFilters()
        UpdateItems()
    end)
    Widgets.SetUpIconRow(page.types, function(value)
        itemType = value
        RememberFilters()
        UpdateItems()
    end)
    Widgets.SetUpField(page.filter, function(text)
        filterText = text
        UpdateItems()
    end)
    Widgets.SetUpHeader(page.header, { Total = "total", StackCount = "stackCount", UnitPrice = "unitPrice", Name = "name" },
        SetSort)
    Widgets.SetUpList(page.items, {
        template = "AdvancedTrader_SellRow", rowHeight = 50,
        parts = { "Icon", "Name", "Note", "Total", "StackCount", "UnitPrice" },
        Fill = function(row, item)
            local last, left = Store.GetLastPrice(item.link), listing[item.id]
            Widgets.FillItemCell(row, item, left and (left > 1 and string.format("Being listed, %d to go...", left) or "Being listed...")
                or last and "Last listed at " .. Widgets.FormatUnitPrice(last) or "")
            row.total:SetText(item.total and AT.FormatGold(item.total) or "-")
            row.stackCount:SetText(ZO_CommaDelimitNumber(item.stackCount))
            row.unitPrice:SetText(item.unitPrice and Widgets.FormatUnitPrice(item.unitPrice) or "-")
            row:SetAlpha(left and 0.45 or 1)
        end,
        IsChosen = function(item) return offer ~= nil and offer.item.id == item.id end,
        OnEnter = function(row, item)
            Widgets.ShowItemTooltip(row, item, true)
            Store.UpdateKeybinds()
        end,
        OnExit = function()
            Widgets.HideItemTooltip()
            Store.UpdateKeybinds()
        end,
        OnClick = function(item, mouseButton, row)
            if mouseButton ~= MOUSE_BUTTON_INDEX_RIGHT then
                if not listing[item.id] then Pick(item) end
                return
            end
            ClearMenu()
            Store.AddPreviewToMenu(item)
            AddMenuItem("See what others ask for it", function()
                Store.ShowPage("browse")
                Store.Browse.SearchForItem(item)
            end)
            AddMenuItem("Link in chat", function() Widgets.LinkInChat(item.link) end)
            ShowMenu(row)
        end,
        heading = {
            template = "AdvancedTrader_HeadingRow", rowHeight = 30, parts = { "Mark", "Name" },
            Fill = function(row, heading)
                row.name:SetText(string.format("%s (%d)", heading.name, heading.count))
                row.mark:SetHidden(not heading.canCollapse)
                row.mark:SetTexture(heading.isCollapsed and "EsoUI/Art/Buttons/plus_up.dds" or "EsoUI/Art/Buttons/minus_up.dds")
            end,
            OnClick = function(heading)
                Store.ToggleItemGroup(heading)
                UpdateItems(true)
            end,
        },
    })
end

local function SetUpForm()
    Widgets.FindParts(form, "Picked", "QuantitySlider", "Quantity", "TimesCaption", "TimesSlider", "Times", "EachCaption",
        "PriceSlider", "UnitPrice", "LastPrice", "OurPrice", "PriceNote", "TotalCaption", "Total", "Compare", "Fees", "Profit",
        "List", "Problem", "Details", "Line")
    Widgets.FindParts(form.picked, "Icon", "Name", "Note")
    Widgets.FindParts(form.details, "Caption", "Line")
    form.line:SetHeight(Widgets.GetLineSize())
    form.details.line:SetHeight(Widgets.GetLineSize())

    local function SetUpNumber(field, OnChange, isWhole)
        Widgets.SetUpField(field, function(text)
            local number = Widgets.ParseNumber(text)
            if number and isWhole then number = zo_round(number) end
            OnChange(number)
        end)
        field.OnLeave = function() UpdateForm() end -- shows what was made of it, say 50 for 500 when there are 50
    end
    SetUpNumber(form.quantity, function(number) SetQuantity(number, "quantity") end, true)
    SetUpNumber(form.times, function(number) SetTimes(number, "times") end, true)
    SetUpNumber(form.unitPrice, function(number) SetUnitPrice(number, "unitPrice") end)
    SetUpNumber(form.total, SetTotal, true)
    Widgets.SetUpSlider(form.quantitySlider, function(value) SetQuantity(value, "quantitySlider") end)
    Widgets.SetUpSlider(form.timesSlider, function(value) SetTimes(value, "timesSlider") end)
    Widgets.SetUpSlider(form.priceSlider, function(value)
        SetUnitPrice(value >= 100 and zo_round(value) or AT.RoundPrice(value), "priceSlider")
    end)

    Widgets.SetUpButton(form.lastPrice, function() SetUnitPrice(Store.GetLastPrice(offer.item.link), nil, "last") end)
    Widgets.AddTooltip(form.lastPrice, "Use the price you last asked")
    Widgets.SetUpButton(form.ourPrice, function() SetUnitPrice(Store.GetListingPrice(offer.item.link), nil, "ours") end)
    Widgets.AddTooltip(form.ourPrice, function()
        local basis = offer and DescribeSuggested(offer.item.link)
        return basis and "Use AdvancedTrader's price: " .. basis or nil
    end)
    Widgets.SetUpButton(form.list, Sell.List)
end

function Sell.SetUp(control)
    page = control
    Widgets.FindParts(page, "Panel", "Backpack", "Bank", "CraftBag", "Categories", "Types", "Filter", "Header", "Items", "None")
    Widgets.FindParts(page.panel, "Form", "Hint", "Counts")
    form = page.panel.form
    Widgets.SetUpBorder(page.panel)
    SetUpItems()
    SetUpForm()
    if AT.sv.storeSellSort then sortKey, sortDescending = AT.sv.storeSellSort.key, AT.sv.storeSellSort.descending end
    SetBag(BAGS[1])

    -- Something came into the bag, was sold or moved while the page is open. In bursts, so with a pause.
    EVENT_MANAGER:RegisterForEvent(REFRESH_TIMER, EVENT_INVENTORY_SINGLE_SLOT_UPDATE, function()
        if not Store.IsPageShown("sell") then return end
        EVENT_MANAGER:UnregisterForUpdate(REFRESH_TIMER)
        EVENT_MANAGER:RegisterForUpdate(REFRESH_TIMER, 300, function()
            Store.ForgetItemGroups()
            UpdateItems(true)
        end)
    end)
end

-- When a store opens: the bag chosen last, if it can be reached here.
function Sell.ChooseFirstBag()
    local first = BAGS[1]
    for _, choice in ipairs(BAGS) do
        if choice.key == AT.sv.storeSellBag and choice.IsAvailable() then first = choice end
    end
    SetBag(first)
end

function Sell.Refresh()
    page.craftBag:SetHidden(not HasCraftBagAccess())
    page.bank.SetEnabled(Store.IsBankAvailable())
    if not bag.IsAvailable() then SetBag(BAGS[1]) end
    Store.ForgetItemGroups()
    UpdateItems(true)
    -- This also tells how many listings are used, which the game only knows for the store it's in.
    if Store.IsReady() and Store.CanSell() and not (Store.GetListings(Store.guildId) and Store.AreCountsCurrent(Store.guildId)) then
        Store.FetchListings(Store.guildId, function() UpdateStatus() end)
    end
end

function Sell.Hide()
    EVENT_MANAGER:UnregisterForUpdate(REFRESH_TIMER)
    offer = nil
    UpdateForm()
end

Sell.OnRequestsChanged = UpdateStatus
