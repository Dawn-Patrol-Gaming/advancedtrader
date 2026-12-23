-- The price AdvancedTrader uses for an item, from Tamriel Trade Centre, ESO-Hub and the sales in your
-- own guilds. Any one of them is enough; their desktop programs keep the data up to date (for the
-- guild sales that's AdvancedTrader's own client, which writes the AdvancedTraderData addon).
--
-- In this order, and always the plain middle when both sites have the number:
--   1. suggested: the middle of the suggested price range
--   2. average:   the average of actual sales
--   3. guild:     what your guilds sold it for
--   4. asking:    the average asking price; last, because it's usually far above real sales
-- Not weighted by number of sales: ESO-Hub's counts would drown out TTC. Against real guild sales
-- (2026-12-23) the middle of the ranges was typically 5% off, the weighted sale average 11%.

local AT = AdvancedTrader

local MAX_CACHE_ENTRIES = 5000
local TTC_RANGE = 1.25 -- TTC stores the low end and shows "low to low x 1.25"

local cache = {}
local cacheSize = 0

local function Positive(value)
    return value and value > 0 and value or nil
end

-- Low and high of a range; one end stands for both when the other is missing.
local function Range(low, high)
    low, high = Positive(low), Positive(high)
    return low or high, high or low
end

-- TTC: TamrielTradeCentrePrice:GetPriceInfo returns a table built by TamrielTradeCentre_PriceInfo:New
-- (Avg, EntryCount, SaleAvg, SaleEntryCount, SuggestedPrice, ...) or nil.
local function GetTTCData(itemLink)
    if not TamrielTradeCentrePrice or not TamrielTradeCentrePrice.GetPriceInfo then return nil end
    local ok, info = pcall(TamrielTradeCentrePrice.GetPriceInfo, TamrielTradeCentrePrice, itemLink)
    if not ok or type(info) ~= "table" then return nil end
    local low = Positive(info.SuggestedPrice)
    return {
        name = "TTC",
        low = low, high = low and low * TTC_RANGE,
        sale = Positive(info.SaleAvg), saleCount = info.SaleEntryCount or 0,
        asking = Positive(info.Avg), askingCount = info.EntryCount or 0,
    }
end

-- ESO-Hub: LibEsoHubPrices.GetItemPriceData returns averages, counts and suggested ranges, separately
-- for sales and for listings, or nil. The range from sales comes first; the one from listings is still
-- closer to real sales than the sale average is for the items that only have that one.
local function GetEsoHubData(itemLink)
    if not LibEsoHubPrices or not LibEsoHubPrices.GetItemPriceData then return nil end
    local ok, data = pcall(LibEsoHubPrices.GetItemPriceData, itemLink)
    if not ok or type(data) ~= "table" then return nil end
    local low, high = Range(data.suggestedSalesPriceMin, data.suggestedSalesPriceMax)
    if not low then
        low, high = Range(data.suggestedListingPriceMin, data.suggestedListingPriceMax)
    end
    return {
        name = "ESO-Hub",
        low = low, high = high,
        sale = Positive(data.averageSales), saleCount = data.numberOfSales or 0,
        asking = Positive(data.averageListing), askingCount = data.numberOfListings or 0,
    }
end

