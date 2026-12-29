-- Offline test of AdvancedTraderTests, its rules and Addon Test Log: plays a while in the made-up game with them
-- turned on, saves, and reads the report.
--   luajit tests/test_tests.lua        (from the repo root; needs addontestlog beside this project)

package.path = "scripts/?.lua;" .. package.path
local Game = require("fakegame")
local TOOL = "../addontestlog/"

local failures = 0
local function Check(what, got, want)
    if want == nil then want = true end
    local ok = got == want
    if not ok then failures = failures + 1 end
    print(string.format("%s  %s%s", ok and "ok  " or "FAIL", what,
        ok and "" or string.format(" (got %s, expected %s)", tostring(got), tostring(want))))
end

-- What the made-up game doesn't have yet -------------------------------------------------------------------

local Control = getmetatable(GuiRoot)
function Control:GetNumChildren() return #self.children end
function Control:GetChild(i) return self.children[i] end
function Control:GetType() return self.controlType end
function Control:WasTruncated() return self.isTooLong == true end
function Control:GetColor() return unpack(self.color or { 1, 1, 1, 1 }) end
function Control:GetBottom() return (select(4, self:GetRect())) end

function GetGameTimeMilliseconds() return Game.clock * 1000 end
function GetFrameDeltaTimeMilliseconds() return Game.frameMs or 16 end
function GetAPIVersion() return 101051 end
function GetCVar() return "en" end
function GetItemLinkStacks(link)
    local function Count(bagId)
        local count = 0
        for _, slot in pairs(Game.bags[bagId]) do if slot.link == link then count = count + slot.count end end
        return count
    end
    return Count(BAG_BACKPACK), Count(BAG_BANK) + Count(BAG_SUBSCRIBER_BANK), Count(BAG_VIRTUAL)
end
ZO_SavedVars = { NewAccountWide = function(_, name, _, namespace, defaults, profile)
    assert(namespace == nil and profile == GetWorldName())
    local all = rawget(_G, name) or {}
    rawset(_G, name, all)
    all[profile] = all[profile] or { ["@me"] = { ["$AccountWide"] = defaults } }
    return all[profile]["@me"]["$AccountWide"]
end }
local Commit = ZO_ScrollList_Commit
function ZO_ScrollList_Commit(list)
    Commit(list)
    for _, entry in ipairs(list.data) do
        for _, row in ipairs(list.rows) do if not row.hidden and row.item == entry.data.item then entry.control = row end end
    end
end

-- Tooltips that know where they are: beside the window, where it has more room.
local function Tooltip(tooltip, offset)
    function tooltip.IsHidden() return tooltip.isShown ~= true end
    function tooltip.GetLeft()
        local window = Game.window()
        if window:GetLeft() >= 1920 - window:GetRight() then return window:GetLeft() - 6 - offset - 400 end
        return window:GetRight() + 6 + offset
    end
    function tooltip.GetRight() return tooltip.GetLeft() + 400 end
end
Tooltip(ItemTooltip, 0)
Tooltip(ComparativeTooltip1, 405)
local SetTooltip = InitializeTooltip
function InitializeTooltip(tooltip, ...) tooltip.isShown = true return SetTooltip(tooltip, ...) end

