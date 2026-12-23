-- The parts the store window is made of: labels, buttons, fields, dropdowns and lists, in one look.
--
-- Positions are given from the top left of the parent. Colours are { r, g, b, a }.

local AT = AdvancedTrader
local Store = AT.Store

local Widgets = {}
Store.Widgets = Widgets

Widgets.COLORS = {
    window = { 0.045, 0.05, 0.06, 0.97 },
    panel = { 0.085, 0.09, 0.105, 0.95 },
    field = { 0.02, 0.02, 0.025, 1 },
    line = { 0.24, 0.26, 0.3, 1 },
    text = { 0.88, 0.87, 0.82, 1 },
    dim = { 0.58, 0.59, 0.58, 1 },
    accent = { 0.43, 0.71, 1, 1 },
    gold = { 0.93, 0.79, 0.35, 1 },
    warning = { 0.96, 0.55, 0.25, 1 },
    button = { 0.13, 0.145, 0.17, 1 },
    buttonOver = { 0.19, 0.22, 0.27, 1 },
    buttonOn = { 0.12, 0.27, 0.42, 1 },
    row = { 1, 1, 1, 0.025 },
    rowOver = { 0.43, 0.71, 1, 0.16 },
    rowOn = { 0.43, 0.71, 1, 0.24 },
}
local COLORS = Widgets.COLORS

Widgets.FONTS = {
    normal = "$(MEDIUM_FONT)|16|soft-shadow-thin",
    small = "$(MEDIUM_FONT)|14|soft-shadow-thin",
    bold = "$(BOLD_FONT)|16|soft-shadow-thin",
    title = "$(BOLD_FONT)|20|soft-shadow-thin",
}
local FONTS = Widgets.FONTS

local ARROW_UP = "EsoUI/Art/Miscellaneous/list_sortHeader_icon_sortUp.dds"
local ARROW_DOWN = "EsoUI/Art/Miscellaneous/list_sortHeader_icon_sortDown.dds"

local nameCount = 0

-- The game's own templates name their parts after themselves, so controls made from them need a name.
local function NewName(kind)
    nameCount = nameCount + 1
    return AT.name .. "Store" .. kind .. nameCount
end

local function Create(parent, controlType)
    return WINDOW_MANAGER:CreateControl(NewName("Part"), parent, controlType)
end

function Widgets.Place(control, x, y, width, height)
    control:ClearAnchors()
    control:SetAnchor(TOPLEFT, control:GetParent(), TOPLEFT, x, y)
    if width then control:SetDimensions(width, height) end
end

function Widgets.Panel(parent, color, withEdge)
    local panel = Create(parent, CT_BACKDROP)
    panel:SetCenterColor(unpack(color))
    panel:SetEdgeTexture("", 1, 1, 1)
    if withEdge then
        panel:SetEdgeColor(unpack(COLORS.line))
    else
        panel:SetEdgeColor(0, 0, 0, 0)
    end
    return panel
end

function Widgets.Label(parent, text, font, color, alignment)
    local label = Create(parent, CT_LABEL)
    label:SetFont(font or FONTS.normal)
    label:SetColor(unpack(color or COLORS.text))
    label:SetHorizontalAlignment(alignment or TEXT_ALIGN_LEFT)
    label:SetVerticalAlignment(TEXT_ALIGN_CENTER)
    label:SetWrapMode(TEXT_WRAP_MODE_ELLIPSIS)
    label:SetMaxLineCount(1)
    label:SetText(text or "")
    return label
end

-- text: a string, or a function returning one or nil.
function Widgets.AddTooltip(control, text, side)
    control:SetMouseEnabled(true)
    ZO_PostHookHandler(control, "OnMouseEnter", function()
        local shown = type(text) == "function" and text() or type(text) == "string" and text
        if not shown or shown == "" then return end
        InitializeTooltip(InformationTooltip, control, side or BOTTOM, 0, side and 0 or -6)
        SetTooltipText(InformationTooltip, shown)
    end)
    ZO_PostHookHandler(control, "OnMouseExit", function() ClearTooltip(InformationTooltip) end)
end

