--[[
RemoteFactory's panel, full screen like the build menu: the machines loaded around the drone (or you) on
the left, each with its building icon, an on/off checkbox and its recipe; the chosen machine on the
right, with every recipe it can make as a tile (locked ones dimmed, marked LOCKED, not clickable).

Built from Lua with Aura Farming's proven parts: a CommonUserWidget, the build menu's window art, the
game's text styles, and clicks read by polling checkboxes (UE4SS can't bind widget events). A click area
is an invisible checkbox laid OVER the row or tile (Aura Farming's tab icons work this way); the
power checkbox sits beside it, not under it.

The widget is created once and then shown and hidden (never removed from the viewport), so the garbage
collector can't free it.
]]

local Panel = {}

local VISIBLE, COLLAPSED, HIT_TEST_INVISIBLE = 0, 1, 3
local widget, tree, machineList, header, footer
local detailIcon, detailName, detailState, detailRecipe, detailRecipeIcon, recipeBox, recipeHeader
local isOpen = false
local rows, tiles = {}, {}
local lockTexture

local function valid(o)
    local ok, r = pcall(function() return o ~= nil and o:IsValid() end)
    return ok and r
end
-- Class and asset lookups are cached: building a tile set measured ~8 ms a tile (2026-12-17 22:40),
-- and every text widget looked up its style, font and class again.
local classCache = {}
local function umg(name)
    local c = classCache[name]
    if c and valid(c) then return c end
    c = StaticFindObject("/Script/UMG." .. name)
    classCache[name] = c
    return c
end
local function new(className) return StaticConstructObject(umg(className), tree) end
local function pad(l, t, r, b) return { Left = l, Top = t, Right = r, Bottom = b } end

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
local LOCKED_COLOUR = { R = 0.85, G = 0.45, B = 0.35, A = 1 }
local CLEAR = { R = 0, G = 0, B = 0, A = 0 }
local SELECTED_BAR = { R = ACCENT.R, G = ACCENT.G, B = ACCENT.B, A = 0.16 }
local TILE_BG = { R = 1, G = 1, B = 1, A = 0.05 }
local TILE_CURRENT = { R = ACCENT.R, G = ACCENT.G, B = ACCENT.B, A = 0.28 }

local assetCache = {}
local function asset(path)
    local o = assetCache[path]
    if o and valid(o) then return o end
    o = StaticFindObject(path)
    if valid(o) then assetCache[path] = o return o end
    if LoadAsset then
        pcall(LoadAsset, path)
        o = StaticFindObject(path)
        if valid(o) then assetCache[path] = o return o end
    end
end

local function text(str, size, styleKey, medium, colour)
    local styleClass = STYLES[styleKey] and asset(STYLES[styleKey])
    local commonClass = asset("/Script/CommonUI.CommonTextBlock")
    local block
    if valid(styleClass) and valid(commonClass) and not colour then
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

local function tintCheckBox(check)
    local function tint(brushName, colour)
        pcall(function() check.WidgetStyle[brushName].TintColor = { SpecifiedColor = colour, ColorUseRule = 0 } end)
    end
    local onHover = { R = 0.35, G = 0.95, B = 0.98, A = 1 }
    local off = { R = 0.45, G = 0.5, B = 0.53, A = 1 }
    tint("CheckedImage", ACCENT)
    tint("CheckedHoveredImage", onHover)
    tint("CheckedPressedImage", onHover)
    tint("UncheckedImage", off)
    tint("UncheckedHoveredImage", TEXT_COLOUR)
    tint("UncheckedPressedImage", TEXT_COLOUR)
end

