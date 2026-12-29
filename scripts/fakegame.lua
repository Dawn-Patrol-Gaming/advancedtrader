-- A made-up piece of the game for the offline tests of the guild store: item data, the store's server,
-- saved variables, and controls that know where they'd be on the screen. Used by test_store.lua and
-- draw_store.lua; it isn't part of the addon.
--
-- The server answers when Game.Answer() is called, so that tests can look at what happens in between.

local Game = { events = {}, updates = {}, chat = {}, log = {}, clock = 1000000, sounds = 0 }

-- Constants: anything in capitals that isn't set below gets a number of its own.
local nextConstant = 1000
setmetatable(_G, { __index = function(_, name)
    if type(name) == "string" and name:match("^[A-Z][A-Z0-9_]+$") and not name:match("^LibStub") then
        if Game.missing[name] then return nil end
        nextConstant = nextConstant + 1
        rawset(_G, name, nextConstant)
        return nextConstant
    end
end })
Game.missing = {}

for i, name in ipairs({ "NORMAL", "MAGIC", "ARCANE", "ARTIFACT", "LEGENDARY" }) do
    rawset(_G, "ITEM_DISPLAY_QUALITY_" .. name, i)
end
CURT_MONEY, BAG_BACKPACK, BAG_VIRTUAL, ITEM_TRAIT_TYPE_NONE = 1, 1, 5, 0
BAG_BANK, BAG_SUBSCRIBER_BANK = 2, 6
TRADING_HOUSE_RESULT_SUCCESS = 0

-- Lua and small helpers of the game -------------------------------------------------------------------

