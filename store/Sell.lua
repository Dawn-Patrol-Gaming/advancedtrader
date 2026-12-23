-- The page for listing items: what you can sell on the left, the listing being made on the right.
--
-- One click picks an item, with your last price filled in or, if you never listed it, AdvancedTrader's.
-- After listing it the next item is picked, so a bag can be worked through with the List key.

local AT = AdvancedTrader
local Store = AT.Store
local Widgets = Store.Widgets
local COLORS, FONTS = Widgets.COLORS, Widgets.FONTS

local Sell = {}
Store.Sell = Sell

local REFRESH_TIMER = AT.name .. "StoreBag"
local RIGHT_WIDTH, GAP = 380, 10
local TOP_HEIGHT, HEADER_HEIGHT, ROW_HEIGHT = 34, 26, 46

local page
local bagId = BAG_BACKPACK
local filterText = ""
local sortKey, sortDescending = "total", true
local items = {}
local listing = {} -- [item id] = true while it's being listed

-- The listing being made: item, quantity, unitPrice (not rounded, so that a total typed in stays exact).
local offer = nil

local function GetUnits()
    return Store.GetUnitCount(offer.item.link, offer.quantity)
end

local PRICE_NOTES = {
    last = "Your last price", ours = "AdvancedTrader's price", vendor = "No price known; three times the vendor price",
}

-- The number of items a stack counts for and what one costs is shown in three ways that follow each other:
-- price each, total and the sliders. source: the one being changed by hand.
local function UpdateForm(source)
    page.form:SetHidden(offer == nil)
    page.hint:SetHidden(offer ~= nil)
    if not offer then return end
    local item, units = offer.item, GetUnits()
    local total = Store.GetTotal(item.link, offer.quantity, offer.unitPrice)
    page.quantity.SetValue(tostring(offer.quantity), source ~= "quantity")
    page.unitPrice.SetValue(Widgets.NumberText(offer.unitPrice), source ~= "unitPrice")
    page.total.SetValue(tostring(total), source ~= "total")
    if source ~= "quantitySlider" then
        page.quantitySlider.SetRange(1, math.max(item.maxQuantity, 2), 1, offer.quantity)
        page.quantitySlider:SetEnabled(item.maxQuantity > 1)
    end
    if source ~= "priceSlider" then
        local top = math.max(offer.unitPrice * 2, (item.unitPrice or 0) * 2, 10)
        page.priceSlider.SetRange(0, top, top > 200 and 1 or 0.01, offer.unitPrice)
    end

    local fee, cut, profit = GetTradingHousePostPriceInfo(total)
    page.fees:SetText(string.format("Listing fee %s\nStore's cut %s", AT.FormatGold(fee), AT.FormatGold(cut)))
    page.profit:SetText("You get " .. AT.FormatGold(profit))

    local last, ours = Store.GetLastPrice(item.link), item.unitPrice
    page.lastPrice.SetEnabled(last ~= nil)
    page.lastPrice.label:SetText(last and "Last: " .. Widgets.FormatUnitPrice(last) or "Never listed")
    page.ourPrice.SetEnabled(ours ~= nil)
    page.ourPrice.label:SetText(ours and "Suggested: " .. Widgets.FormatUnitPrice(ours) or "No price known")
    local note = offer.from == "ours" and AT.DescribePrice(item.link) or PRICE_NOTES[offer.from]
    page.priceNote:SetText(note and note:gsub("^%l", string.upper) or "")

    local difference = ours and ours > 0 and zo_round((offer.unitPrice / ours - 1) * 100)
    page.compare:SetText(not difference and "" or difference == 0 and "At AdvancedTrader's price"
        or string.format("%d%% %s AdvancedTrader's price", math.abs(difference), difference > 0 and "above" or "below"))
    page.compare:SetColor(unpack(difference and math.abs(difference) >= 50 and COLORS.warning or COLORS.dim))
    page.eachCaption:SetText(units ~= offer.quantity and "Price per voucher" or "Price each")
end

local function SetQuantity(quantity, source)
    if not offer or not quantity then return end
    offer.quantity = zo_clamp(zo_round(quantity), 1, offer.item.maxQuantity)
    UpdateForm(source)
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
    if listing[offer.item.id] then return false, "Being listed..." end
    return true
