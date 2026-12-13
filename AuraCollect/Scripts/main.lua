--[[
Aura Collect for StarRupture (UE4SS Lua mod)

Picks up what is near you as you walk: plants, eggs and fruit, crops, items and ore on the
floor (monster drops included), intel (datapads, audio logs, reputation tokens), crashed
drones, world chests and, if you want, dead bodies. It asks the game to interact with each
one, as pressing the interact key does (ACrPlayerControllerBase:ServerStartInteractWithActor),
so the game itself moves the items, plays its sounds and checks the request.

Reach: each target's own interaction reach is raised to the aura radius before asking
(bUseCustomInteractionRange / CustomInteractionRange), because the server checks requests
against it. That works where the server is this game: single player, or when you host.

Chests, drones, bodies and monster drops are "foundables" (ACrStorageAsBuilding). For those
the aura also sets AutomaticallyTakeAllItemsWithoutUI, so interacting takes everything without
opening the loot window. Only foundables are touched: storage you build is a different class.

Keys: F7 opens the settings panel. Ctrl+F7 turns the aura on and off.
]]

local MOD = "AuraCollect"
local VERSION = "0.3.1"

local function log(fmt, ...)
    print(string.format("[%s] " .. fmt .. "\n", MOD, ...))
end

local Panel = require("panel")

-- Settings ---------------------------------------------------------------------

local DEFAULTS = {
    enabledAtStart = true, panelKey = "F7",
    radiusMeters = 25, minMeters = 2, maxMeters = 150,
    collectPlants = true, collectCrops = true, collectDrops = true, collectIntel = true,
    collectDrones = true, collectChests = true, collectBodies = false,
    checkEveryMs = 250, rescanEveryMs = 3000, retryAfterMs = 1500, maxTries = 5,
    maxPerCheck = 8, logPickups = true,
}

-- What the panel shows, in order. `key` is the setting; `label` the row's text.
local CATEGORIES = {
    { key = "enabled",       label = "Aura on" },
    { key = "collectPlants", label = "Plants, eggs and fruit" },
    { key = "collectCrops",  label = "Crops" },
    { key = "collectDrops",  label = "Items and ore on the floor" },
    { key = "collectIntel",  label = "Intel (datapads, audio logs, tokens)" },
    { key = "collectDrones", label = "Crashed drones" },
    { key = "collectChests", label = "Chests, rubble, wrecked buildings (not yours)" },
    { key = "collectBodies", label = "Dead bodies" },
}

local cfg = {}

-- The mod's folder, from this script's path (...\Mods\AuraCollect\Scripts\main.lua).
local modDir = (debug.getinfo(1, "S").source or ""):gsub("^@", ""):gsub("[\\/]Scripts[\\/][^\\/]*$", "")
local settingsPath = modDir .. "\\settings.txt"

local function loadConfig()
    for k, v in pairs(DEFAULTS) do cfg[k] = v end
    package.loaded["config"] = nil
    local ok, user = pcall(require, "config")
    if ok and type(user) == "table" then
        for k, v in pairs(user) do
            if DEFAULTS[k] ~= nil and type(v) == type(DEFAULTS[k]) then cfg[k] = v end
        end
    else
        log("config.lua not read (%s); using defaults", tostring(user))
    end
    cfg.enabled = cfg.enabledAtStart
    -- settings.txt (written by the panel) wins over config.lua.
    local f = io.open(settingsPath, "r")
    if f then
        for line in f:lines() do
            local k, v = line:match("^%s*([%w_]+)%s*=%s*(%S+)")
            if k == "enabled" or (k and k:match("^collect")) then
                cfg[k] = (v == "true")
            elseif k == "radiusMeters" and tonumber(v) then
                cfg[k] = tonumber(v)
            end
        end
        f:close()
    end
    cfg.radiusMeters = math.max(cfg.minMeters, math.min(cfg.maxMeters, cfg.radiusMeters))
end

