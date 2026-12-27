-- What a search is, how it's sent to the server and which results pass it.
--
-- A search is a plain table with readable fields; a field that isn't there isn't filtered on:
--   text                      item name
--   category, subcategory     the game's own keys, e.g. "Consumable8", "AllSubcategories"
--   trait, enchantment        the game's numbers for them
--   levelMin, levelMax        with levelChampion = true they're champion points
--   qualityMin, qualityMax    1 (white) to 5 (gold)
--   priceMin, priceMax, unitPriceMin, unitPriceMax
--   dealMin, dealMax          AT.DEAL_OVERPRICED to AT.DEAL_BUYIT
--   unknown                   "any", "trait" or "collection": only what you don't have yet
--   sort, descending          "time", "price", "unitPrice", "stackCount" or "deal"
--
-- The categories and what can be filtered in each come from the game's own definitions
-- (tradinghousecategories_shared.lua), so categories added by an update appear by themselves.

local AT = AdvancedTrader

AT.Store = AT.Store or {}
local Store = AT.Store

-- Every field of a search, in the order they're written out as text.
Store.SEARCH_FIELDS = {
    "text", "category", "subcategory", "trait", "enchantment", "levelMin", "levelMax", "levelChampion",
    "qualityMin", "qualityMax", "priceMin", "priceMax", "unitPriceMin", "unitPriceMax", "dealMin", "dealMax",
    "unknown", "sort", "descending",
}
-- The ones the server filters by. The others are checked here, on the results it sent.
local SERVER_FIELDS = {
    "text", "category", "subcategory", "trait", "enchantment", "levelMin", "levelMax", "levelChampion",
    "qualityMin", "qualityMax", "priceMin", "priceMax",
}
local LOCAL_FIELDS = { "unitPriceMin", "unitPriceMax", "dealMin", "dealMax", "unknown" }

local ALL_ITEMS, ALL_SUBCATEGORIES = "AllItems", "AllSubcategories"

local UNKNOWN_CHOICES = {
    { name = "Everything" },
    { name = "Only what I don't have yet", value = "any" },
    { name = "Only unresearched traits", value = "trait" },
    { name = "Only uncollected set pieces", value = "collection" },
}
-- Besides gear, the game's categories with things to learn or collect: motifs and their chapters, recipes and
-- furnishing plans, containers (style pages, runeboxes), scripts for scribing, and runes.
local LEARNABLE = {
    AllConsumables = true, Miscellaneous = true, AllMaterials = true,
    ["Consumable" .. ITEMTYPE_RACIAL_STYLE_MOTIF] = true, ["Consumable" .. ITEMTYPE_CONTAINER] = true,
    ["TradeMaterial" .. CRAFTING_TYPE_ENCHANTING] = true,
}

Store.DEAL_NAMES = {
    [0] = "Overpriced", [1] = "Okay", [2] = "Reasonable", [3] = "Good", [4] = "Great", [5] = "Buy it!",
}

function Store.NewSearch()
    return { category = ALL_ITEMS, sort = "unitPrice", descending = false }
end

function Store.CopySearch(search)
    local copy = {}
    for _, field in ipairs(Store.SEARCH_FIELDS) do
        copy[field] = search[field]
    end
    copy.category = copy.category or ALL_ITEMS
    copy.sort = copy.sort or "unitPrice"
    return copy
end

-- Fields that say nothing, like an empty name, count as not there.
local function MakeKey(search, fields)
    local parts = {}
    for i, field in ipairs(fields) do
        local value = search[field]
        if value == "" or value == false or value == ALL_SUBCATEGORIES then value = nil end
        parts[i] = tostring(value)
    end
    return table.concat(parts, "\31")
end

-- The same key means the server sends the same items.
function Store.GetServerKey(search)
    return MakeKey(search, SERVER_FIELDS)
end

function Store.GetSearchKey(search)
    return MakeKey(search, Store.SEARCH_FIELDS)
end

function Store.HasLocalFilter(search)
    for _, field in ipairs(LOCAL_FIELDS) do
        if search[field] ~= nil then return true end
    end
    return false
end

-- True when nothing is filtered at all; the order doesn't count.
function Store.IsEmptySearch(search)
    for _, field in ipairs(SERVER_FIELDS) do
        local value = search[field]
        if value ~= nil and value ~= "" and value ~= false and value ~= ALL_ITEMS and value ~= ALL_SUBCATEGORIES then
            return false
        end
    end
    return not Store.HasLocalFilter(search)
end

-- Categories ---------------------------------------------------------------------------------------

function Store.GetCategory(key)
    return ZO_TRADING_HOUSE_CATEGORY_KEY_TO_PARAMS[key or ALL_ITEMS]
