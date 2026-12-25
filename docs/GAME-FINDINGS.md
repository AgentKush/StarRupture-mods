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

## Endless requests (v0.8.2, 2026-12-18)
- Measured in UE4SS.log over 23 min, player idle at base, range 150 m, mining tool NOT in hand:
  one helium chunk at 70.9 m got 5,600+ mining requests and never changed. Only the nearest rock
  is mined, so that one rock blocked the other 31. Matches the 2026-12-13 measurement that the
  game keeps no mining job without the tool.
- Eight fox eggs (`BP_Gatherable_FoxEgg_C`) at 143-148 m were refused 129+ times each, while every
  other plant that session (Hydrobulb at 52-63 m, Polifruit up to 149.5 m) was taken on the first
  ask. So distance is not the cause; why the game refuses the eggs is unknown.
- v0.8.2: if the rock being mined shows no change (`OreData.CurrentResourceCount`, or the weak
  spots' `CurrentMiningHealth`) for 30 s, all mining pauses 60 s, doubling per stall in a row up
  to 8 min. A plant or crop refused 5 times waits 2 min. Offline (mocked game, 10 min): stuck rock
  2,400 -> 484 requests; with progress, two rocks mined out with no pause.
- In game (18:16, same save): the mining tool was in hand ~4 s after the reload; the stuck chunk
  finished in ~5 s, then 20 more rocks out to 147.7 m each finished in 0.5-1 s, with no false
  pause. All eight fox eggs parked after 5 refusals. The no-tool pause itself was not observed
  (no 30 s without the tool); only the offline test covers it.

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

## Weak-spot read failure (v0.8.3, 2026-12-20)
Once, as a new area streamed in, a big meteorite's `WeakSpotsDataContainer.Items` came back as a
`TrivialObject` with no `ForEach` ("attempt to call a TrivialObject value"). Which meteor, and why, is
unknown: the old warning was logged once per kind and named no actor, so later failures were silent.
v0.8.3 reads weak spots through one guarded helper: an invalid (unloaded) meteor is skipped quietly; any
other failure skips that meteor and logs its full name, what `Items` read as and the error, once per meteor.

## Blueprints and the Story Items list (Aura Farming 0.8.4-0.8.9, 2026-12-25)

- The Recipe Station accepts a blueprint only from the Story Items page, not from the inventory (owner's test).
- `UCrInventoryComponent::PickAllFrom` (rva 0x7626820, the loot window's Take All) is the only path seen that sends items there
  (`AddItemToSharedQuestList`), but it adds every other entry with `UAuItemsComponent::AddItem` (one new slot each: nothing stacks),
  and it leaves its loop at the first entry whose `ItemData` loads as a `UCrQuestItemDataBase`, after `RemoveAll` has emptied the
  container: later entries are destroyed. Calling it natively (afnative.dll, 0.8.7) worked, and stacking broke in game. Off since 0.8.8.
- UE4SS 4.0.0 can't build `FCrMassComponentReplicationHelper` from Lua: `convert_lua_table_to_struct` reads fields after a
  class/object field from the wrong stack slot, and a single-field write of `Component` was refused too.
- UE4SS 4.0.0 crash: `GetFName()` on an object wrapper that points at nothing reads address 0x18 (UObjectBase GetFName ->
  construct_fname; symbolized with D:\Claude\scratch\ue4ss\release\zDEV\ue4ss\UE4SS.pdb). pcall can't catch it: check `IsValid()` first.
  An entry read from `GetSharedQuestItems` did this (12:13 crash).
- **What works (0.9.0, confirmed in game 2026-12-25):** the interact key's take-all collects (stacks merge), then for each
  quest-item blueprint class (name ends `Blueprint_C`, CDO IsA `UCrQuestItemDataBase`; 33 loaded) in the inventory:
  `UCrInventoryComponent:BP_RemoveItem(classCDO, n)` (UAuItemsComponent::RemoveItem matches the slot's item-data object; the CDO
  matched), recount with `BP_GetItemClassAmount`, then `Default__SharedQuestItemsFunctionLibrary:AddItemToSharedQuestList(pc, class)`
  once per item that left. The blueprint showed under Story Items. This mirrors `UCrInventoryComponent::AddItemFromStorage`
  (rva 0x76041B0), the hand move out of a container.
