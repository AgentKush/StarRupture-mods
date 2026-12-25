-- Safe Grenades (working name): thrown grenades don't hurt players.
--
-- How it works (measured 2026-12-25, see docs\SAFEGRENADES.md):
--   When a grenade (BP_GrenadeProjectile_C) hits a PLAYER, the game applies the gameplay effect
--   GE_GrenadeFriendlyDamage (one execution, CrDamageCalculationExecution). That effect carries the engine's
--   ChanceToApplyGameplayEffectComponent. This mod sets that component's ChanceToApplyToTarget to 0, so the
--   effect never lands on a player. Enemies take a different effect and are untouched.
--   Nothing native, no RPC calls: one number in the effect's data, set again whenever a grenade spawns
--   (in case the asset was unloaded and loaded fresh).
--   The game applies effects on the server, so in multiplayer the HOST needs the mod.
--
-- Output goes to UE4SS.log, lines starting [SafeGrenades].

local MOD = "SafeGrenades"
local VERSION = "0.1.0"

-- Debug: log every grenade effect that reaches a player (used to prove the fix, 2026-12-25).
local LOG_GRENADE_HITS = false

local GE_PATH = "/Game/Chimera/Weapons/Grenade/Weapon/GE_GrenadeFriendlyDamage.Default__GE_GrenadeFriendlyDamage_C"
local CHANCE_COMPONENT = "ChanceToApplyGameplayEffectComponent"

local function log(fmt, ...)
    print(string.format("[%s] " .. fmt .. "\n", MOD, ...))
end

local function valid(o)
    local ok, r = pcall(function() return o ~= nil and o:IsValid() end)
    return ok and r
end

-- IsValid first: GetFName/GetFullName on an empty wrapper crashes UE4SS 4.0.0.
local function nameOf(o)
    if not valid(o) then return "<none>" end
    local ok, n = pcall(function() return o:GetFullName() end)
    return ok and n or "<unreadable>"
end

local function field(s, name)
    if s == nil then return nil end
    local ok, v = pcall(function() return s[name] end)
    if ok then return v end
    return nil
end

-- The effect's ChanceToApply component, or nil (effect not loaded yet, or not shaped as measured).
local function chanceComponent()
    local ge = StaticFindObject(GE_PATH)
    if not valid(ge) then return nil end
    local found = nil
    pcall(function()
        ge.GEComponents:ForEach(function(_, elem)
            local c = elem:get()
            if found == nil and valid(c) and nameOf(c):find(CHANCE_COMPONENT, 1, true) then found = c end
        end)
    end)
    return found
end

local warnedMissing = false

-- Make sure the effect can't apply. Returns true when the chance is 0 afterwards.
local function makeSafe(reason)
    local c = chanceComponent()
    if c == nil then
        if reason ~= "load" and not warnedMissing then
            warnedMissing = true
            log("can't find %s on %s; grenades will hurt players as normal", CHANCE_COMPONENT, GE_PATH)
        end
        return false
    end
    local chance = field(c, "ChanceToApplyToTarget")
    local before = field(chance, "Value")
    if before == 0 then return true end
    local ok, err = pcall(function() c.ChanceToApplyToTarget.Value = 0.0 end)
    local after = field(field(c, "ChanceToApplyToTarget"), "Value")
    if ok and after == 0 then
        log("grenade damage to players turned off (chance %s -> 0, %s)", tostring(before), reason)
        return true
    end
    log("couldn't change the grenade effect (%s): %s", tostring(after), tostring(err))
    return false
end

-- A grenade spawning means its effect is loaded: check the setting before it can explode.
local ok, err = pcall(NotifyOnNewObject, "/Script/Chimera.CrGrenadeWeaponProjectileActor", function()
    local okm, errm = pcall(makeSafe, "grenade thrown")
    if not okm then log("error: %s", tostring(errm)) end
end)
if not ok then log("can't watch grenades: %s", tostring(err)) end

ExecuteInGameThread(function() pcall(makeSafe, "load") end)

if LOG_GRENADE_HITS then
    pcall(RegisterHook, "/Script/Chimera.CrPlayerControllerBase:ClientBroadcastOnPlayerHitIndicatorTriggered",
        function(self, spec)
            pcall(function()
                local def = field(spec:get(), "Def")
                local n = nameOf(def)
                if n:find("Grenade", 1, true) then log("TEST: player hit by %s", n) end
            end)
        end)
end

log("v%s loaded. Thrown grenades won't hurt players.", VERSION)