end

-- The groups the categories are shown in: { header, name, icons, categories = { params, ... } }. Tabards are
-- left out: they aren't listed by players but sold by the guild itself.
function Store.GetCategoryGroups()
    if Store.categoryGroups then return Store.categoryGroups end
    local groups, byHeader = {}, {}
    for _, params in ipairs(ZO_TRADING_HOUSE_CATEGORY_PARAMS_LIST) do
        if params:GetKey() ~= "Tabards" then
            local header = params:GetHeader()
            local group = byHeader[header]
            if not group then
                group = { header = header, name = GetString("SI_TRADINGHOUSECATEGORYHEADER", header),
                    icons = ZO_ItemFilterUtils.GetTradingHouseCategoryHeaderIcons(header), categories = {} }
                byHeader[header] = group
                groups[#groups + 1] = group
            end
            group.categories[#group.categories + 1] = params
        end
    end
    Store.categoryGroups = groups
    return groups
end

-- The game's key of what a category can be filtered by, e.g. "WeaponTraits" for "Traits".
function Store.GetFeatureKey(categoryKey, kind)
    local params = Store.GetCategory(categoryKey)
    if not params then return nil end
    if kind == "LevelRange" and params:GetKey() == ALL_ITEMS then return "LevelRange" end
    for _, key in params:FeatureKeyIterator() do
        if key:sub(-#kind) == kind then return key end
    end
    return nil
end

-- Some traits are several numbers (companion gear has one per kind of item); the first stands for all.
local function FirstOf(value)
    if type(value) == "table" then return value[1] end
    return value
end

-- { { name, value }, ... } of a trait or enchantment dropdown; the first has no value and means all.
function Store.GetFeatureChoices(featureKey)
    local params = featureKey and ZO_TRADING_HOUSE_DROPDOWN_FEATURE_PARAMS[featureKey]
    local choices = {}
    if params then
        for i = 1, params:GetNumChoices() do
            choices[i] = { name = params:GetChoiceDisplayName(i), value = FirstOf(params:GetChoiceValue(i)) }
        end
    end
    return choices
end

local function FindChoice(featureKey, value)
    local params = featureKey and ZO_TRADING_HOUSE_DROPDOWN_FEATURE_PARAMS[featureKey]
    if not params or value == nil then return nil end
    for i = 1, params:GetNumChoices() do
        if FirstOf(params:GetChoiceValue(i)) == value then return i, params end
    end
    return nil
end

-- What "Show" can be set to in a category; the first means all. Only that one where there's nothing to learn or
-- collect, like furniture and companion equipment.
function Store.GetUnknownChoices(categoryKey)
    local traits = Store.GetFeatureKey(categoryKey, "Traits")
    if categoryKey == ALL_ITEMS or traits and not traits:find("^Companion") then return UNKNOWN_CHOICES end
    if LEARNABLE[categoryKey] or tostring(categoryKey):find("^ConsumableRecipe") then
        return { UNKNOWN_CHOICES[1], UNKNOWN_CHOICES[2] }
    end
    return { UNKNOWN_CHOICES[1] }
end

local function CanShowUnknown(categoryKey, which)
    for _, choice in ipairs(Store.GetUnknownChoices(categoryKey)) do
        if choice.value == which then return true end
    end
    return false
end

-- Drops what the chosen category can't be filtered by, e.g. the trait after switching to potions.
function Store.CleanSearch(search)
    local params = Store.GetCategory(search.category)
    if not params then return end
    if search.subcategory and not params:GetSubcategoryIndexForKey(search.subcategory) then search.subcategory = nil end
    if not FindChoice(Store.GetFeatureKey(search.category, "Traits"), search.trait) then search.trait = nil end
    if not FindChoice(Store.GetFeatureKey(search.category, "Enchantments"), search.enchantment) then
        search.enchantment = nil
    end
    if not Store.GetFeatureKey(search.category, "LevelRange") then
        search.levelMin, search.levelMax, search.levelChampion = nil, nil, nil
    end
    if not CanShowUnknown(search.category, search.unknown) then search.unknown = nil end
end

-- What's wrong with a stored search, as a list of texts; empty when it can be used as it is.
function Store.GetSearchProblems(search)
    local problems = {}
    local params = Store.GetCategory(search.category)
    if not params then
        problems[1] = "the game has no category " .. tostring(search.category)
        return problems
    end
    if search.subcategory and not params:GetSubcategoryIndexForKey(search.subcategory) then
        problems[#problems + 1] = "the game has no type " .. tostring(search.subcategory) .. " in this category"
    end
    if search.trait ~= nil and not FindChoice(Store.GetFeatureKey(search.category, "Traits"), search.trait) then
        problems[#problems + 1] = "trait " .. tostring(search.trait) .. " can't be searched for in this category"
    end
    if search.enchantment ~= nil
        and not FindChoice(Store.GetFeatureKey(search.category, "Enchantments"), search.enchantment) then
        problems[#problems + 1] = "enchantment " .. tostring(search.enchantment)
            .. " can't be searched for in this category"
    end
    if not CanShowUnknown(search.category, search.unknown) then
        problems[#problems + 1] = "there's nothing like that to learn or collect in this category"
    end
    return problems
end

-- To the server ------------------------------------------------------------------------------------

-- Stands in for the game's search object: its category definitions set their filters through this.
local serverFilters = {}

function serverFilters:SetFilter(filterType, value)
    if type(value) == "table" then
        SetTradingHouseFilter(filterType, unpack(value))
    else
        SetTradingHouseFilter(filterType, value)
    end
end

function serverFilters:SetFilterRange(filterType, minValue, maxValue)
    SetTradingHouseFilterRange(filterType, minValue, maxValue)
end

function serverFilters:SetShouldShowGuildSpecificItems() end

local function ApplyChoice(featureKey, value)
    local index, params = FindChoice(featureKey, value)
    if index then params:GetApplyToSearchCallback()(serverFilters, params:GetChoiceValue(index)) end
end

-- nameHashes: the item names that match the text, from the game's name search.
function Store.ApplyToServer(search, nameHashes)
    ClearAllTradingHouseSearchTerms()
    local params = Store.GetCategory(search.category)
    if not params then return end
    local index = params:GetSubcategoryIndexForKey(search.subcategory or ALL_SUBCATEGORIES)
    params:GetApplyToSearchCallback()(serverFilters, index and params:GetSubcategoryValue(index))

    ApplyChoice(Store.GetFeatureKey(search.category, "Traits"), search.trait)
    ApplyChoice(Store.GetFeatureKey(search.category, "Enchantments"), search.enchantment)
    local levelKey = Store.GetFeatureKey(search.category, "LevelRange")
    if levelKey and (search.levelMin or search.levelMax) then
        ZO_TRADING_HOUSE_LEVELRANGE_FEATURE_CALLBACKS[levelKey](serverFilters, search.levelMin, search.levelMax,
            search.levelChampion == true)
    end
    if search.qualityMin or search.qualityMax then
        SetTradingHouseFilterRange(TRADING_HOUSE_FILTER_TYPE_QUALITY, search.qualityMin or ITEM_DISPLAY_QUALITY_NORMAL,
            search.qualityMax or ITEM_DISPLAY_QUALITY_LEGENDARY)
    end
    if search.priceMin or search.priceMax then
        SetTradingHouseFilterRange(TRADING_HOUSE_FILTER_TYPE_PRICE, search.priceMin, search.priceMax)
    end
    if nameHashes and #nameHashes > 0 then
        SetTradingHouseFilter(TRADING_HOUSE_FILTER_TYPE_NAME_HASH, unpack(nameHashes))
    end
end

-- The order asked of the server. It can't sort by deal or quantity: the newest listings come first then, being the
-- ones nobody has picked over yet.
function Store.GetServerSort(search)
    if search.sort == "time" then return TRADING_HOUSE_SORT_EXPIRY_TIME, not search.descending end
    if search.sort == "price" then return TRADING_HOUSE_SORT_SALE_PRICE, not search.descending end
    if search.sort == "deal" or search.sort == "stackCount" then return TRADING_HOUSE_SORT_EXPIRY_TIME, false end
    return TRADING_HOUSE_SORT_SALE_PRICE_PER_UNIT, not search.descending
end

-- Items --------------------------------------------------------------------------------------------

-- The vouchers a sealed master writ pays; the last number of its link is that times 10000.
function Store.GetVoucherCount(itemLink)
    if GetItemLinkItemType(itemLink) ~= ITEMTYPE_MASTER_WRIT then return nil end
    local last = itemLink:match("|H%d:item:[^|]*:(%d+)|h")
    local vouchers = last and zo_round(tonumber(last) / 10000) or 0
    return vouchers > 0 and vouchers or nil
end

-- What a price is divided by for the price each: the stack, or the vouchers of a master writ.
function Store.GetUnitCount(itemLink, stackCount)
    return Store.GetVoucherCount(itemLink) or math.max(stackCount or 1, 1)
end

local function IsTraitUnknown(itemLink)
    return CanItemLinkBeTraitResearched(itemLink) == true
end

local function IsPieceUncollected(itemLink)
    return IsItemLinkSetCollectionPiece(itemLink) and not IsItemSetCollectionPieceUnlocked(GetItemLinkItemId(itemLink))
end

-- which: "any", "trait" or "collection". Things there's nothing to know about never pass.
function Store.IsUnknown(itemLink, which)
    if which == "trait" then return IsTraitUnknown(itemLink) end
    if which == "collection" then return IsPieceUncollected(itemLink) end
    local itemType = GetItemLinkItemType(itemLink)
    if itemType == ITEMTYPE_RECIPE then return not IsItemLinkRecipeKnown(itemLink) end
    if itemType == ITEMTYPE_WEAPON or itemType == ITEMTYPE_ARMOR then
        return IsTraitUnknown(itemLink) or IsPieceUncollected(itemLink)
    end
    if IsItemLinkBook(itemLink) then return not IsItemLinkBookKnown(itemLink) end
    if IsItemLinkEnchantingRune(itemLink) then
        local known = GetItemLinkEnchantingRuneName(itemLink)
        return known == false
    end
    local collectibleId = GetItemLinkContainerCollectibleId(itemLink)
    if collectibleId and collectibleId ~= 0 then return not IsCollectibleUnlocked(collectibleId) end
    return CanItemLinkBeUsedToLearn(itemLink) == true
end

function Store.PassesLocalFilters(search, item)
    if search.unitPriceMin and item.unitPrice < search.unitPriceMin then return false end
    if search.unitPriceMax and item.unitPrice > search.unitPriceMax then return false end
    if search.dealMin or search.dealMax then
        -- Without a price to compare with it counts as 0%: it stays when overpriced items are left out.
        local deal = item.deal == AT.DEAL_DONT_SHOW and AT.DEAL_OKAY or item.deal
        if deal < (search.dealMin or AT.DEAL_OVERPRICED) then return false end
        if deal > (search.dealMax or AT.DEAL_BUYIT) then return false end
    end
    if search.unknown and not Store.IsUnknown(item.link, search.unknown) then return false end
    return true
end

-- In words -----------------------------------------------------------------------------------------

local function RangeText(minValue, maxValue, Format)
    if minValue and maxValue then
        if minValue == maxValue then return Format(minValue) end
        return Format(minValue) .. " to " .. Format(maxValue)
    end
    return minValue and "from " .. Format(minValue) or "up to " .. Format(maxValue)
end

local function QualityName(quality)
    return GetItemQualityColor(quality):Colorize(GetString("SI_ITEMQUALITY", quality))
end

-- A short name for the search, and a list of "Label: value" lines.
function Store.DescribeSearch(search)
    local short, lines = {}, {}
    local function Add(label, value, inName)
        lines[#lines + 1] = label .. ": " .. value
        if inName then short[#short + 1] = value end
    end
    if search.text and search.text ~= "" then Add("Name", search.text, true) end
    local params = Store.GetCategory(search.category)
    if not params then
        Add("Category", tostring(search.category), true)
    elseif params:GetKey() ~= ALL_ITEMS then
        local index = params:GetSubcategoryIndexForKey(search.subcategory or ALL_SUBCATEGORIES)
        if index and index > 1 then
            Add("Category", params:GetFormattedName() .. ", " .. params:GetSubcategoryName(index), true)
        else
            Add("Category", params:GetFormattedName(), true)
        end
    end
    local index, choices = FindChoice(Store.GetFeatureKey(search.category, "Traits"), search.trait)
    if index then Add("Trait", choices:GetChoiceDisplayName(index), true) end
    index, choices = FindChoice(Store.GetFeatureKey(search.category, "Enchantments"), search.enchantment)
    if index then Add("Enchantment", choices:GetChoiceDisplayName(index), true) end
    if search.levelMin or search.levelMax then
        Add("Level", RangeText(search.levelMin, search.levelMax, function(level)
            return (search.levelChampion and "CP " or "") .. level
        end), true)
    end
    if search.qualityMin or search.qualityMax then
        Add("Quality", RangeText(search.qualityMin, search.qualityMax, QualityName))
    end
    if search.priceMin or search.priceMax then
        Add("Price", RangeText(search.priceMin, search.priceMax, AT.FormatGold))
    end
    if search.unitPriceMin or search.unitPriceMax then
        Add("Price each", RangeText(search.unitPriceMin, search.unitPriceMax, AT.FormatGold))
    end
    if search.dealMin or search.dealMax then
        Add("Deal", RangeText(search.dealMin, search.dealMax, function(deal) return Store.DEAL_NAMES[deal] end), true)
    end
    for _, choice in ipairs(UNKNOWN_CHOICES) do
        if choice.value and choice.value == search.unknown then Add("Show", choice.name, true) end
    end
    if #lines == 0 then lines[1] = "Everything" end
    return #short > 0 and table.concat(short, ", ") or "All items", lines
end
