-- The page with your own listings: how they compare to AdvancedTrader's price, and taking them down.

local AT = AdvancedTrader
local Store = AT.Store
local Widgets = Store.Widgets
local COLORS, FONTS = Widgets.COLORS, Widgets.FONTS

local Listings = {}
Store.Listings = Listings

local HEADER_HEIGHT, ROW_HEIGHT, STATUS_HEIGHT = 26, 46, 32

local page
local sortKey, sortDescending = "time", false
local lastError = nil

local SORT_VALUES = {
    name = function(item) return zo_strlower(item.name) end,
    time = function(item) return item.expiresAt end,
    unitPrice = function(item) return item.unitPrice end,
    price = function(item) return item.price end,
    deal = function(item) return item.margin and -item.margin or -math.huge end,
}

local function GetSortedItems()
    local list = Store.GetListings(Store.guildId)
    local items, GetValue = {}, SORT_VALUES[sortKey]
    for i, item in ipairs(list and list.items or {}) do items[i] = item end
    table.sort(items, function(a, b)
        local valueA, valueB = GetValue(a), GetValue(b)
        if valueA ~= valueB then
            if sortDescending then return valueA > valueB end
            return valueA < valueB
        end
        return a.id < b.id
    end)
    return items, list
end

local function UpdateStatus()
    local list = Store.GetListings(Store.guildId)
    local text
    if not Store.guildId then
        text = "Connecting to the store..."
    elseif not Store.CanSell() then
        text = "You can't sell in this store"
    elseif Store.CountRequests("listings") > 0 then
        text = "Getting your listings..."
    elseif lastError then
        text = "Couldn't get your listings: " .. lastError
    elseif list then
        text = string.format("%d of %d listings used, asking %s gold together", list.count, list.max, AT.FormatGold(list.total))
    end
    page.status:SetText(text or "")
    page.empty:SetHidden(not list or #list.items > 0)
    Store.UpdateKeybinds()
end

local function UpdateItems(stayThere)
    page.header.SetSort(sortKey, sortDescending)
    page.items.Show(GetSortedItems(), stayThere)
    UpdateStatus()
end

function Listings.Fetch()
    if not Store.IsReady() or not Store.CanSell() then return end
    lastError = nil
    local guildId = Store.guildId
    Store.FetchListings(guildId, function(success, errorText)
        if guildId ~= Store.guildId or errorText == Store.DROPPED or not Store.IsPageShown("listings") then return end
        lastError = not success and errorText or nil
        UpdateItems(true)
    end)
    UpdateStatus()
end

local function TakeDown(item)
    Store.CancelListing(item, function(success, errorText)
        Store.OnCanceled(item, success, errorText)
        if Store.IsPageShown("listings") then UpdateItems(true) end
    end)
    page.items.Refresh()
end

function Listings.Cancel(item)
    if item.state then return end
    Store.Confirm("Take this down?", string.format("%s%s\nlisted for %s gold. The listing fee isn't paid back.", item.link,
        item.stackCount > 1 and " x " .. item.stackCount or "", AT.FormatGold(item.price)), "Take down",
        function() TakeDown(item) end)
end

function Listings.GetHovered()
    return page and page.items.GetHovered()
end

local function SetSort(key)
    if sortKey == key then
        sortDescending = not sortDescending
    else
        sortKey, sortDescending = key, false
    end
    UpdateItems()
end

function Listings.Create(control, width, height)
    page = control
    local listWidth = width - 16
    local columns = {
        { key = "remove", name = "", width = 90 },
        { key = "deal", name = "Against ours", width = 110, isSortable = true },
        { key = "price", name = "Price", width = 110, isSortable = true },
        { key = "unitPrice", name = "Price each", width = 110, isSortable = true },
        { key = "time", name = "Time left", width = 100, isSortable = true },
    }
    local x = listWidth - 8
    for _, column in ipairs(columns) do
        x = x - column.width
        column.x, column.alignment = x, TEXT_ALIGN_RIGHT
        x = x - 14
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
            for _, key in ipairs({ "deal", "price", "unitPrice", "time" }) do
                row[key] = Widgets.Label(row, "", key == "price" and FONTS.bold or FONTS.normal,
                    key == "price" and COLORS.gold or key == "time" and COLORS.dim or COLORS.text, TEXT_ALIGN_RIGHT)
                Widgets.Place(row[key], columns[key].x, 0, columns[key].width, ROW_HEIGHT)
            end
            row.remove = Widgets.Button(row, "Take down", function() Listings.Cancel(row.item) end)
            Widgets.Place(row.remove, columns.remove.x, 9, columns.remove.width, 28)
        end,
        Fill = function(row, item)
            Widgets.FillItemCell(row, item, item.state == "canceling" and "Being taken down..." or "")
            row.price:SetText(AT.FormatGold(item.price))
            row.unitPrice:SetText(item.unitPrice ~= item.price and Widgets.FormatUnitPrice(item.unitPrice) or "")
            row.time:SetText(Widgets.FormatTimeLeft(item.expiresAt - GetTimeStamp()))
            -- For your own listings what counts is how far it's off, not whether it's a bargain.
            row.deal:SetText(item.margin and string.format("%+d%%", -zo_round(item.margin)) or "")
            row.deal:SetColor(unpack(item.margin and math.abs(item.margin) >= 50 and COLORS.warning or COLORS.text))
            row.remove.SetEnabled(item.state == nil)
            row:SetAlpha(item.state and 0.45 or 1)
        end,
        OnEnter = function(_, item)
            -- In the empty space after the names: beside the window it would cover the buttons.
            Widgets.ShowItemTooltip(Store.window, item.link, item.stackCount, nameWidth)
            Store.UpdateKeybinds()
        end,
        OnExit = function()
            Widgets.HideItemTooltip()
            Store.UpdateKeybinds()
        end,
        OnClick = function(item, mouseButton, row)
            if mouseButton ~= MOUSE_BUTTON_INDEX_RIGHT then return end
            ClearMenu()
            AddMenuItem("Take down", function() Listings.Cancel(item) end)
            AddMenuItem("See what others ask for it", function()
                Store.ShowPage("browse")
                Store.Browse.SearchForItem(item)
            end)
            AddMenuItem("Link in chat", function() Widgets.LinkInChat(item.link) end)
            ShowMenu(row)
        end,
    })

    page.empty = Widgets.Label(page, "You have nothing listed here", FONTS.title, COLORS.dim, TEXT_ALIGN_CENTER)
    page.empty:SetHidden(true)
    page.status = Widgets.Label(page, "", FONTS.normal, COLORS.dim)
    page.refresh = Widgets.Button(page, "Refresh", Listings.Fetch)

    Widgets.Place(page.header, 0, 0, width, HEADER_HEIGHT)
    Widgets.Place(page.items, 0, HEADER_HEIGHT, width, height - HEADER_HEIGHT - STATUS_HEIGHT - 8)
    Widgets.Place(page.empty, 0, HEADER_HEIGHT + 60, width, 40)
    Widgets.Place(page.status, 4, height - STATUS_HEIGHT, width - 140, STATUS_HEIGHT)
    Widgets.Place(page.refresh, width - 120, height - STATUS_HEIGHT, 120, STATUS_HEIGHT)
end

function Listings.Refresh()
    lastError = nil
    Store.RefreshListings(Store.guildId)
    UpdateItems()
    if not Store.GetListings(Store.guildId) or Store.guildId ~= GetSelectedTradingHouseGuildId() then Listings.Fetch() end
end

function Listings.Hide()
    page.items.Show({})
end

Listings.OnRequestsChanged = UpdateStatus
