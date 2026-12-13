-- Aura Collect settings. Edit, then restart the game (or press Ctrl+F7 to reload them).
return {
    -- Start switched on when the game loads.
    enabledAtStart = true,

    -- Key that turns the aura on and off. Any name from UE4SS's Key table (F1..F12, etc.).
    toggleKey = "F7",

    -- How far the aura reaches, in metres.
    radiusMeters = 25,

    -- What to collect.
    collectDroppedItems = true,   -- loot and items lying on the ground
    collectGatherables  = true,   -- plants, eggs, fruit
    collectCrops        = true,   -- farmed crops when ready

    -- How often the aura checks around you, in milliseconds.
    checkEveryMs = 250,

    -- How often the list of nearby things is rebuilt, in milliseconds.
    -- Gatherables are numerous; rebuilding less often keeps the game smooth.
    rescanEveryMs = 3000,

    -- Wait this long before asking for the same thing again (the server may still be handling it).
    retryAfterMs = 1500,

    -- Most pickups to request per check, so a big pile doesn't hitch the game.
    maxPerCheck = 8,

    -- Write each pickup to UE4SS.log (useful while testing).
    logPickups = true,
}
