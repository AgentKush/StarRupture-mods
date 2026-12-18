-- Aura Farming defaults. The in-game panel (F7) changes these and remembers your choices in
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

    -- What to collect (the panel's Collect tab).
    collectPlants    = true,   -- plants, eggs, fruit
    collectCrops     = true,   -- farmed crops when ready
    collectChunks    = true,   -- meteorite chunks and Ignatium (mined for you)
    collectMeteors   = true,   -- big meteorites' weak spots (mined for you)
    collectQuartz    = true,   -- quartz crystals (mined for you)
    collectLoot      = true,   -- monster drops
    collectItems     = true,   -- items lying on the ground
    collectDeathBag  = true,   -- the bag you drop when you die
    collectChests    = true,   -- world chests and abandoned storage (never ones you built)
    collectRubble    = true,   -- rubble piles
    collectWrecks    = true,   -- wrecked buildings and machines
    collectDrones    = true,   -- crashed drones out in the world
    collectBodies    = false,  -- dead bodies with loot
    collectDatapads  = true,   -- datapads you haven't read
    collectAudiologs = true,   -- audio logs you haven't played
    collectTokens    = true,   -- corporation reputation tokens

    -- Aura Kill (the panel's Aura Kill tab): damage creatures near you.
    showKillTab    = false,  -- in development (doesn't hurt creatures yet): true shows its tab
    killEnabled    = false,  -- off until you switch it on
    killMeters     = 20,     -- kill range in metres (2 to 60)
    killDamage     = 50,     -- damage per hit (10 to 2000)
    killEveryMs    = 500,    -- time between hits, in milliseconds
    killMaxTargets = 6,      -- most creatures hit each time, nearest first

    -- How often the aura checks around you, in milliseconds.
    checkEveryMs = 250,

    -- How often the list of nearby things is rebuilt, in milliseconds.
    rescanEveryMs = 3000,

    -- Wait this long before asking for the same thing again (doubles on each refusal, up to 8x).
    retryAfterMs = 1500,

    -- Give up on a chest, drone, drop or datapad after this many refusals (it is probably empty).
    -- Plants are never given up on: the game says when they are picked. One the game keeps
    -- refusing this many times waits plantParkMs before it is asked again.
    maxTries = 5,
    plantParkMs = 120000,

    -- If the rock being mined hasn't changed for mineStallMs (no mining tool in hand, or a heat
    -- wave), all mining pauses for minePauseMs, doubling for each stall in a row (up to 8x).
    mineStallMs = 30000,
    minePauseMs = 60000,

    -- Most pickups to request per check, so a big pile doesn't hitch the game.
    maxPerCheck = 8,

    -- Write each pickup to UE4SS.log (useful while testing).
    logPickups = true,
}
