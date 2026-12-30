-- Settings panel (LibAddonMenu-2.0, when installed) and the /atprice chat command.

local AT = AdvancedTrader

local FormatGold = AT.FormatGold

-- /atprice <item link>: the price and what went into it.
local function PriceCommand(text)
    local itemLink = text and text:match("|H%d:item:[^|]+|h[^|]*|h")
    if not itemLink then
        AT.Print("Usage: /atprice <item link> (shift-click an item into chat)")
        return
    end
    local details = AT.GetPriceDetails(itemLink)
    if not details then
        AT.Print("%s: no price from TTC, ESO-Hub or your guilds", itemLink)
        return
    end
    AT.Print("%s: %s gold (%s)", itemLink, FormatGold(details.price), AT.DescribePrice(itemLink))
    for _, source in ipairs(details.sources) do
        -- The client passes on only the best number of each source.
        local price = source.low and "suggested " .. FormatGold(source.low) .. " to " .. FormatGold(source.high)
            or source.sale and "sales average " .. FormatGold(source.sale)
            or source.asking and "asking " .. FormatGold(source.asking) or "no price"
        AT.Print("  %s: %s (%d %s)", source.name, price, source.saleCount > 0 and source.saleCount or source.askingCount,
            source.saleCount > 0 and "sales" or "listings")
    end
    if details.guild then
        AT.Print("  Your guilds: %s (%d sold in the last 30 days)", FormatGold(details.guild.price), details.guild.count)
    end
end

-- An option for one of the saved settings. more: whatever else LibAddonMenu should know about it, or in place of what
-- is filled in here. OnChange: called after the setting was changed.
local function Option(kind, field, name, tooltip, more, OnChange)
    local option = {
        type = kind, name = name, tooltip = tooltip, default = AT.defaults[field],
        getFunc = function() return AT.sv[field] end,
        setFunc = function(value)
            AT.sv[field] = value
            if OnChange then OnChange() end
        end,
    }
    for key, value in pairs(more or {}) do option[key] = value end
    return option
end

-- A dropdown of the prices AT.GetPriceOfType knows.
local function PriceTypeOption(field, name, tooltip, more, OnChange)
    local option = Option("dropdown", field, name, tooltip .. " Lowest and highest are the ends of the price ranges TTC "
        .. "and ESO-Hub suggest. Average is the price on the tooltip.", more, OnChange)
    option.choices, option.choicesValues = { "Lowest", "Average", "Highest" }, { "lowest", "average", "highest" }
    return option
end

-- The guild store window. The page for the searches as text: LibAddonMenu shows what getFunc returned when
-- the panel was opened, so the text is made anew at every look.
local importText = ""

local function RestoreSearches()
    if AT.Store.RestorePreviousSearches() then
        AT.Print("Your saved searches are as they were when you logged in. Click again to undo that.")
    end
end

local function AddSearchesFromText()
    local added, known, unreadable = AT.Store.ImportSearches(importText)
    AT.Print("%d searches added, %d were there already", added, known)
    for _, line in ipairs(unreadable) do
        AT.Print("This couldn't be read: %s", (line:gsub("|", "||")))
    end
    importText = ""
end

local function GetStoreOptions()
    local function HasAwesomeGuildStore() return AwesomeGuildStore ~= nil end
    local function IsOff() return not AT.sv.useStore or HasAwesomeGuildStore() end
    local whileOn = { disabled = IsOff }
    return {
        {
            type = "description",
            text = AwesomeGuildStore
                and "AwesomeGuildStore is on, so its window is used. Turn it off under Add-Ons to use AdvancedTrader's own. Its saved searches and last prices have been taken over already."
                or "AdvancedTrader's own guild store window, with saved searches, deals and your last prices.",
        },
        Option("checkbox", "useStore", "Use AdvancedTrader's store window", "Off: the game's own guild store window.",
            { disabled = HasAwesomeGuildStore, requiresReload = true }),
        Option("checkbox", "storeSkipTraderDialog", "Go straight to the store at traders",
            "Skip the trader's dialog. Hold Shift while talking to them to see it.", whileOn),
        {
            type = "button", name = "Window back to its place",
            tooltip = "Drag the store window by its top bar to move it. This puts it back at the right edge of the screen.",
            func = function()
                AT.sv.storeWindowPosition = false
                AT.Store.PlaceWindow()
            end,
            disabled = function() return IsOff() or not AT.sv.storeWindowPosition end,
        },
        Option("checkbox", "storeConfirmBuy", "Ask before buying", "Show the item and its price once more before buying it.",
            whileOn),
        Option("checkbox", "storeNotifyBuy", "Say in chat what you bought", nil, whileOn),
        Option("checkbox", "storeNotifyCancel", "Say in chat what you took down", nil, whileOn),
        Option("checkbox", "storeNotifyList", "Say in chat what you listed", nil, whileOn),
        {
            type = "editbox",
            name = "Your saved searches as text",
            tooltip = "Copy this to keep it, or to take your searches to another computer. One line is one search.",
            isMultiline = true, isExtraWide = true, maxChars = 30000,
            getFunc = AT.Store.ExportSearches,
            setFunc = function() end, -- only to copy from
        },
        {
            type = "editbox",
            name = "Add searches from text",
            tooltip = "Paste a text from the field above here, then click Add.",
            isMultiline = true, isExtraWide = true, maxChars = 30000,
            getFunc = function() return importText end,
            setFunc = function(text) importText = text end,
        },
        {
            type = "button", name = "Add", width = "half", func = AddSearchesFromText,
            tooltip = "Searches you already have aren't added twice.",
            disabled = function() return importText == "" end,
        },
        {
            type = "button", name = "Undo changes", width = "half", func = RestoreSearches,
            tooltip = "Bring back your saved searches as they were when you logged in.",
            isDangerous = true, warning = "This replaces your saved searches with those from your last login.",
        },
    }
