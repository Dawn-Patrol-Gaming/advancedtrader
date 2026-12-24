-- Makes the parts of the store window work: buttons, fields, dropdowns and lists. What they look like and where
-- they are is in the XML files; the functions here take a control made from one of those templates.
--
-- Colors are { r, g, b, a }.

local AT = AdvancedTrader
local Store = AT.Store

local Widgets = {}
Store.Widgets = Widgets

-- As in the XML files: RRGGBB, or AARRGGBB when it's see-through.
Widgets.HEX_COLORS = {
    window = "F70B0D0F",
    panel = "F216171B",
    field = "050506",
    line = "3D424D",
    text = "E0DED1",
    dim = "949694",
    accent = "6EB5FF",
    gold = "EDC959",
    warning = "F58C40",
    button = "21252B",
    buttonOver = "303845",
    buttonOn = "1F456B",
    row = "06FFFFFF",
    rowOver = "296EB5FF",
    rowOn = "3D6EB5FF",
}

Widgets.COLORS = {}
for name, hex in pairs(Widgets.HEX_COLORS) do
    local a, r, g, b = hex:match("^(%x?%x?)(%x%x)(%x%x)(%x%x)$")
    Widgets.COLORS[name] = { tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255,
        a ~= "" and tonumber(a, 16) / 255 or 1 }
end
local COLORS = Widgets.COLORS

local ARROW_UP = "EsoUI/Art/Miscellaneous/list_sortHeader_icon_sortUp.dds"
local ARROW_DOWN = "EsoUI/Art/Miscellaneous/list_sortHeader_icon_sortDown.dds"

-- Finds a control's parts by their names in the XML, and keeps them in it: "UnitPrice" as control.unitPrice.
function Widgets.FindParts(control, ...)
    for _, name in ipairs({ ... }) do
        control[name:sub(1, 1):lower() .. name:sub(2)] = control:GetNamedChild(name)
    end
end

-- text: a string, or a function returning one or nil.
function Widgets.AddTooltip(control, text, side)
    ZO_PostHookHandler(control, "OnMouseEnter", function()
        local shown = type(text) == "function" and text() or type(text) == "string" and text
        if not shown or shown == "" then return end
        InitializeTooltip(InformationTooltip, control, side or BOTTOM, 0, side and 0 or -6)
        SetTooltipText(InformationTooltip, shown)
    end)
    ZO_PostHookHandler(control, "OnMouseExit", function() ClearTooltip(InformationTooltip) end)
end

-- button.label and button.icon are its text and picture, if it has them. button.SetOn(on) keeps it highlighted.
function Widgets.SetUpButton(button, OnClick)
    Widgets.FindParts(button, "Background", "Label", "Icon")
    local isOn, isEnabled, isOver = false, true, false
    local function Update()
        local color = isOn and COLORS.buttonOn or isOver and isEnabled and COLORS.buttonOver or COLORS.button
        button.background:SetCenterColor(unpack(color))
        button.background:SetEdgeColor(unpack(isOn and COLORS.accent or COLORS.line))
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

