--!strict
--[[
        WAVE HUNT — Config.lua
        Single source of truth. Every number, color, roster and remote name in the game.
        Change values here, never in the modules.

        Economy rules (fixed by contract, do not deviate):
        - caughtValue  = species.Value * sizeMult * materialMult
        - incomePerSec = caughtValue / 60 (per animal, while parked in the ranch)
        - ranchIncome  = sum(animal income) * (1 + auraBonus) * baseLevelMult
                          * rebirthMult * passMult
        - rarity roll  : chance_i(luck) = 1 - (1 - p_i) ^ luck  (per factor, independently)
        - luck         = product(dice faces) * weaponLuck is not used; dice only feed rolls
        - range        : +RangePerShot * dummyTierMult per dummy shot; +1 per animal hit
]]

local Config = {}

----------------------------------------------------------------------
-- GAME / MAP
----------------------------------------------------------------------
Config.Game = {
        ServerSize = 8,            -- players per server (genre reference runs 6-8)
        ZoneCount = 6,             -- biomes along the corridor
        ZoneLength = 200,          -- studs per zone
        CorridorWidth = 140,       -- studs across
        PlazaLength = 120,          -- starting plaza with the 8 ranches
        SpawnHeight = 6,           -- where characters stand
        WallHeight = 14,
        WallThickness = 4,

        RanchCount = 8,             -- bases in the plaza
        RanchRows = 2,
        RanchCols = 4,

        WildCapPerZone = 10,       -- max alive animals per zone
        WildSpawnInterval = 3.0,   -- seconds between spawn attempts per zone
        WildWalkSpeed = 6,          -- studs/s idle wandering
        WildWalkRadius = 45,        -- wander leash around anchor
        WildCatchRadius = 12,       -- proximity for "caught" pickup after a kill

        MysteryChance = 0.05,      -- chance a spawn becomes a Mystery crate (rolls a zone ABOVE yours)
        CarryWalkMult = 0.65,       -- walkspeed multiplier while carrying a catch
        CarryKnockback = 40,        -- knockback velocity when the wave hits you
        DropGrabWindow = 15,        -- seconds a dropped catch stays grabbable

        StatsThrottle = 0.25,      -- min seconds between RE_StatsUpdated pushes
        FireThrottle = 0.30,       -- min seconds between server-accepted shots
        AutosaveInterval = 60,
        SaveRetries = 3,
        FreeChestInterval = 600,    -- free 2x boost chest cooldown (like-for-like acquisition hook)
        FreeChestBoostTime = 300,  -- 5 min of 2x Money + 2x Range gain
}

----------------------------------------------------------------------
-- ZONES (biomes) — natural, professional palette. No neon-on-dark.
----------------------------------------------------------------------
Config.Zones = {
        [1] = {
                Name = "Prairie", RangeRequired = 0,
                Ground = Color3.fromRGB(109, 168, 79),
                Fog = Color3.fromRGB(200, 228, 255),
                Accent = Color3.fromRGB(255, 209, 102),
                Sky = Color3.fromRGB(140, 190, 240),
                Grass = true,
        },
        [2] = {
                Name = "Savane", RangeRequired = 200,
                Ground = Color3.fromRGB(216, 178, 106),
                Fog = Color3.fromRGB(255, 228, 181),
                Accent = Color3.fromRGB(255, 159, 10),
                Sky = Color3.fromRGB(190, 210, 235),
                Grass = false,
        },
        [3] = {
                Name = "Jungle", RangeRequired = 800,
                Ground = Color3.fromRGB(52, 120, 66),
                Fog = Color3.fromRGB(168, 214, 166),
                Accent = Color3.fromRGB(60, 180, 110),
                Sky = Color3.fromRGB(120, 170, 150),
                Grass = true,
        },
        [4] = {
                Name = "Desert", RangeRequired = 3000,
                Ground = Color3.fromRGB(222, 184, 135),
                Fog = Color3.fromRGB(255, 214, 165),
                Accent = Color3.fromRGB(230, 120, 60),
                Sky = Color3.fromRGB(175, 200, 230),
                Grass = false,
        },
        [5] = {
                Name = "Toundra", RangeRequired = 10000,
                Ground = Color3.fromRGB(222, 236, 242),
                Fog = Color3.fromRGB(219, 235, 245),
                Accent = Color3.fromRGB(120, 180, 230),
                Sky = Color3.fromRGB(160, 195, 235),
                Grass = false,
        },
        [6] = {
                Name = "Marais", RangeRequired = 30000,
                Ground = Color3.fromRGB(73, 98, 86),
                Fog = Color3.fromRGB(140, 170, 150),
                Accent = Color3.fromRGB(90, 170, 140),
                Sky = Color3.fromRGB(105, 140, 125),
                Grass = false,
        },
}

