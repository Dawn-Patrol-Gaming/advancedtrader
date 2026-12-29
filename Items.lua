-- Tells the AdvancedTrader client what items are called. TTC's price file is sorted by name, type, trait
-- and so on, which only the game knows. The client lists the items it can't name yet in
-- AdvancedTraderData; the answers go into the saved variables, where the client picks them up. Each
-- item is asked for once, so after the first few sessions there's next to nothing left to do.
--
-- A question is an item key as in Price.lua, or "w" and the key of a sealed master writ, which asks what
-- the writ wants made. Trader.ItemFacts.pas in the client describes the answers.

local AT = AdvancedTrader

local UPDATE_NAME = AT.name .. "Items"
local START_DELAY_MS = 15000
local TICK_MS = 100
local WORK_MS = 2         -- per tick, so the game doesn't notice
local ITEMS_PER_CHECK = 10
local MAX_TEXT_LENGTH = 1900 -- the game cuts longer texts in saved variables

-- "id:subtype:level", with or without the six writ numbers and the last number.
local function BuildLink(key)
    local fields = {}
    for value in key:gmatch("%d+") do
        fields[#fields + 1] = value
    end
    local writ = #fields == 10 and table.concat(fields, ":", 4, 9) or "0:0:0:0:0:0"
    return string.format("|H1:item:%s:%s:%s:0:0:0:%s:0:0:0:0:0:0:0:0:%s|h|h", fields[1], fields[2], fields[3],
        writ, fields[10] or "0")
end

local ARMOR_WEIGHTS = { [ARMORTYPE_LIGHT] = 1, [ARMORTYPE_MEDIUM] = 2, [ARMORTYPE_HEAVY] = 3 }

local function DescribeItem(key)
    local link = BuildLink(key)
    local itemType, specializedType = GetItemLinkItemType(link)
    local level, championPoints = GetItemLinkRequiredLevel(link), GetItemLinkRequiredChampionPoints(link)
    return table.concat({
        key, specializedType, itemType, (GetItemLinkTraitInfo(link)), ARMOR_WEIGHTS[GetItemLinkArmorType(link)] or 0,
        GetItemLinkQuality(link), championPoints > 0 and 50 + championPoints or level,
        (zo_strformat(SI_TOOLTIP_ITEM_NAME, GetItemLinkName(link)):gsub("[;^]", " ")),
    }, ";")
end

-- "Craft a Rubedite Helm; Quality: Epic; ..." or "Craft an Essence of Health with the following ..."
local function DescribeWrit(word)
    local text = GenerateMasterWritBaseText(BuildLink(word)) or ""
    local wanted = text:match("Craft an? ([^;\n]+)") or ""
    return word .. ";" .. (wanted:match("^(.-) with") or wanted)
end

local questions -- iterator over the words the client asks for
local state = "waiting" -- "waiting" for the first look-up after login, "working", or "done"

-- Answers are collected in a few long texts; one table entry each would make the file much larger.
local function AddAnswer(answer)
    local facts = AT.sv.itemFacts
    local last = facts[#facts]
    if last and #last + #answer < MAX_TEXT_LENGTH then
        facts[#facts] = last .. "^" .. answer
    else
        facts[#facts + 1] = answer
    end
    AT.sv.itemFactsDone = AT.sv.itemFactsDone + 1
end

local function Work()
    if IsUnitInCombat("player") then return end
    local started = GetGameTimeMilliseconds()
    repeat
        for _ = 1, ITEMS_PER_CHECK do
            local word = questions()
            if not word then
                EVENT_MANAGER:UnregisterForUpdate(UPDATE_NAME)
                state = "done"
                return
            end
            AddAnswer(word:sub(1, 1) == "w" and DescribeWrit(word) or DescribeItem(word))
        end
    until GetGameTimeMilliseconds() - started >= WORK_MS
end

-- /atitems: how far the names have got. The client asks up to 20,000 a session, and reads the answers
-- and sends the next ones after a /reloadui or logout.
local function ItemsCommand()
    local data = AT.GetClientData()
    if not data then
        AT.Print("No file from the AdvancedTrader client, so no item names are looked up.")
        return
    end
    if GetCVar("language.2") ~= "en" then
        AT.Print("Item names are only looked up while the game is in English.")
        return
    end
    local asked = 0
    for _, line in ipairs(data.wanted) do
        asked = asked + select(2, line:gsub("%S+", ""))
    end
    if asked == 0 then
        AT.Print("All item names are known.")
        return
    end
    local done = math.min(AT.sv.itemFactsDone, asked)
    local doing = state == "done" and "all answered"
        or state == "waiting" and "starting 15 seconds after the login"
        or IsUnitInCombat("player") and "paused in combat"
        or "being answered"
    AT.Print("Item names: %s of %s asked this session are answered (%s).", ZO_CommaDelimitNumber(done),
        ZO_CommaDelimitNumber(asked), doing)
    -- Written by clients since 2026-12-27.
    if data.wantedOpen then
        AT.Print("About %s left in all. The client reads the answers and asks the next ones after a /reloadui or logout.",
            ZO_CommaDelimitNumber(math.max(data.wantedOpen - done, 0)))
    end
end

function AT.InitializeItems()
    SLASH_COMMANDS["/atitems"] = ItemsCommand
    local sv = AT.sv
    local data = AT.GetClientData()
    -- Without the client's file, answers it may not have read yet are kept.
    if not data then return end
    if sv.itemFactsFor ~= data.wantedId then
        -- New questions: the client has read the old answers before it wrote them.
        sv.itemFacts, sv.itemFactsDone, sv.itemFactsFor = {}, 0, data.wantedId
    end
    -- TTC's list of names, as far as the client reads it, and the writ texts above are English.
    if GetCVar("language.2") ~= "en" then return end

    questions = table.concat(data.wanted, " "):gmatch("%S+")
    for _ = 1, sv.itemFactsDone do
        if not questions() then
            state = "done"
            return
        end
    end
    EVENT_MANAGER:RegisterForEvent(UPDATE_NAME, EVENT_PLAYER_ACTIVATED, function()
        EVENT_MANAGER:UnregisterForEvent(UPDATE_NAME, EVENT_PLAYER_ACTIVATED)
        zo_callLater(function()
            state = "working"
            EVENT_MANAGER:RegisterForUpdate(UPDATE_NAME, TICK_MS, Work)
        end, START_DELAY_MS)
    end)
end
