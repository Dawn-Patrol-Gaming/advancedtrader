-- Compares the client's price file with ESO-Hub's and TTC's own files, on this computer's real data. Lua
-- loads their files itself here, so the client's readers are checked by something else than themselves.
--   luajit scripts/test_market.lua answers <live folder> <file>
--       writes what TTC has saved about items as if the addon had answered, for the next step
--   client\tests\Win64\Release\bin\attests.exe -real <live folder> <file>
--   luajit scripts/test_market.lua compare <live folder> <folder with AdvancedTraderData>
-- NOTE: the data belongs to the two sites. Nothing of it goes into the repository.

local mode, LIVE, target = arg[1], arg[2], arg[3]
assert(target, "see the top of this file")

local hub = {}
LibEsoHubPrices = { internal = { AddPriceData = function(_, part)
    for key, text in pairs(part.data) do hub[key] = text end
end } }
for i = 1, 4 do dofile(LIVE .. "/AddOns/LibEsoHubPrices/PriceDataNA" .. i .. ".lua") end
TamrielTradeCentre, TamrielTradeCentrePrice = {}, {}
dofile(LIVE .. "/AddOns/TamrielTradeCentre/PriceTableNA.lua")
TamrielTradeCentrePrice:LoadPriceTableNA()
dofile(LIVE .. "/AddOns/TamrielTradeCentre/ItemLookUpTable_EN.lua")
TamrielTradeCentre:LoadItemLookUpTable()
dofile(LIVE .. "/SavedVariables/TamrielTradeCentre.lua")

