-- Offline test of the guild store window in store/, with the made-up game in fakegame.lua:
--   luajit scripts/test_store.lua   (from the repo root)

package.path = "scripts/?.lua;" .. package.path
local Game = require("fakegame")

local failures = 0
local function Check(what, got, want)
    if want == nil then want = true end
    local ok = got == want
    if not ok then failures = failures + 1 end
    print(string.format("%s  %s%s", ok and "ok  " or "FAIL", what,
        ok and "" or string.format(" (got %s, expected %s)", tostring(got), tostring(want))))
end

-- Things for sale -----------------------------------------------------------------------------------

Game.items = {
    [1] = { name = "Dreugh Wax", type = ITEMTYPE_STYLE_MATERIAL, quality = 5, price = 4000 },
    [2] = { name = "Rosin", type = ITEMTYPE_STYLE_MATERIAL, quality = 5, price = 3000 },
    [3] = { name = "Crafting Motif 12: Axes", type = ITEMTYPE_RACIAL_STYLE_MOTIF, quality = 4, price = 8000, isBook = true },
    [4] = { name = "Crafting Motif 13: Bows", type = ITEMTYPE_RACIAL_STYLE_MOTIF, quality = 4, price = 9000, isBook = true, known = true },
    [5] = { name = "Bow of Testing", type = ITEMTYPE_WEAPON, quality = 3, price = 500, level = 50, cp = 160, trait = 3, unresearched = true, collected = false },
    [6] = { name = "Axe of Testing", type = ITEMTYPE_WEAPON, quality = 3, price = 500, level = 50, cp = 160, trait = 1, collected = true },
    [7] = { name = "Sealed Woodworking Writ", type = ITEMTYPE_MASTER_WRIT, quality = 4, price = 12000 },
    [8] = { name = "Recipe: Soup", type = ITEMTYPE_RECIPE, quality = 2, price = 100 },
    [9] = { name = "Odd Thing", type = ITEMTYPE_TROPHY, quality = 1, vendor = 7 },
}
local nextId = 0
local function Offer(guildId, itemId, count, price, time, last)
    nextId = nextId + 1
    local entry = { id = nextId, link = Game.Link(itemId, last), count = count, price = price, seller = "@seller" .. nextId, time = time or 500000 }
    table.insert(Game.stores[guildId], entry)
    return entry
end
local function Stock()
    Game.stores = { [11] = {}, [22] = {} }
    Offer(11, 1, 2, 5000, 900000)          -- 2500 each, 38% off
    Offer(11, 1, 1, 4100, 100000)
    Offer(11, 2, 10, 45000, 700000)        -- 4500 each, overpriced
    Offer(11, 3, 1, 2000, 800000)          -- great
    Offer(11, 4, 1, 9100, 600000)
    Offer(11, 5, 1, 100, 300000)
    Offer(11, 6, 1, 450, 200000)
    Offer(11, 7, 1, 6000, 400000, 120000)  -- 12 vouchers: 500 each
    Offer(11, 8, 1, 90, 100001)
    Offer(22, 1, 1, 3500, 50000)
end

local AT, Store
local function Names()
    local names = {}
    for i, item in ipairs(Store.GetResults(Store.guildId, Store.GetLastSearch()).items) do names[i] = item.name .. " " .. item.price end
    return table.concat(names, ", ")
end
local function Answer(result) Game.Answer(result) end
-- Gives the store time to be asked, and answers.
local function Search(search)
    Store.Browse.SetSearch(search)
    Game.Wait(4)
    if Game.IsWaiting() then Answer() end
end
local function FindResult(name)
    for _, item in ipairs(Store.GetResults(Store.guildId, Store.GetLastSearch()).items) do
        if item.name == name then return item end
    end
    return nil
end
local function SearchCount()
    local count = 0
    for _, entry in ipairs(Game.log) do if entry:find("^search") then count = count + 1 end end
    return count
