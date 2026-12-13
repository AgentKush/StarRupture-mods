--[[
Aura Farming's settings panel: tabs of UMG checkboxes and sliders, dressed in the game's own UI assets, built from Lua.

UE4SS Lua can't bind widget events (OnCheckStateChanged, OnValueChanged), so the panel
doesn't call back: main.lua reads the widgets' state (Panel.read) on every aura pass while
the panel is open. The mouse works on the widgets directly; the arrow keys move a highlight bar
and change the marked row, in case the game's UI layer keeps the cursor hidden.

The widget is created once and then only shown and hidden (never removed from the viewport):
a widget out of the viewport has nothing holding it and the garbage collector would free it.
]]

local Panel = {}

local VISIBLE, COLLAPSED, HIT_TEST_INVISIBLE = 0, 1, 3

local widget, tree        -- our UserWidget and its WidgetTree
local isOpen = false

local valid
local function umg(name) return StaticFindObject("/Script/UMG." .. name) end

function valid(o)
    local ok, r = pcall(function() return o ~= nil and o:IsValid() end)
    return ok and r
end

local function new(className)
    return StaticConstructObject(umg(className), tree)
end

-- The game's own look -----------------------------------------------------------
-- The panel borrows the build menu's window (background + frame textures, with the bulge on
-- the left where its tab icons sit; the map's filter panel if those can't load), the game's text
-- styles (Nippo font, its colours) and a teal accent. Each piece falls back to plain UMG if
-- the asset can't be found or loaded, so a game update can only make the panel plainer.

local UI = "/Game/Chimera/UI/CommonAssets/"
local BM = "/Game/Chimera/UI/BuildingMenu/Textures/"
local ASSETS = {
    background = BM .. "T_SR_buildingTool_mainWindow8Tabs_bkgd.T_SR_buildingTool_mainWindow8Tabs_bkgd",
    frame = BM .. "T_SR_buildingTool_mainWindow8Tabs_frame.T_SR_buildingTool_mainWindow8Tabs_frame",
    backgroundPlain = UI .. "Textures/Backgrounds/SR_mapFiltersPanel_bkgd.SR_mapFiltersPanel_bkgd",
    framePlain = UI .. "Textures/Backgrounds/SR_mapFiltersPanel_frame.SR_mapFiltersPanel_frame",
    fontRegular = UI .. "Foundation/Text/Font/Nippo_Complete/Nippo_Complete/Fonts/OTF/Nippo-Regular_Font.Nippo-Regular_Font",
    fontMedium = UI .. "Foundation/Text/Font/Nippo_Complete/Nippo_Complete/Fonts/OTF/Nippo-Medium_Font.Nippo-Medium_Font",
}
local STYLES = {
    title = UI .. "Styles/BP_TextStyleRegular23.BP_TextStyleRegular23_C",
    row = UI .. "Foundation/Text/BP_TextStyle-RegularSettings.BP_TextStyle-RegularSettings_C",
    small = UI .. "Styles/BP_TextStyleRegular14_Grey.BP_TextStyleRegular14_Grey_C",
}
local ACCENT = { R = 0.10, G = 0.78, B = 0.82, A = 1 }
local TEXT_COLOUR = { R = 0.86, G = 0.9, B = 0.92, A = 1 }
local HINT_COLOUR = { R = 0.55, G = 0.6, B = 0.63, A = 1 }

Panel.lookReport = {} -- what loaded, for the log

local function asset(path)
    local o = StaticFindObject(path)
    if valid(o) then return o end
    if LoadAsset then
        pcall(LoadAsset, path)
        o = StaticFindObject(path)
        if valid(o) then return o end
    end
    return nil
end

