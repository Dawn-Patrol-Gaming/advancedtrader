-- What the store window says and asks: dialogs, and what happened, in chat.

local AT = AdvancedTrader
local Store = AT.Store

-- "Item x 200"; just the item when it's one.
function Store.WithCount(link, count)
    return count > 1 and link .. " x " .. ZO_CommaDelimitNumber(count) or link
end

-- Dialogs ------------------------------------------------------------------------------------------

local CONFIRM_DIALOG, TEXT_DIALOG = "ADVANCED_TRADER_CONFIRM", "ADVANCED_TRADER_TEXT"

function Store.InitializeDialogs()
    ZO_Dialogs_RegisterCustomDialog(CONFIRM_DIALOG, {
        canQueue = true,
        title = { text = "<<1>>" },
        mainText = { text = "<<1>>" },
        buttons = {
            { text = SI_DIALOG_ACCEPT, callback = function(dialog) dialog.data.OnYes() end },
            { text = SI_DIALOG_CANCEL },
        },
    })
    ZO_Dialogs_RegisterCustomDialog(TEXT_DIALOG, {
        canQueue = true,
        title = { text = "<<1>>" },
        mainText = { text = "<<1>>" },
        editBox = { maxInputCharacters = 80, selectAll = true },
        buttons = {
            {
                text = SI_DIALOG_ACCEPT, requiresTextInput = true,
                callback = function(dialog) dialog.data.OnText(ZO_Dialogs_GetEditBoxText(dialog)) end,
            },
            { text = SI_DIALOG_CANCEL },
        },
    })
end

function Store.Confirm(title, text, buttonText, OnYes)
    ZO_Dialogs_ShowDialog(CONFIRM_DIALOG, { OnYes = OnYes },
        { titleParams = { title }, mainTextParams = { text }, buttonTextOverrides = { buttonText } })
end

function Store.AskText(title, text, current, OnText)
    ZO_Dialogs_ShowDialog(TEXT_DIALOG, { OnText = OnText },
        { titleParams = { title }, mainTextParams = { text }, initialEditText = current })
end

-- What happened, in chat ---------------------------------------------------------------------------

-- With brackets around the name.
local function ItemText(link, count)
    return Store.WithCount((link:gsub("^|H0", "|H1")), count)
end

-- isWanted: whether to say that it worked. Failures are always said: the window may be on another page, or closed,
-- by the time they're known.
local function Report(success, errorText, isWanted, successText, failureText)
    if success then
        if isWanted then AT.Print("%s", successText) end
    elseif errorText ~= Store.DROPPED then
        AT.Print("%s: %s", failureText, errorText)
    end
end

function Store.OnBought(item, success, errorText)
    local text = ItemText(item.link, item.stackCount)
    Report(success, errorText, AT.sv.storeNotifyBuy, string.format("Bought %s for %s gold from %s (%s)", text,
        AT.FormatGold(item.price), ZO_LinkHandler_CreateDisplayNameLink(item.seller), item.guildName or ""),
        "Couldn't buy " .. text)
end

function Store.OnListed(offer, success, errorText)
    local text = ItemText(offer.link, offer.quantity)
    Report(success, errorText, AT.sv.storeNotifyList,
        string.format("Listed %s for %s gold", text, AT.FormatGold(offer.price)), "Couldn't list " .. text)
end

function Store.OnCanceled(item, success, errorText)
    local text = ItemText(item.link, item.stackCount)
    Report(success, errorText, AT.sv.storeNotifyCancel,
        string.format("Took down %s, listed for %s gold", text, AT.FormatGold(item.price)), "Couldn't take down " .. text)
end