-- Dug-in refuges: between zones and mid-zone. Safe when the wave passes.
Config.Refuges = {
        Spacing = 100,  -- every 100 studs -> zone border + mid-zone
        Width = 26, Depth = 18, DepthY = -8, WallLip = 3,
}

----------------------------------------------------------------------
-- THE WAVE — the metronome of the game
----------------------------------------------------------------------
Config.Wave = {
        BaseInterval = 100,      -- seconds between waves (varied per type)
        WarningTime = 10,        -- klaxon + banner before impact
        WaveThickness = 12,

        Types = {
                Prime = {
                        Weight = 0.55,
                        Speed = 55,        -- studs/s
                        MaxZone = 3,       -- sweeps the corridor only up to this zone
                        Color = Color3.fromRGB(70, 130, 180),
                        Reward = 0,
                },
                Rapide = {
                        Weight = 0.30,
                        Speed = 95,
                        MaxZone = 4,
                        Color = Color3.fromRGB(90, 150, 200),
                        Reward = 250,      -- cash grant if you were carrying and survived it
                },
                Mega = {
                        Weight = 0.15,
                        Speed = 75,
                        MaxZone = 6,      -- the whole corridor
                        Color = Color3.fromRGB(50, 100, 160),
                        Reward = 1000,
                },
        },

        IntervalMin = 75,        -- actual interval = clamp(BaseInterval * rand(0.8..1.2), min, max)
        IntervalMax = 125,
}

----------------------------------------------------------------------
-- RANGE / TRAINING
----------------------------------------------------------------------
Config.Range = {
        StartRange = 80,          -- you can already reach deep Prairie
        RangePerShot = 1,         -- flat, per animal hit
        DummyBaseGain = 1,        -- multiplied by dummy tier
        DummyHitThrottle = 0.25,  -- min seconds between dummy range gains
        Display = "Range",
}

-- Training dummies: shoot yours to gain Range permanently. Tier = gain multiplier.
Config.Training = {
        {
                Name = "Mannequin Bois", Cost = 0, Gain = 1,
                Color = Color3.fromRGB(150, 110, 70),
        },
        {
                Name = "Mannequin Paille", Cost = 500, Gain = 2,
                Color = Color3.fromRGB(214, 182, 110),
        },
        {
                Name = "Mannequin Cuir", Cost = 2500, Gain = 4,
                Color = Color3.fromRGB(120, 85, 60),
        },
        {
                Name = "Mannequin Acier", Cost = 12000, Gain = 8,
                Color = Color3.fromRGB(140, 145, 150),
        },
        {
                Name = "Mannequin Or", Cost = 60000, Gain = 16,
                Color = Color3.fromRGB(212, 175, 55),
        },
        {
                Name = "Mannequin Legendaire", Cost = 300000, Gain = 32,
                Color = Color3.fromRGB(200, 90, 40),
        },
}

----------------------------------------------------------------------
-- WEAPONS — dice count is the luck engine
----------------------------------------------------------------------
Config.Weapons = {
        [1] = { Name = "Lance-Pierre Pro", Cost = 0, Dice = 1, Cooldown = 0.30, Color = Color3.fromRGB(120, 90, 60) },
        [2] = { Name = "Carabine Savane", Cost = 250, Dice = 1, Cooldown = 0.30, Color = Color3.fromRGB(140, 105, 70) },
        [3] = { Name = "Double Canon", Cost = 1500, Dice = 2, Cooldown = 0.28, Color = Color3.fromRGB(80, 80, 90) },
        [4] = { Name = "Fusil Jungle", Cost = 8000, Dice = 2, Cooldown = 0.26, Color = Color3.fromRGB(60, 100, 70) },
        [5] = { Name = "Bushwacker", Cost = 40000, Dice = 3, Cooldown = 0.24, Color = Color3.fromRGB(90, 70, 110) },
        [6] = { Name = "Fusil Desert", Cost = 200000, Dice = 3, Cooldown = 0.22, Color = Color3.fromRGB(200, 150, 90) },
        [7] = { Name = "Le Rugissant", Cost = 1000000, Dice = 4, Cooldown = 0.20, Color = Color3.fromRGB(170, 60, 50) },
        [8] = { Name = "Magma Core", Cost = 5000000, Dice = 4, Cooldown = 0.18, Color = Color3.fromRGB(120, 45, 35) },
}

-- A die rolls one face; all dice multiply into the shot's LUCK.
-- LUCK is capped: past the cap, rare tiers would become banal (see docs/BALANCE.md constat 2).
Config.Dice = {
        Faces = { 1, 2, 5, 10, 25, 50 },
        Weights = { 40, 25, 18, 10, 5, 2 },   -- EV ~= 5x per die
        LuckCap = 100,                          -- maximum effective luck on factor rolls
}