-- Every item TTC has saved with both its link and TTC's own numbers for it.
local saved, savedCount = {}, 0
local function Collect(node)
    if type(node) ~= "table" then return end
    if node.ItemLink and node.ID then
        local f = {}
        for n in node.ItemLink:match("item:([%d:]+)"):gmatch("%d+") do f[#f + 1] = n end
        local key = table.concat({ f[1], f[2], f[3], f[7], f[8], f[9], f[10], f[11], f[12], f[21] }, ":")
        if not saved[key] then
            -- The enchantment is part of some names ("... of Health") but not of the key; those can't be compared.
            saved[key] = node
            savedCount = savedCount + 1
        end
        return
    end
    for _, child in pairs(node) do Collect(child) end
end
Collect(TamrielTradeCentreVars)

local function ShortKey(key) return (key:gsub(":0:0:0:0:0:0:0$", "")) end

if mode == "answers" then
    local specialType, nameOf = {}, {}
    for name, numbers in pairs(TamrielTradeCentre.ItemLookUpTable) do
        for special, id in pairs(numbers) do specialType[id], nameOf[id] = special, name end
    end
    -- One of the game's trait types for each of TTC's numbers; good enough for finding the price again.
    local TRAITS = { [0] = 1, 2, 3, 4, 5, 6, 7, 8, 11, 12, 13, 14, 17, 18, 25, 9, 10, 22, 21, 23, nil, 31, 29, 32, 28, 30, 38, 40, 41, 36, 35, 34, 37, 39, 42 }
    local out = assert(io.open(target, "wb"))
    out:write('AdvancedTraderVars = { ["Default"] = { ["@test"] = { ["$AccountWide"] = { ["itemFacts"] = {\n')
    local n = 0
    local function Answer(text)
        n = n + 1
        out:write(string.format('[%d] = "%s",\n', n, (text:gsub('"', '\\"'))))
    end
    for key, e in pairs(saved) do
        local isWrit = e.ItemType == 60
        local itemKey = isWrit and key:match("^%d+:%d+:%d+") or ShortKey(key)
        Answer(table.concat({ itemKey, specialType[e.ID] or 0, e.ItemType or 0, e.TraitID and TRAITS[e.TraitID] or 0,
            e.Category2IDOverWrite and e.Category2IDOverWrite - 1 or 0, e.QualityID + 1, e.Level, e.Name }, ";"))
        if isWrit and e.MasterWritInfo then
            Answer("w" .. key .. ";" .. (nameOf[e.MasterWritInfo.RequiredItemID] or ""))
        end
    end
    out:write("} } } } }\n")
    out:close()
    print(savedCount .. " items, " .. n .. " answers written")
    return
end

-- The price file, through the addon's own code ----------------------------------------------------
collectgarbage()
local before, started = collectgarbage("count"), os.clock()
dofile(target .. "/AdvancedTraderData/Prices.lua")
local loadMs = (os.clock() - started) * 1000
collectgarbage()
print(string.format("Price file: loaded in %.0f ms, %.1f MB in memory", loadMs, (collectgarbage("count") - before) / 1024))

function zo_round(value) return math.floor(value + 0.5) end
function ZO_CommaDelimitNumber(value) return tostring(value) end
function GetWorldName() return "NA Megaserver" end
AdvancedTrader = { name = "AdvancedTrader" }
-- Both sites' addons count as turned off: every price below comes from the client's file.
TamrielTradeCentrePrice, LibEsoHubPrices, priceTable = nil, nil, TamrielTradeCentrePrice.PriceTable
assert(loadfile("Price.lua"))()

local failures, shown = 0, 0
local function Compare(what, got, want)
    if got == want or (got and want and math.abs(got - want) <= 0.0051 + want * 1e-9) then return true end
    failures = failures + 1
    shown = shown + 1
    if shown <= 20 then print("FAIL", what, "got " .. tostring(got), "expected " .. tostring(want)) end
end
local function Source(link, name)
    local details = AdvancedTrader.GetPriceDetails(link)
    for _, source in ipairs(details and details.sources or {}) do
        if source.name == name then return source end
    end
    return {}
end
local function Link(key)
    local f = {}
    for n in key:gmatch("%d+") do f[#f + 1] = n end
    return string.format("|H1:item:%s:%s:%s:0:0:0:%s:%s:%s:%s:%s:%s:0:0:0:0:0:0:0:0:%s|h|h", unpack(f))
end

-- Averages, lowest and highest, for items only ESO-Hub knows: they have to be ESO-Hub's own.
local spreadCount = 0
local function CompareSpread(what, spread, average, low, high, count)
    if not average or average == 0 then return Compare(what, spread and spread.average, nil) end
    spread = spread or {}
    Compare(what .. " average", spread.average, average)
    Compare(what .. " lowest", spread.lowest, math.min(low or average, average))
    Compare(what .. " highest", spread.highest, math.max(high or average, average))
    Compare(what .. " count", spread.count, count or 0)
end
local function CompareSpreads(key, v)
    local details = AdvancedTrader.GetPriceDetails(Link(key))
    if not details or details.guild or #details.sources ~= 1 then return end
    spreadCount = spreadCount + 1
    local sold, asked = AdvancedTrader.GetSpreads(Link(key))
    CompareSpread("ESO-Hub sales " .. key, sold, v.sla, v.sll, v.slm, v.sltl)
    CompareSpread("ESO-Hub listings " .. key, asked, v.a, v.l, v.m, v.tl)
end

local hubCount = 0
for key, text in pairs(hub) do
    local v = {}
    for name, value in text:gmatch("(%w+):(%d+)") do v[name] = tonumber(value) end
    local low, high = v.slsl or v.slsm, v.slsm or v.slsl
    if not low then low, high = v.sl or v.sm, v.sm or v.sl end
    local source = Source(Link(key), "ESO-Hub")
    Compare("ESO-Hub low " .. key, source.low, low)
    Compare("ESO-Hub high " .. key, source.high, high)
    Compare("ESO-Hub sale " .. key, source.sale, not low and v.sla or nil)
    Compare("ESO-Hub asking " .. key, source.asking, not low and not v.sla and v.a or nil)
    CompareSpreads(key, v)
    hubCount = hubCount + 1
end

local with, without, notListed = 0, 0, 0
for key, e in pairs(saved) do
    local node = priceTable.Data[e.ID]
    node = node and node[e.QualityID]
    node = node and node[e.Level]
    node = node and node[e.TraitID or -1]
    if node and e.Category2IDOverWrite then
        node = node[e.Category2IDOverWrite]
    elseif node and (e.ItemType == 7 or e.ItemType == 30) then
        node = node[table.concat(e.PotionEffects or {}, "|")]
    elseif node and e.MasterWritInfo then
        local w = e.MasterWritInfo
        node = node[w.RequiredItemID]
        node = node and node[w.RequiredQualityID or -1]
        node = node and node[w.NumVoucher]
        node = node and node[w.RequiredTraitID or -1]
    end
    local source = Source(Link(key), "TTC")
    local isWrit = e.ItemType == 60
    if node and node.A and not source.name and not isWrit and not hub[key] then
        notListed = notListed + 1 -- neither ESO-Hub nor the guilds know the item, so the client has no key for it
    elseif node and node.A then
        with = with + 1
        Compare("TTC low " .. key, source.low, node.S)
        Compare("TTC sale " .. key, source.sale, not node.S and node.SA or nil)
        Compare("TTC asking " .. key, source.asking, not node.S and not node.SA and node.A or nil)
    else
        without = without + 1
        Compare("TTC has no price " .. key, source.low or source.sale or source.asking, nil)
    end
end
print(string.format("ESO-Hub: %d items compared, %d of them with averages, lowest and highest", hubCount, spreadCount))
print(string.format("TTC: %d saved items; %d priced and compared, %d rightly without a price, %d only TTC knows",
    savedCount, with, without, notListed))
print(failures == 0 and "All the same" or failures .. " DIFFERENCES")
os.exit(failures == 0 and 0 or 1)