-- A flat button with a text, an icon, or the icon above the text. button.SetOn(on) keeps it highlighted.
function Widgets.Button(parent, text, OnClick, iconTexture, iconSize)
    local button = Widgets.Panel(parent, COLORS.button, true)
    button:SetMouseEnabled(true)
    local isOn, isEnabled, isOver = false, true, false

    if iconTexture then
        button.icon = Create(button, CT_TEXTURE)
        button.icon:SetTexture(iconTexture)
        button.icon:SetDimensions(iconSize, iconSize)
        button.icon:SetAnchor(text and TOP or CENTER, button, text and TOP or CENTER, 0, 0)
    end
    if text then
        button.label = Widgets.Label(button, text, iconTexture and FONTS.small or FONTS.normal, nil, TEXT_ALIGN_CENTER)
        button.label:SetAnchor(TOPLEFT, button, TOPLEFT, 4, iconTexture and iconSize - 4 or 0)
        button.label:SetAnchor(BOTTOMRIGHT, button, BOTTOMRIGHT, -4, iconTexture and -2 or 0)
    end

    local function Update()
        local color = isOn and COLORS.buttonOn or isOver and isEnabled and COLORS.buttonOver or COLORS.button
        button:SetCenterColor(unpack(color))
        button:SetEdgeColor(unpack(isOn and COLORS.accent or COLORS.line))
        button:SetAlpha(isEnabled and 1 or 0.4)
    end
    button:SetHandler("OnMouseEnter", function() isOver = true Update() end)
    button:SetHandler("OnMouseExit", function() isOver = false Update() end)
    button:SetHandler("OnMouseUp", function(_, mouseButton, upInside, ctrl, alt, shift)
        if not upInside or not isEnabled then return end
        if mouseButton ~= MOUSE_BUTTON_INDEX_LEFT and mouseButton ~= MOUSE_BUTTON_INDEX_RIGHT then return end
        PlaySound(SOUNDS.DEFAULT_CLICK)
        OnClick(mouseButton, shift)
    end)
    function button.SetOn(on) isOn = on Update() end
    function button.SetEnabled(enabled) isEnabled = enabled Update() end
    Update()
    return button
end

-- "12", "1,500", "10k" or "2.5m" as a number; nil when it's empty or none.
function Widgets.ParseNumber(text)
    text = zo_strlower(text or ""):gsub("[%s,]", "")
    local digits, unit = text:match("^([%d%.]+)([km]?)$")
    local number = tonumber(digits)
    if not number then return nil end
    return number * (unit == "k" and 1000 or unit == "m" and 1000000 or 1)
end

-- The shortest text that says the same; whole gold, or up to two decimals.
function Widgets.NumberText(number)
    if not number then return "" end
    local text = string.format("%.2f", number):gsub("0+$", "")
    return (text:gsub("%.$", ""))
end

-- A text field. OnChange(text) runs while typing and OnEnter() for the Enter key; neither for SetValue.
-- field.OnLeave() can be set, for when typing is over.
function Widgets.Edit(parent, placeholder, OnChange, OnEnter)
    local field = Widgets.Panel(parent, COLORS.field, true)
    field:SetMouseEnabled(true)
    local edit = CreateControlFromVirtual(NewName("Edit"), field, "ZO_DefaultEdit")
    edit:ClearAnchors()
    edit:SetAnchor(TOPLEFT, field, TOPLEFT, 7, 3)
    edit:SetAnchor(BOTTOMRIGHT, field, BOTTOMRIGHT, -7, -3)
    edit:SetFont(FONTS.normal)
    edit:SetMaxInputChars(100)
    edit:SetDefaultText(placeholder or "")
    field.edit = edit
    local isSetting = false
    edit:SetHandler("OnTextChanged", function()
        if not isSetting then OnChange(edit:GetText()) end
    end)
    ZO_PostHookHandler(edit, "OnEnter", function()
        if OnEnter then OnEnter() end
    end)
    ZO_PostHookHandler(edit, "OnFocusGained", function() field:SetEdgeColor(unpack(COLORS.accent)) end)
    ZO_PostHookHandler(edit, "OnFocusLost", function()
        field:SetEdgeColor(unpack(COLORS.line))
        if field.OnLeave then field.OnLeave() end
    end)
    field:SetHandler("OnMouseUp", function() edit:TakeFocus() end)
    -- What you're typing is never replaced under your hands.
    function field.SetValue(text, evenWithFocus)
        if edit:HasFocus() and not evenWithFocus or edit:GetText() == text then return end
        isSetting = true
        edit:SetText(text)
        isSetting = false
    end
    return field
