-- Offline test of Price.lua, Tooltip.lua and Suggest.lua with made-up TTC, ESO-Hub and sell tab data:
--   luajit scripts/test_price.lua          (from the repo root)

local failures = 0
local function Check(what, got, want)
    local ok = got == want or (type(got) == "number" and type(want) == "number" and math.abs(got - want) < 0.006)
    if not ok then failures = failures + 1 end
    print(string.format("%s  %s%s", ok and "ok  " or "FAIL", what,
        ok and "" or string.format(" (got %s, expected %s)", tostring(got), tostring(want))))
end

function zo_round(value) return math.floor(value + 0.5) end
function ZO_CommaDelimitNumber(value) return tostring(value) end
function GetWorldName() return "NA Megaserver" end
RIGHT, LEFT, TOPRIGHT, DL_OVERLAY, EVENT_CLOSE_TRADING_HOUSE = 1, 2, 3, 4, 5

local ttc, hub = {}, {}
local function LoadPrices(withTTC, withHub)
    assert(loadfile("AdvancedTrader.lua"))()
    AdvancedTrader.sv = { prefillListingPrice = true, lastPrices = {} }
    TamrielTradeCentrePrice = withTTC and { GetPriceInfo = function(_, link) return ttc[link] end } or nil
    LibEsoHubPrices = withHub and { GetItemPriceData = function(link) return hub[link] end } or nil
    assert(loadfile("Price.lua"))()
    return AdvancedTrader.GetReferencePrice
end

