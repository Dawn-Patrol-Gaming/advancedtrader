-- Reference price for an item: a blend of Tamriel Trade Centre and ESO-Hub data.
--
-- Both sources are crowd data that their desktop apps keep up to date (TTC's PriceTableNA/EU.lua,
-- LibEsoHubPrices' PriceData*.lua). The blend is the mean of each source's sale average, weighted
-- by how many sales that average is built on. When neither source has sales for the item, the same
-- blend is made from their listing averages instead.

local AT = AdvancedTrader

local MAX_CACHE_ENTRIES = 5000

local cache = {}
local cacheSize = 0

-- TTC: TamrielTradeCentrePrice:GetPriceInfo returns a table built by TamrielTradeCentre_PriceInfo:New
-- (Avg, EntryCount, SaleAvg, SaleEntryCount, SuggestedPrice, ...) or nil.
local function GetTTCData(itemLink)
    if not TamrielTradeCentrePrice or not TamrielTradeCentrePrice.GetPriceInfo then return nil end
    local ok, info = pcall(TamrielTradeCentrePrice.GetPriceInfo, TamrielTradeCentrePrice, itemLink)
    if not ok or type(info) ~= "table" then return nil end
    return info
end

-- ESO-Hub: LibEsoHubPrices.GetItemPriceData returns averageSales/numberOfSales and
-- averageListing/numberOfListings (plus suggested ranges), or nil.
local function GetEsoHubData(itemLink)
    if not LibEsoHubPrices or not LibEsoHubPrices.GetItemPriceData then return nil end
    local ok, data = pcall(LibEsoHubPrices.GetItemPriceData, itemLink)
    if not ok or type(data) ~= "table" then return nil end
    return data
end

-- Weighted mean over { {average, count}, ... }; entries without a positive average are skipped.
-- A missing count counts as one sample. Returns average, total count (or nil).
local function WeightedMean(samples)
    local sum, total = 0, 0
    for i = 1, #samples do
        local average, count = samples[i][1], samples[i][2]
        if average and average > 0 then
            local weight = (count and count > 0) and count or 1
            sum = sum + average * weight
            total = total + weight
        end
    end
    if total == 0 then return nil end
    return sum / total, total
end

local function Compute(itemLink)
    local ttc = GetTTCData(itemLink)
    local hub = GetEsoHubData(itemLink)

    local ttcSale, ttcSaleCount, ttcListing, ttcListingCount
    if ttc then
        ttcSale, ttcSaleCount = ttc.SaleAvg, ttc.SaleEntryCount
        ttcListing, ttcListingCount = ttc.Avg, ttc.EntryCount
    end
    local hubSale, hubSaleCount, hubListing, hubListingCount
    if hub then
        hubSale, hubSaleCount = hub.averageSales, hub.numberOfSales
        hubListing, hubListingCount = hub.averageListing, hub.numberOfListings
    end

    local price, count = WeightedMean({ { ttcSale, ttcSaleCount }, { hubSale, hubSaleCount } })
    local basis = "sales"
    if not price then
        price, count = WeightedMean({ { ttcListing, ttcListingCount }, { hubListing, hubListingCount } })
        basis = "listings"
    end
    if not price then return nil end

    return {
        price = price,
        count = count,
        basis = basis,
        ttcSale = ttcSale, ttcSaleCount = ttcSaleCount,
        ttcListing = ttcListing, ttcListingCount = ttcListingCount,
        hubSale = hubSale, hubSaleCount = hubSaleCount,
        hubListing = hubListing, hubListingCount = hubListingCount,
    }
end

-- Returns price per unit, number of samples behind it, and "sales" or "listings"; nil when neither
-- source knows the item. Results are cached for the session (the price files only change on reload).
function AT.GetReferencePrice(itemLink)
    if not itemLink or itemLink == "" then return nil end
    local entry = cache[itemLink]
    if entry == nil then
        entry = Compute(itemLink) or false
        if cacheSize >= MAX_CACHE_ENTRIES then
            cache = {}
            cacheSize = 0
        end
        cache[itemLink] = entry
        cacheSize = cacheSize + 1
    end
    if not entry then return nil end
    return entry.price, entry.count, entry.basis
end

-- Full breakdown, for /atprice.
function AT.GetPriceDetails(itemLink)
    if not AT.GetReferencePrice(itemLink) then return nil end
    return cache[itemLink]
end

-- Two decimals, like AwesomeGuildStore's unit price slider.
function AT.RoundPrice(price)
    return math.floor(price * 100 + 0.5) / 100
end

-- Whole gold with thousands separators (the game has no fractional gold); "<1" for a price below
-- half a gold, so cheap materials don't read as free; "-" for nil.
function AT.FormatGold(value)
    if not value then return "-" end
    local rounded = zo_round(value)
    if rounded < 1 and value > 0 then return "<1" end
    return ZO_CommaDelimitNumber(rounded)
end
