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
    })

    local sv, defaults = AT.sv, AT.defaults
    LAM:RegisterOptionControls(AT.name .. "Settings", {
        {
            type = "description",
            text = "Prices are the middle of the suggested price range from Tamriel Trade Centre and ESO-Hub, or of their sale averages when neither suggests a price. For items neither has sales of, it's what your own guilds sold them for, as far as the AdvancedTrader client has collected it. Any one of the three is enough. The client reads all of them outside the game, so TTC's and ESO-Hub's own addons don't have to be turned on. /atprice <item link> shows the numbers.",
        },
        {
            type = "checkbox",
            name = "Deal rating on trader results",
            tooltip = "Show how far below (or above) AdvancedTrader's price each guild trader result is, coloured by deal rating.",
            getFunc = function() return sv.showDealOnResults end,
            setFunc = function(value) sv.showDealOnResults = value end,
            default = defaults.showDealOnResults,
        },
        {
            type = "checkbox",
            name = "Show profit instead of margin",
            tooltip = "Show the gold you'd make reselling at AdvancedTrader's price instead of the margin in percent.",
            getFunc = function() return sv.showProfit end,
            setFunc = function(value) sv.showProfit = value end,
            default = defaults.showProfit,
        },
        {
            type = "checkbox",
            name = "Pre-fill listing price",
            tooltip = "In AwesomeGuildStore's sell tab, start items you haven't listed before at AdvancedTrader's price instead of vendor price x3. Items you have listed before start at your last price. The button above the price sets AdvancedTrader's price at any time.",
            getFunc = function() return sv.prefillListingPrice end,
            setFunc = function(value) sv.prefillListingPrice = value end,
            default = defaults.prefillListingPrice,
            requiresReload = false,
        },
        {
            type = "checkbox",
            name = "Price on tooltips",
            tooltip = "Add a line to item tooltips with AdvancedTrader's price and the value of the whole stack.",
            getFunc = function() return sv.showTooltipPrice end,
            setFunc = function(value) sv.showTooltipPrice = value end,
            default = defaults.showTooltipPrice,
        },
        {
            type = "checkbox",
            name = "Sources on tooltips",
            tooltip = "Add a second line with what TTC, ESO-Hub and your own guilds say. With this you can turn off the price blocks TTC and ESO-Hub add to tooltips themselves, in their own settings.",
            getFunc = function() return sv.showTooltipSources end,
            setFunc = function(value) sv.showTooltipSources = value end,
            disabled = function() return not sv.showTooltipPrice end,
            default = defaults.showTooltipSources,
        },
        {
            type = "checkbox",
            name = "Download missed guild sales",
            tooltip = "Ask the server, in the background, for guild sales made while you were offline, back to the last time it was complete. Only asks; the sales are never read in game. /athistory shows how far it is.",
            getFunc = function() return sv.downloadHistory end,
            setFunc = AT.SetHistoryDownload,
            default = defaults.downloadHistory,
        },
    })
end
