--[[
Aura Farming for StarRupture (UE4SS Lua mod)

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

Aura Kill (its own tab): creatures (CrAIBase, the game's AI characters) inside the kill range
take damage every half second through the game's own set-by-caller health effect
(Gameplay Ability System), applied from the player. What they drop is collected by the Collect tab's Monster drops.

Keys: F7 opens the settings panel. Ctrl+F7 turns the collect aura on and off.
]]

local MOD = "AuraFarming"
local VERSION = "0.9.0"

local function log(fmt, ...)
    print(string.format("[%s] " .. fmt .. "\n", MOD, ...))
end

local Panel = require("panel")
local directMine
local FOUNDABLE_KINDS, componentsOf

-- Settings ---------------------------------------------------------------------

local DEFAULTS = {
    enabledAtStart = true, panelKey = "F7",
    radiusMeters = 25, minMeters = 2, maxMeters = 150,
    collectPlants = true, collectCrops = true,
    collectChunks = true, collectMeteors = true, collectQuartz = true,
    collectLoot = true, collectItems = true, collectDeathBag = true,
    collectChests = true, collectRubble = true, collectWrecks = true, collectDrones = true,
    collectBodies = false,
    collectDatapads = true, collectAudiologs = true, collectTokens = true,
    checkEveryMs = 250, rescanEveryMs = 3000, retryAfterMs = 1500, maxTries = 5,
    mineStallMs = 30000, minePauseMs = 60000, plantParkMs = 120000,
    maxPerCheck = 8, logPickups = true,
    showKillTab = false, killEnabled = false, killMeters = 20, killDamage = 50, killEveryMs = 500,
    killMaxTargets = 6,
}

-- What the panel shows, in order. `key` is the setting; `label` the row's text; `slider`
-- makes the row a slider. `header` starts a group; `column` starts the page's second column.
local CATEGORIES = {
    { key = "enabled",          label = "Aura on" },
    { key = "radiusMeters",     label = "Range", slider = { min = DEFAULTS.minMeters, max = DEFAULTS.maxMeters,
        step = 1, keyStep = 5, unit = "m",
        hint = string.format("%d m  near  .  .  .  far  %d m", DEFAULTS.minMeters, DEFAULTS.maxMeters) } },
    { header = "GATHERING" },
    { key = "collectPlants",    label = "Plants, eggs and fruit" },
    { key = "collectCrops",     label = "Crops" },
    { header = "MINING (MINING TOOL IN HAND)" },
    { key = "collectChunks",    label = "Meteorite chunks, Ignatium" },
    { key = "collectMeteors",   label = "Big meteorites" },
    { key = "collectQuartz",    label = "Quartz" },
    { header = "LOOT" },
    { key = "collectLoot",      label = "Monster drops" },
    { key = "collectItems",     label = "Items on the ground" },
    { key = "collectDeathBag",  label = "Your death bag" },
    { column = true },
    { header = "CONTAINERS (NOT YOURS)" },
    { key = "collectChests",    label = "Chests and storage" },
    { key = "collectRubble",    label = "Rubble piles" },
    { key = "collectWrecks",    label = "Wrecked buildings, machines" },
    { key = "collectDrones",    label = "Crashed drones" },
    { key = "collectBodies",    label = "Dead bodies" },
    { header = "INTEL" },
    { key = "collectDatapads",  label = "Datapads" },
    { key = "collectAudiologs", label = "Audio logs" },
    { key = "collectTokens",    label = "Reputation tokens" },
}

local KILL_ITEMS = {
    { key = "killEnabled",      label = "Kill aura on" },
    { note = "Hurts creatures in range every half second (the game's own damage effect)." },
    { note = "What they drop is picked up by Collect > Monster drops." },
    { key = "killMeters",       label = "Kill range", slider = { min = 2, max = 60, step = 1, keyStep = 2,
        unit = "m", hint = "2 m  near  .  .  .  far  60 m" } },
    { key = "killDamage",       label = "Damage per hit", slider = { min = 10, max = 2000, step = 10,
        keyStep = 50, hint = "10  .  .  .  2000" } },
}

local TABS = {
    { name = "COLLECT",    items = CATEGORIES,
      icon = "/Game/Chimera/UI/Buildings/BaseCore/T_baseDeconstrLootBox_Icon.T_baseDeconstrLootBox_Icon" },
}
-- Aura Kill is in development (it doesn't hurt creatures yet), so its tab is hidden unless
-- config.lua sets showKillTab = true.
local KILL_TAB = { name = "AURA KILL", items = KILL_ITEMS,
    icon = "/Game/Chimera/UI/PlayerProgression/Textures/SR_skillCombatIcon_512x512.SR_skillCombatIcon_512x512" }

-- Every setting the panel owns, with its type.
local PANEL_KEYS = {}
for _, tab in ipairs({ TABS[1], KILL_TAB }) do
    for _, item in ipairs(tab.items) do
        if item.key then PANEL_KEYS[item.key] = item end
    end
end

-- Settings files from before v0.5 had one switch per old group: spread it over the new ones.
local LEGACY = {
    collectDrops = { "collectChunks", "collectMeteors", "collectQuartz", "collectLoot", "collectItems", "collectDeathBag" },
    collectIntel = { "collectDatapads", "collectAudiologs", "collectTokens" },
    collectChests = { "collectChests", "collectRubble", "collectWrecks" },
}

local cfg = {}

-- The mod's folder, from this script's path (...\Mods\AuraFarming\Scripts\main.lua).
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
        local seen, legacy = {}, {}
        for line in f:lines() do
            local k, v = line:match("^%s*([%w_]+)%s*=%s*(%S+)")
            if k then seen[k] = true end
            if k and LEGACY[k] and DEFAULTS[k] == nil then
                legacy[k] = (v == "true")
            elseif k and PANEL_KEYS[k] and not PANEL_KEYS[k].slider then
                cfg[k] = (v == "true")
            elseif k and (PANEL_KEYS[k] or k == "miningDamage" or k == "miningWeakDamage" or k == "miningRPM") and tonumber(v) then
                cfg[k] = tonumber(v)
            end
        end
        f:close()
        for old, value in pairs(legacy) do
            for _, k in ipairs(LEGACY[old]) do
                if not seen[k] then cfg[k] = value end
            end
        end
    end
    for k, item in pairs(PANEL_KEYS) do
        if item.slider then cfg[k] = math.max(item.slider.min, math.min(item.slider.max, cfg[k] or item.slider.min)) end
    end
end

local function saveSettings()
    local f, err = io.open(settingsPath, "w")
    if not f then
        log("can't save settings to %s: %s", settingsPath, tostring(err))
        return
    end
    f:write("# Aura Farming: written by the in-game panel. Delete to use config.lua again.\n")
    for _, tab in ipairs(TABS) do
        for _, c in ipairs(tab.items) do
            if c.key then f:write(string.format("%s=%s\n", c.key, tostring(cfg[c.key]))) end
        end
    end
    if cfg.miningDamage then f:write(string.format("miningDamage=%g\n", cfg.miningDamage)) end
    if cfg.miningWeakDamage then f:write(string.format("miningWeakDamage=%g\n", cfg.miningWeakDamage)) end
    if cfg.miningRPM then f:write(string.format("miningRPM=%g\n", cfg.miningRPM)) end
    f:close()
end

local function radiusUU() return cfg.radiusMeters * 100 end -- Unreal units are centimetres

loadConfig()
if cfg.showKillTab then TABS[#TABS + 1] = KILL_TAB end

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
    { "/Items/Foundable/RubblePile/",             "collectRubble", "rubble" },
    { "/Items/Foundable/Buildings/",              "collectWrecks", "wreck" },  -- destroyed buildings
    { "/Items/Foundable/Machines/",               "collectWrecks", "wreck" },
    { "/Items/Foundable/ForgottenEngine/",        "collectWrecks", "wreck" },
    { "/Items/Foundable/Drone/",                  "collectDrones", "drone" },
    { "/Items/Foundable/DeadBody/",               "collectBodies", "body" },
    { "/Items/Foundable/CorpoReputationTokens/",  "collectTokens", "token" },
    { "_Foundable_Loot",                          "collectLoot",   "loot" },  -- monster drops
    { "/MassEnemyAI/Loot/",                       "collectLoot",   "loot" },
    { "/Infection/",                              "collectLoot",   "loot" },
    { "BP_DeathDropItem",                         "collectDeathBag", "deathbag" },
    { "BP_DeconstructionDropItem",                "collectItems",  "loot" },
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

-- Big meteorites (ACrMeteOreActor) give their ore through weak spots (the coloured patches).
-- Each is an entry of WeakSpotsDataContainer.Items (FCrWeakSpotRuntimeData: Name = its socket,
-- CurrentMiningHealth). The mining request names the spot: (actor, true, socketName).
-- Returns the name of a weak spot with health left, or nil when all are mined out.
local isQuartz
local quartzCache = {}
function isQuartz(actor)
    local okA, addr = pcall(function() return actor:GetAddress() end)
    local key = okA and addr or actor
    if quartzCache[key] == nil then
        local ok, name = pcall(function() return actor:GetClass():GetFName():ToString() end)
        quartzCache[key] = ok and name == "BP_QuartzOre_C" or false
    end
    return quartzCache[key]
end

-- Calls fn(item) for each weak spot. Returns false when the list can't be read: once
-- (2026-12-20) Items came back as a TrivialObject with no ForEach, as a new area streamed in.
-- The cause is unknown, so each unreadable meteor is logged once with what was read.
local warnedSpots = {}
local function eachWeakSpot(actor, fn)
    local okV, valid = pcall(function() return actor:IsValid() end)
    if not okV or not valid then return false end
    local items = nil
    local ok, err = pcall(function()
        items = actor.WeakSpotsDataContainer.Items
        items:ForEach(function(_, elem) fn(elem:get()) end)
    end)
    if ok then return true end
    local okN, name = pcall(function() return actor:GetFullName() end)
    name = okN and name or "?"
    if not warnedSpots[name] then
        warnedSpots[name] = true
        log("weak spots unreadable on %s: Items = %s; %s", name, tostring(items), tostring(err))
    end
    return false
end

local function liveWeakSpot(actor)
    local found = nil
    eachWeakSpot(actor, function(item)
        if not found and item.CurrentMiningHealth > 0 then found = item.Name end
    end)
    return found
end

local warnedReady = {} -- kind -> true once a readiness read has failed (logged once)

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
            if not actor:IsMineableChunk() then return false end
            local okD, depleted = pcall(function() return actor.OreData.bIsDepleted end)
            if okD and depleted then return false end
            -- Quartz crystals report bIsPermanentlyGathered while they still hold ore (they
            -- regrow), so for quartz only OreData (CrOreRuntimeData) decides.
            if isQuartz(actor) then return okD end
            return not actor.bIsPermanentlyGathered
        elseif kind == "meteor" then
            return liveWeakSpot(actor) ~= nil
        end
        return true
    end)
    if not ok and not warnedReady[kind] then
        warnedReady[kind] = true
        log("can't read whether a %s is ready: %s", kind, tostring(ready))
    end
    return ok and ready
end

-- Kinds that the game marks as done themselves (never given up on).
local SELF_REPORTING = { plant = true, crop = true, chunk = true, meteor = true }

-- Meteorite chunks (ACrStandaloneMeteOreChunk, the purple rocks) are mined, not picked up:
-- the mining tool calls the player's UCrMiningComponent:BP_MineResourceRequestForActor on the
-- rock over and over while its beam is on it. The aura makes the same call once per pass
-- (no retry wait) until the chunk reports bIsPermanentlyGathered.
--
-- The request reads its strength from what is in the player's hands (GetMiningDamage takes the
-- equipped weapon's mining value); with anything but the mining tool in hand the game keeps no
-- mining job at all (CurrentlyMinedOre.OreActor stays null; measured 2026-12-13). The job is
-- what the component's tick mines (ProcessActorMiningRequest: damage = delta / RPM * damage,
-- no weapon check), so the aura fills the whole job in itself: target, weak spot, and the
-- tool's damage and RPM, remembered whenever it sees them and saved to settings.txt.
-- Never call a method on OreActor when it may be null: a null UObject read is an access
-- violation pcall can't catch (it crashed the game once, reading the null's name at +0x18).
local FALLBACK_DAMAGE, FALLBACK_RPM = 3.25, 0.05 -- the starting tool (measured); used until the tool is seen
local warnedJob = false
local jobReports = 0
-- Without the tool there is no job to fill (the game drops it), so the aura mines the rock
-- itself: the rock's own CrMineableInterface MineResource / DamageWeakSpot, with the tool's
-- strength for one pass (the tick deals delta / RPM * damage), then adds whatever ore the rock
-- lost (GetCurrentResourcesCount before and after) with ServerAddItem.
local function callIface(actor, name, ...)
    local ok, r = pcall(function(...) return actor[name](actor, ...) end, ...)
    if ok then return r end
    local fn = StaticFindObject("/Script/Chimera.CrMineableInterface:" .. name)
    return fn(actor, ...)