end

function AT.InitializeSettings()
    SLASH_COMMANDS["/atprice"] = PriceCommand

    local LAM = LibAddonMenu2
    if not LAM then return end

    LAM:RegisterAddonPanel(AT.name .. "Settings", {
        type = "panel",
        name = AT.displayName,
        author = "@g0thiCiCecReaM",
        version = AT.version,
        registerForDefaults = true,
        registerForRefresh = true, -- some options are only available while another one is on
    })

    local whileOnTooltips = { disabled = function() return not AT.sv.showTooltipPrice end }
    LAM:RegisterOptionControls(AT.name .. "Settings", {
        {
            type = "description",
            text = "Prices are the middle of the suggested price range from Tamriel Trade Centre and ESO-Hub, or of their sale averages when neither suggests a price. For items neither has sales of, it's what your own guilds sold them for, as far as the AdvancedTrader client has collected it. Any one of the three is enough. The client reads all of them outside the game, so TTC's and ESO-Hub's own addons don't have to be turned on. /atprice <item link> shows the numbers.",
        },
        Option("checkbox", "showDealOnResults", "Deal rating on trader results",
            "Show how far below (or above) AdvancedTrader's price each guild trader result is, coloured by deal rating."),
        Option("checkbox", "showProfit", "Show profit instead of margin",
            "Show the gold you'd make reselling at AdvancedTrader's price instead of the margin in percent."),
        Option("checkbox", "prefillListingPrice", "Pre-fill listing price",
            "Start items you haven't listed before at AdvancedTrader's price instead of vendor price x3. Items you have listed before start at your last price. A button sets AdvancedTrader's price at any time."),
        PriceTypeOption("listingPriceType", "Suggested listing price is based on",
            "Where the suggested price on the store window's Sell page starts from."),
        Option("slider", "listingPricePercent", "Percent over or under it",
            "Below 0 lists for less than that price, so that things sell faster: -5 is 5% under it. Above 0 lists for more. For items you haven't listed before, and for the Suggested button on the Sell page. Items you have listed before still start at your last price.",
            { min = -50, max = 50, step = 1, clampInput = true }),
        Option("checkbox", "showTooltipPrice", "Price on tooltips",
            "Add AdvancedTrader's price and the value of the whole stack to item tooltips.", nil, AT.UpdateOtherTooltips),
        Option("checkbox", "showTooltipSpreads", "Averages, lowest and highest on tooltips",
            "Add the suggested range, and the average, lowest and highest of all sales and of all asking prices, from TTC, ESO-Hub and your own guilds together.",
            whileOnTooltips),
        Option("checkbox", "showTooltipSources", "Sources on tooltips",
            "Add a line each for what TTC, ESO-Hub and your own guilds say.", whileOnTooltips),
        Option("checkbox", "hideOtherTooltips", "Turn off TTC's and ESO-Hub's tooltips",
            "Turn off the price blocks TTC and ESO-Hub add to tooltips themselves, in those addons' own settings, as long as AdvancedTrader's price is on tooltips. Unticking this turns on again what it turned off. Untick it before removing AdvancedTrader.",
            whileOnTooltips, AT.UpdateOtherTooltips),
        Option("checkbox", "showInventoryPrice", "Guild trader price in the Value column",
            "Show what the whole stack should bring at a guild trader, in yellow, instead of what a merchant pays. Applies to the backpack, banks, craft bag and deconstruction lists, also for sorting. Bound and stolen items and items without a price keep the merchant's value.",
            nil, AT.RefreshInventoryValues),
        PriceTypeOption("inventoryPriceType", "Unit price for the Value column",
            "Which price is multiplied by the size of the stack.",
            { disabled = function() return not AT.sv.showInventoryPrice end }, AT.RefreshInventoryValues),
        Option("checkbox", "downloadHistory", "Download missed guild sales",
            "Ask the server, in the background, for guild sales made while you were offline, back to the last time it was complete. Only asks; the sales are never read in game. /athistory shows how far it is.\nOnly for the AdvancedTrader client; off without it, and next to LibHistoire.",
            { setFunc = AT.SetHistoryDownload, disabled = AT.historyBlocked ~= nil }),
        {
            type = "submenu",
            name = "Guild store",
            controls = GetStoreOptions(),
        },
    })
end
