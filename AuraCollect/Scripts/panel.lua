--[[
Aura Collect's settings panel: a box of UMG checkboxes and a range slider, built from Lua.

UE4SS Lua can't bind widget events (OnCheckStateChanged, OnValueChanged), so the panel
doesn't call back: main.lua reads the widgets' state (Panel.read) on every aura pass while
the panel is open. The mouse works on the widgets directly; the arrow keys move a ">" marker
and change the marked row, in case the game's UI layer keeps the cursor hidden.

The widget is created once and then only shown and hidden (never removed from the viewport):
a widget out of the viewport has nothing holding it and the garbage collector would free it.
]]

local Panel = {}

local VISIBLE, COLLAPSED, HIT_TEST_INVISIBLE = 0, 1, 3

local widget, tree        -- our UserWidget and its WidgetTree
local rows = {}           -- { key, label, check = CheckBox, text = TextBlock }
local slider, rangeText, sliderText
local selected = 1        -- keyboard marker: 1..#rows, #rows + 1 = the slider
local isOpen = false
local limits = { min = 2, max = 150 }

local function umg(name) return StaticFindObject("/Script/UMG." .. name) end

local function valid(o)
    local ok, r = pcall(function() return o ~= nil and o:IsValid() end)
    return ok and r
end

local function new(className)
    return StaticConstructObject(umg(className), tree)
end

local function text(str, size)
    local block = new("TextBlock")
    block:SetText(FText(str))
    pcall(function()
        local font = block.Font
        font.Size = size
        block:SetFont(font)
    end)
    return block
end

local function pad(l, t, r, b) return { Left = l, Top = t, Right = r, Bottom = b } end

-- The label of row i, with the keyboard marker when it is selected.
local function label(i)
    local mark = (i == selected) and "> " or "   "
    if i <= #rows then return mark .. rows[i].label end
    return string.format("%sRange: %d m", mark, Panel.meters or 0)
end