end
local directReports = 0
directMine = function(comp, actor, weak, spot)
    local pawn = comp:GetOwner()
    local rpm = cfg.miningRPM or FALLBACK_RPM
    local base = (weak and cfg.miningWeakDamage) or (not weak and cfg.miningDamage)
        or (weak and FALLBACK_DAMAGE * 2 or FALLBACK_DAMAGE)
    local damage = base * (cfg.checkEveryMs / 1000) / rpm
    local before = callIface(actor, "GetCurrentResourcesCount")
    local item = callIface(actor, "GetResource")
    if weak and spot then
        callIface(actor, "DamageWeakSpot", spot, damage, pawn)
    else
        callIface(actor, "MineResource", damage, rpm, pawn)
    end
    local after = callIface(actor, "GetCurrentResourcesCount")
    local granted = (before or 0) - (after or 0)
    if granted > 0 and item then pawn:ServerAddItem(item, granted) end
    if directReports < 4 then
        directReports = directReports + 1
        log("mined without the tool: %s, damage %.1f, ore %s -> %s, granted %d",
            weak and ("weak spot " .. tostring(spot)) or "body", damage, tostring(before), tostring(after), granted)
    end
end

local function boostJob(comp, actor, weak, spot)
    local ok, err = pcall(function()
        local job = comp.CurrentlyMinedOre
        local dmg, rpm = job.MiningDamage, job.MiningRPM
        if dmg > 0 and rpm > 0 then
            local key = weak and "miningWeakDamage" or "miningDamage"
            if dmg > (cfg[key] or 0) or rpm ~= cfg.miningRPM then
                cfg[key], cfg.miningRPM = dmg, rpm
                log("mining tool strength learned: damage %g%s, rpm %g", dmg, weak and " (weak spot)" or "", rpm)
                saveSettings()
            end
        end
    end)
    if not ok and not warnedJob then
        warnedJob = true
        log("mining without the tool failed (%s); hold the mining tool to mine", tostring(err))
    end