local function saveSettings()
    local f, err = io.open(settingsPath, "w")
    if not f then
        log("can't save settings to %s: %s", settingsPath, tostring(err))
        return
    end
    f:write("# Aura Collect: written by the in-game panel. Delete to use config.lua again.\n")
    for _, c in ipairs(CATEGORIES) do f:write(string.format("%s=%s\n", c.key, tostring(cfg[c.key]))) end
    f:write(string.format("radiusMeters=%d\n", cfg.radiusMeters))
    f:close()
end

local function radiusUU() return cfg.radiusMeters * 100 end -- Unreal units are centimetres

loadConfig()

-- Game classes ---------------------------------------------------------------

local classCache = {}
local function findClass(path)
    if classCache[path] == nil then
        local c = StaticFindObject(path)
        local ok, isValid = pcall(function() return c ~= nil and c:IsValid() end)
        classCache[path] = (ok and isValid) and c or false
    end
    return classCache[path] or nil
end
local function chimera(name) return findClass("/Script/Chimera." .. name) end

local statics = nil
local function getStatics()
    if statics == nil then
        local s = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        local ok, isValid = pcall(function() return s ~= nil and s:IsValid() end)
        statics = (ok and isValid) and s or false
    end
    return statics or nil
end

-- Foundables (ACrStorageAsBuilding) sorted by where their Blueprint lives. Anything not listed
-- is left alone, such as BP_InventoryDropItem (things you dropped on
-- purpose would come straight back).
local FOUNDABLE_RULES = {
    { "/Items/Foundable/Lootbox/",                "collectChests", "chest" },
    { "/Items/Foundable/PersonalStorage/",        "collectChests", "chest" },
    { "/Items/Foundable/Buildings/StorageBuilding/", "collectChests", "chest" },
    { "/Items/Foundable/RubblePile/",             "collectChests", "rubble" },
    { "/Items/Foundable/Buildings/",              "collectChests", "wreck" },  -- destroyed buildings
    { "/Items/Foundable/Machines/",               "collectChests", "wreck" },
    { "/Items/Foundable/ForgottenEngine/",        "collectChests", "wreck" },
    { "/Items/Foundable/Drone/",                  "collectDrones", "drone" },
    { "/Items/Foundable/DeadBody/",               "collectBodies", "body" },
    { "/Items/Foundable/CorpoReputationTokens/",  "collectIntel",  "token" },
    { "_Foundable_Loot",                          "collectDrops",  "loot" },  -- monster drops
    { "/MassEnemyAI/Loot/",                       "collectDrops",  "loot" },
    { "/Infection/",                              "collectDrops",  "loot" },
    { "BP_DeathDropItem",                         "collectDrops",  "deathbag" },
    { "BP_DeconstructionDropItem",                "collectDrops",  "loot" },
}

local foundableKind = {} -- class address -> { key, kind } or false
local function classifyFoundable(actor)
    local okC, cls = pcall(function() return actor:GetClass() end)
    if not okC or not cls then return nil end
    local addr = cls:GetAddress()
    if foundableKind[addr] == nil then
        local okN, path = pcall(function() return cls:GetFullName() end)
        path = okN and path or ""
        foundableKind[addr] = false
        for _, rule in ipairs(FOUNDABLE_RULES) do
            if path:find(rule[1], 1, true) then
                foundableKind[addr] = { key = rule[2], kind = rule[3] }
                break
            end
        end
        local short = path:match("([^%.]+)$") or path
        if foundableKind[addr] then
            log("new foundable type: %s -> %s", short, foundableKind[addr].kind)
        else
            log("new foundable type: %s -> left alone", short)
        end
    end
    return foundableKind[addr] or nil
end

-- Helpers --------------------------------------------------------------------

-- os.clock() is CPU time, not wall time, so keep our own clock: each pass advances it.
local clockMs = 0
local function nowMs() return clockMs end

local function valid(o)
    local ok, r = pcall(function() return o ~= nil and o:IsValid() end)
    return ok and r
end