local function refreshLabels()
    for i, r in ipairs(rows) do pcall(function() r.text:SetText(FText(label(i))) end) end
    pcall(function() rangeText:SetText(FText(label(#rows + 1))) end)
end

--- Build the panel (once). `items` is a list of { key, label }; `state` maps key -> bool and
--- `meters` is the range. Returns true when the panel exists.
function Panel.build(items, state, meters, minMeters, maxMeters)
    if valid(widget) then return true end
    rows, selected = {}, 1
    limits.min, limits.max = minMeters, maxMeters
    Panel.meters = meters

    local outer = FindFirstOf("GameInstance")
    if not valid(outer) then return false end
    -- UMG's UserWidget is abstract (class flags 0x00a810a1; constructing it is a fatal assert).
    -- CommonUI's CommonUserWidget is the same thing without the abstract flag (0x00a810a0,
    -- read from Z_Construct_UClass_UCommonUserWidget_Statics::ClassParams in the shipped PDB).
    local widgetClass = StaticFindObject("/Script/CommonUI.CommonUserWidget")
    if not valid(widgetClass) then return false end
    widget = StaticConstructObject(widgetClass, outer)
    tree = StaticConstructObject(umg("WidgetTree"), widget)
    widget.WidgetTree = tree

    local canvas = new("CanvasPanel")
    tree.RootWidget = canvas

    local border = new("Border")
    border:SetBrushColor({ R = 0.02, G = 0.03, B = 0.05, A = 0.9 })
    border:SetPadding(pad(18, 14, 22, 16))

    local list = new("VerticalBox")
    border:SetContent(list)
    local title = list:AddChildToVerticalBox(text("Aura Collect", 20))
    title:SetPadding(pad(0, 0, 0, 8))

    for i, item in ipairs(items) do
        local row = new("HorizontalBox")
        local check = new("CheckBox")
        check:SetIsChecked(state[item.key] and true or false)
        local checkSlot = row:AddChildToHorizontalBox(check)
        checkSlot:SetVerticalAlignment(2) -- centre
        checkSlot:SetPadding(pad(0, 0, 10, 0))
        local label_ = text("", 16)
        local textSlot = row:AddChildToHorizontalBox(label_)
        textSlot:SetVerticalAlignment(2)
        local rowSlot = list:AddChildToVerticalBox(row)
        rowSlot:SetPadding(pad(0, 3, 0, 3))
        rows[i] = { key = item.key, label = item.label, check = check, text = label_ }
    end

    rangeText = text("", 16)
    local rangeSlot = list:AddChildToVerticalBox(rangeText)
    rangeSlot:SetPadding(pad(0, 12, 0, 2))

    slider = new("Slider")
    pcall(function() slider:SetMinValue(minMeters) end)
    pcall(function() slider:SetMaxValue(maxMeters) end)
    pcall(function() slider:SetStepSize(1) end)
    slider:SetValue(meters)
    local box = new("SizeBox")
    box:SetWidthOverride(340)
    box:SetHeightOverride(28)
    box:SetContent(slider)
    list:AddChildToVerticalBox(box)

    sliderText = text(string.format("%d m  near  .  .  .  far  %d m", minMeters, maxMeters), 12)
    list:AddChildToVerticalBox(sliderText)

    local hint = list:AddChildToVerticalBox(
        text("F7 closes.  Arrow keys: up/down pick, left/right change.", 12))
    hint:SetPadding(pad(0, 10, 0, 0))

    local slot = canvas:AddChildToCanvas(border)
    slot:SetPosition({ X = 48, Y = 220 })
    slot:SetAutoSize(true)

    widget:AddToViewport(60)
    widget:SetVisibility(COLLAPSED)
    refreshLabels()
    return true
end

function Panel.exists() return valid(widget) end
function Panel.isOpen() return isOpen and valid(widget) end

local function blueprintLib() return StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") end

--- Show the panel and the mouse cursor (game input keeps working).
function Panel.open(pc)
    if not valid(widget) then return false end
    widget:SetVisibility(VISIBLE)
    isOpen = true
    pcall(function() pc.bShowMouseCursor = true end)
    pcall(function() blueprintLib():SetInputMode_GameAndUIEx(pc, nil, 0, false, false) end)
    refreshLabels()
    return true
end

--- Hide the panel and give the mouse back to the game.
function Panel.close(pc)
    isOpen = false
    if valid(widget) then widget:SetVisibility(COLLAPSED) end
    pcall(function() pc.bShowMouseCursor = false end)
    pcall(function() blueprintLib():SetInputMode_GameOnly(pc, false) end)
end

--- What the widgets say now: { key -> bool }, meters.
function Panel.read()
    local state = {}
    for _, r in ipairs(rows) do
        local ok, v = pcall(function() return r.check:IsChecked() end)
        if ok then state[r.key] = v end
    end
    local ok, v = pcall(function() return slider:GetValue() end)
    local meters = ok and math.floor(v + 0.5) or Panel.meters
    if meters ~= Panel.meters then
        Panel.meters = meters
        refreshLabels()
    end
    return state, meters
end

--- Set one row's checkbox from outside (Ctrl+F7 turning the aura on or off).
function Panel.setChecked(key, value)
    for _, r in ipairs(rows) do
        if r.key == key then pcall(function() r.check:SetIsChecked(value and true or false) end) end
    end
end

-- Keyboard ---------------------------------------------------------------------

function Panel.move(step)
    if not Panel.isOpen() then return end
    selected = (selected - 1 + step) % (#rows + 1) + 1
    refreshLabels()
end

--- Left/right on the marked row: flip a checkbox, or move the slider by `step` metres.
function Panel.change(step)
    if not Panel.isOpen() then return end
    if selected <= #rows then
        local c = rows[selected].check
        pcall(function() c:SetIsChecked(not c:IsChecked()) end)
    else
        local m = math.max(limits.min, math.min(limits.max, (Panel.meters or 0) + step))
        pcall(function() slider:SetValue(m) end)
    end
end

return Panel
