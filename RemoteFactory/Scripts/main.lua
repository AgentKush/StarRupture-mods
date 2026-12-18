--[[
RemoteFactory (working name) -- M0 probe. Players asked for a way to change a factory's settings
without walking to it (Nexus comments on Better Construction Drone and 3X Production, read
2026-12-17). This probe gathers, in one press, everything the mod needs to know. It reads and
watches only: nothing here calls a game function that changes anything.

    Ctrl+Shift+F8  Probe. Writes Mods\RemoteFactory\out\probe.txt (and the same lines to UE4SS.log):
        A. who has authority here (host / single player vs. a joined client)
        B. every machine-related function the game exposes (controller, building, crafter), with
           parameter names and types -- the menu of remote actions the mod could offer
        C. the property names and types of buildings and crafters (no values), and the scalar
           settings (numbers and booleans) of the nearest crafter
        D. every building actor the game has loaded: kind, distance, and the farthest one, to learn
           whether far-away machines exist as actors at all
        E. each building type's interaction range (CrBuildingData custom range)
        F. range/distance settings on the controller and character (numbers only)
        Then it attaches watch-only hooks, once per game start. After the press:
          1. open any machine by hand (E), change its recipe and one other setting
          2. with the window still open, walk (or fly) away from it until the window closes, or 60 s
          3. close it, then tell Claude
        The watch logs which calls the window makes, and the distance at which it closed.

Code facts used (read from the game's PDB/disassembly, 2026-12-17):
- A machine window opens on the client in ACrBuildingActorBase::NativeOnFinishedBuildingInteract
  -> ACrPlayerControllerBase::OpenBuildingUI (not reflected) -> ServerOnBuildingUIOpened (RPC).
- Closing calls ServerOnCloseUI (seen in the 2026-12-14 wide watch).
- A building's reach is UCrBuildingData bUseCustomInteractionRange/CustomInteractionRange
  (ACrBuildingActorBase::GetInteractionRange), per building TYPE, not per actor.
- Machines are addressed as FCrMassActorReplicationHelper { NetID, Actor }: Mass entities.
]]

--[[
v0.0.2 (probe 2), read from the PDB/disassembly 2026-12-17:
- ServerSetBuildingEnabled, ServerSetCraftingMultiplier, ServerToggleBuildingEnabledBuildingDisabled
  and ServerSetLogisticsPriority resolve the machine through FCrMassActorReplicationHelper::
  GetEntityHandle (from the Actor if it is valid, else from the NetID) and have no distance check.
- UCrMassActorComponent holds EntityNetID (+0xD0); whether Lua can read it is what G. measures.
- The window's machine is pc:GetCurrentInteractable() (reflected), not the nearest building.

    Ctrl+Shift+F9  Setting tests -- CHANGES THE SAVE, briefly. On one machine (the last one whose
        window you opened, else the nearest crafter), at whatever distance you stand:
          T1 ServerSetBuildingEnabled false, read, then true, read
          T2 ServerToggleBuildingEnabledBuildingDisabled twice, reading after each
          T3 ServerSetCraftingMultiplier to another value, read, then back to the original
          T4 (only if G. found a readable network ID) T1 again, sent with the network ID alone
        Every value is put back. Results go to out\tests.txt and UE4SS.log.
]]

--[[
v0.1.0 -- the first real version.
    F6  Panel: the machines loaded around your drone (or around you, when the drone isn't out),
        each with an on/off checkbox. Ticking or unticking one turns that machine on or off with
        ServerSetBuildingEnabled (proven at 47 m, 2026-12-17). Only buildings the game itself gives
        an off button (bShowDisableBuildingButton) are listed. Buildings load around the drone
        (measured 2026-12-17 22:03), so fly it to a factory and open the panel.
The probe (Ctrl+Shift+F8) and setting tests (Ctrl+Shift+F9) stay for development.
]]

local MOD = "RemoteFactory"
local VERSION = "0.3.6"

local modDir = (debug.getinfo(1, "S").source or ""):gsub("^@", ""):gsub("[\\/]Scripts[\\/][^\\/]*$", "")
local outDir = modDir .. "\\out"
os.execute('if not exist "' .. outDir .. '" mkdir "' .. outDir .. '"')

local function log(fmt, ...)
    print(string.format("[%s] " .. fmt .. "\n", MOD, ...))
end

local function valid(o) return o ~= nil and o.IsValid ~= nil and o:IsValid() end
-- UE4SS 4.0.0's GetFName() on an empty object closes the game (crash 2026-12-15, symbolized);
-- IsValid() checks first. Every name read goes through here.
local function nameOf(o) if valid(o) then return o:GetFName():ToString() end end
local function kindOf(p) return p:GetClass():GetFName():ToString() end

local SCALAR = { FloatProperty = true, DoubleProperty = true, IntProperty = true, Int64Property = true,
    BoolProperty = true, ByteProperty = true, UInt32Property = true, Int16Property = true }

-- Out file -------------------------------------------------------------------------------------
local lines
local function out(fmt, ...)
    local s = string.format(fmt, ...)
    lines[#lines + 1] = s
    log("%s", s)
end
local function save()
    local f = io.open(outDir .. "\\probe.txt", "w")
    if not f then return log("can't write %s\\probe.txt", outDir) end
    f:write(table.concat(lines, "\n"), "\n")
    f:close()
end

local function section(title, fn)
    out("")
    out("== %s", title)
    local ok, err = pcall(fn)
    if not ok then out("  (section stopped: %s)", tostring(err)) end
end

local function ctx()
    local pc = FindFirstOf("CrPlayerControllerBase")
    if not valid(pc) then return nil end
    local c = { pc = pc }
    pcall(function() c.pawn = pc.Pawn end)
    if valid(c.pawn) then
        pcall(function() c.me = c.pawn:K2_GetActorLocation() end)
        pcall(function() c.world = c.pawn:GetWorld() end)
    end
    return c
end

local function dist(a, b)
    return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2 + (a.Z - b.Z) ^ 2)
end

local function actorsOf(classPath, world)
    local cls = StaticFindObject(classPath)
    local gs = StaticFindObject("/Script/Engine.Default__GameplayStatics")
    if not valid(cls) or not valid(gs) or not valid(world) then return {} end
    local raw = {}
    gs:GetAllActorsOfClass(world, cls, raw)
    local list = {}
    for _, a in ipairs(raw) do
        local okG, obj = pcall(function() return a:get() end)
        local o = okG and obj or a
        if valid(o) then list[#list + 1] = o end
    end
    return list
end

-- B: functions ---------------------------------------------------------------------------------
local function paramText(f)
    local ps = {}
    pcall(function()
        f:ForEachProperty(function(p)
            local k = kindOf(p)
            local extra = ""
            if k == "StructProperty" then pcall(function() extra = "<" .. p:GetStruct():GetFName():ToString() .. ">" end)
            elseif k == "ObjectProperty" or k == "ClassProperty" then pcall(function() extra = "<" .. p:GetPropertyClass():GetFName():ToString() .. ">" end) end
            ps[#ps + 1] = p:GetFName():ToString() .. ":" .. k:gsub("Property$", "") .. extra
        end)
    end)
    return table.concat(ps, ", ")
end

local PC_WORDS = { "Build", "Craft", "Recipe", "Machine", "Storage", "Interact", "UI", "Priority", "Enable",
    "Toggle", "Pause", "Power", "Name", "Paste", "Copy", "Multiplier", "Item", "Rail", "Drone" }
local function wantedPC(n)
    for _, w in ipairs(PC_WORDS) do if n:find(w, 1, true) then return true end end
    return false
end

local function listFunctions(classPath, filter)
    local cls = StaticFindObject(classPath)
    if not valid(cls) then return out("  %s not found", classPath) end
    local names = {}
    cls:ForEachFunction(function(f)
        local n = f:GetFName():ToString()
        if not filter or filter(n) then names[#names + 1] = { n = n, p = paramText(f) } end
    end)
    table.sort(names, function(a, b) return a.n < b.n end)
    out("  %s: %d functions%s", classPath, #names, filter and " (machine-related names)" or "")
    for _, e in ipairs(names) do out("    %s(%s)", e.n, e.p) end
end

-- C: properties (names and types only) -----------------------------------------------------------
local function listProperties(classPath)
    local cls = StaticFindObject(classPath)
    if not valid(cls) then return out("  %s not found", classPath) end
    local ps = {}
    cls:ForEachProperty(function(p)
        local k = kindOf(p)
        local extra = ""
        if k == "StructProperty" then pcall(function() extra = " <" .. p:GetStruct():GetFName():ToString() .. ">" end)
        elseif k == "ObjectProperty" or k == "ClassProperty" or k == "SoftObjectProperty" then
            pcall(function() extra = " <" .. p:GetPropertyClass():GetFName():ToString() .. ">" end)
        elseif k == "ArrayProperty" then pcall(function() extra = " of " .. kindOf(p:GetInner()) end) end
        ps[#ps + 1] = p:GetFName():ToString() .. " : " .. k .. extra
    end)
    out("  %s: %d own properties", classPath, #ps)
    for _, s in ipairs(ps) do out("    %s", s) end
end

-- Scalar values of one object's own class chain, up to the given native class. Numbers and
-- booleans only: never objects, structs or widget values (bulk value reads crashed the game).
local function scalars(obj, stopAt)
    local cls = obj:GetClass()
    local got = {}
    while valid(cls) do
        local cname = cls:GetFName():ToString()
        cls:ForEachProperty(function(p)
            if SCALAR[kindOf(p)] then
                local pn = p:GetFName():ToString()
                local ok, v = pcall(function() return obj[pn] end)
                if ok and (type(v) == "number" or type(v) == "boolean") then
                    got[#got + 1] = string.format("%s.%s = %s", cname, pn, tostring(v))
                end
            end
        end)
        if cname == stopAt then break end
        cls = cls:GetSuperStruct()
    end
    return got
end

-- The probe ------------------------------------------------------------------------------------
local watchOn = false
local openState -- { building, name, data, since, maxD, lastBand }

local function nearestBuilding(c)
    local best, bestD
    for _, a in ipairs(actorsOf("/Script/Chimera.CrBuildingActorBase", c.world)) do
        pcall(function()
            local d = dist(a:K2_GetActorLocation(), c.me)
            if not bestD or d < bestD then best, bestD = a, d end
        end)
    end
    return best, bestD
end

local function dataName(a)
    local okD, d = pcall(function() return nameOf(a.PlacementData) end)
    return okD and d or nil
end

local lastOpened -- the machine whose window was opened last (from the watch)

local function nearestCrafter(c)
    local best, bestD
    for _, a in ipairs(actorsOf("/Script/Chimera.CrCrafter", c.world)) do
        pcall(function()
            local d = dist(a:K2_GetActorLocation(), c.me)
            if not bestD or d < bestD then best, bestD = a, d end
        end)
    end
    return best, bestD
end

-- G: the machine's network ID. UCrMassActorComponent.EntityNetID is at +0xD0 in the PDB; whether it
-- is a reflected property (readable from Lua) is unknown, so this reads by reflection only.
local function netIdOf(a)
    local comp
    pcall(function() comp = a.MassActorComponent end)
    if not valid(comp) then return nil, "no MassActorComponent" end
    local found, kind
    comp:GetClass():ForEachProperty(function(p)
        if p:GetFName():ToString() == "EntityNetID" then found, kind = true, kindOf(p) end
    end)
    if not found then return nil, "EntityNetID is not a reflected property" end
    local ok, v = pcall(function() return comp.EntityNetID end)
    if not ok or v == nil then return nil, "EntityNetID read failed: " .. tostring(v) end
    local okV, n = pcall(function() return v.Value end)
    if okV and type(n) == "number" then return n, kind end
    return nil, "EntityNetID read, but it has no numeric Value (" .. tostring(kind) .. ")"
end

-- Timers: every RemoteFactory callback runs on the GAME thread. LoopAsync / ExecuteWithDelay run their
-- callbacks on UE4SS's async thread, on the same Lua state the game thread uses; v0.3.4 crashed inside
-- the Lua VM (luaH_getshortstr on a damaged table, 2026-12-17 22:53) with its panel loop on LoopAsync
-- every 100 ms. Cause not proven; this removes that cross-thread path. Signatures read from UE4SS.dll:
-- LoopInGameThreadWithDelay(ms, fn) -> handle, ExecuteInGameThreadWithDelay(ms, fn) -> handle,
-- CancelDelayedAction(handle) -> boolean.
local function later(ms, fn)
    ExecuteInGameThreadWithDelay(ms, function()
        local ok, err = pcall(fn)
        if not ok then log("timer: %s", tostring(err)) end
    end)
end
local function every(ms, fn) -- stops when fn returns true
    local handle
    handle = LoopInGameThreadWithDelay(ms, function()
        local ok, stop = pcall(fn)
        if not ok then log("timer: %s", tostring(stop)); stop = true end
        if stop == true and handle then CancelDelayedAction(handle); handle = nil end
    end)
    return handle
end

local function watchLoop(mine)
    every(100, function()
        local done = false
        do
            local s = openState
            if s ~= mine then done = true return end -- closed, or a newer window took over
            local c = ctx()
            if not c or not c.me then return end
            local okL, p = pcall(function() return s.building:K2_GetActorLocation() end)
            if not okL or not valid(s.building) then
                log("watch: the opened machine's actor is gone (%.1f s after opening) -- it unloaded", os.clock() - s.since)
                s.building = nil
                done = true
                return
            end
            local d = dist(p, c.me) / 100
            if d > s.maxD then s.maxD = d end
            local band = math.floor(d / 5)
            if band ~= s.lastBand then
                s.lastBand = band
                log("watch: window open %.1f s, you are %.1f m from %s", os.clock() - s.since, d, s.name)
            end
            if os.clock() - s.since > 60 then
                log("watch: 60 s passed with the window open (farthest %.1f m); stopped timing", s.maxD)
                openState = nil
                done = true
            end
        end
        return done
    end)
end

local WATCH_PC = { "ServerOnBuildingUIOpened", "ServerOnSingleBuildingUIOpened", "ServerOnCloseUI",
    "ServerStopAllInteractions", "ServerStartInteractWithActor", "ServerStartBuildingInteraction",
    "ServerStopBuildingInteraction", "ServerAddItemToCraft", "ServerSetCraftingMultiplier",
    "ServerRemoveAllItemsFromCrafting" }
local WATCH_BUILDING = { "OnFinishedBuildingInteract", "OnUIOpened", "OnInteract" }

local function attachWatch()
    if watchOn then return log("watch: already on (it attaches once per game start)") end
    watchOn = true
    local seen, n = {}, 0
    local function hook(path, onFire)
        if seen[path] then return end
        seen[path] = true
        local ok = pcall(RegisterHook, path, onFire)
        if ok then n = n + 1 else log("watch: %s not attached", path) end
    end
    for _, fn in ipairs(WATCH_PC) do
        hook("/Script/Chimera.CrPlayerControllerBase:" .. fn, function()
            log("watch: %s", fn)
            if fn == "ServerOnBuildingUIOpened" or fn == "ServerOnSingleBuildingUIOpened" then
                later(50, function()
                    local c = ctx()
                    if not c or not c.me then return end
                    local b, how = nil, "GetCurrentInteractable"
                    pcall(function() b = c.pc:GetCurrentInteractable() end)
                    if not valid(b) or not b:IsA(StaticFindObject("/Script/Chimera.CrBuildingActorBase")) then
                        b, how = nearestCrafter(c), "nearest crafter (GetCurrentInteractable gave none)"
                    end
                    if not valid(b) then return log("watch: window opened, but no machine found") end
                    local d = dist(b:K2_GetActorLocation(), c.me)
                    local nm = b:GetFName():ToString()
                    lastOpened = b
                    openState = { building = b, name = nm, since = os.clock(), maxD = d / 100, lastBand = -1 }
                    log("watch: window opened on %s (%s, class %s), %.1f m away, found by %s", nm, tostring(dataName(b)),
                        b:GetClass():GetFName():ToString(), d / 100, how)
                    watchLoop(openState)
                end)
            elseif fn == "ServerOnCloseUI" and openState then
                local s = openState
                openState = nil
                log("watch: window closed after %.1f s; farthest you got while open: %.1f m (last band %d-%d m)",
                    os.clock() - s.since, s.maxD, s.lastBand * 5, s.lastBand * 5 + 5)
            end
        end)
    end
    -- Every other machine-related Server* call on the controller, skipping delegate/interface/map/
    -- set/field-path parameters (the kinds most likely to upset a native hook). Names only.
    pcall(function()
        StaticFindObject("/Script/Chimera.CrPlayerControllerBase"):ForEachFunction(function(f)
            local fn = f:GetFName():ToString()
            if not fn:find("^Server") or not wantedPC(fn) then return end
            local risky = false
            pcall(function() f:ForEachProperty(function(p)
                local k = kindOf(p)
                if k:find("Delegate", 1, true) or k == "InterfaceProperty" or k == "MapProperty"
                    or k == "SetProperty" or k == "FieldPathProperty" then risky = true end
            end) end)
            if not risky then hook("/Script/Chimera.CrPlayerControllerBase:" .. fn, function() log("watch: %s", fn) end) end
        end)
    end)
    for _, fn in ipairs(WATCH_BUILDING) do
        hook("/Script/Chimera.CrBuildingActorBase:" .. fn, function(self)
            local b = self:get()
            log("watch: %s on %s", fn, valid(b) and b:GetFName():ToString() or "?")
        end)
    end
    log("watch: %d watch-only hooks attached. Now open a machine, change its recipe and one other setting, then walk away with it open.", n)
end

local function probe()
    lines = {}
    out("%s %s probe, %s", MOD, VERSION, os.date("%Y-%m-%d %H:%M:%S"))
    local c = ctx()
    if not c or not valid(c.pawn) or not c.me then out("no player yet: load a save first"); return save() end

    section("A. Authority", function()
        local okA, a = pcall(function() return c.pawn:HasAuthority() end)
        out("  pawn HasAuthority = %s (true: this game is the server, i.e. single player or host)", okA and tostring(a) or "?")
        local okN, nm = pcall(function() return c.world:GetFullName() end)
        out("  world %s", okN and nm or "?")
    end)

    section("B. Functions", function()
        listFunctions("/Script/Chimera.CrPlayerControllerBase", wantedPC)
        listFunctions("/Script/Chimera.CrBuildingActorBase")
        listFunctions("/Script/Chimera.CrCrafter")
    end)

    section("C. Properties", function()
        listProperties("/Script/Chimera.CrBuildingActorBase")
        listProperties("/Script/Chimera.CrCrafter")
        listProperties("/Script/Chimera.CrBuildingData")
    end)

    local crafters = {}
    section("D0. Character and drone (does the load area follow the drone?)", function()
        local ch
        for _, x in ipairs(FindAllOf("CrCharacterPlayerBase") or {}) do
            if valid(x) and not x:GetFullName():find("Default__") then ch = x break end
        end
        out("  controlled pawn: %s", c.pawn:GetClass():GetFName():ToString())
        if not valid(ch) then return out("  no player character found") end
        local chPos = ch:K2_GetActorLocation()
        local okA, active = pcall(function() return ch:IsBuildingDroneActive() end)
        local drone
        pcall(function() drone = ch.BuildingDrone end)
        out("  drone active: %s", okA and tostring(active) or "?")
        local dPos
        if valid(drone) then pcall(function() dPos = drone:K2_GetActorLocation() end) end
        if dPos then out("  drone is %.1f m from the character", dist(dPos, chPos) / 100) end
        local all = actorsOf("/Script/Chimera.CrBuildingActorBase", c.world)
        local function farthest(from)
            local f = 0
            for _, a in ipairs(all) do pcall(function() local d = dist(a:K2_GetActorLocation(), from) / 100 if d < 500 and d > f then f = d end end) end
            return f
        end
        local nearCh, nearDr = 0, 0
        for _, a in ipairs(all) do
            pcall(function()
                local p = a:K2_GetActorLocation()
                if dist(p, chPos) <= 4500 then nearCh = nearCh + 1 end
                if dPos and dist(p, dPos) <= 4500 then nearDr = nearDr + 1 end
            end)
        end
        out("  buildings loaded within 45 m of the character: %d (farthest under 500 m: %.1f m)", nearCh, farthest(chPos))
        if dPos then out("  buildings loaded within 45 m of the drone: %d (farthest under 500 m: %.1f m)", nearDr, farthest(dPos)) end
    end)

    section("D. Building actors loaded (distances from the controlled pawn)", function()
        local all = actorsOf("/Script/Chimera.CrBuildingActorBase", c.world)
        local byClass, bands, far, farD = {}, {}, nil, 0
        local BANDS = { 25, 45, 75, 100, 150, 200, 300, 500 }
        for _, a in ipairs(all) do
            pcall(function()
                local d = dist(a:K2_GetActorLocation(), c.me) / 100
                local cn = a:GetClass():GetFName():ToString()
                byClass[cn] = (byClass[cn] or 0) + 1
                local b = ">500"
                for _, lim in ipairs(BANDS) do if d <= lim then b = "<=" .. lim break end end
                bands[b] = (bands[b] or 0) + 1
                if d > farD then far, farD = a, d end
                if a:IsA(StaticFindObject("/Script/Chimera.CrCrafter")) then crafters[#crafters + 1] = { a = a, d = d } end
            end)
        end
        out("  %d building actors loaded; farthest %s at %.1f m", #all, far and far:GetFName():ToString() or "-", farD)
        for _, lim in ipairs(BANDS) do out("    within %d m: %d", lim, bands["<=" .. lim] or 0) end
        out("    beyond 500 m: %d", bands[">500"] or 0)
        local cls = {}
        for k, v in pairs(byClass) do cls[#cls + 1] = string.format("%s x%d", k, v) end
        table.sort(cls)
        out("  by class: %s", table.concat(cls, ", "))
        table.sort(crafters, function(x, y) return x.d < y.d end)
        out("  %d crafters (machines with recipes):", #crafters)
        for i, e in ipairs(crafters) do
            if i > 60 then out("    ... %d more", #crafters - 60) break end
            out("    %.1f m  %s  data %s", e.d, e.a:GetFName():ToString(), tostring(dataName(e.a)))
        end
    end)

    section("C2. Nearest crafter's settings (numbers and booleans only)", function()
        local e = crafters[1]
        if not e then return out("  no crafter loaded") end
        out("  %s (%s), %.1f m away", e.a:GetFName():ToString(), tostring(dataName(e.a)), e.d)
        for _, s in ipairs(scalars(e.a, "CrBuildingActorBase")) do out("    %s", s) end
    end)

    section("E. Interaction range per building type", function()
        local keeper = FindFirstOf("CrTechnologyKeeper")
        if not valid(keeper) then return out("  no CrTechnologyKeeper") end
        local custom, plain = {}, 0
        keeper.AllBuildings:ForEach(function(_, el)
            local d = el:get()
            if not valid(d) then return end
            local okU, use = pcall(function() return d.bUseCustomInteractionRange end)
            local okR, r = pcall(function() return d.CustomInteractionRange end)
            if okU and use then custom[#custom + 1] = string.format("%s %s", nameOf(d), okR and tostring(r) or "?")
            else plain = plain + 1 end
        end)
        out("  %d building types use the default reach; %d set their own:", plain, #custom)
        table.sort(custom)
        for _, s in ipairs(custom) do out("    %s", s) end
    end)

    section("F. Range and distance settings on the controller and character", function()
        for _, pair in ipairs({ { c.pc, "PlayerController" }, { c.pawn, "Character" } }) do
            for _, s in ipairs(scalars(pair[1], pair[2])) do
                local l = s:lower()
                if l:find("range") or l:find("distance") or l:find("radius") or l:find("reach") or l:find("interact") then
                    out("    %s", s)
                end
            end
        end
    end)

    section("G. Network IDs (the route to machines without actors)", function()
        local e = crafters[1]
        local comp
        if e then pcall(function() comp = e.a.MassActorComponent end) end
        if valid(comp) then
            out("  MassActorComponent class %s", comp:GetClass():GetFName():ToString())
            local cls = comp:GetClass()
            while valid(cls) do
                local cn = cls:GetFName():ToString()
                cls:ForEachProperty(function(p) out("    %s.%s : %s", cn, p:GetFName():ToString(), kindOf(p)) end)
                if cn == "ActorComponent" then break end
                cls = cls:GetSuperStruct()
            end
        else
            out("  no crafter's MassActorComponent to read")
        end
        local st = StaticFindObject("/Script/MassReplication.MassNetworkID")
        if valid(st) then
            local fs = {}
            st:ForEachProperty(function(p) fs[#fs + 1] = p:GetFName():ToString() .. ":" .. kindOf(p) end)
            out("  struct MassNetworkID fields: %s", #fs > 0 and table.concat(fs, ", ") or "(none reflected)")
        else
            out("  struct /Script/MassReplication.MassNetworkID not found")
        end
        for i, x in ipairs(crafters) do
            if i > 10 then break end
            local id, why = netIdOf(x.a)
            out("  %s: network ID %s", x.a:GetFName():ToString(), id and tostring(id) or ("unknown (" .. tostring(why) .. ")"))
        end
    end)

    section("H. Candidate building lists (reflection only, nothing called)", function()
        listFunctions("/Script/Chimera.CrBuildingCustomNameSubsystem")
        listProperties("/Script/Chimera.CrBuildingCustomNameSubsystem")
        listFunctions("/Script/MassActors.MassActorSubsystem")
    end)

    save()
    log("probe written to %s\\probe.txt (%d lines)", outDir, #lines)
    attachWatch()
end

-- Setting tests (Ctrl+Shift+F9). Each step runs 700 ms after the last, so the game has applied
-- the change before it is read back. Every change is put back.
local testing = false
local function runTests()
    if testing then return log("tests: already running") end
    local c = ctx()
    if not c or not c.me then return log("tests: no player yet") end
    local m = valid(lastOpened) and lastOpened or nil
    local how = "the last machine whose window you opened"
    if not m then m, how = nearestCrafter(c), "the nearest crafter" end
    if not valid(m) then return log("tests: no machine loaded (open one's window first)") end
    testing = true
    local tl = {}
    local function say(fmt, ...)
        local s = string.format(fmt, ...)
        tl[#tl + 1] = s
        log("tests: %s", s)
    end
    local function finish()
        testing = false
        local f = io.open(outDir .. "\\tests.txt", "w")
        if f then f:write(table.concat(tl, "\n"), "\n") f:close() end
        log("tests: written to %s\\tests.txt", outDir)
    end
    local isCrafter = m:IsA(StaticFindObject("/Script/Chimera.CrCrafter"))
    local d = dist(m:K2_GetActorLocation(), c.me) / 100
    say("%s %s, RemoteFactory %s", os.date("%Y-%m-%d %H:%M:%S"), m:GetFName():ToString(), VERSION)
    say("machine %s (%s), %s, %.1f m from you", m:GetFName():ToString(), tostring(dataName(m)), how, d)
    local function state()
        local okD, dis = pcall(function() return m:IsBuildingDisabled() end)
        local okS, st = pcall(function() return m:GetBuildingState() end)
        local okM, mul = pcall(function() return m.RequestMultiplier end)
        return string.format("disabled=%s state=%s multiplier=%s", okD and tostring(dis) or "?",
            okS and tostring(st) or "?", (isCrafter and okM) and tostring(mul) or "-")
    end
    local function call(label, fn)
        local ok, err = pcall(fn)
        say("%s: %s", label, ok and "sent" or ("error " .. tostring(err)))
    end
    -- netIdOf returns a number only when comp.EntityNetID.Value read as a number, so the struct has
    -- a field UE4SS calls "Value" (measured 2026-12-17 21:48: the ID read, while the struct lookup by
    -- path found no fields -- that path was never confirmed). T4 relies on the read, not the lookup.
    local id, idWhy = netIdOf(m)
    local idFields = { Value = id ~= nil }
    say("network ID: %s", id and tostring(id) or ("unknown (" .. tostring(idWhy) .. ")"))
    local origMul
    pcall(function() origMul = m.RequestMultiplier end)
    local newMul = (origMul == 1) and 2 or 1
    local steps = {
        function() say("before: %s", state()) end,
        function() call("T1 ServerSetBuildingEnabled(false)", function() c.pc:ServerSetBuildingEnabled({ Actor = m }, false) end) end,
        function() say("T1 after disable: %s", state()) end,
        function() call("T1 ServerSetBuildingEnabled(true)", function() c.pc:ServerSetBuildingEnabled({ Actor = m }, true) end) end,
        function() say("T1 after enable: %s", state()) end,
        function() call("T2 ServerToggleBuildingEnabledBuildingDisabled #1", function() c.pc:ServerToggleBuildingEnabledBuildingDisabled({ Actor = m }) end) end,
        function() say("T2 after toggle 1: %s", state()) end,
        function() call("T2 ServerToggleBuildingEnabledBuildingDisabled #2", function() c.pc:ServerToggleBuildingEnabledBuildingDisabled({ Actor = m }) end) end,
        function() say("T2 after toggle 2: %s", state()) end,
        function()
            if not isCrafter or type(origMul) ~= "number" then return say("T3 skipped: not a crafter, or its multiplier can't be read") end
            call(string.format("T3 ServerSetCraftingMultiplier(%d) (was %d)", newMul, origMul),
                function() c.pc:ServerSetCraftingMultiplier({ Actor = m }, newMul) end)
        end,
        function() if isCrafter and type(origMul) == "number" then say("T3 after change: %s", state()) end end,
        function()
            if not isCrafter or type(origMul) ~= "number" then return end
            call(string.format("T3 ServerSetCraftingMultiplier(%d) (restore)", origMul),
                function() c.pc:ServerSetCraftingMultiplier({ Actor = m }, origMul) end)
        end,
        function() if isCrafter and type(origMul) == "number" then say("T3 after restore: %s", state()) end end,
        function()
            if not id then return say("T4 skipped: no readable network ID (see probe section G)") end
            if not idFields.Value then return say("T4 skipped: MassNetworkID has no reflected 'Value' field") end
            call(string.format("T4 ServerSetBuildingEnabled(false) by network ID %d only", id),
                function() c.pc:ServerSetBuildingEnabled({ NetID = { Value = id } }, false) end)
        end,
        function() if id and idFields.Value then say("T4 after disable by ID: %s", state()) end end,
        function()
            if not id or not idFields.Value then return end
            call("T4 ServerSetBuildingEnabled(true) (restore, by actor)", function() c.pc:ServerSetBuildingEnabled({ Actor = m }, true) end)
        end,
        function() if id and idFields.Value then say("T4 after restore: %s", state()) end end,
    }
    local i = 0
    local function nextStep()
        i = i + 1
        if i > #steps then return finish() end
        ExecuteInGameThread(function()
            if not valid(m) then say("machine unloaded mid-test; stopped at step %d", i) return finish() end
            local ok, err = pcall(steps[i])
            if not ok then say("step %d stopped: %s", i, tostring(err)) end
            later(700, nextStep)
        end)
    end
    nextStep()
end

-- The panel (F6) ------------------------------------------------------------------------------
local Panel = require("rfpanel")
local LIST_RADIUS = 6000 -- cm around the drone (or you); buildings load ~45 m around it
local LIST_MAX = 60

local function playerChar()
    for _, x in ipairs(FindAllOf("CrCharacterPlayerBase") or {}) do
        if valid(x) and not x:GetFullName():find("Default__") then return x end
    end
end

-- Where the list is centred: the drone if it is out, else the character.
local function centre()
    local ch = playerChar()
    if not valid(ch) then return nil end
    local chPos = ch:K2_GetActorLocation()
    local okA, active = pcall(function() return ch:IsBuildingDroneActive() end)
    if okA and active == true then
        local okD, drone = pcall(function() return ch.BuildingDrone end)
        if okD and valid(drone) then
            local okP, p = pcall(function() return drone:K2_GetActorLocation() end)
            if okP and p then return p, "your drone", dist(p, chPos) end
        end
    end
    return chPos, "you", 0
end

local nameSubsystem
local function machineLabel(m, d)
    local name
    pcall(function()
        if not valid(nameSubsystem) then nameSubsystem = FindFirstOf("CrBuildingCustomNameSubsystem") end
        local s = nameSubsystem:GetBuildingCustomName(m):ToString()
        if s ~= "" then name = s end
    end)
    if not name then
        pcall(function()
            local data = m.PlacementData
            if valid(data) then name = data.BuildingName:ToString() end
        end)
    end
    if not name or name == "" then name = dataName(m) or m:GetClass():GetFName():ToString() end
    local okD, off = pcall(function() return m:IsBuildingDisabled() end)
    local stateText = okD and (off and "off" or "on") or "?"
    return string.format("%s  -  %.0f m  -  %s", name, d / 100, stateText), okD and not off
end

-- Machines = CrCrafter actors (forge, fabricator, food processor, recycler, analyzer, item
-- printer: measured 2026-12-17). UNKNOWN whether every machine type (drills, generators, ...) is a
-- CrCrafter. bShowDisableBuildingButton is NOT a machine test: v0.1.0 used it unmeasured; probe C2
-- had already read it false on the food processor, and platforms/viewports have it true (screenshot).
local function machinesAround(c, at)
    local found = {}
    for _, a in ipairs(actorsOf("/Script/Chimera.CrCrafter", c.world)) do
        pcall(function()
            local d = dist(a:K2_GetActorLocation(), at)
            if d <= LIST_RADIUS then found[#found + 1] = { a = a, d = d } end
        end)
    end
    table.sort(found, function(x, y) return x.d < y.d end)
    return found
end

-- Native helper (native\rfnative.c -> Scripts\rfnative3.dll) ------------------------------------
-- rf_recipe(massActorComponent, playerController, craftComponent) -> status, SelectedRecipe, CurrentRecipe,
--   recipe collection, read through the game's own GetFragment<FCrCraftingFragment> / GetCraftingParams.
-- rf_unlocked(recipeOwner, recipe) -> status, unlocked: ACrCraftingRecipeOwner::IsRecipeUnlocked, the
--   check the game's own recipe window makes for every recipe it lists.
-- Both only read. A new build gets a new file name: Windows keeps a loaded DLL loaded (and locked)
-- across Ctrl+R, so the same name would keep running the old code.
local NATIVE = "rfnative3"
local native, nativeErr = {}, nil
local function nativeFn(name)
    if native[name] then return native[name] end
    if nativeErr then return nil end
    local path = package.searchpath(NATIVE, package.cpath)
    if not path then nativeErr = NATIVE .. ".dll not found on package.cpath"; return nil end
    local fn, err = package.loadlib(path, name)
    if not fn then nativeErr = "loadlib " .. name .. " failed: " .. tostring(err); return nil end
    native[name] = fn
    return fn
end

local function addrMap(className)
    local map, n = {}, 0
    for _, o in ipairs(FindAllOf(className) or {}) do
        pcall(function()
            if valid(o) and not o:GetFullName():find("Default__") then map[o:GetAddress()] = o; n = n + 1 end
        end)
    end
    return map, n
end

local recipeByAddr, collectionByAddr = nil, nil
local function recipeAt(addr)
    if not addr or addr == 0 then return nil end
    if not recipeByAddr or not recipeByAddr[addr] then
        local n
        recipeByAddr, n = addrMap("CrItemRecipeData")
        log("recipes: %d recipe assets loaded", n)
    end
    return recipeByAddr[addr]
end
local function collectionAt(addr)
    if not addr or addr <= 0 then return nil end
    if not collectionByAddr or not collectionByAddr[addr] then
        local n
        collectionByAddr, n = addrMap("CrItemRecipeCollection")
        log("recipe collections: %d loaded", n)
    end
    return collectionByAddr[addr]
end

local function recipeInfo(r)
    local name, icon
    pcall(function() name = r.DisplayText:ToString() end)
    if not name or name == "" then pcall(function() name = r:GetFName():ToString() end) end
    pcall(function() icon = r.Icon.ResourceObject end)
    return name or "?", icon
end

local function machineIcon(m)
    local icon
    pcall(function()
        local data = m.PlacementData
        if valid(data) then icon = data.Icon.ResourceObject end
    end)
    return icon
end

-- Reads a machine: { key, text, icon, selected, current, collection } (recipes as objects or nil).
local readLogged = {}
local function readMachine(c, m)
    local out = { key = "?", text = "recipe: unknown" }
    local fn = nativeFn("rf_recipe")
    if not fn then out.text = "recipe: " .. tostring(nativeErr) return out end
    local compAddr, craftAddr
    pcall(function()
        local comp = m.MassActorComponent
        if valid(comp) then compAddr = comp:GetAddress() end
    end)
    pcall(function()
        local cc = m.CraftComponent
        if valid(cc) then craftAddr = cc:GetAddress() end
    end)
    if not compAddr then out.text = "recipe: unknown (no Mass component)" return out end
    local status, sel, cur, col = fn(compAddr, c.pc:GetAddress(), craftAddr or 0)
    if status == nil then out.text = "recipe: unknown (UE4SS build changed)" return out end
    local nm = m:GetFName():ToString()
    if not readLogged[nm] then
        readLogged[nm] = true
        log("read %s: status %s, selected 0x%X, current 0x%X, collection %s", nm, tostring(status), sel or 0, cur or 0,
            col and (col > 0 and string.format("0x%X", col) or tostring(col)) or "?")
    end
    if status == -2 then out.text = "recipe: unknown (game updated)" return out end
    if status ~= 1 then out.key = "s" .. tostring(status); out.text = "recipe: unknown (read " .. tostring(status) .. ")" return out end
    out.collection = collectionAt(col)
    if sel == 0 and cur == 0 then out.key = "none"; out.text = "No recipe selected" return out end
    out.selected, out.current = recipeAt(sel), recipeAt(cur)
    local shown = out.selected or out.current
    out.key = string.format("%X/%X", sel, cur)
    if not shown then out.text = "recipe: unknown asset" return out end
    local name, icon = recipeInfo(shown)
    out.text, out.icon = name, icon
    if out.selected and out.current and out.selected ~= out.current then
        out.text = string.format("%s (running: %s)", name, (recipeInfo(out.current)))
    end
    return out
end

-- The recipes a machine can make: its collection's GetRecipes(world) (what UCrCraftingComponent::
-- GetAllowedRecipes returns), falling back to the collection's Recipes list.
local listLogged = {}
local function recipesOf(c, col)
    local list, via = {}, nil
    local ok = pcall(function()
        local res = col:GetRecipes(c.world)
        if type(res) == "table" then
            for _, r in ipairs(res) do
                local okG, o = pcall(function() return r:get() end)
                o = okG and o or r
                if valid(o) then list[#list + 1] = o end
            end
        elseif res ~= nil then
            res:ForEach(function(_, e)
                local o = e:get()
                if valid(o) then list[#list + 1] = o end
            end)
        end
    end)
    via = "GetRecipes"
    if not ok or #list == 0 then
        list, via = {}, "Recipes"
        pcall(function()
            col.Recipes:ForEach(function(_, e)
                local o = e:get()
                if valid(o) then list[#list + 1] = o end
            end)
        end)
    end
    local cn = col:GetFName():ToString()
    if not listLogged[cn] then listLogged[cn] = true; log("%s: %d recipes (via %s)", cn, #list, via) end
    return list
end

local recipeOwner
local unlockCache = {} -- recipe address -> true/false, cleared each time the panel opens
local function isUnlocked(r)
    local ra = r:GetAddress()
    if unlockCache[ra] ~= nil then return unlockCache[ra] end
    local fn = nativeFn("rf_unlocked")
    if not fn then return nil end
    if not valid(recipeOwner) then
        recipeOwner = nil
        for _, o in ipairs(FindAllOf("CrCraftingRecipeOwner") or {}) do
            if valid(o) and not o:GetFullName():find("Default__") then recipeOwner = o break end
        end
        if not recipeOwner then return nil end
    end
    local status, unlocked = fn(recipeOwner:GetAddress(), ra)
    if status ~= 1 then return nil end
    unlockCache[ra] = unlocked == 1
    return unlockCache[ra]
end

-- Lock icon: the game's own SR_Locked_icon (found by a scan of loaded textures, 2026-12-17 22:34).

local panelAt, panelLoopOn, pending = nil, false, {}
local selected, selectedKey -- the machine shown on the right, and its recipe key when last drawn
local function addrOf(o) local ok, a = pcall(function() return o:GetAddress() end) return ok and a or nil end

local function showDetail(c)
    if not valid(selected) then
        Panel.setDetail({ name = "Pick a machine on the left", recipesHeader = "" })
        return
    end
    local m = selected
    local t0 = os.clock()
    local label = machineLabel(m, panelAt and dist(m:K2_GetActorLocation(), panelAt) or 0)
    local info = readMachine(c, m)
    local t1 = os.clock()
    local n, locked, built = 0, 0, false
    if info.collection then
        local key = info.collection:GetAddress()
        local list = {}
        for _, r in ipairs(recipesOf(c, info.collection)) do
            local name, icon = recipeInfo(r)
            local un = isUnlocked(r)
            if un == false then locked = locked + 1 end
            list[#list + 1] = { recipe = r, addr = r:GetAddress(), name = name, icon = icon, locked = un == false }
        end
        local t2 = os.clock()
        n = Panel.showRecipes(key, list)
        built = (os.clock() - t2) > 0.005
    else
        Panel.showRecipes("none", {})
    end
    local t3 = os.clock()
    Panel.markCurrent(info.selected and addrOf(info.selected) or nil)
    Panel.setDetail({
        name = label, icon = machineIcon(m),
        state = "Click a recipe to set it. The machine's stored items go to your inventory (as in the game).",
        recipe = info.text, recipeIcon = info.icon,
        recipesHeader = info.collection and string.format("RECIPES  (%d, %d locked)", n, locked)
            or "RECIPES  (this machine's recipe list couldn't be read)",
    })
    selectedKey = info.key
    log("detail %s: read %.0f ms, list+locks %.0f ms, tiles %s, total %.0f ms (%d)", m:GetFName():ToString(),
        (t1 - t0) * 1000, (t3 - t1) * 1000, built and "built" or "reused", (os.clock() - t0) * 1000, n)
end
local function refreshList(c)
    local at, who, away = centre()
    if not at then return end
    panelAt = at
    local entries = {}
    for i, e in ipairs(machinesAround(c, at)) do
        if i > LIST_MAX then break end
        local label, on = machineLabel(e.a, e.d)
        local okR, info = pcall(readMachine, c, e.a)
        if not okR then info = { key = "lua", text = "recipe: unknown (" .. tostring(info) .. ")" } end
        entries[#entries + 1] = { machine = e.a, label = label, on = on, icon = machineIcon(e.a),
            recipe = info.text, recipeIcon = info.icon, recipeKey = info.key }
    end
    Panel.setMachines(entries, addrOf(selected))
    pending = {}
    Panel.setHeader(string.format("%d machines around %s%s", #entries,
        who, away > 0 and string.format(" (%.0f m from you)", away / 100) or ""))
end

local function panelTick()
    local c = ctx()
    if not c or not Panel.isOpen() then return end
    -- Power checkboxes.
    for _, ch in ipairs(Panel.powerChanged()) do
        local m = ch.row.machine
        if valid(m) and not pending[ch.row] then
            local ok, err = pcall(function() c.pc:ServerSetBuildingEnabled({ Actor = m }, ch.wanted) end)
            log("panel: %s %s: %s", ch.wanted and "turn on" or "turn off", m:GetFName():ToString(),
                ok and "sent" or tostring(err))
            pending[ch.row] = true
            local row = ch.row
            later(700, function()
                pending[row] = nil
                if not valid(row.machine) then return end
                local label, on = machineLabel(row.machine, dist(row.machine:K2_GetActorLocation(), panelAt or c.me))
                Panel.setRow(row, on, label)
            end)
        end
    end
    -- A machine picked on the left.
    local r = Panel.machineClicked()
    if r and valid(r.machine) then
        selected = r.machine
        Panel.markSelected(addrOf(selected))
        showDetail(c)
    end
    -- A recipe picked on the right (only unlocked, not-running tiles can be clicked).
    local t = Panel.recipeClicked()
    if t and valid(selected) and valid(t.recipe) then
        if isUnlocked(t.recipe) ~= true then
            log("panel: %s is locked; not set", t.name)
        else
            local m = selected
            local ok, err = pcall(function() c.pc:ServerAddItemToCraft({ Actor = m }, t.recipe, 1) end)
            log("panel: set %s on %s: %s", t.recipe:GetFName():ToString(), m:GetFName():ToString(),
                ok and "sent" or tostring(err))
            -- Re-read at 150 ms and again at 600 ms (the server may take more than one frame).
            for _, ms in ipairs({ 150, 600 }) do
                later(ms, function()
                    local c2 = ctx()
                    if c2 and Panel.isOpen() then pcall(showDetail, c2) end
                end)
            end
        end
    end
end

local function panelLoop()
    if panelLoopOn then return end
    panelLoopOn = true
    local ticks = 0
    local handle
    handle = every(100, function()
        if not Panel.isOpen() then panelLoopOn = false return true end
        ticks = ticks + 1
        do
            local ok, err = pcall(panelTick)
            if not ok then log("panel: %s", tostring(err)) end
            -- Every 3 s: rebuild the list if the drone (or you) moved more than 5 m, else re-read states.
            if ticks % 30 == 0 then
                local c = ctx()
                if not c then return end
                local at = centre()
                if at and panelAt and dist(at, panelAt) > 500 then
                    pcall(refreshList, c)
                else
                    for _, row in ipairs(Panel.rows()) do
                        if not pending[row] and valid(row.machine) and panelAt then
                            pcall(function()
                                local label, on = machineLabel(row.machine, dist(row.machine:K2_GetActorLocation(), panelAt))
                                Panel.setRow(row, on, label)
                                local info = readMachine(c, row.machine)
                                Panel.setRowRecipe(row, info.key, info.text, info.icon)
                                if selected and addrOf(row.machine) == addrOf(selected) and info.key ~= selectedKey then pcall(showDetail, c) end
                            end)
                        end
                    end
                end
            end
        end
        return false
    end)
    log("panel loop: game-thread timer %s", tostring(handle))
    if not handle then panelLoopOn = false end
end

local function togglePanel()
    local c = ctx()
    if not c then return log("panel: no player yet") end
    if Panel.isOpen() then return Panel.close(c.pc) end
    local ok, err = pcall(Panel.build, "REMOTE FACTORY",
        "F6 closes.  Click a machine to see its recipes; tick its box to turn it on, untick to turn it off.")
    if not ok then return log("panel: build failed: %s", tostring(err)) end
    if not Panel.open(c.pc) then return log("panel: not ready yet") end
    unlockCache = {}
    Panel.resetRecipes()
    pcall(function()
        local lt = StaticFindObject("/Game/Chimera/UI/CommonAssets/Textures/SR_Locked_icon.SR_Locked_icon")
        if valid(lt) then Panel.setLockTexture(lt) end
    end)
    local okR, errR = pcall(refreshList, c)
    if not okR then log("panel: list failed: %s", tostring(errR)) end
    pcall(showDetail, c)
    panelLoop()
end

RegisterKeyBind(Key.F6, function()
    ExecuteInGameThread(function()
        local ok, err = pcall(togglePanel)
        if not ok then log("panel: %s", tostring(err)) end
    end)
end)

RegisterKeyBind(Key.F9, { ModifierKey.CONTROL, ModifierKey.SHIFT }, function()
    ExecuteInGameThread(function()
        local ok, err = pcall(runTests)
        if not ok then testing = false; log("tests stopped: %s", tostring(err)) end
    end)
end)

RegisterKeyBind(Key.F8, { ModifierKey.CONTROL, ModifierKey.SHIFT }, function()
    ExecuteInGameThread(function()
        local ok, err = pcall(probe)
        if not ok then log("probe stopped: %s", tostring(err)) end
    end)
end)

log("%s %s loaded. F6 = panel. Dev keys: Ctrl+Shift+F8 probe, Ctrl+Shift+F9 setting tests.", MOD, VERSION)