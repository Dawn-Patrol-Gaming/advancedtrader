-- The price AdvancedTrader uses for an item, from Tamriel Trade Centre, ESO-Hub and the sales in your
-- own guilds. Any one of them is enough. The AdvancedTrader client reads all three outside the game and
-- writes the AdvancedTraderData addon; TTC's and ESO-Hub's own addons are only asked for what's missing
-- there, and don't have to be turned on.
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

-- What the client has put together (AdvancedTraderData): one short text per item with the best number
-- each source has. nil when there's no such file, or one for the other megaserver.
function AT.GetClientData()
    local data = AdvancedTraderData
    if not data or data.format ~= 2 or GetWorldName():sub(1, 2) ~= data.region then return nil end
    return data
end

local WRIT_CODE_POTION, WRIT_CODE_POISON = "199", "239" -- first writ number of alchemy writs

-- The client's key for an item: "id:subtype:level", and for potions, poisons and sealed master writs
-- also the six writ numbers and the last number of the link. MakeItemKey in the client builds the same.
-- The second key, for writs only, leaves out what TTC doesn't look at: WritQuestion in the client, then
-- the trait and the number of vouchers.
local function GetKeys(itemLink)
    local fields = {}
    for value in itemLink:match("item:([%d:]+)"):gmatch("%d+") do
        fields[#fields + 1] = value
    end
    local key = string.format("%s:%s:%s", fields[1], fields[2] or "0", fields[3] or "0")
    if #fields < 21 then return key end
    local writ, last = table.concat(fields, ":", 7, 12), fields[21]
    if writ == "0:0:0:0:0:0" and last == "0" then return key end
    local fullKey = key .. ":" .. writ .. ":" .. last
    if fields[7] == "0" then return fullKey end

    local question = key .. ":" .. table.concat(fields, ":", 7, 9)
    local trait = fields[11]
    if fields[7] == WRIT_CODE_POTION or fields[7] == WRIT_CODE_POISON then
        question, trait = question .. ":" .. fields[10], "0"
    end
    return fullKey, string.format("%s:%s:%d", question, trait, math.ceil(tonumber(last) / 10000 - 0.5))
end

-- Links from the craft bag lack subtype and level. For an item that only exists in one quality at level 1
-- the item id is enough.
local function FindCraftBagItem(data, itemId)
    local found
    for subtype in data.subtypes:gmatch("%d+") do
        local text = data.items[itemId .. ":" .. subtype .. ":1"]
        if text and found then return nil end
        found = text or found
    end
    return found
end

local SOURCE_NAMES = { T = "TTC", H = "ESO-Hub" }

-- "Tr640-800s1483Ha700s57Ga690s43": source, kind (r suggested range, a sales average, l asking price),
-- price, and the number of sales (s) or listings (l). Returns the sources by letter.
local function ParseSources(text, sources)
    for letter, kind, low, high, countKind, count in text:gmatch("(%u)(%l)([%d.]+)%-?([%d.]*)(%l)(%d+)") do
        low, count = tonumber(low), tonumber(count)
        if letter == "G" then
            sources.G = { price = low, count = count }
        else
            sources[letter] = {
                name = SOURCE_NAMES[letter],
                low = kind == "r" and low or nil, high = kind == "r" and (tonumber(high) or low) or nil,
                sale = kind == "a" and low or nil, saleCount = countKind == "s" and count or 0,
                asking = kind == "l" and low or nil, askingCount = countKind == "l" and count or 0,
            }
        end
    end
end

local function GetClientSources(itemLink)
    local sources = {}
    local data = AT.GetClientData()
    if not data or not itemLink:find("item:%d") then return sources end
    local key, writKey = GetKeys(itemLink)
    local text = data.items[key]
    if not text then
        local itemId = key:match("^(%d+):0:0$")
        text = itemId and FindCraftBagItem(data, itemId)
    end
    if text then ParseSources(text, sources) end
    text = writKey and data.writs[writKey]
    if text then ParseSources(text, sources) end
    return sources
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
    local known = GetClientSources(itemLink)
    local sources, guild = {}, known.G
    sources[#sources + 1] = known.T or GetTTCData(itemLink)
    sources[#sources + 1] = known.H or GetEsoHubData(itemLink)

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
