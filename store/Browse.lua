-- The page for searching and buying: categories on top, filters on the left, results in the middle, saved
-- searches and the history on the right.

local AT = AdvancedTrader
local Store = AT.Store
local Widgets = Store.Widgets
local COLORS, FONTS = Widgets.COLORS, Widgets.FONTS

local Browse = {}
Store.Browse = Browse

local SEARCH_TIMER = AT.name .. "StoreSearch"
local FILTER_DELAY_MS = 600 -- after a click, and after the last key while typing
local TEXT_DELAY_MS = 1000

local CATEGORY_HEIGHT = 54
local LEFT_WIDTH, RIGHT_WIDTH, GAP = 268, 236, 10
local HEADER_HEIGHT, STATUS_HEIGHT, ROW_HEIGHT = 26, 32, 46

-- When what's filtered here leaves few results, the next pages are fetched without asking.
local ENOUGH_RESULTS, MAX_EXTRA_PAGES = 8, 5

local page -- the page's control
local search = nil
local results = { items = {}, known = 0 }
local extraPages = 0
local lastError = nil

-- Searching ------------------------------------------------------------------------------------------

local function StatusText()
    if Store.IsTextTooShort(search) then
        return string.format("Type at least %d letters", GetMinLettersInTradingHouseItemNameForCurrentLanguage())
    end
    local isSearching = Store.CountRequests("search") > 0
    if isSearching and results.known == 0 then return "Searching..." end
    if lastError then return "The search didn't work: " .. lastError end
    if not results.started then return Store.IsReady() and "" or "Connecting to the store..." end
    local shown = #results.items
    local text = string.format("%s %s", ZO_CommaDelimitNumber(shown), shown == 1 and "item" or "items")
    if shown < results.known then text = text .. " of " .. ZO_CommaDelimitNumber(results.known) .. " looked at" end
    if isSearching then
        text = text .. ", looking for more..."
    elseif not results.hasMore then
        text = text .. ", that's all there is"
    end
    if results.tooMany then text = text .. ". Too many item names match; type more of the name" end
    return text
end