local function getPlayer()
    local pcs = FindAllOf("CrPlayerControllerBase")
    if not pcs then return nil end
    for _, pc in ipairs(pcs) do
        if valid(pc) then
            local ok, isLocal = pcall(function() return pc:IsLocalController() end)
            if ok and isLocal then
                local pawn = pc.Pawn
                if valid(pawn) then return pc, pawn end
                return pc, nil
            end
        end
    end
    return nil
end

local function location(actor)
    local ok, v = pcall(function() return actor:K2_GetActorLocation() end)
    if ok and v then return v.X, v.Y, v.Z end
    return nil
end

local function isA(actor, className)
    local c = chimera(className)
    if not c then return false end
    local ok, r = pcall(function() return actor:IsA(c) end)
    return ok and r
end

local function displayName(actor)
    local ok, n = pcall(function() return actor:GetFName():ToString() end)
    return ok and n or "?"
end

-- Is this thing worth asking for right now?
local function isReady(actor, kind)
    local ok, ready = pcall(function()
        if kind == "crop" then
            return not actor.CropStateDepleted
        elseif kind == "plant" then
            return not actor.bIsDepleted and not actor.bIsPermanentlyGathered
        elseif kind == "datapad" then
            return not actor:WereAllNotesRead()
        elseif kind == "audiolog" then
            return not actor.bWasPlayed
        elseif kind == "chunk" then
            return not actor.bIsPermanentlyGathered and actor:IsMineableChunk()
        end
        return true
    end)
    return ok and ready
end

-- Kinds that the game marks as done themselves (never given up on).
local SELF_REPORTING = { plant = true, crop = true, chunk = true }

-- Meteorite chunks (ACrStandaloneMeteOreChunk, the purple rocks) are mined, not picked up:
-- the mining tool calls the player's UCrMiningComponent:BP_MineResourceRequestForActor on the
-- rock over and over while its beam is on it. The aura makes the same call once per pass
-- (no retry wait) until the chunk reports bIsPermanentlyGathered.
local function mine(pawn, actor)
    local comp = pawn:GetMiningComponent()
    comp:BP_MineResourceRequestForActor(actor, false, FName("None"))
end

-- Candidate list (rebuilt every rescanEveryMs) --------------------------------

local candidates = {}   -- { actor, kind, addr }
local lastAsked = {}    -- addr -> time last requested
local tries = {}        -- addr -> requests sent so far
local prepared = {}     -- addr -> reach (cm) it was prepared for
local gaveUp = {}       -- addr -> true once maxTries is reached
local lastRescan = -math.huge

-- Raise the target's reach to the aura radius; foundables also take all without the loot
-- window. Properties a class lacks are skipped (pcall per property).
local function prepare(actor, kind, addr)
    local reach = radiusUU() + 200
    if prepared[addr] == reach then return end
    prepared[addr] = reach
    pcall(function() actor.bUseCustomInteractionRange = true end)
    pcall(function() actor.CustomInteractionRange = reach end)
    if kind ~= "plant" and kind ~= "crop" and kind ~= "item" then
        pcall(function() actor.AutomaticallyTakeAllItemsWithoutUI = true end)
    end
end

