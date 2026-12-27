-- The guild store window, in place of the game's own one. Its layout is in Window.xml.
--
-- The game opens whatever window is registered for its trading house system (SYSTEMS), so ours is put there.
-- That happens at login, before the game's window has set itself up; it then never does, and costs
-- nothing. With a gamepad the game's window for that is used as always.
--
-- While AwesomeGuildStore is turned on, all of this stays off: it builds on the game's own window. Its saved
-- searches and prices are taken over then (Import.lua).

local AT = AdvancedTrader
local Store = AT.Store
local Widgets = Store.Widgets

local EVENT_NAME = AT.name .. "StoreWindow"
local SYSTEM_NAME = "tradingHouse"
local MAX_WIDTH, MAX_HEIGHT, MIN_WIDTH, MIN_HEIGHT = 1440, 900, 1000, 720
local GOOD_WIDTH = 1280 -- the Buy page needs this much for the names
Store.TOOLTIP_SPACE = 880 -- beside the window, for an item's tooltip and the one it's compared with

local PAGES = {
    { key = "browse", object = "Browse" },
    { key = "sell", object = "Sell" },
    { key = "listings", object = "Listings" },
}

local window, windowWidth, windowHeight = nil, 0, 0
local scene
local currentPage = nil
local tabs, pages = {}, {}

local function GetPageObject(key)
    for _, page in ipairs(PAGES) do
        if page.key == key then return Store[page.object] end
    end
    return nil
end

function Store.IsPageShown(key)
    return currentPage == key and scene ~= nil and scene:IsShowing()
end

-- Dialogs ------------------------------------------------------------------------------------------

local CONFIRM_DIALOG, TEXT_DIALOG = "ADVANCED_TRADER_CONFIRM", "ADVANCED_TRADER_TEXT"

local function RegisterDialogs()
    ZO_Dialogs_RegisterCustomDialog(CONFIRM_DIALOG, {
        canQueue = true,
        title = { text = "<<1>>" },
        mainText = { text = "<<1>>" },
        buttons = {
            { text = SI_DIALOG_ACCEPT, callback = function(dialog) dialog.data.OnYes() end },
            { text = SI_DIALOG_CANCEL },
        },
    })
    ZO_Dialogs_RegisterCustomDialog(TEXT_DIALOG, {
        canQueue = true,
        title = { text = "<<1>>" },
        mainText = { text = "<<1>>" },
        editBox = { maxInputCharacters = 80, selectAll = true },
        buttons = {
            {
                text = SI_DIALOG_ACCEPT, requiresTextInput = true,
                callback = function(dialog) dialog.data.OnText(ZO_Dialogs_GetEditBoxText(dialog)) end,
            },
            { text = SI_DIALOG_CANCEL },
        },
    })
end

function Store.Confirm(title, text, buttonText, OnYes)
    ZO_Dialogs_ShowDialog(CONFIRM_DIALOG, { OnYes = OnYes },
        { titleParams = { title }, mainTextParams = { text }, buttonTextOverrides = { buttonText } })
end

function Store.AskText(title, text, current, OnText)
    ZO_Dialogs_ShowDialog(TEXT_DIALOG, { OnText = OnText },
        { titleParams = { title }, mainTextParams = { text }, initialEditText = current })
end

-- What happened, in chat ---------------------------------------------------------------------------

local function ItemText(link, stackCount)
    link = link:gsub("^|H0", "|H1")
    return stackCount > 1 and link .. " x " .. ZO_CommaDelimitNumber(stackCount) or link
end

-- Failures are always said: the window may be on another page, or closed, by the time they're known.
function Store.OnBought(item, success, errorText)
    if success then
        if AT.sv.storeNotifyBuy then
            AT.Print("Bought %s for %s gold from %s (%s)", ItemText(item.link, item.stackCount), AT.FormatGold(item.price),
                ZO_LinkHandler_CreateDisplayNameLink(item.seller), item.guildName or "")
        end
    elseif errorText ~= Store.DROPPED then
        AT.Print("Couldn't buy %s: %s", ItemText(item.link, item.stackCount), errorText)
    end
end

function Store.OnListed(offer, success, errorText)
    if success then
        if AT.sv.storeNotifyList then
            AT.Print("Listed %s for %s gold", ItemText(offer.link, offer.quantity), AT.FormatGold(offer.price))
        end
    elseif errorText ~= Store.DROPPED then
        AT.Print("Couldn't list %s: %s", ItemText(offer.link, offer.quantity), errorText)
    end