local function UpdateStatus()
    page.status:SetText(StatusText())
    page.more.SetEnabled(results.hasMore and Store.CountRequests("search") == 0 and not Store.IsTextTooShort(search))
    page.empty:SetHidden(#results.items > 0 or not results.started or Store.CountRequests("search") > 0)
    Store.UpdateKeybinds()
end

local function ShowResults(stayThere)
    results = Store.GetResults(Store.guildId, search)
    page.results.Show(results.items, stayThere)
    UpdateStatus()
end

local Fetch

local function NeedsMore()
    if not Store.HasLocalFilter(search) or #results.items >= ENOUGH_RESULTS or not results.hasMore
        or extraPages >= MAX_EXTRA_PAGES then
        return false
    end
    extraPages = extraPages + 1
    return true
end

local function OnFetched(success, errorText)
    if errorText == Store.DROPPED then return end
    lastError = not success and errorText or nil
    if success then Store.AddToHistory(search) end
    ShowResults(true)
    if success and NeedsMore() then Fetch() end
end

function Fetch()
    lastError = nil
    -- The answer can come after the search was changed; it's stored then, and only shown if it still fits.
    local askedFor, guildId = Store.GetServerKey(search), Store.guildId
    Store.FetchResults(guildId, search, function(success, errorText)
        if askedFor == Store.GetServerKey(search) and guildId == Store.guildId then OnFetched(success, errorText) end
    end)
    UpdateStatus()
end

-- Shows what's known for the current search, and asks for its first page if that's not known yet.
local function RunSearch()
    EVENT_MANAGER:UnregisterForUpdate(SEARCH_TIMER)
    extraPages = 0
    ShowResults()
    if Store.guildId and Store.IsReady() and (not results.started or NeedsMore()) then
        Fetch()
    else
        Store.DropRequests("search")
        UpdateStatus()
    end
end

local function SearchSoon(delay)
    EVENT_MANAGER:UnregisterForUpdate(SEARCH_TIMER)
    EVENT_MANAGER:RegisterForUpdate(SEARCH_TIMER, delay, RunSearch)
end

function Browse.ShowMore()
    if results.hasMore and Store.CountRequests("search") == 0 then
        extraPages = 0
        Fetch()
    end
end

function Browse.CanShowMore()
    return results.hasMore and results.started and Store.CountRequests("search") == 0
end

-- The same search from scratch, for what was listed since.
function Browse.SearchAgain()
    if not Store.guildId or not Store.IsReady() then return end
    Store.ForgetResults(Store.guildId, search)
    RunSearch()
end

-- Filters ----------------------------------------------------------------------------------------------

local UpdateFilters

-- Something about the search was changed by hand.
local function Changed(delay)
    Store.SetLastSearch(search)
    page.saved.Refresh()
    -- What's filtered here can be shown at once; the server is asked a little later.
    ShowResults()
    SearchSoon(delay or FILTER_DELAY_MS)
end

function Browse.SetSearch(newSearch)
    search = Store.CopySearch(newSearch)
    Store.CleanSearch(search)
    if not Store.GetCategory(search.category) then search.category = "AllItems" end
    Store.SetLastSearch(search)
    UpdateFilters(true)
    page.saved.Refresh()
    RunSearch()
end

function Browse.Reset()
    local empty = Store.NewSearch()
    empty.sort, empty.descending = search.sort, search.descending
    Browse.SetSearch(empty)
end

local function SetCategory(key)
    search.category, search.subcategory = key, nil
    Store.CleanSearch(search)
    UpdateFilters()
    Changed()
end

local function FindGroup(categoryKey)
    for _, group in ipairs(Store.GetCategoryGroups()) do
        for _, params in ipairs(group.categories) do
            if params:GetKey() == categoryKey then return group end
        end
    end
    return nil
end

local function BuildCategories()
    local groups = Store.GetCategoryGroups()
    page.groups = {}
    for i, group in ipairs(groups) do
        page.groups[i] = Widgets.Button(page, group.name, function() SetCategory(group.categories[1]:GetKey()) end,
            group.icons.up, 38)
        page.groups[i].group = group
    end
end

-- A caption with its control below; they're stacked by LayoutFilters, leaving out what doesn't apply.
local filters = {}

local function AddFilter(name, caption, control, height)
    local filter = {
        name = name, control = control, height = height or 28, isShown = true,
        caption = Widgets.Label(page.left, caption, FONTS.small, COLORS.dim),
    }
    filters[#filters + 1] = filter
    filters[name] = filter
    return control
end

local function LayoutFilters()
    local shown, height = 0, 0
    for _, filter in ipairs(filters) do
        filter.caption:SetHidden(not filter.isShown)
        filter.control:SetHidden(not filter.isShown)
        if filter.isShown then shown, height = shown + 1, height + 18 + filter.height end
    end
    local gap = zo_clamp((page.left:GetHeight() - 52 - height) / shown, 2, 10)
    local y, width = 8, LEFT_WIDTH - 24
    for _, filter in ipairs(filters) do
        if filter.isShown then
            Widgets.Place(filter.caption, 12, y, width, 18)
            Widgets.Place(filter.control, 12, y + 18)
            if filter.control.LayOut then
                filter.control.LayOut(width, filter.height)
            else
                filter.control:SetDimensions(width, filter.height)
            end
            y = y + 18 + filter.height + gap
        end
    end
end

-- Two number fields for the lowest and the highest value.
local function RangeFields(minField, maxField, isWhole)
    local holder = WINDOW_MANAGER:CreateControl(nil, page.left, CT_CONTROL)
    local function Field(name, placeholder)
        return Widgets.Edit(holder, placeholder, function(text)
            local number = Widgets.ParseNumber(text)
            if number and isWhole then number = zo_round(number) end
            search[name] = number and number > 0 and number or nil
            Changed(TEXT_DELAY_MS)
        end, RunSearch)
    end
    local low, high = Field(minField, "from"), Field(maxField, "to")
    function holder.LayOut(width, height)
        holder:SetDimensions(width, height)
        Widgets.Place(low, 0, 0, width / 2 - 4, height)
        Widgets.Place(high, width / 2 + 4, 0, width / 2 - 4, height)
    end
    function holder.Update(force)
        low.SetValue(Widgets.NumberText(search[minField]), force)
        high.SetValue(Widgets.NumberText(search[maxField]), force)
    end
    return holder
end

-- Levels are up to 50, or champion points; the button switches between the two.
local function LevelFields()
    local holder = RangeFields("levelMin", "levelMax", true)
    local SetFieldWidth, UpdateFields = holder.LayOut, holder.Update
    local button = Widgets.Button(holder, "Level", function()
        search.levelChampion = not search.levelChampion or nil
        holder.Update()
        if search.levelMin or search.levelMax then Changed() end
    end)
    Widgets.AddTooltip(button, "Click to switch between level and champion points")
    function holder.LayOut(width, height)
        SetFieldWidth(width - 62, height)
        holder:SetWidth(width)
        Widgets.Place(button, width - 54, 0, 54, height)
    end
    function holder.Update(force)
        UpdateFields(force)
        button.label:SetText(search.levelChampion and "CP" or "Level")
    end
    return holder
end

local function QualityLevels()
    local levels = {}
    for quality = ITEM_DISPLAY_QUALITY_NORMAL, ITEM_DISPLAY_QUALITY_LEGENDARY do
        levels[#levels + 1] = { value = quality, name = GetString("SI_ITEMQUALITY", quality),
            color = { GetInterfaceColor(INTERFACE_COLOR_TYPE_ITEM_QUALITY_COLORS, quality) } }
    end
    return levels
end

local DEAL_ICONS = { [0] = "overpriced", "normal", "magic", "arcane", "artifact", "legendary" }

local function DealLevels()
    local levels = {}
    for deal = AT.DEAL_OVERPRICED, AT.DEAL_BUYIT do
        levels[#levels + 1] = { value = deal, name = Store.DEAL_NAMES[deal],
            icon = string.format("AdvancedTrader/images/deal/%s_up.dds", DEAL_ICONS[deal]) }
    end
    return levels
end

local function BuildFilters()
    local left = page.left
    local function Choice(field)
        return Widgets.Dropdown(left, function(value)
            search[field] = value
            Changed()
        end)
    end
    AddFilter("text", "Name", Widgets.Edit(left, "Part of the name", function(text)
        search.text = text ~= "" and text or nil
        Changed(TEXT_DELAY_MS)
    end, RunSearch))
    AddFilter("category", "Category", Widgets.Dropdown(left, SetCategory))
    AddFilter("subcategory", "Type", Choice("subcategory"))
    AddFilter("trait", "Trait", Choice("trait"))
    AddFilter("enchantment", "Enchantment", Choice("enchantment"))
    AddFilter("level", "Level", LevelFields())
    AddFilter("quality", "Quality", Widgets.LevelButtons(left, QualityLevels(), function(low, high)
        search.qualityMin, search.qualityMax = low, high
        Changed()
    end))
    AddFilter("price", "Price", RangeFields("priceMin", "priceMax", true))
    AddFilter("unitPrice", "Price each", RangeFields("unitPriceMin", "unitPriceMax"))
    AddFilter("deal", "Deal", Widgets.LevelButtons(left, DealLevels(), function(low, high)
        search.dealMin, search.dealMax = low, high
        Changed()
    end))
    AddFilter("unknown", "Show", Choice("unknown"))
    filters.unknown.control.SetChoices(Store.UNKNOWN_CHOICES)

    page.reset = Widgets.Button(left, "Clear all filters", Browse.Reset)
end

-- Brings every filter in line with the search. force: also a field being typed in.
function UpdateFilters(force)
    local group = FindGroup(search.category)
    for _, button in ipairs(page.groups) do
        button.SetOn(button.group == group)
    end

    local categories = {}
    for _, params in ipairs(group and group.categories or {}) do
        categories[#categories + 1] = { name = params:GetFormattedName(), value = params:GetKey() }
    end
    filters.category.control.SetChoices(categories)
    filters.category.control.SetValue(search.category)
    filters.category.isShown = #categories > 1

    local params, types = Store.GetCategory(search.category), {}
    for i = 1, params:GetNumSubcategories() do
        types[i] = { name = params:GetSubcategoryName(i), value = i > 1 and params:GetSubcategoryKey(i) or nil }
    end
    filters.subcategory.control.SetChoices(types)
    filters.subcategory.control.SetValue(search.subcategory)
    filters.subcategory.isShown = #types > 1

    for name, kind in pairs({ trait = "Traits", enchantment = "Enchantments" }) do
        local choices = Store.GetFeatureChoices(Store.GetFeatureKey(search.category, kind))
        filters[name].control.SetChoices(choices)
        filters[name].control.SetValue(search[name])
        filters[name].isShown = #choices > 1
    end
    filters.level.isShown = Store.GetFeatureKey(search.category, "LevelRange") ~= nil

    filters.text.control.SetValue(search.text or "", force)
    filters.level.control.Update(force)
    filters.price.control.Update(force)
    filters.unitPrice.control.Update(force)
    filters.quality.control.SetValue(search.qualityMin, search.qualityMax)
    filters.deal.control.SetValue(search.dealMin, search.dealMax)
    filters.unknown.control.SetValue(search.unknown)
    page.header.SetSort(search.sort, search.descending)
    LayoutFilters()
end

-- Results ------------------------------------------------------------------------------------------

local function SetSort(key)
    if search.sort == key then
        search.descending = not search.descending
    else
        search.sort, search.descending = key, false
    end
    page.header.SetSort(search.sort, search.descending)
    Changed()
end

local STATES = { buying = "Buying...", bought = "Bought", gone = "Sold out" }

local function ItemNote(item)
    local parts = {}
    local trait = GetItemLinkTraitInfo(item.link)
    if trait and trait ~= ITEM_TRAIT_TYPE_NONE then parts[1] = GetString("SI_ITEMTRAITTYPE", trait) end
    local vouchers = Store.GetVoucherCount(item.link)
    if vouchers then parts[#parts + 1] = vouchers .. " vouchers" end
    parts[#parts + 1] = item.seller
    return table.concat(parts, "  -  ")
end

local function BuildResults(width, height)
    local listWidth = width - 16 -- the scroll bar
    local columns = {
        { key = "deal", name = "Deal", width = 74, isSortable = true },
        { key = "price", name = "Price", width = 96, isSortable = true },
        { key = "unitPrice", name = "Price each", width = 92, isSortable = true },
        { key = "time", name = "Time left", width = 78, isSortable = true },
    }
    local x = listWidth - 16
    for _, column in ipairs(columns) do
        x = x - column.width
        column.x, column.alignment = x, TEXT_ALIGN_RIGHT
        x = x - 12 -- room for the arrow
        columns[column.key] = column
    end
    local nameWidth = x
    columns[#columns + 1] = { key = "name", name = "Item", x = ROW_HEIGHT + 4, width = 200 }

    page.header = Widgets.Header(page, columns, SetSort)

    page.results = Widgets.List(page, {
        rowHeight = ROW_HEIGHT,
        Build = function(row)
            Widgets.BuildItemCell(row, ROW_HEIGHT)
            Widgets.PlaceItemCell(row, ROW_HEIGHT, nameWidth)
            for _, key in ipairs({ "deal", "price", "unitPrice", "time" }) do
                row[key] = Widgets.Label(row, "", key == "price" and FONTS.bold or FONTS.normal,
                    key == "price" and COLORS.gold or key == "time" and COLORS.dim or COLORS.text, TEXT_ALIGN_RIGHT)
                Widgets.Place(row[key], columns[key].x, 0, columns[key].width, ROW_HEIGHT)
            end
        end,
        Fill = function(row, item)
            Widgets.FillItemCell(row, item, ItemNote(item))
            row.price:SetText(AT.FormatGold(item.price))
            row.unitPrice:SetText(item.unitPrice ~= item.price and Widgets.FormatUnitPrice(item.unitPrice) or "")
            row.time:SetText(Widgets.FormatTimeLeft(item.expiresAt - GetTimeStamp()))
            local text, color = Widgets.FormatDeal(item)
            row.deal:SetText(STATES[item.state] or text)
            row.deal:SetColor(unpack(item.state and COLORS.accent or color))
            row:SetAlpha((item.state == "bought" or item.state == "gone") and 0.45 or 1)
        end,
        OnEnter = function(_, item)
            Widgets.ShowItemTooltip(Store.window, item.link, item.stackCount)
            Store.UpdateKeybinds()
        end,
        OnExit = function()
            Widgets.HideItemTooltip()
            Store.UpdateKeybinds()
        end,
        OnDoubleClick = function(item) Browse.Buy(item) end,
        OnClick = function(item, mouseButton, row)
            if mouseButton ~= MOUSE_BUTTON_INDEX_RIGHT then return end
            ClearMenu()
            if Store.CanBuy(item) then AddMenuItem("Buy", function() Browse.Buy(item) end) end
            AddMenuItem("Search for this item", function() Browse.SearchForItem(item) end)
            AddMenuItem("Link in chat", function() Widgets.LinkInChat(item.link) end)
            ShowMenu(row)
        end,
    })

    page.empty = Widgets.Label(page, "Nothing here matches these filters", FONTS.title, COLORS.dim, TEXT_ALIGN_CENTER)
    page.empty:SetHidden(true)

    page.status = Widgets.Label(page, "", FONTS.normal, COLORS.dim)
    page.more = Widgets.Button(page, "Show more results", Browse.ShowMore)

    local left, top = LEFT_WIDTH + GAP, CATEGORY_HEIGHT + GAP
    local listHeight = height - top - HEADER_HEIGHT - STATUS_HEIGHT - 8
    Widgets.Place(page.header, left, top, width, HEADER_HEIGHT)
    Widgets.Place(page.results, left, top + HEADER_HEIGHT, width, listHeight)
    Widgets.Place(page.empty, left, top + HEADER_HEIGHT + 60, width, 40)
    Widgets.Place(page.status, left + 4, height - STATUS_HEIGHT, width - 190, STATUS_HEIGHT)
    Widgets.Place(page.more, left + width - 176, height - STATUS_HEIGHT, 176, STATUS_HEIGHT)
end

-- All listings of the same item, whatever their quality or level.
function Browse.SearchForItem(item)
    local wanted = Store.NewSearch()
    wanted.text = ZO_TradingHouseNameSearchFeature_Shared.MakeExactSearchText(
        GetItemLinkTradingHouseItemSearchName(item.link))
    wanted.sort, wanted.descending = search.sort, search.descending
    Browse.SetSearch(wanted)
end

function Browse.GetHovered()
    return page and page.results.GetHovered()
end

local function BuyNow(item)
    local started = Store.BuyItem(item, function(success, errorText)
        page.results.Refresh()
        Store.OnBought(item, success, errorText)
    end)
    if started then page.results.Refresh() end
end

function Browse.Buy(item)
    local canBuy, reason = Store.CanBuy(item)
    if not canBuy then
        ZO_Alert(UI_ALERT_CATEGORY_ERROR, SOUNDS.NEGATIVE_CLICK, "Can't buy this: " .. reason)
        return
    end
    if AT.sv.storeConfirmBuy then
        Store.Confirm("Buy this?", string.format("%s%s\nfor %s gold", item.link,
            item.stackCount > 1 and " x " .. item.stackCount or "", AT.FormatGold(item.price)), "Buy",
            function() BuyNow(item) end)
    else
        BuyNow(item)
    end
end

-- Saved searches -------------------------------------------------------------------------------------

local function DescriptionOf(entry)
    local _, lines = Store.DescribeSearch(entry)
    local text = table.concat(lines, "\n")
    local problems = Store.GetSavedSearchProblems(entry)
    if #problems > 0 then text = text .. "\n\nCheck this one:\n" .. table.concat(problems, "\n") end
    return text
end

local function ShowDescription(row, entry)
    InitializeTooltip(InformationTooltip, row, RIGHT, -6, 0, LEFT)
    SetTooltipText(InformationTooltip, DescriptionOf(entry))
end

local function HideDescription()
    ClearTooltip(InformationTooltip)
end

local function BuildSearchRow(row)
    row.label = Widgets.Label(row, "")
    row.label:SetAnchor(TOPLEFT, row, TOPLEFT, 8, 0)
    row.label:SetAnchor(BOTTOMRIGHT, row, BOTTOMRIGHT, -8, 0)
end

local function OpenMenu(entry, row)
    ClearMenu()
    AddMenuItem("Rename", function()
        Store.AskText("Rename search", "Name", entry.name, function(name) Store.RenameSavedSearch(entry, name) end)
    end)
    AddMenuItem("Replace with the current filters", function() Store.ReplaceSavedSearch(entry, search) end)
    AddMenuItem("Move up", function() Store.MoveSavedSearch(entry, -1) end)
    AddMenuItem("Move down", function() Store.MoveSavedSearch(entry, 1) end)
    AddMenuItem("Delete", function()
        Store.Confirm("Delete search", "Delete the saved search \"" .. entry.name .. "\"?", "Delete",
            function() Store.DeleteSavedSearch(entry) end)
    end)
    ShowMenu(row)
end

function Browse.SaveCurrent()
    if Store.IsEmptySearch(search) then return end
    Store.AskText("Save search", "Name", (Store.DescribeSearch(search)), function(name) Store.SaveSearch(search, name) end)
end

local function IsCurrent(entry)
    return Store.GetSearchKey(Store.CopySearch(entry)) == Store.GetSearchKey(search)
end

local function UpdateSearchLists()
    page.saved.Show(Store.GetSavedSearches(), true)
    page.recent.Show(Store.GetHistory(), true)
    page.savedHint:SetHidden(#Store.GetSavedSearches() > 0)
end

local function BuildSearches(height)
    local right = page.right
    local listWidth, savedHeight = RIGHT_WIDTH - 12, zo_round((height - 92) * 0.62)
    local savedTitle = Widgets.Label(right, "Saved searches", FONTS.bold)
    Widgets.Place(savedTitle, 12, 8, 130, 28)
    page.save = Widgets.Button(right, "Save", Browse.SaveCurrent)
    Widgets.Place(page.save, RIGHT_WIDTH - 72, 8, 60, 28)
    Widgets.AddTooltip(page.save, "Save the current filters")

    local options = {
        rowHeight = 30, Build = BuildSearchRow, OnEnter = ShowDescription, OnExit = HideDescription,
        IsChosen = IsCurrent,
        Fill = function(row, entry)
            row.label:SetText(entry.name)
            row.label:SetColor(unpack(#Store.GetSavedSearchProblems(entry) > 0 and COLORS.warning or COLORS.text))
        end,
        OnClick = function(entry, mouseButton, row)
            if mouseButton == MOUSE_BUTTON_INDEX_RIGHT then OpenMenu(entry, row) else Browse.SetSearch(entry) end
        end,
    }
    page.saved = Widgets.List(right, options)
    Widgets.Place(page.saved, 6, 42, listWidth, savedHeight)
    page.savedHint = Widgets.Label(right, "None yet. Set some filters\nand click Save.", FONTS.small, COLORS.dim)
    page.savedHint:SetMaxLineCount(2)
    Widgets.Place(page.savedHint, 14, 44, listWidth - 16, 44)

    local recentTop = 42 + savedHeight + 8
    local recentTitle = Widgets.Label(right, "Recent searches", FONTS.bold)
    Widgets.Place(recentTitle, 12, recentTop, 200, 28)
    page.recent = Widgets.List(right, {
        rowHeight = 28, Build = BuildSearchRow, OnEnter = ShowDescription, OnExit = HideDescription,
        Fill = function(row, entry)
            row.label:SetText(entry.name)
            row.label:SetColor(unpack(COLORS.dim))
        end,
        OnClick = function(entry, mouseButton, row)
            if mouseButton ~= MOUSE_BUTTON_INDEX_RIGHT then
                Browse.SetSearch(entry)
                return
            end
            ClearMenu()
            AddMenuItem("Save", function() Store.SaveSearch(entry, entry.name) end)
            AddMenuItem("Clear the list", Store.ClearHistory)
            ShowMenu(row)
        end,
    })
    Widgets.Place(page.recent, 6, recentTop + 32, listWidth, height - recentTop - 40)
end

-- The page -----------------------------------------------------------------------------------------

function Browse.Create(control, width, height)
    page = control
    search = Store.GetLastSearch()
    BuildCategories()
    local step = (width + 4) / #page.groups
    for i, button in ipairs(page.groups) do
        Widgets.Place(button, (i - 1) * step, 0, step - 4, CATEGORY_HEIGHT)
    end

    local top = CATEGORY_HEIGHT + GAP
    page.left = Widgets.Panel(page, COLORS.panel, true)
    Widgets.Place(page.left, 0, top, LEFT_WIDTH, height - top)
    BuildFilters()
    Widgets.Place(page.reset, 12, height - top - 40, LEFT_WIDTH - 24, 30)

    BuildResults(width - LEFT_WIDTH - RIGHT_WIDTH - 2 * GAP, height)

    page.right = Widgets.Panel(page, COLORS.panel, true)
    Widgets.Place(page.right, width - RIGHT_WIDTH, top, RIGHT_WIDTH, height - top)
    BuildSearches(height - top)

    Store.OnSearchesChanged = UpdateSearchLists
    UpdateFilters(true)
    UpdateSearchLists()
end

-- Called when the page comes into view, and when another guild is chosen.
function Browse.Refresh()
    lastError = nil
    RunSearch()
end

function Browse.Hide()
    EVENT_MANAGER:UnregisterForUpdate(SEARCH_TIMER)
    page.results.Show({})
end

Browse.OnRequestsChanged = UpdateStatus
