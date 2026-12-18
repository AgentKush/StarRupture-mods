# RemoteFactory (working name)

Players asked for a way to change a factory's settings without walking to it (Nexus comments on
Better Construction Drone and 3X Production, read 2026-12-17; nobody answered either and no mod
does it). An original mod. AutoFactory is shelved (2026-12-17); this reuses what it proved.

## Already proven (AutoFactory, 2026-12-15)
- On the host, `pc:ServerAddItemToCraft({ Actor = machine }, recipe, 1)` sets a machine's recipe
  (machine = a `CrCrafter` actor; recipes from `CRC_<X>.Recipes`). Proven only within 15 m:
  farther is untested. Changing a recipe hands the machine's input and output items to the player
  (`AddItemToCraft` -> `PickAllFromStorage`).

## Read from the PDB/disassembly (2026-12-17)
- A machine window opens on the client: `ACrBuildingActorBase::NativeOnFinishedBuildingInteract(pc)`
  (virtual, rva 0x7494890) -> `ACrPlayerControllerBase::OpenBuildingUI` (rva 0x765BD90, not
  reflected; broadcasts `OnOpenBuildingUI`, then `ServerOnBuildingUIOpened`) -> `OnUIOpened(true)`.
  Neither native function can be called from Lua; a native helper could call the first.
- Closing sends `ServerOnCloseUI` (2026-12-14 wide watch).
- Reach is per building TYPE: `ACrBuildingActorBase::GetInteractionRange` returns
  `UCrBuildingData.CustomInteractionRange` (+0x2EC) when `bUseCustomInteractionRange` (+0x2E8), else -1.
- Machines are Mass entities: `FCrMassActorReplicationHelper` = { `NetID` (+0x8), `Actor` (+0xC) }.
- No function named like a close-on-distance check was found (`*UICloseDistance*`,
  `*CloseUIDistance*`, `*InteractionDistance*`, `*CheckDistance*`): what closes a window when you
  walk away is unknown. The probe measures it.

## Unknowns the M0 probe settles (Ctrl+Shift+F8)
1. Do far-away machines exist as actors, and to what distance?
2. Does an open window close when you walk away, and at what distance?
3. Which machine settings exist (function and property lists) and which calls the window makes.
4. Each building type's reach.

## M0 probe results (2026-12-17 21:25, owner's save, host)
- Authority: host (`HasAuthority` true).
- **Building actors exist only within ~45 m**: 93 within 25 m, 30 within 45 m, none from 45 to
  500 m, and 3 world-placed abandoned-base parts beyond 500 m. Machines farther away are Mass
  entities without actors, so `{ Actor = ... }` can't reach them; they need the NetID route and a
  way to list building entities (unknown yet).
- Only 1 crafter loaded (BP_Forge, 5.5 m; `RequestMultiplier` = 10).
- **The window closes when the player walks away** (owner, 21:26). The distance was not measured:
  the probe timed the nearest building (the platform under the player), not the opened machine.
  Fix: `pc:GetCurrentInteractable()` at open time.
