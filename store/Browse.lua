-- The page for searching and buying. Its layout is in Browse.xml.

local AT = AdvancedTrader
local Store = AT.Store
local Widgets = Store.Widgets
local COLORS = Widgets.COLORS

local Browse = {}
Store.Browse = Browse

local SEARCH_TIMER = AT.name .. "StoreSearch"
local FILTER_DELAY_MS = 600 -- after a click, and after the last key while typing
local TEXT_DELAY_MS = 1000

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

local function SetUpCategories()
    local groups = Store.GetCategoryGroups()
    page.groups = {}
    for i, group in ipairs(groups) do
        local button = CreateControlFromVirtual("$(parent)Group", page, "AdvancedTrader_CategoryButton", i)
        Widgets.SetUpButton(button, function() SetCategory(group.categories[1]:GetKey()) end)
        button.label:SetText(group.name)
        button.icon:SetTexture(group.icons.up)
        button.group = group
        page.groups[i] = button
    end
end

local FILTERS = { "Text", "Category", "Trait", "Enchantment", "Level", "Quality", "Price", "UnitPrice", "Deal",
    "Unknown" }
local WIDTH_BESIDE_NAMES = 1022 -- in Browse.xml: the panels at the sides, a result's icon and its other columns
local PANEL_TOP = 68 -- of the filters and the searches, in Browse.xml
local FILTER_HEIGHT = 50 -- as in Browse.xml
local filters = {} -- in this order, and by name: filters.unitPrice.field is what's below the caption

-- Stacks the filters, leaving out what doesn't apply.
local function LayoutFilters()
    local shown = 0
    for _, filter in ipairs(filters) do
        filter:SetHidden(not filter.isShown)
        if filter.isShown then shown = shown + 1 end
    end
    local gap = zo_clamp((Store.pageHeight - PANEL_TOP - 52) / shown - FILTER_HEIGHT, 2, 10)
    local y = 8
    for _, filter in ipairs(filters) do
        if filter.isShown then
            filter:ClearAnchors()
            filter:SetAnchor(TOPLEFT, page.left, TOPLEFT, 12, y)
            y = y + FILTER_HEIGHT + gap
        end
    end
end

-- Two number fields for the lowest and the highest value.
local function SetUpRange(range, minField, maxField, isWhole)
    Widgets.FindParts(range, "Low", "High")
    local function SetUp(field, name)
        Widgets.SetUpField(field, function(text)
            local number = Widgets.ParseNumber(text)
            if number and isWhole then number = zo_round(number) end
            search[name] = number and number > 0 and number or nil
            Changed(TEXT_DELAY_MS)
        end, RunSearch)
    end
    SetUp(range.low, minField)
    SetUp(range.high, maxField)
    function range.Update(force)
        range.low.SetValue(Widgets.NumberText(search[minField]), force)
        range.high.SetValue(Widgets.NumberText(search[maxField]), force)
    end
end

-- Levels are up to 50, or champion points; the button switches between the two.
local function UpdateLevelKind()
    filters.level.kind.label:SetText(search.levelChampion and "CP" or "Level")
end

local function SetUpLevelKind(button)
    Widgets.SetUpButton(button, function()
        search.levelChampion = not search.levelChampion or nil
        UpdateLevelKind()
        if search.levelMin or search.levelMax then Changed() end
    end)
    Widgets.AddTooltip(button, "Click to switch between level and champion points")
end

local function QualityLevels()
    local levels = {}
    for quality = ITEM_DISPLAY_QUALITY_NORMAL, ITEM_DISPLAY_QUALITY_LEGENDARY do
        levels[#levels + 1] = { value = quality, name = GetString("SI_ITEMQUALITY", quality),
            color = { GetInterfaceColor(INTERFACE_COLOR_TYPE_ITEM_QUALITY_COLORS, quality) } }
    end
    return levels
end