----------------------------------------------------------------------
-- RARITY FACTORS (rolled at capture, chances scaled by LUCK)
-- chance_i(luck) = 1 - (1 - p_i) ^ luck
----------------------------------------------------------------------
Config.RarityWeights = { Commun = 0.60, Rare = 0.27, Epique = 0.10, Legendaire = 0.03 }

Config.Sizes = {
        { Name = "Normale", Mult = 1, Chance = 0.38 },
        { Name = "Grande", Mult = 2, Chance = 0.25 },
        { Name = "Enorme", Mult = 4, Chance = 0.10 },
        { Name = "Massive", Mult = 8, Chance = 0.028 },
        { Name = "Colossale", Mult = 16, Chance = 0.002 },
}

Config.Materials = {
        { Name = "Standard", Mult = 1, Chance = 0.84 },
        { Name = "Argent", Mult = 3, Chance = 0.12 },
        { Name = "Or", Mult = 8, Chance = 0.03 },
        { Name = "Rubis", Mult = 20, Chance = 0.005 },
        { Name = "Prisme", Mult = 50, Chance = 0.0005 },
}

----------------------------------------------------------------------
-- SPECIES ROSTER — 24 originals, 4 per zone (one per rarity tier)
-- Value is the base cash price; incomePerSec = Value / 60.
-- Aura = +% total ranch income while parked.
----------------------------------------------------------------------
Config.Species = {
        -- Zone 1 : Prairie
        { Id = 1, Zone = 1, Rarity = "Commun", Name = "Coq Eclair", Value = 60, Archetype = "Bird", Scale = 0.8, Body = Color3.fromRGB(220, 210, 190), Accent = Color3.fromRGB(200, 60, 50), Aura = 0 },
        { Id = 2, Zone = 1, Rarity = "Rare", Name = "Lapin Sprint", Value = 240, Archetype = "Quad", Scale = 0.9, Body = Color3.fromRGB(190, 170, 155), Accent = Color3.fromRGB(245, 240, 235), Aura = 0 },
        { Id = 3, Zone = 1, Rarity = "Epique", Name = "Vache Blindee", Value = 600, Archetype = "Quad", Scale = 1.1, Body = Color3.fromRGB(240, 238, 230), Accent = Color3.fromRGB(60, 60, 65), Aura = 0.10 },
        { Id = 4, Zone = 1, Rarity = "Legendaire", Name = "Taureau Titan", Value = 1500, Archetype = "Quad", Scale = 1.4, Body = Color3.fromRGB(70, 55, 50), Accent = Color3.fromRGB(180, 40, 40), Aura = 0.25 },

        -- Zone 2 : Savane
        { Id = 5, Zone = 2, Rarity = "Commun", Name = "Zebre Fulgurant", Value = 2000, Archetype = "Quad", Scale = 1.0, Body = Color3.fromRGB(240, 238, 232), Accent = Color3.fromRGB(40, 40, 42), Aura = 0 },
        { Id = 6, Zone = 2, Rarity = "Rare", Name = "Girafe Sismique", Value = 8000, Archetype = "Quad", Scale = 1.3, Body = Color3.fromRGB(230, 200, 140), Accent = Color3.fromRGB(120, 90, 50), Aura = 0 },
        { Id = 7, Zone = 2, Rarity = "Epique", Name = "Rhinoceros Blinde", Value = 20000, Archetype = "Quad", Scale = 1.25, Body = Color3.fromRGB(110, 110, 115), Accent = Color3.fromRGB(70, 65, 60), Aura = 0.10 },
        { Id = 8, Zone = 2, Rarity = "Legendaire", Name = "Lion Souverain", Value = 50000, Archetype = "Quad", Scale = 1.2, Body = Color3.fromRGB(195, 150, 90), Accent = Color3.fromRGB(100, 75, 45), Aura = 0.25 },

        -- Zone 3 : Jungle
        { Id = 9, Zone = 3, Rarity = "Commun", Name = "Toucan Plasma", Value = 60000, Archetype = "Bird", Scale = 0.9, Body = Color3.fromRGB(35, 35, 40), Accent = Color3.fromRGB(255, 120, 40), Aura = 0 },
        { Id = 10, Zone = 3, Rarity = "Rare", Name = "Panthere Ombre", Value = 240000, Archetype = "Quad", Scale = 1.05, Body = Color3.fromRGB(45, 45, 50), Accent = Color3.fromRGB(90, 90, 100), Aura = 0 },
        { Id = 11, Zone = 3, Rarity = "Epique", Name = "Gorille Broyeur", Value = 600000, Archetype = "Biped", Scale = 1.2, Body = Color3.fromRGB(60, 55, 55), Accent = Color3.fromRGB(90, 80, 75), Aura = 0.10 },
        { Id = 12, Zone = 3, Rarity = "Legendaire", Name = "Anaconda Royal", Value = 1500000, Archetype = "Serpent", Scale = 1.3, Body = Color3.fromRGB(70, 110, 60), Accent = Color3.fromRGB(220, 180, 60), Aura = 0.25 },

        -- Zone 4 : Desert
        { Id = 13, Zone = 4, Rarity = "Commun", Name = "Fennec Mirage", Value = 2000000, Archetype = "Quad", Scale = 0.85, Body = Color3.fromRGB(225, 190, 150), Accent = Color3.fromRGB(240, 235, 228), Aura = 0 },
        { Id = 14, Zone = 4, Rarity = "Rare", Name = "Vautour Tempete", Value = 8000000, Archetype = "Bird", Scale = 1.1, Body = Color3.fromRGB(70, 60, 55), Accent = Color3.fromRGB(220, 200, 180), Aura = 0 },
        { Id = 15, Zone = 4, Rarity = "Epique", Name = "Scorpion Cuirasse", Value = 20000000, Archetype = "Serpent", Scale = 1.0, Body = Color3.fromRGB(120, 55, 40), Accent = Color3.fromRGB(200, 90, 60), Aura = 0.10 },
        { Id = 16, Zone = 4, Rarity = "Legendaire", Name = "Cobra Pharaon", Value = 50000000, Archetype = "Serpent", Scale = 1.35, Body = Color3.fromRGB(160, 130, 60), Accent = Color3.fromRGB(50, 90, 55), Aura = 0.25 },

        -- Zone 5 : Toundra
        { Id = 17, Zone = 5, Rarity = "Commun", Name = "Harfang Glacial", Value = 60000000, Archetype = "Bird", Scale = 0.95, Body = Color3.fromRGB(235, 240, 245), Accent = Color3.fromRGB(90, 100, 110), Aura = 0 },
        { Id = 18, Zone = 5, Rarity = "Rare", Name = "Loup Arctique", Value = 240000000, Archetype = "Quad", Scale = 1.05, Body = Color3.fromRGB(225, 230, 235), Accent = Color3.fromRGB(160, 170, 180), Aura = 0 },
        { Id = 19, Zone = 5, Rarity = "Epique", Name = "Mammouth Ancien", Value = 600000000, Archetype = "Quad", Scale = 1.6, Body = Color3.fromRGB(120, 100, 85), Accent = Color3.fromRGB(180, 155, 130), Aura = 0.10 },
        { Id = 20, Zone = 5, Rarity = "Legendaire", Name = "Yeti Ecarlate", Value = 1500000000, Archetype = "Biped", Scale = 1.7, Body = Color3.fromRGB(235, 238, 240), Accent = Color3.fromRGB(170, 35, 45), Aura = 0.25 },

        -- Zone 6 : Marais
        { Id = 21, Zone = 6, Rarity = "Commun", Name = "Croc Abyssal", Value = 2000000000, Archetype = "Quad", Scale = 1.3, Body = Color3.fromRGB(70, 95, 80), Accent = Color3.fromRGB(160, 180, 150), Aura = 0 },
        { Id = 22, Zone = 6, Rarity = "Rare", Name = "Heron Spectral", Value = 8000000000, Archetype = "Bird", Scale = 1.1, Body = Color3.fromRGB(200, 210, 205), Accent = Color3.fromRGB(120, 140, 135), Aura = 0 },
        { Id = 23, Zone = 6, Rarity = "Epique", Name = "Tortue Millenaire", Value = 20000000000, Archetype = "Quad", Scale = 1.35, Body = Color3.fromRGB(85, 105, 90), Accent = Color3.fromRGB(190, 170, 120), Aura = 0.10 },
        { Id = 24, Zone = 6, Rarity = "Legendaire", Name = "Kraken Emeraude", Value = 50000000000, Archetype = "Blob", Scale = 1.8, Body = Color3.fromRGB(40, 130, 105), Accent = Color3.fromRGB(180, 220, 205), Aura = 0.25 },
}

