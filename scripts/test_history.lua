-- Offline test of History.lua against a simulated game client and server:
--   luajit scripts/test_history.lua        (from the repo root)
--
-- The server has 30 days of sales per guild, answers 500 at a time and refuses requests during a
-- cooldown. The client's cache starts with whatever holes a test gives it. This proves the hole
-- finding, ordering and bookkeeping; it can't prove how the real server behaves.

local HOUR, DAY = 3600, 86400
local PAGE, COOLDOWN = 500, 240 -- as measured in game on 2026-12-22
local T0 = 1800000000

local env -- the simulated world, rebuilt by NewWorld

GUILD_HISTORY_EVENT_CATEGORY_TRADER = 3
GUILD_PRIVILEGE_TRADING_HOUSE = 2
GUILD_HISTORY_DATA_READY_STATE_INVALID_REQUEST = 0
GUILD_HISTORY_DATA_READY_STATE_ON_COOLDOWN = 1
GUILD_HISTORY_DATA_READY_STATE_READY = 2
GUILD_HISTORY_DATA_READY_STATE_RESPONSE_PENDING = 3
GUILD_HISTORY_CATEGORY_UPDATE_FLAG_NEW_INFO = 1
GUILD_HISTORY_CATEGORY_UPDATE_FLAG_RESPONSE_RECEIVED = 4
EVENT_GUILD_HISTORY_CATEGORY_UPDATED, EVENT_PLAYER_ACTIVATED, EVENT_PLAYER_DEACTIVATED = 101, 102, 103
SLASH_COMMANDS = {}
ZO_FlagHelpers = { MaskHasFlag = function(mask, flag) return mask % (flag * 2) >= flag end }

-- History.lua must never read an event. Any of these being called fails the test.
for _, name in ipairs({ "GetGuildHistoryTraderEventInfo", "GetGuildHistoryEventBasicInfo", "GetGuildHistoryEventId",
    "GetGuildHistoryEventTimestamp", "GetGuildHistoryEventIndicesForTimeRange" }) do
    _G[name] = function() error(name .. " was called: History.lua must not read events") end
end

function zo_round(value) return math.floor(value + 0.5) end
function ZO_CommaDelimitNumber(value) return tostring(value) end
function GetWorldName() return "NA Megaserver" end
function GetCVar() return "30" end
function GetTimeStamp() return math.floor(env.now) end
function GetGameTimeMilliseconds() return env.now * 1000 end
function GetFramerate() return 60 end
function GetFrameDeltaTimeMilliseconds() return 17 end
function IsUnitInCombat() return env.combat end
SCENE_MANAGER = { IsShowing = function() return env.windowOpen end }

EVENT_MANAGER = {}
function EVENT_MANAGER:RegisterForEvent(name, event, callback)
    if name:find("Names$") then env.saveNames = callback else env.events[event] = callback end
end
function EVENT_MANAGER:RegisterForUpdate(name, interval, callback)
    env.updates[name] = { interval = interval / 1000, nextAt = env.now + interval / 1000, callback = callback }
