-- Background download of guild trader history. Asks for it; never reads it.
--
-- While you're online the server sends new guild sales to the client by itself. Sales made while you
-- were offline are missing from the game's cache (live\GuildHistory\*.dat) until something requests
-- them. This file requests them, one hole at a time, so that a program outside the game can read them:
-- the AdvancedTrader client. Without its price file (AdvancedTraderData) nothing is requested.
--
-- It works back from now and stops at the last point it once completed (sv.historyDone, per guild).
-- Holes older than that are accepted, so there is never an endless backlog to work through.
--
-- Rule: nothing here looks at an event. Holes are worked out from the game's list of unbroken
-- stretches ("ranges"), a handful of numbers per guild. Reading sales in Lua is what made
-- LibHistoire and Master Merchant slow, so don't add it.
--
-- The server decides how long an addon has to wait between requests (four minutes when measured on
-- 2026-12-22) and can change it, so every request is logged (sv.historyLog): how long the wait was, what came back, and whether
-- the game hitched. /athistory shows the summary.

local AT = AdvancedTrader

local UPDATE_NAME = "AdvancedTraderHistory"
local TICK_MS = 5000               -- how often to try while there is something to request
local START_DELAY_MS = 15000       -- leave the login alone
local RESPONSE_TIMEOUT_S = 120
local SERVER_DAYS = 30             -- the server keeps trader sales this long
local DAY = 24 * 60 * 60
local EMPTY_RECHECK_S = 7 * DAY    -- ask a guild without any sales only this often
local USUAL_WAIT_S = 240           -- for the estimate in /athistory until there are measurements
local MAX_LOG_ENTRIES = 200
local FRAMES_TO_WATCH = 10         -- after a reply, look for a hitch in this many frames
local CATEGORY = GUILD_HISTORY_EVENT_CATEGORY_TRADER

local running = false
local job = nil        -- the hole being requested: { requestId, guildId, key }
local pending = nil    -- the request waiting for a reply: { sentAtMs, countBefore, entry }
local cooldownTries = 0
local ANSWERED, FAILED = 1, 2
local finished = {}    -- hole key -> ANSWERED or FAILED, so none is requested twice in a session

local function WorldKey(guildId)
    return GetWorldName() .. ":" .. guildId
end

-- How far back it's worth asking: what the server keeps, or less if the game's cache is set shorter.
local function GetCutoff()
    local setting = GetCVar("GuildHistoryCacheMaxNumberOfDays_trader")
    local days = tonumber(setting) or SERVER_DAYS
    return GetTimeStamp() - math.min(days, SERVER_DAYS) * DAY
end