end
local function LastChat() return Game.chat[#Game.chat] or "" end
local function Open(saved, options)
    AT, Store = Game.Login(saved, options)
    if not options or not options.ags then
        AT.sv.storeBankerTab = "browse"
        Game.OpenStore()
    end
end

-- Searching ------------------------------------------------------------------------------------------
Stock()
Open()
Check("search: asks the store when it opens", Game.IsWaiting())
Check("  for the first guild", Store.guildId, 11)
Answer()
Check("  shows everything, cheapest each first", Names():sub(1, 46), "Recipe: Soup 90, Bow of Testing 100, Axe of Te")
Check("  nine items", #Store.GetResults(11, Store.GetLastSearch()).items, 9)
Check("  a search for everything isn't in the history", #Store.GetHistory(), 0)

Search({ category = "AllMaterials", sort = "price" })
Check("search: a category", Names(), "Dreugh Wax 4100, Dreugh Wax 5000, Rosin 45000")
Check("  is in the history", Store.GetHistory()[1].name, "All Materials")
local asked = SearchCount()
Store.Browse.SetSearch({ category = "AllMaterials", sort = "unitPrice" })
Game.Wait(5)
Check("  another order of all there is needs no new search", SearchCount(), asked)
Check("  and sorts by the price each", Names(), "Dreugh Wax 5000, Dreugh Wax 4100, Rosin 45000")
Store.Browse.SetSearch({ category = "AllMaterials", sort = "deal" })
Check("  best deal first", Names(), "Dreugh Wax 5000, Dreugh Wax 4100, Rosin 45000")
local function PriceColor(name)
    for _, row in ipairs(AdvancedTraderStorePageBrowse.results.rows) do
        if not row.hidden and row.item and row.item.name == name then
            return table.concat(row.price.color, " "), table.concat(row.deal.color, " "), row.item
        end
    end
end
local waxPrice, waxDeal, wax = PriceColor("Dreugh Wax")
local rosinPrice, _, rosin = PriceColor("Rosin")
Check("  the price has the color of its deal", waxPrice, waxDeal)
Check("  another one for another deal", wax.deal ~= rosin.deal and waxPrice ~= rosinPrice)
local margin = rosin.margin
rosin.margin = nil
Store.Browse.SetSearch({ category = "AllMaterials", sort = "price" })
Check("  a plain one without a price to compare with", (PriceColor("Rosin")), table.concat(Store.Widgets.COLORS.text, " "))
rosin.margin = margin
Store.Browse.SetSearch({ category = "AllMaterials", sort = "time", descending = true })
Check("  newest first", Names(), "Dreugh Wax 5000, Rosin 45000, Dreugh Wax 4100")
Check("  the same filters are in the history once", #Store.GetHistory(), 1)

Search({ category = "AllItems", qualityMin = 5, priceMax = 6000, sort = "price" })
Check("search: quality and price", Names(), "Dreugh Wax 4100, Dreugh Wax 5000")
Search({ category = "AllWeapons", trait = 3, sort = "price" })
Check("search: the trait is sent to the store", Game.GetFilters()[TRADING_HOUSE_FILTER_TYPE_TRAIT][1], 3)
Search({ category = "AllCompanionEquipment", trait = 41, sort = "price" })
Check("search: a trait that's several numbers", #Game.GetFilters()[TRADING_HOUSE_FILTER_TYPE_TRAIT], 3)
Search({ category = "AllWeapons", levelMin = 160, levelChampion = true, sort = "price" })
Check("search: champion points", Game.GetFilters()[TRADING_HOUSE_FILTER_TYPE_CHAMPION_POINTS].low, 160)

-- Names ----------------------------------------------------------------------------------------------
Search({ text = "dreugh", category = "AllItems", sort = "price" })
Check("name: found", Names(), "Dreugh Wax 4100, Dreugh Wax 5000")
asked = SearchCount()
Store.Browse.SetSearch({ text = "zzzz", category = "AllItems", sort = "price" })
Game.Wait(5)
Check("name: none like it; the store isn't asked", SearchCount(), asked)
Check("  and nothing is left hanging", Store.CountRequests("search"), 0)
Store.Browse.SetSearch({ text = "dr", category = "AllItems", sort = "price" })
Game.Wait(5)
Check("name: too short, not asked", SearchCount(), asked)

-- Filters that are ours --------------------------------------------------------------------------------
Search({ category = "AllItems", unknown = "any", sort = "price" })
Check("unknown: motif, recipe, trait", Names(), "Recipe: Soup 90, Bow of Testing 100, Crafting Motif 12: Axes 2000")
Store.Browse.SetSearch({ category = "AllItems", unknown = "trait", sort = "price" })
Check("unknown: only traits", Names(), "Bow of Testing 100")
Store.Browse.SetSearch({ category = "AllItems", unknown = "collection", sort = "price" })
Check("unknown: only set pieces", Names(), "Bow of Testing 100")
Store.Browse.SetSearch({ category = "AllItems", unitPriceMin = 400, unitPriceMax = 600, sort = "price" })
Check("price each: a master writ counts per voucher", Names(), "Axe of Testing 450, Sealed Woodworking Writ 6000")
Store.Browse.SetSearch({ category = "AllItems", dealMin = AT.DEAL_GREAT, sort = "price" })
Check("deal: great and better", Names(), "Crafting Motif 12: Axes 2000, Dreugh Wax 5000, Sealed Woodworking Writ 6000")

-- Nothing to compare with counts as 0%.
Offer(11, 9, 1, 25, 350000)
Open()
Answer()
local function WithOdd(search)
    search.category = "AllItems"
    Search(search)
    return Names():find("Odd Thing", 1, true) ~= nil
end
Check("no price: shown without a deal filter", WithOdd({ sort = "price" }))
Check("  and when overpriced items are left out", WithOdd({ dealMin = AT.DEAL_OKAY, sort = "price" }))
Check("  those are", Names():find("Rosin", 1, true) == nil)
Check("  not among good deals", WithOdd({ dealMin = AT.DEAL_REASONABLE, sort = "price" }), false)
Check("  nor overpriced ones", WithOdd({ dealMax = AT.DEAL_OVERPRICED, sort = "price" }), false)
for _, descending in ipairs({ false, true }) do
    WithOdd({ sort = "deal", descending = descending })
    local isRight, last = true, nil
    for _, item in ipairs(Store.GetResults(11, Store.GetLastSearch()).items) do
        local margin = item.margin or 0
        if last and (descending and margin < last or not descending and margin > last) then isRight = false end
        last = margin
    end
    Check("  sorted as 0%, " .. (descending and "worst" or "best") .. " first", isRight)
end
for _, row in ipairs(AdvancedTraderStorePageBrowse.results.rows) do
    if not row.hidden and row.item and (row.item.name == "Odd Thing" or row.item.name == "Rosin") then
        local isOdd = row.item.name == "Odd Thing"
        InformationTooltip.text = nil
        row.handlers.OnMouseEnter(row)
        Check("  hovering " .. row.item.name, tostring(InformationTooltip.text), isOdd and "No price data" or "nil")
        if isOdd then Check("  it says 0%", row.deal:GetText(), "0%") end
        row.handlers.OnMouseExit(row)
    end
end
table.remove(Game.stores[11])

-- By quantity, which the server can't sort by.
for _, descending in ipairs({ false, true }) do
    Search({ category = "AllItems", sort = "stackCount", descending = descending })
    local isRight, last, seen = true, nil, 0
    for _, row in ipairs(AdvancedTraderStorePageBrowse.results.rows) do
        if not row.hidden and row.item then
            local count = row.item.stackCount
            if last and (descending and count > last or not descending and count < last) then isRight = false end
            if row.stackCount:GetText() ~= ZO_CommaDelimitNumber(count) or row.unitPrice:GetText() == "" then isRight = false end
            last, seen = count, seen + 1
        end
    end
    Check("quantity: sorted, and shown with the price each, " .. (descending and "largest" or "smallest") .. " first", isRight and seen > 2)
end
do
    local groups, isRoom = AdvancedTraderStorePageBrowse.groups, true
    for _, button in ipairs(groups) do
        if button:GetWidth() < GetStringWidthScaled(AdvancedTraderFontCount, button.group.name, 1) + 16 then isRoom = false end
    end
    Check("categories: every name fits its button", isRoom)
    Check("  they end where the page does", math.abs(select(3, groups[#groups]:GetRect())
        - select(3, AdvancedTraderStorePageBrowse:GetRect())) < 1)
end
do
    local beside = tonumber(io.open("store/Browse.lua"):read("*a"):match("WIDTH_BESIDE_NAMES = (%d+)"))
    local left = Store.pageWidth - AdvancedTraderStorePageBrowse.results.rows[1].name:GetWidth()
    Check("room for names: as in Browse.xml, which leaves " .. left, beside >= left and beside <= left + 20)
end

-- More pages -------------------------------------------------------------------------------------------
Game.pageSize = 2
Open()
Answer()
local results = Store.GetResults(11, Store.GetLastSearch())
Check("pages: two, and there's more", #results.items == 2 and results.hasMore)
Check("  one can ask for more", Store.Browse.CanShowMore())
Store.Browse.ShowMore()
Check("  but the store wants a pause first", Game.IsWaiting(), false)
Game.Wait(4)
Answer()
Check("  four then", #Store.GetResults(11, Store.GetLastSearch()).items, 4)
Store.Browse.SetSearch({ category = "AllItems", dealMin = AT.DEAL_GREAT, qualityMax = 4, sort = "unitPrice" })
local rounds = 0
while rounds < 20 do
    Game.Wait(4)
    if not Game.IsWaiting() then break end
    Answer()
    rounds = rounds + 1
end
Check("pages: few results, so the next pages come by themselves", rounds, 3)
Check("  and the deals are found", Names(), "Sealed Woodworking Writ 6000, Crafting Motif 12: Axes 2000")
Game.pageSize = 100

-- Buying ---------------------------------------------------------------------------------------------
Stock()
Open()
Answer()
Game.Wait(4)
local wax = FindResult("Dreugh Wax")
Store.Browse.Buy(wax)
Check("buy: asks first", Game.dialog.text:find("for 5,000 gold", 1, true) ~= nil)
Game.AnswerDialog(2)
Check("  no means no", Game.IsWaiting(), false)
Store.Browse.Buy(wax)
Game.AnswerDialog(1)
Check("  yes asks the store", Game.IsWaiting())
Check("  meanwhile it can't be bought twice", Store.CanBuy(wax), false)
Answer()
Check("  bought", wax.state, "bought")
Check("  paid", Game.gold, 45000)
Check("  said in chat", LastChat():find("Bought |H1:item:1:", 1, true) ~= nil and LastChat():find("Dawn Patrol", 1, true) ~= nil)
local axe, bow = FindResult("Axe of Testing"), FindResult("Bow of Testing")
AT.sv.storeConfirmBuy = false
for i, entry in ipairs(Game.stores[11]) do if entry.id == axe.uniqueId then table.remove(Game.stores[11], i) break end end
Store.Browse.Buy(axe)
Store.Browse.Buy(bow)
Check("buy: without asking, two in a row", Game.IsWaiting() and Store.CountRequests("buy"), 2)
Answer()
Check("  the first was gone", axe.state, "gone")
Check("  said in chat", LastChat():find("Couldn't buy", 1, true) ~= nil)
Answer()
Check("  the second was bought", bow.state, "bought")
Game.gold = 10
Check("buy: not without the gold", Store.CanBuy(FindResult("Rosin")), false)
Game.gold = 50000

-- Another guild ----------------------------------------------------------------------------------------
Check("guild: T goes to the next one", Game.Press("UI_SHORTCUT_QUATERNARY"))
Check("  chosen", Store.guildId, 22)
Game.Wait(4)
Answer()
Check("  its items", Names(), "Dreugh Wax 3500")
asked = SearchCount()
Store.StepGuild(1)
Game.Wait(4)
Check("  and back, still known", Store.guildId == 11 and SearchCount() == asked and #Store.GetResults(11, Store.GetLastSearch()).items > 5)
Store.StepGuild(1)
local other = FindResult("Dreugh Wax")
Store.StepGuild(-1)
Store.BuyItem(other, function(success) Check("guild: buying goes to the item's own guild", success and Game.selected, 22) end)
Game.Wait(4)
Answer()

-- Closing ----------------------------------------------------------------------------------------------
Store.Browse.SearchAgain()
Game.Wait(4)
Check("close: during a search", Game.IsWaiting())
Game.CloseStore()
Check("  nothing is left", Store.CountRequests("search"), 0)
Game.Wait(30)
Game.OpenStore()
Check("  opens again and searches", Game.IsWaiting())
Answer()
Check("  with results", #Store.GetResults(Store.guildId, Store.GetLastSearch()).items > 0)
Game.CloseStore()
local saved = Game.Logout()
Check("close: the guild is remembered", saved.sv.storeLastGuild, 11)

-- Saved searches ---------------------------------------------------------------------------------------
Open()
Answer()
Search({ category = "Consumable" .. ITEMTYPE_RACIAL_STYLE_MOTIF, subcategory = "SpecializedItemType60", qualityMin = 4, priceMax = 5000 })
Store.Browse.SaveCurrent()
Check("save: suggests a name", Game.dialog.edit, "Motif, Chapter")
Game.AnswerDialog(1, "Cheap epic motifs; 50%=good")
Search({ text = "wax", category = "AllItems", sort = "price", descending = true })
Store.Browse.SaveCurrent()
Game.AnswerDialog(1)
local list = Store.GetSavedSearches()
Check("save: two", list[1].name .. "|" .. list[2].name, "Cheap epic motifs; 50%=good|wax")
Search(list[1])
Check("save: brings the filters back", Store.GetLastSearch().subcategory .. Store.GetLastSearch().priceMax, "SpecializedItemType605000")
Check("  and shows them as text", select(2, Store.DescribeSearch(list[1]))[3], "Price: up to 5,000")
Store.MoveSavedSearch(list[2], -1)
Check("save: moved up", list[1].name, "wax")
Store.MoveSavedSearch(list[1], -1)
Check("  not further than the top", list[1].name, "wax")
Store.MoveSavedSearch(list[1], 1)
Store.RenameSavedSearch(list[2], "Wax")
Search({ text = "rosin", category = "AllItems" })
Check("save: other filters don't change a saved search", list[2].text, "wax")
Store.ReplaceSavedSearch(list[2], Store.GetLastSearch())
Check("  only replacing does, and keeps the name", list[2].name .. list[2].text, "Waxrosin")

local text = Store.ExportSearches()
Check("text: one line each", select(2, text:gsub("\n", "")), 1)
Check("  readable", text:match("\n(.*)"), "Wax; text=rosin; category=AllItems; sort=unitPrice")
Check("text: they're all there already", select(2, Store.ImportSearches(text)), 2)
Store.DeleteSavedSearch(list[1])
Store.DeleteSavedSearch(list[1])
Check("  deleted", #list, 0)
local added, _, unreadable = Store.ImportSearches(text .. "\r\nBroken line without anything\n\nHalf; category=AllItems; colour=blue")
Check("text: brought back", added, 2)
Check("  the same as before", Store.ExportSearches(), text)
Check("  two lines couldn't be read", #unreadable, 2)

-- Between sessions ---------------------------------------------------------------------------------------
Game.CloseStore()
saved = Game.Logout()
Open(saved)
Check("next login: still there", Store.ExportSearches(), text)
Check("  history too", Store.GetHistory()[1].text, "rosin")
Check("  and the search left open", Store.GetLastSearch().text, "rosin")
Check("  without a word", #Game.chat, 0)

saved = Game.Logout()
saved.searches = nil
Open(saved)
Check("file lost: restored from the backup", Store.ExportSearches(), text)
Check("  said in chat", LastChat():find("2 searches restored", 1, true) ~= nil)

saved = Game.Logout()
saved.searches = { format = 1, searches = "garbage" }
Open(saved)
Check("file damaged: restored from the backup", Store.ExportSearches(), text)

saved = Game.Logout()
saved.searches.searches[2] = 42
saved.searches.searches[3] = { name = "From the future", category = "Consumable99999", trait = 7, format = 1 }
Open(saved)
Check("one damaged entry: the others stay", #Store.GetSavedSearches(), 2)
Check("  and it isn't thrown away", AdvancedTraderSearchesVars.unreadable[1], 42)
Check("  an unknown category is marked", Store.GetSavedSearchProblems(Store.GetSavedSearches()[2])[1], "the game has no category Consumable99999")
Search(Store.GetSavedSearches()[2])
Check("  and still opens, as far as it can", Store.GetLastSearch().category, "AllItems")
Check("  without being changed", Store.GetSavedSearches()[2].category, "Consumable99999")

for _ = 1, 2 do Store.DeleteSavedSearch(Store.GetSavedSearches()[1]) end
saved = Game.Logout()
Open(saved)
Check("all deleted by hand: stays that way", #Store.GetSavedSearches(), 0)
Check("  nothing restored", #Game.chat, 0)

saved = Game.Logout()
saved.searches = { format = 1, changedAt = 5, searches = { { name = "Old", category = "AllItems", text = "old" } } }
saved.sv.searchesBackup = { format = 1, changedAt = 9, searches = { { name = "New", category = "AllItems", text = "new" } } }
Open(saved)
Check("an older file: the newer backup is used", Store.GetSavedSearches()[1].name, "New")
Store.DeleteSavedSearch(Store.GetSavedSearches()[1])
Check("undo: brings back what was there at login", Store.RestorePreviousSearches() and Store.GetSavedSearches()[1].name, "New")

Open(Game.Logout(), { withoutSearchesAddon = true })
Check("without the small addon: the backup is used", Store.GetSavedSearches()[1].name, "New")
Check("  and it's said", LastChat():find("AdvancedTrader Searches", 1, true) ~= nil)
Store.SaveSearch({ category = "AllItems", text = "second" }, "Second")
saved = Game.Logout()
saved.searches = { format = 1, changedAt = 1, searches = {} }
Open(saved)
Check("  what was saved then isn't lost", #Store.GetSavedSearches(), 2)

-- From AwesomeGuildStore ---------------------------------------------------------------------------------
local theirs = { ["NA Megaserver@me"] = {
    skipGuildKioskDialog = false, preferredBankerStoreTab = 3, listedNotification = true,
    lastSoldPricePerUnit = { ["1"] = 3999.999996, ["5,305,3,50,160"] = 499.9999995 }, lastSoldStackCount = { ["1"] = 20 },
    searchManager = { searches = {
        { state = "4;0:4,0;1:1;56:2", enabled = true, history = {} },
        { state = { "4;0:3,1;1:o;2:", "1,1iE;4:4,5;5:QXhlcw==;39:" }, label = "Epic motifs",
            history = { { state = "4;1:s;5:d2F4" }, { state = "4;1:1" } } },
        { state = "4;1:2;20:3;6:0,1Cy;3:3o,3u", label = "Precise" },
        { state = "4;1:2;20:1,3;101:5,6;40:1", label = "Two traits" },
        { state = "9;whatever", label = "Newer version" },
    } },
} }
AT, Store = Game.Login(nil, { ags = theirs })
list = Store.GetSavedSearches()
Check("import: five searches", #list, 5)
Check("  said in chat", LastChat():find("5 saved searches and 2 prices", 1, true) ~= nil)
Check("  its own window stays", ESO_STORE_SYSTEM.keyboardObject == nil)
Check("import: a filter there's nothing like here is noted", Store.GetSavedSearchProblems(list[1])[1], "not carried over: writ type (56:2)")
local motifs = list[2]
Check("import: name, category, unknown", motifs.name .. motifs.category .. motifs.unknown, "Epic motifsConsumable" .. ITEMTYPE_RACIAL_STYLE_MOTIF .. "any")
Check("  text, quality, price", string.format("%s %s %s %s %s", motifs.text, motifs.qualityMin, tostring(motifs.qualityMax), tostring(motifs.priceMin), motifs.priceMax), "Axes 4 nil nil 5000")
Check("  order", motifs.sort .. tostring(motifs.descending), "pricenil")
Check("  nothing missing", #Store.GetSavedSearchProblems(motifs), 0)
local precise = list[3]
Check("import: trait", precise.trait, 3)
Check("  price each", precise.unitPriceMax, 62.34)
Check("  champion points", string.format("%s %s %s", precise.levelMin, tostring(precise.levelMax), tostring(precise.levelChampion)), "160 nil true")
Check("import: two traits can't be, and that's noted", list[4].trait == nil and #list[4].unsupported, 1)
Check("  deal range and untrained traits are there", list[4].dealMin .. tostring(list[4].dealMax) .. list[4].unknown, "4niltrait")
Check("import: a format that isn't known is kept as text", list[5].unsupported[1]:find("9;whatever", 1, true) ~= nil)
Check("import: history", #Store.GetHistory() == 1 and Store.GetHistory()[1].text, "wax")
Check("import: prices", AT.sv.lastPrices["NA Megaserver"]["1"], 4000)
Check("  quantities", AT.sv.lastQuantities["NA Megaserver"]["1"], 20)
Check("import: settings", tostring(AT.sv.storeSkipTraderDialog) .. AT.sv.storeBankerTab .. tostring(AT.sv.storeNotifyList), "falselistingstrue")
Store.DeleteSavedSearch(list[1])
AT, Store = Game.Login(Game.Logout(), { ags = theirs })
Check("import: not again at the next login", #Store.GetSavedSearches(), 4)
Check("  and nothing said", #Game.chat, 0)
saved = Game.Logout()

-- Selling ----------------------------------------------------------------------------------------------
Stock()
Game.bags = {
    [BAG_BACKPACK] = {
        [0] = { link = Game.Link(1), count = 50 }, [1] = { link = Game.Link(5), count = 1 },
        [2] = { link = Game.Link(9), count = 3 }, [3] = { link = Game.Link(2), count = 5, locked = true },
        [4] = { link = Game.Link(4), count = 1, bound = true }, [5] = { link = Game.Link(7, 120000), count = 1 },
    },
    [BAG_VIRTUAL] = { [2] = { link = Game.Link(2), count = 900 } },
}
AT, Store = Game.Login(saved)
AT.sv.storeNotifyList = true
AT.sv.storeBankerTab = "sell"
Game.OpenStore()
Check("sell: opens at that page at a banker", Store.IsPageShown("sell"))
Check("  asks for your listings", Game.IsWaiting())
Answer()
local bag = Store.GetSellItems(BAG_BACKPACK)
Check("sell: not what's locked or bound", #bag, 4)
Check("  part of a name", #Store.GetSellItems(BAG_BACKPACK, "bow"), 1)
local function Offered(i) return string.format("%s %s %s", Store.GetStartingOffer(bag[i])) end
Check("sell: last quantity and price", Offered(1), "20 4000 last")
Check("  AdvancedTrader's price", (Offered(2):gsub("last", "ours")), "1 500 ours")
do
    local bow, sv = Game.items[5], AT.sv
    local prices, name = sv.lastPrices["NA Megaserver"], Store.GetPriceName(bag[2].link)
    local last = prices[name]
    prices[name], bow.lowest, bow.highest = nil, 400, 620
    local function Price(priceType, percent)
        sv.listingPriceType, sv.listingPricePercent = priceType, percent
        local _, price, from = Store.GetStartingOffer(bag[2])
        return string.format("%s %s %s", price, from, tostring(Store.DescribeListingPrice()))
    end
    Check("suggested listing price: under the lowest", Price("lowest", -5), "380 ours 5% under lowest")
    Check("  over the highest", Price("highest", 10), "682 ours 10% over highest")
    Check("  under the average", Price("average", -10), "450 ours 10% under average")
    Check("  a writ: per voucher", Store.GetListingPrice(Game.Link(7, 120000)), 900)
    Check("  last price comes first", Offered(1), "20 4000 last")
    Check("  the lowest itself", Price("lowest", 0), "400 ours lowest")
    Check("  the item's own price stays", bag[2].unitPrice, 500)
    Check("  as before by default", Price("average", 0), "500 ours nil")
    prices[name], bow.lowest, bow.highest = last, nil, nil
end
Check("  vendor price, and one of a stack never listed", Offered(3), "1 21 vendor")
do
    local odd, wasType = Game.items[9], Game.items[9].type
    local function Starts(...)
        local quantities = {}
        for i, itemType in ipairs({ ... }) do
            odd.type = itemType
            quantities[i] = (Store.GetStartingOffer(bag[3]))
        end
        return table.concat(quantities, " ")
    end
    Check("  never listed: the whole stack of what's bought in bulk", Starts(ITEMTYPE_STYLE_MATERIAL, ITEMTYPE_FOOD, ITEMTYPE_DRINK,
        ITEMTYPE_POTION, ITEMTYPE_POISON, ITEMTYPE_SOUL_GEM), "3 3 3 3 3 3")
    Check("  never listed: one of anything else", Starts(ITEMTYPE_RACIAL_STYLE_MOTIF, ITEMTYPE_RECIPE, ITEMTYPE_FURNISHING,
        ITEMTYPE_CONTAINER, ITEMTYPE_TROPHY), "1 1 1 1 1")
    odd.type = wasType
    AT.sv.lastQuantities["NA Megaserver"]["9"] = 2
    Check("  listed before: as many as last time", (Store.GetStartingOffer(bag[3])), 2)
    AT.sv.lastQuantities["NA Megaserver"]["9"] = nil
end
Check("  a writ per voucher", Offered(4), "1 1000 ours")
Check("  and its total", Store.GetTotal(bag[4].link, 1, 1000), 12000)

local page = AdvancedTraderStorePageSell
local form = page.panel.form
local function AnswerAll(result)
    for _ = 1, 60 do
        Game.Wait(4)
        if Game.IsWaiting() then Answer(result) elseif Store.CountRequests("post") == 0 then return end
    end
end
local function PickRow(name)
    for _, row in ipairs(page.items.rows) do
        if not row.hidden and row.item.name == name then Game.Click(row) return true end
    end
    return false
end
Check("sell: one click picks an item", PickRow("Dreugh Wax") and form.quantity.edit:GetText() .. " " .. form.total.edit:GetText(), "20 80000")
Game.Type(form.quantity, "10")
Check("  other quantity, other total", form.total.edit:GetText(), "40000")
Game.Type(form.unitPrice, "4.5k")
Check("  price each typed as 4.5k", form.total.edit:GetText(), "45000")
Game.Type(form.total, "33333")
Check("  total typed: the price each follows", form.unitPrice.edit:GetText(), "3333.3")
Check("  and the total stays exact", form.total.edit:GetText(), "33333")
Game.Type(form.quantity, "500")
Check("  not more than there is", form.quantity.edit:GetText(), "50")
form.quantitySlider:SetValue(12)
form.priceSlider:SetValue(1234.4)
Check("  sliders", form.quantity.edit:GetText() .. " " .. form.unitPrice.edit:GetText() .. " " .. form.total.edit:GetText(), "12 1234 14808")
Check("  what you get", form.profit:GetText(), "You get 13,623")
Game.Click(form.ourPrice)
Check("  AdvancedTrader's price", form.unitPrice.edit:GetText(), "4000")
AT.sv.listingPricePercent = -5
Game.Click(form.ourPrice)
Check("  5% under it", form.unitPrice.edit:GetText() .. " " .. form.ourPrice.label:GetText(), "3800 Suggested: 3,800")
Check("  and says so", form.priceNote:GetText() .. ", " .. form.compare:GetText(), "5% under average; suggested price, 5% below AdvancedTrader's price")
AT.sv.listingPricePercent = 0
Game.Click(form.ourPrice)
Game.Type(form.quantity, "12")
Check("sell: E lists it", Game.Press("UI_SHORTCUT_PRIMARY"))
Check("  a part is split off first", Game.bags[BAG_BACKPACK][0].count, 38)
Check("  the next item is picked", form.picked.name:GetText(), "Sealed Woodworking Writ")
Check("sell: and listed right after", Game.Press("UI_SHORTCUT_PRIMARY") and Store.CountRequests("post"), 2)
Answer()
Answer()
Check("  both are up", #Game.listings[11], 2)
Check("  for the whole price", Game.listings[11][1].price .. " " .. Game.listings[11][2].price, "48000 12000")
Check("  said in chat", LastChat():find("Listed", 1, true) ~= nil)
Check("  price and quantity are remembered", AT.sv.lastPrices["NA Megaserver"]["1"] .. " " .. AT.sv.lastQuantities["NA Megaserver"]["1"], "4000 12")
Game.Wait(1)
Check("  and counted", page.panel.counts:GetText(), "2 of 30 listings used")

Game.Click(page.craftBag)
Check("craft bag: shown", PickRow("Rosin") and form.quantity.edit:GetText(), "200")
Game.Type(form.quantity, "30")
Game.Click(form.list)
Answer()
Check("  goes through the backpack to the store", Game.bags[BAG_VIRTUAL][2].count .. " " .. Game.listings[11][3].count, "870 30")
Game.bagSize = 0
Check("craft bag: with a full backpack", PickRow("Rosin"))
Game.Click(form.list)
Check("  it says so", LastChat():find("your backpack is full", 1, true) ~= nil)
Check("  and nothing is left hanging", Store.CountRequests("post"), 0)
Game.bagSize = nil

Game.Click(page.backpack)
PickRow("Dreugh Wax")
Game.bags[BAG_BACKPACK][0] = { link = Game.Link(3), count = 1 }
Game.Click(form.list)
Check("sell: another item in the slot by now isn't listed", LastChat():find("isn't there anymore", 1, true) ~= nil and #Game.listings[11], 3)
Game.Wait(1)
PickRow("Odd Thing")
Game.Click(form.list)
Answer(TRADING_HOUSE_RESULT_LISTING_LIMIT)
Check("sell: refused by the store", LastChat():find("Couldn't list", 1, true) ~= nil)

-- Your listings ------------------------------------------------------------------------------------------
Store.ShowPage("listings")
page = AdvancedTraderStorePageListings
Check("listings: three", #Store.GetListings(11).items, 3)
Check("  together", page.status:GetText(), "3 of 30 listings used, asking 1" .. "50,000 gold together")
Store.Listings.Cancel(Store.GetListings(11).items[1])
Check("listings: asks before taking one down", Game.dialog.text:find("48,000", 1, true) ~= nil)
Game.AnswerDialog(1)
Answer()
Check("  gone", #Store.GetListings(11).items, 2)
Check("  said in chat", LastChat():find("Took down", 1, true) ~= nil)
Store.StepGuild(1)
Game.Wait(4)
Answer()
Check("listings: another guild has its own", #Store.GetListings(22).items, 0)
Check("  and says there are none", page.empty.hidden, false)
Game.cannotSell = true
Store.StepGuild(1)
Check("listings: a store you can't sell in", page.status:GetText(), "You can't sell in this store")
Game.cannotSell = nil
Game.Click(page.items.rows[1], MOUSE_BUTTON_INDEX_RIGHT)
Game.Choose("See what others ask for it")
Game.Wait(4)
Check("listings: what others ask", Store.IsPageShown("browse") and Store.GetLastSearch().text:sub(1, 1), '"')
if Game.IsWaiting() then Answer() end
Game.CloseStore()

-- A count is never what's cut off.
do
    local shown = {}
    local function Part(name) return { SetTexture = function() end, SetColor = function() end, SetHeight = function() end,
        SetText = function(_, text) shown[name] = text end } end
    local row = { icon = Part("icon"), name = Part("name"), note = Part("note") }
    local item = { name = "Blueprint: Alinor Bookshelf", stackCount = 1200, quality = 4 }
    Store.Widgets.FillItemCell(row, item, "", 400)
    Check("count: after a name that fits", shown.name, "Blueprint: Alinor Bookshelf |cE0DED1x1,200|r")
    Store.Widgets.FillItemCell(row, item, "", 200)
    Check("  not after one that's too long; there's the column", shown.name, "Blueprint: Alinor Bookshelf")
    item.stackCount = 1
    Store.Widgets.FillItemCell(row, item, "", 200)
    Check("  none for a single one", shown.name, "Blueprint: Alinor Bookshelf")
end

-- The columns of a list are where their headings are.
for page, list in pairs({ Browse = "results", Sell = "items", Listings = "items" }) do
    local control = Store.window:GetNamedChild("Page" .. page)
    local row = control[list].rows[1]
    for _, column in ipairs({ "Deal", "Price", "UnitPrice", "Time", "Total", "StackCount" }) do
        local cell, heading = row and row:GetNamedChild(column), control.header:GetNamedChild(column)
        if cell and heading then
            Check("columns: " .. page .. " " .. column, select(3, cell:GetRect()), (select(3, heading:GetRect())))
        end
    end
end

-- From the bank -------------------------------------------------------------------------------------------
Game.bags = {
    [BAG_BACKPACK] = { [0] = { link = Game.Link(9), count = 3 } }, [BAG_VIRTUAL] = {},
    [BAG_BANK] = { [0] = { link = Game.Link(1), count = 50 }, [3] = { link = Game.Link(4), count = 1, bound = true } },
    [BAG_SUBSCRIBER_BANK] = { [0] = { link = Game.Link(2), count = 200 }, [1] = { link = Game.Link(3), count = 1 } },
}
Game.stores, Game.listings = { [11] = {}, [22] = {} }, { [11] = {}, [22] = {} }
Game.chatter = { CHATTER_START_BANK, CHATTER_START_TRADINGHOUSE }
Check("bank: a new user starts with it", AT.defaults.storeSellBag, "bank")
AT.sv.storeLastGuild, AT.sv.storeSellBag, AT.sv.storeBankerTab = 22, "bank", "sell"
Game.log = {}
Game.OnTalk()
Game.OpenStore()
page = AdvancedTraderStorePageSell
form = page.panel.form
Game.Wait(4)
if Game.IsWaiting() then Answer() end
Check("bank: is what a banker's store starts with", #Store.GetSellItems(BAG_BANK) .. " " .. page.items.rows[1].item.name, "3 Rosin")
PickRow("Rosin")
Check("  said where it is", form.picked.note:GetText(), "200 in your bank")
Game.Type(form.quantity, "80")
Game.Click(form.list)
Check("bank: the next one can be listed at once", form.picked.name:GetText() == "Dreugh Wax" and Store.Sell.CanList())
Check("  the window stays", Store.IsPageShown("sell") and Store.IsAtBank())
Game.Type(form.quantity, "50")
Game.Click(form.list)
Check("  both count as listings", Store.CountRequests("post"), 2)
Game.Wait(4)
Check("bank: back in the store, and in the right guild's", GetInteractionType() == INTERACTION_TRADINGHOUSE and Game.selected, 22)
Check("  the item has been taken out", Game.bags[BAG_SUBSCRIBER_BANK][0].count, 120)
Answer()
Check("  and is listed before the next is fetched", #Game.listings[22] .. " " .. Game.listings[22][1].count .. " " .. Game.listings[22][1].price, "1 80 240000")
Game.Wait(4)
Answer()
Check("  then that one", #Game.listings[22] .. " " .. tostring(Game.bags[BAG_BANK][0]), "2 nil")
Answer()
Check("  your listings are known again", #Store.GetListings(22).items, 2)
Check("  and counted", page.panel.counts:GetText(), "2 of 30 listings used")
Check("  the game's bank window never showed", not Game.bankWindow)
Check("  its function is its own again", rawget(PLAYER_INVENTORY, "GetBankInventoryType") == nil)
Check("  nothing stays behind in the backpack", #Store.GetSellItems(BAG_BACKPACK), 1)

-- Another guild, where all your listings are taken. Its store is only selected after the cooldown.
local bankBefore = Game.bags[BAG_SUBSCRIBER_BANK][0].count
for i = 1, 30 do Game.listings[11][i] = { id = 900 + i, link = Game.Link(1), count = 1, price = 10, time = 5000 } end
local known = Store.GetListings(11)
if known then known.max = nil end -- as if they were never read
Game.cooldown = 3000
Store.SelectGuild(11)
PickRow("Rosin")
Check("bank: not before your listings in the new guild are known", form.problem:GetText(), "Counting your listings here...")
Game.Click(form.list)
Game.Wait(4)
Answer()
Check("  all taken, so nothing leaves the bank", form.problem:GetText() .. " " .. Game.bags[BAG_SUBSCRIBER_BANK][0].count,
    "All 30 of your listings here are taken " .. bankBefore)
Store.SelectGuild(22)
Game.Wait(4)
if Game.IsWaiting() then Answer() end
Game.cooldown = 3000
Store.SelectGuild(11)
PickRow("Rosin")
Check("  the second time it's known at once", form.problem:GetText(), "All 30 of your listings here are taken")
table.remove(Game.listings[11])
Game.Wait(4)
Answer()
Check("  and one that was sold meanwhile is noticed", Store.Sell.CanList() and page.panel.counts:GetText(), "29 of 30 listings used")
Game.Type(form.quantity, "10")
Game.Click(form.list)
Store.ListItem(11, Store.GetSellItems(BAG_BANK, "Rosin")[1], 10, 5, 1,
    function(success, errorText, listed) Store.OnListed(listed, success, errorText) end) -- as if clicked too early
AnswerAll()
Check("bank: the last free listing is used once, the other item stays there", #Game.listings[11] .. " "
    .. bankBefore - Game.bags[BAG_SUBSCRIBER_BANK][0].count, "30 10")
Check("  and it says why", table.concat(Game.chat, " "):find("all 30 of your listings there are taken", 1, true) ~= nil)
Game.listings[11] = {}
Store.SelectGuild(22)
Game.Wait(4)
if Game.IsWaiting() then Answer() end

Game.isBankQuiet = true
PickRow("Rosin")
Game.items[2].looks = 1
Store.Preview(page.items.rows[1].item)
Check("bank: something in it can be previewed", Game.preview, "Rosin 1")
Game.Click(form.list)
Check("  going there to list it ends that", Store.IsPreviewing() == false and Game.preview == nil)
Check("  and none starts on the way", Store.CanPreview(page.items.rows[1].item), false)
Game.items[2].looks = nil
Game.Wait(4)
Answer()
Answer()
Check("bank: also when the game doesn't say it's open", #Game.listings[22], 3)
Game.isBankQuiet = nil

Game.isBankStuck = true
PickRow("Crafting Motif 12: Axes")
Game.Click(form.list)
Game.Wait(12)
Check("bank: an item that doesn't move", LastChat():find("couldn't be moved", 1, true) ~= nil)
Check("  the store is open again", Store.IsAtStore() and Store.CountRequests("post"), 0)
Game.isBankStuck = nil

Game.bagSize = 0
PickRow("Crafting Motif 12: Axes")
Game.Click(form.list)
Check("bank: a full backpack is noticed before leaving", LastChat():find("your backpack is full", 1, true) ~= nil and not Store.IsAtBank())
Game.bagSize = nil

PickRow("Crafting Motif 12: Axes")
Game.Click(form.list)
Game.Wait(0.3)
ESO_STORE_SYSTEM.keyboardRootScene:Hide()
Check("bank: closed on the way, it says where the item is", LastChat():find("the store was closed. It's in your backpack now", 1, true) ~= nil)
Check("  it is", #Store.GetSellItems(BAG_BACKPACK), 2)
Check("  the store counts as closed", Store.isOpen, false)
Game.Wait(2)
Check("  the talk with the banker is over", Game.interaction == nil)
Check("  and the window doesn't come back", Store.IsPageShown("sell") or Store.isOpen, false)
Check("  and nothing is left over", rawget(PLAYER_INVENTORY, "GetBankInventoryType") == nil and not Game.bankWindow and not Store.IsAtBank())

Game.OnTalk()
Game.OpenStore()
Check("bank: opens again", Store.IsPageShown("sell") and Store.isOpen)
Game.Wait(4)
if Game.IsWaiting() then Answer() end
Game.log = {}
ESO_STORE_SYSTEM.keyboardRootScene:Hide()
Check("  without a visit to the bank only the store is ended", table.concat(Game.log, ", "), "ended store")

Game.bags[BAG_BANK][0] = { link = Game.Link(1), count = 5 }
Game.OnTalk()
Game.OpenStore()
Game.Wait(4)
if Game.IsWaiting() then Answer() end
PickRow("Dreugh Wax")
Game.Click(form.list)
Game.Wait(4)
Answer()
Answer()
Game.log = {}
ESO_STORE_SYSTEM.keyboardRootScene:Hide()
Game.Wait(1)
Check("bank: after a visit both are ended, the bank first", table.concat(Game.log, ", "), "chose line 1, ended bank")
Check("  and the conversation is over", Game.interaction == nil)

Game.bags[BAG_BANK][0] = { link = Game.Link(1), count = 5 }
Game.OnTalk()
Game.OpenStore()
Game.Wait(4)
if Game.IsWaiting() then Answer() end
PickRow("Dreugh Wax")
Game.isDeaf = true
Game.Click(form.list)
Game.Wait(2)
Check("bank: when the game ends the conversation the window closes", Store.isOpen, false)
Game.isDeaf = nil
Game.Wait(1)

Game.Click(page.craftBag)
Check("bank: the bag chosen last is remembered", AT.sv.storeSellBag, "craftBag")
AT.sv.storeSellBag = "bank"

-- Several listings from one stack ------------------------------------------------------------------------
Game.bags = {
    [BAG_BACKPACK] = { [0] = { link = Game.Link(1), count = 50 }, [1] = { link = Game.Link(5), count = 1 } },
    [BAG_BANK] = { [0] = { link = Game.Link(1), count = 5 } }, [BAG_SUBSCRIBER_BANK] = {},
    [BAG_VIRTUAL] = { [2] = { link = Game.Link(2), count = 900 } },
}
Game.stores, Game.listings = { [11] = {}, [22] = {} }, { [11] = {}, [22] = {} }
Game.OnTalk()
Game.OpenStore()
Game.Wait(4)
if Game.IsWaiting() then Answer() end
local function Times() return form.times.edit:GetText() .. " of " .. form.timesCaption:GetText() end
-- Answers what's asked until nothing is under way anymore.

local function Listed(guildId)
    local texts = {}
    for i, entry in ipairs(Game.listings[guildId]) do texts[i] = entry.count .. " for " .. entry.price end
    return table.concat(texts, ", ")
end
Game.Click(page.backpack)
PickRow("Dreugh Wax")
Game.Type(form.unitPrice, "1000")
Game.Type(form.quantity, "50")
Check("several: the whole stack is one listing", Times() .. " " .. tostring(form.timesSlider.enabled), "1 of Listings false")
form.timesSlider:SetValue(2)
Check("  the wheel doesn't move its slider", form.timesSlider:GetValue(), 1)
Game.Type(form.quantity, "12")
Check("  12 at a time, up to four", Times() .. " " .. form.list.label:GetText(), "1 of Listings of 12, up to 4 List it")
Game.Type(form.times, "9")
Game.Type(form.quantity, "12")
Check("  not more than that", Times(), "4 of Listings of 12, up to 4")
Check("  what it all brings", form.profit:GetText(), "You get 44,160 (4 x 11,040)")
Check("  the total is that of one", form.totalCaption:GetText() .. " " .. form.total.edit:GetText(), "Total of each listing 12000")
Check("  the fees of all", form.fees:GetText():gsub("\n", ", "), "Listing fee 480, Store's cut 3,360")
Game.Type(form.quantity, "25")
Check("  a larger quantity, fewer listings", Times(), "2 of Listings of 25, up to 2")
Game.Type(form.quantity, "12")
form.timesSlider:SetValue(3)
Check("  the slider", Times() .. " " .. form.list.label:GetText(), "3 of Listings of 12, up to 4 List it 3 times")
Check("  E lists them all", Game.Press("UI_SHORTCUT_PRIMARY") and Store.CountRequests("post"), 3)
Check("  the row says how many are to come", page.items.rows[1].item.name .. page.items.rows[1].note:GetText(), "Dreugh WaxBeing listed, 3 to go...")
AnswerAll()
Check("  each its own listing", Listed(22) .. Listed(11), "12 for 12000, 12 for 12000, 12 for 12000")
Check("  the rest stays", Game.bags[BAG_BACKPACK][0].count, 14)
Check("  one quantity is remembered", AT.sv.lastQuantities["NA Megaserver"]["1"], 12)
PickRow("Dreugh Wax")
Check("  the next time starts with one", Times(), "1 of Listings")
Game.Type(form.quantity, "7")
Game.Type(form.times, "2")
Game.Click(form.list)
AnswerAll()
Check("several: until the stack is used up", tostring(Game.bags[BAG_BACKPACK][0]), "nil")

local guildId = Store.guildId
for i = 1, 22 do table.insert(Game.listings[guildId], { id = i, link = Game.Link(3), count = 1, price = 5, time = 9000 }) end
Game.Click(page.craftBag)
PickRow("Rosin")
Game.Type(form.quantity, "100")
Check("several: no more than there are listings left", Times(), "1 of Listings of 100, up to 3")
Game.Type(form.times, "3")
Game.Click(form.list)
AnswerAll()
Check("  from the craft bag", #Game.listings[guildId] .. " " .. Game.bags[BAG_VIRTUAL][2].count, "30 600")
Game.listings[guildId] = {}

PickRow("Rosin")
Game.Type(form.quantity, "200")
Game.Type(form.times, "3")
Game.Click(form.list)
Game.Wait(1)
Answer()
Game.Wait(1)
Answer(TRADING_HOUSE_RESULT_LISTING_LIMIT)
Check("several: refused by the store, it says so once", LastChat():find("(1 more not listed)", 1, true) ~= nil)
AnswerAll()
Check("  and the rest isn't tried", #Game.listings[guildId] .. " " .. Store.CountRequests("post"), "1 0")
PickRow("Rosin")
Check("  the item can be listed again", Store.Sell.CanList())
Game.listings[guildId] = {}

Game.Click(page.bank)
local inBackpack = #Store.GetSellItems(BAG_BACKPACK) -- with the Rosin that was refused
PickRow("Dreugh Wax")
Game.Type(form.quantity, "1")
form.timesSlider:SetValue(5)
Game.Click(form.list)
AnswerAll()
Check("several: from the bank", #Game.listings[guildId] .. " " .. tostring(Game.bags[BAG_BANK][0]), "5 nil")
Check("  nothing stays behind in the backpack", #Store.GetSellItems(BAG_BACKPACK), inBackpack)
Check("  the store is open", Store.IsAtStore() and Store.IsPageShown("sell"))

Game.bags[BAG_BANK][0] = { link = Game.Link(1), count = 5 }
Game.Click(page.bank)
PickRow("Dreugh Wax")
Game.Type(form.quantity, "1")
Game.Type(form.times, "5")
Game.Click(form.list)
Game.Wait(4)
Answer()
ESO_STORE_SYSTEM.keyboardRootScene:Hide()
Game.Wait(2)
Check("several: closed on the way, the rest stays in the bank", Store.CountRequests("post") .. " " .. (Game.bags[BAG_BANK][0].count >= 3 and "there" or "gone"), "0 there")
AT.sv.storeSellBag = "bank"

-- At a trader --------------------------------------------------------------------------------------------
Game.isKiosk, Game.chatter = true, { CHATTER_START_TRADINGHOUSE }
AT.sv.storeSkipTraderDialog = true
Game.OnTalk()
Check("trader: straight to the store", Game.log[#Game.log], "chose line 1")
Game.chatter = { CHATTER_START_BANK, CHATTER_START_TRADINGHOUSE }
local before = #Game.log
Game.OnTalk()
Check("  not at a banker", #Game.log, before)
Game.OpenStore()
Check("trader: opens at the page for buying", Store.IsPageShown("browse"))
Game.chatter = { CHATTER_START_TRADINGHOUSE }
Game.CloseStore()
Game.OnTalk()
Game.OpenStore()
Store.ShowPage("sell")
Check("trader: no bank there, so the backpack", Store.IsBankAvailable() == false and page.items.rows[1].item.bagId, BAG_BACKPACK)
Game.Click(page.bank)
Check("  and it can't be chosen", AT.sv.storeSellBag, "bank")
Game.CloseStore()
Game.isKiosk = nil

-- The buttons on top, and other addons ------------------------------------------------------------------------
Open()
Answer()
Game.Click(AdvancedTraderStoreTabSell)
Check("tabs: Sell", Store.IsPageShown("sell"))
Game.Click(AdvancedTraderStoreTabListings)
Check("tabs: My listings", Store.IsPageShown("listings"))
Game.Click(AdvancedTraderStoreTabBrowse)
Check("tabs: Buy", Store.IsPageShown("browse"))
Game.CloseStore()

-- The Sell page's icons and groups -----------------------------------------------------------------------
Stock()
Game.bags = {
    [BAG_BACKPACK] = {
        [0] = { link = Game.Link(1), count = 50 }, [1] = { link = Game.Link(5), count = 1 },
        [2] = { link = Game.Link(3), count = 1 }, [3] = { link = Game.Link(8), count = 4 },
        [4] = { link = Game.Link(9), count = 3 }, [5] = { link = Game.Link(6), count = 1 },
    },
    [BAG_VIRTUAL] = { [2] = { link = Game.Link(2), count = 900 } },
}
AT, Store = Game.Login(saved)
AT.sv.storeBankerTab = "sell"
Game.OpenStore()
Answer()
page = AdvancedTraderStorePageSell
local function Rows()
    local rows = {}
    for _, row in ipairs(page.items.rows) do
        if not row.hidden then rows[#rows + 1] = { row.anchors[1][5], row.name:GetText(), row } end
    end
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    return rows
end
local function RowNames()
    local names = {}
    for i, row in ipairs(Rows()) do names[i] = row[2]:gsub(" |c%x+x[%d,]+|r$", "") end
    return table.concat(names, ", ")
end
Check("count: after the name", Rows()[1][2], "Dreugh Wax |cE0DED1x" .. Rows()[1][3].item.stackCount .. "|r")
Check("  not for a single one", Rows()[3][2], "Bow of Testing")
local function Icon(rowName, i) return _G["AdvancedTraderStorePageSell" .. rowName .. "Choice" .. i] end
Check("icons: everything at first", RowNames(),
    "Dreugh Wax, Crafting Motif 12: Axes, Bow of Testing, Axe of Testing, Recipe: Soup, Odd Thing")
Check("  nothing to choose below it", page.types.label:GetText() .. tostring(Icon("Types", 1)), "Allnil")
Game.Click(Icon("Categories", 5))
Check("icons: a category", RowNames(), "Crafting Motif 12: Axes, Recipe: Soup")
Check("  its name", page.types.label:GetText(), "Consumables")
Game.Click(Icon("Types", 3))
Check("  a type in it", RowNames(), "Recipe: Soup")
Check("  its name too", page.types.label:GetText():find("Consumables: ", 1, true), 1)
Game.Type(page.filter, "motif")
Check("  together with a name", RowNames(), "")
Check("  says there's nothing", page.none:IsHidden(), false)
Game.Type(page.filter, "")
Game.Click(Icon("Categories", 2))
Check("  another category starts with all of its types", RowNames(), "Bow of Testing, Axe of Testing")
Check("  with as many icons as it has types", Icon("Types", 6):IsHidden() == false and Icon("Types", 7):IsHidden())
Game.Click(page.craftBag)
Check("icons: the craft bag starts with everything", RowNames() .. " " .. page.types.label:GetText(), "Rosin All")
Game.Click(Icon("Categories", 9))
Check("  and has its own categories", RowNames() .. " " .. page.types.label:GetText(), "Rosin Style Materials")

-- What they're set to is remembered for each bag.
Game.Click(page.backpack)
Check("remembered: the other bag's category", RowNames(), "Bow of Testing, Axe of Testing")
Game.Click(Icon("Categories", 5))
Game.Click(Icon("Types", 3))
Game.CloseStore()
Game.OpenStore()
Check("  the type, at the next opening", RowNames(), "Recipe: Soup")
Check("  with the icons showing it", page.types.label:GetText():find("Consumables: ", 1, true), 1)
Game.Click(page.craftBag)
Check("  the craft bag's own", RowNames() .. " " .. page.types.label:GetText(), "Rosin Style Materials")
AT.sv.storeSellFilters.backpack = { category = 9999, itemType = 9999 }
Game.Click(page.backpack)
Check("  one the game no longer has: everything", page.types.label:GetText(), "All")
AT.sv.storeSellFilters = {}
Game.Click(page.backpack)
Game.CloseStore()

AutoCategory = Game.MakeAutoCategory({
    [ITEMTYPE_WEAPON] = { "Gear", 10 }, [ITEMTYPE_RACIAL_STYLE_MOTIF] = { "Books", 90 }, [ITEMTYPE_RECIPE] = { "Books", 90 },
})
Game.OpenStore()
Game.Click(page.backpack)
Check("groups: AutoCategory's, in its order", RowNames(), "Books (2), Crafting Motif 12: Axes, Recipe: Soup, "
    .. "Gear (2), Bow of Testing, Axe of Testing, Others (2), Dreugh Wax, Odd Thing")
local asked = AutoCategory.asked
Game.Type(page.filter, "testing")
Check("  with a name", RowNames(), "Gear (2), Bow of Testing, Axe of Testing")
Check("  without asking again", AutoCategory.asked, asked)
Game.Type(page.filter, "")
Game.Click(Rows()[1][3])
Check("groups: a click closes one", RowNames(), "Books (2), Gear (2), Bow of Testing, Axe of Testing, Others (2), Dreugh Wax, Odd Thing")
Check("  in AutoCategory too", AutoCategory.IsCategoryCollapsed(1, "Books"))
Game.Type(page.filter, "motif")
Check("  but a name is found in it", RowNames(), "Books (1), Crafting Motif 12: Axes")
Game.Type(page.filter, "")
Game.Click(Rows()[1][3])
Check("  and another click opens it", #Rows(), 9)
Game.Click(Rows()[2][3])
Check("groups: an item in one is picked", page.panel.form.picked.name:GetText(), "Crafting Motif 12: Axes")
Game.Click(Rows()[1][3])
Check("  and stays when its group is closed", page.panel.form.picked.name:GetText(), "Crafting Motif 12: Axes")
Game.Click(Rows()[1][3])
Game.Click(Rows()[3][3])
Game.Press("UI_SHORTCUT_PRIMARY")
Check("  after the last one of a group comes the next group's first", page.panel.form.picked.name:GetText(), "Bow of Testing")
Answer()
AutoCategory.saved.bags[1].isUngroupedHidden = true
Store.ShowPage("listings")
Store.ShowPage("sell")
Check("groups: what's hidden in the bag is hidden here", RowNames():find("Others", 1, true) == nil and #Rows() > 3)
AutoCategory.Enabled = false
Store.ShowPage("listings")
Store.ShowPage("sell")
Check("groups: none when AutoCategory is off", RowNames():find("(", 1, true) == nil and #Rows() > 3)
Game.CloseStore()
AutoCategory = nil

-- The types on the Buy page.
Open()
Answer()
Search({ category = "Jewelry" })
Check("buy: types as icons", AdvancedTraderStorePageBrowse.types.label:GetText(), "Jewelry")
Game.Click(AdvancedTraderStorePageBrowseTypesChoice3)
Check("  a click searches for one", Store.GetLastSearch().subcategory, "EquipType" .. EQUIP_TYPE_RING)
Check("  and says which", AdvancedTraderStorePageBrowse.types.label:GetText(), "Jewelry: Ring")
Game.Click(AdvancedTraderStorePageBrowseTypesChoice1)
Check("  back to all", Store.GetLastSearch().subcategory == nil)
Search({ category = "AllWeapons" })
Check("  none in a category without types", AdvancedTraderStorePageBrowseTypesChoice1:IsHidden())
Game.CloseStore()

-- The guilds are in the order of the guild menu, whatever order the store has them in.
local guilds = Game.guilds
Game.guilds = { { 33, "A Trader's Guild" }, { 22, "Moonlit Market" }, { 11, "Dawn Patrol" } }
Game.stores[33], Game.listings[33] = {}, {}
Open()
Answer()
local guildNames = {}
for i, entry in ipairs(Store.window.guild.comboBox.items) do guildNames[i] = entry.name end
Check("guilds: in the order of the guild menu, others last", table.concat(guildNames, ", "),
    "Dawn Patrol, Moonlit Market, A Trader's Guild")
Check("  starts with the first", Store.guildId, 11)
Game.Click(AdvancedTraderStoreNextGuild)
Check("  the arrow goes to the next one in the list", Store.guildId, 22)
Game.CloseStore()
Game.guilds = guilds

-- As CraftStore and EsoTradingHub use the game's own store window, which is never made.
Stock()
AT, Store = Game.Login()
AT.sv.storeBankerTab = "browse"
TRADING_HOUSE = { initialized = false, RebuildSearchResultsPage = function(self) return #self.searchResultsList end }
EsoTradingHub = {}
local hubRead = 0
EVENT_MANAGER:RegisterForEvent("CSEE", EVENT_TRADING_HOUSE_RESPONSE_RECEIVED, function()
    return TRADING_HOUSE.searchResultsList.dataTypes
end)
EVENT_MANAGER:RegisterForEvent("EsoTradingHub", EVENT_TRADING_HOUSE_RESPONSE_RECEIVED, function()
    TRADING_HOUSE:RebuildSearchResultsPage()
    TRADING_HOUSE.pageNumberLabel:SetText(1)
    TRADING_HOUSE.menuBar:SetHidden(true)
    hubRead = hubRead + 1
end)
Game.OpenStore()
Answer()
Check("other addons: no error, and EsoTradingHub reads the results", hubRead, 1)
Check("  and so do we", #Store.GetResults(11, Store.GetLastSearch()).items, 9)
Game.CloseStore()
TRADING_HOUSE, EsoTradingHub = nil, nil

-- Where the window and the tooltips are ------------------------------------------------------------------------
GuiRoot.rect = { 0, 0, 2341, 1317 }
Open()
Answer()
Search({ category = "AllWeapons", sort = "price" })
local function Hover()
    local row = Store.window:GetNamedChild("PageBrowse").results.rows[1]
    row.handlers.OnMouseEnter(row)
    local anchor = ItemTooltip.anchor
    return row, anchor[2], (anchor[4] == LEFT and row:GetLeft() or row:GetRight()) + anchor[3]
end
Check("place: at the right edge", Store.window:GetRight(), 2341 - 12)
Check("  room for two tooltips of the game on the left", Store.window:GetLeft() >= 2 * 416 + 20)
local row, point, edge = Hover()
Check("tooltip: left of the window", point == RIGHT and edge, Store.window:GetLeft() - 6)
Check("  of the item", ItemTooltip.link, row.item.link)
Check("  compared with what you wear", ItemTooltip.compared, true)
row.handlers.OnMouseExit(row)
Check("  gone again", ItemTooltip.shown, false)
Store.window:ClearAnchors()
Store.window:SetAnchor(TOPLEFT, GuiRoot, TOPLEFT, 30, 40)
Store.window.handlers.OnMoveStop(Store.window)
_, point, edge = Hover()
Check("place: dragged to the left, the tooltip is on the right", point == LEFT and edge, Store.window:GetRight() + 6)
Open(Game.Logout())
Check("  stays there after the next login", Store.window:GetLeft() .. " " .. Store.window:GetTop(), "30 40")
AT.sv.storeWindowPosition = false
Store.PlaceWindow()
Check("  and can be put back", Store.window:GetRight(), 2341 - 12)
Check("  can be dragged", Store.window.movable, true)
for _, page in ipairs({ "browse", "sell", "listings" }) do
    Store.ShowPage(page)
    local areas = Game.GetMouseAreas(Store.window)
    local _, left, top, right, bottom = unpack(areas[#areas]) -- the window's own
    local onBar, below = 0, 0
    for x = left + 1, right - 1, 5 do
        for y = top + 1, bottom - 1, 5 do
            for _, area in ipairs(areas) do
                if x >= area[2] and x <= area[4] and y >= area[3] and y <= area[5] then
                    if area[1] == Store.window then
                        if y < top + 60 then onBar = onBar + 1 else below = below + 1 end
                    end
                    break
                end
            end
        end
    end
    Check("  by the bar on top, " .. page, onBar > 100)
    Check("  and nowhere below it", below, 0)
end
Store.ShowPage("browse")

GuiRoot.rect = { 0, 0, 1920, 1080 }
Open()
Answer()
Search({ category = "AllWeapons", sort = "price" })
Hover()
Check("tooltip: no comparison where it doesn't fit", ItemTooltip.shown and ItemTooltip.compared, false)

-- Reloading the interface with the bank open
Game.log = {}
ReloadUI("ingame")
Check("reload: at once when no bank is open", table.concat(Game.log, ", "), "reload ingame")
Game.log, Game.isBankLeftOpen = {}, true
ReloadUI("ingame")
Check("reload: not while the bank counts as open", not table.concat(Game.log):find("reload"))
Game.Wait(4)
Check("  the bank is closed first", table.concat(Game.log, ", "), "ended store, reload ingame")

-- Previewing items ---------------------------------------------------------------------------------------
GuiRoot.rect = { 0, 0, 2341, 1317 }
Game.items[10] = { name = "Oak Chair", type = ITEMTYPE_FURNISHING, quality = 3, price = 900, looks = 3 }
Game.items[11] = { name = "Praxis: Oak Table", type = ITEMTYPE_RECIPE, quality = 3, price = 2000, looks = 1 }
Offer(11, 10, 1, 800, 5000)
Offer(11, 11, 1, 1500, 5000)
Open()
Answer()
Search({ category = "AllItems", sort = "price" })
local function Row(pageName, name)
    for _, control in ipairs(Store.window:GetNamedChild("Page" .. pageName)[pageName == "Browse" and "results" or "items"].rows) do
        if not control.hidden and control.item.name == name then return control end
    end
    error("no row for " .. name)
end
local function Leave(control) control.handlers.OnMouseExit(control) end
local function IsMarked(control)
    local color = Store.Widgets.COLORS.rowOn
    return table.concat(control.background.center, " ") == table.concat(color, " ")
end
local function State()
    local listed = {}
    for i, control in ipairs(AdvancedTraderStorePageBrowse.results.rows) do listed[i] = control.hidden and "-" or control.item.id end
    return table.concat(listed, " ") .. Store.GetSearchKey(Store.GetLastSearch()) .. Store.guildId .. tostring(Store.window:IsHidden())
end

local chair, soup = Row("Browse", "Oak Chair"), Row("Browse", "Recipe: Soup")
local before, asked = State(), SearchCount()
soup.handlers.OnMouseEnter(soup)
Check("preview: no key for what has no preview", Game.Press("UI_SHORTCUT_QUINARY"), false)
Check("  and the usual mouse pointer", Game.cursor ~= MOUSE_CURSOR_PREVIEW)
Leave(soup)
Game.Click(soup)
Check("  nor a click", Game.preview == nil)
Leave(soup)
chair.handlers.OnMouseEnter(chair)
Check("preview: the pointer shows it's possible", Game.cursor, MOUSE_CURSOR_PREVIEW)
Check("  the key previews", Game.Press("UI_SHORTCUT_QUINARY") and Game.preview, "Oak Chair 1")
Check("  beside the window, which stays", Game.previewPaddings[1] == 0 and not Store.window:IsHidden()
    and 2341 - Game.previewPaddings[2], Store.window:GetLeft())
Check("  in the middle of that space", Game.previewCenter[1], Store.window:GetLeft() / 2)
Check("  the tooltip makes room", ItemTooltip.shown, false)
Check("  the item is marked", IsMarked(chair))
Leave(chair)
local plan = Row("Browse", "Praxis: Oak Table")
plan.handlers.OnMouseEnter(plan)
Check("  no tooltip over it from another item", ItemTooltip.shown, false)
Game.Click(plan)
Check("  a click previews the next one, a furnishing plan", Game.preview, "Praxis: Oak Table 1")
Check("  only that one is marked", IsMarked(plan) and not IsMarked(Row("Browse", "Oak Chair")))
Check("  the key ends it", Game.Press("UI_SHORTCUT_QUINARY") and Game.preview == nil and IsInteractionUsingInteractCamera())
Check("preview over: the store is as before", State() == before and SearchCount() == asked)
Check("  the same item is marked, with its tooltip", IsMarked(plan) and ItemTooltip.shown and ItemTooltip.link, plan.item.link)
Leave(plan)
Check("  no key without an item", Game.Press("UI_SHORTCUT_QUINARY"), false)

Game.Click(chair)
Leave(chair)
Game.LeaveTo("base")
Check("escape: ends the preview, not the store", Game.preview == nil and Store.IsPageShown("browse") and State(), before)
Game.LeaveTo("base")
Check("  the next one closes the store", Store.IsPageShown("browse"), false)
Game.OpenStore()
Game.Wait(4)
if Game.IsWaiting() then Answer() end
Game.Click(Row("Browse", "Oak Chair"))
Game.LeaveTo("inventory")
Check("  another menu's key still leaves the store", Game.preview == nil and Store.IsPageShown("browse"), false)
Check("  nothing holds on to Escape", MAIN_MENU_MANAGER:HasBlockingScene(), false)

Game.OpenStore()
Game.Wait(4)
if Game.IsWaiting() then Answer() end
Game.Click(Row("Browse", "Oak Chair"))
Store.window:ClearAnchors()
Store.window:SetAnchor(TOPLEFT, GuiRoot, TOPLEFT, 0, 40)
Store.window.handlers.OnMoveStop(Store.window)
Check("dragged: the preview goes to the other side", Game.previewPaddings[1] == Store.window:GetRight() and Game.previewPaddings[2], 0)
Store.EndPreview()
Store.window:ClearAnchors()
Store.window:SetAnchor(TOPLEFT, GuiRoot, TOPLEFT, 470, 40)
Game.Click(Row("Browse", "Oak Chair"))
Check("no room: the window is hidden", Store.window:IsHidden())
Check("  the whole screen is used", Game.previewPaddings[1] + Game.previewPaddings[2], 0)
Check("  its other keys do nothing", Game.Press("UI_SHORTCUT_PRIMARY") or Game.Press("UI_SHORTCUT_TERTIARY")
    or Game.Press("UI_SHORTCUT_NEGATIVE") or Game.Press("UI_SHORTCUT_QUATERNARY"), false)
Check("  one shows it over the preview", Game.Press("UI_SHORTCUT_SECONDARY") and Game.preview == "Oak Chair 1" and not Store.window:IsHidden())
Game.Press("UI_SHORTCUT_SECONDARY")
Check("  the key brings it back", Game.Press("UI_SHORTCUT_QUINARY") and not Store.window:IsHidden() and State(), before)
Game.Click(Row("Browse", "Oak Chair"))
Game.CloseStore()
Game.OpenStore()
Check("  also when the store was closed meanwhile", Store.window:IsHidden() or Store.IsPreviewing(), false)
AT.sv.storeWindowPosition = false
Store.PlaceWindow()

-- Moving the window out of the way
Game.CloseStore()
Game.OpenStore()
Game.Wait(4)
if Game.IsWaiting() then Answer() end
local handle = Store.handle
Game.Click(Store.window.collapse)
Check("aside: not without a preview", Store.window:IsHidden() or not handle:IsHidden(), false)
Game.Click(Row("Browse", "Oak Chair"))
local paddings, middle = Game.previewPaddings, Game.previewCenter[1]
before = State()
Game.Click(Store.window.collapse)
Check("  the button hides the window", Store.window:IsHidden() and not handle:IsHidden())
Check("  the preview goes on, in the middle of the screen", Game.preview == "Oak Chair 1" and Game.previewPaddings[1]
    + Game.previewPaddings[2] == 0 and Game.previewCenter[1], 2341 / 2)
local over, under = { Store.window.collapse:GetRect() }, { handle.expand:GetRect() }
Check("  what brings it back is where the button was", under[1] <= over[1] and under[2] <= over[2] and under[3] >= over[3] and under[4] >= over[4])
Game.Click(handle.expand)
Check("  and brings it back", State() == before and handle:IsHidden() and Game.preview, "Oak Chair 1")
Check("  with the preview beside it again", Game.previewPaddings[1] == paddings[1] and Game.previewPaddings[2] == paddings[2]
    and Game.previewCenter[1], middle)
Check("  the key does both", Game.Press("UI_SHORTCUT_SECONDARY") and Store.window:IsHidden() and Game.Press("UI_SHORTCUT_SECONDARY")
    and Store.window:IsHidden(), false)
Game.Press("UI_SHORTCUT_SECONDARY")
Game.LeaveTo("base")
Check("  escape: the preview is over, the store is back", Game.preview == nil and State() == before and handle:IsHidden())
Game.Click(Row("Browse", "Oak Chair"))
Game.Click(Store.window.collapse)
Game.CloseStore()
Check("  nothing stays when the store is closed", handle:IsHidden() and not Store.IsWindowAside())
Game.OpenStore()
Game.Wait(4)
if Game.IsWaiting() then Answer() end
Check("  and it opens as always", Store.window:IsHidden() or Store.IsPreviewing(), false)

local oldBag, oldBank = Game.bags[BAG_BACKPACK], Game.bags[BAG_BANK]
Game.bags[BAG_BACKPACK] = { [1] = { link = Game.Link(10), count = 1 }, [2] = { link = Game.Link(1), count = 5 } }
Store.ShowPage("sell")
Game.Wait(4)
if Game.IsWaiting() then Answer() end
Game.Click(AdvancedTraderStorePageSell.backpack)
Game.Click(Row("Sell", "Dreugh Wax"))
Leave(Row("Sell", "Dreugh Wax"))
Check("sell: a click still picks", Game.preview == nil)
Row("Sell", "Oak Chair").handlers.OnMouseEnter(Row("Sell", "Oak Chair"))
Check("  the key previews", Game.Press("UI_SHORTCUT_QUINARY") and Game.preview, "Oak Chair 1")
Check("  what's being offered stays", IsMarked(Row("Sell", "Dreugh Wax")))
Store.EndPreview()
Game.Click(Row("Sell", "Oak Chair"), MOUSE_BUTTON_INDEX_RIGHT)
Game.Choose("Preview")
Check("  so does the menu", Game.preview, "Oak Chair 1")
Store.ShowPage("browse")
Check("  another page ends it", Game.preview == nil and not Store.IsPreviewing())
Game.CloseStore()
Game.bags[BAG_BACKPACK], Game.bags[BAG_BANK] = oldBag, oldBank

-- An item's pages on the sites, in the menus ----------------------------------------------------------------

do
    local LABELS = { "TTC: current listings", "TTC: price history", "ESO-Hub: prices and history" }
    local function CountEntries()
        local count = 0
        for _, entry in ipairs(Game.menu) do
            for _, label in ipairs(LABELS) do if entry[1] == label then count = count + 1 end end
        end
        return count
    end
    local known, opened, address = true, nil, nil
    local oldBag, oldCVar = Game.bags[BAG_BACKPACK], GetCVar
    Game.bags[BAG_BACKPACK] = { [1] = { link = Game.Link(1, 77), count = 5 } }
    Game.OpenStore()
    Store.ShowPage("sell")
    Game.Wait(4)
    if Game.IsWaiting() then Answer() end
    Game.Click(AdvancedTraderStorePageSell.backpack)
    local function OpenMenu() Game.Click(Row("Sell", "Dreugh Wax"), MOUSE_BUTTON_INDEX_RIGHT) end

    OpenMenu()
    Check("sites: none without their addons", CountEntries(), 0)
    TamrielTradeCentre_ItemInfo = { New = function() return { ID = known and 5 or nil } end }
    TamrielTradeCentrePrice = { SearchOnline = function(_, info) opened = "search " .. info.ID end,
        PriceDetailOnline = function(_, info) opened = "history " .. info.ID end }
    LibEsoHubPrices = { GetItemPriceData = function() return known and {} or nil end, internal = { fallbackStrings = {} } }
    function GetCVar() return "en" end
    function RequestOpenUnsafeURL(url) address = url end
    OpenMenu()
    Check("  all three on the Sell page", CountEntries(), 3)
    Game.Choose(LABELS[1])
    Check("  TTC's listings", opened, "search 5")
    Game.Choose(LABELS[2])
    Check("  TTC's history", opened, "history 5")
    Game.Choose(LABELS[3])
    Check("  ESO-Hub", address, "https://eso-hub.com/en/trading-addon-redirect/1:301:50:0:0:0:0:0:0:77")
    known = false
    OpenMenu()
    Check("  none for an item they don't know", CountEntries(), 0)
    LibEsoHubPrices.internal.fallbackStrings[1] = "1:32:1:0:0:0:0:0:0:0"
    OpenMenu()
    Game.Choose(LABELS[3])
    Check("  ESO-Hub's list for the craft bag", address, "https://eso-hub.com/en/trading-addon-redirect/1:32:1:0:0:0:0:0:0:0")
    known = true
    Store.ShowPage("browse")
    Game.Wait(4)
    if Game.IsWaiting() then Answer() end
    Game.Click(AdvancedTraderStorePageBrowse.results.rows[1], MOUSE_BUTTON_INDEX_RIGHT)
    Check("  all three on the Buy page", CountEntries(), 3)
    Game.CloseStore()
    TamrielTradeCentre_ItemInfo, TamrielTradeCentrePrice, LibEsoHubPrices, RequestOpenUnsafeURL = nil, nil, nil, nil
    GetCVar = oldCVar
    Game.bags[BAG_BACKPACK] = oldBag
end

-- "Show" has what the category can be filtered by ---------------------------------------------------------
Open()
Answer()
local function ShowChoices()
    local filter, names = AdvancedTraderStorePageBrowse.left:GetNamedChild("Unknown"), {}
    if filter:IsHidden() then return "hidden" end
    for i, item in ipairs(filter.field.comboBox.items) do names[i] = item.name end
    return table.concat(names, ", ")
end
local BOTH = "Everything, Only what I don't have yet"
local ALL_CHOICES = BOTH .. ", Only unresearched traits, Only uncollected set pieces"
for _, case in ipairs({
    { "AllItems", ALL_CHOICES }, { "AllWeapons", ALL_CHOICES }, { "Jewelry", ALL_CHOICES }, { "AllConsumables", BOTH },
    { "Consumable" .. ITEMTYPE_RACIAL_STYLE_MOTIF, BOTH }, { "AllMaterials", BOTH }, { "Consumable" .. ITEMTYPE_POTION, "hidden" },
    { "AllFurnishings", "hidden" }, { "AllCompanionEquipment", "hidden" }, { "Trophy", "hidden" },
}) do
    Search({ category = case[1], sort = "price" })
    Check("show: choices for " .. case[1], ShowChoices(), case[2])
end
local function After(from, unknown, to)
    Search({ category = from, unknown = unknown, sort = "price" })
    Game.Click(AdvancedTraderStorePageBrowse.groups[to])
    return tostring(Store.GetLastSearch().category) .. " " .. tostring(Store.GetLastSearch().unknown)
end
Check("  another category drops what it doesn't have", After("AllWeapons", "collection", 5), "AllConsumables nil")
Check("  and keeps what it has", After("AllWeapons", "any", 5), "AllConsumables any")
Check("  none at all for furniture", After("AllConsumables", "any", 8), "AllFurnishings nil")
Check("  a saved search with one is marked", Store.GetSearchProblems({ category = "AllFurnishings", unknown = "any" })[1],
    "there's nothing like that to learn or collect in this category")
Search({ category = "AllItems", sort = "price" })

-- What's known about the price, below the listing form ----------------------------------------------------
local function Details()
    local details = AdvancedTraderStorePageSell.panel.form.details
    if details:IsHidden() then return "hidden" end
    local lines = { details.caption.text }
    for _, child in ipairs(details.children) do
        if child.name and child.text and type(child.name) == "table" and not child:IsHidden() then
            lines[#lines + 1] = child.name.text .. " " .. child.text.text
        end
    end
    return #lines .. " " .. lines[1] .. " / " .. tostring(lines[2]) .. " / " .. tostring(lines[#lines])
end
local WHOLE = "9 Prices for one / Suggested 3,500 to 4,500 / Your guilds 3,690 (43 sold)"
oldBag = Game.bags[BAG_BACKPACK]
Game.bags[BAG_BACKPACK] = { [1] = { link = Game.Link(1), count = 5 }, [2] = { link = Game.Link(7, 120000), count = 1 },
    [3] = { link = Game.Link(9), count = 3 } }
for _, height in ipairs({ 1080, 900, 800 }) do
    GuiRoot.rect = { 0, 0, 1920, height }
    Open()
    Answer()
    Store.ShowPage("sell")
    Game.Wait(4)
    if Game.IsWaiting() then Answer() end
    Game.Click(AdvancedTraderStorePageSell.backpack)
    Game.Click(Row("Sell", "Dreugh Wax"))
    if height == 1080 then
        Check("details: all sources, then each", Details(), WHOLE)
        Game.Click(Row("Sell", "Odd Thing"))
        Check("  none without a price", Details(), "hidden")
        Game.Click(Row("Sell", "Sealed Woodworking Writ"))
        Check("  a writ's are for all of it", Details():match("Prices[^/]*"), "Prices for the whole writ ")
        local form = AdvancedTraderStorePageSell.panel.form
        local last = form.details:GetNamedChild("Detail8")
        Check("  above the listings used", select(4, last:GetRect()) <= select(2, AdvancedTraderStorePageSell.panel.counts:GetRect()))
        Check("  below the button and its note", select(2, form.details:GetRect()) >= select(4, form.problem:GetRect()))
    else
        Check("  what doesn't fit is left out, screen " .. height, Details(),
            height == 900 and "4 Prices for one / TTC 3,640 to 4,500 / Your guilds 3,690 (43 sold)" or "hidden")
    end
end
Game.bags[BAG_BACKPACK] = oldBag

-- The page used last ---------------------------------------------------------------------------------------
Open()
for _, key in ipairs({ "listings", "browse", "sell" }) do
    Store.ShowPage(key)
    Game.CloseStore()
    Game.OpenStore()
    Check("page: opens again on " .. key, Store.IsPageShown(key))
end
local function SellPage() return AdvancedTraderStorePageSell end
Game.Click(SellPage().backpack)
Game.Click(_G.AdvancedTraderStorePageSellCategoriesChoice5)
Game.Click(SellPage().header:GetNamedChild("Name"))
local lastText = SellPage().types.label:GetText()
Check("page: a category was chosen", lastText, "Consumables")
AT, Store = Game.Login(Game.Logout())
Game.isKiosk = true
Game.OpenStore()
Store.ShowPage("sell")
Check("  the Sell page's category after a login", SellPage().types.label:GetText(), lastText)
Check("  and its order", AT.sv.storeSellSort.key .. tostring(AT.sv.storeSellSort.descending), "namefalse")
local lastName = nil
for _, row in ipairs(SellPage().items.rows) do
    if not row.hidden and row.item and not row.item.isHeading then
        if lastName then Check("  " .. row.item.name .. " after " .. lastName, lastName:lower() <= row.item.name:lower()) end
        lastName = row.item.name
    end
end
Store.ShowPage("browse")
Check("  a trader's opens for buying", Store.IsPageShown("browse"))
Store.ShowPage("listings")
Game.CloseStore()
Game.isKiosk = nil
Game.OpenStore()
Check("  which changes nothing at the banker, also after a login", Store.IsPageShown("sell"))
Game.CloseStore()

-- Every page fits in the window ---------------------------------------------------------------------------
local function Outside()
    local bad = {}
    local left, top, right, bottom = Store.window:GetRect()
    for _, control in ipairs(Game.controls) do
        if control ~= Store.window and #control.anchors > 0 and control.controlType ~= CT_TEXTURE then
            local l, t, r, b = control:GetRect()
            if l < left - 1 or t < top - 1 or r > right + 1 or b > bottom + 1 or r < l or b < t then
                bad[#bad + 1] = string.format("%s (%d %d %d %d)", control.controlName, l, t, r, b)
            end
        end
    end
    return table.concat(bad, ", ")
end
-- The numbers the pages calculate with have to be the ones in the XML.
local function SizesDiffer()
    local browse, sell = AdvancedTraderStorePageBrowse, AdvancedTraderStorePageSell
    local beside = sell.panel:GetWidth() + 10 + sell.craftBag:GetLeft() + sell.craftBag:GetWidth() - sell.backpack:GetLeft() + 10 + 130 + 10
    return browse:GetWidth() - Store.pageWidth .. " " .. browse:GetHeight() - Store.pageHeight .. " "
        .. browse.left:GetHeight() - (Store.pageHeight - 68) .. " " .. browse.right:GetHeight() - (Store.pageHeight - 68) .. " " .. beside
end
for _, size in ipairs({ { 1920, 1080 }, { 1280, 800 }, { 2560, 1440 } }) do
    GuiRoot.rect = { 0, 0, size[1], size[2] }
    Open()
    Answer()
    for _, name in ipairs({ "sell", "listings", "browse" }) do
        Store.ShowPage(name)
        Game.Wait(4)
        if Game.IsWaiting() then Answer() end
    end
    Search({ category = "AllWeapons", sort = "price" })
    Check(string.format("size %dx%d: the pages know their size", size[1], size[2]), SizesDiffer(), "0 0 0 0 824")
    local ok, problem = pcall(Game.Arrange)
    Game.arranging = nil
    Check(string.format("size %dx%d: nothing else is measured during arranging", size[1], size[2]), ok or problem, true)
    Check(string.format("size %dx%d: everything is inside the window", size[1], size[2]), Outside(), "")
end

-- Every line that can be seen is at least a pixel on the screen. A fifth of it lost is a border that's missing.
for _, scale in ipairs({ 0.5, 0.82, 1, 1.6 }) do
    Game.uiScale = scale
    Open(Game.Logout())
    Answer()
    for _, name in ipairs({ "sell", "listings" }) do
        Store.ShowPage(name)
        Game.Wait(4)
        if Game.IsWaiting() then Answer() end
    end
    local thin, lines = {}, 0
    for _, control in ipairs(Game.controls) do
        if control.controlType == CT_BACKDROP then
            local _, top, _, bottom = control:GetRect()
            local isLine = (control.controlName or ""):find("Line$") ~= nil
            local size = isLine and bottom - top or control.edge and control.edge[4] ~= 0 and control.edgeSize
            if size then
                lines = lines + 1
                if size * scale < 1 or size > 2.1 then thin[#thin + 1] = control.controlName end
            end
        end
    end
    Check("lines: a whole pixel at scale " .. scale, lines > 40 and table.concat(thin, ", "), "")
end
Game.uiScale = nil

-- A place saved when the window or the screen had another size.
GuiRoot.rect = { 0, 0, 2337, 1314 }
AT.sv.storeWindowPosition = { left = 938, top = 700 }
Store.PlaceWindow()
Check("place: a saved one that sticks out is moved in", Store.window:GetRight() <= 2337 and Store.window:GetTop() + Store.window:GetHeight() <= 1314)
AT.sv.storeWindowPosition = false

-- The layout in the XML files -----------------------------------------------------------------------------
local known, unknown = { ["00000000"] = true }, {}
for _, hex in pairs(Store.Widgets.HEX_COLORS) do known[hex] = true end
for hex in pairs(Game.xmlColors) do
    if not known[hex] then unknown[#unknown + 1] = hex end
end
Check("xml: every color is one of Widgets.lua's", table.concat(unknown, ", "), "")

local used, unused = {}, {}
for _, path in ipairs({ "Templates.xml", "Browse.xml", "Sell.xml", "Listings.xml", "Window.xml", "Widgets.lua", "Browse.lua",
    "Sell.lua", "Listings.lua", "Window.lua" }) do
    local file = io.open("store/" .. path, "rb")
    local text = file:read("*a"):gsub('<%u%a+ name="AdvancedTrader_%w+"', "")
    file:close()
    for name in text:gmatch("[=( ]\"(AdvancedTrader_%w+)\"") do used[name] = true end
end
for name in pairs(Game.templates) do
    if not used[name] then unused[#unused + 1] = name end
end
Check("xml: no template that isn't used", table.concat(unused, ", "), "")

print(failures == 0 and "All passed" or failures .. " FAILED")
os.exit(failures == 0 and 0 or 1)
