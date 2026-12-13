-- Aura Collect defaults. The in-game panel (F7) changes these and remembers your choices in
-- ..\settings.txt, which wins over this file. Delete settings.txt to go back to these.
return {
    -- Start switched on when the game loads.
    enabledAtStart = true,

    -- F7 opens the panel; Ctrl+F7 turns the aura on and off. Any name from UE4SS's Key table.
    panelKey = "F7",

    -- How far the aura reaches, in metres (the panel's slider goes from minMeters to maxMeters).
    radiusMeters = 25,
    minMeters = 2,
    maxMeters = 150,

    -- What to collect.
    collectPlants = true,    -- plants, eggs, fruit
    collectCrops  = true,    -- farmed crops when ready
    collectDrops  = true,    -- items and ore on the floor, monster drops, your death bag
    collectIntel  = true,    -- datapads, audio logs, reputation tokens
    collectDrones = true,    -- crashed drones out in the world
    collectChests = true,    -- world chests and abandoned storage (never ones you built)
    collectBodies = false,   -- dead bodies with loot

    -- How often the aura checks around you, in milliseconds.
    checkEveryMs = 250,

    -- How often the list of nearby things is rebuilt, in milliseconds.
    rescanEveryMs = 3000,

    -- Wait this long before asking for the same thing again (doubles on each refusal, up to 8x).
    retryAfterMs = 1500,

    -- Give up on a chest, drone, drop or datapad after this many refusals (it is probably empty).
    -- Plants are never given up on: the game says when they are picked.
    maxTries = 5,

    -- Most pickups to request per check, so a big pile doesn't hitch the game.
    maxPerCheck = 8,

    -- Write each pickup to UE4SS.log (useful while testing).
    logPickups = true,
}