-- A checkbox that draws nothing but still takes clicks (Aura Farming's tab icons).
local function clickArea()
    local check = new("CheckBox")
    local clear = { SpecifiedColor = CLEAR, ColorUseRule = 0 }
    for _, name in ipairs({ "CheckedImage", "CheckedHoveredImage", "CheckedPressedImage", "UncheckedImage",
        "UncheckedHoveredImage", "UncheckedPressedImage", "UndeterminedImage", "UndeterminedHoveredImage",
        "UndeterminedPressedImage", "BackgroundImage", "BackgroundHoveredImage", "BackgroundPressedImage" }) do
        pcall(function() check.WidgetStyle[name].TintColor = clear end)
    end
    check:SetIsChecked(false)
    return check
end

local function fill(slot)
    pcall(function() slot:SetHorizontalAlignment(0) end)
    pcall(function() slot:SetVerticalAlignment(0) end)
end

local function sized(w, h, content)
    local s = new("SizeBox")
    if w then s:SetWidthOverride(w) end
    if h then s:SetHeightOverride(h) end
    s:SetContent(content)
    return s
end

-- An icon: a texture or a material (a brush's resource object), or hidden when there is none.
local function setIcon(img, res, size)
    pcall(function() img:SetVisibility(COLLAPSED) end)
    if not valid(res) then return false end
    local cls = ""
    pcall(function() cls = res:GetClass():GetFName():ToString() end)
    local ok = false
    if cls:find("Texture") then
        ok = pcall(function() img:SetBrushFromTexture(res, false) end)
    elseif cls:find("Material") then
        ok = pcall(function() img:SetBrushFromMaterial(res) end)
    end
    if ok then
        pcall(function() img:SetDesiredSizeOverride({ X = size, Y = size }) end)
        pcall(function() img:SetVisibility(HIT_TEST_INVISIBLE) end)
    end
    return ok
end
Panel.setIcon = setIcon

local function blueprintLib() return StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary") end

--- Build the window (once). Returns true when it exists.
function Panel.build(title, hint)
    if valid(widget) then return true end
    local outer = FindFirstOf("GameInstance")
    local widgetClass = StaticFindObject("/Script/CommonUI.CommonUserWidget") -- UserWidget is abstract
    if not valid(outer) or not valid(widgetClass) then return false end
    widget = StaticConstructObject(widgetClass, outer)
    tree = StaticConstructObject(umg("WidgetTree"), widget)
    widget.WidgetTree = tree
    local canvas = new("CanvasPanel")
    tree.RootWidget = canvas

    local border = new("Overlay")
    local function layer(w, padding)
        local s = border:AddChildToOverlay(w)
        fill(s)
        if padding then s:SetPadding(padding) end
        return s
    end
    local bgTex, frameTex = asset(ASSETS.background), asset(ASSETS.frame)
    local art = bgTex ~= nil and frameTex ~= nil
    if not art then bgTex, frameTex = asset(ASSETS.backgroundPlain), asset(ASSETS.framePlain) end
    if bgTex then
        local bg = new("Image")
        bg:SetBrushFromTexture(bgTex, false)
        layer(bg)
    else
        local bg = new("Border")
        bg:SetBrushColor({ R = 0.02, G = 0.03, B = 0.05, A = 0.92 })
        layer(bg)
    end
    if frameTex then
        local fr = new("Image")
        fr:SetBrushFromTexture(frameTex, false)
        layer(fr)
    end

    local box = new("VerticalBox")
    -- 144/72/64/60 inside the build-menu art: confirmed by the owner's screenshot (2026-12-17 22:51). The
    -- window's cached geometry read 0 x 0 every time, so the margins are fixed, not measured.
    layer(box, art and pad(144, 72, 64, 60) or pad(40, 40, 40, 40))
    box:AddChildToVerticalBox(text(title, 22, "title", true)):SetPadding(pad(8, 0, 0, 4))
    header = text("", 13, "small", true, ACCENT)
    box:AddChildToVerticalBox(header):SetPadding(pad(8, 0, 0, 12))

    -- Two panes: machines (fixed width), the chosen machine (the rest).
    local panes = new("HorizontalBox")
    local ps = box:AddChildToVerticalBox(panes)
    pcall(function() ps:SetSize({ Value = 1, SizeRule = 1 }) end) -- fill the height

    machineList = new("ScrollBox")
    local ls = panes:AddChildToHorizontalBox(sized(640, nil, machineList))
    fill(ls)
    ls:SetPadding(pad(0, 0, 28, 0))

    local detail = new("VerticalBox")
    local ds = panes:AddChildToHorizontalBox(detail)
    fill(ds)
    pcall(function() ds:SetSize({ Value = 1, SizeRule = 1 }) end)

    local top = new("HorizontalBox")
    detail:AddChildToVerticalBox(top):SetPadding(pad(0, 0, 0, 10))
    detailIcon = new("Image")
    local dis = top:AddChildToHorizontalBox(sized(96, 96, detailIcon))
    dis:SetPadding(pad(0, 0, 16, 0))
    local topText = new("VerticalBox")
    top:AddChildToHorizontalBox(topText):SetVerticalAlignment(2)
    detailName = text("Pick a machine on the left", 20, "title", true)
    topText:AddChildToVerticalBox(detailName)
    detailState = text("", 13, "small", false, HINT_COLOUR)
    topText:AddChildToVerticalBox(detailState)
    local cur = new("HorizontalBox")
    topText:AddChildToVerticalBox(cur):SetPadding(pad(0, 6, 0, 0))
    detailRecipeIcon = new("Image")
    cur:AddChildToHorizontalBox(sized(32, 32, detailRecipeIcon)):SetPadding(pad(0, 0, 8, 0))
    detailRecipe = text("", 16, "row")
    cur:AddChildToHorizontalBox(detailRecipe):SetVerticalAlignment(2)
    pcall(function() detailIcon:SetVisibility(COLLAPSED) end)
    pcall(function() detailRecipeIcon:SetVisibility(COLLAPSED) end)

    recipeHeader = text("", 13, "small", true, ACCENT)
    detail:AddChildToVerticalBox(recipeHeader):SetPadding(pad(0, 6, 0, 6))
    local recipeScroll = new("ScrollBox")
    local rs = detail:AddChildToVerticalBox(recipeScroll)
    pcall(function() rs:SetSize({ Value = 1, SizeRule = 1 }) end)
    -- One tile set per recipe list, built once and kept in a switcher (all stay in the tree, so none
    -- is garbage-collected); switching machines shows a built set.
    recipeBox = new("WidgetSwitcher")
    recipeScroll:AddChild(recipeBox)

    footer = text(hint, 12, "small", false, HINT_COLOUR)
    box:AddChildToVerticalBox(footer):SetPadding(pad(8, 10, 0, 0))

    -- Cover the screen like the build menu: stretched to the viewport, with a margin.
    local slot = canvas:AddChildToCanvas(border)
    pcall(function() slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } }) end)
    pcall(function() slot:SetOffsets(pad(70, 60, 70, 60)) end)
    widget:AddToViewport(60)
    widget:SetVisibility(COLLAPSED)
    return true