-- Scenes that tell more than one listener, and also when they're there and gone.
local isOnScreen = "hud"
local onScene = {}
local NewScene = ZO_InteractScene.New
local storeScene
ZO_InteractScene.New = function(...)
    local scene, callbacks = NewScene(...), {}
    storeScene = scene
    scene.callback = function(...) for _, callback in ipairs(callbacks) do callback(...) end end
    scene.RegisterCallback = function(_, _, callback) callbacks[#callbacks + 1] = callback end
    local Show, Hide = scene.Show, scene.Hide
    scene.Show = function(self) Show(self) isOnScreen = "advancedTraderStore" self.callback(nil, SCENE_SHOWN) end
    scene.Hide = function(self) Hide(self) isOnScreen = "hud" self.callback(nil, SCENE_HIDDEN) end
    return scene
end
local function MakeScene(name) return { GetName = function() return name end } end
function SCENE_MANAGER:GetScene(name) assert(name == "advancedTraderStore") return storeScene end
function SCENE_MANAGER:GetCurrentScene() return MakeScene(isOnScreen) end
function SCENE_MANAGER:RegisterCallback(event, callback) assert(event == "SceneStateChanged") onScene[1] = callback end

-- Things to trade ------------------------------------------------------------------------------------------

Game.items = {
    [1] = { name = "Dreugh Wax", type = ITEMTYPE_STYLE_MATERIAL, quality = 5, price = 4000 },
    [2] = { name = "Rosin", type = ITEMTYPE_STYLE_MATERIAL, quality = 5, price = 3000 },
    [5] = { name = "Bow of Testing", type = ITEMTYPE_WEAPON, quality = 3, price = 500, level = 50, cp = 160, trait = 3 },
    [7] = { name = "Table", type = ITEMTYPE_FURNISHING, quality = 4, price = 900, looks = 1 },
    [9] = { name = "Odd Thing", type = ITEMTYPE_TROPHY, quality = 1, vendor = 7 },
}
local nextId = 0
local function Offer(itemId, count, price, time)
    nextId = nextId + 1
    table.insert(Game.stores[11], { id = nextId, link = Game.Link(itemId), count = count, price = price, seller = "@seller", time = time })
end

local AT, Store
local function Login(saved)
    AT, Store = Game.Login(saved)
    AT.sv.lastPrices["NA Megaserver"] = AT.sv.lastPrices["NA Megaserver"] or { ["2"] = 2500 }
    rawset(_G, "AdvancedTraderVars", { ["NA Megaserver"] = {} })
    AT.historyBlocked = nil
    function AT.GetTooltipTexts(link)
        if not Game.Item(link).price then return nil end
        return "|c6EB5FFAdvancedTrader:|r 10 gold", { "Sales average: 10", "Your guilds: 9" }
    end
    rawset(_G, "AddonTestLog", nil)
    dofile(TOOL .. "AddonTestLog/AddonTestLog.lua")
    dofile("tests/AdvancedTraderTests/AdvancedTraderTests.lua")
    Game.Fire(EVENT_ADD_ON_LOADED, "SomethingElse")
    Game.Fire(EVENT_ADD_ON_LOADED, "AddonTestLog")
    Game.Fire(EVENT_ADD_ON_LOADED, "AdvancedTraderTests")
    Game.Fire(EVENT_PLAYER_ACTIVATED)
end
local function Settle(seconds)
    for _ = 1, 40 do
        Game.Wait(0.5)
        if Game.IsWaiting() then Game.Answer() end
    end
    Game.Wait(seconds or 2)
end
local function Row(list, name)
    for _, row in ipairs(list.rows) do if not row.hidden and row.item.name == name then return row end end
    error("no row " .. name)
end

-- A visit to the banker's store -----------------------------------------------------------------------------

Game.stores = { [11] = {}, [22] = {} }
Offer(1, 2, 5000, 900000)
Offer(1, 1, 4100, 100000)
Offer(2, 10, 45000, 700000)
Offer(5, 1, 100, 300000)
Offer(7, 1, 800, 400000)
Game.bags = {
    [BAG_BACKPACK] = { [0] = { link = Game.Link(1), count = 50 }, [1] = { link = Game.Link(5), count = 1 }, [2] = { link = Game.Link(9), count = 3 } },
    [BAG_BANK] = { [4] = { link = Game.Link(2), count = 20 } }, [BAG_SUBSCRIBER_BANK] = {},
    [BAG_VIRTUAL] = { [2] = { link = Game.Link(2), count = 900 } },
}
Login()
onScene[1](MakeScene("inventory"), nil, SCENE_SHOWN)
Game.chatter = { CHATTER_START_BANK, CHATTER_START_TRADINGHOUSE }
AT.sv.storeBankerTab, AT.sv.storeSellBag = "browse", "backpack"
Game.OnTalk()
Game.OpenStore()
Settle()
local browse = AdvancedTraderStorePageBrowse
for _, sort in ipairs({ "unitPrice", "price", "time", "deal" }) do
    Store.Browse.SetSearch({ category = "AllItems", sort = sort })
    Settle()
    Store.Browse.SetSearch({ category = "AllItems", sort = sort, descending = true })
    Settle()
end
Store.Browse.SetSearch({ category = "AllMaterials", qualityMin = 5, sort = "price" })
Settle()
Store.Browse.SetSearch({ category = "AllItems", dealMin = AT.DEAL_GOOD, sort = "price" })
Settle()
Store.Browse.SetSearch({ category = "AllItems", sort = "price" })
Settle()

local bow = Row(browse.results, "Bow of Testing")
ComparativeTooltip1.isShown = true
bow.handlers.OnMouseEnter(bow)
Game.Wait(1)
bow.handlers.OnMouseExit(bow)
local table7 = Row(browse.results, "Table")
Game.Click(table7)
Game.Wait(2)
Check("play: a preview", Store.IsPreviewing())
Store.ToggleWindow()
Game.Wait(1)
Store.ToggleWindow()
Game.Wait(1)
Store.EndPreview()
Game.Wait(1)

Store.SaveSearch(Store.GetLastSearch(), "Mine")
Store.Browse.SetSearch({ category = "AllMaterials" })
Settle()
Store.Browse.SetSearch(Store.GetSavedSearches()[1])
Settle()

Store.Browse.Buy(Row(browse.results, "Bow of Testing").item)
Game.AnswerDialog(2)
Store.Browse.Buy(Row(browse.results, "Bow of Testing").item)
Game.AnswerDialog(1)
Settle()
Check("play: bought", Game.gold, 49900)

Store.ShowPage("sell")
Settle()
local sell = AdvancedTraderStorePageSell
Game.Click(Row(sell.items, "Odd Thing"))
AT.sv.listingPriceType, AT.sv.listingPricePercent = "lowest", -5
Game.Click(Row(sell.items, "Dreugh Wax"))
AT.sv.listingPriceType, AT.sv.listingPricePercent = "average", 0
Game.Type(sell.panel.form.quantity, "10")
Game.Type(sell.panel.form.times, "3")
Check("play: three listings asked for", Game.Press("UI_SHORTCUT_PRIMARY"))
Settle()
Check("  made", #Game.listings[11], 3)
Game.Click(sell.bank)
Game.Click(Row(sell.items, "Rosin"))
Game.Type(sell.panel.form.quantity, "5")
Game.Press("UI_SHORTCUT_PRIMARY")
Settle(3)
Check("play: one from the bank", #Game.listings[11], 4)
Store.ShowPage("listings")
Settle()
Store.Listings.Cancel(AdvancedTraderStorePageListings.items.rows[1].item)
Game.AnswerDialog(1)
Settle()
Check("play: one taken down", #Game.listings[11], 3)
AT.GetTooltipTexts(Game.Link(1), 1)
AT.GetTooltipTexts(Game.Link(9), 1)
AT.sv.showTooltipSpreads = false
Game.frameMs = 420
Game.Wait(0.1)
Game.frameMs = nil
Game.Wait(4)
SCENE_MANAGER:Hide()
Game.Wait(3)
SLASH_COMMANDS["/testnote"]("the bow icon is too large")
Game.Fire(EVENT_LUA_ERROR, "user:/AddOns/AdvancedTrader/store/Made.lua:5: up")
Game.Fire(EVENT_LUA_ERROR, "user:/AddOns/AdvancedTrader/store/Made.lua:5: up")
ReloadUI("ingame")
local saved = Game.Logout()

-- The reload, and what the report says ------------------------------------------------------------------------

Game.clock = Game.clock + 60
Login(saved)
Game.Wait(1)
Game.Logout()

local function ToLua(value)
    if type(value) == "string" then return string.format("%q", value) end
    if type(value) ~= "table" then return tostring(value) end
    local parts = {}
    for key, inner in pairs(value) do parts[#parts + 1] = "[" .. ToLua(key) .. "]=" .. ToLua(inner) end
    return "{" .. table.concat(parts, ",") .. "}"
end
local path = (os.getenv("TEMP") or ".") .. "\\AdvancedTraderTests.lua"
local function Report(option)
    local file = assert(io.open(path, "wb"))
    file:write("AddonTestLogVars = ", ToLua(AddonTestLogVars), "\n")
    file:close()
    local pipe = io.popen('luajit "' .. TOOL .. 'report.lua" tests/rules.lua "' .. path .. '" ' .. (option or "") .. " 2>&1")
    local text, group, ids = pipe:read("*a"), "", {}
    pipe:close()
    for line in text:gmatch("[^\r\n]+") do
        group = line:match("^(%u[%u ]+)%f[%A]") or group
        local id = line:match("^  (%u%d+b?) ")
        if id and not ids[id] then ids[id] = group:sub(1, 6) end
    end
    os.remove(path)
    return ids, text
end

local ids, text = Report("log")
if arg[1] == "show" then print(text) end
for _, id in ipairs({ "S0", "B1", "B3", "L1", "L2", "L5", "C1", "C3", "C7", "D2", "D4", "E1", "E2", "F4", "G2", "K2", "M1", "M3", "M7", "F7",
    "F8", "F9", "N2", "A1", "A4", "T2", "F2", "N4" }) do
    Check("report: " .. id .. " passed", ids[id], "PASSED")
end
for _, id in ipairs({ "H1", "H2", "L2b", "M6", "N3", "K5", "F5" }) do Check("report: " .. id .. " not seen", ids[id], "NOT SE") end
Check("report: the error, once, as ours", text:find("%(2x%)  %* user:/AddOns/AdvancedTrader") ~= nil)
Check("report: the remark", text:find("the bow icon is too large", 1, true) ~= nil)
Check("report: a slow picture", text:find("420 ms after", 1, true) ~= nil)
local mistakes = text:match("MISTAKES IN WHAT WATCHES\n(.-)\n\n")
Check("report: nothing that watches made a mistake", mistakes, "  none")

-- Things going wrong have to show.
local first = AddonTestLogVars["NA Megaserver"]["@me"]["$AccountWide"].sessions[1]
local function Spoil(what, id, kind, IsWanted, field, value)
    local old, spoiled = nil, nil
    for _, entry in ipairs(first.entries) do
        if entry.k == kind and IsWanted(entry.d) and not spoiled then spoiled, old = entry, entry.d[field] entry.d[field] = value end
    end
    Check("spoiled: " .. what, spoiled and Report()[id] or "nothing to spoil", "FAILED")
    if spoiled then spoiled.d[field] = old end
end
local function Any() return true end
Spoil("not in order", "C3", "results", function(d) return d.shown > 1 end, "isSorted", false)
Spoil("wrong color", "C7", "results", function(d) return d.coloredRows > 0 end, "colorsRight", false)
Spoil("something outside the window", "B1", "layout", Any, "outside", { "PageSellBank" })
Spoil("paid too much", "E2", "bought", Any, "paid", 200)
Spoil("one of three not listed", "N2", "listed", function(d) return d.asked == 3 end, "good", 2)
Spoil("more gone than listed", "N2", "listed", function(d) return d.asked == 3 end, "after", { all = 0 })
Spoil("the bank's window shown", "K2", "bank visit", Any, "bankShown", true)
Spoil("window not back", "M7", "window aside", function(d) return not d.isAside end, "isWindowHidden", true)
Spoil("price details missing", "F7", "picked", function(d) return (d.lines or 0) > 0 and d.isRoom end, "areDetailsShown", false)
Spoil("a style page starting as a stack", "F8", "first quantity", function(d) return not d.isBulk end, "quantity", 3)
Spoil("a material starting at 1", "F8", "first quantity", function(d) return d.isBulk end, "quantity", 1)
Spoil("not the percentage that was set", "F9", "adjusted price", Any, "percent", 5)
Spoil("conversation not over", "B3", "closed", Any, "isTalkOver", false)
Spoil("tooltip over the window", "L2", "tooltip", Any, "side", "over")
Spoil("bank open at the reload", "L5", "reload", Any, "isBankOpen", true)

print(failures == 0 and "All passed" or failures .. " FAILED")
os.exit(failures == 0 and 0 or 1)