local function DealLevels()
    local levels = {}
    for deal = AT.DEAL_OVERPRICED, AT.DEAL_BUYIT do
        local level = AT.DEAL_LEVELS[deal]
        levels[#levels + 1] = { value = deal, name = level.name, icon = level.icon:format("up") }
    end
    return levels
end

local function SetUpFilters()
    for i, name in ipairs(FILTERS) do
        local filter = page.left:GetNamedChild(name)
        Widgets.FindParts(filter, "Field", "Kind")
        filter.isShown = true
        filters[i], filters[name:sub(1, 1):lower() .. name:sub(2)] = filter, filter
    end
    local function SetUpChoice(field)
        Widgets.SetUpDropdown(filters[field].field, function(value)
            search[field] = value
            Changed()
        end)
    end
    Widgets.SetUpField(filters.text.field, function(text)
        search.text = text ~= "" and text or nil
        Changed(TEXT_DELAY_MS)
    end, RunSearch)
    Widgets.SetUpDropdown(filters.category.field, SetCategory)
    Widgets.SetUpIconRow(page.types, function(value)
        search.subcategory = value
        Changed()
    end)
    SetUpChoice("trait")
    SetUpChoice("enchantment")
    SetUpChoice("unknown")

    SetUpRange(filters.level.field, "levelMin", "levelMax", true)
    SetUpLevelKind(filters.level.kind)
    SetUpRange(filters.price.field, "priceMin", "priceMax", true)
    SetUpRange(filters.unitPrice.field, "unitPriceMin", "unitPriceMax")
    Widgets.SetUpLevelButtons(filters.quality.field, QualityLevels(), function(low, high)
        search.qualityMin, search.qualityMax = low, high
        Changed()
    end)
    Widgets.SetUpLevelButtons(filters.deal.field, DealLevels(), function(low, high)
        search.dealMin, search.dealMax = low, high
        Changed()
    end)
    Widgets.SetUpButton(page.left:GetNamedChild("Reset"), Browse.Reset)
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
    filters.category.field.SetChoices(categories)
    filters.category.field.SetValue(search.category)
    filters.category.isShown = #categories > 1

    local params, types = Store.GetCategory(search.category), {}
    for i = 1, params:GetNumSubcategories() do
        types[i] = { name = params:GetSubcategoryName(i), value = i > 1 and params:GetSubcategoryKey(i) or nil,
            icons = params:GetSubcategoryIcons(i) }
    end
    page.types.SetChoices(types, search.subcategory, params:GetFormattedName())

    for name, kind in pairs({ trait = "Traits", enchantment = "Enchantments" }) do
        local choices = Store.GetFeatureChoices(Store.GetFeatureKey(search.category, kind))
        filters[name].field.SetChoices(choices)
        filters[name].field.SetValue(search[name])
        filters[name].isShown = #choices > 1
    end
    filters.level.isShown = Store.GetFeatureKey(search.category, "LevelRange") ~= nil

    filters.text.field.SetValue(search.text or "", force)
    filters.level.field.Update(force)
    UpdateLevelKind()
    filters.price.field.Update(force)
    filters.unitPrice.field.Update(force)
    filters.quality.field.SetValue(search.qualityMin, search.qualityMax)
    filters.deal.field.SetValue(search.dealMin, search.dealMax)
    local choices = Store.GetUnknownChoices(search.category)
    filters.unknown.field.SetChoices(choices)
    filters.unknown.field.SetValue(search.unknown)
    filters.unknown.isShown = #choices > 1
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

local function SetUpResults()
    Widgets.SetUpHeader(page.header, { Deal = "deal", Price = "price", UnitPrice = "unitPrice", StackCount = "stackCount",
        Time = "time" }, SetSort)
    Widgets.SetUpButton(page.more, Browse.ShowMore)
    Widgets.SetUpList(page.results, {
        template = "AdvancedTrader_ResultRow", rowHeight = 50,
        parts = { "Icon", "Name", "Note", "Deal", "Price", "UnitPrice", "StackCount", "Time" },
        Fill = function(row, item)
            Widgets.FillItemCell(row, item, ItemNote(item), Store.pageWidth - WIDTH_BESIDE_NAMES)
            row.price:SetText(AT.FormatGold(item.price))
            row.unitPrice:SetText(Widgets.FormatUnitPrice(item.unitPrice))
            row.stackCount:SetText(ZO_CommaDelimitNumber(item.stackCount))
            row.time:SetText(Widgets.FormatTimeLeft(item.expiresAt - GetTimeStamp()))
            local text, color = Widgets.FormatDeal(item)
            row.price:SetColor(unpack(item.margin and color or COLORS.text)) -- plain when there's nothing to compare with
            row.deal:SetText(STATES[item.state] or text)
            row.deal:SetColor(unpack(item.state and COLORS.accent or color))
            row:SetAlpha((item.state == "bought" or item.state == "gone") and 0.45 or 1)
        end,
        IsChosen = Store.WasPreviewed,
        OnEnter = function(row, item)
            Widgets.ShowItemTooltip(row, item, true)
            if not item.margin then -- its 0% isn't a real one
                InitializeTooltip(InformationTooltip, row.deal, LEFT, 12, 0, RIGHT)
                SetTooltipText(InformationTooltip, "No price data")
            end
            if Store.CanPreview(item) then WINDOW_MANAGER:SetMouseCursor(MOUSE_CURSOR_PREVIEW) end
            Store.UpdateKeybinds()
        end,
        OnExit = function()
            Widgets.HideItemTooltip()
            ClearTooltip(InformationTooltip)
            WINDOW_MANAGER:SetMouseCursor(MOUSE_CURSOR_DO_NOT_CARE)
            Store.UpdateKeybinds()
        end,
        OnDoubleClick = function(item) Browse.Buy(item) end,
        OnClick = function(item, mouseButton, row)
            if mouseButton ~= MOUSE_BUTTON_INDEX_RIGHT then
                Store.Preview(item) -- as in the game's own store
                return
            end
            ClearMenu()
            if Store.CanBuy(item) then AddMenuItem("Buy", function() Browse.Buy(item) end) end
            Store.AddPreviewToMenu(item)
            AddMenuItem("Search for this item", function() Browse.SearchForItem(item) end)
            Store.AddSitesToMenu(item)
            AddMenuItem("Link in chat", function() Widgets.LinkInChat(item.link) end)
            ShowMenu(row)
        end,
    })
end

-- All listings of the same item, whatever their quality or level.
function Browse.SearchForItem(item)
    local wanted = Store.NewSearch()
    wanted.text = ZO_TradingHouseNameSearchFeature_Shared.MakeExactSearchText(
        GetItemLinkTradingHouseItemSearchName(item.link))
    wanted.sort, wanted.descending = search.sort, search.descending
    Browse.SetSearch(wanted)
end

-- The part of an item's menu that the other pages share.
function Browse.AddItemToMenu(item)
    Store.AddPreviewToMenu(item)
    AddMenuItem("See what others ask for it", function()
        Store.ShowPage("browse")
        Browse.SearchForItem(item)
    end)
    Store.AddSitesToMenu(item)
    AddMenuItem("Link in chat", function() Widgets.LinkInChat(item.link) end)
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
        Store.Confirm("Buy this?", string.format("%s\nfor %s gold", Store.WithCount(item.link, item.stackCount),
            AT.FormatGold(item.price)), "Buy", function() BuyNow(item) end)
    else
        BuyNow(item)
    end
end

function Browse.GetMainAction()
    local item = Browse.GetHovered()
    if item and Store.CanBuy(item) then return "Buy", function() Browse.Buy(item) end end
    return nil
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
    page.right.savedHint:SetHidden(#Store.GetSavedSearches() > 0)
end

local function SetUpSearches()
    local right = page.right
    Widgets.FindParts(right, "Save", "Saved", "SavedHint", "Recent")
    page.saved, page.recent = right.saved, right.recent
    Widgets.SetUpButton(right.save, Browse.SaveCurrent)
    Widgets.AddTooltip(right.save, "Save the current filters")

    Widgets.SetUpList(right.saved, {
        template = "AdvancedTrader_SearchRow", rowHeight = 30, parts = { "Label" },
        OnEnter = ShowDescription, OnExit = HideDescription, IsChosen = IsCurrent,
        Fill = function(row, entry)
            row.label:SetText(entry.name)
            row.label:SetColor(unpack(#Store.GetSavedSearchProblems(entry) > 0 and COLORS.warning or COLORS.text))
        end,
        OnClick = function(entry, mouseButton, row)
            if mouseButton == MOUSE_BUTTON_INDEX_RIGHT then OpenMenu(entry, row) else Browse.SetSearch(entry) end
        end,
    })
    Widgets.SetUpList(right.recent, {
        template = "AdvancedTrader_SearchRow", rowHeight = 28, parts = { "Label" },
        OnEnter = ShowDescription, OnExit = HideDescription,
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
end

-- The page -----------------------------------------------------------------------------------------

-- What depends on the size of the page and can't be said in the XML.
local function Layout()
    -- The categories together are as wide as the page; what their names leave is shared equally.
    local widths, left = {}, Store.pageWidth + 4
    for i, button in ipairs(page.groups) do
        widths[i] = GetStringWidthScaled(AdvancedTraderFontCount, button.group.name, 1, SPACE_INTERFACE)
        left = left - widths[i]
    end
    local x = 0
    for i, button in ipairs(page.groups) do
        local step = widths[i] + left / #page.groups
        button:SetWidth(step - 4)
        button:ClearAnchors()
        button:SetAnchor(TOPLEFT, page, TOPLEFT, x, 0)
        x = x + step
    end
    LayoutFilters()
    -- The saved searches get the larger part of the height.
    page.saved:SetHeight(math.max(zo_round((Store.pageHeight - PANEL_TOP - 92) * 0.62), 0))
    UpdateSearchLists()
end

function Browse.SetUp(control)
    page = control
    Widgets.FindParts(page, "Left", "Right", "Types", "Header", "Results", "Empty", "More", "Status")
    Widgets.SetUpBorder(page.left)
    Widgets.SetUpBorder(page.right)
    search = Store.GetLastSearch()
    Store.CleanSearch(search)
    SetUpCategories()
    SetUpFilters()
    SetUpResults()
    SetUpSearches()
    Store.OnSearchesChanged = UpdateSearchLists
    UpdateFilters(true)
    Layout()
end

-- Called when the page comes into view, and when another guild is chosen.
function Browse.Refresh()
    lastError = nil
    RunSearch()
end

function Browse.OnPreviewChanged()
    page.results.Refresh()
end

function Browse.Hide()
    EVENT_MANAGER:UnregisterForUpdate(SEARCH_TIMER)
    page.results.Show({})
end

Browse.OnRequestsChanged = UpdateStatus
