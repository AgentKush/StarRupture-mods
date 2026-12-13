# Aura Collect — StarRupture

Walk past loot and it's collected for you: plants, monster drops, intel, chests and more, from
as near or as far as you set. A UE4SS Lua mod for StarRupture (tested on build CL-131596, UE 5.6).

It asks the game to interact with each thing near you, the same request your interact key
sends, so the game itself fills your inventory, plays its sounds and checks the request.
Nothing is put into your inventory behind the game's back.

## What it collects
Each group can be switched on or off in the panel.

| Group | What | Tested |
|---|---|---|
| Plants, eggs and fruit | Hydrobulb, Polifruit, Fox Egg, Sulheart, ... | ✅ |
| Crops | farmed crops when ready | not yet |
| Items and ore on the floor | monster drops, your death bag, items on the ground, meteorite chunks (mined for you) | monster drops ✅, the rest not yet |
| Intel | datapads and audio logs you haven't read, reputation tokens | ✅ |
| Crashed drones | drones out in the world | not yet |
| Chests, rubble, wrecked buildings | world chests, abandoned storage, rubble piles, destroyed machines | chests ✅, the rest not yet |
| Dead bodies | bodies with loot (off by default) | ✅ |

Chests, drones and bodies are emptied straight into your inventory with no loot window. Only
world containers are touched: storage and machines you build are a different class and are
never included, and items you drop yourself are left where you drop them.

Nearest things go first, up to 8 every quarter second.

## Requirements
- [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS/releases) **v4.0.0** or newer, installed into
  `StarRupture\Binaries\Win64`.
- On this game build UE4SS can't decide where `StaticConstructObject_Internal` is and stalls
  before starting Lua mods. If no mod starts, put this in
  `ue4ss\UE4SS_Signatures\StaticConstructObject.lua` (the name matters):

  ```lua
  function Register()
      return "48 89 5C 24 10 48 89 74 24 18 48 89 7C 24 20 55 41 54 41 55 41 56 41 57 48 8D AC 24 10 FE FF FF 48 81 EC F0 02 00 00 48 8B 05 02 AE"
  end
  function OnMatchFound(MatchAddress) return MatchAddress end
  ```

  The pattern is for build CL-131596; a game update can move it.

## Install
Copy the `AuraCollect` folder into `StarRupture\Binaries\Win64\ue4ss\Mods\`. It turns itself
on (`enabled.txt`). Or run `Tools\Deploy.ps1` (pass `-Game "<your StarRupture folder>"` if it
isn't in `E:\SteamLibrary\steamapps\common\StarRupture`).

## Use
- **F7** opens the panel: a checkbox per group, **Aura on**, and a range slider from 2 m to
  150 m. Click with the mouse, or use the arrow keys (up/down to pick, left/right to change).
  F7 again closes it and saves your choices to `AuraCollect\settings.txt`.
- **Ctrl+F7** turns the aura on and off without opening the panel.
- Defaults and timings are in `AuraCollect\Scripts\config.lua`; `settings.txt` wins over it
  (delete it to go back to the defaults).

The game only loads things within a certain distance of you, so a very large range may
collect no more than a moderate one.

## Multiplayer
The long reach works in single player and when you host. On someone else's server their game
keeps its own reach, so you'll need to be close.

## How it works
See [docs/GAME-FINDINGS.md](docs/GAME-FINDINGS.md) for the game classes and functions it uses,
and what was measured in game.
