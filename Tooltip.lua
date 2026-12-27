-- An item's price in a few short lines on its tooltip, e.g.
--   AdvancedTrader: 720 gold
--   Stack of 200: 144,000
--
--   Suggested: 640 to 800
--   Sales average: 698 (1,646 sales)
--   Sales range: 250 to 1,500
--   Asking average: 1,105 (231 listings)
--   Asking range: 400 to 15,000
--
--   TTC: 640 to 800
--   ESO-Hub: 700 to 750
--   Your guilds: 690 (43 sold)
-- Meant to replace the blocks TTC and ESO-Hub add themselves; the setting hideOtherTooltips turns
-- those off. The first line is the one number deal ratings and listing pre-fill are based on; the second
-- block is all sources together.

local AT = AdvancedTrader

local LABEL_COLOR = "6EB5FF"
local TEXT_COLOR = "C5C29E"
local NUMBER_COLOR = "FFFFFF"

-- Said only when the price isn't based on a suggested price.
local BASIS_NOTE = { average = " (the sites' sales average)", guild = " (your guilds)", asking = " (asking prices only)" }

local function Line(labelColor, label, text)
    return string.format("|c%s%s:|r |c%s%s|r", labelColor, label, NUMBER_COLOR, text)
end

-- Lines that belong together are one text with line breaks: separate tooltip lines have a wide gap.
local function PriceText(itemLink, stackCount)
    local price, _, basis = AT.GetReferencePrice(itemLink)
    if not price then return nil end
    local note = BASIS_NOTE[basis] and string.format("|c%s%s|r", TEXT_COLOR, BASIS_NOTE[basis]) or ""
    local text = Line(LABEL_COLOR, AT.displayName, AT.FormatGold(price) .. " gold") .. note
    if stackCount and stackCount > 1 then
        text = text .. "\n" .. Line(TEXT_COLOR, "Stack of " .. stackCount, AT.FormatGold(price * stackCount))
    end
    return text
end

local function Range(low, high)
    low, high = AT.FormatGold(low), AT.FormatGold(high)
    return low == high and low or low .. " to " .. high
end

local function AddSpread(texts, name, spread, one, many)
    if not spread then return end
    local count = ""
    if spread.count > 0 then
        count = string.format(" (%s %s)", ZO_CommaDelimitNumber(spread.count), spread.count == 1 and one or many)
    end
    texts[#texts + 1] = { name = name .. " average", text = AT.FormatGold(spread.average) .. count }
    if AT.FormatGold(spread.lowest) ~= AT.FormatGold(spread.highest) then
        texts[#texts + 1] = { name = name .. " range", text = Range(spread.lowest, spread.highest) }
    end
end

-- What all sources say together, as a list of { name, text }: "Sales average", "698 (1,646 sales)". Like
-- AT.GetSourceTexts, this is also for the store window's Sell page.
function AT.GetSpreadTexts(itemLink)
    local texts = {}
    if select(3, AT.GetReferencePrice(itemLink)) == "suggested" then
        texts[1] = { name = "Suggested",
            text = Range(AT.GetPriceOfType(itemLink, "lowest"), AT.GetPriceOfType(itemLink, "highest")) }
    end
    local sold, asked = AT.GetSpreads(itemLink)
    AddSpread(texts, "Sales", sold, "sale", "sales")
    AddSpread(texts, "Asking", asked, "listing", "listings")
    return texts
end

local function JoinLines(texts)
    local lines = {}
    for i, entry in ipairs(texts) do lines[i] = Line(TEXT_COLOR, entry.name, entry.text) end
    return table.concat(lines, "\n")
end

-- For the offline test as well: the texts for the tooltip, without the control. The price, then the blocks
-- below it.
function AT.GetTooltipTexts(itemLink, stackCount)
    if not AT.sv.showTooltipPrice then return nil end
    local price = PriceText(itemLink, stackCount)
    if not price then return nil end
    local blocks = {}
    if AT.sv.showTooltipSpreads then blocks[#blocks + 1] = JoinLines(AT.GetSpreadTexts(itemLink)) end
    if AT.sv.showTooltipSources then blocks[#blocks + 1] = JoinLines(AT.GetSourceTexts(itemLink)) end
    return price, blocks
end

local function AddPriceLine(control, itemLink, stackCount)
    local price, blocks = AT.GetTooltipTexts(itemLink, stackCount)
    if not price then return end
    ZO_Tooltip_AddDivider(control)
    control:AddLine(price, "ZoFontWinH4")
    for _, text in ipairs(blocks) do
        if text ~= "" then control:AddLine(text) end
    end
end

-- The switches of TTC's and ESO-Hub's own tooltip blocks: the settings table, the names in it, and whose
-- settings they are (ESO-Hub can keep them per character).
local function GetOtherSwitches()
    local others = {}
    local ttc = TamrielTradeCentre and TamrielTradeCentre.Settings
    if ttc then
        others[#others + 1] = { owner = "TTC", settings = ttc, names = { "EnableItemToolTipPricing" } }
    end
    local hub = LibEsoHubPrices and LibEsoHubPrices.internal
    if hub and hub.sv then
        local perCharacter = hub.svChar and hub.svChar.accountWide == false
        others[#others + 1] = { owner = perCharacter and "ESO-Hub " .. GetCurrentCharacterId() or "ESO-Hub",
            settings = hub.sv, names = { "showListingsTooltip", "showSalesTooltip" } }
    end
    return others
end

-- Turns the other addons' tooltips off in their own saved settings, so that they don't look prices up
-- for nothing. What was turned off here is remembered, and only that is turned on again. Runs at every
-- login, for addons installed later and for settings kept per character.
function AT.UpdateOtherTooltips()
    local hide = AT.sv.hideOtherTooltips and AT.sv.showTooltipPrice
    local turnedOff = AT.sv.otherTooltipsTurnedOff
    for _, other in ipairs(GetOtherSwitches()) do
        for _, name in ipairs(other.names) do
            local key = other.owner .. " " .. name
            if hide and other.settings[name] then
                other.settings[name] = false
                turnedOff[key] = true
            elseif not hide and turnedOff[key] then
                other.settings[name] = true
                turnedOff[key] = nil
            end
        end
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
    AT.UpdateOtherTooltips() -- both have loaded by now, being optional dependencies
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
    ZO_PostHook(ItemTooltip, "SetTradeItem", function(control, who, tradeIndex)
        AddPriceLine(control, GetTradeItemLink(who, tradeIndex))
    end)
    ZO_PostHook(ItemTooltip, "SetQuestReward", function(control, rewardIndex)
        AddPriceLine(control, GetQuestRewardItemLink(rewardIndex))
    end)
    ZO_PostHook(ItemTooltip, "SetStoreItem", function(control, entryIndex)
        AddPriceLine(control, GetStoreItemLink(entryIndex))
    end)
    ZO_PostHook(ItemTooltip, "SetBuybackItem", function(control, entryIndex)
        AddPriceLine(control, GetBuybackItemLink(entryIndex))
    end)
    ZO_PostHook(ItemTooltip, "SetLink", function(control, itemLink)
        AddPriceLine(control, itemLink, AT.tooltipStackCount) -- set by our store window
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
