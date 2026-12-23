-- Saved searches and the search history.
--
-- They are kept in a file of their own, SavedVariables\AdvancedTraderSearches.lua, through a small addon
-- inside this one: nothing large is written there, so there's little that can go wrong with it. A second
-- copy goes into AdvancedTrader's own saved settings at every change. When the file is missing, damaged or
-- older than the copy, the copy is used, by itself.
--
-- A saved search is a search (Search.lua) with
--   format        1; to tell later what the fields mean
--   name          as shown in the list
--   unsupported   texts, only from an import: filters that couldn't be carried over
-- A search the game can no longer do completely, say for a category that was removed, stays as it was
-- saved and is marked in the list. Nothing here ever deletes one; only you do.

local AT = AdvancedTrader
local Store = AT.Store

local FORMAT = 1
local MAX_HISTORY = 30

local data = nil -- the saved table

local function DeepCopy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, inner in pairs(value) do
        copy[key] = DeepCopy(inner)
    end
    return copy
end

local function IsValid(stored)
    return type(stored) == "table" and type(stored.format) == "number" and type(stored.searches) == "table"
end

-- Every change goes through here.
local function Changed()
    data.changedAt = GetTimeStamp()
    AT.sv.searchesBackup = { format = data.format, changedAt = data.changedAt, searches = DeepCopy(data.searches) }
    if Store.OnSearchesChanged then Store.OnSearchesChanged() end
end

function Store.GetSavedSearches()
    return data.searches
end

function Store.GetHistory()
    return data.history
end

