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

## Foundables: chests, drones, bodies, monster drops (v0.3.x)
- World loot containers derive from `ACrStorageAsBuilding` (Blueprint base
  `/Game/Chimera/Items/Foundable/BP_Foundable_Base`). They are Mass entities that get an actor
  when you are near. Sorted by Blueprint path: `Items/Foundable/Lootbox|PersonalStorage|
  RubblePile|Buildings|Machines|Drone|DeadBody|CorpoReputationTokens`. Monster drops are
  `.../Loot/BP_*_Foundable_Loot` and `/MassEnemyAI/Loot/BP_Foundable_Enemy_Loot_Base`.
  Player-built storage is not in this family; `BP_InventoryDropItem` (things you drop) is, and is skipped.
- `ACrStorageAsBuilding` has `bUseCustomInteractionRange`/`CustomInteractionRange` (+0x2DA/+0x2DC,
  read by its `GetInteractionRange`) and `AutomaticallyTakeAllItemsWithoutUI` (+0x2D9). Setting all
  three, then `ServerStartInteractWithActor`, empties the container into the player's inventory with
  no window. Measured: monster drops at 5-12 m first try; chests and bodies emptied (user, 2026-12-13).
- `CanInteract` refuses an empty container (`UCrBuildingItemStorageComponent::GetItemNum`, native
  only, so Lua can't check first): the aura stops after `maxTries` refusals.
- Datapads (`ACrDatapadBase`, skip when `WereAllNotesRead()`) and audio logs (`ACrAudiologBase`,
  skip when `bWasPlayed`) have the same custom reach; collecting them worked (user, 2026-12-13).
- Meteorite chunks (`ACrStandaloneMeteOreChunk`, an `ACrOreActor`) are mined, not interacted with.
  The aura calls the pawn's `GetMiningComponent():BP_MineResourceRequestForActor(actor, false, None)`
  each pass until `bIsPermanentlyGathered` (v0.3.1). Works (user, 2026-12-13), but not while a heat
  wave is on: chunks near the player took 140+ requests during the wave and mined once it ended.
  `IsMineableChunk()` still reads true during the wave, so the aura can't tell in advance.
- Big meteorites (`ACrMeteOreActor`, `BP_Small/Medium/TipMeteOre`) give ore through weak spots:
  `WeakSpotsDataContainer.Items[]` (`FCrWeakSpotRuntimeData`: `Name` = socket, `CurrentMiningHealth`).
  The aura asks `BP_MineResourceRequestForActor(actor, true, spotName)` for a spot with health left
  (v0.3.2). Items read fine from Lua; whether the ore arrives is not yet confirmed.
- Ignatium is the heat-wave drop: `BP_FireWaveMeteOreChunk` (a standalone chunk), mined like the others.

## Panel
- UMG `UserWidget` is abstract (class flags 0x00a810a1): `StaticConstructObject` on it is a fatal
  assert. `/Script/CommonUI.CommonUserWidget` (0x00a810a0) is concrete. Flags read from
  `Z_Construct_UClass_<Name>_Statics::ClassParams` (+0x34) with cdb; bit 0x1 = abstract.
- UE4SS Lua can't bind widget delegates, so the panel's CheckBoxes and Slider are polled.
  `bShowMouseCursor` + `SetInputMode_GameAndUIEx` gives a working mouse (measured).

## Open questions
- Crops: none seen yet in this save.
- Drones and big meteorites' ore: unconfirmed. Rubble, wrecked buildings, chunks and Ignatium work.
- Remote server (playing as client): the reach change does not reach the server.
