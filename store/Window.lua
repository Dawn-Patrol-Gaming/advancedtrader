-- The guild store window, in place of the game's own one.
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
local COLORS, FONTS = Widgets.COLORS, Widgets.FONTS

local EVENT_NAME = AT.name .. "StoreWindow"
local SYSTEM_NAME = "tradingHouse"
local MAX_WIDTH, MAX_HEIGHT, MIN_WIDTH, MIN_HEIGHT = 1400, 860, 1000, 680
local TOP_BAR_HEIGHT, PADDING = 44, 12

local PAGES = {
    { key = "browse", name = "Buy", object = "Browse" },
    { key = "sell", name = "Sell", object = "Sell" },
    { key = "listings", name = "My listings", object = "Listings" },
}

local window = nil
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

local function GetGuilds()
    local guilds = {}
    for i = 1, GetNumTradingHouseGuilds() do
        local guildId, guildName = GetTradingHouseGuildDetails(i)
        guilds[i] = { value = guildId, name = guildName }
    end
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

function Store.CanSell()
    return Store.guildId ~= nil and CanSellOnTradingHouse(Store.guildId)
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
    if currentPage then GetPageObject(currentPage).Hide() end
    currentPage = key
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
        if Store.Sell.CanList() then return "List it", Store.Sell.List end
    elseif currentPage == "listings" then
        local item = Store.Listings.GetHovered()
        if item and not item.state then return "Take down", function() Store.Listings.Cancel(item) end end
    end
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
        keybind = "UI_SHORTCUT_SECONDARY",
        name = function() return currentPage == "browse" and "Search again" or "Refresh" end,
        visible = function() return currentPage ~= "sell" end,
        callback = function()
            if currentPage == "browse" then Store.Browse.SearchAgain() else Store.Listings.Fetch() end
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
local keybindsShown = false

function Store.UpdateKeybinds()
    if keybindsShown then KEYBIND_STRIP:UpdateKeybindButtonGroup(keybinds) end
end

-- The window ---------------------------------------------------------------------------------------

local function UpdateGold()
    window.gold:SetText(AT.FormatGold(GetCurrencyAmount(CURT_MONEY, CURRENCY_LOCATION_CHARACTER))
        .. " |t16:16:EsoUI/Art/currency/currency_gold.dds|t")
end

local function CreateTopBar(width)
    local x = PADDING
    for _, page in ipairs(PAGES) do
        local tab = Widgets.Button(window, page.name, function() Store.ShowPage(page.key) end)
        Widgets.Place(tab, x, PADDING, 124, 32)
        tabs[page.key] = tab
        x = x + 130
    end

    local guildX = x + 30
    window.previousGuild = Widgets.Button(window, "<", function() Store.StepGuild(-1) end)
    Widgets.Place(window.previousGuild, guildX, PADDING, 28, 32)
    window.guild = Widgets.Dropdown(window, Store.SelectGuild)
    Widgets.Place(window.guild, guildX + 34, PADDING, 280, 32)
    window.nextGuild = Widgets.Button(window, ">", function() Store.StepGuild(1) end)
    Widgets.Place(window.nextGuild, guildX + 320, PADDING, 28, 32)

    window.gold = Widgets.Label(window, "", FONTS.bold, COLORS.gold, TEXT_ALIGN_RIGHT)
    Widgets.Place(window.gold, width - 300, PADDING, 240, 32)
    local close = Widgets.Button(window, "X", function() SCENE_MANAGER:HideCurrentScene() end)
    Widgets.Place(close, width - PADDING - 32, PADDING, 32, 32)
end

-- Made the first time a store is opened.
local function CreateStoreWindow()
    window = WINDOW_MANAGER:CreateTopLevelWindow(AT.name .. "Store")
    Store.window = window
    local width = zo_clamp(GuiRoot:GetWidth() - 60, MIN_WIDTH, MAX_WIDTH)
    local height = zo_clamp(GuiRoot:GetHeight() - 130, MIN_HEIGHT, MAX_HEIGHT)
    window:SetDimensions(width, height)
    -- Up a little from the middle, for the keys at the bottom of the screen.
    window:SetAnchor(CENTER, GuiRoot, CENTER, 0, -28)
    window:SetMouseEnabled(true)
    window:SetHidden(true)
    local background = Widgets.Panel(window, COLORS.window, true)
    background:SetAnchorFill(window)

    CreateTopBar(width)
    local pageWidth, pageHeight = width - 2 * PADDING, height - TOP_BAR_HEIGHT - 2 * PADDING - 4
    for _, page in ipairs(PAGES) do
        local control = WINDOW_MANAGER:CreateControl(AT.name .. "StorePage" .. page.object, window, CT_CONTROL)
        Widgets.Place(control, PADDING, TOP_BAR_HEIGHT + PADDING + 4, pageWidth, pageHeight)
        control:SetHidden(true)
        pages[page.key] = control
        Store[page.object].Create(control, pageWidth, pageHeight)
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
        Widgets.HideItemTooltip()
        ClearTooltip(InformationTooltip)
        ClearMenu()
    end
end

local tradingHouse = {}

local function CreateScene()
    scene = ZO_InteractScene:New("advancedTraderStore", SCENE_MANAGER, {
        type = AT.name .. "Store",
        interactTypes = { INTERACTION_TRADINGHOUSE },
        OnInteractSwitch = function() tradingHouse:CloseTradingHouse() end,
    })
    scene:AddFragmentGroup(FRAGMENT_GROUP.MOUSE_DRIVEN_UI_WINDOW)
    scene:AddFragment(FRAME_INTERACTION_STANDARD_RIGHT_PANEL_MEDIUM_LEFT_PANEL_FRAGMENT)
    scene:AddFragment(TRADING_HOUSE_WINDOW_SOUNDS)
    scene:RegisterCallback("StateChange", OnSceneStateChange)
end

-- What the game calls when a store is opened and closed.
function tradingHouse:OpenTradingHouse()
    if not window then CreateStoreWindow() end
    Store.isOpen = true
    Store.guildId = nil -- which guilds there are is usually known a moment later, with OnReady
    Store.OpenRequests()
    currentPage = nil
    Store.ShowPage(IsUnitGuildKiosk("interact") and "browse" or AT.sv.storeBankerTab)
    if Store.IsReady() then Store.OnReady() end
end

function tradingHouse:CloseTradingHouse()
    if not Store.isOpen then return end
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
