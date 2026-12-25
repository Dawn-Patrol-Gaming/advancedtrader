-- Start-up: saved variables, then each feature.

local AT = AdvancedTrader

local SAVED_VARIABLES_VERSION = 1

-- Until 2026-12-25 everything was saved without the server, which ESOUI doesn't accept. That data becomes this server's.
-- Only for our own computers: remove it before the first release.
local function MoveToThisServer()
    local all, account, world = AdvancedTraderVars, GetDisplayName(), GetWorldName()
    local old = all and all.Default and all.Default[account]
    if not old then return end
    all[world] = all[world] or {}
    all[world][account] = all[world][account] or old
    all.Default = nil
end

local function OnAddOnLoaded(_, addOnName)
    if addOnName ~= AT.name then return end
    EVENT_MANAGER:UnregisterForEvent(AT.name, EVENT_ADD_ON_LOADED)

    MoveToThisServer()
    -- Per account and server. What's the same everywhere, the saved searches, is in AdvancedTraderSearches.
    AT.sv = ZO_SavedVars:NewAccountWide("AdvancedTraderVars", SAVED_VARIABLES_VERSION, nil, AT.defaults, GetWorldName())

    AT.InitializeDeals()
    -- AwesomeGuildStore is an optional dependency, so it has loaded by now if it's installed.
    AT.InitializeAGS()
    AT.InitializeSuggestions()
    AT.InitializeTooltips()
    AT.InitializeInventory()
    AT.InitializeHistory()
    AT.InitializeItems()
    AT.InitializeStore()
    AT.InitializeSettings()
end

EVENT_MANAGER:RegisterForEvent(AT.name, EVENT_ADD_ON_LOADED, OnAddOnLoaded)