-- OnChange(text) runs while typing and OnEnter() for the Enter key; neither for SetValue. field.OnLeave() can
-- be set, for when typing is over.
function Widgets.SetUpField(field, OnChange, OnEnter)
    Widgets.FindParts(field, "Background", "Edit")
    local edit, isSetting = field.edit, false
    edit:SetHandler("OnTextChanged", function()
        if not isSetting then OnChange(edit:GetText()) end
    end)
    ZO_PostHookHandler(edit, "OnEnter", function()
        if OnEnter then OnEnter() end
    end)
    ZO_PostHookHandler(edit, "OnFocusGained", function() field.background:SetEdgeColor(unpack(COLORS.accent)) end)
    ZO_PostHookHandler(edit, "OnFocusLost", function()
        field.background:SetEdgeColor(unpack(COLORS.line))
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
end

-- Choices as { { name, value }, ... }; values can be nil. dropdown.SetChoices and dropdown.SetValue don't
-- call OnSelect.
function Widgets.SetUpDropdown(dropdown, OnSelect)
    local comboBox = ZO_ComboBox_ObjectFromContainer(dropdown)
    comboBox:SetSortsItems(false)
    comboBox:SetFont("AdvancedTraderFont")
    local choices = {}
    function dropdown.SetChoices(newChoices)
        choices = newChoices
        comboBox:ClearItems()
        for _, choice in ipairs(choices) do
            comboBox:AddItem(comboBox:CreateItemEntry(choice.name, function() OnSelect(choice.value, choice) end),
                ZO_COMBOBOX_SUPPRESS_UPDATE)
        end
    end
    function dropdown.SetValue(value)
        for i, choice in ipairs(choices) do
            if choice.value == value then
                comboBox:SelectItemByIndex(i, true)
                return
            end
        end
        comboBox:SetSelectedItemText("")
    end
end

-- A row of small buttons ("$(parent)1" and so on, one per level) for a range of levels, like quality. Click one
-- for just that one, another one to have everything up to it too, and a chosen one again to clear it.
-- levels: { { value, name, color or icon }, ... }. OnChange(min, max), nil for none.
function Widgets.SetUpLevelButtons(holder, levels, OnChange)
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
        local button = holder:GetNamedChild(tostring(i))
        Widgets.SetUpButton(button, function() Click(i) end)
        if level.color then button:GetNamedChild("Mark"):SetCenterColor(unpack(level.color)) end
        if level.icon then button.icon:SetTexture(level.icon) end
        Widgets.AddTooltip(button, level.name .. "\nClick another one as well for a range.")
        buttons[i] = button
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
end

-- A row of icons to choose one of. row.SetChoices({ { value, name, icons }, ... }, value, title) shows them, which
-- doesn't call OnSelect(value, name). The first choice is the one for everything; when it's the only one, there's
-- nothing to choose. title: what the choices are part of, for the label if the row has one.
Widgets.ICON_STEP = 34

function Widgets.SetUpIconRow(row, OnSelect)
    Widgets.FindParts(row, "Label")
    local buttons, choices, chosen, title = {}, {}, 1, ""

    local function Update()
        for i, choice in ipairs(choices) do
            buttons[i].SetOn(i == chosen)
            buttons[i].icon:SetTexture(i == chosen and choice.icons.down or choice.icons.up)
        end
        if row.label then
            row.label:SetText(chosen > 1 and string.format("%s: %s", title, choices[chosen].name) or title)
        end
    end
    local function MakeButton(i)
        local button = CreateControlFromVirtual("$(parent)Choice", row, "AdvancedTrader_IconButton", i)
        Widgets.SetUpButton(button, function()
            if i == chosen then return end
            chosen = i
            Update()
            OnSelect(choices[i].value, choices[i].name)
        end)
        Widgets.AddTooltip(button, function() return choices[i].name end)
        return button
    end
    -- Closer together when there are too many for the row.
    local function Layout()
        local width = row:GetWidth()
        local step = math.min(Widgets.ICON_STEP, width / math.max(#choices, 1))
        for i = 1, #choices do
            buttons[i]:SetWidth(math.max(step - 2, 0))
            buttons[i]:ClearAnchors()
            buttons[i]:SetAnchor(RIGHT, row, RIGHT, (i - #choices) * step, 0)
        end
        if row.label then row.label:SetWidth(math.max(width - #choices * step - 12, 0)) end
    end
    row:SetHandler("OnRectWidthChanged", Layout)

    function row.SetChoices(newChoices, value, newTitle)
        choices, title, chosen = #newChoices > 1 and newChoices or {}, newTitle or "", 1
        for i, choice in ipairs(choices) do
            buttons[i] = buttons[i] or MakeButton(i)
            if choice.value == value then chosen = i end
        end
        for i, button in ipairs(buttons) do button:SetHidden(i > #choices) end
        Layout()
        Update()
    end
end

function Widgets.SetUpSlider(slider, OnChange)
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
end

-- Lists --------------------------------------------------------------------------------------------

local ROW_TYPE, HEADING_TYPE = 1, 2

-- options, about the rows with items:
--   template, rowHeight     the row's XML template, which has a "$(parent)Background"
--   parts                   names of what's in a row, found as with FindParts
--   SetUp(row)              optional, once per row control
--   Fill(row, item)         shows an item in it
--   OnEnter(row, item), OnExit(row, item), OnClick(item, mouseButton, row), OnDoubleClick(item)
--   IsChosen(item)          optional: highlighted
--   heading                 optional: the same options for the rows whose item has isHeading
-- list.Show(items, stayThere) shows them; without stayThere the list starts at the top.
function Widgets.SetUpList(list, listOptions)
    local hovered = nil

    local function UpdateBackground(row)
        local options = row.options
        local chosen = options.IsChosen and row.item and options.IsChosen(row.item)
        local color = chosen and COLORS.rowOn or row == hovered and COLORS.rowOver or COLORS.row
        row.background:SetCenterColor(unpack(color))
    end

    local function Leave(row)
        if hovered ~= row then return end
        hovered = nil
        if row.options.OnExit then row.options.OnExit(row, row.item) end
    end

    local function SetUpRow(row, options)
        row.options = options
        Widgets.FindParts(row, "Background", unpack(options.parts))
        if options.SetUp then options.SetUp(row) end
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
    end

    local function AddRowType(rowType, options)
        ZO_ScrollList_AddDataType(list, rowType, options.template, options.rowHeight, function(row, data)
            if not row.background then SetUpRow(row, options) end
            row.item = data.item
            row:SetHeight(options.rowHeight)
            options.Fill(row, row.item)
            UpdateBackground(row)
        end, function(row)
            Leave(row) -- scrolled away under the mouse
        end)
    end
    AddRowType(ROW_TYPE, listOptions)
    if listOptions.heading then AddRowType(HEADING_TYPE, listOptions.heading) end

    -- The game writes into what it's given to show, so it gets a wrapping: saved searches must stay clean.
    function list.Show(items, stayThere)
        ZO_ScrollList_Clear(list)
        local dataList = ZO_ScrollList_GetDataList(list)
        for i, item in ipairs(items) do
            dataList[i] = ZO_ScrollList_CreateDataEntry(item.isHeading and HEADING_TYPE or ROW_TYPE, { item = item })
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
end

-- Column headings that sort a list when they're clicked. columns: { [name of the label] = key, ... }.
-- OnSort(key) is called on a click. header.SetSort(key, descending) shows the arrow.
function Widgets.SetUpHeader(header, columns, OnSort)
    local labels, sortKey, isDescending = {}, nil, nil
    local function Update()
        for key, label in pairs(labels) do
            local isSort = key == sortKey
            label:SetColor(unpack(isSort and COLORS.accent or COLORS.dim))
            label.arrow:SetHidden(not isSort)
            if isSort then label.arrow:SetTexture(isDescending and ARROW_DOWN or ARROW_UP) end
        end
    end
    for name, key in pairs(columns) do
        local label = header:GetNamedChild(name)
        Widgets.FindParts(label, "Arrow")
        label:SetHandler("OnMouseEnter", function() label:SetColor(unpack(COLORS.text)) end)
        label:SetHandler("OnMouseExit", Update)
        label:SetHandler("OnMouseUp", function(_, _, upInside)
            if not upInside then return end
            PlaySound(SOUNDS.DEFAULT_CLICK)
            OnSort(key)
        end)
        labels[key] = label
    end
    function header.SetSort(key, descending)
        sortKey, isDescending = key, descending
        Update()
    end
end

-- Shows an item in a control with an Icon, Stack, Name and Note.
function Widgets.FillItemCell(row, item, note)
    row.icon:SetTexture(item.icon)
    row.stack:SetText(item.stackCount > 1 and tostring(item.stackCount) or "")
    row.name:SetText(item.name)
    row.name:SetColor(GetInterfaceColor(INTERFACE_COLOR_TYPE_ITEM_QUALITY_COLORS, item.quality))
    row.note:SetText(note or "")
    row.name:SetHeight((not note or note == "") and 40 or 20) -- in the middle when there's nothing below it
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
