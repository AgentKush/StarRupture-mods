# Game findings (StarRupture build CL-131596, UE 5.6)

Read from the game's own PDB (shipped next to the exe), 2026-12-13.

## What can be picked up
- `ACrItemPickupBase` / `ACrItemPickupGeneric` -- items lying in the world (loot drops).
  `ACrItemPickupGeneric` holds the item type (`OnRep_ItemClass`, `AddItem`).
- `ACrGatherableBaseActor` -- plants, eggs, fruit (the `BP_Gatherable_*` blueprints).
  `ACrGatherableCropActor` -- crops (`GatherCropResource`, `IsCropDepleted`).
- Enemy loot is spawned by `UCrMassEnemyLootSubsystem::SpawnLoot` (check whether it makes pickup actors).

## How the game picks something up
All of these implement `ICrInteractionInterface`: `CanInteract`, `NativeOnInteract`,
`GetInteractionRange`, `GetRequiredInteractionDuration`.
The player's E press goes `ACrPlayerControllerBase::NativeOnInputInteract` ->
server RPC `ACrPlayerControllerBase::ServerStartInteractWithActor(AActor*)`.
Calling that RPC is the same path a real key press takes, so it stays
multiplayer-safe (the server still checks `CanInteract`, probably including range).

Other routes seen: `ServerStartInteractWithInstance(UInstancedStaticMeshComponent*, uint8)`,
`ServerStartInteractWithMass(...)`.

## Measured in game (2026-12-13)
- UE4SS `FindAllOf(name)` matches the exact class only. World plants are Blueprint children
  (`BP_Gatherable_Hydrobulb_C`, ...), so list them with `GameplayStatics:GetAllActorsOfClass`
  (returns RemoteUnrealParams: call `:get()`). Plants stream in a few seconds after load.
- The server refuses requests beyond a plant's reach. `ACrGatherableBaseActor::GetInteractionRange`
  returns `bUseCustomInteractionRange ? CustomInteractionRange : -1 (default)` (actor +0x308/+0x30C).
  Setting both on the actor lets the aura collect at 25 m (v0.2.0). Only where the server is this
  process: single player or host.
- Plants with several fruit take several requests (one per fruit), so retries are normal.
- `ForEachUObject` crashed the game (access violation inside UE4SS, not catchable by pcall).
  Do not walk every object from Lua.

## Open questions
- Dropped items (`ACrItemPickupBase`) still use the default reach.
- Crops: none seen yet in this save (`CrGatherableCropActor=0`).
- Enemy drops: actors or Mass entities?
- Remote server (playing as client): the reach change does not reach the server.
