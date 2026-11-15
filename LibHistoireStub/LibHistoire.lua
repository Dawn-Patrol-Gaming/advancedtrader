-- Stand-in for LibHistoire (part of AdvancedTrader, deployed as AddOns\LibHistoire).
--
-- Real LibHistoire downloads and tracks guild history; nothing here does. It exists because
-- AwesomeGuildStore declares "DependsOn: LibHistoire>=1085" (it only uses it to match "item sold"
-- mails to sales). Every call answers "no history available", which the users handle:
--   AwesomeGuildStore  history/GuildHistoryHelper.lua: StartIteratingTimeRange returns false, so its
--                      promise is rejected ("No processors started") and the mail just isn't matched.
--                      history/MailBox.lua: IsGuildHistorySystemDisabled -> false.
--   EsoTradingHub      CreateGuildHistoryListener -> nil, so it waits for INITIALIZED (never fires).
--   TamrielTradeCentre only checks that LibHistoire exists (then skips its own history requests).
--   PerfectPixel       restyles LibHistoireGuildHistoryStatusWindow and LibHistoireLinkedIcon when
--                      LibHistoire exists, so empty hidden controls with those names are created below.

local lib = {}
LibHistoire = lib

lib.isAdvancedTraderStub = true

-- Same keys as LibHistoire's api.lua so code that indexes them gets a string, not nil.
lib.callback = {
    INITIALIZED = "HistyIsReadyForAction",
    HISTORY_RESCAN_STARTED = "deprecated",
    HISTORY_RESCAN_ENDED = "deprecated",
    LINKED_RANGE_LOST = "HistyDetectedTheManagedRangeHasBeenLost",
    LINKED_RANGE_FOUND = "HistyDetectedTheManagedRangeHasBeenFound",
    MANAGED_RANGE_LOST = "HistyDetectedTheManagedRangeHasBeenLost",
    MANAGED_RANGE_FOUND = "HistyDetectedTheManagedRangeHasBeenFound",
    CATEGORY_LINKED = "HistyDetectedACategoryHasBeenLinked",
    CATEGORY_RESET = "HistyDetectedACategoryHasBeenReset",
    CATEGORY_AUTO_REQUESTING_CHANGED = "HistyDetectedTheAutoRequestingStateOfACategoryHasChanged",
    CATEGORY_PROCESSING_CHANGED = "HistyDetectedTheProcessingStateOfACategoryHasChanged",
}

lib.StopReason = {
    MANUAL_STOP = "manualStop",
    LAST_CACHED_EVENT_REACHED = "lastCachedEventReached",
    ITERATION_COMPLETED = "iterationCompleted",
    MANAGED_RANGE_LOST = "managedRangeLost",
}

local function ReturnFalse() return false end
local function ReturnNothing() end

-- A processor that never starts. Setters report success so callers don't log warnings.
local processor = {}
for _, name in ipairs({
    "SetAfterEventId", "SetAfterEventTime", "SetBeforeEventId", "SetBeforeEventTime",
    "SetNextEventCallback", "SetMissedEventCallback", "SetEventCallback", "SetOnStopCallback",
    "SetStopOnLastCachedEvent", "SetRegisteredForFutureEventsCallback",
    "SetReceiveMissedEventsOutsideIterationRange",
}) do
    processor[name] = function() return true end
end
processor.Start = ReturnFalse
processor.StartStreaming = ReturnFalse
processor.StartIteratingTimeRange = ReturnFalse
processor.Stop = ReturnFalse
processor.IsRunning = ReturnFalse
processor.GetAddonName = ReturnNothing
processor.GetKey = function() return "" end
processor.GetGuildId = ReturnNothing
processor.GetCategory = ReturnNothing
processor.GetPendingEventMetrics = function() return 0, -1, -1 end

function lib:IsReady() return true end
function lib:IsGuildHistorySystemDisabled() return false end
function lib:OnReady(callback) callback(self) end
function lib:RegisterCallback() end
function lib:UnregisterCallback() end
function lib:CreateGuildHistoryListener() return nil end
function lib:CreateGuildHistoryProcessor() return processor end
function lib:IsCategoryLinked() return nil end
function lib:IsCategoryLinkedRecently() return nil end
function lib:IsCategoryAutoRequesting() return nil end
function lib:IsCategoryProcessing() return nil end
function lib:ConvertArtificialLegacyId64ToEventId() return nil end

-- Placeholders for PerfectPixel (see above). Hidden and empty; GetNamedChild on them returns nil,
-- which PerfectPixel checks for.
local statusWindow = WINDOW_MANAGER:CreateTopLevelWindow("LibHistoireGuildHistoryStatusWindow")
statusWindow:SetHidden(true)
local linkedIcon = WINDOW_MANAGER:CreateControl("LibHistoireLinkedIcon", GuiRoot, CT_CONTROL)
linkedIcon:SetHidden(true)
