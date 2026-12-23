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
                return
            end
            AddAnswer(word:sub(1, 1) == "w" and DescribeWrit(word) or DescribeItem(word))
        end
    until GetGameTimeMilliseconds() - started >= WORK_MS
end

function AT.InitializeItems()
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
        if not questions() then return end
    end
    EVENT_MANAGER:RegisterForEvent(UPDATE_NAME, EVENT_PLAYER_ACTIVATED, function()
        EVENT_MANAGER:UnregisterForEvent(UPDATE_NAME, EVENT_PLAYER_ACTIVATED)
        zo_callLater(function() EVENT_MANAGER:RegisterForUpdate(UPDATE_NAME, TICK_MS, Work) end, START_DELAY_MS)
    end)
end