local function note(what, ok) Panel.lookReport[#Panel.lookReport + 1] = what .. (ok and " ok" or " missing") end

-- A text in the game's style: CommonTextBlock + the game's text style class; failing that a
-- plain TextBlock in the game's Nippo font.
local function text(str, size, styleKey, medium, colour)
    local styleClass = STYLES[styleKey] and asset(STYLES[styleKey])
    local commonClass = StaticFindObject("/Script/CommonUI.CommonTextBlock")
    local block
    if valid(styleClass) and valid(commonClass) then
        local ok = pcall(function()
            block = StaticConstructObject(commonClass, tree)
            block:SetStyle(styleClass)
        end)
        if not ok then block = nil end
    end
    if not block then
        block = new("TextBlock")
        pcall(function()
            local font = block.Font
            font.Size = size
            local face = asset(medium and ASSETS.fontMedium or ASSETS.fontRegular)
            if face then font.FontObject = face end
            block:SetFont(font)
        end)
        pcall(function() block:SetColorAndOpacity({ SpecifiedColor = colour or TEXT_COLOUR, ColorUseRule = 0 }) end)
    end
    block:SetText(FText(str))
    return block
end

local function pad(l, t, r, b) return { Left = l, Top = t, Right = r, Bottom = b } end

-- Tabs and pages ----------------------------------------------------------------
-- The panel has a strip of tab icons on its left edge and one page per tab (a WidgetSwitcher). Each page
-- lists its controls: checkboxes ({ key, label }) and sliders ({ key, label, slider = {...} }),
-- with `header` items labelling groups and `column` starting a page's second column.
-- Tabs are small checkboxes too (UE4SS can't bind click events, so they are polled on read).

local pages = {}        -- { name, tabCheck, tabIcon, tabBg, controls = { ... } }
local current = 1       -- the page shown
local selected = 1      -- keyboard marker on the current page
local switcher, tabTitle
local buildMenuArt, iconSlot, windowBox, iconsPlaced = false, nil, nil, false

-- The keyboard selection is a highlight bar behind the row, as in the game's own menus.
local SELECTED_BAR = { R = ACCENT.R, G = ACCENT.G, B = ACCENT.B, A = 0.16 }
local ACTIVE_TAB = { R = ACCENT.R, G = ACCENT.G, B = ACCENT.B, A = 0.28 }
local NO_BAR = { R = 0, G = 0, B = 0, A = 0 }
local SHOWN_TAB = { R = 1, G = 1, B = 1, A = 0 } -- the game marks the shown tab by its white icon alone

local function sliderLabel(c)
    local s = c.item.slider
    return string.format("%s: %s%s", c.item.label, tostring(c.value), s.unit and (" " .. s.unit) or "")
end

-- On the build menu's art the icons sit in the window's left bulge, one per slot between the
-- divider lines drawn into the art (8 slots, for the build menu's 8 tabs). The art stretches
-- with the window, so the icons are placed by its proportions once the window has been drawn
-- and has a size. Measured on the art as drawn here: the bulge is the first 4.1% of the width;
-- the first slot starts 13.3% of the way down; each slot is 8.9% of the height.
local ART = { bulgeW = 0.041, top = 0.133, slotH = 0.089 }
local function placeIcons()
    if iconsPlaced or not buildMenuArt or not iconSlot or not windowBox then return end
    local ok, w, h = pcall(function()
        local lib = StaticFindObject("/Script/UMG.Default__SlateBlueprintLibrary")
        local size = lib:GetLocalSize(windowBox:GetCachedGeometry())
        return size.X, size.Y
    end)
    if not (ok and type(w) == "number" and w > 100 and h > 100) then return end
    iconsPlaced = true
    local cellW, cellH = math.floor(w * ART.bulgeW), math.floor(h * ART.slotH)
    local icon = math.floor(math.min(cellW * 0.72, cellH * 0.6))
    pcall(function() iconSlot:SetPadding(pad(0, math.floor(h * ART.top), 0, 0)) end)
    for _, page in ipairs(pages) do
        pcall(function()
            page.tabSize:SetWidthOverride(cellW)
            page.tabSize:SetHeightOverride(cellH)
        end)
        pcall(function() page.tabIcon:SetDesiredSizeOverride({ X = icon, Y = icon }) end)
    end
end
local function refreshLabels()
    placeIcons()
    for p, page in ipairs(pages) do
        local tint = p == current and { R = 1, G = 1, B = 1, A = 1 } or { R = 0.42, G = 0.45, B = 0.47, A = 1 }
        pcall(function() page.tabIcon:SetColorAndOpacity(tint) end)
        pcall(function() page.tabBg:SetBrushColor(p == current and SHOWN_TAB or NO_BAR) end)
        if p == current then pcall(function() tabTitle:SetText(FText(page.name)) end) end
        for i, c in ipairs(page.controls) do
            if c.item.slider then pcall(function() c.text:SetText(FText(sliderLabel(c))) end) end
            local on = p == current and i == selected
            pcall(function() c.bar:SetBrushColor(on and SELECTED_BAR or NO_BAR) end)
        end
    end
end

-- Checkbox in the panel's colours: the engine's box and tick, tinted (teal when on, grey
-- when off). The style is written before the widget is first shown, when Slate copies it.
local function tintCheckBox(check)
    local function tint(brushName, colour)
        pcall(function()
            check.WidgetStyle[brushName].TintColor = { SpecifiedColor = colour, ColorUseRule = 0 }
        end)
    end
    local on = ACCENT
    local onHover = { R = 0.35, G = 0.95, B = 0.98, A = 1 }
    local off = { R = 0.45, G = 0.5, B = 0.53, A = 1 }
    local offHover = TEXT_COLOUR
    tint("CheckedImage", on)
    tint("CheckedHoveredImage", onHover)
    tint("CheckedPressedImage", onHover)
    tint("UncheckedImage", off)
    tint("UncheckedHoveredImage", offHover)
    tint("UncheckedPressedImage", offHover)
end


local function blueprintLib() return StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") end

local function showPage(p)
    if p < 1 or p > #pages then return end
    current = p
    selected = 1
    pcall(function() switcher:SetActiveWidgetIndex(p - 1) end)
    for q, page in ipairs(pages) do
        pcall(function() page.tabCheck:SetIsChecked(q == p) end)

    end
    refreshLabels()
end

-- A checkbox row: box, label, highlight bar.
local function checkRow(column, item, state)
    local row = new("HorizontalBox")
    local check = new("CheckBox")
    tintCheckBox(check)
    check:SetIsChecked(state[item.key] and true or false)
    local checkSlot = row:AddChildToHorizontalBox(check)
    checkSlot:SetVerticalAlignment(2) -- centre
    checkSlot:SetPadding(pad(0, 0, 10, 0))
    local label = text(item.label, 16, "row")
    row:AddChildToHorizontalBox(label):SetVerticalAlignment(2)
    local bar = new("Border")
    bar:SetBrushColor(NO_BAR)
    bar:SetPadding(pad(8, 3, 8, 3))
    bar:SetContent(row)
    column:AddChildToVerticalBox(bar):SetPadding(pad(0, 1, 0, 1))
    return { item = item, check = check, text = label, bar = bar }
end

-- A slider row: "Label: value unit", the slider, and an optional hint line under it.
local function sliderRow(column, item, state)
    local s = item.slider
    local bar = new("Border")
    bar:SetBrushColor(NO_BAR)
    bar:SetPadding(pad(8, 4, 8, 4))
    local box = new("VerticalBox")
    bar:SetContent(box)
    column:AddChildToVerticalBox(bar):SetPadding(pad(0, 4, 0, 0))
    local label = text("", 16, "row")
    box:AddChildToVerticalBox(label):SetPadding(pad(0, 0, 0, 2))
    local slider = new("Slider")
    pcall(function() slider:SetMinValue(s.min) end)
    pcall(function() slider:SetMaxValue(s.max) end)
    pcall(function() slider:SetStepSize(s.step or 1) end)
    local value = state[item.key] or s.min
    slider:SetValue(value)
    pcall(function() slider:SetSliderBarColor(HINT_COLOUR) end)
    pcall(function() slider:SetSliderHandleColor(ACCENT) end)
    local size = new("SizeBox")
    size:SetWidthOverride(340)
    size:SetHeightOverride(28)
    size:SetContent(slider)
    box:AddChildToVerticalBox(size)
    if s.hint then box:AddChildToVerticalBox(text(s.hint, 12, "small", false, HINT_COLOUR)) end
    return { item = item, slider = slider, text = label, bar = bar, value = value }
end

-- One page: its items in one or two columns.
local function buildPage(page, state)
    local content = new("VerticalBox")
    local cols = new("HorizontalBox")
    content:AddChildToVerticalBox(cols)
    local colA, colB = new("VerticalBox"), new("VerticalBox")
    cols:AddChildToHorizontalBox(colA)
    cols:AddChildToHorizontalBox(colB):SetPadding(pad(28, 0, 0, 0))
    local column, fresh = colA, true
    page.controls = {}
    for _, item in ipairs(page.items) do
        if item.column then
            column, fresh = colB, true
        elseif item.header then
            local h = column:AddChildToVerticalBox(text(item.header, 13, "small", true, ACCENT))
            h:SetPadding(pad(8, fresh and 0 or 10, 0, 2))
            fresh = false
        elseif item.note then
            local n = column:AddChildToVerticalBox(text(item.note, 12, "small", false, HINT_COLOUR))
            n:SetPadding(pad(8, 2, 0, 4))
            fresh = false
        else
            fresh = false
            local c = item.slider and sliderRow(column, item, state) or checkRow(column, item, state)
            page.controls[#page.controls + 1] = c
        end
    end
    return content
end

-- A checkbox that draws nothing (every brush fully transparent) but still takes clicks.
local function hideCheckBox(check)
    local clear = { SpecifiedColor = { R = 0, G = 0, B = 0, A = 0 }, ColorUseRule = 0 }
    for _, name in ipairs({ "CheckedImage", "CheckedHoveredImage", "CheckedPressedImage", "UncheckedImage",
        "UncheckedHoveredImage", "UncheckedPressedImage", "UndeterminedImage", "UndeterminedHoveredImage",
        "UndeterminedPressedImage", "BackgroundImage", "BackgroundHoveredImage", "BackgroundPressedImage" }) do
        pcall(function() check.WidgetStyle[name].TintColor = clear end)
    end
end
--- Build the panel (once). `title` heads it; `tabs` is a list of { name, items } (see above);
--- `state` maps each item's key to its value; `pc` owns the game's tab buttons.
--- Returns true when the panel exists.
function Panel.build(title, tabs, state, pc)
    if valid(widget) then return true end
    pages, current, selected = {}, 1, 1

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

    Panel.lookReport = {}
    -- Overlay: the game's panel background, its frame, then the content on top.
    local border = new("Overlay")
    local function layer(w, padding)
        local s = border:AddChildToOverlay(w)
        s:SetHorizontalAlignment(0) -- fill
        s:SetVerticalAlignment(0)
        if padding then s:SetPadding(padding) end
        return s
    end
    local bgTex, frameTex = asset(ASSETS.background), asset(ASSETS.frame)
    buildMenuArt = bgTex ~= nil and frameTex ~= nil
    if not buildMenuArt then
        bgTex, frameTex = asset(ASSETS.backgroundPlain), asset(ASSETS.framePlain)
    end
    note(buildMenuArt and "build menu window" or "plain window", bgTex ~= nil and frameTex ~= nil)
    pcall(function()
        note(string.format("art %dx%d", frameTex:Blueprint_GetSizeX(), frameTex:Blueprint_GetSizeY()), true)
    end)
    if bgTex then
        local bg = new("Image")
        bg:SetBrushFromTexture(bgTex, false)
        layer(bg)
    else
        local bg = new("Border")
        bg:SetBrushColor({ R = 0.02, G = 0.03, B = 0.05, A = 0.9 })
        layer(bg)
    end
    if frameTex then
        local fr = new("Image")
        fr:SetBrushFromTexture(frameTex, false)
        layer(fr)
    end

    -- Inside the window: the tab icons down its left edge (as on the build menu, where the icons
    -- sit in the window itself, not a box of their own), then the page.
    -- Generous margins: the background and frame art stretch with the window, so on a tall page
    -- their corner details grow and tight padding looks cramped.
    local inner = new("HorizontalBox")
    local icons = new("VerticalBox")
    if buildMenuArt then
        -- The icons go in the art's bulge (placed by placeIcons once drawn); the page starts
        -- clear of it.
        layer(inner, pad(76, 36, 40, 36))
        iconSlot = border:AddChildToOverlay(icons)
        iconSlot:SetHorizontalAlignment(1) -- left
        iconSlot:SetVerticalAlignment(1) -- top
        iconSlot:SetPadding(pad(0, 140, 0, 0))
    else
        layer(inner, pad(16, 36, 40, 36))
        iconSlot = inner:AddChildToHorizontalBox(icons)
        iconSlot:SetVerticalAlignment(1) -- top (0 would stretch it)
        iconSlot:SetPadding(pad(0, 66, 22, 0))
    end
    windowBox, iconsPlaced = border, false
    local list = new("VerticalBox")
    inner:AddChildToHorizontalBox(list)
    list:AddChildToVerticalBox(text(title, 22, "title", true, ACCENT)):SetPadding(pad(8, 0, 0, 8))

    -- The shown tab's name, under the title (the tabs themselves are icons).
    tabTitle = text("", 13, "small", true, ACCENT)
    list:AddChildToVerticalBox(tabTitle):SetPadding(pad(8, 0, 0, 10))

    -- Tab icons as on the build menu: the game's icons stacked down the window's left edge with\n    -- short divider lines, the shown tab's icon white and the others grey. An invisible checkbox over each icon takes the click (polled in Panel.read).
    -- (The game's own strip, WBP_ButtonsTab, takes its looks from per-tab button styles set up
    -- by the window that owns it; on its own it draws nothing.)
    -- UMG alignment values: horizontal 0 fill, 1 left, 2 centre, 3 right; vertical 0 fill,
    -- 1 top, 2 centre, 3 bottom.

    for p, tab in ipairs(tabs) do
        local page = { name = tab.name, items = tab.items }
        if p > 1 and not buildMenuArt then -- the build menu art draws its own divider lines
            local line = new("Border")
            line:SetBrushColor({ R = 0.85, G = 0.88, B = 0.9, A = 0.55 })
            local lineBox = new("SizeBox")
            lineBox:SetWidthOverride(30)
            lineBox:SetHeightOverride(2)
            lineBox:SetContent(line)
            local ls = icons:AddChildToVerticalBox(lineBox)
            ls:SetHorizontalAlignment(2)
            ls:SetPadding(pad(0, 8, 0, 8))
        end
        local cell = new("Overlay")
        local bg = new("Border") -- the shown tab's faint highlight
        bg:SetBrushColor(p == 1 and SHOWN_TAB or NO_BAR)
        local bs = cell:AddChildToOverlay(bg)
        bs:SetHorizontalAlignment(0)
        bs:SetVerticalAlignment(0)
        local tex = tab.icon and asset(tab.icon)
        local face
        if tex then
            face = new("Image")
            face:SetBrushFromTexture(tex, false)
            pcall(function() face:SetDesiredSizeOverride({ X = 36, Y = 36 }) end)
        else
            face = text(tab.name:sub(1, 1), 24, "title", true)
        end
        note(tab.name .. " icon", tex ~= nil)
        local fs = cell:AddChildToOverlay(face)
        fs:SetHorizontalAlignment(2)
        fs:SetVerticalAlignment(2)
        local check = new("CheckBox")
        hideCheckBox(check)
        check:SetIsChecked(p == 1)
        local cs = cell:AddChildToOverlay(check)
        cs:SetHorizontalAlignment(0)
        cs:SetVerticalAlignment(0)
        local size = new("SizeBox")
        size:SetWidthOverride(44)
        size:SetHeightOverride(44)
        size:SetContent(cell)
        icons:AddChildToVerticalBox(size):SetHorizontalAlignment(2)
        page.tabCheck, page.tabIcon, page.tabBg, page.tabSize = check, face, bg, size
        pages[p] = page
    end    switcher = new("WidgetSwitcher")
    list:AddChildToVerticalBox(switcher)
    for _, page in ipairs(pages) do
        switcher:AddChild(buildPage(page, state))
    end
    pcall(function() switcher:SetActiveWidgetIndex(0) end)

    local hint = list:AddChildToVerticalBox(text(
        (#tabs > 1 and "F7 closes.  PgUp/PgDn: tabs.  " or "F7 closes.  ") .. "Arrow keys: up/down pick, left/right change.",
        12, "small", false, HINT_COLOUR))
    hint:SetPadding(pad(8, 10, 0, 0))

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

--- What the widgets say now: { key -> bool or number }. Also follows a clicked tab.
function Panel.read()
    placeIcons() -- once the window has been drawn (it has no size before)
    for p, page in ipairs(pages) do
        if p ~= current and page.tabCheck then
            local ok, on = pcall(function() return page.tabCheck:IsChecked() end)
            if ok and on then showPage(p) break end
        end
    end
    -- The shown tab stays selected even if clicked again (or the game's button unselects it).
    local shown = pages[current]
    if shown and shown.tabCheck then pcall(function() shown.tabCheck:SetIsChecked(true) end) end

    local state, relabel = {}, false
    for _, page in ipairs(pages) do
        for _, c in ipairs(page.controls) do
            if c.slider then
                local ok, v = pcall(function() return c.slider:GetValue() end)
                if ok then
                    local step = c.item.slider.step or 1
                    v = math.floor(v / step + 0.5) * step
                    if v ~= c.value then c.value, relabel = v, true end
                end
                state[c.item.key] = c.value
            else
                local ok, v = pcall(function() return c.check:IsChecked() end)
                if ok then state[c.item.key] = v end
            end
        end
    end
    if relabel then refreshLabels() end
    return state
end

--- Set one checkbox from outside (Ctrl+F7 turning the aura on or off).
function Panel.setChecked(key, value)
    for _, page in ipairs(pages) do
        for _, c in ipairs(page.controls) do
            if c.check and c.item.key == key then
                pcall(function() c.check:SetIsChecked(value and true or false) end)
            end
        end
    end
end

-- Keyboard ---------------------------------------------------------------------

function Panel.nextTab(step)
    if not Panel.isOpen() or #pages == 0 then return end
    showPage((current - 1 + step) % #pages + 1)
end

function Panel.move(step)
    if not Panel.isOpen() then return end
    local n = #pages[current].controls
    if n == 0 then return end
    selected = (selected - 1 + step) % n + 1
    refreshLabels()
end

--- Left/right on the marked row: flip a checkbox, or move a slider by its keyStep.
function Panel.change(dir)
    if not Panel.isOpen() then return end
    local c = pages[current].controls[selected]
    if not c then return end
    if c.check then
        pcall(function() c.check:SetIsChecked(not c.check:IsChecked()) end)
    else
        local s = c.item.slider
        local v = math.max(s.min, math.min(s.max, c.value + dir * (s.keyStep or s.step or 1)))
        pcall(function() c.slider:SetValue(v) end)
    end
end

return Panel