end

local function UpdateStatus()
    local count, max = Store.GetListingCounts(Store.guildId)
    page.counts:SetText(count and string.format("%d of %d listings used", count, max) or "")
    local canList, reason = CanList()
    page.list.SetEnabled(canList)
    page.problem:SetText(reason or "")
    Store.UpdateKeybinds()
end

local function Pick(item)
    if item then
        local quantity, unitPrice, from = Store.GetStartingOffer(item)
        offer = { item = item, quantity = quantity, unitPrice = unitPrice, from = from }
        Widgets.FillItemCell(page.picked, item,
            string.format("%s in your %s", ZO_CommaDelimitNumber(item.stackCount), bagId == BAG_VIRTUAL and "craft bag" or "backpack"))
        page.picked.icon:SetHidden(false)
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

local function SortItems()
    local GetValue = SORT_VALUES[sortKey]
    table.sort(items, function(a, b)
        local valueA, valueB = GetValue(a), GetValue(b)
        if valueA ~= valueB then
            if sortDescending then return valueA > valueB end
            return valueA < valueB
        end
        return a.slotIndex < b.slotIndex
    end)
end

local function UpdateItems(stayThere)
    EVENT_MANAGER:UnregisterForUpdate(REFRESH_TIMER)
    items = Store.GetSellItems(bagId, filterText)
    SortItems()
    page.header.SetSort(sortKey, sortDescending)
    page.items.Show(items, stayThere)
    page.none:SetHidden(#items > 0)
    -- Keep what's being worked on, unless it's gone or not all of it is left.
    if offer then
        for _, item in ipairs(items) do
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
    local item, quantity = offer.item, offer.quantity
    listing[item.id] = true
    local nextItem = NextItem(item)
    Store.ListItem(Store.guildId, item, quantity, offer.unitPrice, function(success, errorText, listed)
        listing[item.id] = nil
        Store.OnListed(listed, success, errorText)
        if Store.IsPageShown("sell") then UpdateItems(true) end
    end)
    Pick(nextItem)
end

function Sell.CanList()
    return (CanList())
end

local function SetBag(newBag)
    bagId = newBag
    page.backpack.SetOn(bagId == BAG_BACKPACK)
    page.craftBag.SetOn(bagId == BAG_VIRTUAL)
    Pick(nil)
    UpdateItems()
end

local function SetSort(key)
    if sortKey == key then
        sortDescending = not sortDescending
    else
        sortKey, sortDescending = key, key ~= "name"
    end
    UpdateItems()
end

-- Building -----------------------------------------------------------------------------------------

local function BuildList(width, height)
    page.backpack = Widgets.Button(page, "Backpack", function() SetBag(BAG_BACKPACK) end)
    page.craftBag = Widgets.Button(page, "Craft bag", function() SetBag(BAG_VIRTUAL) end)
    page.filter = Widgets.Edit(page, "Part of the name", function(text)
        filterText = text
        UpdateItems()
    end)
    Widgets.Place(page.backpack, 0, 0, 120, 30)
    Widgets.Place(page.craftBag, 126, 0, 120, 30)
    Widgets.Place(page.filter, width - 260, 0, 260, 30)

    local listWidth = width - 16
    local columns = {
        { key = "total", name = "Stack value", width = 110 },
        { key = "stackCount", name = "Quantity", width = 80 },
        { key = "unitPrice", name = "Price each", width = 100 },
    }
    local x = listWidth - 16
    for _, column in ipairs(columns) do
        x = x - column.width
        column.x, column.alignment, column.isSortable = x, TEXT_ALIGN_RIGHT, true
        x = x - 12
        columns[column.key] = column
    end
    local nameWidth = x
    columns[#columns + 1] = { key = "name", name = "Item", x = ROW_HEIGHT + 4, width = 200, isSortable = true, arrowX = 32 }
    page.header = Widgets.Header(page, columns, SetSort)

    page.items = Widgets.List(page, {
        rowHeight = ROW_HEIGHT,
        Build = function(row)
            Widgets.BuildItemCell(row, ROW_HEIGHT)
            Widgets.PlaceItemCell(row, ROW_HEIGHT, nameWidth)
            for _, key in ipairs({ "total", "stackCount", "unitPrice" }) do
                row[key] = Widgets.Label(row, "", key == "total" and FONTS.bold or FONTS.normal,
                    key == "total" and COLORS.gold or COLORS.text, TEXT_ALIGN_RIGHT)
                Widgets.Place(row[key], columns[key].x, 0, columns[key].width, ROW_HEIGHT)
            end
        end,
        Fill = function(row, item)
            local last = Store.GetLastPrice(item.link)
            Widgets.FillItemCell(row, item, listing[item.id] and "Being listed..."
                or last and "Last listed at " .. Widgets.FormatUnitPrice(last) or "")
            row.total:SetText(item.total and AT.FormatGold(item.total) or "-")
            row.stackCount:SetText(ZO_CommaDelimitNumber(item.stackCount))
            row.unitPrice:SetText(item.unitPrice and Widgets.FormatUnitPrice(item.unitPrice) or "-")
            row:SetAlpha(listing[item.id] and 0.45 or 1)
        end,
        IsChosen = function(item) return offer ~= nil and offer.item.id == item.id end,
        OnEnter = function(_, item) Widgets.ShowItemTooltip(Store.window, item.link, item.stackCount) end,
        OnExit = Widgets.HideItemTooltip,
        OnClick = function(item, mouseButton, row)
            if mouseButton ~= MOUSE_BUTTON_INDEX_RIGHT then
                if not listing[item.id] then Pick(item) end
                return
            end
            ClearMenu()
            AddMenuItem("See what others ask for it", function()
                Store.ShowPage("browse")
                Store.Browse.SearchForItem(item)
            end)
            AddMenuItem("Link in chat", function() Widgets.LinkInChat(item.link) end)
            ShowMenu(row)
        end,
    })
    page.none = Widgets.Label(page, "Nothing to sell here", FONTS.title, COLORS.dim, TEXT_ALIGN_CENTER)
    Widgets.Place(page.header, 0, TOP_HEIGHT, width, HEADER_HEIGHT)
    Widgets.Place(page.items, 0, TOP_HEIGHT + HEADER_HEIGHT, width, height - TOP_HEIGHT - HEADER_HEIGHT)
    Widgets.Place(page.none, 0, TOP_HEIGHT + HEADER_HEIGHT + 60, width, 40)
end

local function BuildForm(panel, width, height)
    local form = WINDOW_MANAGER:CreateControl(nil, panel, CT_CONTROL)
    page.form = form
    form:SetAnchorFill(panel)
    local inner = width - 32

    page.picked = WINDOW_MANAGER:CreateControl(nil, form, CT_CONTROL)
    Widgets.Place(page.picked, 10, 14, inner + 6, 54)
    Widgets.BuildItemCell(page.picked, 54)
    Widgets.PlaceItemCell(page.picked, 54, inner)

    local function Caption(text, y)
        local label = Widgets.Label(form, text, FONTS.small, COLORS.dim)
        Widgets.Place(label, 16, y, 200, 18)
        return label
    end
    local function Field(y, OnChange, isWhole)
        local field = Widgets.Edit(form, "", function(text)
            local number = Widgets.ParseNumber(text)
            if number and isWhole then number = zo_round(number) end
            OnChange(number)
        end)
        Widgets.Place(field, width - 136, y, 120, 30)
        field.edit:SetSelectAllOnFocus(true)
        field.OnLeave = function() UpdateForm() end -- shows what was made of it, say 50 for 500 when there are 50
        return field
    end

    Caption("Quantity", 84)
    page.quantitySlider = Widgets.Slider(form, function(value) SetQuantity(value, "quantitySlider") end)
    Widgets.Place(page.quantitySlider, 16, 110, inner - 136, 16)
    page.quantity = Field(103, function(number) SetQuantity(number, "quantity") end, true)

    page.eachCaption = Caption("Price each", 146)
    page.priceSlider = Widgets.Slider(form, function(value)
        SetUnitPrice(value >= 100 and zo_round(value) or AT.RoundPrice(value), "priceSlider")
    end)
    Widgets.Place(page.priceSlider, 16, 172, inner - 136, 16)
    page.unitPrice = Field(165, function(number) SetUnitPrice(number, "unitPrice") end)

    local half = (inner - 8) / 2
    page.lastPrice = Widgets.Button(form, "", function() SetUnitPrice(Store.GetLastPrice(offer.item.link), nil, "last") end)
    Widgets.Place(page.lastPrice, 16, 206, half, 30)
    Widgets.AddTooltip(page.lastPrice, "Use the price you last asked")
    page.ourPrice = Widgets.Button(form, "", function() SetUnitPrice(offer.item.unitPrice, nil, "ours") end)
    Widgets.Place(page.ourPrice, 24 + half, 206, half, 30)
    Widgets.AddTooltip(page.ourPrice, function()
        local basis = offer and AT.DescribePrice(offer.item.link)
        return basis and "Use AdvancedTrader's price: " .. basis or nil
    end)
    page.priceNote = Widgets.Label(form, "", FONTS.small, COLORS.dim)
    Widgets.Place(page.priceNote, 16, 240, inner, 18)

    local line = Widgets.Panel(form, COLORS.line)
    Widgets.Place(line, 16, 268, inner, 1)

    Caption("Total", 280)
    page.total = Field(278, SetTotal, true)
    page.compare = Widgets.Label(form, "", FONTS.small, COLORS.dim)
    Widgets.Place(page.compare, 16, 314, inner, 18)
    page.fees = Widgets.Label(form, "", FONTS.small, COLORS.dim)
    page.fees:SetMaxLineCount(2)
    Widgets.Place(page.fees, 16, 338, inner, 40)
    page.profit = Widgets.Label(form, "", FONTS.title, COLORS.gold)
    Widgets.Place(page.profit, 16, 384, inner, 28)

    page.list = Widgets.Button(form, "List it", Sell.List)
    Widgets.Place(page.list, 16, 424, inner, 40)
    page.problem = Widgets.Label(form, "", FONTS.small, COLORS.warning)
    Widgets.Place(page.problem, 16, 468, inner, 18)

    page.hint = Widgets.Label(panel, "Click an item to list it", FONTS.title, COLORS.dim, TEXT_ALIGN_CENTER)
    Widgets.Place(page.hint, 0, 180, width, 40)
    page.counts = Widgets.Label(panel, "", FONTS.normal, COLORS.dim)
    Widgets.Place(page.counts, 16, height - 36, inner, 28)
end

function Sell.Create(control, width, height)
    page = control
    BuildList(width - RIGHT_WIDTH - GAP, height)
    local panel = Widgets.Panel(page, COLORS.panel, true)
    Widgets.Place(panel, width - RIGHT_WIDTH, 0, RIGHT_WIDTH, height)
    BuildForm(panel, RIGHT_WIDTH, height)

    -- Something came into the bag, was sold or moved while the page is open. In bursts, so with a pause.
    EVENT_MANAGER:RegisterForEvent(REFRESH_TIMER, EVENT_INVENTORY_SINGLE_SLOT_UPDATE, function()
        if not Store.IsPageShown("sell") then return end
        EVENT_MANAGER:UnregisterForUpdate(REFRESH_TIMER)
        EVENT_MANAGER:RegisterForUpdate(REFRESH_TIMER, 300, function() UpdateItems(true) end)
    end)
end

function Sell.Refresh()
    page.craftBag:SetHidden(not HasCraftBagAccess())
    if bagId == BAG_VIRTUAL and not HasCraftBagAccess() then bagId = BAG_BACKPACK end
    page.backpack.SetOn(bagId == BAG_BACKPACK)
    page.craftBag.SetOn(bagId == BAG_VIRTUAL)
    UpdateItems(true)
    -- This also tells how many listings are used, which the game only knows for the store it's in.
    if Store.IsReady() and Store.CanSell() and not Store.GetListings(Store.guildId) then
        Store.FetchListings(Store.guildId, function() UpdateStatus() end)
    end
end

function Sell.Hide()
    EVENT_MANAGER:UnregisterForUpdate(REFRESH_TIMER)
    offer = nil
    UpdateForm()
end

Sell.OnRequestsChanged = UpdateStatus
