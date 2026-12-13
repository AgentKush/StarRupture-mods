# Aura Collect — StarRupture

Walk past plants, eggs and fruit and they're collected for you. A UE4SS Lua mod for
StarRupture (tested on build CL-131596, UE 5.6).

It asks the game to interact with each thing near you, the same request your interact key
sends, so the game itself fills your inventory, plays its sounds and checks the request.
Nothing is put into your inventory behind the game's back.

## What it collects
- Plants, eggs and fruit (Hydrobulb, Polifruit, Fox Egg, Sulheart, ...), up to **25 m** away
- Items lying on the ground (normal reach for now)
- Ready crops (untested)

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
- **F7** turns the aura on and off (on when you load).
- **Ctrl+F7** reloads the settings.
- Settings are in `AuraCollect\Scripts\config.lua`: radius, what to collect, key, timings.

## Multiplayer
The 25 m reach works in single player and when you host. On someone else's server their game
keeps its own reach, so you'll need to be close.

## How it works
See [docs/GAME-FINDINGS.md](docs/GAME-FINDINGS.md) for the game classes and functions it uses,
and what was measured in game.
