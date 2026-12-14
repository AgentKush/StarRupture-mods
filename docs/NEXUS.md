# Nexus Mods page

Text to paste into the Nexus Mods upload form. The description is in Nexus BBCode.

## Name
Aura Farming

## Version
0.8.1

## Category
Gameplay (or Utilities)

## Summary (one line, max 255 characters)
Walk past loot and it's collected for you: plants, monster drops, intel, chests, wrecks, drones and more, from as near or as far as you set. In-game settings panel (F7). UE4SS Lua mod.

## File
`Release\AuraFarming-0.8.1.zip` (built by `Tools\Package.ps1`). File name on Nexus: **Aura Farming**, category **Main Files**.

## Requirements (Nexus "Requirements" tab)
- UE4SS v4.0.0 or newer: https://github.com/UE4SS-RE/RE-UE4SS/releases

## Description (BBCode)

```
[size=5][b]Aura Farming[/b][/size]

Walk past loot and it's collected for you: plants, monster drops, intel, chests and more, from as near or as far as you set.

It asks the game to interact with each thing near you, the same request your interact key sends, so the game itself fills your inventory, plays its sounds and checks the request. Nothing is put into your inventory behind the game's back.

[size=4][b]What it collects[/b][/size]
Each group can be switched on or off in the panel.
[list]
[*][b]Plants, eggs and fruit[/b] — Hydrobulb, Polifruit, Fox Egg, Sulheart, ...
[*][b]Crops[/b] — farmed crops when ready
[*][b]Loot[/b] — monster drops, items on the ground, your death bag
[*][b]Mining[/b] — meteorite chunks, Ignatium, quartz and big meteorites, mined for you ([b]mining tool in hand[/b])
[*][b]Intel[/b] — datapads and audio logs you haven't read, reputation tokens
[*][b]Containers[/b] — world chests, abandoned storage, rubble piles, wrecked buildings and machines, crashed drones, dead bodies
[/list]
Chests, drones and bodies are emptied straight into your inventory with no loot window. Only world containers are touched: storage and machines you build are never included, and items you drop yourself are left where you drop them.

[size=4][b]Settings panel[/b][/size]
[list]
[*][b]F7[/b] opens the panel: the aura switch, a range slider (2 m to 150 m) and a checkbox per group. Click with the mouse, or use the keys: up/down pick a row, left/right change it.
[*][b]Ctrl+F7[/b] turns the aura on and off without opening the panel.
[*]Your choices are saved to [i]ue4ss\Mods\AuraFarming\settings.txt[/i].
[/list]

[size=4][b]Good to know[/b][/size]
[list]
[*][b]Range:[/b] the game only loads things within a certain distance of you. Plants load out to about 140 m; chests, rubble, wrecks, drones and bodies only within about 45 m, so those are collected from no further.
[*][b]Mining[/b] only works with the mining tool in hand: the game takes the mining strength from what you hold.
[*]Meteorites can't be mined during a heat wave; the aura picks them up once it ends.
[*][b]Multiplayer:[/b] the long reach works in single player and when you host. On someone else's server their game keeps its own reach.
[/list]

[size=4][b]Install[/b][/size]
[list=1]
[*]Install [url=https://github.com/UE4SS-RE/RE-UE4SS/releases]UE4SS[/url] v4.0.0 or newer into [i]StarRupture\Binaries\Win64[/i].
[*]Extract this mod's zip into [i]StarRupture\Binaries\Win64[/i]. It lands in [i]ue4ss\Mods\AuraFarming[/i] and turns itself on.
[*]Start the game and press F7.
[/list]

[b]If no UE4SS mod starts at all:[/b] on this game build UE4SS can't find [i]StaticConstructObject_Internal[/i] by itself. Create [i]ue4ss\UE4SS_Signatures\StaticConstructObject.lua[/i] with:
[code]function Register()
    return "48 89 5C 24 10 48 89 74 24 18 48 89 7C 24 20 55 41 54 41 55 41 56 41 57 48 8D AC 24 10 FE FF FF 48 81 EC F0 02 00 00 48 8B 05 02 AE"
end
function OnMatchFound(MatchAddress) return MatchAddress end[/code]
The pattern is for build CL-131596; a game update can move it.

[size=4][b]Using AlienX's Mod Loader too[/b][/size]
UE4SS and [url=https://www.nexusmods.com/starrupture/mods/89]AlienX's Mod Loader[/url] both start through their own [i]dwmapi.dll[/i], so only one of them can sit in [i]Binaries\Win64[/i]. The Mod Loader can start UE4SS for you:
[list=1]
[*]Keep the Mod Loader's [i]dwmapi.dll[/i]. Don't copy UE4SS's [i]dwmapi.dll[/i] over it.
[*]Put UE4SS's [i]ue4ss[/i] folder in [i]StarRupture\Binaries\Win64[/i] as normal, with this mod in [i]ue4ss\Mods\AuraFarming[/i].
[*]Open [i]Binaries\Win64\ModLoader\modloader.ini[/i] and under [i][UE4SS][/i] set [i]Enabled=1[/i] ([i]Path=ue4ss\ue4ss.dll[/i] is the default).
[*]Start the game. The Mod Loader starts UE4SS once the engine is up.
[/list]
With the Mod Loader, don't open the F7 panel: UE4SS 4.0.0 misreads the Mod Loader's hooks and closes the game the first time a mod makes text ([url=https://github.com/UE4SS-RE/RE-UE4SS/issues/1511]UE4SS issue #1511[/url]). The aura itself works. Set your options in [i]ue4ss\Mods\AuraFarming\Scripts\config.lua[/i] instead (it only applies while there is no [i]settings.txt[/i], so delete that if the panel wrote one), and use Ctrl+F7 to turn the aura on and off. UE4SS has fixed this for its next release.

[size=4][b]Uninstall[/b][/size]
Delete [i]ue4ss\Mods\AuraFarming[/i].

[size=4][b]Source[/b][/size]
[url=https://github.com/AgentKush/StarRupture-mods]github.com/AgentKush/StarRupture-mods[/url]

Tested on StarRupture build CL-131596 (UE 5.6).
```

## Screenshots to upload
- The F7 panel, Collect tab.
- A before/after of an area being cleared, if you have one.
