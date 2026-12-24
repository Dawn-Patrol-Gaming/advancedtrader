-- Taking things out of the bank while the store is open at a banker.
--
-- The game only gives out what's in the bank while the bank is open, and a banker opens one thing at a time.
-- So the store is left for the bank, the item moved to the backpack, and the store opened again. Our window
-- stays on the screen meanwhile, and the bank's doesn't show. At a guild trader there is no bank.

local AT = AdvancedTrader
local Store = AT.Store

local EVENT_NAME = AT.name .. "StoreBank"
local TIMEOUT_NAME = AT.name .. "StoreBankTimeout"
local RELOAD_NAME, RELOAD_CHECKS = AT.name .. "StoreReload", 60
local CHECK_MS, LATE_EVENT_MS, SETTLE_CHECKS = 100, 500, 5
-- There, moving the item and back again have to stay under the queue's own limit of 20 seconds together.
local TIMEOUT_MS = 4000

local bankLine, storeLine = nil, nil -- which lines of the banker's dialog open them
local isAway = false                 -- on the way to the bank, there, or on the way back
local wasAway = false                -- since the store was opened
local isLeaving = false              -- see EndBankVisits

function Store.IsBankBag(bagId)
    return bagId == BAG_BANK or bagId == BAG_SUBSCRIBER_BANK
end

function Store.IsBankAvailable()
    return bankLine ~= nil and storeLine ~= nil
end

function Store.IsAtBank()
    return isAway
end

local function FindLines()
    bankLine, storeLine = nil, nil
    for i = 1, GetChatterOptionCount() do
        local _, optionType = GetChatterOption(i)
        if optionType == CHATTER_START_BANK then bankLine = i end
        if optionType == CHATTER_START_TRADINGHOUSE then storeLine = i end
    end
end

-- The game shows its bank window when it knows which bank was opened. The class's own function is back once
-- the one put over it is gone.
local isBankHidden = false
local function HideBankWindow(hide)
    if hide == isBankHidden then return end
    isBankHidden = hide
    PLAYER_INVENTORY.GetBankInventoryType = hide and function() return nil end or nil
end

local function StopWaiting()
    EVENT_MANAGER:UnregisterForEvent(EVENT_NAME, EVENT_OPEN_BANK)
    EVENT_MANAGER:UnregisterForEvent(EVENT_NAME, EVENT_TRADING_HOUSE_STATUS_RECEIVED)
    EVENT_MANAGER:UnregisterForUpdate(EVENT_NAME)
    EVENT_MANAGER:UnregisterForUpdate(TIMEOUT_NAME)
end

-- Chooses a line of the dialog and waits for what it opens. The event doesn't always come, so after a number
-- of checks in a row what the game says is open counts too.
local function Open(line, event, interactionType, checks, OnOpen, OnFailed)
    StopWaiting()
    local function Opened()
        StopWaiting()
        OnOpen()
    end
    EVENT_MANAGER:RegisterForEvent(EVENT_NAME, event, Opened)
    local count = 0
    EVENT_MANAGER:RegisterForUpdate(EVENT_NAME, CHECK_MS, function()
        count = GetInteractionType() == interactionType and count + 1 or 0
        if count >= checks then Opened() end
    end)
    EVENT_MANAGER:RegisterForUpdate(TIMEOUT_NAME, TIMEOUT_MS, function()
        StopWaiting()
        OnFailed()
    end)
    SelectChatterOption(line)
end

local function OpenBank(OnOpen, OnFailed)
    HideBankWindow(true)
    Open(bankLine, EVENT_OPEN_BANK, INTERACTION_BANK, 2, OnOpen, OnFailed)
end

-- errorText: what went wrong at the bank, or nil.
local function ReturnToStore(request, errorText)
    Open(storeLine, EVENT_TRADING_HOUSE_STATUS_RECEIVED, INTERACTION_TRADINGHOUSE, 15, function()
        isAway = false
        HideBankWindow(false)
        if errorText then Store.FailRequest(request, errorText) else Store.CompleteRequest(request) end
    end, function()
        isAway = false
        Store.FailRequest(request, errorText or "the store didn't open again")
        Store.CloseWindow()
    end)
end

