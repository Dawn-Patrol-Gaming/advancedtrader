-- What the Sell page's list is filtered and grouped by: the game's own item categories, as in the inventory,
-- and AutoCategory's categories when that addon is there.

local AT = AdvancedTrader
local Store = AT.Store

-- The game's categories ------------------------------------------------------------------------------

-- In the order of the inventory's tabs. Left out: quest items and junk, which are never offered.
local CATEGORIES = {
    [BAG_BACKPACK] = {
        ITEM_TYPE_DISPLAY_CATEGORY_ALL, ITEM_TYPE_DISPLAY_CATEGORY_WEAPONS, ITEM_TYPE_DISPLAY_CATEGORY_ARMOR,
        ITEM_TYPE_DISPLAY_CATEGORY_JEWELRY, ITEM_TYPE_DISPLAY_CATEGORY_CONSUMABLE, ITEM_TYPE_DISPLAY_CATEGORY_CRAFTING,
        ITEM_TYPE_DISPLAY_CATEGORY_FURNISHING, ITEM_TYPE_DISPLAY_CATEGORY_COMPANION,
        ITEM_TYPE_DISPLAY_CATEGORY_MISCELLANEOUS,
    },
    [BAG_VIRTUAL] = {
        ITEM_TYPE_DISPLAY_CATEGORY_ALL, ITEM_TYPE_DISPLAY_CATEGORY_BLACKSMITHING, ITEM_TYPE_DISPLAY_CATEGORY_CLOTHING,
        ITEM_TYPE_DISPLAY_CATEGORY_WOODWORKING, ITEM_TYPE_DISPLAY_CATEGORY_JEWELRYCRAFTING,
        ITEM_TYPE_DISPLAY_CATEGORY_ALCHEMY, ITEM_TYPE_DISPLAY_CATEGORY_ENCHANTING,
        ITEM_TYPE_DISPLAY_CATEGORY_PROVISIONING, ITEM_TYPE_DISPLAY_CATEGORY_STYLE_MATERIAL,
        ITEM_TYPE_DISPLAY_CATEGORY_TRAIT_ITEM, ITEM_TYPE_DISPLAY_CATEGORY_MISCELLANEOUS,
    },
}

CATEGORIES[BAG_BANK] = CATEGORIES[BAG_BACKPACK]

local function MakeChoice(info)
    return { value = info.filterType, name = info.filterString, icons = info.icons }
end

-- The categories of a bag as { { value, name, icons }, ... }. The first one is everything.
function Store.GetItemCategories(bagId)
    local choices = {}
    for i, category in ipairs(CATEGORIES[bagId]) do
        choices[i] = MakeChoice(ZO_ItemFilterUtils.GetItemTypeDisplayCategoryFilterDisplayInfo(category))
    end
    return choices
end

-- The types within a category, in the same form. The first one is the whole category.
function Store.GetItemTypes(category)
    local choices = {}
    for i, itemType in ipairs(ZO_ItemFilterUtils.GetSubCategoryTypesByDisplayCategoryType(category)) do
        choices[i] = MakeChoice(ZO_ItemFilterUtils.GetSearchFilterData(category, itemType))
    end
    return choices
end

function Store.IsInCategory(bagId, slotIndex, category, itemType)
    if category == ITEM_TYPE_DISPLAY_CATEGORY_ALL then return true end
    -- What the game's function looks at in the inventory's own data.
    local slot = {
        bagId = bagId, slotIndex = slotIndex, filterData = { GetItemFilterTypeInfo(bagId, slotIndex) },
        actorCategory = GetItemActorCategory(bagId, slotIndex),
    }
    return ZO_ItemFilterUtils.IsSlotInItemTypeDisplayCategoryAndSubcategory(slot, category, itemType)
end

-- AutoCategory's categories --------------------------------------------------------------------------
--
-- AutoCategory only changes the game's own lists, but tells other addons what category an item is in. Names,
-- order, what's hidden and what's collapsed are the same as in the bag.

local itemGroups = {} -- [item id] = { link, name, order, bagType, isHidden }

-- After something changed in the bag, or maybe in AutoCategory's settings.
function Store.ForgetItemGroups()
    itemGroups = {}
end

local function FindItemGroup(item)
    local isMatch, name, _, priority, bagType, isHidden = AutoCategory:MatchCategoryRules(item.bagId, item.slotIndex)
    if isMatch then
        return { link = item.link, name = name, order = 1000 - priority, bagType = bagType, isHidden = isHidden }
    end
    local bag = AutoCategory.saved.bags[bagType]
    return {
        link = item.link, name = AutoCategory.acctSaved.appearance["CATEGORY_OTHER_TEXT"], order = 9999, bagType = bagType,
        isHidden = bag and bag.isUngroupedHidden,
    }
end

local function GetItemGroup(item)
    local group = itemGroups[item.id]
    if not group or group.link ~= item.link then
        group = FindItemGroup(item)
        itemGroups[item.id] = group
    end
    return group
end

-- Puts items, which are sorted already, below headings: { isHeading, name, count, isCollapsed, canCollapse, ... }.
-- Returns the rows to show, and the items among them. Without AutoCategory, or when it's switched off, those are
-- just the items. openAll: also show what's in collapsed groups.
function Store.GroupItems(items, openAll)
    if not AutoCategory or not AutoCategory.Inited or not AutoCategory.Enabled then return items, items end
    local headings, byName = {}, {}
    for _, item in ipairs(items) do
        local group = GetItemGroup(item)
        if not group.isHidden then
            local heading = byName[group.name]
            if not heading then
                heading = {
                    isHeading = true, name = group.name, order = group.order, bagType = group.bagType, items = {},
                    canCollapse = not openAll,
                    isCollapsed = not openAll and AutoCategory.IsCategoryCollapsed(group.bagType, group.name),
                }
                headings[#headings + 1], byName[group.name] = heading, heading
            end
            table.insert(heading.items, item)
        end
    end
    table.sort(headings, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.name < b.name
    end)
    local rows, shown = {}, {}
    for _, heading in ipairs(headings) do
        rows[#rows + 1] = heading
        heading.count = #heading.items
        for _, item in ipairs(heading.isCollapsed and {} or heading.items) do
            rows[#rows + 1], shown[#shown + 1] = item, item
        end
    end
    return rows, shown
end

function Store.ToggleItemGroup(heading)
    if not heading.canCollapse then return end
    AutoCategory.SetCategoryCollapsed(heading.bagType, heading.name, not heading.isCollapsed)
end