----------------------------------------------------------------------
-- RANCH (enclosure) — slots, fence upgrades (last two cost a TRIBUTE)
----------------------------------------------------------------------
Config.Enclosure = {
        BaseSlots = 5,
        FenceLevels = {
                { Name = "Cloture Bois", Cost = 0, Slots = 5 },
                { Name = "Cloture Renforcee", Cost = 2000, Slots = 7 },
                { Name = "Palissade Pierre", Cost = 20000, Slots = 9, Tribute = { Rarity = "Rare", Count = 1 } },
                { Name = "Barriere Titan", Cost = 200000, Slots = 12, Tribute = { Rarity = "Epique", Count = 1 } },
        },
        IncomeDivisor = 60,   -- incomePerSec = value / 60
        SellRatio = 0.6,
        AuraStacking = "additive",
}

----------------------------------------------------------------------
-- TREADMILL — buy speed. Levels 4 / 7 / 10 demand a living TRIBUTE.
----------------------------------------------------------------------
Config.Treadmill = {
        SpeedPerLevel = 1.5,
        Levels = {
                { Cost = 1000 },
                { Cost = 5000 },
                { Cost = 25000 },
                { Cost = 120000, Tribute = { Rarity = "Rare", Count = 1 } },
                { Cost = 600000 },
                { Cost = 3000000 },
                { Cost = 15000000, Tribute = { Rarity = "Epique", Count = 1 } },
                { Cost = 75000000 },
                { Cost = 350000000 },
                { Cost = 1600000000, Tribute = { Rarity = "Legendaire", Count = 1 } },
        },
}

