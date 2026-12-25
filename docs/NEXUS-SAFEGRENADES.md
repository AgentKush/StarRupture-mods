# Nexus Mods page: Safe Grenades

Text to paste into the Nexus Mods upload form. The description is in Nexus BBCode.

## Name
Safe Grenades

## Version
0.1.0

## Category
Gameplay

## Summary (one line, max 255 characters)
Your grenades no longer hurt you or other players. Enemies still take full grenade damage. No settings, no keys: install and throw. UE4SS Lua mod.

## File
`Release\SafeGrenades-0.1.0.zip`. File name on Nexus: **Safe Grenades**, category **Main Files**.

## Image
`Release\SafeGrenades-image-16x9.png` (1600x900, the game's grenade). Square crop: `Release\SafeGrenades-image-square.png`.

## Requirements (Nexus "Requirements" tab)
- UE4SS v4.0.0 or newer: https://github.com/UE4SS-RE/RE-UE4SS/releases

## Description (BBCode)

```
[size=5][b]Safe Grenades[/b][/size]

Throw grenades without blowing yourself up. Your grenades no longer hurt you or other players; enemies still take full grenade damage.

When a grenade hits a player, the game uses a separate damage effect from the one it uses on enemies. This mod sets that player-only effect's chance to apply to zero, so it never lands. Enemy damage, the explosion and its sound are all unchanged.

[size=4][b]Good to know[/b][/size]
[list]
[*]No settings and no keys: it works as soon as the game starts.
[*][b]Multiplayer:[/b] the game applies damage on the host, so the host needs the mod. Not yet tested in multiplayer.
[*]Nothing is saved to your save file. Remove the mod and grenades hurt players again.
[/list]

[size=4][b]Install[/b][/size]
[list=1]
[*]Install [url=https://github.com/UE4SS-RE/RE-UE4SS/releases]UE4SS[/url] v4.0.0 or newer into [i]StarRupture\Binaries\Win64[/i].
[*]Extract this mod's zip into [i]StarRupture\Binaries\Win64[/i]. It lands in [i]ue4ss\Mods\SafeGrenades[/i] and turns itself on.
[*]Start the game.
[/list]

[b]If no UE4SS mod starts at all:[/b] on this game build UE4SS can't find [i]StaticConstructObject_Internal[/i] by itself. Create [i]ue4ss\UE4SS_Signatures\StaticConstructObject.lua[/i] with:
[code]function Register()
    return "48 89 5C 24 10 48 89 74 24 18 48 89 7C 24 20 55 41 54 41 55 41 56 41 57 48 8D AC 24 10 FE FF FF 48 81 EC F0 02 00 00 48 8B 05 02 AE"
end
function OnMatchFound(MatchAddress) return MatchAddress end[/code]
The pattern is for build CL-131596; a game update can move it.

[size=4][b]Uninstall[/b][/size]
Delete [i]ue4ss\Mods\SafeGrenades[/i].

[size=4][b]Source[/b][/size]
[url=https://github.com/AgentKush/StarRupture-mods]github.com/AgentKush/StarRupture-mods[/url]

Tested on StarRupture build CL-131596 (UE 5.6).
```