-- Every actor of a class AND its Blueprint children (FindAllOf only matches the exact class).
local function allActorsOf(className, world)
    local cls, gs = chimera(className), getStatics()
    if not cls or not gs then return {} end
    local out = {}
    local ok, err = pcall(function() gs:GetAllActorsOfClass(world, cls, out) end)
    if not ok then
        log("GetAllActorsOfClass(%s) failed: %s", className, tostring(err))
        return {}
    end
    local list = {}
    for _, a in ipairs(out) do
        local okGet, obj = pcall(function() return a:get() end)
        list[#list + 1] = okGet and obj or a
    end
    return list
end

local scans = 0
local function rescan(world)
    candidates = {}
    scans = scans + 1
    local counts = {}
    local function add(a, kind)
        candidates[#candidates + 1] = { actor = a, kind = kind, addr = a:GetAddress() }
        counts[kind] = (counts[kind] or 0) + 1
    end

    if cfg.collectPlants or cfg.collectCrops then
        for _, a in ipairs(allActorsOf("CrGatherableBaseActor", world)) do
            if valid(a) then
                if isA(a, "CrGatherableCropActor") then
                    if cfg.collectCrops then add(a, "crop") end
                elseif cfg.collectPlants then
                    add(a, "plant")
                end
            end
        end
    end
    if cfg.collectDrops then
        for _, a in ipairs(allActorsOf("CrItemPickupBase", world)) do
            if valid(a) then add(a, "item") end
        end
        for _, a in ipairs(allActorsOf("CrStandaloneMeteOreChunk", world)) do
            if valid(a) then add(a, "chunk") end
        end
    end
    if cfg.collectIntel then
        for _, a in ipairs(allActorsOf("CrDatapadBase", world)) do
            if valid(a) then add(a, "datapad") end
        end
        for _, a in ipairs(allActorsOf("CrAudiologBase", world)) do
            if valid(a) then add(a, "audiolog") end
        end
    end
    if cfg.collectDrops or cfg.collectIntel or cfg.collectDrones or cfg.collectChests
        or cfg.collectBodies then
        for _, a in ipairs(allActorsOf("CrStorageAsBuilding", world)) do
            if valid(a) then
                local f = classifyFoundable(a)
                if f and cfg[f.key] then add(a, f.kind) end
            end
        end
    end

    if scans <= 3 or scans % 20 == 0 then
        local parts = {}
        for kind, n in pairs(counts) do parts[#parts + 1] = kind .. "=" .. n end
        table.sort(parts)
        log("scan %d: %s (%d in all)", scans, table.concat(parts, " "), #candidates)
    end
    local alive = {}
    for _, c in ipairs(candidates) do alive[c.addr] = true end
    for _, t in ipairs({ lastAsked, tries, prepared, gaveUp }) do
        for addr in pairs(t) do if not alive[addr] then t[addr] = nil end end
    end
end

-- One aura pass ----------------------------------------------------------------

local function auraPass(pc, pawn)
    if not cfg.enabled or not pawn then return end
    local t = nowMs()
    if t - lastRescan >= cfg.rescanEveryMs then
        lastRescan = t
        local okW, world = pcall(function() return pc:GetWorld() end)
        if not okW or not valid(world) then return end
        rescan(world)
    end

    local px, py, pz = location(pawn)
    if not px then return end
    local r = radiusUU()
    local radiusSq = r * r

    -- Everything in range that is ready and not waiting out a retry, nearest first.
    local inRange = {}
    for _, c in ipairs(candidates) do
        local a = c.actor
        local wait = cfg.retryAfterMs * (2 ^ math.min(tries[c.addr] or 0, 3)) -- 1x,2x,4x,8x
        if c.kind == "chunk" then wait = 0 end -- mining is a request per pass
        if not gaveUp[c.addr] and valid(a) and t - (lastAsked[c.addr] or -math.huge) >= wait then
            local x, y, z = location(a)
            if x then
                local dx, dy, dz = x - px, y - py, z - pz
                local d2 = dx * dx + dy * dy + dz * dz
                if d2 <= radiusSq and isReady(a, c.kind) then
                    inRange[#inRange + 1] = { c = c, d2 = d2 }
                end
            end
        end
    end
    table.sort(inRange, function(p, q) return p.d2 < q.d2 end)

    for i = 1, math.min(#inRange, cfg.maxPerCheck) do
        local c, a = inRange[i].c, inRange[i].c.actor
        prepare(a, c.kind, c.addr)
        lastAsked[c.addr] = t
        tries[c.addr] = (tries[c.addr] or 0) + 1
        local ok, err
        if c.kind == "chunk" then
            ok, err = pcall(mine, pawn, a)
        else
            ok, err = pcall(function() pc:ServerStartInteractWithActor(a) end)
        end
        if not ok then
            log("interact failed on %s: %s", displayName(a), tostring(err))
        elseif c.kind == "chunk" and tries[c.addr] % 20 ~= 1 then
            -- mining asks every pass: log the 1st, 21st, 41st... request only
        elseif cfg.logPickups then
            log("asked for %s (%s, %.1f m, try %d)", displayName(a), c.kind,
                math.sqrt(inRange[i].d2) / 100, tries[c.addr])
        end
        if not SELF_REPORTING[c.kind] and tries[c.addr] >= cfg.maxTries then
            gaveUp[c.addr] = true
            if cfg.logPickups then log("gave up on %s (%s) after %d tries", displayName(a), c.kind, tries[c.addr]) end
        end
    end
end

-- Panel ------------------------------------------------------------------------

-- Read the panel's widgets; apply any change at once (saved when the panel closes).
local function syncFromPanel()
    if not Panel.isOpen() then return end
    local state, meters = Panel.read()
    local changed = false
    for _, c in ipairs(CATEGORIES) do
        if state[c.key] ~= nil and state[c.key] ~= cfg[c.key] then
            cfg[c.key] = state[c.key]
            changed = true
            log("%s: %s", c.label, cfg[c.key] and "on" or "off")
        end
    end
    if meters and meters ~= cfg.radiusMeters then
        cfg.radiusMeters = meters
        changed = true
    end
    if changed then lastRescan = -math.huge end -- pick up newly switched-on kinds now
end

local function togglePanel()
    local pc = getPlayer()
    if not pc then return end
    if Panel.isOpen() then
        syncFromPanel()
        Panel.close(pc)
        saveSettings()
        log("settings saved: aura %s, range %d m", cfg.enabled and "on" or "off", cfg.radiusMeters)
        return
    end
    local ok, err = pcall(function()
        Panel.build(CATEGORIES, cfg, cfg.radiusMeters, cfg.minMeters, cfg.maxMeters)
    end)
    if not ok then
        log("could not build the panel: %s", tostring(err))
        return
    end
    if not Panel.open(pc) then log("panel not ready yet") end
end

-- Timer ------------------------------------------------------------------------

-- UE4SS runs LoopAsync off the game thread, so hop onto it for game calls.
local busy = false
LoopAsync(cfg.checkEveryMs, function()
    if not busy then
        busy = true
        ExecuteInGameThread(function()
            clockMs = clockMs + cfg.checkEveryMs
            local ok, err = pcall(function()
                syncFromPanel()
                local pc, pawn = getPlayer()
                if pc then auraPass(pc, pawn) end
            end)
            if not ok then log("pass error: %s", tostring(err)) end
            busy = false
        end)
    end
    return false -- keep looping
end)

-- Keys ----------------------------------------------------------------------------

local key = Key[cfg.panelKey] or Key.F7

local function onGameThread(fn)
    ExecuteInGameThread(function()
        local ok, err = pcall(fn)
        if not ok then log("key error: %s", tostring(err)) end
    end)
end

RegisterKeyBind(key, function() onGameThread(togglePanel) end)

RegisterKeyBind(key, { ModifierKey.CONTROL }, function()
    onGameThread(function()
        cfg.enabled = not cfg.enabled
        saveSettings()
        if Panel.exists() then
            -- keep the panel's checkbox in step: rebuild state on next open
            pcall(function() Panel.setChecked("enabled", cfg.enabled) end)
        end
        log("aura %s", cfg.enabled and "ON" or "OFF")
    end)
end)

RegisterKeyBind(Key.UP_ARROW, function() onGameThread(function() Panel.move(-1) end) end)
RegisterKeyBind(Key.DOWN_ARROW, function() onGameThread(function() Panel.move(1) end) end)
RegisterKeyBind(Key.LEFT_ARROW, function() onGameThread(function() Panel.change(-5) end) end)
RegisterKeyBind(Key.RIGHT_ARROW, function() onGameThread(function() Panel.change(5) end) end)

log("v%s loaded. Aura %s, range %d m. %s opens the panel, Ctrl+%s turns the aura on/off.",
    VERSION, cfg.enabled and "ON" or "OFF", cfg.radiusMeters, cfg.panelKey, cfg.panelKey)
log("settings file: %s", settingsPath)
