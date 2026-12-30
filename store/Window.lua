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

-- In the order of the tabs. Each page's file has a table with
--   SetUp(control)        once, when the window is made
--   Refresh()             it comes into view, or another guild was chosen
--   Hide()                it's left
--   OnRequestsChanged()   something was asked of the store, or answered
--   GetHovered()          the item the mouse is on
--   GetMainAction()       what E does now: its name and a function; nil for nothing
--   OnPreviewChanged()    optional
-- name is part of the names of its controls in Window.xml, e.g. "TabBrowse" and "PageBrowse". Those are added here,
-- as tab and control, when the window is made.
local PAGES = {
    { key = "browse", name = "Browse", object = Store.Browse },
    { key = "sell", name = "Sell", object = Store.Sell },
    { key = "listings", name = "Listings", object = Store.Listings },
}

local window, windowWidth, windowHeight = nil, 0, 0
local scene
local currentPage = nil -- one of PAGES

local function IsCurrentPage(key)
    return currentPage ~= nil and currentPage.key == key
end

function Store.IsPageShown(key)
    return IsCurrentPage(key) and scene ~= nil and scene:IsShowing()
end

local function RefreshPage()
    if currentPage then currentPage.object.Refresh() end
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
    RefreshPage()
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
    RefreshPage()
end

-- Pages and keys -----------------------------------------------------------------------------------

function Store.ShowPage(key)
    if IsCurrentPage(key) then return end
    Store.EndPreview()
    if currentPage then currentPage.object.Hide() end
    -- For the next time. A guild trader's store always opens for buying.
    if not IsUnitGuildKiosk("interact") then AT.sv.storeBankerTab = key end
    for _, page in ipairs(PAGES) do
        local isShown = page.key == key
        if isShown then currentPage = page end
        page.control:SetHidden(not isShown)
        page.tab.SetOn(isShown)
    end
    RefreshPage()
    Store.UpdateKeybinds()
end

-- What E does: it depends on the page, and on what the mouse is on.
local function GetMainAction()
    if not currentPage or Store.IsWindowAside() then return nil end
    return currentPage.object.GetMainAction()
end

-- With the mouse on an item the key previews that one, also during the preview of another; else it ends the preview.
local function GetPreviewAction()
    local item = currentPage and not Store.IsWindowAside() and currentPage.object.GetHovered()
    if item and Store.CanPreview(item) and not (Store.IsPreviewing() and Store.WasPreviewed(item)) then
        return "Preview", function() Store.Preview(item) end
    end
    if Store.IsPreviewing() then return "End preview", function() Store.EndPreview() end end
    return nil
end

-- A key for what GetAction returns, a name and a function. It isn't there while that's nil.
local function ActionKeybind(keybind, GetAction)
    return {
        keybind = keybind,
        name = function() return (GetAction()) or "" end,
        visible = function() return GetAction() ~= nil end,
        callback = function()
            local _, Run = GetAction()
            if Run then Run() end
        end,
    }
end

-- Most keys are about what's in the window, so they're gone while it's out of the way of a preview.
local keybinds = {
    alignment = KEYBIND_STRIP_ALIGN_CENTER,
    ActionKeybind("UI_SHORTCUT_PRIMARY", GetMainAction),
    {
        keybind = "UI_SHORTCUT_TERTIARY",
        name = "Show more results",
        visible = function() return IsCurrentPage("browse") and not Store.IsWindowAside() and Store.Browse.CanShowMore() end,
        callback = function() Store.Browse.ShowMore() end,
    },
    {
        keybind = "UI_SHORTCUT_NEGATIVE",
        name = "Clear all filters",
        visible = function() return IsCurrentPage("browse") and not Store.IsWindowAside() end,
        callback = function() Store.Browse.Reset() end,
    },
    {
        keybind = "UI_SHORTCUT_QUATERNARY",
        name = "Next guild",
        visible = function() return GetNumTradingHouseGuilds() > 1 and not Store.IsWindowAside() end,
        callback = function() Store.StepGuild(1) end,
    },
    -- During a preview this key moves the window out of the way and back.
    {
        keybind = "UI_SHORTCUT_SECONDARY",
        name = function()
            if Store.IsPreviewing() then return Store.IsWindowAside() and "Show the window" or "Hide the window" end
            return IsCurrentPage("browse") and "Search again" or "Refresh"
        end,
        visible = function() return Store.IsPreviewing() or not IsCurrentPage("sell") end,
        callback = function()
            if Store.IsPreviewing() then
                Store.ToggleWindow()
            elseif IsCurrentPage("browse") then
                Store.Browse.SearchAgain()
            else
                Store.Listings.Fetch()
            end
        end,
    },
    ActionKeybind("UI_SHORTCUT_QUINARY", GetPreviewAction),
}
local keybindsShown = false

function Store.UpdateKeybinds()
    if keybindsShown then KEYBIND_STRIP:UpdateKeybindButtonGroup(keybinds) end
end

function Store.OnPreviewChanged()
    if currentPage and currentPage.object.OnPreviewChanged then currentPage.object.OnPreviewChanged() end -- marks the item
    window.collapse.SetEnabled(Store.IsPreviewing())
    Store.UpdateKeybinds()
end

-- The window ---------------------------------------------------------------------------------------

local function UpdateGold()
    window.gold:SetText(AT.FormatGold(GetCurrencyAmount(CURT_MONEY, CURRENCY_LOCATION_CHARACTER))
        .. AT.GOLD_ICON)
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
        page.tab = window:GetNamedChild("Tab" .. page.name)
        Widgets.SetUpButton(page.tab, function() Store.ShowPage(page.key) end)
        page.control = window:GetNamedChild("Page" .. page.name)
        page.object.SetUp(page.control)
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
    if currentPage then currentPage.object.Hide() end
    currentPage = nil
    Store.CloseRequests()
    SCENE_MANAGER:Hide("advancedTraderStore")
end

function Store.OnRequestsChanged()
    if Store.isOpen and currentPage then currentPage.object.OnRequestsChanged() end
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

    Store.InitializeDialogs()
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