----------------------------------------------------------------------
-- BASE LEVEL — the multiplier you described: level up the ranch itself
----------------------------------------------------------------------
Config.BaseLevels = {
        IncomeBonus = 0.06,   -- +6% ranch income per level (multiplicative total)
        Levels = {
                { Cost = 5000 },
                { Cost = 50000 },
                { Cost = 500000 },
                { Cost = 5000000 },
                { Cost = 50000000, Tribute = { Rarity = "Legendaire", Count = 1 } },
        },
}

----------------------------------------------------------------------
-- REBIRTH
----------------------------------------------------------------------
Config.Rebirth = {
        BaseCost = 1500000,
        CostGrowth = 2.4,     -- thresholds: 1.5M, 3.6M, 8.64M, 20.7M, 49.8M (see docs/BALANCE.md constat 3-4)
        IncomeMult = 2,       -- permanent, per rebirth
        RangeGainMult = 1.25, -- permanent range-gain multiplier per rebirth
        Keep = { Weapons = true, Treadmill = true, Training = true },
        Wipe = { Cash = true, Animals = true, Fence = true, BaseLevel = true },
}

----------------------------------------------------------------------
-- MONETIZATION — paste real IDs when they exist; 0 = disabled
----------------------------------------------------------------------
Config.Gamepasses = {
        DoubleCash = 0,   -- x2 income
        LuckyCharm = 0,  -- x1.5 LUCK on every roll
        VIP = 0,         -- x1.5 income + gold sign
        SpeedBoost = 0,  -- +25% walkspeed
}

Config.GamepassEffects = {
        DoubleCash = 2,
        LuckyCharm = 1.5,
        VIP = 1.5,
        SpeedBoost = 0.25,
}

Config.DevProducts = {
        CashPack1 = 0,      -- +100,000 cash (scaled to mid-game economy)
        CashPack2 = 0,      -- +2,000,000 cash
        LuckyPotion = 0,    -- 10 min of x2 LUCK
}

Config.DevProductRewards = {
        CashPack1 = { Kind = "Cash", Amount = 100000 },
        CashPack2 = { Kind = "Cash", Amount = 2000000 },
        LuckyPotion = { Kind = "LuckPotion", Minutes = 10, Mult = 2 },
}

----------------------------------------------------------------------
-- WEEKLY CODES (rotate this table weekly; one redemption per player)
----------------------------------------------------------------------
Config.Codes = {
        ["BIENVENUE"] = { Kind = "Cash", Amount = 1500 },
        ["WAVEHUNT"] = { Kind = "Cash", Amount = 5000 },
        ["VAGUE"] = { Kind = "LuckPotion", Minutes = 5 },
        ["CHASSEUR"] = { Kind = "Cash", Amount = 25000 },
}

----------------------------------------------------------------------
-- ALPHAS — zone bosses. Rare powered-up variants of a zone's species:
-- they take several shots to down, flee deeper when hit, and drop a
-- guaranteed rare catch. Server-wide kill announcement (the chase is
-- multiplayer: everyone sees the same boss).
----------------------------------------------------------------------
Config.Alphas = {
        SpawnChance = 0.008,     -- per spawn attempt in a zone with a free alpha slot
        MaxAlivePerZone = 1,
        Hits = 8,                 -- shots needed to down one
        HitSpeedMult = 2.4,      -- alpha walk speed (normal wild = 6 studs/s)
        FleeDepth = 90,          -- flees this many studs deeper into the zone when hit
        Lifetime = 90,           -- despawns if not downed (the escape story)
        ValueMult = 3,           -- on top of the guaranteed material floor
        MaterialFloor = 3,       -- Or minimum on the roll
        SizeFloor = 2,           -- Grande minimum on the roll
        AnnounceSpawn = true,    -- broadcast when one spawns
        AnnounceDown = true,     -- broadcast the kill with the shooter's name
}