-- The guild's unbroken stretches, newest first. Overlapping ones are merged: the game sometimes
-- leaves the old stretch behind after joining two.
local function GetStretches(guildId)
    local stretches = {}
    for i = 1, GetNumGuildHistoryEventRanges(guildId, CATEGORY) do
        local newestTime, oldestTime, newestId, oldestId = GetGuildHistoryEventRangeInfo(guildId, CATEGORY, i)
        if newestTime and oldestTime and oldestTime > 0 then
            stretches[#stretches + 1] = {
                newestTime = newestTime, oldestTime = oldestTime,
                newestId = newestId, oldestId = oldestId,
            }
        end
    end
    table.sort(stretches, function(a, b) return a.newestTime > b.newestTime end)

    local merged = {}
    for i = 1, #stretches do
        local stretch, last = stretches[i], merged[#merged]
        if last and stretch.newestId >= last.oldestId then
            if stretch.oldestId < last.oldestId then
                last.oldestId, last.oldestTime = stretch.oldestId, stretch.oldestTime
            end
        else
            merged[#merged + 1] = stretch
        end
    end
    return merged
end

-- How far back this guild has to be complete: to the point the last finished catch-up reached, or as
-- far as the server goes when there hasn't been one. Holes older than that are left alone.
local function GetFloor(guildId)
    return math.max(GetCutoff(), AT.sv.historyDone[WorldKey(guildId)] or 0)
end

-- The holes between now and the floor, newest first. newestTime is nil when the hole reaches the
-- present. The hole with the highest priority is requested first.
local function GetHoles(guildId)
    local holes = {}
    local floor = GetFloor(guildId)
    local stretches = GetStretches(guildId)

    local function Add(key, newestTime, oldestTime, priority)
        holes[#holes + 1] = {
            guildId = guildId, key = guildId .. ":" .. key,
            newestTime = newestTime, oldestTime = math.max(oldestTime, floor),
            priority = priority or newestTime or math.huge,
        }
    end

    if #stretches == 0 then
        -- Usually a guild that doesn't sell, so after the other guilds' last day, and not every login.
        -- Nothing is lost by waiting: the next check still goes back to the last one.
        local now = GetTimeStamp()
        if now - (AT.sv.historyDone[WorldKey(guildId)] or 0) > EMPTY_RECHECK_S then
            Add("all", nil, floor, now - DAY)
        end
        return holes
    end
    if not DoesGuildHistoryEventCategoryHaveUpToDateEvents(guildId, CATEGORY) then
        Add("now", nil, stretches[1].newestTime)
    end
    -- Within a day of the server's limit is far enough: those sales are about to be deleted anyway.
    local farEnough = math.max(floor, GetCutoff() + DAY)
    for i = 1, #stretches do
        local newer, older = stretches[i], stretches[i + 1]
        if newer.oldestTime <= farEnough then break end
        Add(newer.oldestId .. "-" .. (older and older.newestId or "floor"), newer.oldestTime,
            older and older.newestTime or floor)
    end
    return holes
end

-- Everything back to the floor is there: the next catch-up only has to come back to this point.
local function MarkComplete(guildId)
    local stretches = GetStretches(guildId)
    local key = WorldKey(guildId)
    local reached = stretches[1] and stretches[1].newestTime or GetTimeStamp()
    AT.sv.historyDone[key] = math.max(reached, AT.sv.historyDone[key] or 0)
end

local function ForEachTradingGuild(callback)
    for i = 1, GetNumGuilds() do
        local guildId = GetGuildId(i)
        if guildId ~= 0 and DoesGuildHavePrivilege(guildId, GUILD_PRIVILEGE_TRADING_HOUSE) then
            callback(guildId)
        end
    end
end

-- Newest hole over all guilds: work back from now. A guild without open holes is complete, unless one
-- of its holes got no answer; then the next login tries that one again.
local function FindNextHole()
    local best
    ForEachTradingGuild(function(guildId)
        local holes = GetHoles(guildId)
        local complete = true
        for i = 1, #holes do
            local hole = holes[i]
            local result = finished[hole.key]
            if result ~= ANSWERED then complete = false end
            if not result and (not best or hole.priority > best.priority) then best = hole end
        end
        -- An empty guild that wasn't asked just now keeps its old point, or it would never be asked.
        if complete and (#holes > 0 or GetNumGuildHistoryEvents(guildId, CATEGORY) > 0) then
            MarkComplete(guildId)
        end
    end)
    return best
end

local function AddLogEntry(entry)
    local log = AT.sv.historyLog
    log[#log + 1] = entry
    while #log > MAX_LOG_ENTRIES do
        table.remove(log, 1)
    end
end

local function DropJob()
    if job then DestroyGuildHistoryRequest(job.requestId) end
    job = nil
    pending = nil
    cooldownTries = 0
end

local function FinishJob()
    finished[job.key] = ANSWERED
    DropJob()
end

local function StartJob()
    local hole = FindNextHole()
    if not hole then return false end
    -- One second of overlap on each side, so the reply joins the stretches around the hole.
    local newestTime = hole.newestTime and hole.newestTime + 1 or nil
    local requestId = CreateGuildHistoryRequest(hole.guildId, CATEGORY, newestTime, hole.oldestTime - 1)
    job = { requestId = requestId, guildId = hole.guildId, key = hole.key }
    cooldownTries = 0
    return true
end

-- Longest frame just after a reply, next to what's normal, to see whether replies cause a stutter.
local function WatchFrames(entry)
    local framesLeft = FRAMES_TO_WATCH
    entry.normalFrameMs = zo_round(1000 / math.max(GetFramerate(), 1))
    entry.longestFrameMs = 0
    local name = UPDATE_NAME .. "Frames"
    EVENT_MANAGER:UnregisterForUpdate(name)
    EVENT_MANAGER:RegisterForUpdate(name, 0, function()
        entry.longestFrameMs = math.max(entry.longestFrameMs, zo_round(GetFrameDeltaTimeMilliseconds()))
        framesLeft = framesLeft - 1
        if framesLeft <= 0 then EVENT_MANAGER:UnregisterForUpdate(name) end
    end)
end

local function OnReply()
    local entry = pending.entry
    entry.replyMs = GetGameTimeMilliseconds() - pending.sentAtMs
    entry.events = GetNumGuildHistoryEvents(job.guildId, CATEGORY) - pending.countBefore
    AddLogEntry(entry)
    WatchFrames(entry)
    pending = nil
    if IsGuildHistoryRequestComplete(job.requestId) then FinishJob() end
end

local function OnCategoryUpdated(_, guildId, category, flags)
    if not pending or not job or guildId ~= job.guildId or category ~= CATEGORY then return end
    if ZO_FlagHelpers.MaskHasFlag(flags, GUILD_HISTORY_CATEGORY_UPDATE_FLAG_RESPONSE_RECEIVED) then
        OnReply()
    end
end

local function OnTimeout()
    local entry = pending.entry
    entry.timedOut = true
    entry.events = GetNumGuildHistoryEvents(job.guildId, CATEGORY) - pending.countBefore
    AddLogEntry(entry)
    -- The next try uses a new request. A hole that never gets an answer is left for the next login.
    if entry.events <= 0 then finished[job.key] = FAILED end
    DropJob()
end

local function Stop()
    if not running then return end
    running = false
    EVENT_MANAGER:UnregisterForUpdate(UPDATE_NAME)
end

local function SendRequest()
    local now = GetTimeStamp()
    local countBefore = GetNumGuildHistoryEvents(job.guildId, CATEGORY)
    local state = RequestMoreGuildHistoryEvents(job.requestId, false)
    if state == GUILD_HISTORY_DATA_READY_STATE_RESPONSE_PENDING then
        local lastSent = AT.sv.historyLastSent
        pending = {
            sentAtMs = GetGameTimeMilliseconds(),
            countBefore = countBefore,
            entry = {
                time = now,
                guildId = job.guildId,
                hole = job.key,
                waited = lastSent and now - lastSent or nil,
                -- Only when the server refused first does "waited" show the real wait.
                refusals = cooldownTries,
            },
        }
        AT.sv.historyLastSent = now
        cooldownTries = 0
    elseif state == GUILD_HISTORY_DATA_READY_STATE_ON_COOLDOWN then
        cooldownTries = cooldownTries + 1
    elseif state == GUILD_HISTORY_DATA_READY_STATE_READY then
        FinishJob() -- nothing left to get for this hole
    else
        finished[job.key] = FAILED
        DropJob()
    end
end

local function Tick()
    if pending then
        if GetGameTimeMilliseconds() - pending.sentAtMs > RESPONSE_TIMEOUT_S * 1000 then OnTimeout() end
        return
    end
    -- Not in combat, and not while you're paging through the history window yourself.
    if IsUnitInCombat("player") or SCENE_MANAGER:IsShowing("guildHistory") then return end
    if not job and not StartJob() then
        Stop()
        return
    end
    SendRequest()
end

local function Start()
    if running or AT.historyBlocked or not AT.sv.downloadHistory then return end
    running = true
    EVENT_MANAGER:RegisterForUpdate(UPDATE_NAME, TICK_MS, Tick)
end

function AT.SetHistoryDownload(enabled)
    AT.sv.downloadHistory = enabled
    if enabled then
        Start()
    else
        Stop()
        DropJob()
    end
end

-- /athistory: what's missing, and what the requests so far looked like.
local function PrintMeasurements(openHoles)
    local waits, shortest, longest, waitSum = 0, nil, nil, 0
    local replies, eventSum, slowestFrame, slowestReply = 0, 0, 0, 0
    local log = AT.sv.historyLog
    for i = 1, #log do
        local entry = log[i]
        if entry.waited and entry.refusals > 0 then
            waits = waits + 1
            waitSum = waitSum + entry.waited
            shortest = math.min(shortest or entry.waited, entry.waited)
            longest = math.max(longest or entry.waited, entry.waited)
        end
        if entry.replyMs then
            replies = replies + 1
            eventSum = eventSum + entry.events
            slowestReply = math.max(slowestReply, entry.replyMs)
            slowestFrame = math.max(slowestFrame, entry.longestFrameMs or 0)
        end
    end
    if openHoles > 0 then
        local wait = waits > 0 and waitSum / waits or USUAL_WAIT_S
        AT.Print("At least %d more request(s), about %.1f hours online at one every %.0f minutes.",
            openHoles, openHoles * wait / 3600, wait / 60)
    end
    if replies == 0 then
        AT.Print("No replies logged yet.")
        return
    end
    AT.Print("Last %d replies: %d sales on average, slowest reply %.1f s, longest frame after a reply %d ms.",
        replies, zo_round(eventSum / replies), slowestReply / 1000, slowestFrame)
    if waits > 0 then
        AT.Print("Wait between requests: %d to %d s, %d s on average (%d measured).",
            shortest, longest, zo_round(waitSum / waits), waits)
    end
end

local function HistoryCommand(text)
    if text == "full" and not AT.historyBlocked then
        AT.sv.historyDone = {}
        finished = {}
        DropJob()
        Start()
        AT.Print("Going back over everything the server still has (%d days).", SERVER_DAYS)
        return
    end
    local openHoles = 0
    ForEachTradingGuild(function(guildId)
        local holes = GetHoles(guildId)
        local missing = 0
        openHoles = openHoles + #holes
        for i = 1, #holes do
            missing = missing + (holes[i].newestTime or GetTimeStamp()) - holes[i].oldestTime
        end
        AT.Print("%s: %s sales stored, %s", GetGuildName(guildId),
            ZO_CommaDelimitNumber(GetNumGuildHistoryEvents(guildId, CATEGORY)),
            #holes == 0 and "up to date" or string.format("%d hole(s) to fill, %.1f days", #holes, missing / DAY))
    end)
    if AT.historyBlocked then
        AT.Print("Not downloading: %s.", AT.historyBlocked)
    elseif not AT.sv.downloadHistory then
        AT.Print("Downloading is turned off in the settings.")
    elseif pending then
        AT.Print("Waiting for a reply for %s.", GetGuildName(job.guildId))
    elseif running then
        AT.Print("Downloading; waiting for the server to allow the next request.")
    else
        AT.Print("Nothing left to request this session.")
    end
    PrintMeasurements(openHoles)
end

-- For the client: which guild is which, and in what order.
local function SaveGuildNames()
    local order = {}
    for i = 1, GetNumGuilds() do
        local guildId = GetGuildId(i)
        if guildId ~= 0 then
            AT.sv.guildNames[WorldKey(guildId)] = GetGuildName(guildId)
            order[#order + 1] = guildId
        end
    end
    AT.sv.guildOrder[GetWorldName()] = table.concat(order, ",")
end

function AT.InitializeHistory()
    SLASH_COMMANDS["/athistory"] = HistoryCommand
    EVENT_MANAGER:RegisterForEvent(UPDATE_NAME .. "Names", EVENT_PLAYER_ACTIVATED, SaveGuildNames)

    -- The real LibHistoire requests history itself; two requesters would only share the same wait.
    if LibHistoire and not LibHistoire.isAdvancedTraderStub then
        AT.historyBlocked = "the real LibHistoire is installed and does its own requests"
        return
    end
    if not AdvancedTraderData then
        AT.historyBlocked = "only the AdvancedTrader client reads these sales, and it has no price file here"
        return
    end

    EVENT_MANAGER:RegisterForEvent(UPDATE_NAME, EVENT_GUILD_HISTORY_CATEGORY_UPDATED, OnCategoryUpdated)
    EVENT_MANAGER:RegisterForEvent(UPDATE_NAME, EVENT_PLAYER_ACTIVATED, function()
        zo_callLater(Start, START_DELAY_MS)
    end)
    EVENT_MANAGER:RegisterForEvent(UPDATE_NAME, EVENT_PLAYER_DEACTIVATED, function()
        -- Requests outlive a /reloadui, so drop ours unless its reply is on the way.
        Stop()
        if not pending then DropJob() end
    end)
end
