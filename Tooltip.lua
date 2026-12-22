-- One line on item tooltips with the blended price AdvancedTrader uses, e.g.
--   AdvancedTrader: 28.02 gold (14,883 sales)
--   AdvancedTrader: 28.02 gold (14,883 sales), stack of 200: 5,604
-- TTC's and ESO-Hub's own tooltips still show their separate averages; this is the one number
-- deal ratings and listing pre-fill are based on.

local AT = AdvancedTrader

local LABEL_COLOR = "6EB5FF"
local TEXT_COLOR = "C5C29E"

local function PriceLine(itemLink, stackCount)
    if not AT.sv.showTooltipPrice then return nil end
    local price, count, basis = AT.GetReferencePrice(itemLink)
    if not price then return nil end
    local text = string.format("%s gold (%s %s)", AT.FormatGold(price), ZO_CommaDelimitNumber(count), basis)
    if stackCount and stackCount > 1 then
        text = string.format("%s, stack of %d: %s", text, stackCount, AT.FormatGold(price * stackCount))
    end
    return string.format("|c%s%s:|r |c%s%s|r", LABEL_COLOR, AT.displayName, TEXT_COLOR, text)
end

local function AddPriceLine(control, itemLink, stackCount)
    local line = PriceLine(itemLink, stackCount)
    if not line then return end
    ZO_Tooltip_AddDivider(control)
    control:AddLine(line)
end

local function HookTradingHouse()
    ZO_PostHook(ItemTooltip, "SetTradingHouseItem", function(control, index)
        local _, _, _, stackCount = GetTradingHouseSearchResultItemInfo(index)
        AddPriceLine(control, GetTradingHouseSearchResultItemLink(index), stackCount)
    end)
    ZO_PostHook(ItemTooltip, "SetTradingHouseListing", function(control, index)
        local _, _, _, stackCount = GetTradingHouseListingItemInfo(index)
        AddPriceLine(control, GetTradingHouseListingItemLink(index), stackCount)
    end)
end

function AT.InitializeTooltips()
    ZO_PostHook(ItemTooltip, "SetBagItem", function(control, bagId, slotIndex)
        AddPriceLine(control, GetItemLink(bagId, slotIndex), GetSlotStackSize(bagId, slotIndex))
    end)
    ZO_PostHook(ItemTooltip, "SetWornItem", function(control, slotIndex, bagId)
        AddPriceLine(control, GetItemLink(bagId or BAG_WORN, slotIndex))
    end)
    ZO_PostHook(ItemTooltip, "SetLootItem", function(control, lootId)
        AddPriceLine(control, GetLootItemLink(lootId))
    end)
    ZO_PostHook(ItemTooltip, "SetAttachedMailItem", function(control, mailId, attachmentIndex)
        local _, stackCount = GetAttachedItemInfo(mailId, attachmentIndex)
        AddPriceLine(control, GetAttachedItemLink(mailId, attachmentIndex), stackCount)
    end)
    ZO_PostHook(ItemTooltip, "SetStoreItem", function(control, entryIndex)
        AddPriceLine(control, GetStoreItemLink(entryIndex))
    end)
    ZO_PostHook(ItemTooltip, "SetBuybackItem", function(control, entryIndex)
        AddPriceLine(control, GetBuybackItemLink(entryIndex))
    end)
    ZO_PostHook(ItemTooltip, "SetLink", function(control, itemLink)
        AddPriceLine(control, itemLink)
    end)
    ZO_PostHook(PopupTooltip, "SetLink", function(control, itemLink)
        AddPriceLine(control, itemLink)
    end)
    -- AwesomeGuildStore replaces the guild store tooltip during its own setup, which would drop a
    -- hook installed earlier.
    if AwesomeGuildStore and AwesomeGuildStore.callback and AwesomeGuildStore.callback.AFTER_INITIAL_SETUP then
        AwesomeGuildStore:RegisterCallback(AwesomeGuildStore.callback.AFTER_INITIAL_SETUP, HookTradingHouse)
    else
        HookTradingHouse()
    end
end