end
function EVENT_MANAGER:UnregisterForUpdate(name) env.updates[name] = nil end
function zo_callLater(callback, ms) env.later[#env.later + 1] = { at = env.now + ms / 1000, callback = callback } end

function GetNumGuilds() return #env.guilds end
function GetGuildId(i) return env.guilds[i].id end
function GetGuildName(id) return "Guild " .. id end
function DoesGuildHavePrivilege(id) return env.byId[id].trades end
function GetNumGuildHistoryEvents(id)
    local n = 0
    for _ in pairs(env.byId[id].cached) do n = n + 1 end
    return n
end

-- The unbroken stretches of a guild's cache: neighbouring server sales that are both cached.
-- "covered" marks periods confirmed by a reply even without a sale at the edge.
local function Stretches(guild)
    local ranges, current = {}, nil
    for i = #guild.sales, 1, -1 do
        local sale = guild.sales[i]
        if guild.cached[i] then
            if not current then
                current = { newestTime = sale.time, newestId = sale.id }
                ranges[#ranges + 1] = current
            end
            current.oldestTime, current.oldestId = sale.time, sale.id
        else
            current = nil
        end
    end
    if env.leaveOverlaps and #ranges > 0 then
        local r = ranges[1]
        ranges[#ranges + 1] = { newestTime = r.newestTime, newestId = r.newestId, oldestTime = r.newestTime, oldestId = r.newestId }
    end
    return ranges
end

function GetNumGuildHistoryEventRanges(id) return #Stretches(env.byId[id]) end
function GetGuildHistoryEventRangeInfo(id, _, i)
    local r = Stretches(env.byId[id])[i]
    return r.newestTime, r.oldestTime, r.newestId, r.oldestId
end
function DoesGuildHistoryEventCategoryHaveUpToDateEvents(id)
    local guild = env.byId[id]
    return guild.upToDate and (#guild.sales == 0 or guild.cached[#guild.sales] == true)
end

-- Requests -------------------------------------------------------------------------------------
local function Missing(request)
    local guild, list = env.byId[request.guildId], {}
    for i = #guild.sales, 1, -1 do
        local time = guild.sales[i].time
        if not guild.cached[i] and time <= (request.newest or math.huge) and time >= request.oldest
            and time >= env.now - 30 * DAY then
            list[#list + 1] = i
        end
    end
    return list
end

function CreateGuildHistoryRequest(guildId, category, newest, oldest)
    assert(category == 3 and oldest and (not newest or newest >= oldest), "bad request")
    env.nextRequest = env.nextRequest + 1
    env.requests[env.nextRequest] = { guildId = guildId, newest = newest, oldest = oldest }
    env.created[#env.created + 1] = guildId
    return env.nextRequest
end
function DestroyGuildHistoryRequest(id) env.requests[id] = nil return true end
function IsGuildHistoryRequestComplete(id)
    local request = env.requests[id]
    return request.answered == true and #Missing(request) == 0
end
function RequestMoreGuildHistoryEvents(id, queue)
    assert(queue == false)
    local request = assert(env.requests[id], "request was destroyed")
    env.calls = env.calls + 1
    if env.now - env.lastSent < COOLDOWN then return GUILD_HISTORY_DATA_READY_STATE_ON_COOLDOWN end
    env.lastSent = env.now
    env.sent = env.sent + 1
    if env.serverDown then return GUILD_HISTORY_DATA_READY_STATE_RESPONSE_PENDING end
    zo_callLater(function()
        local guild, missing = env.byId[request.guildId], Missing(request)
        for n = 1, math.min(PAGE, #missing) do guild.cached[missing[n]] = true end
        request.answered = true
        if not request.newest then guild.upToDate = true end
        env.events[EVENT_GUILD_HISTORY_CATEGORY_UPDATED](0, request.guildId, 3, 1 + 4)
    end, 1500)
    return GUILD_HISTORY_DATA_READY_STATE_RESPONSE_PENDING
end

-- World ----------------------------------------------------------------------------------------
-- salesPerDay per guild; isCached(ageInSeconds) says what the client already has.
local function NewWorld(guilds)
    env = { now = T0, guilds = {}, byId = {}, events = {}, updates = {}, later = {}, requests = {}, created = {},
        nextRequest = 0, lastSent = -1e9, calls = 0, sent = 0 }
    local id = 700000000
    for n, spec in ipairs(guilds) do
        local guild = { id = n, trades = spec.trades ~= false, sales = {}, cached = {}, upToDate = false }
        local oldestAge = (spec.oldestAge or 40) * DAY
        local count = math.floor(spec.perDay * oldestAge / DAY)
        for i = 1, count do
            id = id + 7
            local age = oldestAge * (count - i + 0.5) / count
            guild.sales[i] = { id = id, time = math.floor(T0 - age) }
            if spec.isCached and age < 30 * DAY and spec.isCached(age) then guild.cached[i] = true end
        end
        env.guilds[n], env.byId[n] = guild, guild
    end
end

AdvancedTraderData = {} -- the client is in use
local savedVariables
local function Login()
    AdvancedTrader = { name = "AdvancedTrader", lines = {} }
    AdvancedTrader.Print = function(fmt, ...)
        local line = select("#", ...) > 0 and string.format(fmt, ...) or fmt
        AdvancedTrader.lines[#AdvancedTrader.lines + 1] = line
    end
    savedVariables = savedVariables or { downloadHistory = true, historyDone = {}, historyLog = {}, guildNames = {}, guildOrder = {} }
    AdvancedTrader.sv = savedVariables
    env.events, env.updates, env.later = {}, {}, {}
    assert(loadfile("History.lua"))()
    AdvancedTrader.InitializeHistory()
    if env.events[EVENT_PLAYER_ACTIVATED] then env.events[EVENT_PLAYER_ACTIVATED]() end
end

local function Run(seconds)
    local stopAt = env.now + seconds
    while env.now < stopAt do
        env.now = env.now + 0.5
        for i = #env.later, 1, -1 do
            if env.later[i].at <= env.now then table.remove(env.later, i).callback() end
        end
        local due = {}
        for name, update in pairs(env.updates) do
            if update.nextAt <= env.now then due[#due + 1] = { name, update } end
        end
        for _, item in ipairs(due) do
            if env.updates[item[1]] == item[2] then
                item[2].nextAt = env.now + item[2].interval
                item[2].callback()
            end
        end
    end
end

local function MissingRecent(guild)
    local n = 0
    for i, sale in ipairs(guild.sales) do
        if sale.time > env.now - 29 * DAY and not guild.cached[i] then n = n + 1 end
    end
    return n
end

local function MissingBetween(guild, fromDays, toDays)
    local n = 0
    for i, sale in ipairs(guild.sales) do
        local age = (T0 - sale.time) / DAY
        if age > fromDays and age < toDays and not guild.cached[i] then n = n + 1 end
    end
    return n
end

local failures = 0
local function Check(what, ok, detail)
    if not ok then failures = failures + 1 end
    print(string.format("%s  %s%s", ok and "ok  " or "FAIL", what, detail and " (" .. detail .. ")" or ""))
end
local function IsIdle() return env.updates.AdvancedTraderHistory == nil end

-- Tests ----------------------------------------------------------------------------------------
local function Offline(hoursAgoFrom, hoursAgoTo)
    return function(age) return not (age < hoursAgoFrom * HOUR and age > hoursAgoTo * HOUR) end
end

savedVariables = nil
NewWorld({ { perDay = 230, isCached = Offline(24, 0) }, { perDay = 430, isCached = Offline(24, 0) } })
Login() Run(HOUR)
Check("one day offline: both guilds filled", MissingRecent(env.guilds[1]) + MissingRecent(env.guilds[2]) == 0)
Check("one day offline: one request per guild, then stops", env.sent == 2 and IsIdle(), env.sent .. " sent")
Check("no request before the login delay", savedVariables.historyLog[1].time >= T0 + 15)
Check("cooldown is measured", savedVariables.historyLog[2].refusals > 0
    and math.abs(savedVariables.historyLog[2].waited - COOLDOWN) <= 6, savedVariables.historyLog[2].waited .. " s")
env.saveNames()
Check("guild names saved for the client", savedVariables.guildNames["NA Megaserver:2"] == "Guild 2")
Check("  and their order", savedVariables.guildOrder["NA Megaserver"]:find("^1,2") ~= nil)
SLASH_COMMANDS["/athistory"]()
print("      " .. table.concat(AdvancedTrader.lines, "\n      "))

local sentBefore = env.sent
Login() Run(HOUR)
Check("logging in again asks for nothing new", env.sent == sentBefore, (env.sent - sentBefore) .. " sent")

savedVariables = nil
NewWorld({ { perDay = 430 } })
Login() Run(3 * HOUR)
Check("empty cache: whole month filled", MissingRecent(env.guilds[1]) == 0 and IsIdle(), env.sent .. " sent")

savedVariables = nil
NewWorld({ { perDay = 200, isCached = function(age) return math.floor(age / (12 * HOUR)) % 2 == 1 end } })
Login() Run(6 * HOUR)
Check("30 holes: all filled", MissingRecent(env.guilds[1]) == 0 and IsIdle(), env.sent .. " sent")

savedVariables = nil
NewWorld({ { perDay = 100, isCached = Offline(200, 100) }, { perDay = 100, isCached = Offline(24, 0) } })
Login() Run(HOUR)
local order = savedVariables.historyLog
Check("newest holes first: both guilds up to now, then the older hole", #order == 3 and order[1].hole:find("now") ~= nil
    and order[2].hole:find("now") ~= nil and order[3].guildId == 1 and order[3].hole:find("now") == nil)

savedVariables = nil
NewWorld({ { perDay = 100, oldestAge = 10, isCached = Offline(24, 0) } })
Login() Run(HOUR)
sentBefore = env.sent
Check("young guild: stops although nothing older exists", IsIdle(), env.sent .. " sent")
Login() Run(HOUR)
Check("young guild: older days aren't asked for again", env.sent == sentBefore)

-- A guild that never sold anything, listed first.
savedVariables = nil
NewWorld({ { perDay = 0 }, { perDay = 200, isCached = Offline(24, 0) } })
Login() Run(HOUR)
Check("empty guild waits for the others' last day", env.created[1] == 2 and env.created[2] == 1 and env.sent == 2)
Login() Run(HOUR)
Check("empty guild isn't asked again at the next login", env.sent == 2 and IsIdle(), env.sent .. " sent")
env.now = env.now + 6 * DAY
Login() Run(HOUR)
Check("nor within the week", #env.created == 2)
env.now = env.now + 2 * DAY
Login() Run(HOUR)
Check("but again after a week", #env.created == 3 and env.created[3] == 1)

-- A completed point three days back with holes on both sides of it.
NewWorld({ { perDay = 200, isCached = function(age)
    return not (age < 24 * HOUR) and not (age > 40 * HOUR and age < 50 * HOUR) and not (age > 5 * DAY and age < 9 * DAY)
end } })
savedVariables = { downloadHistory = true, historyLog = {}, historyDone = { ["NA Megaserver:1"] = T0 - 3 * DAY } }
Login() Run(HOUR)
Check("works back to the completed point and stops", env.sent == 2 and IsIdle(), env.sent .. " sent")
Check("the hole before the completed point is left alone", MissingBetween(env.guilds[1], 0, 3) == 0
    and MissingBetween(env.guilds[1], 5, 9) > 700, MissingBetween(env.guilds[1], 5, 9) .. " sales skipped")
Check("the completed point moves up to now", savedVariables.historyDone["NA Megaserver:1"] > T0 - HOUR)
SLASH_COMMANDS["/athistory"]("full") Run(HOUR)
Check("/athistory full fills it after all", MissingRecent(env.guilds[1]) == 0 and IsIdle())

-- Logging out in the middle of the first download: the point may only be set once it's all there.
savedVariables = nil
NewWorld({ { perDay = 400 } })
Login() Run(300)
Check("interrupted: not marked complete", savedVariables.historyDone["NA Megaserver:1"] == nil
    and MissingRecent(env.guilds[1]) > 0)
Login() Run(3 * HOUR)
Check("interrupted: the next login finishes it", MissingRecent(env.guilds[1]) == 0
    and savedVariables.historyDone["NA Megaserver:1"] ~= nil)

savedVariables = nil
NewWorld({ { perDay = 0 }, { perDay = 50, trades = false } })
Login() Run(HOUR)
Check("guild without sales and guild without a store: stops", IsIdle() and env.sent <= 1, env.sent .. " sent")

savedVariables = nil
NewWorld({ { perDay = 200, isCached = Offline(48, 0) } })
env.leaveOverlaps = true
Login() Run(HOUR)
Check("leftover overlapping stretch doesn't cause a loop", IsIdle() and MissingRecent(env.guilds[1]) == 0, env.sent .. " sent")

savedVariables = nil
NewWorld({ { perDay = 200, isCached = Offline(48, 0) } })
env.combat = true
Login() Run(600)
Check("nothing in combat", env.calls == 0)
env.combat, env.windowOpen = false, true
Run(600)
Check("nothing while the history window is open", env.calls == 0)
env.windowOpen = false
Run(600)
Check("continues afterwards", MissingRecent(env.guilds[1]) == 0)

savedVariables = nil
NewWorld({ { perDay = 200, isCached = Offline(48, 0) } })
env.serverDown = true
Login() Run(2 * HOUR)
Check("no answer from the server: gives up for the session", IsIdle() and env.sent <= 3, env.sent .. " sent")
Check("no answer: not marked complete", next(savedVariables.historyDone) == nil)

savedVariables = nil
NewWorld({ { perDay = 400, isCached = Offline(120, 0) } })
Login() Run(60)
env.events[EVENT_PLAYER_DEACTIVATED]() Run(30) env.events[EVENT_PLAYER_ACTIVATED]() Run(HOUR)
local left = 0
for _ in pairs(env.requests) do left = left + 1 end
Check("loading screen in the middle: carries on, no request left behind", MissingRecent(env.guilds[1]) == 0 and left == 0)

savedVariables = nil
NewWorld({ { perDay = 200, isCached = Offline(48, 0) } })
LibHistoire = {}
Login() AdvancedTrader.SetHistoryDownload(true) Run(600)
Check("stays off next to the real LibHistoire", env.calls == 0)
LibHistoire = { isAdvancedTraderStub = true }
Login() Run(600)
Check("runs next to the stub", env.sent > 0)

savedVariables, AdvancedTraderData = nil, nil
NewWorld({ { perDay = 200, isCached = Offline(48, 0) } })
Login() AdvancedTrader.SetHistoryDownload(true) Run(600)
SLASH_COMMANDS["/athistory"]("full") Run(600)
Check("without the client: nothing is requested", env.calls == 0 and #env.created == 0)
SLASH_COMMANDS["/athistory"]("")
Check("  /athistory says why", table.concat(AdvancedTrader.lines, "\n"):find("Not downloading: only the AdvancedTrader client", 1, true) ~= nil)
env.saveNames()
Check("  the guild names are still saved for it", savedVariables.guildOrder["NA Megaserver"] == "1")

print(failures == 0 and "All passed" or failures .. " FAILED")
os.exit(failures == 0 and 0 or 1)
