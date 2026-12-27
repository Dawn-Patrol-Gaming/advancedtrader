-- Draws the store window's pages as HTML, to look at the layout without the game:
--   luajit scripts/draw_store.lua <folder> [width height]   (from the repo root)
-- Pictures of the game are grey squares, and texts that would be cut off have a red line under them.

package.path = "scripts/?.lua;" .. package.path
local Game = require("fakegame")
local folder = assert(arg[1], "where to write to?")

local samples = {
    { "Dreugh Wax", 5, 4200 }, { "Rosin", 5, 3100 }, { "Tempering Alloy", 5, 5200 }, { "Chromium Plating", 5, 148000 },
    { "Perfect Roe", 5, 11500 }, { "Kuta", 5, 2600 }, { "Heartwood", 2, 310 }, { "Mundane Rune", 3, 420 },
    { "Crafting Motif 78: Moongrave Fane Shoulders", 4, 24500, ITEMTYPE_RACIAL_STYLE_MOTIF },
    { "Blueprint: Alinor Bookshelf, Grand Full", 4, 88000, ITEMTYPE_RECIPE },
    { "Sealed Woodworking Writ", 4, 9000, ITEMTYPE_MASTER_WRIT }, { "Bow of the Mother's Sorrow", 4, 6100, ITEMTYPE_WEAPON },
    { "Ring of Order's Wrath", 4, 2300, ITEMTYPE_ARMOR }, { "Ancestor Silk", 1, 19 }, { "Rubedite Ingot", 1, 12 },
}
for i, sample in ipairs(samples) do
    Game.items[i] = { name = sample[1], quality = sample[2], price = sample[3], type = sample[4] or ITEMTYPE_STYLE_MATERIAL,
        cp = sample[4] == ITEMTYPE_WEAPON and 160 or 0, isBook = sample[4] == ITEMTYPE_RACIAL_STYLE_MOTIF,
        known = i % 2 == 0, unresearched = true }
end
Game.guilds = { { 11, "The Dawn Patrol Trading Company" }, { 22, "Moonlit Market" } }
Game.stores, Game.listings = { [11] = {}, [22] = {} }, { [11] = {}, [22] = {} }
math.randomseed(4)
for i = 1, 60 do
    local id = (i - 1) % #samples + 1
    local count = samples[id][4] and 1 or math.random(1, 200)
    local unit = samples[id][3] * (0.35 + math.random())
    local isWrit = samples[id][4] == ITEMTYPE_MASTER_WRIT
    local entry = { id = i, link = Game.Link(id, isWrit and 120000 or 0), count = count, price = math.floor(unit * count),
        seller = "@someseller" .. i, time = math.random(4000, 2592000) }
    table.insert(Game.stores[11], entry)
    if i <= 14 then table.insert(Game.listings[11], entry) end
    if i <= 22 then Game.bags[BAG_BACKPACK][i] = { link = entry.link, count = count } end
end
Game.gold = 1234567
local size = arg[2] and { tonumber(arg[2]), tonumber(arg[3]) } or { 1920, 1080 }
GuiRoot.rect = { 0, 0, size[1], size[2] }

local _, Store = Game.Login()
Store.SaveSearch({ category = "AllMaterials", qualityMin = 5, dealMin = 3 }, "Gold mats, good deals")
Store.SaveSearch({ category = "AllConsumables", unknown = "any", priceMax = 20000 }, "Motifs and recipes I don't know yet")
Store.SaveSearch({ text = "heartwood", category = "AllItems", unitPriceMax = 250 }, "Heartwood under 250")
for _, text in ipairs({ "kuta", "perfect roe", "mundane rune" }) do
    Store.AddToHistory({ text = text, category = "AllItems" })
end