end

function Panel.isOpen() return isOpen and valid(widget) end

function Panel.open(pc)
    if not valid(widget) then return false end
    widget:SetVisibility(VISIBLE)
    isOpen = true
    pcall(function() pc.bShowMouseCursor = true end)
    pcall(function() blueprintLib():SetInputMode_GameAndUIEx(pc, nil, 0, false, false) end)
    return true
end

function Panel.close(pc)
    isOpen = false
    if valid(widget) then widget:SetVisibility(COLLAPSED) end
    pcall(function() pc.bShowMouseCursor = false end)
    pcall(function() blueprintLib():SetInputMode_GameOnly(pc, false) end)
end

function Panel.setHeader(s) pcall(function() header:SetText(FText(s)) end) end
function Panel.setLockTexture(t) lockTexture = t end

-- Machines ---------------------------------------------------------------------------------------

--- Replace the machine rows. entries = { { machine, label, on, icon, recipe (text), recipeIcon, recipeKey }, ... }
function Panel.setMachines(entries, selectedAddr)
    rows = {}
    pcall(function() machineList:ClearChildren() end)
    for _, e in ipairs(entries) do
        local row = new("HorizontalBox")
        local power = new("CheckBox")
        tintCheckBox(power)
        power:SetIsChecked(e.on and true or false)
        local cs = row:AddChildToHorizontalBox(power)
        cs:SetVerticalAlignment(2)
        cs:SetPadding(pad(0, 0, 10, 0))

        local area = new("Overlay")
        local content = new("HorizontalBox")
        local icon = new("Image")
        content:AddChildToHorizontalBox(sized(48, 48, icon)):SetPadding(pad(0, 0, 10, 0))
        setIcon(icon, e.icon, 48)
        local lines = new("VerticalBox")
        local label = text(e.label, 16, "row")
        lines:AddChildToVerticalBox(label)
        local rline = new("HorizontalBox")
        local rIcon = new("Image")
        rline:AddChildToHorizontalBox(sized(20, 20, rIcon)):SetPadding(pad(0, 0, 6, 0))
        setIcon(rIcon, e.recipeIcon, 20)
        local rText = text(e.recipe or "", 12, "small", false, HINT_COLOUR)
        rline:AddChildToHorizontalBox(rText):SetVerticalAlignment(2)
        lines:AddChildToVerticalBox(rline)
        content:AddChildToHorizontalBox(lines):SetVerticalAlignment(2)
        pcall(function() content:SetVisibility(HIT_TEST_INVISIBLE) end)
        fill(area:AddChildToOverlay(content))
        local click = clickArea()
        fill(area:AddChildToOverlay(click))
        local as = row:AddChildToHorizontalBox(area)
        pcall(function() as:SetSize({ Value = 1, SizeRule = 1 }) end)

        local bar = new("Border")
        local addr
        pcall(function() addr = e.machine:GetAddress() end)
        bar:SetBrushColor(addr ~= nil and addr == selectedAddr and SELECTED_BAR or CLEAR)
        bar:SetPadding(pad(8, 4, 8, 4))
        bar:SetContent(row)
        machineList:AddChild(bar)
        rows[#rows + 1] = { power = power, click = click, bar = bar, label = label, icon = icon, rIcon = rIcon,
            rText = rText, machine = e.machine, addr = addr, shown = e.on and true or false, recipeKey = e.recipeKey }
    end
