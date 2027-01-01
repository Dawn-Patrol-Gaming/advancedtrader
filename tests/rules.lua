-- What counts as passed in the game, from what tests\AdvancedTraderTests wrote down. Read by addontestlog\report.lua.
-- The numbers are those of the pages Store Window Tests (S), Tooltip Averages (A) and In-Game Tests (T, V, X) in BookStack.

-- Judges all entries of a kind: nil when there are none, false when one is bad.
local function Every(session, kind, IsWanted, IsGood, Describe)
    local found = session:All(kind, IsWanted)
    if #found == 0 then return nil end
    for _, data in ipairs(found) do
        if not IsGood(data) then return false, Describe and Describe(data) end
    end
    return true, string.format("%d seen", #found)
end

-- Whether a suggested listing price is as far over or under its base as set. Logs from before 2026-12-29 have no base.
local function IsSuggestedPrice(d)
    if not d.base then return d.each == d.ours end
    return math.abs(d.each - d.base * (1 + d.percent / 100)) <= 0.011
end

-- true when everything was seen at least once, else nil.
local function Seen(session, kind, wanted)
    for _, IsWanted in ipairs(wanted) do
        if not session:First(kind, IsWanted) then return nil end
    end
    return true
end

local function List(values) return table.concat(values or {}, ", ") end
local HUD = { hud = true, hudui = true }

local function DescribeListing(d)
    return string.format("%s from the %s: %d of %d listed%s%s", tostring(d.item), tostring(d.from), d.good or 0, d.asked or 0,
        d.error and ", " .. d.error or "", d.before and string.format(", had %d and now %d", d.before.all, d.after.all) or "")
end
local function IsListedRight(d)
    if d.isUnknown or d.good ~= d.asked then return false end
    return not d.isAlone or d.before.all - d.after.all == d.good * d.quantity
end
local function WasClosed(d) return d.error == "dropped" or d.error and d.error:find("the store was closed", 1, true) ~= nil end
local function Listing(IsWanted)
    -- Closing the window on purpose (K5) ends what's still to come; that isn't a failure.
    return function(session)
        return Every(session, "listed", function(d) return d.isUnknown or IsWanted(d) and not WasClosed(d) end, IsListedRight, DescribeListing)
    end
end

local function Results(IsWanted, IsGood)
    return function(session)
        return Every(session, "results", IsWanted, IsGood, function(d) return d.search .. ", " .. d.shown .. " items" end)
    end
end

local function Setting(name)
    return function(session) if session:First("setting", function(d) return d.name == name end) then return true end end
end

local function Layout(page)
    return function(session)
        return Every(session, "layout", function(d) return d.page == page end, function(d) return #d.outside == 0 and d.isRow ~= false end,
            function(d) return "outside the window: " .. List(d.outside) .. (d.isRow == false and "; bags not in one row" or "") end)
    end
end

local function TooltipOn(page)
    return function(session)
        return Every(session, "tooltip", function(d) return d.page == page end, function(d)
            local isPlaced = d.side == d.wanted and d.isOnScreen
            return isPlaced and (d.compared == "none" or d.isComparedApart and d.compared == d.side)
        end, function(d) return string.format("%s: %s of the window, compared one %s", d.item, d.side, d.compared) end)
    end
end

return { name = "AdvancedTrader", tests = {
    { id = "S0", what = "Starts, with settings per server, last prices and the store window", Check = function(session)
        return Every(session, "started", nil, function(d) return d.isPerServer and d.isOldPlaceEmpty and (d.isStoreOn or d.isAgsOn) end,
            function(d) return string.format("per server %s, store %s", tostring(d.isPerServer), tostring(d.isStoreOn)) end)
    end },

    -- Window
    { id = "B1", what = "All three pages open, nothing outside the window", Check = function(session)
        for _, page in ipairs({ "browse", "sell", "listings" }) do
            local verdict, text = Layout(page)(session)
            if not verdict then return verdict, text end
        end
        return true
    end, look = "Icons in place, nothing overlaps; a menu, list or tooltip is in front of the window (B2)" },
    { id = "B3", what = "Closing leaves the game as it was", Check = function(session)
        return Every(session, "closed", function(d) return HUD[d.menu] end,
            function(d) return d.isTalkOver and not d.isBankOpen and not d.isBankHidden and not d.isPreviewing end,
            function(d) return string.format("conversation over %s (%s), bank open %s", tostring(d.isTalkOver), tostring(d.interaction),
                tostring(d.isBankOpen)) end)
    end, look = "Mouse and keys work normally afterwards, whether closed with X, Escape or by walking away" },
    { id = "L1", what = "Window at the right edge, the bags in one row", Check = function(session)
        return Every(session, "layout", function(d) return d.page == "sell" and not d.wasDragged end,
            function(d) return d.isRow and #d.outside == 0 and d.spaceRight <= 20 end, function(d) return d.spaceRight .. " from the edge" end)
    end },
    { id = "L2", what = "Tooltips beside the window, on the Buy and the Sell page", Check = function(session)
        local isBrowse, text = TooltipOn("browse")(session)
        if isBrowse == false then return false, text end
        local isSell, text2 = TooltipOn("sell")(session)
        if isSell == false then return false, text2 end
        return isBrowse and isSell
    end },
    { id = "L2b", what = "With what you're wearing beside it, for gear", Check = function(session)
        if session:First("tooltip", function(d) return d.isGear and d.isRoomForTwo and d.compared ~= "none" and d.isComparedApart end) then return true end
    end },
    { id = "L3", what = "Dragged window stays there, tooltips on its other side", Check = function(session)
        if session:First("opened", function(d) return d.dragged end) and session:First("tooltip", function(d) return d.side == "right" end) then
            return true
        end
    end, look = "The window opens where you left it" },
    { id = "L4", what = "\"Window back to its place\"", Check = function(session)
        if session:First("setting", function(d) return d.name == "storeWindowPosition" and d.to == false end) then return true end
    end },
    { id = "L5", what = "Reload after listing from the bank", Check = function(session, previous)
        if not previous or not previous:First("reload") or not previous:First("bank visit") then return nil end
        local last = previous:All("reload")
        if last[#last].isBankOpen then return false, "the bank was still open" end
        return session:First("error", function(d) return d.text:find("nventory.lua", 1, true) end) == nil
    end, look = "The inventory works after the reload" },

    -- Buy page
    { id = "C1", what = "Searches by itself after a category and a quality", Check = Results(function(d) return d.category ~= "AllItems" and d.qualityMin end,
        function(d) return d.isQualityRight end) },
    { id = "C2", what = "Finds part of a name", Check = Results(function(d) return d.text and #d.text >= 3 and d.shown > 0 end, function() return true end) },
    { id = "C3", what = "Sorts by all four columns, both ways", Check = function(session)
        local verdict, text = Results(function(d) return d.shown > 1 end, function(d) return d.isSorted end)(session)
        if not verdict then return verdict, text end
        local wanted = {}
        for _, sort in ipairs({ "unitPrice", "price", "time", "deal" }) do
            for _, isDescending in ipairs({ false, true }) do
                wanted[#wanted + 1] = function(d) return d.sort == sort and d.isDescending == isDescending and d.shown > 1 end
            end
        end
        return Seen(session, "results", wanted)
    end },
    { id = "C4", what = "Deal and Show filters", Check = function(session)
        local verdict, text = Results(function(d) return d.dealMin end, function(d) return d.isDealRight end)(session)
        if not verdict then return verdict, text end
        return Seen(session, "results", { function(d) return d.unknown end })
    end, look = "\"Don't know yet\" shows only what you don't know" },
    { id = "C5", what = "Show more results; another guild and back", Check = function(session)
        if session:First("show more") and #session:All("guild") > 1 then return true end
    end, look = "The first guild's results are still there when you come back" },
    { id = "C6", what = "An icon above the results", Check = Results(function(d) return d.subcategory ~= nil end, function() return true end),
        look = "Only that type is shown" },
    { id = "C7", what = "Price has the color of its deal", Check = Results(function(d) return (d.coloredRows or 0) > 0 end,
        function(d) return d.colorsRight end) },
    { id = "D2", what = "Saved search brings its filters back", Check = function(session)
        return Every(session, "saved search used", nil, function(d) return d.isSame end, function(d) return d.name end)
    end },
    { id = "D3", what = "Rename, move and delete a saved search", Check = function(session)
        return Seen(session, "saved searches", { function(d) return d.what == "RenameSavedSearch" end,
            function(d) return d.what == "MoveSavedSearch" end, function(d) return d.what == "DeleteSavedSearch" end })
    end, look = "Each did what it says" },
    { id = "D4", what = "Saved searches are still there after a reload", Check = function(session, previous)
        local changes = previous and previous.world == session.world and previous:All("saved searches")
        local started = session:First("started")
        if not changes or #changes == 0 or not started then return nil end
        local count = changes[#changes].count
        return started.savedSearches == count, string.format("%d before, %d after", count, started.savedSearches)
    end },
    { id = "E1", what = "Asks before buying; Cancel buys nothing", Check = function(session)
        local asked = #session:All("buy asked", function(d) return d.confirm end)
        if asked > #session:All("buy started") then return true end
    end },
    { id = "E2", what = "Buys once, for the price shown", Check = function(session)
        return Every(session, "bought", function(d) return d.isGood end, function(d) return d.paid == d.price and d.state == "bought" end,
            function(d) return string.format("%s for %s, paid %s", d.item, tostring(d.price), tostring(d.paid)) end)
    end, look = "It arrives by mail" },

    -- Sell page
    { id = "F1", what = "Starts with your last price", Check = function(session)
        return Every(session, "picked", function(d) return d.from == "last" end, function(d) return d.each == d.last end)
    end },
    { id = "F2", what = "Starts with AdvancedTrader's price when never listed", Check = function(session)
        return Every(session, "picked", function(d) return d.from == "ours" end, function(d) return IsSuggestedPrice(d) and d.last == nil end)
    end },
    { id = "F9", what = "Suggested price some percent over or under the lowest, average or highest", Check = function(session)
        return Every(session, "adjusted price", nil, IsSuggestedPrice,
            function(d) return string.format("%s: %s, but %d%% on %s", d.item, d.each, d.percent, d.base) end)
    end },
    { id = "F4", what = "Lists a part of a stack from the backpack", Check = Listing(function(d) return d.from == "backpack" and d.isPart end) },
    { id = "F5", what = "Lists from the craft bag", Check = Listing(function(d) return d.from == "craft bag" end) },
    { id = "F6", what = "Lists a sealed master writ", Check = Listing(function(d) return d.isVoucher end), look = "The total was right for the whole writ" },
    { id = "F7", what = "What's known about the price, below the listing form", Check = function(session)
        return Every(session, "picked", function(d) return (d.lines or 0) > 0 and d.isRoom end,
            function(d) return d.areDetailsShown end, function(d) return d.item end)
    end, look = "The same numbers as on the item's tooltip; nothing cut off" },
    { id = "F8", what = "A stack never listed before starts at 1, or whole if bought in bulk", Check = function(session)
        return Every(session, "first quantity", nil, function(d) return d.quantity == (d.isBulk and d.most or 1) end,
            function(d) return string.format("%s started at %d", d.item, d.quantity) end)
    end, look = "Potions, food, materials and the like start whole; style pages, recipes, furniture and so on at 1" },
    { id = "N2", what = "Several listings from one stack", Check = Listing(function(d) return d.asked > 1 and d.from ~= "bank" end),
        look = "The sliders and fields of the form follow each other (F3, N1)" },
    { id = "N3", what = "Several listings from the bank", Check = Listing(function(d) return d.asked > 1 and d.from == "bank" end) },
    { id = "N4", what = "A single item can only be listed once", Check = function(session)
        return Every(session, "picked", function(d) return d.stack == 1 end, function(d) return d.button == "List it" end, function(d) return d.button end)
    end },
    { id = "K2", what = "Lists from the bank, window stays, the bank's doesn't show", Check = function(session)
        local verdict, text = Every(session, "bank visit", function(d) return not d.isClosed end,
            function(d) return d.windowStayed and not d.bankShown and d.isStoreBack end,
            function(d) return string.format("window stayed %s, bank shown %s", tostring(d.windowStayed), tostring(d.bankShown)) end)
        if not verdict then return verdict, text end
        return Listing(function(d) return d.from == "bank" end)(session)
    end },
    { id = "K3", what = "Three from the bank in a row", Check = function(session)
        if not session:First("list", function(d) return d.from == "bank" and d.waiting >= 3 end) then return nil end
        return Listing(function(d) return d.from == "bank" end)(session)
    end },
    { id = "K5", what = "Closed while something is fetched from the bank", Check = function(session)
        if not session:First("bank visit", function(d) return d.isClosed end) then return nil end
        return Every(session, "closed", function(d) return HUD[d.menu] end, function(d) return d.isTalkOver and not d.isBankOpen and not d.isBankHidden end)
    end, look = "The bank and the store open normally afterwards (K4)" },
    { id = "J1", what = "Icons above the items", Check = function(session)
        if #session:All("bag", function(d) return d.bag == "backpack" or d.bag == "bank" end) > 3 then return true end
    end, look = "The same items as those icons show in your bag; AutoCategory's headings are the same as in the bag (J3)" },
    { id = "J4", what = "A heading closes and opens its group", Check = function(session)
        return Seen(session, "group", { function(d) return not d.wasClosed end, function(d) return d.wasClosed end })
    end },

    -- My listings
    { id = "G1", what = "Listings of two guilds, all of them shown", Check = function(session)
        local verdict, text = Every(session, "listings", function(d) return d.page == "listings" end, function(d) return d.items == d.count end,
            function(d) return string.format("%d shown, the store has %d", d.items, d.count) end)
        if not verdict then return verdict, text end
        local guilds, count = {}, 0
        for _, data in ipairs(session:All("listings", function(d) return d.page == "listings" end)) do
            if not guilds[data.guild] then guilds[data.guild], count = true, count + 1 end
        end
        return count > 1 or nil
    end },
    { id = "G2", what = "Takes a listing down after asking", Check = function(session)
        if not session:First("take down asked") then return nil end
        return Every(session, "taken down", nil, function(d) return d.isGood and (not d.used or not d.usedBefore or d.used < d.usedBefore) end,
            function(d) return d.item .. ": " .. tostring(d.error) end)
    end, look = "The item comes back by mail" },
    { id = "G3", what = "\"See what others ask for it\"", Check = function(session) if session:First("search for item") then return true end end },
    { id = "G4", what = "An item's pages on TTC and ESO-Hub, from the menu", Check = function(session)
        return Seen(session, "site opened", { function(d) return d.site == "TTC: current listings" end,
            function(d) return d.site == "TTC: price history" end, function(d) return d.site:find("ESO-Hub", 1, true) ~= nil end })
    end, look = "The browser shows the right item on all three" },

    -- Trader
    { id = "H1", what = "Straight to the Buy page at a trader", Check = function(session)
        return Every(session, "talked to a trader", function(d) return not d.shift end, function(d) return d.isStoreOpen end)
    end },
    { id = "H2", what = "The dialog with Shift", Check = function(session)
        return Every(session, "talked to a trader", function(d) return d.shift end, function(d) return not d.isStoreOpen end)
    end },
    { id = "H3", what = "Several traders in a row", Check = function(session)
        if #session:All("opened", function(d) return d.isTrader end) >= 3 then return true end
    end, look = "The filters stay; no stutter (see SLOW PICTURES)" },

    -- Preview
    { id = "M1", what = "Preview beside the window", Check = function(session)
        return Every(session, "preview", function(d) return d.isPreviewing and not d.isAside end, function(d) return d.isCamera and not d.isWindowHidden end)
    end, look = "The item is in the middle of the free space and can be turned; a plan shows its furniture (M2)" },
    { id = "M3", what = "Ending the preview brings the store back", Check = function(session)
        return Every(session, "preview ended", function(d) return not d.isClosing and d.isStoreOpen end,
            function(d) return d.isWindowShown and d.isStoreCamera end)
    end, look = "Same place in the list, the item is marked; what you were about to list is unchanged (M5)" },
    { id = "M6", what = "Window gives way when there's no room", Check = function(session)
        if not session:First("preview", function(d) return d.isAside and d.isWindowHidden end) then return nil end
        return Every(session, "preview ended", function(d) return d.wasAside and not d.isClosing and d.isStoreOpen end, function(d) return d.isWindowShown end)
    end },

    { id = "M7", what = "Moving the window out of the way and back during a preview", Check = function(session)
        if #session:All("window aside") < 2 then return nil end
        return Every(session, "window aside", function() return true end,
            function(d) return d.isWindowHidden == d.isAside and d.isHandleHidden ~= d.isAside and d.isCamera end)
    end, look = "The item moves to the middle of the screen and back beside the window; the button on the right edge works" },

    -- Tooltips
    { id = "A1", what = "Price, averages and sources on tooltips", Check = function(session)
        return Every(session, "price lines", function(d) return d.hasPrice and d.spreads and d.sources end, function(d) return d.blocks == 2 end)
    end, look = "Nothing is cut off; the lowest and highest fit TTC's and ESO-Hub's own (A2)" },
    { id = "A3", what = "Averages can be turned off without a reload", Check = function(session)
        if not Setting("showTooltipSpreads")(session) then return nil end
        return Every(session, "price lines", function(d) return d.hasPrice and not d.spreads and d.sources end, function(d) return d.blocks == 1 end)
    end },
    { id = "A4", what = "Averages include your guilds", Check = function(session)
        if session:First("price lines", function(d) return d.hasGuilds and d.spreads end) then return true end
    end },
    { id = "T2", what = "Nothing without a price", Check = function(session)
        if session:First("price lines", function(d) return not d.hasPrice end) then return true end
    end },
    { id = "T5", what = "Price lines in five or more menus", Check = function(session)
        local menus, count = {}, 0
        for _, data in ipairs(session:All("price lines", function(d) return d.hasPrice end)) do
            if not menus[data.menu] then menus[data.menu], count = true, count + 1 end
        end
        if count >= 5 then return true end
    end },
    { id = "V5", what = "Value column's price can be turned off", Check = Setting("showInventoryPrice"), look = "The merchant's values are back at once; sorting by Value fits the numbers (V1, V2)" },
    { id = "X1", what = "Other tooltips can be turned off", Check = Setting("hideOtherTooltips"), look = "Only AdvancedTrader's lines are left, and the others come back (X3)" },
} }