local STYLE = [[<!DOCTYPE html><meta charset="utf-8"><style>
body{margin:0;background:#4b5248;position:relative;overflow:hidden;width:100vw;height:100vh}
div{position:absolute;box-sizing:border-box;font-family:"Arial Narrow",Arial;white-space:pre}
.label{overflow:hidden;text-overflow:ellipsis}.cut{border-bottom:2px solid red}
.pic{background:#8d8f8a;opacity:.55;border-radius:3px}</style>]]
local SCRIPT = [[<script>document.querySelectorAll('.label').forEach(e=>{
if(e.scrollWidth>e.clientWidth+1)e.classList.add('cut')})</script>]]

local function Markup(text)
    text = text:gsub("&", "&amp;"):gsub("<", "&lt;")
    text = text:gsub("|t(%d+):(%d+):.-|t", '<i class="pic" style="display:inline-block;width:%1px;height:%2px"></i>')
    return (text:gsub("|c(%x%x%x%x%x%x)", '<span style="color:#%1">'):gsub("|r", "</span>"))
end

local function Css(color)
    return string.format("rgba(%d,%d,%d,%.2f)", color[1] * 255, color[2] * 255, color[3] * 255, color[4] or 1)
end

local function Draw(name)
    local out = { STYLE }
    local function Box(css, text) out[#out + 1] = string.format('<div style="%s">%s</div>', css, text or "") end
    local function Text(box, height, text, color, alignment, fontSize, isBold)
        local align = alignment == TEXT_ALIGN_RIGHT and "right" or alignment == TEXT_ALIGN_CENTER and "center" or "left"
        out[#out + 1] = string.format('<div class="label" style="%sline-height:%dpx;color:%s;text-align:%s;font-size:%spx;%s">%s</div>',
            box, height, Css(color), align, fontSize, isBold and "font-weight:bold" or "", Markup(text))
    end
    local white, grey = { 0.88, 0.87, 0.82 }, { 0.4, 0.4, 0.4 }

    local function DrawControl(control)
        local l, t, r, b = control:GetRect()
        local height = b - t
        local alpha, holder = 1, control
        while holder do alpha, holder = alpha * (holder.alpha or 1), holder.parent end
        local box = string.format("left:%.1fpx;top:%.1fpx;width:%.1fpx;height:%.1fpx;opacity:%.2f;", l, t, r - l, height, alpha)
        if control.controlType == CT_BACKDROP or control.center then
            Box(string.format("%sbackground:%s;border:1px solid %s", box, Css(control.center or { 0, 0, 0, 0 }),
                Css(control.edge or { 0, 0, 0, 0 })))
        elseif control.controlType == CT_TEXTURE and control.texture then
            out[#out + 1] = '<div class="pic" style="' .. box .. '"></div>'
        elseif control.controlType == CT_LABEL and r == l then -- as wide as its text
            Box(string.format("right:%.1fpx;top:%.1fpx;color:%s;font-size:15px;text-shadow:0 0 3px #000", size[1] - r, b - 18,
                Css(control.color)), Markup(control.text))
        elseif control.controlType == CT_LABEL then
            local fontSize = control.font:match("|(%d+)|")
            if (control.maxLines or 1) > 1 then
                Box(string.format("%swhite-space:normal;color:%s;font-size:%spx", box, Css(control.color), fontSize), Markup(control.text))
            else
                Text(box, height, control.text, control.color, control.alignment, fontSize, control.font:find("BOLD"))
            end
        elseif control.template == "ZO_DefaultEdit" then
            local isEmpty = control:GetText() == ""
            Text(box, height, isEmpty and (control.defaultText or "") or control:GetText(), isEmpty and grey or white, nil, 18)
        elseif control.template == "ZO_ComboBox" then
            Box(box .. "border:1px solid #555;background:#0c0c0e")
            Text(box .. "padding:0 26px 0 8px;", height, control:GetText(), white, nil, 18)
        elseif control.template == "ZO_Slider" and control.low then
            local share = control.high > control.low and ((control.value or control.low) - control.low) / (control.high - control.low) or 0
            Box(string.format("left:%dpx;top:%dpx;width:%dpx;height:3px;background:#555", l, (t + b) / 2, r - l))
            Box(string.format("left:%dpx;top:%dpx;width:8px;height:18px;background:#bbb", l + share * (r - l - 8), (t + b) / 2 - 8))
        end
    end
    local function DrawAll(control)
        if control.hidden or control.alpha == 0 then return end
        if #control.anchors > 0 then DrawControl(control) end
        for _, child in ipairs(control.children) do DrawAll(child) end
    end
    DrawAll(Store.window)
    out[#out + 1] = SCRIPT

    local file = assert(io.open(folder .. "/" .. name .. ".html", "w"))
    file:write(table.concat(out, "\n"))
    file:close()
end

local function Search(search)
    Store.Browse.SetSearch(search)
    Game.Wait(4)
    if Game.IsWaiting() then Game.Answer() end
end

Game.chatter = { CHATTER_START_BANK, CHATTER_START_TRADINGHOUSE }
Game.bags[BAG_BANK] = Game.bags[BAG_BACKPACK]
Game.OnTalk()
Game.OpenStore()
Game.Answer()
Store.ShowPage("sell")
Game.Click(AdvancedTraderStorePageSell.items.rows[3])
Draw("sell")
AutoCategory = Game.MakeAutoCategory({
    [ITEMTYPE_WEAPON] = { "Gear", 10 }, [ITEMTYPE_ARMOR] = { "Gear", 10 }, [ITEMTYPE_RACIAL_STYLE_MOTIF] = { "Motifs", 90 },
    [ITEMTYPE_RECIPE] = { "Consumables", 80 }, [ITEMTYPE_MASTER_WRIT] = { "Consumables", 80 },
})
Game.Click(AdvancedTraderStorePageSellCategoriesChoice5)
Draw("groups")
AutoCategory = nil
Store.ShowPage("listings")
Draw("listings")
Store.ShowPage("browse")
Game.Wait(10)
if Game.IsWaiting() then Game.Answer() end
Search({ category = "AllWeapons", sort = "unitPrice" })
Draw("weapons")
Search({ category = "AllItems", sort = "deal" })
Draw("browse")
Search({ category = "AllConsumables", sort = "price" })
Draw("consumables")