- No setting change in the window fired a Server RPC (host runs them natively), as on 2026-12-14.
  `OnFinishedBuildingInteract`/`OnUIOpened`/`OnInteract` hooks never fired (Blueprint events the
  buildings don't implement).
- Remote actions the controller offers (all take a Mass helper struct, so all are candidates):
  `ServerAddItemToCraft`, `ServerRemoveAllItemsFromCrafting`, `ServerSetCraftingMultiplier`,
  `ServerSetBuildingEnabled`, `ServerToggleBuildingEnabledBuildingDisabled`,
  `ServerSetLogisticsPriority`, `ServerSetBuildingCustomName` / `ServerGetBuildingCustomName`,
  `ServerChangeStorageElectricityMultiplier`, `ServerSetBuildingInventorySlotFilter` /
  `AllSlotFilter`, `ServerSetSlotItemThreshold`, `ServerSetTransportItemForSender`,
  `ServerSetDroneLineFilter`, `ServerPickAllFromStorage`, `ServerToggleBuildingOpen`.
  Readable state on buildings: `IsBuildingDisabled`, `IsBuildingTurnedOn`, `GetBuildingState`,
  `GetBuildingPower`, `GetGridConnectionStatus`; on crafters `GetItemCraftingProgress`,
  `RequestMultiplier`.
- 13 building types have their own reach (0.8 to 1.7 m: Analyzer 80, Armory 120, CloningBed 150,
  FoodProcessor 80, ItemPrinter 80, PersonalStorage/Big 170, RecipeTable 100, Recycler 100,
  ResearchTerminal 170, SuitWorkshop 100, Teleporter 100, UpgradeStation 100); 74 use the default.

## Read from the PDB for probe 2 (2026-12-17)
- `ServerSetBuildingEnabled`, `ServerSetCraftingMultiplier`, `ServerToggleBuildingEnabledBuildingDisabled`
  and `ServerSetLogisticsPriority` (`_Implementation`) find the machine with
  `FCrMassActorReplicationHelper::GetEntityHandle`: from `Actor` when it is valid, else from `NetID`
  (`ConvertNetIDToActor`). No distance check in them or in `SetBuildingEnabled`; on authority they
  call `FCrBuildingBaseView::SetEnabled` / `ToggleEnabled` / `FCrCraftingView::SetCraftingMultiplier`.
- `FCrMassEntityReplicationHelper` = { `NetID` +0x0, `Entity` (`FCrMassPersistentEntityID`: `ID`,
  `CachedHandle`) +0x8 }; `FCrMassComponentReplicationHelper` = { `NetID`, `ComponentClass`, `Component` };
  `FCrSlotId` = { `Id` }; `FMassNetworkID` = { `Value` uint32 }.
- `UCrMassActorComponent` (a building's `MassActorComponent`) holds `EntityHandle` (+0xC8) and
  `EntityNetID` (+0xD0). Whether they are reflected is measured by probe 2.
- No building-list function found by name (`*GetAllBuildings*` only on the tech keeper's data list,
  `*BuildingRegistry*`, `*GetBuildingEntities*`, `*CrMassBuildingSubsystem*`: none). Listing machines
  beyond 45 m is still unknown.
- Probe 2 = v0.0.2: Ctrl+Shift+F8 adds G (network IDs) and H (candidate subsystems); the window watch
  uses `GetCurrentInteractable`; Ctrl+Shift+F9 runs set-and-restore tests T1-T4.

## Setting tests, first run (2026-12-17 21:48, host, after Ctrl+R; v0.0.2)
- Machine BP_Forge (BD_Forge), nearest crafter, **47.3 m** from the player. No crash.
- T1 `ServerSetBuildingEnabled({ Actor = m }, false/true)`: **works** (IsBuildingDisabled true, then false).
- T2 `ServerToggleBuildingEnabledBuildingDisabled` twice: **works** (true, then false).
- T3 `ServerSetCraftingMultiplier` 10 -> 1 -> 10: the actor's `RequestMultiplier` read 10 throughout.
  Whether the call did nothing or that property doesn't mirror the Mass value: unknown.
- T4 skipped by a wrong guard: the network ID DID read (`MassActorComponent.EntityNetID.Value`),
  but the guard also required `/Script/MassReplication.MassNetworkID` to list a `Value` field, and
  that lookup (an unconfirmed path) found none. v0.0.3 relies on the read and logs the ID.

## Setting tests, second run (2026-12-17 21:50, v0.0.3, same forge, game up the whole time)
- T1, T2 work again; T3 again reads 10 throughout (still unknown).
- **The network ID read as 0** (`MassActorComponent.EntityNetID.Value`): no real ID on this host
  (single player). T4 sent `{ NetID = { Value = 0 } }`: nothing happened (stayed enabled), no crash.
  So the ID route to unloaded machines is not available here; whether IDs are assigned in a
  multiplayer session is unknown.
- Listing and reaching machines beyond the ~45 m load range: still no route.

## Drone test (2026-12-17 22:03, v0.0.4, host)
- Drone active, 43.9 m from the character; controlled pawn stayed `BP_PlayerCharacter_C`.
- 297 building actors loaded (126 in the first probe at home). 18 within 45 m of the character,
  **222 within 45 m of the drone**; 195 sit 45-75 m from the character. So **buildings load around
  the drone**: flying it to a factory gives the mod actors to control there.
- Not yet measured: whether that holds with the drone much farther away (only 43.9 m here), and
  whether loading follows the drone or the camera.
- All 6 loaded crafters read network ID 0 (confirms the host has no IDs). `CrBuildingCustomNameSubsystem`
  has `CustomNames` (map) and `GetBuildingCustomName(BuildingActor)`: names for loaded buildings only.

## v0.1.0 (2026-12-17, deployed, not yet run in game)
- F6 panel (`rfpanel.lua`, Aura Farming's proven widget parts): machines loaded within 60 m of the
  drone (or the character when the drone isn't out), up to 60, nearest first. Only buildings with
  `bShowDisableBuildingButton` (the game's own off button). Each row: name (custom name via
  `CrBuildingCustomNameSubsystem:GetBuildingCustomName`, else `PlacementData.BuildingName`),
  distance, on/off; a checkbox turns it on/off with `ServerSetBuildingEnabled({ Actor = m }, on)`,
  re-read 0.7 s later. Every 3 s: rebuild if the drone moved over 5 m, else re-read states.
- Checked offline: both files compile (lune luau.compile); luau-lsp finds no unknown names but `io`.

## v0.1.1 in game (2026-12-17 22:09)
- v0.1.0 listed platforms/viewports: its filter (bShowDisableBuildingButton) was never measured as a
  machine test, and probe C2 had read it false on the food processor. v0.1.1 lists CrCrafter actors.
- Owner: "it worked". Log: off/on sent for BP_ItemPrinter and BP_Smelter (a smelter is a CrCrafter:
  measured). Smelter "turn off" was sent twice 1.8 s apart (22:09:30, :32): cause not yet read.
- Owner confirmed in game: "power works on and off".
- Unknown: whether non-crafter
  machines (drills, generators) exist that the list misses, renamed-machine names.

## Owner's asks 2026-12-17 22:15: open the machine remotely, show its recipe + icon ("no recipe
## selected" when empty), list every detectable machine on the map at all times. PDB findings:
- `UCrCraftingComponent` (CrCrafter.CraftComponent, size 0x110) holds no recipe: only
  `ItemsToCraft` and two native delegates (`OnSelectedRecipeChangedDelegate`, multiplier changed).
- The current recipe is read natively: `FCrCraftingView::GetCurrentRecipe` (rva 0x0779CA10, not a
  UFunction). The window's `UCrUW_CraftingStatus::GetSelectedRecipe` (UFunction, rva 0x09875580)
  reads it through a pointer at widget+0x640, virtual slot 0xA0: only while that window exists.
- Every reflected function with "Recipe" in its name (listed from the PDB) is a widget, the recipe
  data asset (`UAuItemRecipeData:GetOutputItem(s)/GetNeededResources`), the collection, exporter
  events or cheats. **None reads a machine's current recipe from the machine.**
- Window opening: `OpenBuildingUI` is not reflected (found earlier). No Lua route known.
- Machines beyond the load range are Mass entities only; no reflected lister found.
- So all three asks need native calls: a UE4SS C++ mod calling `FCrCraftingView::GetCurrentRecipe`,
  `ACrPlayerControllerBase::OpenBuildingUI` and a Mass entity query by PDB address. Unproven, and
  a native call with a wrong signature closes the game. Unread lead: `UCrUW_RecipeTable:UpdateCrafters`
  (the Recipe Table building's window may list machines).

## v0.2.0 recipe reader (2026-12-17, deployed, NOT yet run in game)
- `RemoteFactory\native\rfnative.c` -> `Scripts\rfnative.dll` (cl /W4, no warnings; export rf_recipe).
  Read-only. Builds the FCrCraftingView the game builds in ServerSetCraftingMultiplier_Implementation
  ({EntityHandle from MassActorComponent+0xC8, WorldContextObject = player controller, CachedObject 0})
  and calls `TCrBuildingView<ICrCraftingInterface>::GetFragment<FCrCraftingFragment>` (rva 0x7775470,
  first 16 bytes checked: 40 53 48 83 EC 30 83 39 00 48 8B D9 0F 84 90 00). Refuses an empty entity
  handle or null controller (GetFragment's ensure/verify). Returns SelectedRecipe (+0) and
  CurrentRecipe (+8). UE4SS Lua API RVAs as afrotate (bytes re-read 2026-12-17: unchanged).
- Lua matches the addresses to `FindAllOf("CrItemRecipeData")` and shows `DisplayText` plus
  `Icon.ResourceObject` (texture or material); "No recipe selected" when both are 0. If the two
  differ, the row shows "X (running: Y)". Logs the first read per machine.
- Unknown until run: whether FindAllOf finds every recipe asset; which of Selected/Current the game's
  window shows; whether icons are textures or materials.

## v0.2.0 in game (2026-12-17 22:24): recipe reader WORKS
- 6 machines read, status 1, no crash; 480 recipe assets matched; names + icons shown (owner's
  screenshot). Item printer: selected set, current 0. Empty machines: both 0 -> "No recipe selected".

## v0.3.0 (2026-12-17, deployed, NOT yet run): full-screen panel + recipe picker
Owner's asks: machine's own icon, full screen like the build menu, pick a new recipe, locked recipes
shown with a padlock. PDB facts used:
- `ACrPlayerControllerBase::AddItemToCraft` (rva 0x763F650, what ServerAddItemToCraft_Implementation
  calls on the host) has NO distance check: it hands the machine's stored items to the player
  (PickAllFromStorage), fires a contextual event, then AddRecipeToCraft. Lua call (proven within 15 m
  by AutoFactory): `pc:ServerAddItemToCraft({ Actor = m }, recipe, 1)`.
- The game's recipe window (FCrCraftingRecipeSelectionViewModel::UpdateRecipes) lists the machine's
  allowed recipes and asks `ACrCraftingRecipeOwner::IsRecipeUnlocked(recipe)` (rva 0x7866340; no
  asserts) for each. Allowed recipes: `UCrCraftingComponent::GetAllowedRecipes` =
  GetCraftingParams(component) (rva 0x743C6C0; const shared fragment FCrCraftingParameters, verifies
  the EntityManager) -> first field, a UCrItemRecipeCollection -> GetRecipes(world).
- rfnative3.dll: rf_recipe also returns the collection (only after GetFragment found a valid entity
  and MassActorComponent+0xD8 EntityManager is non-null); rf_unlocked calls IsRecipeUnlocked.
  New file name because Windows keeps a loaded DLL loaded and locked across Ctrl+R.
- Lua: collection address -> FindAllOf("CrItemRecipeCollection"); recipes via GetRecipes(world),
  fallback .Recipes; locked tiles dimmed, "LOCKED", not clickable; running recipe marked.
- Padlock texture: unknown. The panel logs every loaded Texture2D with "lock" in its name.
- Unknown until run: the full-screen anchors, click areas over rows/tiles, GetRecipes' return in
  UE4SS Lua, remote recipe set beyond 15 m, building Icon brush resource types.

## v0.3.0 in game (2026-12-17 22:34): recipe picker WORKS
- Recipes set remotely via the panel: item printer x3, fabricator x2; recipe lists read for
  CRC_ItemPrinter 8, CRC_Analyzer 5, CRC_FoodProcessor 41, CRC_Crafter 13, CRC_Smelter 3 (all via
  GetRecipes). Recycler's collection read 0 (no recipe list). No crash.
- Padlock: `/Game/Chimera/UI/CommonAssets/Textures/SR_Locked_icon` (lock-texture scan, 24 hits).
- Owner: "a bit of lag" when switching recipes. Cause not measured. v0.3.1 caches unlock results
  while the panel is open and logs per-step times ("detail <machine>: read / recipe list / unlock
  checks / other / tiles ms").

## v0.3.2 in game (2026-12-17 22:40): lag measured, title not moved
- Food station (41 recipes): read 0 ms, list 0 ms, unlock checks 36 ms (0 ms cached), tiles 307-334 ms.
  Item printer (8): tiles 44 ms. So ~8 ms a tile; the lag is rebuilding tiles on every refresh.
- Title/list still on the frame: Panel.place() logged nothing, so whether it ran is unknown.
- v0.3.3: one tile set per recipe list, built once per panel open and kept in a WidgetSwitcher;
  a refresh only re-marks the running tile. Class/style lookups cached. place() now logs the
  window size it measured (or why it couldn't).

## v0.3.3 in game (2026-12-17 22:46)
- Panel work is fast now: first food-station open 46 ms (tiles built), refresh after a switch 1 ms
  (reused). Still "laggy" to the owner: click sent 21.874, redraw 22.668 = the 0.7 s re-read wait
  + up to 0.25 s click polling (mod's own delay, not game cost).
- place() never logged: it returned "no size yet" every tick (cached geometry size unusable; raw
  value not logged). v0.3.4: logs the raw read and falls back to fixed padding 144/72 after ~2 s;
  clicks polled every 100 ms; re-read 150 ms and 600 ms after a recipe set.

## v0.3.4 in game (2026-12-17 22:50): layout + speed confirmed by the owner
- place(): cached geometry read `table X=0.0 Y=0.0` every try; the fixed fallback 144/72 padding
  is what fixed the title ("titel is good now"). v0.3.5 uses 144/72/64/60 from the start and drops
  the measuring code.
- Re-reads after a recipe set land 65-225 ms after the click; panel work 0-1 ms ("feels much better").
- Recipe sets confirmed: smelter (Calcium Block, Titanium Bar), fabricator (Calcite Sheets, Wolfram Wire).

## Crash 2026-12-17 22:53:25 (v0.3.4 running; 0.3.5 never loaded)
- Dump: `%LOCALAPPDATA%\StarRupture\Saved\Crashes\UECC-Windows-ABAB53E744340202293BC9903FC0513A_0002`.
  EXCEPTION_ACCESS_VIOLATION reading 0x1D189A6A091. Stack: FEngineLoop::Tick -> UE4SS engine-tick hook ->
  UE4SS mod callback dispatch -> LuaMadeSimple::Lua::call_function -> Lua VM (nested calls, 4 levels) ->
  crash. No game code and no rfnative3 frame on the stack.
- Crashing function identified by its instructions as Lua 5.4 `luaH_getshortstr` (lsizenode +0x0B,
  hash +0x0C, node +0x18, 24-byte nodes, key_tt == 0x44 short string, gnext +0x0C, returns absentkey):
  a string-key lookup in a table whose hash-part pointer leads to unmapped memory.
- UNKNOWN: which mod's Lua state (AuraFarming, RemoteFactory and another Lua mod are loaded; the stack
  holds no mod name) and why the table is bad. Last RemoteFactory log line 22:51:20 (2 min before);
  AuraFarming logged at 22:53:22. The backup UE4SS.pdb does not match the installed UE4SS.dll.
  To settle it: the PDB for the installed UE4SS build, or a repro with one mod loaded at a time.

- Owner: the panel was probably open, game tabbed out. So RemoteFactory's LoopAsync(100) panel loop
  was likely running (v0.3.4 raised it from 250 ms). Cause still unproven.
- v0.3.6: no RemoteFactory callback runs off the game thread. LoopAsync/ExecuteWithDelay replaced by
  LoopInGameThreadWithDelay / ExecuteInGameThreadWithDelay / CancelDelayedAction (signatures read from
  the installed UE4SS.dll's overload messages). Logs "panel loop: game-thread timer <handle>".
  AuraFarming still uses LoopAsync -> ExecuteInGameThread (not changed).

## Plan after the probe
- If windows stay open at any distance: open the game's own window from anywhere (native helper
  calling `NativeOnFinishedBuildingInteract`), so every setting works with the game's own UI.
- If not: our own panel (like Aura Farming's) listing machines and setting what the measured
  calls allow, starting with the proven recipe call.
- Multiplayer: everything above is proven on the host only. A joined client is unknown.