end

local function mine(pawn, actor)
    local comp = pawn:GetMiningComponent()
    comp:BP_MineResourceRequestForActor(actor, false, FName("None"))
    boostJob(comp, actor, false)
end

local function mineWeakSpot(pawn, actor)
    local spot = liveWeakSpot(actor)
    if not spot then return end
    local comp = pawn:GetMiningComponent()
    comp:BP_MineResourceRequestForActor(actor, true, spot)
    boostJob(comp, actor, true, spot)
end

-- Foundables (chests, bodies, drones, ...) are emptied by the interact key's take-all
-- (ACrPlayerControllerBase::PickAllFromStorage): it merges stacks and keeps every item, but puts
-- blueprints in the inventory, where the Recipe Station doesn't see them; fileBlueprints (by
-- auraPass) moves those to Story Items. The loot window's Take All (UCrInventoryComponent::
-- PickAllFrom) is not used: it adds each entry as a new slot and destroys entries after the first
-- quest item, and UE4SS 4.0.0 can't build its argument from Lua (docs/GAME-FINDINGS.md).
FOUNDABLE_KINDS = { chest = true, rubble = true, wreck = true, drone = true, body = true,
    token = true, loot = true, deathbag = true }

-- Every component of a class on an actor. UE4SS hands the returned array back in different
-- shapes (a TArray with ForEach, or a plain Lua table), so accept either; the first failure is
-- logged with the shape it saw.
local warnedComps = false
componentsOf = function(actor, class)
    local out = {}
    local r = actor:K2_GetComponentsByClass(class)
    local function add(e)
        local okG, got = pcall(function() return e:get() end)
        out[#out + 1] = (okG and got) or e
    end
    if type(r) == "table" then
        for _, e in pairs(r) do add(e) end
    elseif r ~= nil and pcall(function() return r.ForEach end) and r.ForEach then
        r:ForEach(function(_, e) add(e) end)
    elseif r ~= nil then
        local okN, n = pcall(function() return r:GetArrayNum() end)
        if okN then for i = 1, n do add(r[i]) end end
    end
    if #out == 0 and not warnedComps then
        warnedComps = true
        local okT, ty = pcall(function() return r and r:type() end)
        log("component lookup found nothing: returned %s (%s)", type(r), tostring(okT and ty))
    end
    return out
end

-- Plants play a gather sound (BP_GatherableBaseActor's DepletedSound, an AudioComponent) when
-- picked, and a burst of them drops the frame rate. Before the aura picks a plant it turns that
-- component's volume to 0 (a silent sound is culled, so it costs nothing), then puts the volume
-- back a few seconds later, so picking the same plant by hand later still sounds.
local MUTE_MS = 4000
local muted = {}        -- { comp, volume, at }
local warnedMute = false
local muteReports = 0
local audioClass
local function gatherSound(actor)
    local comp
    local okD, d = pcall(function() local c = actor.DepletedSound; c:GetFName(); return c end)
    if okD and d then comp = d end
    if not comp then
        -- A Blueprint component read as a property can come back unusable: look it up instead.
        audioClass = audioClass or StaticFindObject("/Script/Engine.AudioComponent")
        for _, c in ipairs(componentsOf(actor, audioClass)) do
            if not comp and c:GetFName():ToString() == "DepletedSound" then comp = c end
        end
    end
    return comp
end
local function muteGather(actor, t)
    local ok, err = pcall(function()
        local comp = gatherSound(actor)
        if not comp then return end
        for _, m in ipairs(muted) do
            if m.comp == comp then m.at = t; return end -- already quiet from an earlier ask
        end
        -- Take the sound off the component as well as the volume: the Blueprint may set its own
        -- volume when it plays, but with no sound there is nothing to play.
        local vol = comp.VolumeMultiplier
        local okS, sound = pcall(function() return comp.Sound end)
        comp:SetVolumeMultiplier(0)
        if okS and sound then comp.Sound = nil end
        muted[#muted + 1] = { comp = comp, volume = vol, sound = okS and sound or nil, at = t }
        if muteReports < 3 then
            muteReports = muteReports + 1
            local okN, snd = pcall(function() return sound:GetFullName() end)
            local okC, now = pcall(function() return comp.Sound and comp.Sound:IsValid() end)
            log("quieted %s's gather sound (%s), volume %g -> %g, sound still set: %s", displayName(actor),
                okN and snd or "none read", vol, comp.VolumeMultiplier, tostring(okC and now))
        end
    end)
    if not ok and not warnedMute then
        warnedMute = true
        log("can't quiet a plant's gather sound (%s)", tostring(err))
    end
end
local function restoreSounds(t, all)
    for i = #muted, 1, -1 do
        local m = muted[i]
        if all or t - m.at >= MUTE_MS then
            pcall(function()
                if not m.comp:IsValid() then return end
                if m.sound then m.comp:SetSound(m.sound) end
                m.comp:SetVolumeMultiplier(m.volume)
            end)
            table.remove(muted, i)
        end
    end
end

-- Candidate list (rebuilt every rescanEveryMs) --------------------------------

local candidates = {}   -- { actor, kind, addr }
local lastAsked = {}    -- addr -> time last requested
local tries = {}        -- addr -> requests sent so far
local prepared = {}     -- addr -> reach (cm) it was prepared for
local gaveUp = {}       -- addr -> true once maxTries is reached
local parkedUntil = {}  -- addr -> time a refused plant or crop may be asked for again
local lastRescan = -math.huge

-- Mining stalls. Without the mining tool in hand the game keeps no mining job (measured
-- 2026-12-13), so requests do nothing; during a heat wave they do nothing either. Because only
-- the nearest rock is mined, one rock that never changes used to block every other rock and
-- was asked for forever (5,600 requests on one chunk, 2026-12-18). Now: if the rock being
-- mined shows no change for mineStallMs, all mining pauses for minePauseMs, then tries again.
-- The change is read from values the aura already reads: a chunk's OreData.CurrentResourceCount,
-- a big meteorite's weak spots' CurrentMiningHealth.
local mineWatch = nil      -- { addr, value, since } for the rock being mined
local warnedProgress = false
local mineStalls = 0       -- stalls in a row, for the growing pause
local minePausedUntil = -math.huge
local function mineProgress(actor, kind)
    local ok, v = pcall(function()
        if kind == "chunk" then return actor.OreData.CurrentResourceCount end
        local sum = 0
        if not eachWeakSpot(actor, function(item) sum = sum + item.CurrentMiningHealth end) then
            return nil
        end
        return sum
    end)
    if ok and type(v) == "number" then return v end
    return nil
end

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
    -- Drone wrecks also need the player inside their InteractionWithBox (a few metres), which
    -- the reach setting doesn't change: grow the box to the aura's radius.
    if kind == "drone" then
        local ok, err = pcall(function()
            -- Reading the property directly gives an object UE4SS can't call into, so look the
            -- component up by class and name instead (never the drone's collision "Box").
            local boxClass = StaticFindObject("/Script/Engine.BoxComponent")
            local found = false
            local names = {}
            for _, comp in ipairs(componentsOf(actor, boxClass)) do
                local name = comp:GetFName():ToString()
                names[#names + 1] = name
                if name == "InteractionWithBox" then
                    comp:SetBoxExtent({ X = reach, Y = reach, Z = reach }, true)
                    found = true
                end
            end
            if not found then
                error("no InteractionWithBox component; boxes: " .. table.concat(names, ", "))
            end
        end)
        if not ok then log("can't widen a drone's interaction box: %s", tostring(err)) end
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

-- Diagnostic: log each ore class once, with whether it is ready to mine and how far it is.
local seenOreType = {}
local function noteOreType(actor, what)
    local okC, cls = pcall(function() return actor:GetClass() end)
    if not okC or not cls then return end
    local okN, name = pcall(function() return cls:GetFName():ToString() end)
    name = okN and name or "?"
    if name == "BP_QuartzOre_C" then
        -- Diagnostic: every quartz crystal once, to learn why the cave ones are skipped.
        local okA, addr = pcall(function() return actor:GetAddress() end)
        local id = "q" .. tostring(okA and addr or name)
        if not seenOreType[id] then
            seenOreType[id] = true
            local okM, m = pcall(function() return actor:IsMineableChunk() end)
            local okG, g = pcall(function() return actor.bIsPermanentlyGathered end)
            local okO, left, maxLeft, dep = pcall(function()
                local o = actor.OreData
                return o.CurrentResourceCount, o.MaxResourceCount, o.bIsDepleted
            end)
            log("quartz %s: mineable=%s gathered=%s ore=%s/%s depleted=%s", tostring(okA and addr or "?"),
                tostring(okM and m), tostring(okG and g), tostring(okO and left), tostring(okO and maxLeft), tostring(okO and dep))
        end
    end
    if seenOreType[name] then return end
    seenOreType[name] = true
    local ready = "-"
    if what == "chunk" or what == "meteor" then ready = tostring(isReady(actor, what)) end
    local extra = ""
    if what == "chunk" then
        local okM, m = pcall(function() return actor:IsMineableChunk() end)
        local okG, g = pcall(function() return actor.bIsPermanentlyGathered end)
        extra = string.format(", mineable=%s gathered=%s", tostring(okM and m), tostring(okG and g))
    end
    log("ore type seen: %s (%s), ready=%s%s", name, what, ready, extra)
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
    if cfg.collectItems then
        for _, a in ipairs(allActorsOf("CrItemPickupBase", world)) do
            if valid(a) then add(a, "item") end
        end
    end
    if cfg.collectChunks or cfg.collectQuartz then
        for _, a in ipairs(allActorsOf("CrStandaloneMeteOreChunk", world)) do
            if valid(a) then
                noteOreType(a, "chunk")
                if cfg[isQuartz(a) and "collectQuartz" or "collectChunks"] then add(a, "chunk") end
            end
        end
    end
    if cfg.collectMeteors then
        for _, a in ipairs(allActorsOf("CrMeteOreActor", world)) do
            if valid(a) then add(a, "meteor"); noteOreType(a, "meteor") end
        end
    end
    do
        -- Not collected yet: logged so we can see whether cave ore is this kind.
        for _, a in ipairs(allActorsOf("CrOreMassBaseActor", world)) do
            if valid(a) then noteOreType(a, "mass ore (not collected)") end
        end
    end
    if cfg.collectDatapads then
        for _, a in ipairs(allActorsOf("CrDatapadBase", world)) do
            if valid(a) then add(a, "datapad") end
        end
    end
    if cfg.collectAudiologs then
        for _, a in ipairs(allActorsOf("CrAudiologBase", world)) do
            if valid(a) then add(a, "audiolog") end
        end
    end
    local anyFoundable = false
    for _, rule in ipairs(FOUNDABLE_RULES) do if cfg[rule[2]] then anyFoundable = true end end
    if anyFoundable then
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
    for _, t in ipairs({ lastAsked, tries, prepared, gaveUp, parkedUntil }) do
        for addr in pairs(t) do if not alive[addr] then t[addr] = nil end end
    end
end

-- One aura pass ----------------------------------------------------------------

-- Blueprints to Story Items (0.9.0). The Recipe Station takes a blueprint only from the Story
-- Items list (owner's test, 2026-12-25), but the interact key's take-all puts it in the inventory.
-- Moving one out of a container by hand (UCrInventoryComponent::AddItemFromStorage, rva 0x76041B0)
-- does RemoveItem + USharedQuestItemsFunctionLibrary::AddItemToSharedQuestList for any
-- UCrQuestItemDataBase item instead of adding it. After the aura has emptied a container this does
-- the same for blueprints that landed in the inventory: BP_RemoveItem (UAuItemsComponent::RemoveItem,
-- which matches the slot's exact item-data object), then counts again with BP_GetItemClassAmount,
-- and files on Story Items only as many as really left the inventory (one call per item: the list
-- keeps a count). If the remove didn't take, nothing is filed and that type is left alone.
-- Only blueprint types (name ends "Blueprint_C"); key cards already reach Story Items by interact.
local blueprintTypes = nil   -- { {cls=, cdo=, name=} } quest-item blueprint classes, scanned once
local skipType = {}          -- name -> true: a remove that didn't take, never retried
local lastContainerAsk = -math.huge
local function scanBlueprintTypes()
    blueprintTypes = {}
    local questClass = StaticFindObject("/Script/Chimera.CrQuestItemDataBase")
    if not valid(questClass) then return end
    ForEachUObject(function(obj)
        local okN, full = pcall(function() return obj:GetFullName() end)
        if not okN or not full or not full:find("^BlueprintGeneratedClass ") then return end
        if not full:find("Blueprint_C$") then return end
        local okQ, cdo = pcall(function()
            local d = obj:GetCDO()
            if valid(d) and d:IsA(questClass) then return d end
        end)
        if okQ and cdo then
            blueprintTypes[#blueprintTypes + 1] = { cls = obj, cdo = cdo, name = full:match("([^%.]+)$") }
        end
    end)
end
local function fileBlueprints(pc, pawn)
    if not blueprintTypes then scanBlueprintTypes() end
    local lib = StaticFindObject("/Script/Chimera.Default__SharedQuestItemsFunctionLibrary")
    local inv = pawn.InventoryComponent
    if not valid(lib) or not valid(inv) then return end
    for _, b in ipairs(blueprintTypes) do
        if not skipType[b.name] and valid(b.cls) and valid(b.cdo) then
            local okC, n = pcall(function() return inv:BP_GetItemClassAmount(b.cls) end)
            if okC and type(n) == "number" and n > 0 then
                pcall(function() inv:BP_RemoveItem(b.cdo, n) end)
                local okA, left = pcall(function() return inv:BP_GetItemClassAmount(b.cls) end)
                local moved = (okA and type(left) == "number") and (n - left) or 0
                for _ = 1, moved do
                    pcall(function() lib:AddItemToSharedQuestList(pc, b.cls) end)
                end
                if moved <= 0 then
                    skipType[b.name] = true
                    log("couldn't move %s to Story Items; it stays in the inventory", b.name)
                end
            end
        end
    end
end

local function auraPass(pc, pawn)
    if not cfg.enabled or not pawn then return end
    local t = nowMs()
    if t - lastContainerAsk < 15000 then
        local okF, errF = pcall(fileBlueprints, pc, pawn)
        if not okF then log("blueprint filing failed: %s", tostring(errF)) ; lastContainerAsk = -math.huge end
    end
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
        local mining = c.kind == "chunk" or c.kind == "meteor"
        if mining then wait = 0 end -- mining is a request per pass
        if not gaveUp[c.addr] and not (mining and t < minePausedUntil)
            and t >= (parkedUntil[c.addr] or -math.huge)
            and valid(a) and t - (lastAsked[c.addr] or -math.huge) >= wait then
            local x, y, z = location(a)
            if x then
                local dx, dy, dz = x - px, y - py, z - pz
                local d2 = dx * dx + dy * dy + dz * dz
                if d2 <= radiusSq and isReady(a, c.kind) then
                    inRange[#inRange + 1] = { c = c, d2 = d2 }
                elseif d2 <= radiusSq and (c.kind == "plant" or c.kind == "crop") then
                    tries[c.addr] = nil -- picked: when it regrows, its count starts again
                end
            end
        end
    end
    table.sort(inRange, function(p, q) return p.d2 < q.d2 end)
    -- The game keeps one mining job at a time, so each request replaced the last and no rock
    -- got more than a moment's mining. Mine only the nearest rock until it is done.
    local focused, kept = false, {}
    for _, e in ipairs(inRange) do
        local mining = e.c.kind == "chunk" or e.c.kind == "meteor"
        if not mining or not focused then kept[#kept + 1] = e end
        if mining then focused = true end
    end
    inRange = kept

    restoreSounds(t)
    for i = 1, math.min(#inRange, cfg.maxPerCheck) do
        local c, a = inRange[i].c, inRange[i].c.actor
        prepare(a, c.kind, c.addr)
        lastAsked[c.addr] = t
        tries[c.addr] = (tries[c.addr] or 0) + 1
        local ok, err
        if c.kind == "chunk" then
            ok, err = pcall(mine, pawn, a)
        elseif c.kind == "meteor" then
            ok, err = pcall(mineWeakSpot, pawn, a)
        elseif FOUNDABLE_KINDS[c.kind] then
            -- The interact key's take-all collects; fileBlueprints moves any blueprint it put in the
            -- inventory to Story Items over the next passes.
            ok, err = pcall(function() pc:ServerStartInteractWithActor(a) end)
            lastContainerAsk = t
        else
            if c.kind == "plant" or c.kind == "crop" then muteGather(a, t) end
            ok, err = pcall(function() pc:ServerStartInteractWithActor(a) end)
        end
        if not ok then
            log("interact failed on %s: %s", displayName(a), tostring(err))
        elseif (c.kind == "chunk" or c.kind == "meteor") and tries[c.addr] % 20 ~= 1 then
            -- mining asks every pass: log the 1st, 21st, 41st... request only
        elseif cfg.logPickups then
            log("asked for %s (%s, %.1f m, try %d)", displayName(a), c.kind,
                math.sqrt(inRange[i].d2) / 100, tries[c.addr])
        end
        if ok and (c.kind == "chunk" or c.kind == "meteor") then
            local v = mineProgress(a, c.kind)
            if v == nil then
                if not warnedProgress then
                    warnedProgress = true
                    log("can't read a %s's ore left, so mining stalls aren't detected for it", c.kind)
                end
            elseif not mineWatch or mineWatch.addr ~= c.addr or v ~= mineWatch.value then
                if mineWatch and mineWatch.addr == c.addr then mineStalls = 0 end -- it moved: mining works
                mineWatch = { addr = c.addr, value = v, since = t }
            elseif t - mineWatch.since >= cfg.mineStallMs then
                -- Each stall in a row doubles the pause (1x, 2x, 4x, 8x).
                local pause = cfg.minePauseMs * (2 ^ math.min(mineStalls, 3))
                mineStalls = mineStalls + 1
                minePausedUntil = t + pause
                mineWatch = nil
                log("mining paused for %d s: %s (%s, %.1f m) hasn't changed in %d s. Is the mining tool in hand?",
                    math.floor(pause / 1000), displayName(a), c.kind, math.sqrt(inRange[i].d2) / 100,
                    math.floor(cfg.mineStallMs / 1000))
            end
        end
        if (c.kind == "plant" or c.kind == "crop") and tries[c.addr] >= cfg.maxTries then
            -- Never given up for good (they regrow, and the game says when they're picked), but
            -- one the game keeps refusing waits plantParkMs instead of being asked every 12 s.
            parkedUntil[c.addr] = t + cfg.plantParkMs
            tries[c.addr] = 0
            if cfg.logPickups then
                log("%s (%s, %.1f m) refused %d times; trying again in %d s", displayName(a), c.kind,
                    math.sqrt(inRange[i].d2) / 100, cfg.maxTries, math.floor(cfg.plantParkMs / 1000))
            end
        elseif not SELF_REPORTING[c.kind] and tries[c.addr] >= cfg.maxTries then
            gaveUp[c.addr] = true
            if cfg.logPickups then log("gave up on %s (%s) after %d tries", displayName(a), c.kind, tries[c.addr]) end
        end
    end
end

-- Aura Kill ----------------------------------------------------------------------
-- (killPass below; the damage itself is gasDamage)

local enemies = {}          -- CrAIBase actors from the last enemy scan
local lastEnemyScan = -math.huge
local lastKillHit = -math.huge
local seenEnemyClass = {}
local killReports = 0
local warnedKill = false
local killScans = 0

-- Enemies don't override AActor::TakeDamage (only buildings, pawns and foliage do), so the
-- engine's ApplyDamage reaches them and does nothing (measured: health 1.0 -> 1.0). Their
-- health is a Gameplay Ability System attribute, so the aura applies the game's own
-- set-by-caller health effect (GE_HealthInstantChangeSetByCaller) from the player's ability
-- system to the creature's, with the damage as the effect's magnitude. The effect's modifier
-- (attribute, tag) is read from its defaults the first time and logged.
local GE_PATH = "/Game/Chimera/GameplayEffects/SurvivalAttributes/Health/GE_HealthInstantChangeSetByCaller"
local gas = nil -- { class, tag, sign } once set up; false if it can't be
local function gasSetup()
    if gas ~= nil then return gas end
    gas = false
    local ok, err = pcall(function()
        local name = GE_PATH:match("([^/]+)$")
        local cls = StaticFindObject(GE_PATH .. "." .. name .. "_C")
        if not valid(cls) and LoadAsset then
            pcall(LoadAsset, GE_PATH)
            cls = StaticFindObject(GE_PATH .. "." .. name .. "_C")
        end
        if not valid(cls) then error("effect class not found") end
        local cdo = StaticFindObject(GE_PATH .. ".Default__" .. name .. "_C")
        local tag, attr = nil, "?"
        if valid(cdo) then
            local mods = cdo.Modifiers
            local okM, first = pcall(function() return mods[1] end)
            if okM and first then
                pcall(function() attr = first.Attribute.AttributeName:ToString() end)
                pcall(function() tag = first.ModifierMagnitude.SetByCallerMagnitude.DataTag.TagName:ToString() end)
            end
        end
        if not tag or tag == "" or tag == "None" then tag = "SetByCaller.Health" end
        -- A change to health itself goes down by the damage; a "Decrease" meta attribute goes up by it.
        local sign = attr:find("Decrease") and 1 or -1
        gas = { class = cls, tag = tag, sign = sign }
        log("kill aura damage effect: %s, attribute %s, tag %s", name, attr, tag)
    end)
    if not ok then log("kill aura can't set up the game's damage effect: %s", tostring(err)) end
    return gas
end

local function gasDamage(pawn, enemy, amount)
    local g = gasSetup()
    if not g then error("no damage effect") end
    local lib = StaticFindObject("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
    local target = enemy:GetAbilitySystemComponent()
    local okS, source = pcall(function() return pawn:GetAbilitySystemComponent() end)
    if not okS or not valid(source) then source = target end
    local spec = source:MakeOutgoingSpec(g.class, 1, source:MakeEffectContext())
    spec = lib:AssignTagSetByCallerMagnitude(spec, { TagName = FName(g.tag) }, g.sign * amount)
    source:BP_ApplyGameplayEffectSpecToTarget(spec, target)
end

-- The game's generic damage effect (CrGameData.DamageGameplayEffect_SetByCaller, read from
-- DefaultGameData), given the damage under SetByCaller.Damage. It runs the game's damage
-- calculation, the same one weapons go through.
local gameDmg = nil
local function softClass(obj, prop)
    local v = obj[prop]
    local okG, c = pcall(function() return v:Get() end)
    if okG and valid(c) then return c end
    -- UE4SS hands soft references over as opaque userdata: the engine's own helpers read them.
    local ksl = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if valid(ksl) then
        local okL, c2 = pcall(function() return ksl:LoadClassAsset_Blocking(v) end)
        if okL and valid(c2) then return c2 end
    end
    local path
    for _, read in ipairs({
        function() return ksl:Conv_SoftClassReferenceToString(v):ToString() end,
        function() return ksl:Conv_SoftClassReferenceToString(v) end,
        function() return v:ToString() end,
        function() return v.ObjectPath:ToString() end,
        function() return v.SoftObjectPtr.ObjectID.AssetPath.PackageName:ToString() .. "." .. v.SoftObjectPtr.ObjectID.AssetPath.AssetName:ToString() end,
        function() return v.ObjectID.AssetPath.PackageName:ToString() .. "." .. v.ObjectID.AssetPath.AssetName:ToString() end,
    }) do
        local okP, p = pcall(read)
        if okP and type(p) == "string" and p:find("/") then path = p break end
    end
    if not path then error("can't read " .. prop .. " (" .. type(v) .. ")") end
    local cls = StaticFindObject(path)
    if not valid(cls) and LoadAsset then
        pcall(LoadAsset, (path:gsub("%.[^.]*$", "")))
        cls = StaticFindObject(path)
    end
    if not valid(cls) then error("not loaded: " .. path) end
    return cls, path
end
local function gameDamage(pawn, enemy, amount)
    if gameDmg == nil then
        gameDmg = false
        log("kill aura: reading the game's damage effect")
        local gd = StaticFindObject("/Game/Chimera/DefaultGameData.DefaultGameData")
        if not valid(gd) then error("no DefaultGameData") end
        local cls, path = softClass(gd, "DamageGameplayEffect_SetByCaller")
        gameDmg = cls
        log("kill aura: game damage effect %s", tostring(path or cls:GetFullName()))
    end
    if not gameDmg then error("no game damage effect") end
    local lib = StaticFindObject("/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary")
    local target = enemy:GetAbilitySystemComponent()
    local okS, source = pcall(function() return pawn:GetAbilitySystemComponent() end)
    if not okS or not valid(source) then source = target end
    local spec = source:MakeOutgoingSpec(gameDmg, 1, source:MakeEffectContext())
    spec = lib:AssignTagSetByCallerMagnitude(spec, { TagName = FName("SetByCaller.Damage") }, amount)
    source:BP_ApplyGameplayEffectSpecToTarget(spec, target)
end

-- The AI's own hit call (AiFunctionLibrary.DealDamageToActor), used by enemies' attacks; it
-- reaches Mass enemies whose health lives in the Mass entity rather than on the actor. The
-- damage is the creature's own friendly-fire effect, so the amount is the game's, not ours.
local function aiLibDamage(pawn, enemy)
    local lib = StaticFindObject("/Script/MassAIPrototypeEnemyRuntime.Default__AiFunctionLibrary")
    if not valid(lib) then error("no AiFunctionLibrary") end
    local fx
    for _, read in ipairs({
        function() return enemy.FriendlyFireDamageEffect end,
        function() return enemy:GetDamageGameplayEffect() end,
        function() return enemy.CurrentDamageEffect end,
    }) do
        local okF, c = pcall(read)
        if okF and valid(c) then fx = c break end
    end
    if not fx then
        -- Animals have no attack effect of their own: use the game's damage effect.
        pcall(gameDamage, pawn, enemy, 0) -- loads it, harmlessly (0 damage)
        if gameDmg then fx = gameDmg end
    end
    if not fx then error("creature has no damage effect") end
    -- This build's version takes the target's type too (ECrAggroTargetType: Ai = 7).
    return lib:DealDamageToActor(pawn, enemy, 7, fx, fx, 0, 1000000, 180)
end

-- The bullet route: AiFunctionLibrary.DealDamageToEntityAtProjectileHitLocation finds the Mass
-- entities round a hit point and damages them, which is how a shot reaches an enemy whose
-- real health lives in the Mass entity. Hit point: the creature itself.
local function bulletDamage(pawn, enemy)
    local lib = StaticFindObject("/Script/MassAIPrototypeEnemyRuntime.Default__AiFunctionLibrary")
    if not valid(lib) then error("no AiFunctionLibrary") end
    local fx
    for _, read in ipairs({
        function() return enemy.FriendlyFireDamageEffect end,
        function() return enemy:GetDamageGameplayEffect() end,
        function() return enemy.CurrentDamageEffect end,
    }) do
        local okF, c = pcall(read)
        if okF and valid(c) then fx = c break end
    end
    if not fx then
        pcall(gameDamage, pawn, enemy, 0)
        if gameDmg then fx = gameDmg end
    end
    if not fx then error("no damage effect to use") end
    local x, y, z = location(enemy)
    local hit = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = x, Y = y, Z = z },
        Scale3D = { X = 1, Y = 1, Z = 1 } }
    return lib:DealDamageToEntityAtProjectileHitLocation(pawn, hit, fx, fx, 0, 300, 0)
end

-- Damage the game itself says a creature took in the last few seconds (Mass enemies only).
local function damageTaken(a)
    local ok, v = pcall(function() return a:GetDamageReceivedInTime(3.0) end)
    if ok and type(v) == "number" then return v end
    return nil
end

-- Ways to hurt a creature, tried in order. If several hits in a row leave every target's
-- health where it was, the aura moves on to the next way and says so in the log.
local KILL_WAYS = {
    { name = "game damage effect (SetByCaller.Damage)", hit = gameDamage },
    { name = "AI hit call (DealDamageToActor)", hit = function(p, e) aiLibDamage(p, e) end },
    { name = "bullet hit call (DealDamageToEntityAtProjectileHitLocation)", hit = function(p, e) bulletDamage(p, e) end },
    { name = "health effect (SetByCaller.Magnitude)", hit = function(p, e, a) gasDamage(p, e, a) end },
}
local killWay, killWayWorks, killMisses, watched = 1, false, 0, {}

local function enemyHealth(a)
    local ok, h = pcall(function() return a.BaseAttributes.CurrentHealth.CurrentValue end)
    if ok and type(h) == "number" then return h end
    return nil
end

local function killPass(pc, pawn)
    if not cfg.showKillTab or not cfg.killEnabled or not pawn then return end
    local t = nowMs()
    if t - lastKillHit < cfg.killEveryMs then return end
    lastKillHit = t
    if t - lastEnemyScan >= 1000 then
        lastEnemyScan = t
        local okW, world = pcall(function() return pc:GetWorld() end)
        if not okW or not valid(world) then return end
        enemies = allActorsOf("CrAIBase", world)
        killScans = killScans + 1
        if killScans <= 3 or killScans % 10 == 0 then
            -- Diagnostic: how many creatures the game has loaded, how near the nearest is.
            local near, nearest = 0, math.huge
            local qx, qy, qz = location(pawn)
            for _, a in ipairs(enemies) do
                local x, y, z = location(a)
                if x and qx then
                    local d = math.sqrt((x - qx) ^ 2 + (y - qy) ^ 2 + (z - qz) ^ 2) / 100
                    if d < nearest then nearest = d end
                    if d <= cfg.killMeters then near = near + 1 end
                end
            end
            log("kill aura scan %d: %d creatures loaded, %d within %d m, nearest %s", killScans, #enemies, near,
                cfg.killMeters, nearest < math.huge and string.format("%.1f m", nearest) or "none")
        end
    end
    local gs = getStatics()
    if not gs then return end
    local px, py, pz = location(pawn)
    if not px then return end
    local r = cfg.killMeters * 100
    local targets = {}
    for _, a in ipairs(enemies) do
        if valid(a) and a ~= pawn then
            local h = enemyHealth(a)
            if h == nil or h > 0 then
                local x, y, z = location(a)
                if x then
                    local dx, dy, dz = x - px, y - py, z - pz
                    local d2 = dx * dx + dy * dy + dz * dz
                    if d2 <= r * r then targets[#targets + 1] = { a = a, d2 = d2, h = h } end
                end
            end
        end
    end
    table.sort(targets, function(p, q) return p.d2 < q.d2 end)
    -- Did the last hits do anything? (health down, or the creature gone or dead)
    if not killWayWorks and next(watched) then
        local hurt = false
        for a, h0 in pairs(watched) do
            if not valid(a) then
                hurt = true
            else
                local taken = damageTaken(a)
                local h = enemyHealth(a)
                if (taken and taken > 0) or (h and h0 and h < h0) or (h and h <= 0) then hurt = true end
            end
        end
        if hurt then
            killWayWorks = true
            log("kill aura: %s works", KILL_WAYS[killWay].name)
        else
            killMisses = killMisses + 1
            if killMisses >= 4 and killWay < #KILL_WAYS then
                log("kill aura: %s did nothing; trying %s", KILL_WAYS[killWay].name, KILL_WAYS[killWay + 1].name)
                killWay, killMisses = killWay + 1, 0
            end
        end
    end
    watched = {}
    for i = 1, math.min(#targets, cfg.killMaxTargets) do
        local e = targets[i]
        local name = displayName(e.a)
        local okC, cls = pcall(function() return e.a:GetClass():GetFName():ToString() end)
        local firstOfType = okC and not seenEnemyClass[cls]
        if firstOfType then seenEnemyClass[cls] = true end
        local way = KILL_WAYS[killWay]
        local ok, err = pcall(way.hit, pawn, e.a, cfg.killDamage)
        if ok then
            watched[e.a] = e.h
            if firstOfType or killReports < 4 then
                killReports = killReports + 1
                log("kill aura hit %s (%.1f m) with %s: health %s -> %s, damage taken (3 s) %s",
                    name, math.sqrt(e.d2) / 100, way.name, tostring(e.h), tostring(enemyHealth(e.a)),
                    tostring(damageTaken(e.a)))
            end
        else
            if not warnedKill then
                warnedKill = true
                log("kill aura can't damage %s with %s: %s", name, way.name, tostring(err))
            end
            if not killWayWorks and killWay < #KILL_WAYS then
                log("kill aura: %s failed; trying %s", way.name, KILL_WAYS[killWay + 1].name)
                killWay, killMisses, warnedKill = killWay + 1, 0, false
            end
        end
    end
end

-- Panel ------------------------------------------------------------------------

-- Read the panel's widgets; apply any change at once (saved when the panel closes).
local function syncFromPanel()
    if not Panel.isOpen() then return end
    local state = Panel.read()
    local changed = false
    for k, item in pairs(PANEL_KEYS) do
        if state[k] ~= nil and state[k] ~= cfg[k] then
            cfg[k] = state[k]
            changed = true
            if not item.slider then log("%s: %s", item.label, cfg[k] and "on" or "off") end
        end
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
        log("settings saved: aura %s, range %d m; kill aura %s, %d m, %g damage", cfg.enabled and "on" or "off",
            cfg.radiusMeters, cfg.killEnabled and "on" or "off", cfg.killMeters, cfg.killDamage)
        return
    end
    local existed = Panel.exists()
    local ok, err = pcall(function()
        Panel.build("AURA FARMING", TABS, cfg, pc)
    end)
    if ok and not existed and #Panel.lookReport > 0 then
        log("panel built; game look: %s", table.concat(Panel.lookReport, ", "))
    end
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
                if pc then
                    auraPass(pc, pawn)
                    killPass(pc, pawn)
                end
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
RegisterKeyBind(Key.LEFT_ARROW, function() onGameThread(function() Panel.change(-1) end) end)
RegisterKeyBind(Key.RIGHT_ARROW, function() onGameThread(function() Panel.change(1) end) end)
RegisterKeyBind(Key.PAGE_UP, function() onGameThread(function() Panel.nextTab(-1) end) end)
RegisterKeyBind(Key.PAGE_DOWN, function() onGameThread(function() Panel.nextTab(1) end) end)

log("v%s loaded. Aura %s, range %d m; kill aura %s. %s opens the panel, Ctrl+%s turns the aura on/off.",
    VERSION, cfg.enabled and "ON" or "OFF", cfg.radiusMeters, cfg.killEnabled and "ON" or "OFF", cfg.panelKey, cfg.panelKey)
log("settings file: %s", settingsPath)
