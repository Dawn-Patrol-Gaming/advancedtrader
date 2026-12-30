-- Namespace and shared constants. Loaded first; everything else hangs off AdvancedTrader.

AdvancedTrader = {
    name = "AdvancedTrader",
    displayName = "AdvancedTrader",
    version = "0.1.0",
    sv = nil, -- saved variables, set in Main.lua

    defaults = {
        showDealOnResults = true, -- margin label on guild trader search results
        showProfit = false,       -- show profit in gold instead of margin %
        prefillListingPrice = true, -- AwesomeGuildStore sell tab: start new items at our price
        listingPriceType = "average", -- which price the suggested listing price starts from: lowest, average or highest
        listingPricePercent = 0,  -- and how many percent over it, or under it when negative
        lastPrices = {},          -- per server: what you last asked for each item, per piece or voucher
        lastQuantities = {},      -- per server: and how many you listed at once
        useStore = true,          -- our own guild store window (store/), while AwesomeGuildStore is off
        storeSkipTraderDialog = true, -- go straight to the store when talking to a trader
        storeBankerTab = "sell",  -- the page used last at a banker, where the next store opens: browse, sell or listings
        storeSellBag = "bank",    -- the bag its Sell page starts with, if it can be reached: backpack, bank or craftBag
        storeSellFilters = {},    -- the category and type each of its bags was last filtered by
        storeSellSort = false,    -- and how its list is sorted: { key, descending }; false: highest stack value first
        storeWindowPosition = false, -- where the window was dragged to: { left, top }; false: at the right edge
        storeConfirmBuy = true,   -- ask before buying
        storeNotifyBuy = true,    -- say in chat what was bought,
        storeNotifyCancel = true, -- taken down
        storeNotifyList = false,  -- and listed
        storeLastGuild = 0,       -- the store to start with
        storeImported = {},       -- AwesomeGuildStore's searches that were taken over already
        storeSettingsImported = false,
        showTooltipPrice = true,  -- price line on item tooltips
        showTooltipSpreads = true, -- averages, lowest and highest over all sources
        showTooltipSources = true, -- and a line for what each source says
        hideOtherTooltips = false, -- turn off the blocks TTC and ESO-Hub add to tooltips themselves
        otherTooltipsTurnedOff = {}, -- which of their settings that changed, to turn them on again
        showInventoryPrice = true, -- Value column of the inventory lists: trader price for the stack
        inventoryPriceType = "lowest", -- and which one: lowest, average or highest
        downloadHistory = true,   -- request guild sales missed while offline (History.lua)
        historyDone = {},         -- per guild: complete up to this time; nothing older is requested
        historyLog = {},          -- how each history request went, for /athistory
        guildNames = {},          -- the history files only have guild ids; the client reads the names here
        guildOrder = {},          -- per server: their ids in the order of the guild menu, for its lists
        itemFacts = {},           -- answers to the client's questions about items (Items.lua)
        itemFactsDone = 0,        -- how many of them
        itemFactsFor = 0,         -- and to which list of questions
    },

    -- Deal levels, same scale as Master Merchant's so the AwesomeGuildStore deal filter ids line up.
    DEAL_DONT_SHOW = -1,
    DEAL_OVERPRICED = 0,
    DEAL_OKAY = 1,
    DEAL_REASONABLE = 2,
    DEAL_GOOD = 3,
    DEAL_GREAT = 4,
    DEAL_BUYIT = 5,
}

-- The part of a saved list that belongs to the server you're on, e.g. of lastPrices.
function AdvancedTrader.GetForThisServer(name)
    local list, world = AdvancedTrader.sv[name], GetWorldName()
    list[world] = list[world] or {}
    return list[world]
end

function AdvancedTrader.Print(fmt, ...)
    local message = select("#", ...) > 0 and string.format(fmt, ...) or fmt
    CHAT_ROUTER:AddSystemMessage("|c6EB5FF[AdvancedTrader]|r " .. message)
end