function zo_round(value) return math.floor(value + 0.5) end
function zo_clamp(value, low, high) return math.max(low, math.min(high, value)) end
function zo_strlower(text) return text:lower() end
function zo_strsplit(separator, text)
    local parts = {}
    for part in (text .. separator):gmatch("([^" .. separator .. "]*)" .. separator) do parts[#parts + 1] = part end
    return unpack(parts)
end
function zo_strformat(format, ...)
    local values = { ... }
    if type(format) ~= "string" then format = "<<1>>" end
    return (format:gsub("<<[^%d]*(%d)>>", function(i) return tostring(values[tonumber(i)] or "") end))
end
function zo_callLater(callback, delay)
    Game.updates[callback] = { at = Game.clock * 1000 + (delay or 0), callback = callback, once = true }
end
function ZoUTF8StringLength(text) return #text end
function ZO_CommaDelimitNumber(number)
    local text = tostring(number)
    while true do
        local changed, count = text:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        text = changed
        if count == 0 then return text end
    end
end
function ZO_ClearNumericallyIndexedTable(list) for i = #list, 1, -1 do list[i] = nil end end
function ZO_IsElementInNumericallyIndexedTable(list, wanted)
    for _, element in ipairs(list) do if element == wanted then return true end end
    return false
end
function GetTimeStamp() return Game.clock end
function GetWorldName() return "NA Megaserver" end
function GetDisplayName() return "@me" end
function IsConsoleUI() return false end
function IsInGamepadPreferredMode() return false end
function IsShiftKeyDown() return false end
function Id64ToString(id) return tostring(id) end
function GetString(prefix, value)
    if value == nil then return tostring(prefix) end
    return Game.strings[prefix .. value] or (tostring(prefix):gsub("^SI_", "") .. " " .. value)
end
Game.strings = {}
function PlaySound() Game.sounds = Game.sounds + 1 end
SOUNDS = setmetatable({}, { __index = function(_, name) return name end })
CHAT_ROUTER = { AddSystemMessage = function(_, text) table.insert(Game.chat, text) end }
SLASH_COMMANDS = {}
function ZO_Alert(_, _, text) table.insert(Game.log, "alert: " .. text) end

local Color = {}
Color.__index = Color
function Color:UnpackRGBA() return self[1], self[2], self[3], self[4] end
function Color:Colorize(text) return text end
local QUALITY_COLORS = { [0] = { 0.6, 0.6, 0.6, 1 }, { 1, 1, 1, 1 }, { 0.18, 0.77, 0.05, 1 }, { 0.23, 0.57, 1, 1 },
    { 0.63, 0.18, 0.97, 1 }, { 0.93, 0.79, 0.16, 1 } }
function GetItemQualityColor(quality) return setmetatable({ unpack(QUALITY_COLORS[quality]) }, Color) end
function GetInterfaceColor(_, quality) return unpack(QUALITY_COLORS[quality]) end
ZO_ColorDef = {
    New = function(_, ...) return setmetatable({ ... }, Color) end,
    FromInterfaceColor = function(_, quality) return GetItemQualityColor(quality) end,
}

-- Events and timers --------------------------------------------------------------------------------------

EVENT_MANAGER = {}
function EVENT_MANAGER:RegisterForEvent(name, event, callback)
    Game.events[event] = Game.events[event] or {}
    Game.events[event][name] = callback
end
function EVENT_MANAGER:UnregisterForEvent(name, event)
    if Game.events[event] then Game.events[event][name] = nil end
end
function EVENT_MANAGER:RegisterForUpdate(name, interval, callback)
    assert(Game.updates[name] == nil, "timer registered twice: " .. name)
    Game.updates[name] = { at = Game.clock * 1000 + interval, interval = interval, callback = callback }
end
function EVENT_MANAGER:UnregisterForUpdate(name) Game.updates[name] = nil end

function Game.Fire(event, ...)
    local callbacks = {}
    for _, callback in pairs(Game.events[event] or {}) do callbacks[#callbacks + 1] = callback end
    for _, callback in ipairs(callbacks) do callback(event, ...) end
end

-- Lets time pass, a tenth of a second at a time.
function Game.Wait(seconds)
    for _ = 1, seconds * 10 do
        Game.clock = Game.clock + 0.1
        if Game.cooldown > 0 then
            Game.cooldown = math.max(Game.cooldown - 100, 0)
            if Game.cooldown == 0 then Game.Fire(EVENT_TRADING_HOUSE_SEARCH_COOLDOWN_UPDATE, 0) end
        end
        local due = {}
        for name, update in pairs(Game.updates) do
            if update.at <= Game.clock * 1000 then due[#due + 1] = { name, update } end
        end
        for _, entry in ipairs(due) do
            local name, update = entry[1], entry[2]
            if Game.updates[name] == update then
                if update.once then Game.updates[name] = nil else update.at = update.at + update.interval end
                update.callback(Game.clock * 1000)
            end
        end
    end
end

-- Items --------------------------------------------------------------------------------------------

-- Game.items[itemId] = { name, type, quality, price, level, cp, trait, icon, known... }; links are made from it.
Game.items = {}
function Game.Link(itemId, last)
    return string.format("|H0:item:%d:%d:50:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0:%d|h|h", itemId, 300 + itemId % 60, last or 0)
end
local function Item(link) return Game.items[tonumber(link:match("item:(%d+)"))] or {} end
Game.Item = Item
function GetItemLinkItemId(link) return tonumber(link:match("item:(%d+)")) end
function GetItemLinkItemType(link) return Item(link).type or ITEMTYPE_STYLE_MATERIAL, 0 end
function CanItemLinkBeVirtual(link) return GetItemLinkItemType(link) == ITEMTYPE_STYLE_MATERIAL end
function GetItemLinkRequiredLevel(link) return Item(link).level or 0 end
function GetItemLinkRequiredChampionPoints(link) return Item(link).cp or 0 end
function GetItemLinkTraitInfo(link) return Item(link).trait or ITEM_TRAIT_TYPE_NONE, "" end
function GetItemLinkValue(link) return Item(link).vendor or 1 end
function GetItemLinkName(link) return Item(link).name end
function GetItemLinkTradingHouseItemSearchName(link) return Item(link).name end
function CanItemLinkBeTraitResearched(link) return Item(link).unresearched == true end
function IsItemLinkSetCollectionPiece(link) return Item(link).collected ~= nil end
function IsItemSetCollectionPieceUnlocked(itemId) return Game.items[itemId].collected end
function IsItemLinkRecipeKnown(link) return Item(link).known == true end
function IsItemLinkBook(link) return Item(link).isBook == true end
function IsItemLinkBookKnown(link) return Item(link).known == true end
function IsItemLinkEnchantingRune(link) return Item(link).isRune == true end
function GetItemLinkEnchantingRuneName(link) return Item(link).known end
function GetItemLinkContainerCollectibleId(link) return Item(link).collectible or 0 end
function IsCollectibleUnlocked(id) return Game.collectibles and Game.collectibles[id] == true end
function CanItemLinkBeUsedToLearn() return false end
function CanItemLinkBePreviewed(link) return Item(link).looks ~= nil end
function GetNumItemLinkPreviewVariations(link) return Item(link).looks end
function GetItemLinkPreviewVariationDisplayName(_, variation) return "look " .. variation end
function GetNumItemLinkPreviewActions() return 0 end
function PreviewItemLink(link, variation)
    assert(not IsInteractionUsingInteractCamera(), "preview with the store's camera")
    Game.preview = Item(link).name .. " " .. variation
end
function GetChampionPointsPlayerProgressionCap() return 160 end

-- Bags: Game.bags[bagId][slotIndex] = { link, count, bound, locked }
Game.bags = { [BAG_BACKPACK] = {}, [BAG_VIRTUAL] = {}, [BAG_BANK] = {}, [BAG_SUBSCRIBER_BANK] = {} }
local function Slot(bagId, slotIndex) return Game.bags[bagId][slotIndex] end
function ZO_GetNextBagSlotIndex(bagId, slotIndex)
    local slots = {}
    for index in pairs(Game.bags[bagId] or {}) do slots[#slots + 1] = index end
    table.sort(slots)
    for _, index in ipairs(slots) do if not slotIndex or index > slotIndex then return index end end
end
function GetSlotStackSize(bagId, slotIndex)
    local slot = Slot(bagId, slotIndex)
    return slot and slot.count or 0, 200
end
function GetItemLink(bagId, slotIndex) return Slot(bagId, slotIndex) and Slot(bagId, slotIndex).link or "" end
function GetItemName(bagId, slotIndex) return Item(Slot(bagId, slotIndex).link).name end
function GetItemInfo(bagId, slotIndex)
    local item = Item(Slot(bagId, slotIndex).link)
    return item.icon or "icon", Slot(bagId, slotIndex).count, 1, true, false, 0, 0, item.quality or 1, item.quality or 1
end
function IsItemPlayerLocked(bagId, slotIndex) return Slot(bagId, slotIndex).locked == true end
function IsItemJunk() return false end
function IsItemBound(bagId, slotIndex) return Slot(bagId, slotIndex).bound == true end
function IsItemStolen() return false end
function IsItemSellableOnTradingHouse(bagId, slotIndex) return not Slot(bagId, slotIndex).bound end
function HasCraftBagAccess() return true end
function FindFirstEmptySlotInBag(bagId)
    for i = 0, (Game.bagSize or 200) - 1 do if not Slot(bagId, i) then return i end end
end
function CallSecureProtected(name, fromBag, fromSlot, toBag, toSlot, count)
    assert(name == "RequestMoveItem")
    local isFromBank = fromBag == BAG_BANK or fromBag == BAG_SUBSCRIBER_BANK
    assert(isFromBank == (Game.interaction == INTERACTION_BANK), "the bank gives out things only while it's open")
    if Game.isBankStuck then return end
    local from = Slot(fromBag, fromSlot)
    Game.bags[toBag][toSlot] = { link = from.link, count = count }
    from.count = from.count - count
    if from.count == 0 then Game.bags[fromBag][fromSlot] = nil end
    Game.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, fromBag, fromSlot)
    Game.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, toBag, toSlot)
end

-- The store ----------------------------------------------------------------------------------------

Game.guilds = { { 11, "Dawn Patrol" }, { 22, "Moonlit Market" } }
Game.stores = { [11] = {}, [22] = {} }     -- what's for sale: { id, link, count, price, seller, time }
Game.listings = { [11] = {}, [22] = {} }   -- your own
Game.cooldown, Game.selected, Game.gold, Game.pageSize = 0, nil, 50000, 100
local pending, resultPage, listed, waitingItem = nil, { items = {} }, {}, nil
local filters = {}

function Game.OpenStore()
    Game.interaction, Game.selected = INTERACTION_TRADINGHOUSE, nil
    ESO_STORE_SYSTEM.keyboardObject:OpenTradingHouse()
    ESO_STORE_SYSTEM.keyboardRootScene:Show()
    Game.selected = Game.guilds[1][1]
    Game.Fire(EVENT_TRADING_HOUSE_STATUS_RECEIVED)
end
function Game.CloseStore()
    Game.interaction, pending = nil, nil
    ESO_STORE_SYSTEM.keyboardObject:CloseTradingHouse()
    listed = {}
end
-- Game.isBankLeftOpen: the bank still counts as open with nobody there.
function IsBankOpen() return Game.interaction == INTERACTION_BANK or Game.isBankLeftOpen == true end
function GetInteractionType() return Game.interaction or INTERACTION_NONE end
function IsUnitGuildKiosk() return Game.isKiosk == true end
-- The guilds you're in, in the order of the guild menu.
Game.myGuilds = { 11, 22 }
function GetNumGuilds() return #Game.myGuilds end
function GetGuildId(i) return Game.myGuilds[i] end
function GetNumTradingHouseGuilds() return #Game.guilds end
function GetTradingHouseGuildDetails(i) return Game.guilds[i][1], Game.guilds[i][2] end
function GetSelectedTradingHouseGuildId() return Game.selected end
function GetCurrentTradingHouseGuildDetails()
    for _, guild in ipairs(Game.guilds) do if guild[1] == Game.selected then return guild[1], guild[2] end end
end
function CanSellOnTradingHouse() return Game.cannotSell ~= true end
function GetTradingHouseCooldownRemaining() return Game.cooldown end
function SelectTradingHouseGuildId(guildId)
    assert(not pending, "guild changed during a request")
    assert(Game.cooldown == 0, "guild changed during the cooldown")
    Game.selected, listed = guildId, {}
    table.insert(Game.log, "guild " .. guildId)
    return true
end
function GetCurrencyAmount() return Game.gold end

local function Ask(responseType, Work)
    assert(not pending, "asked for something while another request is under way")
    assert(Game.interaction, "asked for something without a store")
    pending = { responseType = responseType, Work = Work }
    Game.Fire(EVENT_TRADING_HOUSE_AWAITING_RESPONSE, responseType)
end
function Game.IsWaiting() return pending ~= nil end
-- result: nil for success.
function Game.Answer(result)
    local request = assert(pending, "nothing was asked")
    pending = nil
    if not result then result = request.Work() or TRADING_HOUSE_RESULT_SUCCESS end
    Game.Fire(EVENT_TRADING_HOUSE_RESPONSE_RECEIVED, request.responseType, result)
end

function ClearAllTradingHouseSearchTerms() filters = {} end
function SetTradingHouseFilter(filterType, ...) filters[filterType] = { ... } end
function SetTradingHouseFilterRange(filterType, low, high) filters[filterType] = { low = low, high = high } end
function Game.GetFilters() return filters end

local function Passes(entry)
    local price, quality = filters[TRADING_HOUSE_FILTER_TYPE_PRICE], filters[TRADING_HOUSE_FILTER_TYPE_QUALITY]
    if price and (entry.price < (price.low or 0) or entry.price > (price.high or math.huge)) then return false end
    local item = Item(entry.link)
    if quality and (item.quality < quality.low or item.quality > quality.high) then return false end
    local types = filters[TRADING_HOUSE_FILTER_TYPE_ITEM]
    if types and not ZO_IsElementInNumericallyIndexedTable(types, item.type) then return false end
    local names = filters[TRADING_HOUSE_FILTER_TYPE_NAME_HASH]
    if names and not ZO_IsElementInNumericallyIndexedTable(names, GetItemLinkItemId(entry.link)) then return false end
    return true
end

function ExecuteTradingHouseSearch(page, sortField, ascending)
    assert(Game.cooldown == 0, "searched during the cooldown")
    table.insert(Game.log, "search page " .. page)
    local GetValue = sortField == TRADING_HOUSE_SORT_EXPIRY_TIME and function(e) return e.time end
        or sortField == TRADING_HOUSE_SORT_SALE_PRICE and function(e) return e.price end
        or function(e) return e.price / e.count end
    Ask(TRADING_HOUSE_RESULT_SEARCH_PENDING, function()
        local found = {}
        for _, entry in ipairs(Game.stores[Game.selected]) do if Passes(entry) then found[#found + 1] = entry end end
        table.sort(found, function(a, b)
            if GetValue(a) == GetValue(b) then return a.id < b.id end
            if ascending then return GetValue(a) < GetValue(b) end
            return GetValue(a) > GetValue(b)
        end)
        resultPage = { items = {}, page = page, hasMore = #found > (page + 1) * Game.pageSize }
        for i = page * Game.pageSize + 1, math.min(#found, (page + 1) * Game.pageSize) do
            table.insert(resultPage.items, found[i])
        end
        Game.cooldown = 3000
    end)
end
function GetTradingHouseSearchResultsInfo() return #resultPage.items, resultPage.page, resultPage.hasMore end
local function Describe(entry)
    local item = Item(entry.link)
    return item.icon or "icon", item.name, item.quality or 1, entry.count, entry.seller or "@me", entry.time, entry.price,
        CURT_MONEY, entry.id, entry.price / entry.count
end
function GetTradingHouseSearchResultItemInfo(i) return Describe(resultPage.items[i]) end
function GetTradingHouseSearchResultItemLink(i) return resultPage.items[i].link end

function GetMinLettersInTradingHouseItemNameForCurrentLanguage() return 3 end
function GetMaxTradingHouseFilterExactTerms() return Game.maxNames or 40 end
local names, nameTask = {}, 0
function MatchTradingHouseItemNames(text)
    names, nameTask = {}, nameTask + 1
    local exact = text:match('^"(.*)"$')
    for itemId, item in pairs(Game.items) do
        if exact and item.name == exact or not exact and item.name:lower():find(text:lower(), 1, true) then
            names[#names + 1] = itemId
        end
    end
    local task = nameTask
    zo_callLater(function() Game.Fire(EVENT_MATCH_TRADING_HOUSE_ITEM_NAMES_COMPLETE, task, #names) end, 200)
    return task
end
function GetMatchTradingHouseItemNamesResult(_, i) return "name", names[i] end
ZO_TradingHouseNameSearchFeature_Shared = { MakeExactSearchText = function(text) return '"' .. text .. '"' end }

function SetPendingItemPurchaseByItemUniqueId(id, price)
    waitingItem = { id = id, price = price }
    Game.Fire(EVENT_TRADING_HOUSE_CONFIRM_ITEM_PURCHASE, nil)
end
function ConfirmPendingItemPurchase()
    local wanted = waitingItem
    Ask(TRADING_HOUSE_RESULT_PURCHASE_PENDING, function()
        for i, entry in ipairs(Game.stores[Game.selected]) do
            if entry.id == wanted.id then
                table.remove(Game.stores[Game.selected], i)
                Game.gold = Game.gold - entry.price
                return
            end
        end
        return TRADING_HOUSE_RESULT_ITEM_NOT_FOUND
    end)
end

function HasTradingHouseListings() return listed[Game.selected] == true end
function RequestTradingHouseListings()
    Ask(TRADING_HOUSE_RESULT_LISTINGS_PENDING, function() listed[Game.selected] = true end)
end
function GetNumTradingHouseListings() return #Game.listings[Game.selected] end
function GetTradingHouseListingCounts() return #Game.listings[Game.selected], 30 end
function GetTradingHouseListingItemInfo(i) return Describe(Game.listings[Game.selected][i]) end
function GetTradingHouseListingItemLink(i) return Game.listings[Game.selected][i].link end
function CancelTradingHouseListingByItemUniqueId(id)
    Ask(TRADING_HOUSE_RESULT_CANCEL_SALE_PENDING, function()
        for i, entry in ipairs(Game.listings[Game.selected]) do
            if entry.id == id then table.remove(Game.listings[Game.selected], i) return end
        end
        return TRADING_HOUSE_RESULT_ITEM_NOT_FOUND
    end)
end
function SetPendingItemPost(bagId, slotIndex)
    assert(bagId == BAG_BACKPACK)
    Game.Fire(EVENT_TRADING_HOUSE_PENDING_ITEM_UPDATE, slotIndex, true)
end
local nextId = 5000
function RequestPostItemOnTradingHouse(bagId, slotIndex, count, price)
    local slot = Slot(bagId, slotIndex)
    assert(slot.count == count, "listed a part of a stack")
    Ask(TRADING_HOUSE_RESULT_POST_PENDING, function()
        nextId = nextId + 1
        table.insert(Game.listings[Game.selected], { id = nextId, link = slot.link, count = count, price = price, time = 2592000 })
        Game.bags[bagId][slotIndex] = nil
        Game.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, bagId, slotIndex)
    end)
end
function GetTradingHousePostPriceInfo(price)
    local fee, cut = zo_round(price * 0.01), zo_round(price * 0.07)
    return fee, cut, price - fee - cut
end

-- Categories: a few like the game's own ---------------------------------------------------------------

local Params = {}
Params.__index = Params
function Params:GetKey() return self.key end
function Params:GetFormattedName() return self.name end
function Params:GetHeader() return self.header end
function Params:GetApplyToSearchCallback() return self.Apply end
function Params:GetNumSubcategories() return #self.subs end
function Params:GetSubcategoryKey(i) return self.subs[i][1] end
function Params:GetSubcategoryName(i) return self.subs[i][2] end
function Params:GetSubcategoryIcons(i) return { up = "type" .. i, down = "type" .. i .. "on" } end
function Params:GetSubcategoryValue(i) return self.subs[i][3] end
function Params:GetSubcategoryIndexForKey(key)
    for i, sub in ipairs(self.subs) do if sub[1] == key then return i end end
end
function Params:FeatureKeyIterator() return ipairs(self.features) end

ZO_TRADING_HOUSE_CATEGORY_PARAMS_LIST, ZO_TRADING_HOUSE_CATEGORY_KEY_TO_PARAMS = {}, {}
local function AddCategory(header, key, name, itemTypes, features, subs)
    local params = setmetatable({ key = key, name = name, header = header, features = features or {},
        subs = subs or { { "AllSubcategories", "All" } } }, Params)
    params.Apply = function(search, subValue)
        if itemTypes then search:SetFilter(TRADING_HOUSE_FILTER_TYPE_ITEM, itemTypes) end
        if subValue then search:SetFilter(TRADING_HOUSE_FILTER_TYPE_SPECIALIZED_ITEM, subValue) end
    end
    table.insert(ZO_TRADING_HOUSE_CATEGORY_PARAMS_LIST, params)
    ZO_TRADING_HOUSE_CATEGORY_KEY_TO_PARAMS[key] = params
end
Game.headers = { "All Items", "Weapons", "Apparel", "Jewelry", "Consumables", "Materials", "Glyphs", "Furnishings",
    "Companion Equipment", "Miscellaneous" }
for i, name in ipairs(Game.headers) do Game.strings["SI_TRADINGHOUSECATEGORYHEADER" .. i] = name end
AddCategory(1, "AllItems", "All Items")
AddCategory(2, "AllWeapons", "All Weapons", { ITEMTYPE_WEAPON }, { "LevelRange", "WeaponTraits", "WeaponEnchantments" })
AddCategory(2, "Weapons" .. EQUIPMENT_FILTER_TYPE_BOW, "Bow", { ITEMTYPE_WEAPON }, { "LevelRange", "WeaponTraits", "WeaponEnchantments" })
AddCategory(3, "AllApparel", "All Apparel", { ITEMTYPE_ARMOR }, { "LevelRange", "ArmorTraits", "ArmorEnchantments" })
AddCategory(4, "Jewelry", "Jewelry", { ITEMTYPE_ARMOR }, { "LevelRange", "JewelryTraits", "JewelryEnchantments" },
    { { "AllSubcategories", "All" }, { "EquipType" .. EQUIP_TYPE_NECK, "Neck", 1 }, { "EquipType" .. EQUIP_TYPE_RING, "Ring", 2 } })
AddCategory(5, "AllConsumables", "All Consumables", { ITEMTYPE_POTION, ITEMTYPE_RACIAL_STYLE_MOTIF, ITEMTYPE_RECIPE }, { "LevelRange" })
AddCategory(5, "Consumable" .. ITEMTYPE_POTION, "Potion", { ITEMTYPE_POTION }, { "LevelRange" })
AddCategory(5, "Consumable" .. ITEMTYPE_RACIAL_STYLE_MOTIF, "Motif", { ITEMTYPE_RACIAL_STYLE_MOTIF }, nil,
    { { "AllSubcategories", "All" }, { "SpecializedItemType60", "Chapter", 60 }, { "SpecializedItemType61", "Book", 61 } })
AddCategory(5, "Consumable" .. ITEMTYPE_MASTER_WRIT, "Master Writ", { ITEMTYPE_MASTER_WRIT })
AddCategory(6, "AllMaterials", "All Materials", { ITEMTYPE_STYLE_MATERIAL })
AddCategory(7, "AllGlyphs", "All Glyphs", { ITEMTYPE_GLYPH_ARMOR }, { "GlyphLevelRange" })
AddCategory(8, "AllFurnishings", "All Furnishings", { ITEMTYPE_FURNISHING })
AddCategory(9, "AllCompanionEquipment", "All Companion Equipment", { ITEMTYPE_WEAPON }, { "CompanionAllTraits" })
AddCategory(10, "Misc" .. ITEMTYPE_SOUL_GEM, "Soul Gem", { ITEMTYPE_SOUL_GEM })
AddCategory(10, "Trophy", "Trophy", { ITEMTYPE_TROPHY })
AddCategory(10, "Tabards", "Tabard")

ZO_ItemFilterUtils = { GetTradingHouseCategoryHeaderIcons = function(header) return { up = "category" .. header } end }

-- The inventory's categories: which item types are in them, and the types to choose from in each.
local ALL = ITEM_TYPE_DISPLAY_CATEGORY_ALL
local DISPLAY_CATEGORIES = {
    { ITEM_TYPE_DISPLAY_CATEGORY_WEAPONS, "Weapons", { ITEMTYPE_WEAPON }, 6 },
    { ITEM_TYPE_DISPLAY_CATEGORY_ARMOR, "Armor", { ITEMTYPE_ARMOR }, 5 },
    { ITEM_TYPE_DISPLAY_CATEGORY_JEWELRY, "Jewelry", {}, 3 },
    { ITEM_TYPE_DISPLAY_CATEGORY_CONSUMABLE, "Consumables",
        { ITEMTYPE_RACIAL_STYLE_MOTIF, ITEMTYPE_RECIPE, ITEMTYPE_POTION, ITEMTYPE_MASTER_WRIT }, 12 },
    { ITEM_TYPE_DISPLAY_CATEGORY_CRAFTING, "Materials", { ITEMTYPE_STYLE_MATERIAL }, 12 },
    { ITEM_TYPE_DISPLAY_CATEGORY_FURNISHING, "Furnishings", {}, 6 },
    { ITEM_TYPE_DISPLAY_CATEGORY_COMPANION, "Companion Items", {}, 4 },
    { ITEM_TYPE_DISPLAY_CATEGORY_MISCELLANEOUS, "Miscellaneous", { ITEMTYPE_TROPHY }, 10 },
    { ITEM_TYPE_DISPLAY_CATEGORY_STYLE_MATERIAL, "Style Materials", { ITEMTYPE_STYLE_MATERIAL }, 4 },
}
local displayCategories = { [ALL] = { ALL, "All", {}, 1 } }
for _, category in ipairs(DISPLAY_CATEGORIES) do displayCategories[category[1]] = category end
local function FilterInfo(filterType, name)
    return { filterType = filterType, filterString = name, icons = { up = "icon", down = "icon on" } }
end
function ZO_ItemFilterUtils.GetItemTypeDisplayCategoryFilterDisplayInfo(category)
    return FilterInfo(category, displayCategories[category] and displayCategories[category][2] or "Category " .. category)
end
-- The first two types are real ones, the others are only there to be counted and drawn.
function ZO_ItemFilterUtils.GetSubCategoryTypesByDisplayCategoryType(category)
    local info = displayCategories[category] or { category, "", {}, 5 }
    local types = { "all of " .. category }
    for i = 2, info[4] do types[i] = info[3][i - 1] or "type " .. i end
    return types
end
function ZO_ItemFilterUtils.GetSearchFilterData(_, itemType) return FilterInfo(itemType, "Type " .. itemType) end
function GetItemFilterTypeInfo(bagId, slotIndex) return (GetItemLinkItemType(Game.bags[bagId][slotIndex].link)) end
function GetItemActorCategory() return GAMEPLAY_ACTOR_CATEGORY_PLAYER end
function ZO_ItemFilterUtils.IsSlotInItemTypeDisplayCategoryAndSubcategory(slot, category, itemType)
    assert(slot.actorCategory == GAMEPLAY_ACTOR_CATEGORY_PLAYER and Game.bags[slot.bagId][slot.slotIndex])
    if not ZO_IsElementInNumericallyIndexedTable(displayCategories[category][3], slot.filterData[1]) then return false end
    return itemType == "all of " .. category or itemType == slot.filterData[1]
end

local Feature = {}
Feature.__index = Feature
function Feature:GetNumChoices() return #self end
function Feature:GetChoiceDisplayName(i) return self[i][1] end
function Feature:GetChoiceValue(i) return self[i][2] end
function Feature:GetApplyToSearchCallback()
    return function(search, value) if value then search:SetFilter(self.type, value) end end
end
local function AddFeature(key, filterType, ...)
    ZO_TRADING_HOUSE_DROPDOWN_FEATURE_PARAMS = rawget(_G, "ZO_TRADING_HOUSE_DROPDOWN_FEATURE_PARAMS") or {}
    ZO_TRADING_HOUSE_DROPDOWN_FEATURE_PARAMS[key] = setmetatable({ type = filterType, { "All", nil }, ... }, Feature)
end
AddFeature("WeaponTraits", TRADING_HOUSE_FILTER_TYPE_TRAIT, { "Powered", 1 }, { "Charged", 2 }, { "Precise", 3 })
AddFeature("WeaponEnchantments", TRADING_HOUSE_FILTER_TYPE_ENCHANTMENT, { "Absorb Magicka", 5 }, { "Fire", 6 })
AddFeature("ArmorTraits", TRADING_HOUSE_FILTER_TYPE_TRAIT, { "Divines", 18 }, { "Infused", 16 })
AddFeature("ArmorEnchantments", TRADING_HOUSE_FILTER_TYPE_ENCHANTMENT, { "Health", 9 })
AddFeature("JewelryTraits", TRADING_HOUSE_FILTER_TYPE_TRAIT, { "Arcane", 22 }, { "Bloodthirsty", 31 })
AddFeature("JewelryEnchantments", TRADING_HOUSE_FILTER_TYPE_ENCHANTMENT, { "Spell Damage", 12 })
AddFeature("CompanionAllTraits", TRADING_HOUSE_FILTER_TYPE_TRAIT, { "Aggressive", { 41, 42, 43 } }, { "Quickened", { 44, 45 } })
local function ApplyLevel(search, low, high, isChampion)
    search:SetFilterRange(isChampion and TRADING_HOUSE_FILTER_TYPE_CHAMPION_POINTS or TRADING_HOUSE_FILTER_TYPE_LEVEL, low, high)
end
ZO_TRADING_HOUSE_LEVELRANGE_FEATURE_CALLBACKS = { LevelRange = ApplyLevel, GlyphLevelRange = ApplyLevel }

-- Controls -----------------------------------------------------------------------------------------

local Control = {}
Control.__index = function(self, name)
    -- Setters nobody looks at do nothing; anything else unknown is a mistake.
    if Control[name] then return Control[name] end
    if type(name) == "string" and name:match("^Set[A-Z]") then return Control.Ignore end
    return nil
end
function Control.Ignore() end
Game.controls = {}

function Game.NewControl(name, parent, controlType)
    if name and name ~= "" then
        assert(rawget(_G, name) == nil, "two controls named " .. name)
    end
    local control = setmetatable({ controlName = name, parent = parent, controlType = controlType, anchors = {}, handlers = {},
        children = {}, width = 0, height = 0, alpha = 1, order = #Game.controls + 1 }, Control)
    if parent then table.insert(parent.children, control) end
    if name then rawset(_G, name, control) end
    table.insert(Game.controls, control)
    return control
end
function Control:GetName() return self.controlName end
function Control:GetNamedChild(suffix)
    for _, child in ipairs(self.children) do
        if child.controlName == self.controlName .. suffix then return child end
    end
    return nil
end
function Control:GetParent() return self.parent end
function Control:SetHidden(hidden) assert(hidden ~= nil, "SetHidden(nil)") self.hidden = hidden end
function Control:IsHidden() return self.hidden == true or self.parent ~= nil and self.parent:IsHidden() end
function Control:SetAlpha(alpha) self.alpha = alpha end
function Control:SetHandler(name, callback) self.handlers[name] = callback end
function Control:GetHandler(name) return self.handlers[name] end
function Control:SetMouseEnabled(enabled) self.mouseEnabled = enabled end
function Control:ClearAnchors() self.anchors = {} end
function Control:SetAnchor(point, target, targetPoint, x, y)
    assert(#self.anchors < 2, "more than two anchors")
    table.insert(self.anchors, { point, target or self.parent, targetPoint or point, x or 0, y or 0 })
end
function Control:SetAnchorFill(target)
    self.anchors = {}
    self:SetAnchor(TOPLEFT, target, TOPLEFT)
    self:SetAnchor(BOTTOMRIGHT, target, BOTTOMRIGHT)
end
function Control:SetDimensions(width, height)
    assert(width >= 0 and height >= 0, "negative size")
    self.width, self.height = width, height
end
function Control:SetWidth(width) self.width = width end
function Control:SetHeight(height) self.height = height end

local FRACTIONS = { [TOPLEFT] = { 0, 0 }, [TOP] = { 0.5, 0 }, [TOPRIGHT] = { 1, 0 }, [LEFT] = { 0, 0.5 }, [CENTER] = { 0.5, 0.5 },
    [RIGHT] = { 1, 0.5 }, [BOTTOMLEFT] = { 0, 1 }, [BOTTOM] = { 0.5, 1 }, [BOTTOMRIGHT] = { 1, 1 } }
-- Where a control is: left, top, right, bottom.
local function GetRect(self)
    if self.rect then return unpack(self.rect) end
    assert(#self.anchors > 0, "no anchor: " .. tostring(self.controlName or self.text))
    local points = {}
    for i, anchor in ipairs(self.anchors) do
        local left, top, right, bottom = GetRect(anchor[2])
        local target = FRACTIONS[anchor[3]]
        points[i] = { FRACTIONS[anchor[1]], left + (right - left) * target[1] + anchor[4], top + (bottom - top) * target[2] + anchor[5] }
    end
    local width, height = self.width, self.height
    if points[2] then
        local dx, dy = points[2][1][1] - points[1][1][1], points[2][1][2] - points[1][1][2]
        if dx ~= 0 then width = (points[2][2] - points[1][2]) / dx end
        if dy ~= 0 then height = (points[2][3] - points[1][3]) / dy end
    end
    local left, top = points[1][2] - width * points[1][1][1], points[1][3] - height * points[1][1][2]
    return left, top, left + width, top + height
end
-- In the game, a control that's measured while its window is being arranged stays where it was at that moment. So a
-- handler that runs during that may only measure its own control. Game.arranging: the control whose handler runs.
function Control:GetRect()
    if Game.arranging and self ~= Game.arranging then
        error("measured while the window is being arranged: " .. tostring(self.controlName), 3)
    end
    return GetRect(self)
end
function Game.Arrange()
    for _, control in ipairs(Game.controls) do
        for _, name in ipairs({ "OnRectChanged", "OnRectWidthChanged", "OnRectHeightChanged" }) do
            Game.arranging = control
            if control.handlers[name] then control.handlers[name](control) end
        end
    end
    Game.arranging = nil
end
function Control:GetLeft() return (self:GetRect()) end
function Control:GetTop() return (select(2, self:GetRect())) end
function Control:GetRight() return (select(3, self:GetRect())) end
function Control:GetWidth() local left, _, right = self:GetRect() return right - left end
function Control:GetHeight() local _, top, _, bottom = self:GetRect() return bottom - top end
function Control:SetText(text)
    assert(type(text) == "string", "SetText needs a text, got " .. type(text))
    local changed = self.text ~= text
    self.text = text
    if changed and self.handlers.OnTextChanged then self.handlers.OnTextChanged(self) end
end
function Control:GetText() return self.text or "" end
function Control:SetDefaultText(text) self.defaultText = text end
function Control:SetMaxLineCount(count) self.maxLines = count end
function Control:SetFont(font) self.font = assert(Game.fonts[font], "no such font: " .. tostring(font)) end
function Control:SetColor(...) assert(select("#", ...) >= 3) self.color = { ... } end
function Control:SetHorizontalAlignment(alignment) self.alignment = alignment end
function Control:SetTexture(texture) assert(texture, "SetTexture(nil)") self.texture = texture end
function Control:SetCenterColor(...) self.center = { ... } end
function Control:SetEdgeColor(...) self.edge = { ... } end
function Control:SetEdgeTexture(_, _, _, size) self.edgeSize = size end
function GetUIGlobalScale() return Game.uiScale or 0.82 end
function Control:HasFocus() return self.focused == true end
function Control:TakeFocus() self.focused = true end
function Control:LoseFocus()
    self.focused = false
    if self.handlers.OnFocusLost then self.handlers.OnFocusLost(self) end
end
function Control:SetMinMax(low, high) assert(low <= high) self.low, self.high = low, high end
function Control:GetMinMax() return self.low, self.high end
function Control:SetValueStep(step) self.step = step end
function Control:GetValueStep() return self.step end
function Control:GetValue() return self.value end
function Control:SetValue(value)
    self.value = value
    if self.handlers.OnValueChanged then self.handlers.OnValueChanged(self, value) end
end
function Control:SetEnabled(enabled) self.enabled = enabled end

-- What a click with the left or right button does.
function Game.Click(control, button)
    assert(not control:IsHidden(), "clicked something hidden")
    assert(control.mouseEnabled and control.controlType ~= CT_BACKDROP, "clicked something that doesn't take the mouse")
    if control.handlers.OnMouseEnter then control.handlers.OnMouseEnter(control) end
    control.handlers.OnMouseUp(control, button or MOUSE_BUTTON_INDEX_LEFT, true, false, false, false)
end
function Game.Type(field, text)
    field.edit:TakeFocus()
    field.edit:SetText(text)
    field.edit:LoseFocus()
end

GuiRoot = Game.NewControl(nil, nil, CT_CONTROL)
GuiRoot.rect = { 0, 0, 1920, 1080 }
WINDOW_MANAGER = {}
function WINDOW_MANAGER:CreateControl(name, parent, controlType) return Game.NewControl(name, parent, controlType) end
function WINDOW_MANAGER:SetMouseCursor(cursor) Game.cursor = cursor end
function WINDOW_MANAGER:CreateTopLevelWindow(name) return Game.NewControl(name, GuiRoot, CT_TOPLEVELCONTROL) end
function ZO_PostHookHandler(control, name, callback)
    local original = control:GetHandler(name)
    control:SetHandler(name, original and function(...) original(...) callback(...) end or callback)
end
function ZO_PostHook() end
function ZO_PreHook(name, hook)
    if type(name) ~= "string" then return end
    local original = _G[name]
    rawset(_G, name, function(...) if not hook(...) then return original(...) end end)
end

local ComboBox = {}
ComboBox.__index = ComboBox
function ComboBox:SetSortsItems() end
function ComboBox:SetFont(font) assert(Game.fonts[font], "no such font: " .. tostring(font)) end
function ComboBox:ClearItems() self.items, self.control.text = {}, "" end
function ComboBox:CreateItemEntry(name, callback) assert(type(name) == "string") return { name = name, callback = callback } end
function ComboBox:AddItem(item) table.insert(self.items, item) end
function ComboBox:SetSelectedItemText(text) self.control.text = text end
function ComboBox:SelectItemByIndex(i, ignoreCallback)
    self.control.text = self.items[i].name
    if not ignoreCallback then self.items[i].callback(self, self.items[i].name, self.items[i]) end
end
function ZO_ComboBox_ObjectFromContainer(control) return control.comboBox end

-- XML layouts ------------------------------------------------------------------------------------------
--
-- Reads what the store's XML files use, and stops at anything else, so that a typing mistake doesn't go
-- unnoticed: the game only writes those to a log. What's allowed comes from "UI XML Layout" in the game's API
-- documentation.

Game.fonts, Game.templates, Game.xmlColors = {}, {}, {}

local CONTROL_TYPES = { Control = CT_CONTROL, TopLevelControl = CT_TOPLEVELCONTROL, Backdrop = CT_BACKDROP, Label = CT_LABEL,
    Texture = CT_TEXTURE, EditBox = CT_EDITBOX, Slider = CT_SLIDER }
local POINTS = { TOPLEFT = TOPLEFT, TOP = TOP, TOPRIGHT = TOPRIGHT, LEFT = LEFT, CENTER = CENTER, RIGHT = RIGHT,
    BOTTOMLEFT = BOTTOMLEFT, BOTTOM = BOTTOM, BOTTOMRIGHT = BOTTOMRIGHT }
local ALIGNMENTS = { LEFT = TEXT_ALIGN_LEFT, CENTER = TEXT_ALIGN_CENTER, RIGHT = TEXT_ALIGN_RIGHT }

-- The game's own templates that are used: what type they are.
local GAME_TEMPLATES = { ZO_ComboBox = "Control", ZO_ScrollList = "Control", ZO_Slider = "Slider", ZO_DefaultEdit = "EditBox" }

local function Bool(value)
    assert(value == "true" or value == "false", "not true or false: " .. value)
    return value == "true"
end
local function Number(value) return assert(tonumber(value or 0), "not a number: " .. tostring(value)) end
local function Hex(value)
    local a, r, g, b = value:match("^(%x?%x?)(%x%x)(%x%x)(%x%x)$")
    assert(r, "not a color: " .. value)
    Game.xmlColors[value] = true
    return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255, a ~= "" and tonumber(a, 16) / 255 or 1
end
local function Point(value) return assert(POINTS[value], "not a point: " .. tostring(value)) end

-- By the type of the control ("" is for all), what an attribute does.
local ATTRIBUTES = {
    [""] = {
        name = function() end, inherits = function() end, virtual = function() end,
        hidden = function(control, value) control:SetHidden(Bool(value)) end,
        mouseEnabled = function(control, value) control:SetMouseEnabled(Bool(value)) end,
        movable = function(control, value) control.movable = Bool(value) end,
        clampedToScreen = function(_, value) Bool(value) end,
    },
    Backdrop = {
        centerColor = function(control, value) control:SetCenterColor(Hex(value)) end,
        edgeColor = function(control, value) control:SetEdgeColor(Hex(value)) end,
        layer = function(_, value) assert(value == "CONTROLS") end,
        mouseEnabled = function() error("a Backdrop is below the window, which gets its clicks") end,
    },
    Label = {
        text = function(control, value) control:SetText(value) end,
        font = function(control, value) control:SetFont(value) end,
        color = function(control, value) control:SetColor(Hex(value)) end,
        horizontalAlignment = function(control, value) control:SetHorizontalAlignment(assert(ALIGNMENTS[value])) end,
        verticalAlignment = function(_, value) assert(value == "CENTER") end,
        wrapMode = function(_, value) assert(value == "ELLIPSIS") end,
        maxLineCount = function(control, value) control:SetMaxLineCount(Number(value)) end,
    },
    Texture = {
        textureFile = function(control, value) control:SetTexture(value) end,
    },
    EditBox = {
        font = function(control, value) control:SetFont(value) end,
        defaultText = function(control, value) control:SetDefaultText(value) end,
        maxInputCharacters = function(_, value) Number(value) end,
        selectAllOnFocus = function(_, value) Bool(value) end,
    },
}
local ENTITIES = { lt = "<", gt = ">", amp = "&", quot = '"' }

-- A file as { tag, attributes, line, children }.
local function ParseXml(path)
    local file = assert(io.open(path, "rb"))
    local text = file:read("*a"):gsub("<!%-%-.-%-%->", function(comment) return (comment:gsub("[^\n]", "")) end)
    file:close()
    local root, line, position = { children = {} }, 1, 1
    local open = { root }
    while true do
        local first, last, closing, tag, inner, single = text:find("<(/?)(%w+)([^<>]-)(/?)>", position)
        local between = text:sub(position, (first or 0) - 1)
        assert(not between:find("%S"), path .. ":" .. line .. ": text between the tags")
        if not first then break end
        line = line + select(2, between:gsub("\n", ""))
        if closing == "/" then
            local closed = table.remove(open)
            assert(closed.tag == tag, path .. ":" .. line .. ": </" .. tag .. "> closes <" .. tostring(closed.tag) .. ">")
        else
            local node = { tag = tag, attributes = {}, children = {}, line = path .. ":" .. line }
            local rest = inner:gsub('%s+([%w]+)="([^"]*)"', function(name, value)
                assert(node.attributes[name] == nil, node.line .. ": " .. name .. " twice")
                node.attributes[name] = value:gsub("&(%w+);", ENTITIES)
                return ""
            end)
            assert(not rest:find("%S"), node.line .. ": can't read " .. rest)
            table.insert(open[#open].children, node)
            if single == "" then open[#open + 1] = node end
        end
        line = line + select(2, text:sub(first, last):gsub("\n", ""))
        position = last + 1
    end
    assert(#open == 1, path .. ": <" .. tostring(open[#open].tag) .. "> isn't closed")
    return root.children
end

local MakeControl

-- Gives a control what a node says: attributes, size and children. Anchors in the node replace those of the
-- template it came from.
local function Apply(control, node)
    local own = ATTRIBUTES[node.tag] or {}
    for name, value in pairs(node.attributes) do
        local Set = assert(own[name] or ATTRIBUTES[""][name], node.line .. ": " .. node.tag .. " has no " .. name)
        Set(control, value)
    end
    local hasAnchors = false
    for _, part in ipairs(node.children) do
        local attributes = part.attributes
        if part.tag == "Dimensions" then
            if attributes.x then control.width = Number(attributes.x) end
            if attributes.y then control.height = Number(attributes.y) end
        elseif part.tag == "Anchor" or part.tag == "AnchorFill" then
            if not hasAnchors then control:ClearAnchors() end
            hasAnchors = true
            if part.tag == "AnchorFill" then
                control:SetAnchorFill(control.parent)
            else
                local target = control.parent
                if attributes.relativeTo then
                    local name = attributes.relativeTo:gsub("%$%(parent%)", control.parent.controlName or "")
                    target = name == "GuiRoot" and GuiRoot or rawget(_G, name)
                    assert(target, part.line .. ": there's no " .. name .. " yet")
                end
                local point = Point(attributes.point)
                control:SetAnchor(point, target, attributes.relativePoint and Point(attributes.relativePoint) or point,
                    Number(attributes.offsetX), Number(attributes.offsetY))
            end
        elseif part.tag == "HitInsets" then
            control.hitInsets = { Number(attributes.left), Number(attributes.top), Number(attributes.right), Number(attributes.bottom) }
        elseif part.tag == "Edge" then
            assert(node.tag == "Backdrop", part.line .. ": only for a Backdrop")
            control.edgeSize = Number(attributes.edgeSize)
        elseif part.tag == "Controls" then
            for _, child in ipairs(part.children) do MakeControl(child, control) end
        else
            error(part.line .. ": unknown part " .. part.tag)
        end
    end
end

-- The control's type, the game's template it's made from if any, and our templates, the most basic one first.
local function GetTemplates(node)
    local templates, gameTemplate = { node }, nil
    while templates[1].attributes.inherits do
        local current = templates[1]
        local name = current.attributes.inherits
        if GAME_TEMPLATES[name] then
            assert(GAME_TEMPLATES[name] == current.tag, current.line .. ": " .. name .. " isn't a " .. current.tag)
            gameTemplate = name
            break
        end
        local template = assert(Game.templates[name], current.line .. ": no template " .. name)
        assert(template.tag == current.tag, current.line .. ": " .. name .. " isn't a " .. current.tag)
        table.insert(templates, 1, template)
    end
    return templates, gameTemplate
end

function MakeControl(node, parent, name)
    assert(CONTROL_TYPES[node.tag], node.line .. ": unknown control " .. node.tag)
    name = name or assert(node.attributes.name, node.line .. ": a control without a name")
    name = name:gsub("%$%(parent%)", parent.controlName or "")
    local templates, gameTemplate = GetTemplates(node)
    local control = Game.NewControl(name, parent, CONTROL_TYPES[node.tag])
    control.template = gameTemplate
    if gameTemplate == "ZO_ComboBox" then
        control.comboBox = setmetatable({ control = control, items = {} }, ComboBox)
    elseif gameTemplate == "ZO_ScrollList" then
        control.types, control.data, control.rows = {}, {}, {}
    end
    for _, template in ipairs(templates) do Apply(control, template) end
    return control
end

function Game.LoadXml(path)
    for _, root in ipairs(ParseXml(path)) do
        assert(root.tag == "GuiXml", path .. ": starts with " .. root.tag)
        for _, part in ipairs(root.children) do
            if part.tag == "Font" then
                Game.fonts[part.attributes.name] = part.attributes.font
                _G[part.attributes.name] = { font = part.attributes.font }
            else
                assert(part.tag == "Controls", part.line .. ": unknown part " .. part.tag)
                for _, node in ipairs(part.children) do
                    local name = node.attributes.name
                    assert(node.attributes.virtual == "true", node.line .. ": would be made at login")
                    assert(not Game.templates[name], node.line .. ": two templates named " .. name)
                    GetTemplates(node) -- a template has to come after what it's based on
                    Game.templates[name] = node
                end
            end
        end
    end
end

-- What takes the mouse in a control, itself included: { control, left, top, right, bottom }, the innermost first.
function Game.GetMouseAreas(control, areas)
    areas = areas or {}
    if control.hidden then return areas end
    for i = #control.children, 1, -1 do Game.GetMouseAreas(control.children[i], areas) end
    if control.mouseEnabled then
        local left, top, right, bottom = control:GetRect()
        local insets = control.hitInsets or { 0, 0, 0, 0 }
        areas[#areas + 1] = { control, left + insets[1], top + insets[2], right + insets[3], bottom + insets[4] }
    end
    return areas
end

function CreateControlFromVirtual(name, parent, template, suffix)
    return MakeControl(assert(Game.templates[template], "no template " .. tostring(template)), parent, name .. (suffix or ""))
end

function ZO_ScrollList_AddDataType(list, id, template, height, setup, hide)
    list.types[id] = { template = template, height = height, setup = setup, hide = hide }
end
function ZO_ScrollList_Clear(list) list.data = {} end
function ZO_ScrollList_GetDataList(list) return list.data end
function ZO_ScrollList_CreateDataEntry(id, data)
    local entry = { typeId = id, data = data }
    data.dataEntry = entry
    return entry
end
function ZO_ScrollList_RefreshVisible(list)
    for _, row in ipairs(list.rows) do
        if not row.hidden then list.types[row.typeId].setup(row, row.dataEntry.data) end
    end
end
function ZO_ScrollList_Commit(list)
    local height, top = list:GetHeight(), 0
    assert(height > 0, "list without a height")
    local free = {} -- [type] = rows to use again
    for _, row in ipairs(list.rows) do
        if not row.hidden then
            row.hidden = true
            list.types[row.typeId].hide(row, row.dataEntry.data)
        end
        free[row.typeId] = free[row.typeId] or {}
        table.insert(free[row.typeId], row)
    end
    for _, entry in ipairs(list.data) do
        local info = assert(list.types[entry.typeId], "no such type of row")
        if top + info.height > height then break end
        local row = table.remove(free[entry.typeId] or {}, 1)
        if not row then
            row = CreateControlFromVirtual(string.format("%s%dRow%d", list.controlName, entry.typeId, #list.rows + 1), list,
                info.template)
            row.typeId = entry.typeId
            table.insert(list.rows, row)
        end
        row:ClearAnchors()
        row:SetAnchor(TOPLEFT, list, TOPLEFT, 0, top)
        row:SetAnchor(TOPRIGHT, list, TOPRIGHT, -16, top)
        top = top + info.height
        row.hidden, row.dataEntry = false, entry
        info.setup(row, entry.data)
    end
end
function ZO_ScrollList_ResetToTop() end

SPACE_INTERFACE = 1
-- About as wide as the bold font of the store window.
function GetStringWidthScaled(font, text, scale)
    assert(font and not text:find("|", 1, true), "measured without a font or with its color")
    return #text * 8 * scale
end

function InitializeTooltip(tooltip, owner, point, x, _, ownerPoint)
    tooltip.shown, tooltip.anchor = true, { owner, point, x, ownerPoint }
end
function SetTooltipText(tooltip, text) tooltip.text = text end
function ClearTooltip(tooltip) tooltip.shown = false end
InformationTooltip = {}
ItemTooltip = { SetLink = function(self, link) self.link = link end,
    SetBagItem = function(self, bagId, slotIndex) self.link = Game.bags[bagId][slotIndex].link end,
    HideComparativeTooltips = function(self) self.compared = false end,
    ShowComparativeTooltips = function(self) self.compared = true end }
ComparativeTooltip1, ComparativeTooltip2 = {}, {}
function ZO_PlayShowAnimationOnComparisonTooltip() end
function ZO_PlayHideAnimationOnComparisonTooltip() end
function ZO_Tooltips_SetupDynamicTooltipAnchors(_, _, _, _, isPlaceKept) assert(isPlaceKept) end
function ClearMenu() Game.menu = {} end
function AddMenuItem(text, callback) table.insert(Game.menu, { text, callback }) end
function ShowMenu() end
function Game.Choose(text)
    for _, entry in ipairs(Game.menu) do if entry[1] == text then entry[2]() return end end
    error("no menu entry " .. text)
end
function ZO_LinkHandler_InsertLink(link) Game.inserted = link end
function ZO_LinkHandler_CreateDisplayNameLink(name) return name end

local dialogs = {}
function ZO_Dialogs_RegisterCustomDialog(name, info) dialogs[name] = info end
function ZO_Dialogs_ShowDialog(name, data, texts)
    Game.dialog = { info = dialogs[name], data = data, text = texts.mainTextParams[1], edit = texts.initialEditText }
end
function ZO_Dialogs_GetEditBoxText(dialog) return dialog.edit end
function Game.AnswerDialog(i, text)
    local dialog = assert(Game.dialog, "no dialog")
    Game.dialog = nil
    dialog.edit = text or dialog.edit
    if dialog.info.buttons[i].callback then dialog.info.buttons[i].callback(dialog) end
end

KEYBIND_STRIP = { AddKeybindButtonGroup = function(_, group) Game.keybinds = group end,
    RemoveKeybindButtonGroup = function() Game.keybinds = nil end, UpdateKeybindButtonGroup = function(_, group)
        for _, entry in ipairs(group) do
            if not entry.visible or entry.visible() then
                local name = type(entry.name) == "function" and entry.name() or entry.name
                assert(type(name) == "string" and name ~= "")
            end
        end
    end }
function Game.Press(keybind)
    for _, entry in ipairs(Game.keybinds) do
        if entry.keybind == keybind and (not entry.visible or entry.visible()) then entry.callback() return true end
    end
    return false
end

local Scene = {}
Scene.__index = Scene
function Scene:AddFragment() end
function Scene:AddFragmentGroup() end
function Scene:RegisterCallback(_, callback) self.callback = callback end
function Scene:IsShowing() return self.showing == true end
function Scene:Show() self.showing = true self.callback(nil, SCENE_SHOWING) Game.window():SetHidden(false) end
function Scene:Hide()
    self.showing = false
    self.callback(nil, SCENE_HIDING)
    if Game.preview then ITEM_PREVIEW_KEYBOARD:EndCurrentPreview() end
    self:OnSceneHidden()
end
function Scene:OnSceneHidden() EndInteraction(INTERACTION_TRADINGHOUSE) end
function Game.window() return AdvancedTrader.Store.window end
ZO_InteractScene = { OnSceneHidden = Scene.OnSceneHidden, New = function(_, _, _, info)
    return setmetatable({ info = info }, Scene)
end }
ZO_FadeSceneFragment = { New = function() return {} end }
FRAGMENT_GROUP = {}
SCENE_MANAGER = { Hide = function()
    if ESO_STORE_SYSTEM.keyboardRootScene:IsShowing() then ESO_STORE_SYSTEM.keyboardRootScene:Hide() end
end }
SCENE_MANAGER.RequestShowLeaderBaseScene = SCENE_MANAGER.Hide

-- Item preview: the part of ITEM_PREVIEW_KEYBOARD that works in a store. Game.preview: what's shown, and which look.
-- The camera belongs to the conversation; a new one starts with the store's.
function IsInteractionUsingInteractCamera() return Game.isPreviewCamera ~= Game.interaction or Game.interaction == nil end
local function Class()
    local class = {}
    class.__index = class
    function class:Subclass() return setmetatable(Class(), { __index = self }) end
    function class:New() return setmetatable({}, self) end
    return class
end
ZO_ItemPreviewType = Class()
ZO_ItemPreviewOptionsFragment = { New = function(_, options) return { options = options } end }
ZO_NormalizedPointFragment = { New = function(_, GetPoint, Run)
    return { UpdateTarget = function() Run(GetPoint()) end }
end }
function SetFrameLocalPlayerTarget(x, y) Game.previewCenter = { x, y } end
ITEM_PREVIEW_KEYBOARD = { previewTypeObjects = {} }
function ITEM_PREVIEW_KEYBOARD:SetHorizontalPaddings(left, right) Game.previewPaddings = { left, right } end
function ITEM_PREVIEW_KEYBOARD:SetDynamicFramingConsumedSpace(width) Game.previewUsedWidth = width end
function ITEM_PREVIEW_KEYBOARD:SetInteractionCameraPreviewEnabled(enabled, target, framing, options)
    assert(ESO_STORE_SYSTEM.keyboardRootScene:IsShowing() and target and framing and options)
    if enabled ~= IsInteractionUsingInteractCamera() then return end
    if enabled then
        Game.isPreviewCamera = Game.interaction
        target.UpdateTarget()
        self:SetHorizontalPaddings(options.options.paddingLeft, options.options.paddingRight)
        self:SetDynamicFramingConsumedSpace(options.options.dynamicFramingConsumedWidth)
    else
        self:EndCurrentPreview()
    end
end
function ITEM_PREVIEW_KEYBOARD:EndCurrentPreview()
    self:ClearPreviewCollection()
    Game.preview, Game.isPreviewCamera = nil, nil
end
function ITEM_PREVIEW_KEYBOARD:ClearPreviewCollection()
    if self.current then self.current:ResetStaticParameters() end
    self.current = nil
end
function ITEM_PREVIEW_KEYBOARD:SharedPreviewSetup(previewType, ...)
    self.current = self.previewTypeObjects[previewType]
    self.current:SetStaticParameters(...)
    assert(self.current:HasStaticParameters(...))
    self.current:Apply(1)
    assert(self.current:GetVariationName(self.current:GetNumVariations()) and self.current:GetNumActions(1))
end

-- Who gets Escape and the keys of other menus before the window closes.
MAIN_MENU_MANAGER = {}
function MAIN_MENU_MANAGER:HasBlockingScene() return self.name ~= nil end
function MAIN_MENU_MANAGER:GetBlockingSceneName() return self.name end
function MAIN_MENU_MANAGER:SetBlockingScene(name, callback)
    assert(self.name == nil and name)
    self.name, self.callback = name, callback
end
function MAIN_MENU_MANAGER:HasBlockingSceneNextScene() return self.next and self.next ~= "base" end
function MAIN_MENU_MANAGER:CancelBlockingSceneNextScene() self.next = nil end
function MAIN_MENU_MANAGER:ClearBlockingScene(callback)
    assert(callback == self.callback)
    local nextScene = self.next
    self.name, self.callback, self.next = nil, nil, nil
    if nextScene then SCENE_MANAGER:Hide() end
end
function Game.LeaveTo(nextScene) -- "base" with Escape
    if not MAIN_MENU_MANAGER:HasBlockingScene() then return SCENE_MANAGER:Hide() end
    MAIN_MENU_MANAGER.next = nextScene
    MAIN_MENU_MANAGER.callback()
end

ESO_STORE_SYSTEM = {}
SYSTEMS = { GetSystem = function() return ESO_STORE_SYSTEM end }
local onTalk = {}
INTERACT_WINDOW = { RegisterCallback = function(_, _, callback) table.insert(onTalk, callback) end }
function Game.OnTalk() for _, callback in ipairs(onTalk) do callback() end end
-- Game.chatter: the types of the lines in the dialog. With a store or bank open already, a line opens the other
-- one a moment later, and the first one closes.
function GetChatterOptionCount() return #Game.chatter end
function GetChatterOption(i) return "Line " .. i, Game.chatter[i] end
local function CloseOpenOne()
    if Game.interaction == INTERACTION_TRADINGHOUSE then
        Game.interaction, listed = INTERACTION_NONE, {}
        ESO_STORE_SYSTEM.keyboardObject:CloseTradingHouse()
    end
    Game.interaction = INTERACTION_NONE
end
function SelectChatterOption(i)
    table.insert(Game.log, "chose line " .. i)
    if not Game.interaction then return end
    CloseOpenOne()
    ESO_STORE_SYSTEM.keyboardRootScene.info.OnInteractionCanceled()
    if Game.isDeaf then return end
    zo_callLater(function()
        if Game.chatter[i] == CHATTER_START_BANK then
            Game.interaction = INTERACTION_BANK
            if Game.isBankQuiet then return end
            Game.Fire(EVENT_OPEN_BANK, BAG_BANK)
            Game.bankWindow = Game.bankWindow or PLAYER_INVENTORY:GetBankInventoryType() ~= nil
        else
            Game.interaction, Game.selected = INTERACTION_TRADINGHOUSE, Game.guilds[1][1]
            ESO_STORE_SYSTEM.keyboardObject:OpenTradingHouse()
            local scene = ESO_STORE_SYSTEM.keyboardRootScene
            if not scene:IsShowing() then scene:Show() end
            Game.Fire(EVENT_TRADING_HOUSE_STATUS_RECEIVED)
        end
    end, 200)
end
function EndInteraction(interactionType)
    if interactionType == INTERACTION_BANK then Game.isBankLeftOpen = false end
    if Game.interaction ~= interactionType then return end
    table.insert(Game.log, "ended " .. (interactionType == INTERACTION_BANK and "bank" or "store"))
    CloseOpenOne()
    Game.interaction = nil
end
PLAYER_INVENTORY = setmetatable({}, { __index = { GetBankInventoryType = function() return "bank" end } })
for _, name in ipairs({ "AwesomeGuildStore", "AwesomeGuildStore_Data", "AdvancedTraderSearchesVars", "AdvancedTraderData",
    "TRADING_HOUSE", "EsoTradingHub", "AutoCategory" }) do
    Game.missing[name] = true
end

-- The part of AutoCategory that other addons can ask. rules: { [item type] = { name, priority, isHidden } }.
function Game.MakeAutoCategory(rules)
    local bag = { isUngroupedHidden = false }
    local auto = { Inited = true, Enabled = true, asked = 0, collapsed = {}, saved = { bags = { bag, [4] = bag } },
        acctSaved = { appearance = { CATEGORY_OTHER_TEXT = "Others" } } }
    function auto:MatchCategoryRules(bagId, slotIndex)
        self.asked = self.asked + 1
        local rule = rules[GetItemLinkItemType(Game.bags[bagId][slotIndex].link)]
        local bagType = bagId == BAG_VIRTUAL and 4 or bagId == BAG_BACKPACK and 1 or 2
        if not rule then return false, "", 0, 0, bagType, false end
        return true, rule[1], 0, rule[2], bagType, rule[3]
    end
    function auto.IsCategoryCollapsed(bagType, name) return auto.collapsed[bagType .. name] or false end
    function auto.SetCategoryCollapsed(bagType, name, collapsed) auto.collapsed[bagType .. name] = collapsed end
    return auto
end

-- Loads the addon's files as at login. saved: what the last session saved ({ sv, searches }), or nil.
function Game.Login(saved, options)
    options = options or {}
    saved = saved or {}
    Game.events, Game.updates, Game.chat, Game.log = {}, {}, {}, {}
    Game.interaction, pending, Game.cooldown, Game.selected, listed = nil, nil, 0, nil, {}
    Game.chatter, onTalk = {}, {}
    Game.preview, Game.isPreviewCamera, ITEM_PREVIEW_KEYBOARD.previewTypeObjects = nil, nil, {}
    MAIN_MENU_MANAGER.name, MAIN_MENU_MANAGER.callback, MAIN_MENU_MANAGER.next = nil, nil, nil
    rawset(_G, "ReloadUI", function(name) table.insert(Game.log, "reload " .. name .. (IsBankOpen() and " with the bank open" or "")) end)
    for _, control in ipairs(Game.controls) do if control.controlName then rawset(_G, control.controlName, nil) end end
    Game.fonts, Game.templates = {}, {}
    Game.controls, ESO_STORE_SYSTEM.keyboardObject, ESO_STORE_SYSTEM.keyboardRootScene = {}, nil, nil
    rawset(_G, "AwesomeGuildStore", options.ags and {} or nil)
    rawset(_G, "AwesomeGuildStore_Data", options.ags)
    rawset(_G, "AdvancedTraderSearchesVars", saved.searches)
    rawset(_G, "AdvancedTraderSearches", nil)
    if not options.withoutSearchesAddon then dofile("AdvancedTraderSearches/AdvancedTraderSearches.lua") end
    dofile("AdvancedTrader.lua")
    local AT = AdvancedTrader
    AT.GetReferencePrice = function(link) local item = Game.Item(link) return item.price, 100, "suggested" end
    AT.GetPriceOfType = function(link, priceType) local item = Game.Item(link) return item[priceType] or item.price end
    AT.DescribePrice = function() return "suggested price, 100 sales" end
    -- As many lines as there can be.
    AT.GetSpreadTexts = function(link)
        if not Game.Item(link).price then return {} end
        return { { name = "Suggested", text = "3,500 to 4,500" }, { name = "Sales average", text = "3,900 (12,646 sales)" },
            { name = "Sales range", text = "1,250 to 11,500" }, { name = "Asking average", text = "5,105 (1,231 listings)" },
            { name = "Asking range", text = "2,400 to 115,000" } }
    end
    AT.GetSourceTexts = function(link)
        if not Game.Item(link).price then return {} end
        return { { name = "TTC", text = "3,640 to 4,500" }, { name = "ESO-Hub", text = "3,500 to 4,250" },
            { name = "Your guilds", text = "3,690 (43 sold)" } }
    end
    AT.RoundPrice = function(price) return math.floor(price * 100 + 0.5) / 100 end
    AT.FormatGold = function(value) return ZO_CommaDelimitNumber(zo_round(value)) end
    dofile("Deal.lua")
    for line in io.lines("AdvancedTrader.txt") do
        local path = line:match("^(store/[%w_]+%.%a+)")
        if path and path:find("%.xml$") then Game.LoadXml(path) elseif path then dofile(path) end
    end
    AT.sv = saved.sv or {}
    for key, value in pairs(AT.defaults) do
        if AT.sv[key] == nil then AT.sv[key] = type(value) == "table" and {} or value end
    end
    AT.InitializeDeals()
    AT.InitializeStore()
    Game.Fire(EVENT_PLAYER_ACTIVATED)
    return AT, AT.Store
end

-- What would be saved at logout, copied so that nothing is shared with the next login. The game can only
-- save plain values and tables without loops.
function Game.Logout()
    local function Copy(value, path)
        if type(value) ~= "table" then
            assert(type(value) ~= "function" and type(value) ~= "userdata", "can't be saved: " .. path)
            return value
        end
        assert(#path < 200, "a loop in what's saved: " .. path:sub(1, 80))
        local copy = {}
        for key, inner in pairs(value) do copy[key] = Copy(inner, path .. "." .. tostring(key)) end
        return copy
    end
    return { sv = Copy(AdvancedTrader.sv, "sv"), searches = Copy(rawget(_G, "AdvancedTraderSearchesVars"), "searches") }
end

return Game
