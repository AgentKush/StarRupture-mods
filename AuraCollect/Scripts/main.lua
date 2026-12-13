--[[
Aura Collect for StarRupture (UE4SS Lua mod)

Picks up what is near you as you walk: dropped items, plants/eggs/fruit, and
ready crops. It asks the game to interact with each one, exactly as pressing
the interact key does (ACrPlayerControllerBase:ServerStartInteractWithActor),
so the game itself moves the items, plays its sounds, and checks the request
on the server. Nothing is put into your inventory behind the game's back.

Keys: F7 (configurable) turns the aura on/off. Ctrl+F7 reloads config.lua.
]]

local MOD = "AuraCollect"
local VERSION = "0.2.0"

local function log(fmt, ...)
    print(string.format("[%s] " .. fmt .. "\n", MOD, ...))
end

-- Settings -----------------------------------------------------------------

local DEFAULTS = {
    enabledAtStart = true, toggleKey = "F7", radiusMeters = 25,
    collectDroppedItems = true, collectGatherables = true, collectCrops = true,
    checkEveryMs = 250, rescanEveryMs = 3000, retryAfterMs = 1500,
    maxPerCheck = 8, logPickups = true,
}

local cfg = {}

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
    cfg.radiusUU = cfg.radiusMeters * 100 -- Unreal units are centimetres
    cfg.radiusSq = cfg.radiusUU * cfg.radiusUU
end

loadConfig()
local enabled = cfg.enabledAtStart

-- Game classes (module /Script/Chimera) --------------------------------------

local KINDS = {
    { key = "collectDroppedItems", class = "CrItemPickupBase",      kind = "item" },
    { key = "collectGatherables",  class = "CrGatherableBaseActor", kind = "gatherable" },
    { key = "collectCrops",        class = "CrGatherableCropActor", kind = "crop" },
}

local classCache = {}
local function getClass(name)
    if classCache[name] == nil then
        local c = StaticFindObject("/Script/Chimera." .. name)
        local ok, isValid = pcall(function() return c ~= nil and c:IsValid() end)
        classCache[name] = (ok and isValid) and c or false
    end
    return classCache[name] or nil
end
local function getCropClass() return getClass("CrGatherableCropActor") end

local statics = nil
local function getStatics()
    if statics == nil then
        local s = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        local ok, isValid = pcall(function() return s ~= nil and s:IsValid() end)
        statics = (ok and isValid) and s or false
    end
    return statics or nil
end

-- Helpers --------------------------------------------------------------------

-- os.clock() is CPU time, not wall time, so keep our own clock: each pass
-- advances it by the timer interval.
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

local function isCrop(actor)
    local cc = getCropClass()
    if not cc then return false end
    local ok, r = pcall(function() return actor:IsA(cc) end)
    return ok and r
end

-- Is this thing worth asking for right now?
local function isReady(actor, kind)
    local ok, ready = pcall(function()
        if kind == "crop" then
            return not actor.CropStateDepleted
        elseif kind == "gatherable" then
            return not actor.bIsDepleted and not actor.bIsPermanentlyGathered
        end
        return true
    end)
    return ok and ready
end

local function displayName(actor)
    local ok, n = pcall(function() return actor:GetFName():ToString() end)
    return ok and n or "?"
end

-- Candidate list (rebuilt every rescanEveryMs) --------------------------------

local candidates = {}   -- { actor = obj, kind = "item"/"gatherable"/"crop", addr = number }
local lastAsked = {}    -- addr -> time last requested
local tries = {}        -- addr -> requests sent so far (retries back off)
local widened = {}      -- addr -> true once its reach has been raised

-- Plants (ACrGatherableBaseActor) report their reach from two properties:
-- bUseCustomInteractionRange ? CustomInteractionRange : the default reach (game code,
-- ACrGatherableBaseActor::GetInteractionRange). The server checks requests against that
-- reach, so raise it to the aura radius. This only helps where the server is this game
-- (single player, or you are the host); a remote server keeps its own values.
local function widenReach(actor)
    local addr = actor:GetAddress()
    if widened[addr] then return end
    widened[addr] = true
    local ok, err = pcall(function()
        actor.bUseCustomInteractionRange = true
        actor.CustomInteractionRange = cfg.radiusUU + 200
    end)
    if not ok then log("could not raise reach on %s: %s", displayName(actor), tostring(err)) end
end
local lastRescan = -math.huge
local warnedNoClass = {}

