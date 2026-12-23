-- Everything about an item's price in two lines on its tooltip, e.g.
--   AdvancedTrader: 720 gold, stack of 200: 144,000
--   TTC 640 to 800, ESO-Hub 700 to 750, your guilds 690 (43 sold)
-- Meant to replace the blocks TTC and ESO-Hub add themselves, which can be turned off in their
-- settings. The first line is the one number
-- deal ratings and listing pre-fill are based on.

local AT = AdvancedTrader

local LABEL_COLOR = "6EB5FF"
local TEXT_COLOR = "C5C29E"
local SOURCE_COLOR = "8F8D77"

-- Said only when the price isn't based on a suggested price.
local BASIS_NOTE = { average = " (sales average)", guild = " (your guilds)", asking = " (asking prices only)" }

local function PriceLine(itemLink, stackCount)
    if not AT.sv.showTooltipPrice then return nil end
    local price, _, basis = AT.GetReferencePrice(itemLink)
    if not price then return nil end
    local text = string.format("%s gold%s", AT.FormatGold(price), BASIS_NOTE[basis] or "")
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
    if AT.sv.showTooltipSources then
        control:AddLine(string.format("|c%s%s|r", SOURCE_COLOR, AT.DescribeSources(itemLink)))
    end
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