-- The client's key for an item: "id:subtype:level", and for potions, poisons and sealed master writs
-- also the six writ numbers and the last number of the link. Trader.HistoryFile.pas builds the same.
local function GetGuildKey(itemLink)
    local fields = {}
    for value in itemLink:match("item:([%d:]+)"):gmatch("%d+") do
        fields[#fields + 1] = value
    end
    local key = string.format("%s:%s:%s", fields[1], fields[2] or "0", fields[3] or "0")
    local writ, last = table.concat(fields, ":", 7, math.min(12, #fields)), fields[21] or "0"
    if #fields < 12 or (writ == "0:0:0:0:0:0" and last == "0") then return key, fields[1] end
    return key .. ":" .. writ .. ":" .. last, fields[1]
end

-- Links from the craft bag lack subtype and level. For an item that only exists at level 1 in one
-- quality the item id is enough; anything with levels is left alone, its price depends on them.
local keyById
local function FindKeyById(itemId)
    if not keyById then
        keyById = {}
        for key in pairs(AdvancedTraderData.guild) do
            local id, level = key:match("^(%d+):%d+:(%d+)$")
            if id then keyById[id] = keyById[id] == nil and level == "1" and key or false end
        end
    end
    return keyById[itemId]
end

local function GetGuildData(itemLink)
    local prices = AdvancedTraderData and AdvancedTraderData.guild
    if not prices or not itemLink:find("item:%d") then return nil end
    local key, itemId = GetGuildKey(itemLink)
    local text = prices[key]
    if not text then
        local otherKey = FindKeyById(itemId)
        text = otherKey and prices[otherKey]
    end
    if not text then return nil end
    local price, count = text:match("^([%d.]+);(%d+)$")
    price, count = tonumber(price), tonumber(count)
    return price and { price = price, count = count }
end

local function GetSuggested(source) return source.low and (source.low + source.high) / 2 end
local function GetSale(source) return source.sale end
local function GetAsking(source) return source.asking end

local STEPS = {
    { basis = "suggested", getter = GetSuggested },
    { basis = "average", getter = GetSale },
    { basis = "guild" },
    { basis = "asking", getter = GetAsking },
}

-- The middle of what the sources say, or nil when none of them has this number.
local function Middle(sources, getter)
    local sum, count = 0, 0
    for i = 1, #sources do
        local value = getter(sources[i])
        if value then
            sum = sum + value
            count = count + 1
        end
    end
    if count == 0 then return nil end
    return sum / count
end

local function Compute(itemLink)
    local sources = {}
    sources[#sources + 1] = GetTTCData(itemLink)
    sources[#sources + 1] = GetEsoHubData(itemLink)

    local guild = GetGuildData(itemLink)
    local sales, listings = 0, 0
    for i = 1, #sources do
        sales = sales + sources[i].saleCount
        listings = listings + sources[i].askingCount
    end
    for i = 1, #STEPS do
        local basis = STEPS[i].basis
        local price
        if basis == "guild" then
            price = guild and guild.price
            sales = guild and guild.count or sales
        else
            price = Middle(sources, STEPS[i].getter)
        end
        if price then
            return {
                price = price,
                basis = basis,
                -- How much data is behind it; the deal rating is stricter when there's little.
                count = sales > 0 and sales or listings,
                countIsSales = sales > 0,
                sources = sources,
                guild = guild,
            }
        end
    end
    return nil
end

local function GetEntry(itemLink)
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
    return entry or nil
end

-- Returns price per unit, number of sales (or listings) known, and "suggested", "average", "guild"
-- or "asking"; nil when no source knows the item. Cached for the session: the price files only change on reload.
function AT.GetReferencePrice(itemLink)
    local entry = GetEntry(itemLink)
    if not entry then return nil end
    return entry.price, entry.count, entry.basis
end

-- Full breakdown, for /atprice.
function AT.GetPriceDetails(itemLink)
    return GetEntry(itemLink)
end

local BASIS_TEXT = {
    suggested = "suggested price",
    average = "average price",
    guild = "your guilds",
    asking = "average asking price",
}

-- What a price is based on, e.g. "suggested price, 14,883 sales".
function AT.DescribePrice(itemLink)
    local entry = GetEntry(itemLink)
    if not entry then return nil end
    return string.format("%s, %s %s", BASIS_TEXT[entry.basis], ZO_CommaDelimitNumber(entry.count),
        entry.countIsSales and "sales" or "listings")
end

-- What each source says, in one short line, e.g. "TTC 640 to 800, ESO-Hub 700 to 750, your guilds 690
-- (43 sold)". A source without a suggested range shows its sales average, or else its asking price.
function AT.DescribeSources(itemLink)
    local entry = GetEntry(itemLink)
    if not entry then return nil end
    local parts = {}
    for _, source in ipairs(entry.sources) do
        local text
        if source.low then
            local low, high = AT.FormatGold(source.low), AT.FormatGold(source.high)
            text = low == high and low or low .. " to " .. high
        elseif source.sale then
            text = "average " .. AT.FormatGold(source.sale)
        elseif source.asking then
            text = "asking " .. AT.FormatGold(source.asking)
        end
        if text then parts[#parts + 1] = source.name .. " " .. text end
    end
    if entry.guild then
        parts[#parts + 1] = string.format("your guilds %s (%d sold)", AT.FormatGold(entry.guild.price), entry.guild.count)
    end
    return table.concat(parts, ", ")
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