end

function Panel.rows() return rows end

--- Rows whose power checkbox the player changed since we last set it: { { row, wanted }, ... }.
function Panel.powerChanged()
    local out = {}
    for _, r in ipairs(rows) do
        local ok, on = pcall(function() return r.power:IsChecked() end)
        if ok and on ~= r.shown then out[#out + 1] = { row = r, wanted = on } end
    end
    return out
end

--- The machine row the player clicked (its click area ticked), or nil. Resets the click area.
function Panel.machineClicked()
    for _, r in ipairs(rows) do
        local ok, on = pcall(function() return r.click:IsChecked() end)
        if ok and on then
            pcall(function() r.click:SetIsChecked(false) end)
            return r
        end
    end
end

function Panel.markSelected(addr)
    for _, r in ipairs(rows) do
        pcall(function() r.bar:SetBrushColor(r.addr ~= nil and r.addr == addr and SELECTED_BAR or CLEAR) end)
    end
end

function Panel.setRow(r, on, label)
    r.shown = on and true or false
    pcall(function() r.power:SetIsChecked(r.shown) end)
    if label then pcall(function() r.label:SetText(FText(label)) end) end
end

function Panel.setRowRecipe(r, key, recipeText, icon)
    if r.recipeKey == key then return end
    r.recipeKey = key
    pcall(function() r.rText:SetText(FText(recipeText)) end)
    setIcon(r.rIcon, icon, 20)
end

-- The chosen machine ------------------------------------------------------------------------------

function Panel.setDetail(d)
    pcall(function() detailName:SetText(FText(d.name or "")) end)
    pcall(function() detailState:SetText(FText(d.state or "")) end)
    pcall(function() detailRecipe:SetText(FText(d.recipe or "")) end)
    setIcon(detailIcon, d.icon, 96)
    setIcon(detailRecipeIcon, d.recipeIcon, 32)
    pcall(function() recipeHeader:SetText(FText(d.recipesHeader or "")) end)
end

local sets, setCount = {}, 0 -- list key -> { index, tiles }

local function buildTile(box, t)
    local tile = new("Overlay")
    local bg = new("Border")
    bg:SetBrushColor(TILE_BG)
    fill(tile:AddChildToOverlay(bg))
    local col = new("VerticalBox")
    local icon = new("Image")
    local is = col:AddChildToVerticalBox(sized(64, 64, icon))
    is:SetHorizontalAlignment(2)
    is:SetPadding(pad(0, 8, 0, 4))
    setIcon(icon, t.icon, 64)
    if t.locked then pcall(function() icon:SetColorAndOpacity({ R = 0.35, G = 0.35, B = 0.35, A = 0.7 }) end) end
    local nm = text(t.name, 12, "small", false, t.locked and HINT_COLOUR or TEXT_COLOUR)
    pcall(function() nm:SetAutoWrapText(true) end)
    pcall(function() nm:SetJustification(1) end) -- centre
    local ns = col:AddChildToVerticalBox(nm)
    ns:SetHorizontalAlignment(2)
    ns:SetPadding(pad(6, 0, 6, 4))
    local running
    if t.locked then
        local lockRow = new("HorizontalBox")
        if lockTexture then
            local li = new("Image")
            lockRow:AddChildToHorizontalBox(sized(16, 16, li)):SetPadding(pad(0, 0, 4, 0))
            setIcon(li, lockTexture, 16)
        end
        lockRow:AddChildToHorizontalBox(text("LOCKED", 11, "small", true, LOCKED_COLOUR)):SetVerticalAlignment(2)
        local lrs = col:AddChildToVerticalBox(lockRow)
        lrs:SetHorizontalAlignment(2)
        lrs:SetPadding(pad(0, 0, 0, 6))
    else
        running = text("RUNNING", 11, "small", true, ACCENT)
        local cs = col:AddChildToVerticalBox(running)
        cs:SetHorizontalAlignment(2)
        cs:SetPadding(pad(0, 0, 0, 6))
        pcall(function() running:SetVisibility(COLLAPSED) end)
    end
    pcall(function() col:SetVisibility(HIT_TEST_INVISIBLE) end)
    fill(tile:AddChildToOverlay(col))
    local click
    if not t.locked then
        click = clickArea()
        fill(tile:AddChildToOverlay(click))
    end
    box:AddChild(sized(150, 150, tile))
    return { click = click, bg = bg, running = running, recipe = t.recipe, addr = t.addr, name = t.name, locked = t.locked }
end

--- Show the tile set for `key` (built once from `list` = { { recipe, addr, name, icon, locked }, ... }).
function Panel.showRecipes(key, list)
    local set = sets[key]
    if not set then
        local box = new("WrapBox")
        pcall(function() box:SetInnerSlotPadding({ X = 8, Y = 8 }) end)
        local built = {}
        for _, t in ipairs(list) do built[#built + 1] = buildTile(box, t) end
        recipeBox:AddChild(box)
        set = { index = setCount, tiles = built }
        setCount = setCount + 1
        sets[key] = set
    end
    pcall(function() recipeBox:SetActiveWidgetIndex(set.index) end)
    tiles = set.tiles
    return #tiles
end

--- Mark the running recipe (by address) in the shown set: highlighted, RUNNING, not clickable.
function Panel.markCurrent(addr)
    for _, t in ipairs(tiles) do
        local cur = addr ~= nil and t.addr == addr
        pcall(function() t.bg:SetBrushColor(cur and TILE_CURRENT or TILE_BG) end)
        if t.running then pcall(function() t.running:SetVisibility(cur and HIT_TEST_INVISIBLE or COLLAPSED) end) end
        if t.click then
            pcall(function() t.click:SetIsChecked(false) end)
            pcall(function() t.click:SetVisibility(cur and COLLAPSED or VISIBLE) end)
        end
    end
end

--- Forget every built tile set (lock states may have changed): call when the panel opens.
function Panel.resetRecipes()
    sets, setCount, tiles = {}, 0, {}
    pcall(function() recipeBox:ClearChildren() end)
end

--- The recipe tile the player clicked, or nil. Resets it.
function Panel.recipeClicked()
    for _, t in ipairs(tiles) do
        if t.click then
            local ok, on = pcall(function() return t.click:IsChecked() end)
            if ok and on then
                pcall(function() t.click:SetIsChecked(false) end)
                return t
            end
        end
    end
end
return Panel
