-- The prices of an item: average, lowest and highest. The AdvancedTrader client works them out outside the
-- game, from Tamriel Trade Centre, ESO-Hub and the sales in your own guilds, and writes them to the
-- AdvancedTraderData addon; here they are only looked up. TTC's and ESO-Hub's own addons are asked, and
-- their numbers put together, only for an item that isn't in there. They don't have to be turned on.
--
-- The order, in the client (EncodeResult) as well as here:
--   1. suggested: the suggested price ranges
--   2. average:   the averages of actual sales
--   3. guild:     what your guilds sold it for (client only)
--   4. asking:    the average asking prices; last, because they're usually far above real sales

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
        sale = Positive(info.SaleAvg), saleCount = info.SaleEntryCount or 0, -- no lowest and highest
        asking = Positive(info.Avg), askingCount = info.EntryCount or 0,
        askingLow = Positive(info.Min), askingHigh = Positive(info.Max),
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
        saleLow = Positive(data.salesPriceMin), saleHigh = Positive(data.salesPriceMax),
        asking = Positive(data.averageListing), askingCount = data.numberOfListings or 0,
        askingLow = Positive(data.listingPriceMin), askingHigh = Positive(data.listingPriceMax),
    }
end

-- What the client has put together (AdvancedTraderData): one short text per item with the best number
-- each source has. nil when there's no such file, or one for the other megaserver.
function AT.GetClientData()
    local data = AdvancedTraderData
    if not data or data.format ~= 3 or GetWorldName():sub(1, 2) ~= data.region then return nil end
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

-- The client's text for an item, or nil.
local function FindClientText(itemLink)
    local data = AT.GetClientData()
    if not data or not itemLink:find("item:%d") then return nil end
    local key, writKey = GetKeys(itemLink)
    local text = data.items[key] or writKey and data.writs[writKey]
    if text then return text end
    local itemId = key:match("^(%d+):0:0$")
    return itemId and FindCraftBagItem(data, itemId)
end

local BASIS = { r = "suggested", a = "average", g = "guild", l = "asking" }

-- "Pr722.5-640-800s1603Tr640-800s1483...": the finished prices come first, with what they're based on,
-- average, lowest, highest and the number of sales (s) or listings (l). One number stands for all three
-- when they're the same. The rest is for GetSources and GetSpreads.
local function ReadFinishedPrice(text)
    local basis, price, lowest, highest, countKind, count, rest =
        text:match("^P(%l)([%d.]+)%-?([%d.]*)%-?([%d.]*)(%l)(%d+)(.*)$")
    if not basis then return nil end
    price = tonumber(price)
    return {
        price = price, lowest = tonumber(lowest) or price, highest = tonumber(highest) or price,
        basis = BASIS[basis],
        -- How much data is behind it; the deal rating is stricter when there's little.
        count = tonumber(count), countIsSales = countKind == "s",
        sourceText = rest,
    }
end

local SOURCE_NAMES = { T = "TTC", H = "ESO-Hub" }

-- What each source says, needed for tooltips and /atprice only and therefore read when asked for:
-- "Tr640-800s1483Ha700s57Ga690s43" is source, kind (r suggested range, a sales average, l asking price),
-- price and count. Returns the list of sites and the guild price.
local function GetSources(entry)
    if entry.sources then return entry.sources, entry.guild end
    entry.sources = {}
    for letter, kind, low, high, countKind, count in
        entry.sourceText:gmatch("(%u)(%l)([%d.]+)%-?([%d.]*)(%l)(%d+)") do
        low, count = tonumber(low), tonumber(count)
        if letter == "G" then
            entry.guild = { price = low, count = count }
        else
            entry.sources[#entry.sources + 1] = {
                name = SOURCE_NAMES[letter],
                low = kind == "r" and low or nil, high = kind == "r" and (tonumber(high) or low) or nil,
                sale = kind == "a" and low or nil, saleCount = countKind == "s" and count or 0,
                asking = kind == "l" and low or nil, askingCount = countKind == "l" and count or 0,
            }
        end
    end
    return entry.sources, entry.guild
end

-- For items the client has no price for ----------------------------------------------------------

-- Average, lowest and highest over all sources; what is "sale" or "asking". Every source counts the same for
-- the average, as in the price itself. BlendSpreads in the client does the same.
local function Blend(sources, what, guild)
    local sum, found, count, lowest, highest = 0, 0, 0, nil, nil
    local function Add(average, low, high, number)
        if not average then return end
        sum, found, count = sum + average, found + 1, count + number
        lowest = math.min(lowest or average, low or average, average)
        highest = math.max(highest or average, high or average, average)
    end
    for _, source in ipairs(sources) do
        Add(source[what], source[what .. "Low"], source[what .. "High"], source[what .. "Count"])
    end
    if guild then Add(guild.price, nil, nil, guild.count) end
    return found > 0 and { average = sum / found, lowest = lowest, highest = highest, count = count } or nil
