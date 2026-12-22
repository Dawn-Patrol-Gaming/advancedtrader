-- Settings panel (LibAddonMenu-2.0, when installed) and the /atprice chat command.

local AT = AdvancedTrader

local FormatGold = AT.FormatGold

local function FormatCount(value)
    return value and tostring(value) or "0"
end

-- /atprice <item link>: the blend and what went into it.
local function PriceCommand(text)
    local itemLink = text and text:match("|H%d:item:[^|]+|h[^|]*|h")
    if not itemLink then
        AT.Print("Usage: /atprice <item link> (shift-click an item into chat)")
        return
    end
    local details = AT.GetPriceDetails(itemLink)
    if not details then
        AT.Print("%s: no TTC or ESO-Hub price", itemLink)
        return
    end
    AT.Print("%s: %s gold (%s %s)", itemLink, FormatGold(details.price), FormatCount(details.count), details.basis)
    AT.Print("  TTC sales %s (%s), listings %s (%s)", FormatGold(details.ttcSale), FormatCount(details.ttcSaleCount),
        FormatGold(details.ttcListing), FormatCount(details.ttcListingCount))
    AT.Print("  ESO-Hub sales %s (%s), listings %s (%s)", FormatGold(details.hubSale), FormatCount(details.hubSaleCount),
        FormatGold(details.hubListing), FormatCount(details.hubListingCount))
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
            text = "Prices are a blend of Tamriel Trade Centre and ESO-Hub sale averages (listing averages when neither has sales), weighted by how many sales each saw. /atprice <item link> shows the numbers.",
        },
        {
            type = "checkbox",
            name = "Deal rating on trader results",
            tooltip = "Show how far below (or above) the blended price each guild trader result is, coloured by deal rating.",
            getFunc = function() return sv.showDealOnResults end,
            setFunc = function(value) sv.showDealOnResults = value end,
            default = defaults.showDealOnResults,
        },
        {
            type = "checkbox",
            name = "Show profit instead of margin",
            tooltip = "Show the gold you'd make reselling at the blended price instead of the margin in percent.",
            getFunc = function() return sv.showProfit end,
            setFunc = function(value) sv.showProfit = value end,
            default = defaults.showProfit,
        },
        {
            type = "checkbox",
            name = "Pre-fill listing price",
            tooltip = "In AwesomeGuildStore's sell tab, start items you haven't listed before at the blended price instead of vendor price x3.",
            getFunc = function() return sv.prefillListingPrice end,
            setFunc = function(value) sv.prefillListingPrice = value end,
            default = defaults.prefillListingPrice,
            requiresReload = false,
        },
        {
            type = "checkbox",
            name = "Blended price on tooltips",
            tooltip = "Add a line to item tooltips with the blended price, the number of sales (or listings) behind it, and the value of the whole stack.",
            getFunc = function() return sv.showTooltipPrice end,
            setFunc = function(value) sv.showTooltipPrice = value end,
            default = defaults.showTooltipPrice,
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