end

-- Choices as { { name, value }, ... }; values can be nil. dropdown.SetChoices and dropdown.SetValue don't
-- call OnSelect.
function Widgets.Dropdown(parent, OnSelect)
    local control = CreateControlFromVirtual(NewName("Dropdown"), parent, "ZO_ComboBox")
    local comboBox = ZO_ComboBox_ObjectFromContainer(control)
    comboBox:SetSortsItems(false)
    comboBox:SetFont(FONTS.normal)
    local choices = {}
    function control.SetChoices(newChoices)
        choices = newChoices
        comboBox:ClearItems()
        for _, choice in ipairs(choices) do
            comboBox:AddItem(comboBox:CreateItemEntry(choice.name, function() OnSelect(choice.value, choice) end),
                ZO_COMBOBOX_SUPPRESS_UPDATE)
        end
    end
    function control.SetValue(value)
        for i, choice in ipairs(choices) do
            if choice.value == value then
                comboBox:SelectItemByIndex(i, true)
                return
            end
        end
        comboBox:SetSelectedItemText("")
    end
    return control
end

-- A row of small buttons for a range of levels, like quality. Click one for just that one, another one to
-- have everything up to it too, and a chosen one again to clear it. OnChange(min, max), nil for none.
function Widgets.LevelButtons(parent, levels, OnChange)
    local holder = Create(parent, CT_CONTROL)
    local buttons, low, high = {}, nil, nil

    local function Update()
        for i, button in ipairs(buttons) do
            button.SetOn(low ~= nil and i >= low and i <= high)
        end
    end
    local function Click(i)
        if not low then
            low, high = i, i
        elseif low == i and high == i then
            low, high = nil, nil
        elseif i < low then
            low = i
        elseif i > high then
            high = i
        else
            low, high = i, i
        end
        Update()
        OnChange(low and levels[low].value, high and levels[high].value)
    end
    for i, level in ipairs(levels) do
        local button = Widgets.Button(holder, nil, function() Click(i) end, level.icon, 26)
        if level.color then
            local mark = Widgets.Panel(button, { level.color[1], level.color[2], level.color[3], 1 })
            mark:SetAnchor(TOPLEFT, button, TOPLEFT, 6, 9)
            mark:SetAnchor(BOTTOMRIGHT, button, BOTTOMRIGHT, -6, -9)
        end
        Widgets.AddTooltip(button, level.name .. "\nClick another one as well for a range.")
        buttons[i] = button
    end
    function holder.LayOut(width, height)
        holder:SetDimensions(width, height)
        local step = (width + 4) / #buttons
        for i, button in ipairs(buttons) do
            Widgets.Place(button, (i - 1) * step, 0, step - 4, height)
        end
    end
    -- One end missing means open to that side.
    function holder.SetValue(minValue, maxValue)
        low, high = nil, nil
        if minValue or maxValue then
            for i, level in ipairs(levels) do
                if level.value >= (minValue or levels[1].value) and level.value <= (maxValue or levels[#levels].value) then
                    low, high = low or i, i
                end
            end
        end
        Update()
    end
    return holder
end

function Widgets.Slider(parent, OnChange)
    local slider = CreateControlFromVirtual(NewName("Slider"), parent, "ZO_Slider")
    slider:SetOrientation(ORIENTATION_HORIZONTAL)
    local isSetting = false
    slider:SetHandler("OnValueChanged", function(_, value)
        if not isSetting then OnChange(value) end
    end)
    slider:SetHandler("OnMouseWheel", function(_, delta)
        local minValue, maxValue = slider:GetMinMax()
        slider:SetValue(zo_clamp(slider:GetValue() + delta * slider:GetValueStep(), minValue, maxValue))
    end)
    function slider.SetRange(minValue, maxValue, step, value)
        isSetting = true
        slider:SetMinMax(minValue, maxValue)
        slider:SetValueStep(step)
        slider:SetValue(value)
        isSetting = false
    end
    return slider
end

-- Lists --------------------------------------------------------------------------------------------

local ROW_TYPE = 1

-- options:
--   rowHeight
--   Build(row)              once per row control: creates what's in it
--   Fill(row, item)         shows an item in it
--   OnEnter(row, item), OnExit(row, item), OnClick(item, mouseButton, row), OnDoubleClick(item)
--   IsChosen(item)          optional: highlighted
-- list.Show(items, stayThere) shows them; without stayThere the list starts at the top.
function Widgets.List(parent, options)
    local list = CreateControlFromVirtual(NewName("List"), parent, "ZO_ScrollList")
    local rows, hovered = {}, nil

    local function UpdateBackground(row)
        local chosen = options.IsChosen and row.item and options.IsChosen(row.item)
        local color = chosen and COLORS.rowOn or row == hovered and COLORS.rowOver or COLORS.row
        row.background:SetCenterColor(unpack(color))
    end

    local function Leave(row)
        if hovered ~= row then return end
        hovered = nil
        if options.OnExit then options.OnExit(row, row.item) end
    end

    local function BuildRow(row)
        row.background = Widgets.Panel(row, COLORS.row)
        row.background:SetAnchor(TOPLEFT, row, TOPLEFT, 0, 1)
        row.background:SetAnchor(BOTTOMRIGHT, row, BOTTOMRIGHT, -2, -1)
        options.Build(row)
        row:SetHandler("OnMouseEnter", function()
            hovered = row
            UpdateBackground(row)
            if options.OnEnter then options.OnEnter(row, row.item) end
        end)
        row:SetHandler("OnMouseExit", function()
            Leave(row)
            UpdateBackground(row)
        end)
        row:SetHandler("OnMouseUp", function(_, mouseButton, upInside)
            if upInside and options.OnClick then options.OnClick(row.item, mouseButton, row) end
        end)
        row:SetHandler("OnMouseDoubleClick", function(_, mouseButton)
            if mouseButton == MOUSE_BUTTON_INDEX_LEFT and options.OnDoubleClick then options.OnDoubleClick(row.item) end
        end)
        rows[#rows + 1] = row
    end

    ZO_ScrollList_AddDataType(list, ROW_TYPE, "AdvancedTraderStoreRow", options.rowHeight, function(row, data)
        if not row.background then BuildRow(row) end
        row.item = data.item
        row:SetHeight(options.rowHeight)
        options.Fill(row, row.item)
        UpdateBackground(row)
    end, function(row)
        Leave(row) -- scrolled away under the mouse
    end)

    -- The game writes into what it's given to show, so it gets a wrapping: saved searches must stay clean.
    function list.Show(items, stayThere)
        ZO_ScrollList_Clear(list)
        local dataList = ZO_ScrollList_GetDataList(list)
        for i, item in ipairs(items) do
            dataList[i] = ZO_ScrollList_CreateDataEntry(ROW_TYPE, { item = item })
        end
        ZO_ScrollList_Commit(list)
        if not stayThere then ZO_ScrollList_ResetToTop(list) end
    end
    -- Shows the same items again, after something about them changed.
    function list.Refresh()
        ZO_ScrollList_RefreshVisible(list)
    end
    function list.GetHovered()
        return hovered and hovered.item
    end
    return list
end

-- Column headings for a list. columns: { { key, name, x, width, alignment, isSortable }, ... }; x counts from
-- the left of the list. OnSort(key) is called on a click. header.SetSort(key, descending) shows the arrow.
function Widgets.Header(parent, columns, OnSort)
    local header = Create(parent, CT_CONTROL)
    local parts = {}
    for _, column in ipairs(columns) do
        local label = Widgets.Label(header, column.name, FONTS.small, COLORS.dim, column.alignment)
        Widgets.Place(label, column.x, 0, column.width, 24)
        local arrow = Create(header, CT_TEXTURE)
        arrow:SetDimensions(16, 16)
        if column.alignment == TEXT_ALIGN_RIGHT then
            arrow:SetAnchor(LEFT, label, RIGHT, -1, 0)
        else
            arrow:SetAnchor(LEFT, label, LEFT, column.arrowX or 40, 0)
        end
        arrow:SetHidden(true)
        parts[#parts + 1] = { key = column.key, label = label, arrow = arrow }
        if column.isSortable then
            label:SetMouseEnabled(true)
            label:SetHandler("OnMouseEnter", function() label:SetColor(unpack(COLORS.text)) end)
            label:SetHandler("OnMouseExit", function() header.UpdateColors() end)
            label:SetHandler("OnMouseUp", function(_, _, upInside)
                if not upInside then return end
                PlaySound(SOUNDS.DEFAULT_CLICK)
                OnSort(column.key)
            end)
        end
    end
    local sortKey, isDescending
    function header.UpdateColors()
        for _, part in ipairs(parts) do
            local isSort = part.key == sortKey
            part.label:SetColor(unpack(isSort and COLORS.accent or COLORS.dim))
            part.arrow:SetHidden(not isSort)
            if isSort then part.arrow:SetTexture(isDescending and ARROW_DOWN or ARROW_UP) end
        end
    end
    function header.SetSort(key, descending)
        sortKey, isDescending = key, descending
        header.UpdateColors()
    end
    return header
end

-- An item's icon with the size of the stack on it, and its name with a smaller line below.
function Widgets.BuildItemCell(row, height)
    row.icon = Create(row, CT_TEXTURE)
    row.icon:SetDimensions(height - 10, height - 10)
    row.icon:SetAnchor(LEFT, row, LEFT, 6, 0)
    row.stack = Widgets.Label(row, "", FONTS.small, COLORS.text, TEXT_ALIGN_RIGHT)
    row.stack:SetAnchor(BOTTOMRIGHT, row.icon, BOTTOMRIGHT, 2, 3)
    row.name = Widgets.Label(row, "", FONTS.bold)
    row.note = Widgets.Label(row, "", FONTS.small, COLORS.dim)
end

function Widgets.PlaceItemCell(row, height, width)
    local x = height + 4
    row.nameX, row.nameY = x, height / 2 - 20
    row.name:SetDimensions(width - x, 20)
    row.note:SetDimensions(width - x, 18)
    row.note:SetAnchor(TOPLEFT, row, TOPLEFT, x, height / 2)
end

function Widgets.FillItemCell(row, item, note)
    row.icon:SetTexture(item.icon)
    row.stack:SetText(item.stackCount > 1 and tostring(item.stackCount) or "")
    row.name:SetText(item.name)
    row.name:SetColor(GetInterfaceColor(INTERFACE_COLOR_TYPE_ITEM_QUALITY_COLORS, item.quality))
    row.note:SetText(note or "")
    local isAlone = not note or note == "" -- then the name goes in the middle
    row.name:ClearAnchors()
    row.name:SetAnchor(TOPLEFT, row, TOPLEFT, row.nameX, row.nameY + (isAlone and 10 or 0))
end

-- The item's tooltip, right of the window so that it never covers the list. stackCount: for the value of the
-- whole stack in AdvancedTrader's lines. rightEdge: puts it inside the window instead, ending there.
function Widgets.ShowItemTooltip(owner, link, stackCount, rightEdge)
    if rightEdge then
        InitializeTooltip(ItemTooltip, owner, TOPRIGHT, rightEdge, 60, TOPLEFT)
    else
        InitializeTooltip(ItemTooltip, owner, TOPLEFT, 6, 60, TOPRIGHT)
    end
    AT.tooltipStackCount = stackCount
    ItemTooltip:SetLink(link)
    AT.tooltipStackCount = nil
end

function Widgets.HideItemTooltip()
    ClearTooltip(ItemTooltip)
end

function Widgets.LinkInChat(link)
    ZO_LinkHandler_InsertLink((link:gsub("^|H0", "|H1"))) -- with brackets around the name
end

function Widgets.FormatTimeLeft(seconds)
    if seconds >= 172800 then return string.format("%d days", math.floor(seconds / 86400)) end
    if seconds >= 5400 then return string.format("%d hours", zo_round(seconds / 3600)) end
    return string.format("%d min", math.max(math.floor(seconds / 60), 1))
end

-- A price each: decimals only where they matter.
function Widgets.FormatUnitPrice(price)
    if price < 100 and price ~= math.floor(price) then return Widgets.NumberText(price) end
    return AT.FormatGold(price)
end

function Widgets.FormatDeal(item)
    if not item.margin then return "", COLORS.dim end
    local color = AT.GetDealColor(item.deal)
    local text
    if AT.sv.showProfit then
        text = (item.profit > 0 and "+" or "") .. ZO_CommaDelimitNumber(zo_round(item.profit))
    else
        text = zo_round(item.margin) .. "%"
    end
    return text, color and { color:UnpackRGBA() } or COLORS.text
end
