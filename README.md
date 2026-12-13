# Aura Farming — StarRupture

Walk past loot and it's collected for you: plants, monster drops, intel, chests and more, from
as near or as far as you set. A kill aura is in development. A UE4SS
Lua mod for StarRupture (tested on build CL-131596, UE 5.6). Formerly called Aura Collect.

Download: [Nexus Mods](https://www.nexusmods.com/starrupture/mods/166).

It asks the game to interact with each thing near you, the same request your interact key
sends, so the game itself fills your inventory, plays its sounds and checks the request.
Nothing is put into your inventory behind the game's back.

## What it collects
Each group can be switched on or off in the panel.

| Group | What | Tested |
|---|---|---|
| Plants, eggs and fruit | Hydrobulb, Polifruit, Fox Egg, Sulheart, ... | ✅ |
| Crops | farmed crops when ready | not yet |
| Items and ore on the floor | monster drops, your death bag, items on the ground, meteorite chunks, Ignatium and quartz (mined for you), big meteorites (their weak spots mined for you) | monster drops, items on the ground, chunks, Ignatium ✅; death bag and big meteorites not yet |
| Intel | datapads and audio logs you haven't read, reputation tokens | ✅ |
| Crashed drones | drones out in the world | ✅ |
| Chests, rubble, wrecked buildings | world chests, abandoned storage, rubble piles, destroyed machines | ✅ |
| Dead bodies | bodies with loot (off by default) | ✅ |

Chests, drones and bodies are emptied straight into your inventory with no loot window. Only
world containers are touched: storage and machines you build are a different class and are
never included, and items you drop yourself are left where you drop them.

Nearest things go first, up to 8 every quarter second.

Mining only works with the **mining tool in hand**: the game takes the mining strength from
what you hold, and ignores mining from anything else.

## Aura Kill (in development: doesn't hurt creatures yet)
The **Aura Kill** tab is hidden until it works; set `showKillTab = true` in `config.lua` to show it
(the second icon in the window's left edge). It switches on a kill
aura (off by default) for creatures inside its range (2 m to 60 m), nearest first, every half
second. It finds them, but none of the ways tried so far has hurt one: the engine's ordinary
damage call, the game's health and damage effects, and its AI hit call. These creatures keep
their real health outside the character the mod can reach. The current version tries the
game's own ways in turn, judges each by the damage the game says the creature took, and logs
which works. What they drop is picked up by the Collect tab's **Monster drops**.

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
The Nexus download unzips into `StarRupture\Binaries\Win64` (it lands in `ue4ss\Mods\AuraFarming`).
`Tools\Package.ps1` builds that zip into `Release\`.

Copy the `AuraFarming` folder into `StarRupture\Binaries\Win64\ue4ss\Mods\`. It turns itself
on (`enabled.txt`). Or run `Tools\Deploy.ps1` (pass `-Game "<your StarRupture folder>"` if it
isn't in `E:\SteamLibrary\steamapps\common\StarRupture`).

## Use
- **F7** opens the panel: **Aura on**, a range slider from 2 m to 150 m and a checkbox per
  group. (With `showKillTab` on, a second tab holds the kill aura's switch, range and damage.)
  Click with the mouse, or use the keys: PgUp/PgDn switch tabs, up/down pick a row,
  left/right change it. F7 again closes it and saves your choices to `AuraFarming\settings.txt`.
- **Ctrl+F7** turns the collect aura on and off without opening the panel.
- Defaults and timings are in `AuraFarming\Scripts\config.lua`; `settings.txt` wins over it
  (delete it to go back to the defaults).

Meteorites can't be mined while a heat wave is on; the aura picks them up once it ends.

The game only loads things within a certain distance of you, so a very large range may
collect no more than a moderate one. Measured: plants load out to about 140 m; chests, rubble,
wrecks, drones and bodies only within about 45 m, so those are collected from no further.

## Multiplayer
The long reach works in single player and when you host. On someone else's server their game
keeps its own reach, so you'll need to be close.

## How it works
See [docs/GAME-FINDINGS.md](docs/GAME-FINDINGS.md) for the game classes and functions it uses,
and what was measured in game.
