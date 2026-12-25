# Safe Grenades

Thrown grenades don't hurt players; enemies still take full grenade damage. UE4SS Lua mod, nothing native,
no RPC calls. Original mod (owner's idea, 2026-12-25).

## How the game hurts players with a grenade (measured 2026-12-25)

- The thrown projectile is `BP_GrenadeProjectile_C` (`/Game/Chimera/Weapons/Grenade/Weapon/`), a Blueprint
  child of `ACrGrenadeWeaponProjectileActor`. Its C++ class has no logic of its own (Tick and BeginPlay are 5-byte
  stubs in the PDB), so the explosion lives in the Blueprint.
- When it hits a player, the game applies the gameplay effect `GE_GrenadeFriendlyDamage_C` (seen on
  `ACrPlayerControllerBase:ClientBroadcastOnPlayerHitIndicatorTriggered`, spec `Def`). Nothing else landed on the
  player from that throw.
- Its contents (probe 0.0.2): instant (DurationPolicy 0), 0 modifiers, 1 execution
  (`CrDamageCalculationExecution`), and 3 components: `AssetTagsGameplayEffectComponent`,
  `ChanceToApplyGameplayEffectComponent` (ChanceToApplyToTarget = 1.0), `TargetTagsGameplayEffectComponent`.
- The player's `UCrGemAttributeSet.FriendlyFireMultiplier` read 1/1. Its getter is called only from the attribute
  set's own constructor and change handler (call scan), so it is not what this mod uses.

## The fix

Set `ChanceToApplyToTarget.Value` on that effect's `ChanceToApplyGameplayEffectComponent` (on the class default
object) to 0. The engine checks the chance before applying, so the effect, and the damage calculation behind it,
never runs on a player. The mod sets it at load and again whenever a grenade spawns (in case the asset was unloaded
and loaded fresh).

Tested 2026-12-25 (0.1.0, single player): grenade at the player's feet did no damage; grenades still killed
enemies; no `GE_GrenadeFriendlyDamage` hit logged after the change; no errors.

## Limits

- Effects are applied on the server: in multiplayer the host must run the mod. Not tested in multiplayer.
- If an update renames the effect or removes its chance component, the mod logs that it can't find it and the
  game behaves as normal.
