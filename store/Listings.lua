-- The page with your own listings: how they compare to AdvancedTrader's price, and taking them down. Its layout
-- is in Listings.xml.

local AT = AdvancedTrader
local Store = AT.Store
local Widgets = Store.Widgets
local COLORS = Widgets.COLORS

local Listings = {}
Store.Listings = Listings

local page
local sortKey, sortDescending = "time", false
local lastError = nil

local SORT_VALUES = {
    name = function(item) return zo_strlower(item.name) end,
    time = function(item) return item.expiresAt end,
    stackCount = function(item) return item.stackCount end,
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

function Listings.SetUp(control)
    page = control
    Widgets.FindParts(page, "Header", "Items", "Empty", "Refresh", "Status")
    Widgets.SetUpButton(page.refresh, Listings.Fetch)
    Widgets.SetUpHeader(page.header,
        { Deal = "deal", Price = "price", UnitPrice = "unitPrice", StackCount = "stackCount", Time = "time", Name = "name" }, SetSort)
    Widgets.SetUpList(page.items, {
        template = "AdvancedTrader_ListingRow", rowHeight = 50,
        parts = { "Icon", "Name", "Note", "Remove", "Deal", "Price", "UnitPrice", "StackCount", "Time" },
        SetUp = function(row)
            Widgets.SetUpButton(row.remove, function() Listings.Cancel(row.item) end)
            Widgets.AddTooltip(row.remove, "Take down")
        end,
        Fill = function(row, item)
            Widgets.FillItemCell(row, item, item.state == "canceling" and "Being taken down..." or "")
            row.price:SetText(AT.FormatGold(item.price))
            row.unitPrice:SetText(Widgets.FormatUnitPrice(item.unitPrice))
            row.stackCount:SetText(ZO_CommaDelimitNumber(item.stackCount))
            row.time:SetText(Widgets.FormatTimeLeft(item.expiresAt - GetTimeStamp()))
            -- For your own listings what counts is how far it's off, not whether it's a bargain.
            row.deal:SetText(item.margin and string.format("%+d%%", -zo_round(item.margin)) or "")
            row.deal:SetColor(unpack(item.margin and math.abs(item.margin) >= 50 and COLORS.warning or COLORS.text))
            row.remove.SetEnabled(item.state == nil)
            row:SetAlpha(item.state and 0.45 or 1)
        end,
        IsChosen = Store.WasPreviewed,
        OnEnter = function(row, item)
            Widgets.ShowItemTooltip(row, item)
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
            Store.AddPreviewToMenu(item)
            AddMenuItem("See what others ask for it", function()
                Store.ShowPage("browse")
                Store.Browse.SearchForItem(item)
            end)
            AddMenuItem("Link in chat", function() Widgets.LinkInChat(item.link) end)
            ShowMenu(row)
        end,
    })
end

function Listings.Refresh()
    lastError = nil
    Store.RefreshListings(Store.guildId)
    UpdateItems()
    if not Store.GetListings(Store.guildId) or Store.guildId ~= GetSelectedTradingHouseGuildId() then Listings.Fetch() end
end

function Listings.OnPreviewChanged()
    page.items.Refresh()
end

function Listings.Hide()
    page.items.Show({})
end

Listings.OnRequestsChanged = UpdateStatus