-- Moves what's offered from the bank to the backpack. OnDone(success, errorText, slotIndex): there may be a slot
-- even without success, when the store was closed on the way back.
function Store.WithdrawFromBank(offer, OnDone)
    local slotIndex = nil
    Store.QueueRequest({
        kind = "post",
        Start = function(request)
            local problem = not Store.IsBankAvailable() and "the bank is only open at a banker"
                or not Store.IsOfferThere(offer) and "the item isn't there anymore"
                or not FindFirstEmptySlotInBag(BAG_BACKPACK) and "your backpack is full"
            if problem then
                Store.FailRequest(request, problem)
                return
            end
            Store.EndPreview() -- its camera goes with the conversation
            isAway, wasAway = true, true
            OpenBank(function()
                Store.MoveToBackpack(offer, function(slot)
                    slotIndex = slot
                    ReturnToStore(request)
                end, function(errorText) ReturnToStore(request, errorText) end)
            end, function() ReturnToStore(request, "the bank didn't open") end)
        end,
        Cleanup = function()
            StopWaiting()
            Store.StopMoving()
        end,
        Done = function(_, success, errorText) OnDone(success, errorText, slotIndex) end,
    })
end

-- For when the window has closed. After the bank was open, ending the store alone isn't enough: AwesomeGuildStore
-- found that the bank has to be the one that's open, and both ended then. Returns false when it never was.
-- CloseStore: tells our own store that it's closed. EndStore: ends the game's.
function Store.EndBankVisits(CloseStore, EndStore)
    if not wasAway then return false end
    local isUnderway = isAway
    isAway, wasAway, isLeaving = false, false, true
    CloseStore()

    local function End()
        StopWaiting()
        EndInteraction(INTERACTION_BANK)
        EndStore()
        isLeaving = false
        Store.CloseWindow() -- the game shows it when the store opens, also when that was asked for before
        -- The game's bank window may hear of the bank only after us.
        zo_callLater(function()
            if isAway then return end
            HideBankWindow(false)
            -- The game can go on taking the bank for open; see EndBankBeforeReload.
            if IsBankOpen() and GetInteractionType() ~= INTERACTION_BANK then EndInteraction(INTERACTION_BANK) end
        end, LATE_EVENT_MS)
    end
    local function EndWhatIsOpen()
        if GetInteractionType() == INTERACTION_TRADINGHOUSE then OpenBank(End, End) else End() end
    end
    if not isUnderway then
        EndWhatIsOpen()
        return true
    end
    -- Closed while changing from one to the other: what was asked for still opens, and has to be ended then.
    local count = 0
    EVENT_MANAGER:RegisterForUpdate(EVENT_NAME, CHECK_MS, function()
        count = count + 1
        local interactionType = GetInteractionType()
        local isOpen = interactionType == INTERACTION_BANK or interactionType == INTERACTION_TRADINGHOUSE
        if count < SETTLE_CHECKS or not isOpen and count < 3 * SETTLE_CHECKS then return end
        StopWaiting()
        EndWhatIsOpen()
    end)
    return true
end

-- The window is closed, but the conversation isn't quite over yet.
function Store.IsLeavingBank()
    return isLeaving
end

-- The game's inventory can't start while a bank is open: reloading the interface then ends in an error, and in an
-- inventory that doesn't work until the next reload. So the bank is closed first, and the reload waits for it.
local isReloading = false
local function EndBankBeforeReload(...)
    if isReloading or not IsBankOpen() then return false end
    isReloading = true
    local arguments, count = { ... }, 0
    Store.CloseWindow()
    EndInteraction(INTERACTION_BANK)
    EVENT_MANAGER:RegisterForUpdate(RELOAD_NAME, CHECK_MS, function()
        count = count + 1
        if IsBankOpen() and count < RELOAD_CHECKS then return end
        EVENT_MANAGER:UnregisterForUpdate(RELOAD_NAME)
        ReloadUI(unpack(arguments))
        isReloading = false
    end)
    return true -- not now
end

function Store.InitializeBank()
    ZO_PreHook("ReloadUI", EndBankBeforeReload)
    INTERACT_WINDOW:RegisterCallback("Shown", FindLines)
end
