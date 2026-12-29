-- Offline test of Inventory.lua and of turning off other addons' tooltips (Tooltip.lua), with stand-ins for
-- the game's inventory, TTC and ESO-Hub:
--   luajit scripts/test_inventory.lua          (from the repo root)

local failures = 0
local function Check(what, got, want)
    if got ~= want then failures = failures + 1 end
    print(string.format("%s  %s%s", got == want and "ok  " or "FAIL", what,
        got == want and "" or string.format(" (got %s, expected %s)", tostring(got), tostring(want))))
end

-- The game ---------------------------------------------------------------------------------------
local function Hook(object, name, hook, before)
    local original = object[name]
    object[name] = function(...)
        if before then
            if hook(...) then return end
            return original(...)
        end
        original(...)
        hook(...)
    end
end
function SecurePostHook(object, name, hook) Hook(object, name, hook) end
function ZO_PostHook(object, name, hook) Hook(object, name, hook) end
function ZO_PreHook(object, name, hook) Hook(object, name, hook, true) end
function zo_round(value) return math.floor(value + 0.5) end
zo_max = math.max
RIGHT, CURT_MONEY = 1, 1
ZO_ColorDef = { New = function(_, hex) return hex end }
function ZO_CurrencyControl_SetSimpleCurrency(control, _, amount, options) control.text = options.color .. " " .. amount end

-- bag 1: slot 0 a stack with a price, 1 without, 2 stolen, 3 a single very cheap one, 5 bound, 6 tradeable
-- in the group only
local items = { [0] = { "priced", 200, 3 }, { "unknown", 2, 52 }, { "priced", 1, 40, "stolen" }, { "cheap", 1, 0 },
    [5] = { "priced", 1, 52, "bound" }, [6] = { "priced", 1, 53, "group" } }
function IsItemStolen(_, slotIndex) return items[slotIndex][4] == "stolen" end
function IsItemBound(_, slotIndex) return items[slotIndex][4] == "bound" end
function IsItemBoPAndTradeable(_, slotIndex) return items[slotIndex][4] == "group" end
function GetItemLink(_, slotIndex) return items[slotIndex][1] end

local function NewList(shownValue)
    return { dataTypes = { { setupCallback = function(row, slot) row.price.text = "FFFFFF " .. shownValue(slot) end } } }
end
local backpack = NewList(function(slot) return slot.stackSellPrice end)
local deconstruction = NewList(function(slot) return slot.sellPrice * slot.stackCount end)
PLAYER_INVENTORY = { inventories = { { listView = backpack }, { } } } -- quest items have no list like this
local bagCache, refreshed = {}, 0
local function Nothing() end
SHARED_INVENTORY = {
    HandleSlotCreationOrUpdate = function(_, cache, _, slotIndex)
        local item = items[slotIndex]
        cache[slotIndex] = cache[slotIndex] or {}
        local slot = item and cache[slotIndex] or nil
        cache[slotIndex] = slot
        if slot then slot.stackCount, slot.sellPrice, slot.stackSellPrice = item[2], item[3], item[2] * item[3] end
    end,
    refresh = { RefreshAll = function() refreshed = refreshed + 1 end },
}
local crafting = { list = deconstruction, AddItemData = function(_, bagId, slotIndex, totalStack, _, data)
    local item = items[slotIndex]
    data[#data + 1] = { data = { bagId = bagId, slotIndex = slotIndex, stackCount = totalStack, sellPrice = item[3],
        stackSellPrice = totalStack * item[3] } }
end }
SMITHING = { deconstructionPanel = { inventory = crafting } }
UNIVERSAL_DECONSTRUCTION = {}

-- The addon --------------------------------------------------------------------------------------
local prices = { priced = { lowest = 722.5, average = 750, highest = 800 }, cheap = { lowest = 0.2 } }
AdvancedTrader = {
    sv = { showInventoryPrice = true, inventoryPriceType = "lowest", showTooltipPrice = true, hideOtherTooltips = false },
    GetPriceOfType = function(link, priceType) return prices[link] and prices[link][priceType] end,
}
local AT = AdvancedTrader
assert(loadfile("Inventory.lua"))()
AT.InitializeInventory()

local function Update()
    for slotIndex = 0, 6 do SHARED_INVENTORY:HandleSlotCreationOrUpdate(bagCache, 1, slotIndex, false, true) end
end
local function Row(list, slot)
    local price = {}
    -- As in the game: SellPrice is only the frame around the label, and setting a price on it is an error.
    local children = { SellPriceText = price, SellPrice = setmetatable({}, { __newindex = function() error("not a label") end }) }
    list.dataTypes[1].setupCallback({ price = price, GetNamedChild = function(_, name) return children[name] end }, slot)
    return price.text
end

Update()
Check("stack with a price", bagCache[0].stackSellPrice, 144500)
Check("  the merchant's price per unit stays", bagCache[0].sellPrice, 3)
Check("  row in our colour", Row(backpack, bagCache[0]), "EEEE33 144500")
Check("no price: the merchant's value", Row(backpack, bagCache[1]), "FFFFFF 104")
Check("stolen: the merchant's value", Row(backpack, bagCache[2]), "FFFFFF 40")
Check("bound: the merchant's value", Row(backpack, bagCache[5]), "FFFFFF 52")
Check("tradeable in the group only: the merchant's value", Row(backpack, bagCache[6]), "FFFFFF 53")
Check("never below 1 gold", bagCache[3].stackSellPrice, 1)
Check("empty slot", bagCache[4], nil)
items[0] = { "unknown", 5, 10 }
Update()
Check("another item in the slot", Row(backpack, bagCache[0]), "FFFFFF 50")
items[0] = { "priced", 200, 3 }