----------------------------------------------------------------------
-- BESTIARY (codex) — collection tracking per species: which sizes and
-- materials were EVER caught. Milestones auto-grant when crossed.
----------------------------------------------------------------------
Config.Bestiary = {
        Milestones = {
                { Species = 6,  Reward = { Cash = 25000 },      Name = "Naturaliste de poche" },
                { Species = 12, Reward = { Cash = 150000 },     Name = "Naturaliste confirme" },
                { Species = 18, Reward = { LuckPotion = 10 },  Name = "Naturaliste aguerri" },
                { Species = 24, Reward = { Cash = 1000000 },   Name = "Codex complet" },
                { Variants = 25,  Reward = { Cash = 50000 },    Name = "Collectionneur" },
                { Variants = 60,  Reward = { LuckPotion = 10 },Name = "Archiviste" },
                { Variants = 120, Reward = { Cash = 500000 },   Name = "Bibliotheca" },
        },
}

----------------------------------------------------------------------
-- OFFLINE INCOME — ranches keep producing while you are away (half rate,
-- capped). The cap grows with rebirths so long-term players bank more.
----------------------------------------------------------------------
Config.OfflineIncome = {
        MinAway = 600,            -- 10 min away before it kicks in
        Rate = 0.5,               -- half the live income rate
        BaseCapHours = 2,         -- everyone gets at least 2 h of banking
        CapPerRebirthHours = 0.5, -- +30 min per rebirth
        MaxCapHours = 8,           -- hard ceiling
}

----------------------------------------------------------------------
-- GOLDEN HOUR — server-wide surge: luck x2 and ranch income x1.5 for
-- everyone at once. Random interval, announced to all players. The whole
-- server hunts together: communal spike on top of the solo loop.
----------------------------------------------------------------------
Config.GoldenHour = {
        FirstDelay = 240,         -- first surge happens 4 min after boot
        MinInterval = 900,        -- 15 min between surges (min)
        MaxInterval = 1500,       -- 25 min (max)
        Duration = 90,            -- surge length
        LuckMult = 2,             -- luck rolls during the surge (applied pre-cap)
        IncomeMult = 1.5,         -- ranch income during the surge
}

----------------------------------------------------------------------
-- STATS / QUESTS / ACHIEVEMENTS (consumed via EventHub "stat" events)
-- AddStat keys: Shots, Kills, Grabs, Steals, Delivers, DummyHits,
-- WaveSurvived, AlphaKills (additive) + BestLuck, RangeReached,
-- SpeciesSeen, VariantsSeen (max-type)
----------------------------------------------------------------------
Config.Quests = {
        DailyCount = 3,
        Pool = {
                { Id = "kill10",    Type = "Kills",        Goal = 10,   Reward = { Cash = 3000 },      Desc = "Abats 10 bestioles" },
                { Id = "kill40",    Type = "Kills",        Goal = 40,   Reward = { Cash = 12000 },     Desc = "Abats 40 bestioles" },
                { Id = "deliver8",  Type = "Delivers",     Goal = 8,    Reward = { Cash = 8000 },      Desc = "Livre 8 prises a ton enclos" },
                { Id = "deliver20", Type = "Delivers",     Goal = 20,   Reward = { LuckPotion = 5 },   Desc = "Livre 20 prises a ton enclos" },
                { Id = "steal3",    Type = "Steals",       Goal = 3,    Reward = { Cash = 9000 },      Desc = "Récupere 3 prises lachees par la vague" },
                { Id = "dummy30",   Type = "DummyHits",    Goal = 30,   Reward = { Cash = 4000 },      Desc = "Touche le mannequin 30 fois" },
                { Id = "wave2",     Type = "WaveSurvived", Goal = 2,    Reward = { Cash = 6000 },      Desc = "Survis a 2 vagues dans un refuge" },
                { Id = "luck25",    Type = "BestLuck",     Goal = 25,   Reward = { Cash = 10000 },     Desc = "Decroche un LUCK x25 ou plus" },
                { Id = "luck50",    Type = "BestLuck",     Goal = 50,   Reward = { LuckPotion = 5 },   Desc = "Decroche un LUCK x50 ou plus" },
                { Id = "shots80",   Type = "Shots",        Goal = 80,   Reward = { Cash = 5000 },      Desc = "Tire 80 fois" },
                { Id = "alpha1",    Type = "AlphaKills",   Goal = 1,    Reward = { Cash = 15000 },     Desc = "Abats un Alpha" },
        },
        Achievements = {
                { Id = "first_kill",   Type = "Kills",        Goal = 1,     Reward = { Cash = 200 },      Name = "Premiere prise" },
                { Id = "kills_100",    Type = "Kills",        Goal = 100,   Reward = { Cash = 50000 },    Name = "Chasseur confirme" },
                { Id = "kills_1000",   Type = "Kills",        Goal = 1000,  Reward = { Cash = 1000000 },  Name = "Terminateur" },
                { Id = "delivers_50",  Type = "Delivers",     Goal = 50,    Reward = { Cash = 100000 },   Name = "Rancher" },
                { Id = "steals_10",    Type = "Steals",       Goal = 10,    Reward = { Cash = 150000 },   Name = "Maraleur" },
                { Id = "luck_100",     Type = "BestLuck",     Goal = 100,   Reward = { LuckPotion = 10 }, Name = "Doigts de fee" },
                { Id = "waves_25",     Type = "WaveSurvived", Goal = 25,    Reward = { Cash = 250000 },   Name = "Maitre des refuges" },
                { Id = "species_12",   Type = "SpeciesSeen",  Goal = 12,    Reward = { Cash = 200000 },   Name = "Naturaliste" },
                { Id = "species_24",   Type = "SpeciesSeen",  Goal = 24,    Reward = { Cash = 2000000 },  Name = "Completiste" },
                { Id = "rebirth_1",    Type = "Rebirths",     Goal = 1,     Reward = { Cash = 100000 },   Name = "Renaissance" },
                { Id = "rebirth_5",    Type = "Rebirths",     Goal = 5,     Reward = { Cash = 5000000 },  Name = "Cycle eternel" },
                { Id = "range_30000",  Type = "RangeReached", Goal = 30000, Reward = { Cash = 3000000 },  Name = "Ouvre-Marais" },
                { Id = "alpha_1",      Type = "AlphaKills",  Goal = 1,     Reward = { Cash = 500000 },   Name = "Tueur d'Alpha" },
                { Id = "alpha_10",     Type = "AlphaKills",  Goal = 10,    Reward = { LuckPotion = 15 }, Name = "Fleau des Alphas" },
                { Id = "variants_30",   Type = "VariantsSeen", Goal = 30,   Reward = { Cash = 300000 },   Name = "Oeil du collectionneur" },
                { Id = "variants_80",   Type = "VariantsSeen", Goal = 80,   Reward = { Cash = 2000000 }, Name = "Codex vivant" },
        },
}

