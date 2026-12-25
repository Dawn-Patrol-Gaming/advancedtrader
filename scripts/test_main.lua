-- Offline test of Main.lua: what's saved is kept per server, and older data is taken over.
--   luajit scripts/test_main.lua [the game's zo_savedvars.lua]        (from the repo root)
-- Without the game's file a small stand-in for ZO_SavedVars is used.

local failures = 0
local function Check(name, got, expected)
    if expected == nil then expected = true end
    if got ~= expected then failures = failures + 1 end
    print(got == expected and "ok    " .. name
        or string.format("FAIL  %s (got %s, expected %s)", name, tostring(got), tostring(expected)))
end

local world, account = "NA Megaserver", "@me"
function GetWorldName() return world end
function GetDisplayName() return account end
function GetUnitName() return "Somebody" end
function GetCurrentCharacterId() return "1" end
EVENT_ADD_ON_LOADED = 1
local OnLoaded
EVENT_MANAGER = {
    RegisterForEvent = function(_, _, _, callback) OnLoaded = callback end,
    UnregisterForEvent = function() end,
}

local function CopyDefaults(target, defaults)
    for key, value in pairs(defaults) do
        if type(value) == "table" then
            target[key] = target[key] or {}
            CopyDefaults(target[key], value)
        elseif target[key] == nil then
            target[key] = value
        end
    end
end
if arg[1] then
    function ZO_ClearTable(t) for key in pairs(t) do t[key] = nil end end
    dofile(arg[1])
else
    ZO_SavedVars = {}
    function ZO_SavedVars:NewAccountWide(name, version, namespace, defaults, profile, displayName)
        assert(namespace == nil)
        local node = _G[name] or {}
        _G[name] = node
        for _, key in ipairs({ profile or "Default", displayName or GetDisplayName(), "$AccountWide" }) do
            node[key] = node[key] or {}
            node = node[key]
        end
        node.version = node.version or version
        CopyDefaults(node, defaults)
        return node
    end
end

local function Login(onWorld)
    world = onWorld
    dofile("AdvancedTrader.lua")
    for _, part in ipairs({ "Deals", "AGS", "Suggestions", "Tooltips", "Inventory", "History", "Items", "Store", "Settings" }) do
        AdvancedTrader["Initialize" .. part] = function() end
    end
    dofile("Main.lua")
    OnLoaded(nil, "AnotherAddon")
    OnLoaded(nil, "AdvancedTrader")
    return AdvancedTrader.sv
end

AdvancedTraderVars = nil
local sv = Login("NA Megaserver")
Check("new: starts with the defaults", sv.inventoryPriceType, "lowest")
sv.inventoryPriceType, sv.storeLastGuild = "highest", 11
sv = Login("EU Megaserver")
Check("another server: its own settings", sv.inventoryPriceType .. " " .. sv.storeLastGuild, "lowest 0")
sv.storeLastGuild = 22
Check("  the first one's are as they were", Login("NA Megaserver").storeLastGuild, 11)
Check("  nothing is saved without a server", AdvancedTraderVars.Default == nil)
account = "@other"
Check("another account: its own settings", Login("NA Megaserver").storeLastGuild, 0)
account = "@me"

local old = { version = 1, storeLastGuild = 33, showProfit = true, lastPrices = { ["NA Megaserver"] = { ["1"] = 4000 } } }
AdvancedTraderVars = { Default = { ["@me"] = { ["$AccountWide"] = old } } }
sv = Login("NA Megaserver")
Check("older data: is this server's now", sv.storeLastGuild == 33 and sv.showProfit)
Check("  with your last prices", sv.lastPrices["NA Megaserver"]["1"], 4000)
Check("  and new settings are added", sv.inventoryPriceType, "lowest")
Check("  the old place is empty", AdvancedTraderVars.Default == nil)
Check("  it stays at the next login", Login("NA Megaserver").storeLastGuild, 33)
Check("  the other server starts fresh", Login("EU Megaserver").storeLastGuild, 0)

print(failures == 0 and "All passed" or failures .. " FAILED")
os.exit(failures == 0 and 0 or 1)