items[5][4] = nil
Update()
Check("not bound: the trader price", Row(backpack, bagCache[5]), "EEEE33 723")
items[5][4] = "bound"
Update()
Check("  bound by equipping it: the merchant's value again", Row(backpack, bagCache[5]), "FFFFFF 52")

local data = {}
crafting:AddItemData(1, 0, 200, 1, data)
crafting:AddItemData(1, 1, 2, 1, data)
Check("deconstruction list", Row(deconstruction, data[1].data), "EEEE33 144500")
Check("  no price", Row(deconstruction, data[2].data), "FFFFFF 104")
local withoutColor = data[1].data
Check("  same value before colouring", withoutColor.sellPrice * withoutColor.stackCount, 144500)

-- Through the settings panel, with a stand-in for LibAddonMenu.
local options = {}
LibAddonMenu2 = {
    RegisterAddonPanel = Nothing,
    RegisterOptionControls = function(_, _, controls)
        for _, control in ipairs(controls) do if control.name then options[control.name] = control end end
    end,
}
SLASH_COMMANDS, AT.name, AT.defaults, AT.FormatGold = {}, "AdvancedTrader", {}, tostring
SHARED_INVENTORY.refresh.UpdateRefreshGroups = Update
AT.Store = {} -- its own test is test_store.lua
assert(loadfile("Settings.lua"))()
AT.InitializeSettings()
local onOff, unitPrice = options["Guild trader price in the Value column"], options["Unit price for the Value column"]
Check("settings: lowest at first", unitPrice.getFunc(), "lowest")
Check("  as many values as choices", #unitPrice.choices, #unitPrice.choicesValues)
unitPrice.setFunc("average")
Check("  average", Row(backpack, bagCache[0]), "EEEE33 150000")
unitPrice.setFunc("highest")
Check("  highest", Row(backpack, bagCache[0]), "EEEE33 160000")
Check("  bound: still the merchant's value", Row(backpack, bagCache[5]), "FFFFFF 52")
Check("  lists refreshed each time", refreshed, 2)
onOff.setFunc(false)
Check("switched off", Row(backpack, bagCache[0]), "FFFFFF 600")
Check("  no choice of price then", unitPrice.disabled(), true)
onOff.setFunc(true)
Check("  on again", Row(backpack, bagCache[0]), "EEEE33 160000")

local basedOn, percent = options["Suggested listing price is based on"], options["Percent over or under it"]
basedOn.setFunc("highest")
percent.setFunc(-7)
Check("settings: suggested listing price", basedOn.getFunc() .. " " .. percent.getFunc(), "highest -7")
Check("  both over and under", percent.min < 0 and percent.max > 0, true)

-- Other addons' tooltips ---------------------------------------------------------------------------
local ttc = { EnableItemToolTipPricing = true, EnableToolTipStat = true }
local hubAccount = { showListingsTooltip = false, showSalesTooltip = true, showInventoryPrice = "none" }
local hubCharacter = { showListingsTooltip = true, showSalesTooltip = true, accountWide = true }
TamrielTradeCentre = { Settings = ttc }
LibEsoHubPrices = { internal = { sv = hubAccount, svChar = hubCharacter } }
local character = "1"
function GetCurrentCharacterId() return character end
ItemTooltip = setmetatable({}, { __index = function() return Nothing end })
PopupTooltip = setmetatable({}, { __index = function() return Nothing end })
AT.sv.otherTooltipsTurnedOff = {}
assert(loadfile("Tooltip.lua"))()
AT.InitializeTooltips()

local function Switches(hub)
    return string.format("TTC %s, listings %s, sales %s", tostring(ttc.EnableItemToolTipPricing),
        tostring(hub.showListingsTooltip), tostring(hub.showSalesTooltip))
end
local function Set(name, value)
    AT.sv[name] = value
    AT.UpdateOtherTooltips()
end
Check("other tooltips are left alone", Switches(hubAccount), "TTC true, listings false, sales true")
Set("hideOtherTooltips", true)
Check("  turned off in their settings", Switches(hubAccount), "TTC false, listings false, sales false")
Check("  other settings untouched", tostring(ttc.EnableToolTipStat) .. hubAccount.showInventoryPrice, "truenone")
AT.UpdateOtherTooltips()
Set("showTooltipPrice", false)
Check("  ours off: only what we turned off is back", Switches(hubAccount), "TTC true, listings false, sales true")
Set("showTooltipPrice", true)
Check("  ours on again", Switches(hubAccount), "TTC false, listings false, sales false")
Set("hideOtherTooltips", false)
Check("  option off", Switches(hubAccount), "TTC true, listings false, sales true")
Check("  nothing left to turn on", next(AT.sv.otherTooltipsTurnedOff), nil)

-- ESO-Hub's settings per character: each one gets its own back at its next login.
hubCharacter.accountWide = false
LibEsoHubPrices.internal.sv = hubCharacter
Set("hideOtherTooltips", true)
Check("  per character: turned off", Switches(hubCharacter), "TTC false, listings false, sales false")
character, LibEsoHubPrices.internal.sv = "2", { showListingsTooltip = false, showSalesTooltip = false }
Set("hideOtherTooltips", false)
Check("  another character keeps its own", LibEsoHubPrices.internal.sv.showSalesTooltip, false)
character, LibEsoHubPrices.internal.sv = "1", hubCharacter
AT.UpdateOtherTooltips()
Check("  the first one is back at login", Switches(hubCharacter), "TTC true, listings true, sales true")
TamrielTradeCentre, LibEsoHubPrices = nil, nil
Check("  neither addon installed", pcall(AT.InitializeTooltips), true)

print(failures == 0 and "All passed" or failures .. " FAILED")
os.exit(failures == 0 and 0 or 1)