----------------------------------------------------------------------
-- RETENTION — daily streak (RF_ClaimReward "Daily", once per UTC day)
----------------------------------------------------------------------
Config.Retention = {
        StreakBase = 500,
        StreakGrowth = 2.0,
        StreakCap = 7,
        StreakPotionAt = 5,
        StreakPotionMinutes = 5,
}

----------------------------------------------------------------------
-- TUTORIAL — server-driven steps (QuestService listens to stat/ranch events)
----------------------------------------------------------------------
Config.Tutorial = {
        Steps = {
                { Id = "shoot",   Title = "Premier tir",       Desc = "Approche une bestiole de la Prairie et tire dessus (clic / bouton TIR)" },
                { Id = "grab",    Title = "Ramasse la prise",   Desc = "Marche sur la prise tombee pour la ramasser" },
                { Id = "ranch",   Title = "Reclame ton ranch",  Desc = "Pose-toi sur le tapis CLAIM d'un ranch libre de la place" },
                { Id = "deliver", Title = "Livre ta prise",     Desc = "Ramene la prise sur le tapis de collecte de TON ranch" },
                { Id = "wave",    Title = "Survis a la vague",  Desc = "Quand la sirene retentit, planque-toi dans un refuge creuse !" },
                { Id = "quests",  Title = "Quetes et succes",   Desc = "Ouvre le panneau QUETES : bonus quotidien, quetes et succes t'attendent" },
        },
        FinalStepSeconds = 12,
        Reward = { Cash = 500, LuckPotionMinutes = 3 },
}

----------------------------------------------------------------------
-- SECURITY — server-authoritative hardening
----------------------------------------------------------------------
Config.Security = {
        MaxRemoteRate = 10,
        RemoteRates = {
                RF_BuyUpgrade = 3,
                RF_RanchAction = 4,
                RF_SetWeapon = 2,
                RF_Rebirth = 0.5,
                RF_ClaimCode = 2,
                RF_ClaimReward = 3,
        },
        SpeedTolerance = 1.3,
        SpeedGraceSeconds = 2.0,
        TeleportStudsPerStep = 250,
}

----------------------------------------------------------------------
-- STARTING STATE
----------------------------------------------------------------------
Config.Economy = {
        StartingCash = 30,
}

