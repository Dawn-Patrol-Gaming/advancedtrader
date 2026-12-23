-- Start-up: saved variables, then each feature.

local AT = AdvancedTrader

local SAVED_VARIABLES_VERSION = 1

local function OnAddOnLoaded(_, addOnName)
    if addOnName ~= AT.name then return end
    EVENT_MANAGER:UnregisterForEvent(AT.name, EVENT_ADD_ON_LOADED)

    AT.sv = ZO_SavedVars:NewAccountWide("AdvancedTraderVars", SAVED_VARIABLES_VERSION, nil, AT.defaults)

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
