-- The Value column of the inventory lists: what the whole stack should bring at a guild trader instead
-- of what a merchant pays, as Master Merchant used to show it. Backpack, bank, house banks, guild bank,
-- craft bag and the deconstruction lists.
--
-- By default it counts the lowest price, not the average one of the tooltip: the difference adds up
-- over a stack, and this is the amount one can rely on.
--
-- The game shows and sorts the column by one number per slot, stackSellPrice, so that is all that
-- changes. The price per unit, sellPrice, stays the merchant's in the shared slot data, because other
-- addons read it. Bound and stolen items can only go to a merchant or fence, so they keep that value in
-- the usual colour. So do items without a price.

local AT = AdvancedTrader

local VALUE_COLOR = "EEEE33" -- the colour Master Merchant used

local valueOptions -- currency options of the game's own rows, in our colour

-- Items that can be traded within the group for a while are bound to everybody else.
local function CanBeListed(bagId, slotIndex)
    return not (IsItemBound(bagId, slotIndex) or IsItemBoPAndTradeable(bagId, slotIndex) or IsItemStolen(bagId, slotIndex))
end

-- Whole gold for the stack, or nil when the merchant's value should stay.
function AT.GetInventoryValue(bagId, slotIndex, stackCount)
    if not AT.sv.showInventoryPrice or not CanBeListed(bagId, slotIndex) then return nil end
    local price = AT.GetPriceOfType(GetItemLink(bagId, slotIndex), AT.sv.inventoryPriceType)
    if not price then return nil end
    return zo_max(1, zo_round(price * stackCount))
end

-- Runs before the game rebuilds and sorts the list with this slot. The game has just put the
-- merchant's value back, so nothing has to be undone when there's no price.
local function OnSlotUpdated(_, bagCache, bagId, slotIndex)
    local slot = bagCache and bagCache[slotIndex]
    if not slot or not slot.stackCount then return end
    local value = AT.GetInventoryValue(bagId, slotIndex, slot.stackCount)
    slot.advancedTraderValue = value
    if value then slot.stackSellPrice = value end
end

-- Crafting lists have data of their own and show sellPrice times stackCount.
local function OnCraftingItemAdded(_, bagId, slotIndex, totalStack, _, data)
    local entry = data and data[#data]
    local item = entry and entry.data
    if not item or item.bagId ~= bagId or item.slotIndex ~= slotIndex then return end
    local value = AT.GetInventoryValue(bagId, slotIndex, totalStack)
    if not value then return end
    item.advancedTraderValue = value
    item.stackSellPrice = value
    item.sellPrice = value / totalStack
end

local function ColorRow(rowControl, slot)
    if not slot or not slot.advancedTraderValue or slot.advancedTraderValue ~= slot.stackSellPrice then return end
    local valueControl = rowControl:GetNamedChild("SellPriceText")
    if valueControl then
        ZO_CurrencyControl_SetSimpleCurrency(valueControl, CURT_MONEY, slot.stackSellPrice, valueOptions)
    end
end

local function HookRows(list)
    local rowType = list and list.dataTypes and list.dataTypes[1]
    if rowType and rowType.setupCallback then SecurePostHook(rowType, "setupCallback", ColorRow) end
end

-- After a change of the settings: has the game fill all slots again.
function AT.RefreshInventoryValues()
    SHARED_INVENTORY.refresh:RefreshAll("inventory")
    SHARED_INVENTORY.refresh:UpdateRefreshGroups()
end

-- The game fills all slots again after every loading screen, so slots from before this don't matter.
function AT.InitializeInventory()
    valueOptions = {
        showTooltips = false,
        font = "ZoFontGameShadow",
        iconSide = RIGHT,
        color = ZO_ColorDef:New(VALUE_COLOR),
    }
    SecurePostHook(SHARED_INVENTORY, "HandleSlotCreationOrUpdate", OnSlotUpdated)
    for _, inventory in pairs(PLAYER_INVENTORY.inventories) do
        HookRows(inventory.listView)
    end
    for _, station in pairs({ SMITHING, UNIVERSAL_DECONSTRUCTION }) do
        local inventory = station.deconstructionPanel and station.deconstructionPanel.inventory
        if inventory then
            SecurePostHook(inventory, "AddItemData", OnCraftingItemAdded)
            HookRows(inventory.list)
        end
    end
end