end

function Store.OnCanceled(item, success, errorText)
    if success then
        if AT.sv.storeNotifyCancel then
            AT.Print("Took down %s, listed for %s gold", ItemText(item.link, item.stackCount), AT.FormatGold(item.price))
        end
    elseif errorText ~= Store.DROPPED then
        AT.Print("Couldn't take down %s: %s", ItemText(item.link, item.stackCount), errorText)
    end
end

-- Guilds -------------------------------------------------------------------------------------------

-- In the order of your own guild list. The store has them in another order.
local function GetGuilds()
    local places = {}
    for i = 1, GetNumGuilds() do places[GetGuildId(i)] = i end
    local guilds = {}
    for i = 1, GetNumTradingHouseGuilds() do
        local guildId, guildName = GetTradingHouseGuildDetails(i)
        guilds[i] = { value = guildId, name = guildName, place = places[guildId] or GetNumGuilds() + i }
    end
    table.sort(guilds, function(a, b) return a.place < b.place end)
    return guilds
end

local function UpdateGuilds()
    local guilds = GetGuilds()
    window.guild.SetChoices(guilds)
    window.guild.SetValue(Store.guildId)
    local several = #guilds > 1
    window.previousGuild:SetHidden(not several)
    window.nextGuild:SetHidden(not several)
end

-- The store itself is switched by the request queue, with the first request for this guild.
function Store.SelectGuild(guildId)
    if guildId == Store.guildId then return end
    Store.guildId = guildId
    AT.sv.storeLastGuild = guildId
    Store.DropRequests("search")
    Store.DropRequests("listings")
    window.guild.SetValue(guildId)
    if currentPage then GetPageObject(currentPage).Refresh() end
end

-- While something is fetched from the bank the store is closed for the game, so the last answer stays.
local canSell = false
function Store.CanSell()
    if not Store.IsAtBank() then canSell = Store.guildId ~= nil and CanSellOnTradingHouse(Store.guildId) end
    return canSell
end