end

local function GetSiteData(itemLink)
    local sources = {}
    sources[#sources + 1] = GetTTCData(itemLink)
    sources[#sources + 1] = GetEsoHubData(itemLink)
    return sources
end

-- The numbers of a source that count for the low and the high end.
local STEPS = {
    { basis = "suggested", low = "low", high = "high" },
    { basis = "average", low = "sale", high = "sale" },
    { basis = "asking", low = "asking", high = "asking" },
}

local function Compute(itemLink)
    local sources = GetSiteData(itemLink)
    local sales, listings = 0, 0
    for i = 1, #sources do
        sales = sales + sources[i].saleCount
        listings = listings + sources[i].askingCount
    end
    for _, step in ipairs(STEPS) do
        local sum, count, lowest, highest = 0, 0, nil, nil
        for i = 1, #sources do
            local low, high = sources[i][step.low], sources[i][step.high]
            if low then
                sum, count = sum + (low + high) / 2, count + 1
                lowest, highest = math.min(lowest or low, low), math.max(highest or high, high)
            end
        end
        if count > 0 then
            return {
                price = sum / count, lowest = lowest, highest = highest,
                basis = step.basis,
                count = sales > 0 and sales or listings, countIsSales = sales > 0,
                sources = sources,
            }
        end
    end
    return nil
end

local function FindPrice(itemLink)
    local text = FindClientText(itemLink)
    return text and ReadFinishedPrice(text) or Compute(itemLink)
end

local function GetEntry(itemLink)
    if not itemLink or itemLink == "" then return nil end
    local entry = cache[itemLink]
    if entry == nil then
        entry = FindPrice(itemLink) or false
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

-- The price at one end of what it is based on, for example the low end of the suggested ranges or the
-- lower of two sale averages. priceType: "lowest", "highest", or "average" for the reference price.
function AT.GetPriceOfType(itemLink, priceType)
    local entry = GetEntry(itemLink)
    if not entry then return nil end
    if priceType == "lowest" then return entry.lowest end
    if priceType == "highest" then return entry.highest end
    return entry.price
end

-- "|s171-39-900c123": average, lowest, highest and count of the sales, or with an l of the asking prices.
-- One number stands for all three when they're the same.
local function ReadSpread(text, letter)
    local average, lowest, highest, count =
        text:match("|" .. letter .. "([%d.]+)%-?([%d.]*)%-?([%d.]*)c(%d+)")
    average = tonumber(average)
    return average and { average = average, lowest = tonumber(lowest) or average,
        highest = tonumber(highest) or average, count = tonumber(count) } or nil
end

-- What the item sold for and what is asked for it, over all sources, for tooltips only: two tables with
-- average, lowest, highest and count; nil for what isn't known.
function AT.GetSpreads(itemLink)
    local entry = GetEntry(itemLink)
    if not entry then return nil end
    if not entry.hasSpreads then
        entry.hasSpreads = true
        if entry.sourceText and entry.sourceText:find("|", 1, true) then
            entry.sold, entry.asked = ReadSpread(entry.sourceText, "s"), ReadSpread(entry.sourceText, "l")
        else
            -- Not in the client's file, or the file is from a client that didn't write them yet.
            local sources = entry.sourceText and GetSiteData(itemLink) or entry.sources
            local _, guild = GetSources(entry)
            entry.sold, entry.asked = Blend(sources, "sale", guild), Blend(sources, "asking")
        end
    end
    return entry.sold, entry.asked
end

-- Full breakdown, for /atprice.
function AT.GetPriceDetails(itemLink)
    local entry = GetEntry(itemLink)
    if entry then GetSources(entry) end
    return entry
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

-- What each source says, best number only, as a list of { name, text }: "TTC", "640 to 800".
function AT.GetSourceTexts(itemLink)
    local entry = GetEntry(itemLink)
    local texts = {}
    if not entry then return texts end
    local sources, guild = GetSources(entry)
    for _, source in ipairs(sources) do
        local text
        if source.low then
            text = AT.FormatRange(source.low, source.high)
        elseif source.sale then
            text = AT.FormatGold(source.sale) .. " (sales average)"
        elseif source.asking then
            text = AT.FormatGold(source.asking) .. " (asking price)"
        end
        if text then texts[#texts + 1] = { name = source.name, text = text } end
    end
    if guild then
        texts[#texts + 1] = { name = "Your guilds",
            text = string.format("%s (%d sold)", AT.FormatGold(guild.price), guild.count) }
    end
    return texts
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

-- "640 to 800", or one number when both ends look the same.
function AT.FormatRange(low, high)
    low, high = AT.FormatGold(low), AT.FormatGold(high)
    return low == high and low or low .. " to " .. high
end
