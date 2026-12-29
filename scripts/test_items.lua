-- Offline test of Items.lua with a made-up game: luajit scripts/test_items.lua   (from the repo root)

local failures = 0
local function Check(what, got, want)
    local ok = got == want
    if not ok then failures = failures + 1 end
    print(string.format("%s  %s%s", ok and "ok  " or "FAIL", what,
        ok and "" or string.format(" (got %s, expected %s)", tostring(got), tostring(want))))
end

ARMORTYPE_NONE, ARMORTYPE_LIGHT, ARMORTYPE_MEDIUM, ARMORTYPE_HEAVY = 0, 1, 2, 3
EVENT_PLAYER_ACTIVATED, SI_TOOLTIP_ITEM_NAME = 1, "<<1>>"
local language, world, inCombat, clock = "en", "NA Megaserver", false, 0
local asked, onActivated, tick = {}, nil, nil

function GetCVar() return language end
function GetWorldName() return world end
function IsUnitInCombat() return inCombat end
function GetGameTimeMilliseconds() clock = clock + 1 return clock end
function zo_callLater(callback) callback() end
function zo_strformat(_, name) return (name:gsub("%^.*", "")) end
function GetItemLinkName(link) asked[#asked + 1] = link return link:find(":300:") and "Odd; Name^n" or "Rough Maple^ns" end
function GetItemLinkItemType() return 2, 300 end
function GetItemLinkRequiredLevel() return 50 end
function GetItemLinkRequiredChampionPoints(link) return link:find(":363:50") and 160 or 0 end
function GetItemLinkTraitInfo() return 18, "description" end
function GetItemLinkArmorType(link) return link:find(":363:50") and ARMORTYPE_MEDIUM or ARMORTYPE_NONE end
function GetItemLinkQuality() return 4 end
function GenerateMasterWritBaseText(link)
    asked[#asked + 1] = link
    if link:find("item:119705") then return "Consume to start quest:\nCraft an Essence of Health with the following Properties:\nx" end
    if link:find("item:1:") then return nil end
    return "Craft a Rubedite Helm; Quality: Epic; Trait: Divines"
end
EVENT_MANAGER = {
    RegisterForEvent = function(_, _, _, callback) onActivated = callback end,
    UnregisterForEvent = function() end,
    RegisterForUpdate = function(_, _, _, callback) tick = callback end,
    UnregisterForUpdate = function() tick = nil end,
}

SLASH_COMMANDS = {}
function ZO_CommaDelimitNumber(number) return (tostring(number):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) end
local printed = {}
-- What /atitems says, in one text.
local function Command()
    printed = {}
    SLASH_COMMANDS["/atitems"]("")
    return table.concat(printed, " | ")
end

local sv = { itemFacts = {}, itemFactsDone = 0, itemFactsFor = 0 }
local function Login(ticks)
    asked, onActivated, tick = {}, nil, nil
    AdvancedTrader = { name = "AdvancedTrader", sv = sv,
        Print = function(text, ...) printed[#printed + 1] = string.format(text, ...) end }
    assert(loadfile("Price.lua"))()
    assert(loadfile("Items.lua"))()
    AdvancedTrader.InitializeItems()
    if onActivated then onActivated() end
    local count = 0
    while tick and count < ticks do
        tick()
        count = count + 1
    end
    return count
end

Login(5)
Check("no file from the client: nothing happens", #sv.itemFacts, 0)
Check("  /atitems says so", Command(), "No file from the AdvancedTrader client, so no item names are looked up.")

AdvancedTraderData = { format = 3, region = "NA", wantedId = 7, items = {}, writs = {}, subtypes = "", wanted = {
    "71198:30:1 500:363:50 300:4:1", "54339:308:50:0:0:0:0:0:0:66309 w119694:5:1:28:194:4:48:16:26:78000",
    "w119705:5:1:199:19:3:1:0:0:50000 w1:5:1:2:3:4:5:6:7:8" } }
Login(100)
Check("all answered, in one text", table.concat(sv.itemFacts, "|"),
    "71198:30:1;300;2;18;0;4;50;Rough Maple^500:363:50;300;2;18;2;4;210;Rough Maple^300:4:1;300;2;18;0;4;50;Odd  Name" ..
    "^54339:308:50:0:0:0:0:0:0:66309;300;2;18;0;4;50;Rough Maple" ..
    "^w119694:5:1:28:194:4:48:16:26:78000;Rubedite Helm^w119705:5:1:199:19:3:1:0:0:50000;Essence of Health" ..
    "^w1:5:1:2:3:4:5:6:7:8;")
Check("item link", asked[1], "|H1:item:71198:30:1:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0|h|h")
Check("potion link", asked[4], "|H1:item:54339:308:50:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0:0:66309|h|h")
Check("writ link", asked[5], "|H1:item:119694:5:1:0:0:0:28:194:4:48:16:26:0:0:0:0:0:0:0:0:78000|h|h")
Check("  has as many numbers as a real one", select(2, asked[5]:match("item:([%d:]+)"):gsub("%d+", "")), 21)
Check("/atitems without a total from an older client", Command(),
    "Item names: 7 of 7 asked this session are answered (all answered).")
Login(100)
Check("next login, same questions: nothing asked again", #asked, 0)
Check("  /atitems: done", Command(), "Item names: 7 of 7 asked this session are answered (all answered).")
Check("  answers stay for the client", #sv.itemFacts, 1)

-- Many questions, over two sessions
local words = {}
for i = 1, 1000 do words[i] = i + 1000 .. ":30:1" end
AdvancedTraderData.wantedId, AdvancedTraderData.wanted = 8, { table.concat(words, " ", 1, 500), table.concat(words, " ", 501) }
AdvancedTraderData.wantedOpen = 31250
inCombat = true
Login(3)
Check("new questions: old answers are dropped", #sv.itemFacts, 0)
Check("nothing is asked in combat", #asked, 0)
Check("  /atitems: paused", Command(), "Item names: 0 of 1,000 asked this session are answered (paused in combat). | " ..
    "About 31,250 left in all. The client reads the answers and asks the next ones after a /reloadui or logout.")
inCombat = false
Login(4)
local first = sv.itemFactsDone
Check("a few per tick", first > 0 and first < 200, true)
Check("  /atitems: under way", Command(), string.format("Item names: %d of 1,000 asked this session are answered (being answered). | " ..
    "About %s left in all. The client reads the answers and asks the next ones after a /reloadui or logout.",
    first, ZO_CommaDelimitNumber(31250 - first)))
Login(1000)
Check("  /atitems: this session's done", Command(), "Item names: 1,000 of 1,000 asked this session are answered (all answered). | " ..
    "About 30,250 left in all. The client reads the answers and asks the next ones after a /reloadui or logout.")
Check("goes on where it stopped", #asked, 1000 - first)
Check("all done", sv.itemFactsDone, 1000)
local longest, answers = 0, 0
for _, text in ipairs(sv.itemFacts) do
    longest = math.max(longest, #text)
    answers = answers + select(2, text:gsub("[^%^]+", ""))
end
Check("no text longer than the game saves", longest <= 1900, true)
Check("every answer once", answers, 1000)

language = "de"
AdvancedTraderData.wantedId = 9
Login(10)
Check("other languages: nothing asked", #asked, 0)
Check("  /atitems says why", Command(), "Item names are only looked up while the game is in English.")
language, world = "en", "EU Megaserver"
sv.itemFacts = { "kept" }
Login(10)
Check("other megaserver: nothing asked", #asked, 0)
Check("  answers kept", sv.itemFacts[1], "kept")

print(failures == 0 and "All passed" or failures .. " FAILED")
os.exit(failures == 0 and 0 or 1)
