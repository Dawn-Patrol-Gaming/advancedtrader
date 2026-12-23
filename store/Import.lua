-- Takes over what AwesomeGuildStore has saved: searches, their history, and the last price and quantity
-- of every item you listed.
--
-- Its data can only be read while it's turned on, so this runs at every login with it. What was taken
-- over before isn't taken again, so a search you deleted here stays deleted. AwesomeGuildStore's own data
-- isn't changed.
--
-- A search is stored there as "4;id:value;id:value": 4 is the version, the ids are the filters'
-- (data/FilterIds.lua there), and whole numbers in the values are written in base 62.

local AT = AdvancedTrader
local Store = AT.Store

local STATE_VERSION = "4"
local MAX_PRICE = 2100000000 -- the upper end that means "no limit"
local MAX_LEVEL = 50

-- By their ids there; 100 is the one AdvancedTrader (and Master Merchant) adds.
local SORTS = { ["1"] = "time", ["3"] = "price", ["4"] = "unitPrice", ["100"] = "deal" }

-- Filters without a counterpart here, for the note on the search.
local FILTER_NAMES = {
    [22] = "weapon type", [23] = "weapon type", [24] = "weapon type", [25] = "armor slot", [28] = "jewelry type",
    [31] = "material type", [32] = "material type", [33] = "material type", [34] = "material type",
    [35] = "material type", [36] = "material type", [37] = "glyph type", [38] = "recipes you know",
    [39] = "motifs you know", [40] = "researched traits", [41] = "runes you know", [42] = "style", [43] = "set",
    [44] = "crafted", [45] = "recipe improvement", [46] = "recipe type", [47] = "drink type", [48] = "food type",
    [49] = "material type", [50] = "siege type", [51] = "trophy type", [52] = "material type",
    [53] = "material type", [54] = "material type", [55] = "skill requirement", [56] = "writ type",
    [57] = "writ vouchers", [58] = "furniture category", [59] = "trophy type", [60] = "trophy type",
    [61] = "collectibles you own", [65] = "companion weapon type", [66] = "companion armor type",
    [67] = "companion jewelry type", [68] = "companion armor weight",
}

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"

local function DecodeInteger(text)
    local negative = text:sub(1, 1) == "-"
    if negative then text = text:sub(2) end
    local number = 0
    for char in text:gmatch(".") do
        local digit = DIGITS:find(char, 1, true)
        if not digit then return nil end
        number = number * 62 + digit - 1
    end
    return negative and -number or number
end

local BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function DecodeText(text)
    local bytes, bits, count = {}, 0, 0
    for char in text:gmatch("[%w%+/]") do
        bits = bits * 64 + BASE64:find(char, 1, true) - 1
        count = count + 6
        if count >= 8 then
            count = count - 8
            local byte = math.floor(bits / 2 ^ count)
            bytes[#bytes + 1] = string.char(byte)
            bits = bits - byte * 2 ^ count
        end
    end
    return table.concat(bytes)
end

local function DecodeRange(value)
    local low, high = value:match("^(.-),(.-)$")
    if not low then return nil end
    return DecodeInteger(low), DecodeInteger(high)
end

-- A list of whole numbers; zero is written as nothing at all.
local function DecodeList(value)
    local list = {}
    for part in (value .. ","):gmatch("([^,]*),") do
        list[#list + 1] = DecodeInteger(part)
    end
    return list
end

-- AwesomeGuildStore's category -> the game's category key, and subcategory key where it's one of those.
local function MakeCategories()
    local function Key(prefix, value) return prefix .. tostring(value) end
    return {
        [1] = { "AllItems" },
        [2] = { "AllWeapons" },
        [3] = { Key("Weapons", EQUIPMENT_FILTER_TYPE_ONE_HANDED) },
        [4] = { Key("Weapons", EQUIPMENT_FILTER_TYPE_TWO_HANDED) },
        [5] = { Key("Weapons", EQUIPMENT_FILTER_TYPE_BOW) },
        [6] = { Key("Weapons", EQUIPMENT_FILTER_TYPE_DESTRO_STAFF) },
        [7] = { Key("Weapons", EQUIPMENT_FILTER_TYPE_RESTO_STAFF) },
        [8] = { "AllApparel" },
        [9] = { Key("Armor", ARMORTYPE_HEAVY) },
        [10] = { Key("Armor", ARMORTYPE_MEDIUM) },
        [11] = { Key("Armor", ARMORTYPE_LIGHT) },
        [12] = { "Shield" },
        [14] = { "Jewelry" },
        [15] = { "Jewelry", Key("EquipType", EQUIP_TYPE_RING) },
        [16] = { "Jewelry", Key("EquipType", EQUIP_TYPE_NECK) },
        [17] = { "AllConsumables" },
        [18] = { Key("Consumable", ITEMTYPE_FOOD) },
        [19] = { Key("Consumable", ITEMTYPE_DRINK) },
        [21] = { Key("Consumable", ITEMTYPE_POTION) },
        [22] = { Key("Consumable", ITEMTYPE_POISON) },
        [23] = { Key("Consumable", ITEMTYPE_MASTER_WRIT) },
        [24] = { Key("Consumable", ITEMTYPE_RACIAL_STYLE_MOTIF) },
        [25] = { Key("Consumable", ITEMTYPE_CONTAINER) },
        [26] = { Key("Consumable", ITEMTYPE_AVA_REPAIR) },
        [27] = { "Trophy" },
        [28] = { "AllMaterials" },
        [29] = { Key("TradeMaterial", CRAFTING_TYPE_BLACKSMITHING) },
        [30] = { Key("TradeMaterial", CRAFTING_TYPE_CLOTHIER) },
        [31] = { Key("TradeMaterial", CRAFTING_TYPE_WOODWORKING) },
        [32] = { Key("TradeMaterial", CRAFTING_TYPE_JEWELRYCRAFTING) },
        [33] = { Key("TradeMaterial", CRAFTING_TYPE_ALCHEMY) },
        [34] = { Key("TradeMaterial", CRAFTING_TYPE_ENCHANTING) },
        [35] = { Key("TradeMaterial", CRAFTING_TYPE_PROVISIONING) },
        [36] = { "StyleMaterial" },
        [37] = { "TraitMaterial" },
        [38] = { "FurnishingMaterial" },
        [39] = { "AllFurnishings" },
        [40] = { Key("Furnishing", SPECIALIZED_ITEMTYPE_FURNISHING_CRAFTING_STATION) },
        [41] = { Key("Furnishing", SPECIALIZED_ITEMTYPE_FURNISHING_LIGHT) },
        [42] = { Key("Furnishing", SPECIALIZED_ITEMTYPE_FURNISHING_ORNAMENTAL) },
        [43] = { Key("Furnishing", SPECIALIZED_ITEMTYPE_FURNISHING_SEATING) },
        [44] = { Key("Furnishing", SPECIALIZED_ITEMTYPE_FURNISHING_TARGET_DUMMY) },
        [46] = { "AllGlyphs" },
        [47] = { Key("Misc", ITEMTYPE_SOUL_GEM) },
        [48] = { Key("Misc", ITEMTYPE_SIEGE) },
        [49] = { Key("Misc", ITEMTYPE_LURE) },
        [50] = { Key("Misc", ITEMTYPE_TOOL) },
        [51] = { "Trophy" },
        [54] = { "AllCompanionEquipment" },
        [55] = { Key("Companion", ITEM_TYPE_DISPLAY_CATEGORY_WEAPONS) },
        [56] = { Key("Companion", ITEM_TYPE_DISPLAY_CATEGORY_ARMOR) },
        [57] = { Key("Companion", ITEM_TYPE_DISPLAY_CATEGORY_JEWELRY) },
    }
end

local categories = nil

-- low and high, without the ends that mean "no limit".
local function Limits(value, lowest, highest, divisor)
    local low, high = DecodeRange(value)
    if not low or not high then return nil, nil, true end
    low, high = low / (divisor or 1), high / (divisor or 1)
    return low > lowest and low or nil, high < highest and high or nil
end

-- Each returns true when the filter was carried over completely.
local readers = {
    [0] = function(entry, value)
        local id, direction = value:match("^(.-),(.*)$")
        entry.sort = SORTS[id or value] or "unitPrice"
        entry.descending = direction == "" or direction == "0" or nil
        -- "Deal percent" is counted the other way round there.
        if entry.sort == "deal" then entry.descending = not entry.descending or nil end
        return SORTS[id or value] ~= nil
    end,
    [1] = function(entry, value)
        local id = DecodeInteger(value)
        local found = id and categories[id]
        if not found or not Store.GetCategory(found[1]) then return false end
        entry.category, entry.subcategory = found[1], found[2]
        return true
    end,
    [2] = function(entry, value)
        local bad
        entry.priceMin, entry.priceMax, bad = Limits(value, 1, MAX_PRICE)
        return not bad
    end,
    [3] = function(entry, value)
        local low, high = DecodeRange(value)
        if not low or not high then return false end
        local top = MAX_LEVEL + GetChampionPointsPlayerProgressionCap()
        low, high = low > 1 and low or nil, high < top and high or nil
        if not low and not high then return true end
        -- From a level up to champion points isn't one range here.
        if low and high and low <= MAX_LEVEL and high > MAX_LEVEL then
            entry.levelMin = low
            return false
        end
        if (low or high) > MAX_LEVEL then
            entry.levelChampion = true
            low, high = low and low - MAX_LEVEL, high and high - MAX_LEVEL
        end
        entry.levelMin, entry.levelMax = low, high
        return true
    end,
    [4] = function(entry, value)
        local bad
        entry.qualityMin, entry.qualityMax, bad = Limits(value, 1, 5)
        return not bad
    end,
    [5] = function(entry, value)
        entry.text = DecodeText(value)
        return true
    end,
    [6] = function(entry, value)
        local bad
        entry.unitPriceMin, entry.unitPriceMax, bad = Limits(value, 0, MAX_PRICE, 100)
        return not bad
    end,
    [101] = function(entry, value)
        local low, high = DecodeRange(value)
        if not low or not high then return false end
        entry.dealMin, entry.dealMax = low > 1 and low - 1 or nil, high < 6 and high - 1 or nil
        return true
    end,
}

-- One value of several; here only one can be chosen.
local function ReadChoice(field)
    return function(entry, value)
        local list = DecodeList(value)
        if #list ~= 1 then return #list == 0 end
        entry[field] = list[1]
        return true
    end
end
for _, id in ipairs({ 20, 26, 29, 62, 63, 64 }) do readers[id] = ReadChoice("trait") end
for _, id in ipairs({ 21, 27, 30 }) do readers[id] = ReadChoice("enchantment") end

-- Known and unknown both ticked is the same as no filter. For traits, ticked is "can be researched".
local function ReadKnowledge(unknownValue, choice)
    return function(entry, value)
        local list = DecodeList(value)
        if #list ~= 1 then return true end
        if (list[1] ~= 0) ~= unknownValue then return false end
        entry.unknown = choice
        return true
    end
end
for _, id in ipairs({ 38, 39, 41, 61 }) do readers[id] = ReadKnowledge(false, "any") end
readers[40] = ReadKnowledge(true, "trait")

-- One of AwesomeGuildStore's stored states as a search; nil when it isn't one.
function Store.ReadForeignSearch(state)
    if type(state) == "table" then state = table.concat(state) end -- long ones are stored in pieces
    if type(state) ~= "string" then return nil end
    categories = categories or MakeCategories()
    local entry, unsupported = Store.NewSearch(), {}
    local version, filters = state:match("^(%w+);?(.*)$")
    if version ~= STATE_VERSION then
        entry.unsupported = { "everything, it's in a format of AwesomeGuildStore that isn't known here: " .. state }
        return entry
    end
    for part in filters:gmatch("[^;]+") do
        local id, value = part:match("^(.-):(.*)$")
        id = tonumber(id)
        if not id or not readers[id] or not readers[id](entry, value) then
            unsupported[#unsupported + 1] = string.format("%s (%s)", FILTER_NAMES[id] or "a filter", part)
        end
    end
    -- After all of them: which filters there are depends on the category, whatever the order.
    if #Store.GetSearchProblems(entry) > 0 then
        local before = Store.CopySearch(entry)
        Store.CleanSearch(entry)
        for _, field in ipairs({ "subcategory", "trait", "enchantment" }) do
            if before[field] ~= entry[field] then
                unsupported[#unsupported + 1] = string.format("%s %s", field, tostring(before[field]))
            end
        end
    end
    if #unsupported > 0 then entry.unsupported = unsupported end
    return entry
end

local function ImportSearch(stored, toHistory, done)
    if type(stored) ~= "table" or stored.state == nil then return false end
    local state = type(stored.state) == "table" and table.concat(stored.state) or tostring(stored.state)
    if done[state] then return false end
    done[state] = true
    local entry = Store.ReadForeignSearch(state)
    if not entry or Store.IsEmptySearch(entry) and not entry.unsupported then return false end
    entry.name = type(stored.label) == "string" and stored.label ~= "" and stored.label
        or (Store.DescribeSearch(entry))
    return Store.AddImportedSearch(entry, toHistory)
end

-- The prices there are off by rounding, e.g. 499.9999995.
local function ImportNumbers(theirs, ours)
    local added = 0
    for item, value in pairs(type(theirs) == "table" and theirs or {}) do
        if type(value) == "number" and ours[item] == nil then
            ours[item] = AT.RoundPrice(value)
            added = added + 1
        end
    end
    return added
end

local SETTINGS = {
    skipGuildKioskDialog = "storeSkipTraderDialog", purchaseNotification = "storeNotifyBuy", cancelNotification = "storeNotifyCancel",
    listedNotification = "storeNotifyList",
}

-- Runs at login while AwesomeGuildStore is on. Returns the numbers of searches and prices taken over.
function Store.ImportFromAwesomeGuildStore()
    local all = AwesomeGuildStore_Data
    local theirs = type(all) == "table" and all[GetWorldName() .. GetDisplayName()]
    if type(theirs) ~= "table" then return 0, 0 end
    local sv, world = AT.sv, GetWorldName()

    local searches = 0
    local manager = type(theirs.searchManager) == "table" and theirs.searchManager.searches
    for _, stored in ipairs(type(manager) == "table" and manager or {}) do
        if ImportSearch(stored, false, sv.storeImported) then searches = searches + 1 end
        for _, old in ipairs(type(stored.history) == "table" and stored.history or {}) do
            ImportSearch(old, true, sv.storeImported)
        end
    end

    sv.lastPrices[world] = sv.lastPrices[world] or {}
    sv.lastQuantities[world] = sv.lastQuantities[world] or {}
    local prices = ImportNumbers(theirs.lastSoldPricePerUnit, sv.lastPrices[world])
    ImportNumbers(theirs.lastSoldStackCount, sv.lastQuantities[world])

    if not sv.storeSettingsImported then
        for name, ours in pairs(SETTINGS) do
            if type(theirs[name]) == "boolean" then sv[ours] = theirs[name] end
        end
        -- 1 is its search page, 2 the sell page, 3 the listings.
        sv.storeBankerTab = ({ "browse", "sell", "listings" })[theirs.preferredBankerStoreTab] or sv.storeBankerTab
        sv.storeSettingsImported = true
    end
    return searches, prices
end