-- What a saved search can't do, as a list of texts; empty when all is well.
function Store.GetSavedSearchProblems(entry)
    local problems = Store.GetSearchProblems(entry)
    for _, text in ipairs(type(entry.unsupported) == "table" and entry.unsupported or {}) do
        problems[#problems + 1] = "not carried over: " .. text
    end
    return problems
end

local function MakeEntry(search, name)
    local entry = Store.CopySearch(search)
    entry.format = FORMAT
    entry.name = name and name ~= "" and name or (Store.DescribeSearch(search))
    return entry
end

function Store.SaveSearch(search, name)
    local entry = MakeEntry(search, name)
    table.insert(data.searches, entry)
    Changed()
    return entry
end

local function FindEntry(entry)
    for i, other in ipairs(data.searches) do
        if other == entry then return i end
    end
    return nil
end

-- The name stays; it was chosen, or at least known, by now.
function Store.ReplaceSavedSearch(entry, search)
    local index = FindEntry(entry)
    if not index then return end
    data.searches[index] = MakeEntry(search, entry.name)
    Changed()
    return data.searches[index]
end

function Store.RenameSavedSearch(entry, name)
    if not FindEntry(entry) or not name or name == "" then return end
    entry.name = name
    Changed()
end

function Store.DeleteSavedSearch(entry)
    local index = FindEntry(entry)
    if not index then return end
    table.remove(data.searches, index)
    Changed()
end

-- offset: -1 is up, 1 is down.
function Store.MoveSavedSearch(entry, offset)
    local index = FindEntry(entry)
    local target = index and index + offset
    if not index or target < 1 or target > #data.searches then return end
    table.remove(data.searches, index)
    table.insert(data.searches, target, entry)
    Changed()
end

-- The same filters in another order are the same search in the history; the latest order is kept.
local function GetHistoryKey(search)
    local copy = Store.CopySearch(search)
    copy.sort, copy.descending = nil, nil
    return Store.GetSearchKey(copy)
end

function Store.AddToHistory(search)
    if Store.IsEmptySearch(search) then return end
    local key = GetHistoryKey(search)
    for i = #data.history, 1, -1 do
        if GetHistoryKey(data.history[i]) == key then table.remove(data.history, i) end
    end
    table.insert(data.history, 1, MakeEntry(search))
    while #data.history > MAX_HISTORY do table.remove(data.history) end
    if Store.OnSearchesChanged then Store.OnSearchesChanged() end
end

function Store.ClearHistory()
    ZO_ClearNumericallyIndexedTable(data.history)
    if Store.OnSearchesChanged then Store.OnSearchesChanged() end
end

-- The search the window was left with, for the next time it's opened.
function Store.GetLastSearch()
    if type(data.last) ~= "table" then return Store.NewSearch() end
    return Store.CopySearch(data.last)
end

function Store.SetLastSearch(search)
    data.last = Store.CopySearch(search)
end

-- As text ------------------------------------------------------------------------------------------
-- One line per search, e.g.  Cheap epic motifs; category=Consumable8; qualityMin=4; priceMax=5000

local BOOLEAN_FIELDS = { levelChampion = true, descending = true }
local TEXT_FIELDS = { text = true, category = true, subcategory = true, unknown = true, sort = true }

local function Escape(text)
    return (tostring(text):gsub("[%%;=|%c]", function(char) return string.format("%%%02X", char:byte()) end))
end

local function Unescape(text)
    return (text:gsub("%%(%x%x)", function(code) return string.char(tonumber(code, 16)) end))
end

local function ToLine(entry)
    local parts = { Escape(entry.name) }
    for _, field in ipairs(Store.SEARCH_FIELDS) do
        if entry[field] ~= nil then parts[#parts + 1] = field .. "=" .. Escape(entry[field]) end
    end
    if type(entry.unsupported) == "table" and #entry.unsupported > 0 then
        parts[#parts + 1] = "unsupported=" .. Escape(table.concat(entry.unsupported, "\n"))
    end
    return table.concat(parts, "; ")
end

function Store.ExportSearches()
    local lines = {}
    for i, entry in ipairs(data.searches) do
        lines[i] = ToLine(entry)
    end
    return table.concat(lines, "\n")
end

-- Returns the entry, or nil and what's wrong with the line.
local function FromLine(line)
    local entry = { format = FORMAT }
    for part in (line .. ";"):gmatch("([^;]*);") do
        part = part:match("^%s*(.-)%s*$")
        if not entry.name then
            entry.name = Unescape(part)
        elseif part ~= "" then
            local field, value = part:match("^(%w+)=(.*)$")
            if not field then return nil, part end
            value = Unescape(value)
            if field == "unsupported" then
                entry.unsupported = {}
                for text in value:gmatch("[^\n]+") do table.insert(entry.unsupported, text) end
            elseif BOOLEAN_FIELDS[field] then
                entry[field] = value == "true"
            elseif TEXT_FIELDS[field] then
                entry[field] = value
            elseif tonumber(value) and ZO_IsElementInNumericallyIndexedTable(Store.SEARCH_FIELDS, field) then
                entry[field] = tonumber(value)
            else
                return nil, part
            end
        end
    end
    if not entry.name or entry.name == "" or not entry.category then return nil, line end
    entry.sort = entry.sort or "unitPrice"
    return entry
end

local function IsSaved(entry)
    local key = Store.GetSearchKey(entry)
    for _, other in ipairs(data.searches) do
        if other.name == entry.name and Store.GetSearchKey(other) == key then return true end
    end
    return false
end

-- Adds the searches in the text to the saved ones. Returns how many were added, how many were there
-- already, and a list of the lines that couldn't be read.
function Store.ImportSearches(text)
    local added, known, unreadable = 0, 0, {}
    for line in text:gmatch("[^\r\n]+") do
        if line:find("%S") then
            local entry, problem = FromLine(line)
            if not entry then
                unreadable[#unreadable + 1] = problem
            elseif IsSaved(entry) then
                known = known + 1
            else
                table.insert(data.searches, entry)
                added = added + 1
            end
        end
    end
    if added > 0 then Changed() end
    return added, known, unreadable
end

-- For the import from AwesomeGuildStore.
function Store.AddImportedSearch(entry, toHistory)
    entry.format = FORMAT
    if toHistory then
        if #data.history < MAX_HISTORY then table.insert(data.history, entry) end
    elseif not IsSaved(entry) then
        table.insert(data.searches, entry)
        Changed()
        return true
    end
    return false
end

-- Backups ------------------------------------------------------------------------------------------

-- The searches as they were when you logged in, or nil when nothing changed since.
function Store.GetPreviousSearches()
    return type(data.previous) == "table" and data.previous or nil
end

function Store.RestorePreviousSearches()
    if not Store.GetPreviousSearches() then return false end
    data.searches, data.previous = data.previous, data.searches
    Changed()
    return true
end

-- Entries that aren't tables can't be shown, but aren't thrown away either.
local function SetAsideUnreadable()
    for i = #data.searches, 1, -1 do
        local entry = data.searches[i]
        if type(entry) ~= "table" then
            data.unreadable = data.unreadable or {}
            table.insert(data.unreadable, entry)
            table.remove(data.searches, i)
        else
            entry.name = type(entry.name) == "string" and entry.name or "Unnamed search"
            entry.category = entry.category or "AllItems"
        end
    end
end

function Store.InitializeSearches()
    local stored, backup = AdvancedTraderSearchesVars, AT.sv.searchesBackup
    local usable = AdvancedTraderSearches ~= nil and IsValid(stored)
    local note
    if usable then
        data = stored
    else
        data = { format = FORMAT, searches = {}, history = {} }
        AdvancedTraderSearchesVars = data
    end
    if IsValid(backup) and #backup.searches > 0
        and (not usable or (backup.changedAt or 0) > (stored.changedAt or 0)) then
        data.searches, data.changedAt = DeepCopy(backup.searches), backup.changedAt
        note = string.format("The file with your saved searches was missing or older than its backup; %d %s restored.",
            #data.searches, #data.searches == 1 and "search" or "searches")
    end
    if type(data.history) ~= "table" then data.history = {} end
    for i = #data.history, 1, -1 do
        if type(data.history[i]) ~= "table" then table.remove(data.history, i) end
    end
    SetAsideUnreadable()
    data.previous = DeepCopy(data.searches)

    if not AdvancedTraderSearches then
        note = "The part that saves your searches is turned off. Turn on \"AdvancedTrader Searches\" under Add-Ons; "
            .. "until then only their backup is used."
    end
    return note
end