-- Every actor of a class AND its Blueprint children (FindAllOf only matches the exact
-- class, and the world's pickups and plants are Blueprint children like BP_Gatherable_*).
local function allActorsOf(className, world)
    local cls, gs = getClass(className), getStatics()
    if not cls or not gs then return nil end
    local out = {}
    local ok, err = pcall(function() gs:GetAllActorsOfClass(world, cls, out) end)
    if not ok then
        log("GetAllActorsOfClass(%s) failed: %s", className, tostring(err))
        return nil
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
    for _, k in ipairs(KINDS) do
        if cfg[k.key] then
            local found = allActorsOf(k.class, world)
            counts[#counts + 1] = string.format("%s=%d", k.class, found and #found or -1)
            if found then
                for _, a in ipairs(found) do
                    if valid(a) then
                        local kind = k.kind
                        -- Crops derive from the gatherable base: sort them into their own setting.
                        if kind == "gatherable" and isCrop(a) then kind = nil end
                        if kind then
                            candidates[#candidates + 1] = { actor = a, kind = kind, addr = a:GetAddress() }
                        end
                    end
                end
            elseif not warnedNoClass[k.class] then
                warnedNoClass[k.class] = true
                log("could not list %s (class not found yet?)", k.class)
            end
        end
    end
    -- Log the first few scans, then every 20th, so the log shows what the aura sees.
    if scans <= 3 or scans % 20 == 0 then
        log("scan %d: %s, %d candidates", scans, table.concat(counts, " "), #candidates)
    end
    -- Forget retry times for things that are gone.
    local alive = {}
    for _, c in ipairs(candidates) do alive[c.addr] = true end
    for addr in pairs(lastAsked) do if not alive[addr] then lastAsked[addr] = nil end end
    for addr in pairs(tries) do if not alive[addr] then tries[addr] = nil end end
    for addr in pairs(widened) do if not alive[addr] then widened[addr] = nil end end
end

-- One aura pass ----------------------------------------------------------------

local function auraPass()
    if not enabled then return end
    local pc, pawn = getPlayer()
    if not pc then return end

    local t = nowMs()
    if t - lastRescan >= cfg.rescanEveryMs then
        lastRescan = t
        local okW, world = pcall(function() return pc:GetWorld() end)
        if not okW or not valid(world) then return end
        rescan(world)
    end

    local px, py, pz = location(pawn)
    if not px then return end

    -- Gather everything in range that is ready and not waiting out a retry, nearest first,
    -- so the closest things are always asked for first.
    local inRange = {}
    for _, c in ipairs(candidates) do
        local a = c.actor
        local wait = cfg.retryAfterMs * (2 ^ math.min(tries[c.addr] or 0, 3)) -- 1x,2x,4x,8x
        if valid(a) and t - (lastAsked[c.addr] or -math.huge) >= wait then
            local x, y, z = location(a)
            if x then
                local dx, dy, dz = x - px, y - py, z - pz
                local d2 = dx * dx + dy * dy + dz * dz
                if d2 <= cfg.radiusSq and isReady(a, c.kind) then
                    inRange[#inRange + 1] = { c = c, d2 = d2 }
                end
            end
        end
    end
    table.sort(inRange, function(p, q) return p.d2 < q.d2 end)

    for i = 1, math.min(#inRange, cfg.maxPerCheck) do
        local c, a = inRange[i].c, inRange[i].c.actor
        if c.kind ~= "item" then widenReach(a) end
        lastAsked[c.addr] = t
        tries[c.addr] = (tries[c.addr] or 0) + 1
        local ok, err = pcall(function() pc:ServerStartInteractWithActor(a) end)
        if not ok then
            log("interact failed on %s: %s", displayName(a), tostring(err))
        elseif cfg.logPickups then
            log("asked for %s (%s, %.1f m, try %d)", displayName(a), c.kind,
                math.sqrt(inRange[i].d2) / 100, tries[c.addr])
        end
    end
end

-- Timer: UE4SS runs LoopAsync off the game thread, so hop onto it for game calls.
local busy = false
LoopAsync(cfg.checkEveryMs, function()
    if not busy then
        busy = true
        ExecuteInGameThread(function()
            clockMs = clockMs + cfg.checkEveryMs
            local ok, err = pcall(auraPass)
            if not ok then log("pass error: %s", tostring(err)) end
            busy = false
        end)
    end
    return false -- keep looping
end)

-- Keys ----------------------------------------------------------------------------

local key = Key[cfg.toggleKey] or Key.F7

RegisterKeyBind(key, function()
    enabled = not enabled
    log("aura %s", enabled and "ON" or "OFF")
end)

RegisterKeyBind(key, { ModifierKey.CONTROL }, function()
    loadConfig()
    lastRescan = -math.huge
    log("config reloaded: radius %d m, items=%s gatherables=%s crops=%s",
        cfg.radiusMeters, tostring(cfg.collectDroppedItems),
        tostring(cfg.collectGatherables), tostring(cfg.collectCrops))
end)

log("v%s loaded. Aura %s, radius %d m. %s toggles, Ctrl+%s reloads config.",
    VERSION, enabled and "ON" or "OFF", cfg.radiusMeters, cfg.toggleKey, cfg.toggleKey)