----------------------------------------------------------------------
-- THEME — natural, readable, professional. Chunky flat-color world.
----------------------------------------------------------------------
Config.Theme = {
        Primary = Color3.fromRGB(47, 106, 70),     -- deep hunt green
        PrimaryDark = Color3.fromRGB(31, 78, 55),
        Accent = Color3.fromRGB(255, 199, 44),     -- brass gold
        AccentDark = Color3.fromRGB(200, 150, 30),
        Danger = Color3.fromRGB(201, 74, 56),
        Background = Color3.fromRGB(28, 31, 34),   -- UI charcoal (panels only, world stays bright)
        PanelText = Color3.fromRGB(240, 242, 244),
        MutedText = Color3.fromRGB(160, 166, 172),
        Success = Color3.fromRGB(88, 153, 82),

        Stone = Color3.fromRGB(125, 125, 128),
        Wood = Color3.fromRGB(139, 105, 74),
        FenceWood = Color3.fromRGB(160, 120, 85),
        WoodDark = Color3.fromRGB(105, 78, 56),
        Crate = Color3.fromRGB(146, 111, 76),

        WaveWall = Color3.fromRGB(64, 130, 185),
        WaveFoam = Color3.fromRGB(220, 238, 250),
        WaveWarning = Color3.fromRGB(255, 170, 40),

        Plaza = Color3.fromRGB(120, 124, 110),
        PlazaAccent = Color3.fromRGB(90, 96, 90),
        RanchFloor = Color3.fromRGB(130, 122, 105),
        ClaimPad = Color3.fromRGB(88, 170, 90),
        ClaimPadReady = Color3.fromRGB(255, 214, 90),
        SellPad = Color3.fromRGB(215, 130, 60),
        DummyPad = Color3.fromRGB(190, 140, 90),

        MysteryCrate = Color3.fromRGB(140, 100, 180),

        MaterialGold = Color3.fromRGB(255, 214, 90),
        MaterialSilver = Color3.fromRGB(205, 210, 215),
        MaterialRuby = Color3.fromRGB(190, 45, 75),
        MaterialPrism = Color3.fromRGB(180, 230, 220),

        OwnerSign = Color3.fromRGB(250, 248, 240),
}

----------------------------------------------------------------------
-- REMOTES (names fixed by contract)
----------------------------------------------------------------------
Config.Remotes = {
        RF_GetStats = "RF_GetStats",
        RF_GetRanchState = "RF_GetRanchState",
        RF_BuyUpgrade = "RF_BuyUpgrade",
        RF_SetWeapon = "RF_SetWeapon",
        RF_RanchAction = "RF_RanchAction",
        RF_Rebirth = "RF_Rebirth",
        RF_ClaimCode = "RF_ClaimCode",
        RF_ClaimReward = "RF_ClaimReward",

        RE_Fire = "RE_Fire",
        RE_ShotResult = "RE_ShotResult",
        RE_StatsUpdated = "RE_StatsUpdated",
        RE_WaveUpdate = "RE_WaveUpdate",
        RE_CaptureResult = "RE_CaptureResult",
        RE_RanchUpdated = "RE_RanchUpdated",
        RE_QuestUpdated = "RE_QuestUpdated",
        RE_TutorialStep = "RE_TutorialStep",
        RE_Notify = "RE_Notify",

        RF_GetBestiary = "RF_GetBestiary",
        RE_BestiaryUpdated = "RE_BestiaryUpdated",
        RE_EventBanner = "RE_EventBanner",
}

----------------------------------------------------------------------
-- UI hints for the client
----------------------------------------------------------------------
Config.UI = {
        HUD = {
                Anchor = "TopRight",
                RangeBar = true,
                WaveTimer = true,
                WeaponBar = true,
        },
        Fonts = {
                Title = "GothamBlack",
                Body = "Gotham",
                Numbers = "GothamBold",
        },
}

----------------------------------------------------------------------
-- SOUNDS (rbxasset built-ins only)
----------------------------------------------------------------------
Config.Sounds = {
        -- verified rbxasset built-ins only; the client layers pitch/volume per cue
        Fire = "rbxasset://sounds/swordslash.wav",
        Hit = "rbxasset://sounds/snap.mp3",
        Dice = "rbxasset://sounds/electronicpingshort.wav",
        Cash = "rbxasset://sounds/electronicpingshort.wav",
        WaveHorn = "rbxasset://sounds/bass.wav",
        Alarm = "rbxasset://sounds/impact_water.mp3",
        Rebirth = "rbxasset://sounds/electronicpingshort.wav",
        Catch = "rbxasset://sounds/snap.mp3",
        Deny = "rbxasset://sounds/uuhhh.mp3",
        Steal = "rbxasset://sounds/swordslash.wav",
        Click = "rbxasset://sounds/electronicpingshort.wav",
        BigLuck = "rbxasset://sounds/electronicpingshort.wav",
        Deliver = "rbxasset://sounds/snap.mp3",
        Quest = "rbxasset://sounds/electronicpingshort.wav",
        Splash = "rbxasset://sounds/impact_water.mp3",
}

return Config