-- The lines about the sources, on one line.
local function Sources(link)
    local parts = {}
    for _, source in ipairs(AdvancedTrader.GetSourceTexts(link)) do parts[#parts + 1] = source.name .. ": " .. source.text end
    return table.concat(parts, ", ")
end

-- Price order ----------------------------------------------------------------------------------
ttc.both = { SuggestedPrice = 80, SaleAvg = 500, SaleEntryCount = 10, Avg = 900, EntryCount = 50 }
hub.both = { suggestedSalesPriceMin = 100, suggestedSalesPriceMax = 120, suggestedListingPriceMin = 700,
    suggestedListingPriceMax = 800, averageSales = 500, numberOfSales = 9000, averageListing = 900, numberOfListings = 9 }
ttc.ttcOnlySuggests = { SuggestedPrice = 80, SaleAvg = 100, SaleEntryCount = 10 }
hub.ttcOnlySuggests = { averageSales = 300, numberOfSales = 9000 }
hub.askingRange = { suggestedListingPriceMin = 40, suggestedListingPriceMax = 60, averageSales = 300, numberOfSales = 3 }
ttc.averages = { SaleAvg = 100, SaleEntryCount = 1, Avg = 900, EntryCount = 5 }
hub.averages = { averageSales = 200, numberOfSales = 9999, averageListing = 900, numberOfListings = 5 }
ttc.oneAverage = { Avg = 900, EntryCount = 5 }
hub.oneAverage = { averageSales = 200, numberOfSales = 4, averageListing = 700, numberOfListings = 5 }
ttc.asking = { Avg = 900, EntryCount = 5 }
hub.asking = { averageListing = 700, numberOfListings = 7 }
hub.zero = { averageSales = 0, numberOfSales = 0, averageListing = 0, numberOfListings = 0 }

local Price = LoadPrices(true, true)
Check("both suggest: middle of the two range middles", Price("both"), (90 + 110) / 2)
local function Lowest(link) return AdvancedTrader.GetPriceOfType(link, "lowest") end
local function Highest(link) return AdvancedTrader.GetPriceOfType(link, "highest") end
Check("  highest: the upper end of both ranges", Highest("both"), 120)
Check("  average: the price itself", AdvancedTrader.GetPriceOfType("both", "average"), 100)
Check("  highest of sale averages", Highest("averages"), 200)
Check("  highest of an unknown item", Highest("nothing"), nil)
Check("  lowest: the lower end of both ranges", Lowest("both"), 80)
Check("  of sale averages", Lowest("averages"), 100)
Check("  a site without a suggestion stays out", Lowest("ttcOnlySuggests"), 80)
Check("  of asking prices", Lowest("asking"), 700)
Check("  unknown item", Lowest("nothing"), nil)
Check("  basis", select(3, Price("both")), "suggested")
Check("  count is all known sales", select(2, Price("both")), 9010)
Check("only TTC suggests: ESO-Hub's average stays out", Price("ttcOnlySuggests"), 90)
Check("ESO-Hub suggests from asking prices only", Price("askingRange"), 50)
Check("no suggestion: plain middle of the sale averages", Price("averages"), 150)
Check("  basis", select(3, Price("averages")), "average")
Check("one sale average beats asking prices", Price("oneAverage"), 200)
Check("asking prices only", Price("asking"), 800)
Check("  count is listings", AdvancedTrader.DescribePrice("asking"), "average asking price, 12 listings")
Check("zeros are no price", Price("zero"), nil)
Check("unknown item", Price("nothing"), nil)
Check("empty link", Price(""), nil)
Check("description", AdvancedTrader.DescribePrice("both"), "suggested price, 9010 sales")

-- Guild sales ----------------------------------------------------------------------------------
local TAIL = ":0:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0"
local function Link(item) return "|H1:item:" .. item .. TAIL .. "|h|h" end
AdvancedTraderData = { format = 3, region = "NA", subtypes = "30 31", items = {
    ["71198:30:1"] = "Pg45.5-30-60s57Tl90l8Ga45.5s57", ["500:363:50"] = "Pa700s2Ha700s2Ga900s3",
    ["600:30:1"] = "Pg7s2Ga7s2", ["600:31:1"] = "Pg9s2Ga9s2",
    ["119680:5:1:49:188:4:161:11:59:90000"] = "Pg2000s4Ga2000s4", ["76827:308:50:0:0:0:0:0:0:197376"] = "Pg200s9Ga200s9",
    ["700:30:1"] = "Pr722.5-640-800s1603Tr640-800s1483Hr700-750s120Ga690.5s43", ["701:30:1"] = "Pa70s2Tl90l8Ha70s2",
    ["702:30:1"] = "Pr100s5Hr100s5", ["703:30:1"] = "Pl40-30-50l10Tl30l4Hl50l6",
}, writs = {
    ["119680:5:1:49:188:4:11:7"] = "Pa3000s6Ta3000s6", ["119705:5:1:199:19:3:1:0:5"] = "Pl700l2Tl700l2",
} }
Price = LoadPrices(true, true)
Check("guild sales before asking prices", Price(Link("71198:30:1")), 45.5)
Check("  basis", AdvancedTrader.DescribePrice(Link("71198:30:1")), "your guilds, 57 sales")
Check("  lowest", AdvancedTrader.GetPriceOfType(Link("71198:30:1"), "lowest"), 30)
Check("  highest", AdvancedTrader.GetPriceOfType(Link("71198:30:1"), "highest"), 60)
Check("  average", AdvancedTrader.GetPriceOfType(Link("71198:30:1"), "average"), 45.5)
Check("one number stands for all three", AdvancedTrader.GetPriceOfType(Link("500:363:50"), "lowest")
    + AdvancedTrader.GetPriceOfType(Link("500:363:50"), "highest"), 1400)
Check("  sources line", Sources(Link("71198:30:1")), "TTC: 90 (asking price), Your guilds: 46 (57 sold)")
Check("a site's sale average before guild sales", Price(Link("500:363:50")), 700)
Check("  sources line", Sources(Link("500:363:50")), "ESO-Hub: 700 (sales average), Your guilds: 900 (3 sold)")
Check("both suggest: sources line", Sources("both"), "TTC: 80 to 100, ESO-Hub: 100 to 120")
Check("craft bag link without subtype and level", Price(Link("71198:0:0")), 45.5)
Check("  not when the item exists in two qualities", Price(Link("600:0:0")), nil)
Check("  not for another level of gear", Price(Link("500:360:50")), nil)
Check("master writ", Price("|H1:item:119680:5:1:0:0:0:49:188:4:161:11:59:0:0:0:0:0:0:0:0:90000|h|h"), 2000)
Check("another master writ of the same kind", Price("|H1:item:119680:5:1:0:0:0:50:188:4:161:11:59:0:0:0:0:0:0:0:0:72000|h|h"), nil)
Check("potion", Price("|H1:item:76827:308:50:0:0:0:0:0:0:0:0:0:0:0:0:36:1:0:0:0:197376|h|h"), 200)
Check("enchanted gear is found by its base item", Price("|H1:item:500:363:50:45870:359:50:0:0:0:0:0:0:0:0:0:5:0:0:0:10000:0|h|h"), 700)
Check("two quality levels each have their price", Price(Link("600:31:1")), 9)
Price = LoadPrices(false, false)
Check("guild sales alone", Price(Link("71198:30:1")), 45.5)

-- Everything from the client's file, without TTC's and ESO-Hub's addons ---------------------------
Check("three sources: middle of the range middles", Price(Link("700:30:1")), (720 + 725) / 2)
Check("  count is all known sales", select(2, Price(Link("700:30:1"))), 1603)
Check("  sources line", Sources(Link("700:30:1")), "TTC: 640 to 800, ESO-Hub: 700 to 750, Your guilds: 691 (43 sold)")

-- Tooltip: what is on it, without the colours.
AdvancedTrader.displayName = "AdvancedTrader"
assert(loadfile("Tooltip.lua"))()
local function Tooltip(link, stackCount)
    local price, blocks = AdvancedTrader.GetTooltipTexts(link, stackCount)
    if not price then return nil end
    local text = price
    for _, block in ipairs(blocks) do
        if block ~= "" then text = text .. "\n--\n" .. block end
    end
    local opened, closed = select(2, text:gsub("|c%x%x%x%x%x%x", "")), select(2, text:gsub("|r", ""))
    if opened ~= closed then return "colours not closed: " .. text end
    return (text:gsub("|c%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local settings = AdvancedTrader.sv
settings.showTooltipPrice, settings.showTooltipSources = true, true
local SOURCES = "\n--\nTTC: 640 to 800\nESO-Hub: 700 to 750\nYour guilds: 691 (43 sold)"
Check("tooltip of a stack", Tooltip(Link("700:30:1"), 200), "AdvancedTrader: 723 gold\nStack of 200: 144500" .. SOURCES)
Check("  of a single item", Tooltip(Link("700:30:1"), 1), "AdvancedTrader: 723 gold" .. SOURCES)
Check("  not from a suggested price", Tooltip(Link("701:30:1")),
    "AdvancedTrader: 70 gold (the sites' sales average)\n--\nTTC: 90 (asking price)\nESO-Hub: 70 (sales average)")
Check("  no price", Tooltip(Link("9:9:9")), nil)
settings.showTooltipSources = false
Check("  sources switched off", Tooltip(Link("700:30:1")), "AdvancedTrader: 723 gold")

-- Averages, lowest and highest over all sources.
settings.showTooltipSpreads = true
local items = AdvancedTraderData.items
items["710:30:1"] = "Pr156-145-183s1603Tr146-183s1483Hr145-150s120Ga160s43|s171-39-900c1646|l1200-39-15000c231"
items["711:30:1"] = "Pg7.5s1Ga7.5s1|s7.5c1"
items["712:30:1"] = "Pl0.4l1Hl0.4l1|l0.4-0.2-3c1"
Check("averages: all on it", Tooltip(Link("710:30:1")), "AdvancedTrader: 156 gold\n--\nSuggested: 145 to 183\n"
    .. "Sales average: 171 (1646 sales)\nSales range: 39 to 900\nAsking average: 1200 (231 listings)\nAsking range: 39 to 15000")
Check("  one sale, no range", Tooltip(Link("711:30:1")), "AdvancedTrader: 8 gold (your guilds)\n--\nSales average: 8 (1 sale)")
Check("  asking prices only", Tooltip(Link("712:30:1")),
    "AdvancedTrader: <1 gold (asking prices only)\n--\nAsking average: <1 (1 listing)\nAsking range: <1 to 3")
Check("  sources are read as before", Sources(Link("710:30:1")),
    "TTC: 146 to 183, ESO-Hub: 145 to 150, Your guilds: 160 (43 sold)")
Check("  file without them, no other addon: the guilds' part", Tooltip(Link("700:30:1")),
    "AdvancedTrader: 723 gold\n--\nSuggested: 640 to 800\nSales average: 691 (43 sales)")
settings.showTooltipPrice = false
Check("  switched off", Tooltip(Link("700:30:1")), nil)

Check("a sales average beats an asking price", Price(Link("701:30:1")), 70)
Check("  count leaves the listings out", AdvancedTrader.DescribePrice(Link("701:30:1")), "average price, 2 sales")
Check("range with one number", Sources(Link("702:30:1")), "ESO-Hub: 100")
Check("asking prices only", Price(Link("703:30:1")), 40)
Check("  count is listings", AdvancedTrader.DescribePrice(Link("703:30:1")), "average asking price, 10 listings")
Check("master writ priced by TTC", Price("|H1:item:119680:5:1:0:0:0:49:188:4:161:11:59:0:0:0:0:0:0:0:0:72000|h|h"), 3000)
Check("  another set and style, never listed", Price("|H1:item:119680:5:1:0:0:0:49:188:4:99:11:1:0:0:0:0:0:0:0:0:69000|h|h"), 3000)
Check("  another trait", Price("|H1:item:119680:5:1:0:0:0:49:188:4:161:12:59:0:0:0:0:0:0:0:0:72000|h|h"), nil)
Check("  other vouchers", Price("|H1:item:119680:5:1:0:0:0:49:188:4:161:11:59:0:0:0:0:0:0:0:0:82000|h|h"), nil)
Check("alchemy writ", Price("|H1:item:119705:5:1:0:0:0:199:19:3:1:0:0:0:0:0:0:0:0:0:0:50000|h|h"), 700)

-- The game only works something out for items the client has no price for.
ttc[Link("700:30:1")] = { SuggestedPrice = 1 }
ttc[Link("704:30:1")] = { SuggestedPrice = 80 }
Price = LoadPrices(true, true)
local asked = 0
local GetPriceInfo = TamrielTradeCentrePrice.GetPriceInfo
TamrielTradeCentrePrice.GetPriceInfo = function(...) asked = asked + 1 return GetPriceInfo(...) end
Check("in the client's file: taken from there", Price(Link("700:30:1")), 722.5)
Check("  lowest and highest too", AdvancedTrader.GetPriceOfType(Link("700:30:1"), "lowest")
    + AdvancedTrader.GetPriceOfType(Link("700:30:1"), "highest"), 1440)
Sources(Link("700:30:1"))
Check("  TTC's addon was not asked", asked, 0)
Check("not in the file: TTC's addon is asked", Price(Link("704:30:1")), 90)
Check("  highest", AdvancedTrader.GetPriceOfType(Link("704:30:1"), "highest"), 100)
Check("  once", asked, 1)

-- The same averages worked out in the game.
local function Spread(spread)
    return spread and string.format("%g, %g to %g, %d", spread.average, spread.lowest, spread.highest, spread.count) or "-"
end
local function Spreads(link)
    local sold, asked = AdvancedTrader.GetSpreads(link)
    return Spread(sold) .. " | " .. Spread(asked)
end
ttc.spreads = { SuggestedPrice = 146, SaleAvg = 600, SaleEntryCount = 43, Avg = 1400, Min = 39, Max = 15000, EntryCount = 98 }
hub.spreads = { averageSales = 150, salesPriceMin = 100, salesPriceMax = 200, numberOfSales = 80, averageListing = 1000,
    listingPriceMin = 50, listingPriceMax = 9000, numberOfListings = 133 }
Check("averages in the game: each source counts the same, a range includes TTC's average", Spreads("spreads"),
    "375, 100 to 600, 123 | 1200, 39 to 15000, 231")
Check("  TTC's sales have no range", Spreads("both"), "500, 500 to 500, 9010 | 900, 900 to 900, 59")
Check("  asking prices only", Spreads("asking"), "- | 800, 700 to 900, 12")
Check("  unknown item", Spreads("nothing"), "- | -")
ttc[Link("700:30:1")] = { SuggestedPrice = 1, SaleAvg = 709.5, SaleEntryCount = 7, Avg = 900, Min = 800, Max = 1000, EntryCount = 3 }
Check("  file of an older client: guilds from the file, the rest from the addons", Spreads(Link("700:30:1")),
    "700, 690.5 to 709.5, 50 | 900, 800 to 1000, 3")
asked = 0
Check("  in the client's file", Spreads(Link("710:30:1")), "171, 39 to 900, 1646 | 1200, 39 to 15000, 231")
Check("    TTC's addon was not asked", asked, 0)
AdvancedTraderData.region = "EU"
Price = LoadPrices(false, false)
Check("file of the other megaserver is ignored", Price(Link("700:30:1")), nil)
AdvancedTraderData.region, AdvancedTraderData.format = "NA", 2
Price = LoadPrices(false, false)
Check("file of an older client is ignored", Price(Link("700:30:1")), nil)
AdvancedTraderData = nil

Price = LoadPrices(true, false)
Check("TTC alone", Price("both"), 90)
Price = LoadPrices(false, true)
Check("ESO-Hub alone", Price("both"), 110)
Price = LoadPrices(false, false)
Check("neither installed", Price("both"), nil)

-- Sell tab -------------------------------------------------------------------------------------
local hook, setupCallback, closeCallback, buttonCount
local function Control(children)
    return { ClearAnchors = function() end, SetDrawLayer = function() end,
        SetAnchor = function(self, _, neighbour) self.anchoredTo = neighbour end,
        GetNamedChild = function(_, name) return children and children[name] end }
end
local lastButton = Control()
local function NewSellTab(lastPrices)
    LoadPrices(true, true)
    buttonCount = 0
    AwesomeGuildStore = {
        callback = { AFTER_INITIAL_SETUP = "setup" },
        RegisterCallback = function(_, _, callback) setupCallback = callback end,
        class = {
            SellTabWrapper = { SetPendingItem = function() end },
            ToggleButton = { New = function()
                buttonCount = buttonCount + 1
                return { control = Control(), SetTooltipText = function(self, text) self.text = text end }
            end },
        },
    }
    SecurePostHook = function(_, _, callback) hook = callback end
    EVENT_MANAGER = { RegisterForEvent = function(_, _, _, callback) closeCallback = callback end }
    assert(loadfile("Suggest.lua"))()
    AdvancedTrader.InitializeSuggestions()
    return {
        lastSoldPricePerUnit = lastPrices, priceButtonContainer = Control({ LastSellPriceButton = lastButton }),
        ppuSlider = { SetMinMax = function(self, _, max) self.max = max end },
        SetUnitPrice = function(self, price) self.currentPricePerUnit = price end,
    }
end
local function Pick(tab, link, id, count, vouchers)
    tab.pendingItemLink, tab.pendingItemIdentifier, tab.pendingStackCount = link, id, count
    tab.isMasterWrit = vouchers ~= nil
    tab.currentStackCount = vouchers or count
    tab.currentPricePerUnit = tab.lastSoldPricePerUnit[id] or 3 -- AwesomeGuildStore: last price or vendor x3
    hook(tab)
    return tab.currentPricePerUnit
end

local tab = NewSellTab({ seen = 42 })
Check("listed before: starts at the last price", Pick(tab, "both", "seen", 200), 42)
Check("  the button still offers our price", tab.advancedTraderButton.text,
    "AdvancedTrader price: 100 (suggested price, 9010 sales)")
tab.advancedTraderButton.HandlePress()
Check("  pressing it sets our price", tab.currentPricePerUnit, 100)
Check("  and the slider reaches it", tab.ppuSlider.max, 300)
Check("never listed: starts at our price", Pick(tab, "both", "new", 200), 100)
Check("no price known: vendor x3 stays", Pick(tab, "nothing", "unknown", 1), 3)
Check("  button says so", tab.advancedTraderButton.text, "AdvancedTrader price: not known for this item")
tab.advancedTraderButton.HandlePress()
Check("  and does nothing", tab.currentPricePerUnit, 3)
Check("master writ: price per voucher", Pick(tab, "both", "writ", 1, 5), 20)
Check("one button only, left of the last-price button", buttonCount == 1
    and tab.advancedTraderButton.control.anchoredTo == lastButton, true)
AdvancedTrader.sv.prefillListingPrice = false
Check("pre-fill turned off: price untouched", Pick(tab, "both", "new", 200), 3)
Check("  button still works", (function() tab.advancedTraderButton.HandlePress() return tab.currentPricePerUnit end)(), 100)

tab = NewSellTab({ a = 1, b = 2 })
AdvancedTrader.sv.lastPrices["NA Megaserver"] = { b = 99, c = 3 }
setupCallback({ sellTab = tab })
local ours = AdvancedTrader.sv.lastPrices["NA Megaserver"]
Check("last prices copied", ours.a, 1)
Check("  AwesomeGuildStore's newer price wins", ours.b, 2)
Check("  a price it lost comes back", tab.lastSoldPricePerUnit.c, 3)
tab.lastSoldPricePerUnit.a = 7
closeCallback()
Check("  a new listing is copied when the store closes", ours.a, 7)

print(failures == 0 and "All passed" or failures .. " FAILED")
os.exit(failures == 0 and 0 or 1)