function Store.StepGuild(offset)
    local guilds = GetGuilds()
    for i, guild in ipairs(guilds) do
        if guild.value == Store.guildId then
            Store.SelectGuild(guilds[(i - 1 + offset) % #guilds + 1].value)
            return
        end
    end
end

-- The guild from last time, if its store is one of those here.
local function FindStartGuild()
    local first = nil
    for _, guild in ipairs(GetGuilds()) do
        if guild.value == AT.sv.storeLastGuild then return guild.value end
        first = first or guild.value
    end
    return first
end

function Store.OnReady()
    if not window or not Store.isOpen then return end
    Store.guildId = FindStartGuild() or GetSelectedTradingHouseGuildId()
    UpdateGuilds()
    if currentPage then GetPageObject(currentPage).Refresh() end
end

-- Pages and keys -----------------------------------------------------------------------------------

function Store.ShowPage(key)
    if currentPage == key then return end
    Store.EndPreview()
    if currentPage then GetPageObject(currentPage).Hide() end
    currentPage = key
    -- For the next time. A guild trader's store always opens for buying.
    if not IsUnitGuildKiosk("interact") then AT.sv.storeBankerTab = key end
    for _, page in ipairs(PAGES) do
        pages[page.key]:SetHidden(page.key ~= key)
        tabs[page.key].SetOn(page.key == key)
    end
    GetPageObject(key).Refresh()
    Store.UpdateKeybinds()
end

-- What E does: it depends on the page, and on what the mouse is on.
local function GetMainAction()
    if currentPage == "browse" then
        local item = Store.Browse.GetHovered()
        if item and Store.CanBuy(item) then return "Buy", function() Store.Browse.Buy(item) end end
    elseif currentPage == "sell" then
        if Store.Sell.CanList() then return Store.Sell.GetListText(), Store.Sell.List end
    elseif currentPage == "listings" then
        local item = Store.Listings.GetHovered()
        if item and not item.state then return "Take down", function() Store.Listings.Cancel(item) end end
    end
    return nil
end

-- With the mouse on an item the key previews that one, also during the preview of another; else it ends the preview.
local function GetPreviewAction()
    local item = currentPage and not Store.IsWindowAside() and GetPageObject(currentPage).GetHovered()
    if item and Store.CanPreview(item) and not (Store.IsPreviewing() and Store.WasPreviewed(item)) then
        return "Preview", function() Store.Preview(item) end
    end
    if Store.IsPreviewing() then return "End preview", function() Store.EndPreview() end end
    return nil
end

local keybinds = {
    alignment = KEYBIND_STRIP_ALIGN_CENTER,
    {
        keybind = "UI_SHORTCUT_PRIMARY",
        name = function() return (GetMainAction()) or "" end,
        visible = function() return GetMainAction() ~= nil end,
        callback = function()
            local _, Run = GetMainAction()
            if Run then Run() end
        end,
    },

    {
        keybind = "UI_SHORTCUT_TERTIARY",
        name = "Show more results",
        visible = function() return currentPage == "browse" and Store.Browse.CanShowMore() end,
        callback = function() Store.Browse.ShowMore() end,
    },
    {
        keybind = "UI_SHORTCUT_NEGATIVE",
        name = "Clear all filters",
        visible = function() return currentPage == "browse" end,
        callback = function() Store.Browse.Reset() end,
    },
    {
        keybind = "UI_SHORTCUT_QUATERNARY",
        name = "Next guild",
        visible = function() return GetNumTradingHouseGuilds() > 1 end,
        callback = function() Store.StepGuild(1) end,
    },
}
-- These are about what's in the window, so not while it's out of the way of a preview.
for _, keybind in ipairs(keybinds) do
    local IsVisible = keybind.visible
    keybind.visible = function() return not Store.IsWindowAside() and IsVisible() end
end
-- During a preview this key moves the window out of the way and back.
keybinds[#keybinds + 1] = {
    keybind = "UI_SHORTCUT_SECONDARY",
    name = function()
        if Store.IsPreviewing() then return Store.IsWindowAside() and "Show the window" or "Hide the window" end
        return currentPage == "browse" and "Search again" or "Refresh"
    end,
    visible = function() return Store.IsPreviewing() or currentPage ~= "sell" end,
    callback = function()
        if Store.IsPreviewing() then
            Store.ToggleWindow()
        elseif currentPage == "browse" then
            Store.Browse.SearchAgain()
        else
            Store.Listings.Fetch()
        end
    end,
}
keybinds[#keybinds + 1] = {
    keybind = "UI_SHORTCUT_QUINARY",
    name = function() return (GetPreviewAction()) or "" end,
    visible = function() return GetPreviewAction() ~= nil end,
    callback = function()
        local _, Run = GetPreviewAction()
        if Run then Run() end
    end,
}
local keybindsShown = false

function Store.UpdateKeybinds()
    if keybindsShown then KEYBIND_STRIP:UpdateKeybindButtonGroup(keybinds) end
end

function Store.OnPreviewChanged()
    local page = currentPage and GetPageObject(currentPage)
    if page and page.OnPreviewChanged then page.OnPreviewChanged() end -- marks the item
    window.collapse.SetEnabled(Store.IsPreviewing())
    Store.UpdateKeybinds()
end

-- The window ---------------------------------------------------------------------------------------

local function UpdateGold()
    window.gold:SetText(AT.FormatGold(GetCurrencyAmount(CURT_MONEY, CURRENCY_LOCATION_CHARACTER))
        .. " |t16:16:EsoUI/Art/currency/currency_gold.dds|t")
end

-- The game makes the parts of its own store window when that is first opened, which never happens with ours.
-- These addons use them without checking, and have no setting to leave the store alone.
local function PrepareOtherAddons()
    if not TRADING_HOUSE or TRADING_HOUSE.initialized then return end
    -- CraftStore: marks items in the game's list of results, after every answer from the store.
    EVENT_MANAGER:UnregisterForEvent("CSEE", EVENT_TRADING_HOUSE_RESPONSE_RECEIVED)
    -- EsoTradingHub: refreshes that list and the page number before it reads the results, and hides the tabs
    -- during a scan. It can go on reading.
    if EsoTradingHub then
        local function DoNothing() end
        TRADING_HOUSE.RebuildSearchResultsPage = DoNothing
        TRADING_HOUSE.pageNumberLabel = { SetText = DoNothing }
        TRADING_HOUSE.menuBar = { SetHidden = DoNothing }
    end
end

-- At the right edge of the screen like the game's own windows, so that tooltips have room on the left; or where
-- it was dragged to.
function Store.PlaceWindow()
    if not window then return end
    local position = AT.sv.storeWindowPosition
    window:ClearAnchors()
    if position then
        -- The window or the screen can have had another size then.
        window:SetAnchor(TOPLEFT, GuiRoot, TOPLEFT, zo_clamp(position.left, 0, math.max(GuiRoot:GetWidth() - windowWidth, 0)),
            zo_clamp(position.top, 0, math.max(GuiRoot:GetHeight() - windowHeight, 0)))
    else
        -- Up a little from the middle, for the keys at the bottom of the screen.
        window:SetAnchor(RIGHT, GuiRoot, RIGHT, -12, -28)
    end
end

-- Made the first time a store is opened.
local function CreateStoreWindow()
    window = CreateControlFromVirtual(AT.name .. "Store", GuiRoot, "AdvancedTrader_StoreWindow")
    Store.window = window
    -- With room for the tooltips where the screen has it.
    local screenWidth = GuiRoot:GetWidth()
    local width = zo_clamp(screenWidth - Store.TOOLTIP_SPACE - 12, zo_clamp(screenWidth - 60, MIN_WIDTH, GOOD_WIDTH), MAX_WIDTH)
    local height = zo_clamp(GuiRoot:GetHeight() - 130, MIN_HEIGHT, MAX_HEIGHT)
    window:SetDimensions(width, height)
    windowWidth, windowHeight = width, height
    Store.PlaceWindow()
    window:SetHandler("OnMoveStop", function()
        AT.sv.storeWindowPosition = { left = zo_round(window:GetLeft()), top = zo_round(window:GetTop()) }
        Store.PlacePreview()
    end)
    -- The pages' size, from their anchors in Window.xml. They calculate with this instead of measuring controls:
    -- one that's measured while the game is still arranging the window stays where it was at that moment.
    Store.pageWidth, Store.pageHeight = width - 24, height - 72

    -- What's left of the window while it's out of the way of a preview; shown by Preview.lua.
    local handle = CreateControlFromVirtual(AT.name .. "StoreHandle", GuiRoot, "AdvancedTrader_StoreHandle")
    Store.handle = handle
    handle:SetAnchor(TOPRIGHT, window, TOPRIGHT, -12, 12)
    Widgets.FindParts(handle, "Expand")
    Widgets.SetUpButton(handle.expand, function() Store.ToggleWindow() end)

    Widgets.FindParts(window, "PreviousGuild", "Guild", "NextGuild", "Gold", "Collapse", "Close", "Background")
    Widgets.SetUpBorder(window.background)
    Widgets.SetUpButton(window.previousGuild, function() Store.StepGuild(-1) end)
    Widgets.SetUpDropdown(window.guild, Store.SelectGuild)
    Widgets.SetUpButton(window.nextGuild, function() Store.StepGuild(1) end)
    Widgets.SetUpButton(window.close, function() SCENE_MANAGER:HideCurrentScene() end)
    Widgets.SetUpButton(window.collapse, function() Store.ToggleWindow() end)
    window.collapse.SetEnabled(false)
    Widgets.AddTooltip(window.collapse, function()
        return Store.IsPreviewing() and "Hide the window to see the whole preview"
            or "While an item is previewed, this hides the window"
    end)
    for _, page in ipairs(PAGES) do
        tabs[page.key] = window:GetNamedChild("Tab" .. page.object)
        Widgets.SetUpButton(tabs[page.key], function() Store.ShowPage(page.key) end)
        pages[page.key] = window:GetNamedChild("Page" .. page.object)
        Store[page.object].SetUp(pages[page.key])
    end

    scene:AddFragment(ZO_FadeSceneFragment:New(window))
end

local function OnSceneStateChange(_, newState)
    if newState == SCENE_SHOWING then
        KEYBIND_STRIP:AddKeybindButtonGroup(keybinds)
        keybindsShown = true
        UpdateGold()
    elseif newState == SCENE_HIDING then
        keybindsShown = false
        KEYBIND_STRIP:RemoveKeybindButtonGroup(keybinds)
        Store.EndPreview(true)
        Widgets.HideItemTooltip()
        ClearTooltip(InformationTooltip)
        ClearMenu()
    end
end

local tradingHouse = {}

function Store.CloseWindow()
    if scene:IsShowing() then SCENE_MANAGER:RequestShowLeaderBaseScene(ZO_BHSCR_INTERACT_ENDED) end
end

local function CreateScene()
    scene = ZO_InteractScene:New("advancedTraderStore", SCENE_MANAGER, {
        type = AT.name .. "Store",
        interactTypes = { INTERACTION_TRADINGHOUSE },
        OnInteractSwitch = function() tradingHouse:CloseTradingHouse() end,
        -- The game ended the conversation, as in combat. Going to the bank can look the same for a moment.
        OnInteractionCanceled = function()
            if not Store.IsAtBank() then
                Store.CloseWindow()
                return
            end
            zo_callLater(function()
                if GetInteractionType() == INTERACTION_NONE then Store.CloseWindow() end
            end, 1000)
        end,
    })
    function scene:OnSceneHidden()
        local function EndStore() ZO_InteractScene.OnSceneHidden(self) end
        if not Store.EndBankVisits(function() tradingHouse:CloseTradingHouse() end, EndStore) then EndStore() end
    end
    scene:AddFragmentGroup(FRAGMENT_GROUP.MOUSE_DRIVEN_UI_WINDOW)
    scene:AddFragment(FRAME_INTERACTION_STANDARD_RIGHT_PANEL_MEDIUM_LEFT_PANEL_FRAGMENT)
    scene:AddFragment(TRADING_HOUSE_WINDOW_SOUNDS)
    scene:RegisterCallback("StateChange", OnSceneStateChange)
end

-- What the game calls when a store is opened and closed.
function tradingHouse:OpenTradingHouse()
    if Store.IsAtBank() or Store.IsLeavingBank() then return end -- only coming back from there
    if not window then
        PrepareOtherAddons()
        CreateStoreWindow()
    end
    Store.isOpen = true
    Store.guildId = nil -- which guilds there are is usually known a moment later, with OnReady
    Store.OpenRequests()
    currentPage = nil
    Store.Sell.ChooseFirstBag()
    Store.ShowPage(IsUnitGuildKiosk("interact") and "browse" or AT.sv.storeBankerTab)
    if Store.IsReady() then Store.OnReady() end
end

function tradingHouse:CloseTradingHouse()
    if not Store.isOpen or Store.IsAtBank() then return end
    Store.isOpen = false
    if currentPage then GetPageObject(currentPage).Hide() end
    currentPage = nil
    Store.CloseRequests()
    SCENE_MANAGER:Hide("advancedTraderStore")
end

function Store.OnRequestsChanged()
    if Store.isOpen and currentPage then GetPageObject(currentPage).OnRequestsChanged() end
end

-- Straight to the store -----------------------------------------------------------------------------------

-- A trader's first line is always the store. Hold Shift for the others, like hiring the trader.
local function SkipTraderDialog()
    INTERACT_WINDOW:RegisterCallback("Shown", function()
        if not AT.sv.storeSkipTraderDialog or IsShiftKeyDown() or IsInGamepadPreferredMode() then return end
        local _, optionType = GetChatterOption(1)
        if optionType == CHATTER_START_TRADINGHOUSE then SelectChatterOption(1) end
    end)
end

-- Start-up -----------------------------------------------------------------------------------------

function AT.InitializeStore()
    if IsConsoleUI() then return end
    local note = Store.InitializeSearches()
    EVENT_MANAGER:RegisterForEvent(EVENT_NAME, EVENT_PLAYER_ACTIVATED, function()
        EVENT_MANAGER:UnregisterForEvent(EVENT_NAME, EVENT_PLAYER_ACTIVATED)
        if note then AT.Print("%s", note) end
    end)

    if AwesomeGuildStore then
        local searches, prices = Store.ImportFromAwesomeGuildStore()
        if searches > 0 or prices > 0 then
            note = string.format("%sTook over %d saved searches and %d prices from AwesomeGuildStore. Turn it off to use "
                .. "AdvancedTrader's own store window.", note and note .. "\n" or "", searches, prices)
        end
        return
    end
    if not AT.sv.useStore then return end

    RegisterDialogs()
    Store.InitializeRequests()
    Store.InitializeBank()
    CreateScene()
    local system = SYSTEMS:GetSystem(SYSTEM_NAME)
    system.keyboardObject, system.keyboardRootScene = tradingHouse, scene
    AT.StopLabelingResults()
    SkipTraderDialog()
    EVENT_MANAGER:RegisterForEvent(EVENT_NAME, EVENT_MONEY_UPDATE, function()
        if Store.isOpen then UpdateGold() end
    end)
    Store.isInstalled = true
end
