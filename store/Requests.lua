-- One request to the guild store's server at a time, in order.
--
-- The game drops a request made while another is under way, searches have a cooldown, and changing the
-- guild needs that cooldown to be over too. Everything that asks the server for something goes through
-- this queue, so buying three things in a row, or searching while something is being listed, just works.
--
-- A request is a table:
--   kind       "buy", "post", "cancel", "listings" or "search"
--   guildId    the guild it's for; the store is switched to it first. nil: any
--   response   the TRADING_HOUSE_RESULT_..._PENDING the server's answer comes with
--   Start      function(request): asks the server; calls Store.FailRequest when it can't
--   Cleanup    function(request), optional: always called when it's over, before Done
--   Done       function(request, success, errorText): afterwards, also when it was dropped

local AT = AdvancedTrader
local Store = AT.Store

local EVENT_NAME = AT.name .. "StoreRequests"
local TIMEOUT_NAME = AT.name .. "StoreTimeout"
local TIMEOUT_MS = 20000

Store.DROPPED = "dropped" -- the error text of a request that was never made

-- What you do by hand goes before anything fetched for display.
local PRIORITY = { buy = 1, post = 1, cancel = 1, listings = 2, search = 3 }

local queue = {}
local current = nil
local ready = false

function Store.IsAtStore()
    return ready and GetInteractionType() == INTERACTION_TRADINGHOUSE
end

-- How many of a kind are waiting or under way.
function Store.CountRequests(kind)
    local count = current and current.kind == kind and 1 or 0
    for _, request in ipairs(queue) do
        if request.kind == kind then count = count + 1 end
    end
    return count
end

-- Replaced by the window; here so that the queue works without one.
function Store.OnRequestsChanged() end

local function Finish(success, errorText)
    local request = current
    if not request then return end
    current = nil
    EVENT_MANAGER:UnregisterForUpdate(TIMEOUT_NAME)
    if request.Cleanup then request:Cleanup() end
    if request.Done then request:Done(success, errorText) end
    Store.OnRequestsChanged()
    Store.StartNextRequest()
end

function Store.FailRequest(request, errorText)
    if request == current then Finish(false, errorText) end
end

-- For a request that isn't over with an answer from the store.
function Store.CompleteRequest(request)
    if request == current then Finish(true) end
end

local function IsForOtherGuild(request)
    return request.guildId ~= nil and request.guildId ~= GetSelectedTradingHouseGuildId()
end

local function CanStart(request)
    if request.kind == "search" or IsForOtherGuild(request) then
        return GetTradingHouseCooldownRemaining() == 0
    end
    return true
end

function Store.StartNextRequest()
    if current or not Store.IsAtStore() then return end
    for i, request in ipairs(queue) do
        if CanStart(request) then
            table.remove(queue, i)
            current = request
            EVENT_MANAGER:RegisterForUpdate(TIMEOUT_NAME, TIMEOUT_MS, function() Finish(false, "no answer") end)
            if IsForOtherGuild(request) and not SelectTradingHouseGuildId(request.guildId) then
                Finish(false, "couldn't switch to this guild")
                return
            end
            Store.OnRequestsChanged()
            request:Start()
            return
        end
    end
    -- All of them wait for the cooldown; its event starts the next one.
end

-- goesFirst: before everything that waits, for the second half of something.
function Store.QueueRequest(request, goesFirst)
    local position = goesFirst and 1 or #queue + 1
    while position > 1 and PRIORITY[queue[position - 1].kind] > PRIORITY[request.kind] do
        position = position - 1
    end
    table.insert(queue, position, request)
    Store.OnRequestsChanged()
    Store.StartNextRequest()
end

-- Drops what's still waiting, of one kind or all. What's under way can't be taken back.
function Store.DropRequests(kind)
    local dropped = {}
    for i = #queue, 1, -1 do
        if not kind or queue[i].kind == kind then
            dropped[#dropped + 1] = table.remove(queue, i)
        end
    end
    for _, request in ipairs(dropped) do
        if request.Done then request:Done(false, Store.DROPPED) end
    end
end

local function ErrorText(result)
    local text = GetString("SI_TRADINGHOUSERESULT", result)
    return text ~= "" and text or "error " .. tostring(result)
end

local function SetReady()
    if ready then return end
    ready = true
    if Store.OnReady then Store.OnReady() end
    Store.StartNextRequest()
end

function Store.IsReady()
    return ready
end

-- The server's first message says which guilds there are. In case it came before the window opened.
function Store.OpenRequests()
    zo_callLater(function()
        if not ready and GetInteractionType() == INTERACTION_TRADINGHOUSE and GetNumTradingHouseGuilds() > 0 then
            SetReady()
        end
    end, 1500)
end

function Store.CloseRequests()
    ready = false
    Store.DropRequests()
    Finish(false, Store.DROPPED)
end

function Store.InitializeRequests()
    local function On(event, callback)
        EVENT_MANAGER:RegisterForEvent(EVENT_NAME, event, function(_, ...) callback(...) end)
    end
    On(EVENT_TRADING_HOUSE_STATUS_RECEIVED, SetReady)
    On(EVENT_TRADING_HOUSE_SEARCH_COOLDOWN_UPDATE, function(cooldown)
        if cooldown == 0 then Store.StartNextRequest() end
    end)
    On(EVENT_TRADING_HOUSE_RESPONSE_RECEIVED, function(responseType, result)
        if not current or current.response ~= responseType then return end
        local success = result == TRADING_HOUSE_RESULT_SUCCESS
        Finish(success, not success and ErrorText(result) or nil)
    end)
    On(EVENT_TRADING_HOUSE_ERROR, function(result) Finish(false, ErrorText(result)) end)
    local function OnTimeout(responseType)
        if current and current.response == responseType then Finish(false, "no answer") end
    end
    On(EVENT_TRADING_HOUSE_OPERATION_TIME_OUT, OnTimeout)
    On(EVENT_TRADING_HOUSE_RESPONSE_TIMEOUT, OnTimeout)
end
