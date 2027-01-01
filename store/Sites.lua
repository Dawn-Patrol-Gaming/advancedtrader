-- Tamriel Trade Centre and ESO-Hub in the menus of the store's rows: an item's page there, in the browser. The game
-- asks before it opens one. Entries only appear while the site's own addon is on, and for items the site knows.

local AT = AdvancedTrader
local Store = AT.Store

-- TTC sorts items by its own numbers, so its addon has to make the address.
local function GetTTCItem(link)
    if not TamrielTradeCentre_ItemInfo or not TamrielTradeCentrePrice then return nil end
    local ok, info = pcall(TamrielTradeCentre_ItemInfo.New, TamrielTradeCentre_ItemInfo, link)
    return ok and info and info.ID and info or nil
end

-- What ESO-Hub calls an item: the numbers of its link without the enchantment and what only concerns this one piece.
local function GetEsoHubKey(link)
    if not LibEsoHubPrices or not LibEsoHubPrices.GetItemPriceData then return nil end
    local ok, data = pcall(LibEsoHubPrices.GetItemPriceData, link)
    if ok and data then
        local numbers, key = {}, {}
        for number in link:match("item:([%d:]+)"):gmatch("%d+") do numbers[#numbers + 1] = number end
        for _, index in ipairs({ 1, 2, 3, 7, 8, 9, 10, 11, 12, 21 }) do key[#key + 1] = numbers[index] end
        return table.concat(key, ":")
    end
    -- Links from the craft bag can have another level than those for sale. Its addon has a list for them.
    local others = LibEsoHubPrices.internal and LibEsoHubPrices.internal.fallbackStrings
    return others and others[GetItemLinkItemId(link)] or nil
end

local SITES = {
    { name = "TTC: current listings", Find = GetTTCItem,
      Open = function(info) TamrielTradeCentrePrice:SearchOnline(info) end },
    { name = "TTC: price history", Find = GetTTCItem,
      Open = function(info) TamrielTradeCentrePrice:PriceDetailOnline(info) end },
    { name = "ESO-Hub: prices and history", Find = GetEsoHubKey,
      Open = function(key)
          RequestOpenUnsafeURL(string.format("https://eso-hub.com/%s/trading-addon-redirect/%s", GetCVar("language.2"), key))
      end },
}

function Store.OpenSite(site, found)
    site.Open(found)
end

-- For the menu of a row.
function Store.AddSitesToMenu(item)
    for _, site in ipairs(SITES) do
        local found = site.Find(item.link)
        if found then AddMenuItem(site.name, function() Store.OpenSite(site, found) end) end
    end
end
