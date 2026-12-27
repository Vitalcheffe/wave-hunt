--!strict
-- WAVE HUNT — MapService: plaza, 8 ranches, biome corridor, gates, refuges, decor.
-- Everything is anchored, procedural, flat-color professional. No neon-on-dark.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local MapService = {}

local World: { [string]: any } = {}

local function makePart(props: { [string]: any }): Part
        return Util.Make("Part", props) :: Part
end

local function newLabel(props: { [string]: any }): TextLabel
        return Util.Make("TextLabel", props) :: TextLabel
end

-- statement-form helpers (no value-position and/or conditionals)
local function materialForGround(zone: { [string]: any }): Enum.Material
        if zone.Grass then
                return Enum.Material.Grass
        end
        return Enum.Material.Sand
end

local function sideLabel(side: number): string
        if side < 0 then
                return "L"
        end
        return "R"
end

--------------------------------------------------------------------
-- Lighting & atmosphere (server sets the base; client fogs per zone)
--------------------------------------------------------------------

local function buildLighting()
        local Lighting = game:GetService("Lighting")
        Lighting.Brightness = 2.2
        Lighting.ClockTime = 14
        Lighting.GeographicLatitude = 20
        Lighting.Ambient = Color3.fromRGB(140, 140, 140)
        Lighting.OutdoorAmbient = Color3.fromRGB(128, 128, 128)
        Lighting.GlobalShadows = true
        Lighting.FogEnd = 700
        Lighting.FogColor = Config.Zones[1].Fog
        Util.Make("Atmosphere", {
                Density = 0.3,
                Offset = 0.4,
                Color = Color3.fromRGB(199, 199, 199),
                Decay = Color3.fromRGB(106, 112, 125),
                Glare = 0.1,
                Haze = 1.2,
                Parent = Lighting,
        })
end

--------------------------------------------------------------------
-- Decor (per-biome, procedural)
--------------------------------------------------------------------

local function tree(zone: any, position: Vector3, scale: number)
        local theme = Config.Theme
        local trunk = makePart({
                Name = "Trunk",
                Size = Vector3.new(2 * scale, 8 * scale, 2 * scale),
                Color = theme.Wood,
                Material = Enum.Material.WoodPlanks,
                Position = position,
                Anchored = true,
                TopSurface = Enum.SurfaceType.Smooth,
                Parent = World.Folder,
        })
        local foliageColor
        if zone.Name == "Toundra" then
                foliageColor = Color3.fromRGB(205, 226, 232)
        elseif zone.Name == "Jungle" then
                foliageColor = Color3.fromRGB(45, 110, 55)
        elseif zone.Name == "Desert" then
                foliageColor = zone.Accent
        else
                foliageColor = Color3.fromRGB(90, 160, 70)
        end
        Util.Make("Part", {
                Name = "Foliage",
                Shape = Enum.PartType.Ball,
                Size = Vector3.new(7 * scale, 7 * scale, 7 * scale),
                Color = foliageColor,
                Material = Enum.Material.Grass,
                Position = position + Vector3.new(0, 8 * scale, 0),
                Anchored = true,
                CanCollide = false,
                Parent = World.Folder,
        })
        if zone.Name == "Toundra" then
                Util.Make("Part", { -- snow cap
                        Shape = Enum.PartType.Ball,
                        Size = Vector3.new(7.4 * scale, 7.4 * scale, 7.4 * scale),
                        Color = Color3.fromRGB(240, 246, 250),
                        Material = Enum.Material.SmoothPlastic,
                        Position = position + Vector3.new(0, 8.2 * scale, 0),
                        Anchored = true,
                        CanCollide = false,
                        Transparency = 0.55,
                        Parent = World.Folder,
                })
        end
        return trunk
end

local function rock(position: Vector3, scale: number, color: Color3)
        makePart({
                Name = "Rock",
                Size = Vector3.new(4 * scale, 3 * scale, 4 * scale),
                Color = color,
                Material = Enum.Material.Slate,
                Position = position,
                Anchored = true,
                Parent = World.Folder,
        })
end

local function cactus(position: Vector3, scale: number)
        local accent = Config.Zones[4].Accent
        makePart({
                Name = "Cactus",
                Size = Vector3.new(2.4 * scale, 9 * scale, 2.4 * scale),
                Color = Color3.fromRGB(70, 130, 90),
                Material = Enum.Material.Grass,
                Position = position,
                Anchored = true,
                Parent = World.Folder,
        })
        makePart({
                Name = "CactusArm",
                Size = Vector3.new(4 * scale, 2 * scale, 2 * scale),
                Color = Color3.fromRGB(70, 130, 90),
                Material = Enum.Material.Grass,
                Position = position + Vector3.new(2.6 * scale, 2 * scale, 0),
                Anchored = true,
                Parent = World.Folder,
        })
        makePart({
                Name = "CactusFlower",
                Size = Vector3.new(1.4, 1.4, 1.4),
                Color = accent,
                Material = Enum.Material.SmoothPlastic,
                Position = position + Vector3.new(0, 4.8 * scale, 0),
                Anchored = true,
                Parent = World.Folder,
        })
end

local function reed(position: Vector3)
        makePart({
                Name = "Reed",
                Size = Vector3.new(0.8, 7, 0.8),
                Color = Color3.fromRGB(120, 150, 110),
                Material = Enum.Material.Grass,
                Position = position,
                Anchored = true,
                Parent = World.Folder,
        })
end

--------------------------------------------------------------------
-- Zone storytelling props (2-4 groups per biome, natural palette,
-- anchored, procedural — everything from Config.Theme / Config.Zones)
--------------------------------------------------------------------

local GY = 0.5 -- corridor ground top surface

local function propSide(rng: Random): number
        local side = -1
        if rng:NextInteger(0, 1) == 1 then
                side = 1
        end
        return side
end

-- keep prop Z away from the refuge wall bands (refuge lines sit at z = 50 + k*100)
local function propZ(rng: Random, startZ: number, endZ: number): number
        for _ = 1, 6 do
                local z = rng:NextNumber(startZ + 14, endZ - 14)
                local nearest = math.floor((z - 50) / 100 + 0.5) * 100 + 50
                if math.abs(z - nearest) >= 18 then
                        return z
                end
        end
        return startZ + (endZ - startZ) / 2
end

local function propSpot(rng: Random, startZ: number, endZ: number, minAbsX: number, maxAbsX: number): Vector3
        local x = propSide(rng) * rng:NextNumber(minAbsX, maxAbsX)
        return Vector3.new(x, GY, propZ(rng, startZ, endZ))
end

local STRAW = Color3.fromRGB(214, 182, 110)

local function prairieProps(rng: Random, startZ: number, endZ: number)
        local wood = Config.Theme.WoodDark
        -- epouvantail: poteau + traverse + tete + chapeau
        local spot = propSpot(rng, startZ, endZ, 50, 62)
        makePart({
                Name = "ScarecrowPost",
                Size = Vector3.new(0.7, 7.5, 0.7),
                Color = wood,
                Material = Enum.Material.Wood,
                Position = spot + Vector3.new(0, 3.75, 0),
                Anchored = true,
                Parent = World.Folder,
        })
        makePart({
                Name = "ScarecrowArms",
                Size = Vector3.new(4.6, 0.5, 0.5),
                Color = wood,
                Material = Enum.Material.Wood,
                Position = spot + Vector3.new(0, 5.9, 0),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
        makePart({
                Name = "ScarecrowHead",
                Shape = Enum.PartType.Ball,
                Size = Vector3.new(1.7, 1.7, 1.7),
                Color = STRAW,
                Material = Enum.Material.SmoothPlastic,
                Position = spot + Vector3.new(0, 6.9, 0),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
        makePart({
                Name = "ScarecrowHatBrim",
                Shape = Enum.PartType.Cylinder,
                Size = Vector3.new(0.35, 2.8, 2.8),
                Color = wood,
                Material = Enum.Material.WoodPlanks,
                CFrame = CFrame.new(spot + Vector3.new(0, 8, 0)) * CFrame.Angles(0, 0, math.rad(90)),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
        makePart({
                Name = "ScarecrowHatTop",
                Shape = Enum.PartType.Cylinder,
                Size = Vector3.new(1.1, 1.3, 1.3),
                Color = wood,
                Material = Enum.Material.WoodPlanks,
                CFrame = CFrame.new(spot + Vector3.new(0, 8.6, 0)) * CFrame.Angles(0, 0, math.rad(90)),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
        -- bottes de foin
        for _ = 1, 2 do
                local haySpot = propSpot(rng, startZ, endZ, 46, 60)
                makePart({
                        Name = "HayBale",
                        Shape = Enum.PartType.Cylinder,
                        Size = Vector3.new(5, 3.4, 3.4),
                        Color = STRAW,
                        Material = Enum.Material.Grass,
                        CFrame = CFrame.new(haySpot + Vector3.new(0, 2.2, 0)) * CFrame.Angles(0, math.rad(rng:NextNumber(0, 180)), 0),
                        Anchored = true,
                        Parent = World.Folder,
                })
        end
        -- cloture basse rustique
        local fenceZ = propZ(rng, startZ, endZ)
        local fenceX = propSide(rng) * rng:NextNumber(46, 58)
        for i = 0, 2 do
                makePart({
                        Name = "PaddockPost",
                        Size = Vector3.new(0.9, 3.4, 0.9),
                        Color = Config.Theme.FenceWood,
                        Material = Enum.Material.Wood,
                        Position = Vector3.new(fenceX, GY + 1.7, fenceZ + i * 6),
                        Anchored = true,
                        Parent = World.Folder,
                })
        end
        for i = 0, 1 do
                makePart({
                        Name = "PaddockRail",
                        Size = Vector3.new(0.5, 0.5, 6.4),
                        Color = Config.Theme.FenceWood,
                        Material = Enum.Material.Wood,
                        Position = Vector3.new(fenceX, GY + 2.8, fenceZ + i * 6 + 3),
                        Anchored = true,
                        CanQuery = false,
                        Parent = World.Folder,
                })
        end
end

local function savaneProps(rng: Random, startZ: number, endZ: number)
        -- acacias parasols: tronc + double disque de feuillage
        for _ = 1, 2 do
                local spot = propSpot(rng, startZ, endZ, 50, 62)
                local height = rng:NextNumber(8, 11)
                makePart({
                        Name = "AcaciaTrunk",
                        Shape = Enum.PartType.Cylinder,
                        Size = Vector3.new(height, 1.7, 1.7),
                        Color = Config.Theme.WoodDark,
                        Material = Enum.Material.Wood,
                        CFrame = CFrame.new(spot + Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
                        Anchored = true,
                        Parent = World.Folder,
                })
                makePart({
                        Name = "AcaciaCanopy",
                        Shape = Enum.PartType.Cylinder,
                        Size = Vector3.new(1.3, 13, 13),
                        Color = Color3.fromRGB(105, 130, 60),
                        Material = Enum.Material.Grass,
                        CFrame = CFrame.new(spot + Vector3.new(0, height + 0.4, 0)) * CFrame.Angles(0, 0, math.rad(90)),
                        Anchored = true,
                        CanQuery = false,
                        Parent = World.Folder,
                })
                makePart({
                        Name = "AcaciaCanopyTop",
                        Shape = Enum.PartType.Cylinder,
                        Size = Vector3.new(1.1, 8.5, 8.5),
                        Color = Color3.fromRGB(120, 145, 70),
                        Material = Enum.Material.Grass,
                        CFrame = CFrame.new(spot + Vector3.new(0, height + 2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
                        Anchored = true,
                        CanQuery = false,
                        Parent = World.Folder,
                })
        end
        -- termitiere en trois volumes
        local mound = propSpot(rng, startZ, endZ, 46, 58)
        local moundColor = Color3.fromRGB(160, 108, 62)
        makePart({
                Name = "TermiteBase",
                Size = Vector3.new(4.4, 3, 4.4),
                Color = moundColor,
                Material = Enum.Material.Ground,
                Position = mound + Vector3.new(0, 1.5, 0),
                Anchored = true,
                Parent = World.Folder,
        })
        makePart({
                Name = "TermiteMid",
                Size = Vector3.new(3, 2.6, 3),
                Color = moundColor,
                Material = Enum.Material.Ground,
                Position = mound + Vector3.new(0, 4.3, 0),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
        makePart({
                Name = "TermiteSpire",
                Size = Vector3.new(1.6, 2.4, 1.6),
                Color = moundColor,
                Material = Enum.Material.Ground,
                Position = mound + Vector3.new(0, 6.8, 0),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
        -- rochers ocre
        for _ = 1, 2 do
                local rockSpot = propSpot(rng, startZ, endZ, 46, 60)
                rock(Vector3.new(rockSpot.X, GY + 1.2, rockSpot.Z), rng:NextNumber(0.8, 1.5), Color3.fromRGB(158, 134, 96))
        end
end

local function jungleProps(rng: Random, startZ: number, endZ: number)
        local leafGreen = Color3.fromRGB(45, 110, 55)
        -- arche de canopee: deux piliers + traverse feuillue + lianes
        local archZ = propZ(rng, startZ, endZ)
        local archX = propSide(rng) * rng:NextNumber(46, 58)
        for _, dz in ipairs({ -5, 5 }) do
                makePart({
                        Name = "CanopyPillar",
                        Size = Vector3.new(2.4, 13, 2.4),
                        Color = Config.Theme.Wood,
                        Material = Enum.Material.Wood,
                        Position = Vector3.new(archX, GY + 6.5, archZ + dz),
                        Anchored = true,
                        Parent = World.Folder,
                })
        end
        makePart({
                Name = "CanopyBeam",
                Size = Vector3.new(2.2, 1.6, 12.4),
                Color = Config.Theme.WoodDark,
                Material = Enum.Material.Wood,
                Position = Vector3.new(archX, GY + 12.4, archZ),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
        for _, dz in ipairs({ -4, 4 }) do
                makePart({
                        Name = "CanopyTuft",
                        Shape = Enum.PartType.Ball,
                        Size = Vector3.new(5.6, 5.6, 5.6),
                        Color = leafGreen,
                        Material = Enum.Material.Grass,
                        Position = Vector3.new(archX, GY + 13.2, archZ + dz),
                        Anchored = true,
                        CanQuery = false,
                        Parent = World.Folder,
                })
                makePart({
                        Name = "JungleVine",
                        Shape = Enum.PartType.Cylinder,
                        Size = Vector3.new(5.5, 0.35, 0.35),
                        Color = Color3.fromRGB(60, 130, 70),
                        Material = Enum.Material.Grass,
                        CFrame = CFrame.new(Vector3.new(archX + dz / 2, GY + 8.7, archZ + dz)) * CFrame.Angles(0, 0, math.rad(90)),
                        Anchored = true,
                        CanQuery = false,
                        Parent = World.Folder,
                })
        end
        -- tronc couche moussu
        local logSpot = propSpot(rng, startZ, endZ, 46, 60)
        local trunkYaw = math.rad(rng:NextNumber(0, 180))
        local trunkCenter = logSpot + Vector3.new(0, 1.3, 0)
        local trunkCFrame = CFrame.new(trunkCenter) * CFrame.Angles(0, trunkYaw, 0)
        makePart({
                Name = "FallenTrunk",
                Shape = Enum.PartType.Cylinder,
                Size = Vector3.new(12, 2.6, 2.6),
                Color = Config.Theme.Wood,
                Material = Enum.Material.Wood,
                CFrame = trunkCFrame,
                Anchored = true,
                Parent = World.Folder,
        })
        local axisDir = trunkCFrame.RightVector
        for _, mossDx in ipairs({ -3.5, 2.5 }) do
                makePart({
                        Name = "TrunkMoss",
                        Shape = Enum.PartType.Cylinder,
                        Size = Vector3.new(0.7, 2.4, 2.4),
                        Color = Color3.fromRGB(95, 150, 75),
                        Material = Enum.Material.Grass,
                        CFrame = CFrame.new(trunkCenter + axisDir * mossDx + Vector3.new(0, 1.35, 0)) * CFrame.Angles(0, 0, math.rad(90)),
                        Anchored = true,
                        CanQuery = false,
                        Parent = World.Folder,
                })
        end
end

local function desertProps(rng: Random, startZ: number, endZ: number)
        local sandstone = Color3.fromRGB(205, 165, 120)
        -- arche ruinee: deux piliers + linteau + bloc tombe
        local archZ = propZ(rng, startZ, endZ)
        local archX = propSide(rng) * rng:NextNumber(48, 60)
        for _, dz in ipairs({ -5, 5 }) do
                makePart({
                        Name = "RuinedPillar",
                        Size = Vector3.new(3.4, 9, 3.4),
                        Color = sandstone,
                        Material = Enum.Material.Sand,
                        Position = Vector3.new(archX, GY + 4.5, archZ + dz),
                        Anchored = true,
                        Parent = World.Folder,
                })
        end
        makePart({
                Name = "RuinedLintel",
                Size = Vector3.new(3.6, 2, 12.6),
                Color = sandstone,
                Material = Enum.Material.Sand,
                Position = Vector3.new(archX, GY + 10, archZ),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
        makePart({
                Name = "RuinedFallenBlock",
                Size = Vector3.new(3, 2.2, 4.4),
                Color = sandstone,
                Material = Enum.Material.Sand,
                CFrame = CFrame.new(Vector3.new(archX + rng:NextNumber(5, 7), GY + 1.1, archZ + rng:NextNumber(6, 9)))
                        * CFrame.Angles(0, math.rad(rng:NextNumber(0, 90)), 0),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
        -- obelisque grave: fut + petits blocs de marquage cotes couloir
        local obSpot = propSpot(rng, startZ, endZ, 48, 60)
        makePart({
                Name = "DesertObelisk",
                Size = Vector3.new(2.6, 11, 2.6),
                Color = Config.Theme.Stone,
                Material = Enum.Material.Slate,
                Position = obSpot + Vector3.new(0, 5.5, 0),
                Anchored = true,
                Parent = World.Folder,
        })
        local glyphX = obSpot.X - math.sign(obSpot.X) * 1.35
        for _, glyphY in ipairs({ 3.2, 5.4, 7.6 }) do
                makePart({
                        Name = "ObeliskGlyph",
                        Size = Vector3.new(0.4, 1.2, 1.2),
                        Color = Config.Zones[4].Accent,
                        Material = Enum.Material.SmoothPlastic,
                        Position = Vector3.new(glyphX, obSpot.Y + glyphY, obSpot.Z),
                        Anchored = true,
                        CanQuery = false,
                        Parent = World.Folder,
                })
        end
        -- cactus supplementaire (le desert en est parseme)
        cactus(propSpot(rng, startZ, endZ, 46, 60), rng:NextNumber(0.8, 1.3))
end

local function toundraProps(rng: Random, startZ: number, endZ: number)
        local firGreen = Color3.fromRGB(70, 110, 90)
        local snowGreen = Color3.fromRGB(196, 220, 214)
        -- sapins neiges: fut + trois revetages decroissants
        for _ = 1, 2 do
                local spot = propSpot(rng, startZ, endZ, 48, 62)
                makePart({
                        Name = "FirTrunk",
                        Size = Vector3.new(1.4, 3, 1.4),
                        Color = Config.Theme.WoodDark,
                        Material = Enum.Material.Wood,
                        Position = spot + Vector3.new(0, 1.5, 0),
                        Anchored = true,
                        Parent = World.Folder,
                })
                local tiers = {
                        { 6.2, 2.6, 4.2, firGreen },
                        { 4.8, 2.4, 6.3, firGreen },
                        { 3.3, 2.2, 8.2, snowGreen },
                }
                for _, tier in ipairs(tiers) do
                        makePart({
                                Name = "FirTier",
                                Shape = Enum.PartType.Cylinder,
                                Size = Vector3.new(tier[2], tier[1], tier[1]),
                                Color = tier[4],
                                Material = Enum.Material.Grass,
                                CFrame = CFrame.new(spot + Vector3.new(0, tier[3], 0)) * CFrame.Angles(0, 0, math.rad(90)),
                                Anchored = true,
                                CanQuery = false,
                                Parent = World.Folder,
                        })
                end
        end
        -- blocs de glace translucides
        for _ = 1, 3 do
                local iceSpot = propSpot(rng, startZ, endZ, 46, 60)
                local s = rng:NextNumber(2.2, 3.6)
                makePart({
                        Name = "IceBlock",
                        Size = Vector3.new(s, s * 0.8, s),
                        Color = Color3.fromRGB(200, 230, 245),
                        Material = Enum.Material.Glass,
                        Transparency = 0.45,
                        CFrame = CFrame.new(iceSpot + Vector3.new(0, s * 0.4, 0))
                                * CFrame.Angles(0, math.rad(rng:NextNumber(0, 180)), math.rad(rng:NextNumber(-8, 8))),
                        Anchored = true,
                        CanQuery = false,
                        Parent = World.Folder,
                })
        end
        -- lac gele decoratif (disque plat, glacier)
        local lakeSpot = propSpot(rng, startZ, endZ, 44, 56)
        makePart({
                Name = "FrozenLake",
                Shape = Enum.PartType.Cylinder,
                Size = Vector3.new(0.3, 15, 15),
                Color = Color3.fromRGB(205, 230, 245),
                Material = Enum.Material.Ice,
                Transparency = 0.25,
                CFrame = CFrame.new(lakeSpot + Vector3.new(0, 0.16, 0)) * CFrame.Angles(0, 0, math.rad(90)),
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                Parent = World.Folder,
        })
end

local function maraisProps(rng: Random, startZ: number, endZ: number)
        local murkGreen = Color3.fromRGB(58, 82, 64)
        -- arbres tordus: tronc en deux segments penches + feuillage sombre
        for _ = 1, 2 do
                local spot = propSpot(rng, startZ, endZ, 48, 62)
                local yaw = math.rad(rng:NextNumber(0, 360))
                local lean = math.rad(rng:NextNumber(9, 15))
                local baseCFrame = CFrame.new(spot) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(lean, 0, 0)
                makePart({
                        Name = "SwampTrunkLower",
                        Size = Vector3.new(1.9, 6, 1.9),
                        Color = Config.Theme.WoodDark,
                        Material = Enum.Material.Wood,
                        CFrame = baseCFrame * CFrame.new(0, 3, 0),
                        Anchored = true,
                        Parent = World.Folder,
                })
                local upperCFrame = baseCFrame * CFrame.new(0, 5.75, 0)
                makePart({
                        Name = "SwampTrunkUpper",
                        Size = Vector3.new(1.6, 5.5, 1.6),
                        Color = Config.Theme.WoodDark,
                        Material = Enum.Material.Wood,
                        CFrame = upperCFrame * CFrame.Angles(lean, 0, 0),
                        Anchored = true,
                        CanQuery = false,
                        Parent = World.Folder,
                })
                makePart({
                        Name = "SwampFoliage",
                        Shape = Enum.PartType.Ball,
                        Size = Vector3.new(6.4, 6.4, 6.4),
                        Color = murkGreen,
                        Material = Enum.Material.Grass,
                        CFrame = upperCFrame * CFrame.Angles(lean, 0, 0) * CFrame.new(0, 3.9, 0),
                        Anchored = true,
                        CanQuery = false,
                        Parent = World.Folder,
                })
        end
        -- nenuphars sur patch d'eau sombre
        local padSpot = propSpot(rng, startZ, endZ, 44, 58)
        makePart({
                Name = "DarkWater",
                Shape = Enum.PartType.Cylinder,
                Size = Vector3.new(0.16, 9, 9),
                Color = Color3.fromRGB(52, 88, 78),
                Material = Enum.Material.SmoothPlastic,
                Transparency = 0.15,
                CFrame = CFrame.new(padSpot + Vector3.new(0, 0.09, 0)) * CFrame.Angles(0, 0, math.rad(90)),
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                Parent = World.Folder,
        })
        for _, pad in ipairs({ { 2.6, -2.4, 1.2 }, { 2, 2, -1.6 } }) do
                makePart({
                        Name = "LilyPad",
                        Shape = Enum.PartType.Cylinder,
                        Size = Vector3.new(0.12, pad[1], pad[1]),
                        Color = Color3.fromRGB(95, 150, 90),
                        Material = Enum.Material.Grass,
                        CFrame = CFrame.new(padSpot + Vector3.new(pad[2], 0.2, pad[3])) * CFrame.Angles(0, 0, math.rad(90)),
                        Anchored = true,
                        CanQuery = false,
                        Parent = World.Folder,
                })
        end
        -- epave de barque: deux bordages en V + banc
        local boatSpot = propSpot(rng, startZ, endZ, 46, 58)
        local boatYaw = math.rad(rng:NextNumber(0, 360))
        local boatBase = CFrame.new(boatSpot + Vector3.new(0, 1.1, 0)) * CFrame.Angles(0, boatYaw, 0)
        makePart({
                Name = "BoatHullLeft",
                Size = Vector3.new(1.3, 0.5, 7.5),
                Color = Config.Theme.Wood,
                Material = Enum.Material.Wood,
                CFrame = boatBase * CFrame.new(-1.1, 0.35, 0) * CFrame.Angles(0, 0, math.rad(-24)),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
        makePart({
                Name = "BoatHullRight",
                Size = Vector3.new(1.3, 0.5, 7.5),
                Color = Config.Theme.Wood,
                Material = Enum.Material.Wood,
                CFrame = boatBase * CFrame.new(1.1, 0.35, 0) * CFrame.Angles(0, 0, math.rad(24)),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
        makePart({
                Name = "BoatSeat",
                Size = Vector3.new(2.8, 0.4, 1.4),
                Color = Config.Theme.WoodDark,
                Material = Enum.Material.Wood,
                CFrame = boatBase * CFrame.new(0, 0.9, 0.8),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
end

local function decorateProps(zoneIndex: number, startZ: number, endZ: number)
        local rng = Random.new(zoneIndex * 31 + 5)
        if zoneIndex == 1 then
                prairieProps(rng, startZ, endZ)
        elseif zoneIndex == 2 then
                savaneProps(rng, startZ, endZ)
        elseif zoneIndex == 3 then
                jungleProps(rng, startZ, endZ)
        elseif zoneIndex == 4 then
                desertProps(rng, startZ, endZ)
        elseif zoneIndex == 5 then
                toundraProps(rng, startZ, endZ)
        elseif zoneIndex == 6 then
                maraisProps(rng, startZ, endZ)
        end
end

--------------------------------------------------------------------
-- Zone ambience: one discreet emitter per biome (low rate, short range)
--------------------------------------------------------------------

local function buildZoneAmbience(zoneIndex: number, startZ: number, endZ: number)
        local holder = makePart({
                Name = "ZoneAmbience" .. zoneIndex,
                Size = Vector3.new(110, 4, 150),
                Transparency = 1,
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                CanTouch = false,
                CastShadow = false,
                Position = Vector3.new(0, 9, startZ + Config.Game.ZoneLength / 2),
                Parent = World.Folder,
        })
        local props: { [string]: any } = {
                Rate = 5,
                EmissionDistance = 90,
        }
        if zoneIndex == 1 then
                -- papillons blancs, lents et virevoltants
                props.Color = ColorSequence.new(Color3.fromRGB(250, 250, 242))
                props.Size = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.8),
                        NumberSequenceKeypoint.new(1, 0.5),
                })
                props.Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.35),
                        NumberSequenceKeypoint.new(0.8, 0.7),
                        NumberSequenceKeypoint.new(1, 1),
                })
                props.Lifetime = NumberRange.new(4, 6)
                props.Speed = NumberRange.new(1.5, 3)
                props.SpreadAngle = Vector2.new(180, 180)
                props.RotSpeed = NumberRange.new(-120, 120)
                props.Drag = 1.2
                props.Rate = 5
        elseif zoneIndex == 2 then
                -- poussieres dorees qui montent
                props.Color = ColorSequence.new(Color3.fromRGB(232, 200, 130))
                props.Size = NumberSequence.new(1.1)
                props.Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.55),
                        NumberSequenceKeypoint.new(1, 1),
                })
                props.Lifetime = NumberRange.new(5, 7)
                props.Speed = NumberRange.new(0.5, 1.5)
                props.Acceleration = Vector3.new(0, 0.8, 0)
                props.Rate = 6
        elseif zoneIndex == 3 then
                -- feuilles qui tombent
                props.Color = ColorSequence.new(Color3.fromRGB(85, 150, 70), Color3.fromRGB(45, 110, 55))
                props.Size = NumberSequence.new(0.9)
                props.Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.3),
                        NumberSequenceKeypoint.new(0.85, 0.8),
                        NumberSequenceKeypoint.new(1, 1),
                })
                props.Lifetime = NumberRange.new(5, 7)
                props.Speed = NumberRange.new(2, 4)
                props.EmissionDirection = Enum.NormalId.Bottom
                props.Acceleration = Vector3.new(0, -3, 0)
                props.Rotation = NumberRange.new(-180, 180)
                props.RotSpeed = NumberRange.new(-150, 150)
                props.Rate = 6
        elseif zoneIndex == 4 then
                -- brume de chaleur, tres discrete, montante
                props.Color = ColorSequence.new(Color3.fromRGB(235, 215, 180))
                props.Size = NumberSequence.new(6)
                props.Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.85),
                        NumberSequenceKeypoint.new(1, 1),
                })
                props.Lifetime = NumberRange.new(4, 6)
                props.Speed = NumberRange.new(1, 2)
                props.EmissionDirection = Enum.NormalId.Top
                props.Acceleration = Vector3.new(0, 1.2, 0)
                props.Rate = 5
        elseif zoneIndex == 5 then
                -- flocons de neige
                props.Color = ColorSequence.new(Color3.fromRGB(245, 250, 255))
                props.Size = NumberSequence.new(0.5)
                props.Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.25),
                        NumberSequenceKeypoint.new(0.9, 0.7),
                        NumberSequenceKeypoint.new(1, 1),
                })
                props.Lifetime = NumberRange.new(6, 8)
                props.Speed = NumberRange.new(2, 4)
                props.EmissionDirection = Enum.NormalId.Bottom
                props.Acceleration = Vector3.new(0, -2.5, 0)
                props.Drag = 0.5
                props.Rate = 14
        elseif zoneIndex == 6 then
                -- lucioles vert doux, scintillement via Transparency sequence
                props.Color = ColorSequence.new(Color3.fromRGB(150, 230, 140))
                props.Size = NumberSequence.new(0.7)
                props.Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.3),
                        NumberSequenceKeypoint.new(0.3, 0.75),
                        NumberSequenceKeypoint.new(0.5, 0.15),
                        NumberSequenceKeypoint.new(0.75, 0.7),
                        NumberSequenceKeypoint.new(1, 1),
                })
                props.LightEmission = 0.2
                props.Lifetime = NumberRange.new(5, 8)
                props.Speed = NumberRange.new(0.5, 1.5)
                props.Acceleration = Vector3.new(0, 0.6, 0)
                props.Rate = 4
        end
        Util.Make("ParticleEmitter", props)
end

local function decorateZone(zoneIndex: number, zoneStartZ: number, zoneEndZ: number)
        local zone = Config.Zones[zoneIndex]
        local decorZones = { 1, 2, 3, 4, 5, 6 }
        if not table.find(decorZones, zoneIndex) then
                return
        end
        local seeded = Random.new(zoneIndex * 7)
        for _ = 1, 12 do
                local side = -1
                if seeded:NextInteger(0, 1) == 1 then
                        side = 1
                end
                local x = side * seeded:NextNumber(52, 66)
                local z = seeded:NextNumber(zoneStartZ + 10, zoneEndZ - 10)
                local position = Vector3.new(x, 4, z)
                if zoneIndex == 4 then
                        cactus(position, seeded:NextNumber(0.7, 1.3))
                elseif zoneIndex == 6 then
                        reed(position)
                else
                        tree(zone, position, seeded:NextNumber(0.7, 1.4))
                end
        end
        for _ = 1, 5 do
                local sideSign = -1
                if seeded:NextInteger(0, 1) == 1 then
                        sideSign = 1
                end
                local x = sideSign * seeded:NextNumber(45, 62)
                local z = seeded:NextNumber(zoneStartZ + 15, zoneEndZ - 15)
                rock(Vector3.new(x, 1.5, z), seeded:NextNumber(0.6, 1.6), Config.Theme.Stone)
        end
end

--------------------------------------------------------------------
-- Plaza + ranches
--------------------------------------------------------------------

-- signature d'entree: grand panneau WAVE HUNT + deux panneaux directionnels
-- (bois Theme.Wood, lettrage Accent/PanelText, GothamBlack — aucun neon)
local function buildPlazaSignage()
        local theme = Config.Theme
        for _, dx in ipairs({ -7.5, 7.5 }) do
                makePart({
                        Name = "WelcomePost",
                        Size = Vector3.new(1.2, 8, 1.2),
                        Color = theme.WoodDark,
                        Material = Enum.Material.Wood,
                        Position = Vector3.new(dx, GY + 4, -10),
                        Anchored = true,
                        Parent = World.Folder,
                })
        end
        local welcomeBoard = makePart({
                Name = "WelcomeBoard",
                Size = Vector3.new(18, 5.2, 0.8),
                Color = theme.Wood,
                Material = Enum.Material.Wood,
                Position = Vector3.new(0, GY + 6.7, -10),
                Anchored = true,
                Parent = World.Folder,
        })
        makePart({
                Name = "WelcomeTrim",
                Size = Vector3.new(18.6, 0.6, 0.9),
                Color = theme.Accent,
                Material = Enum.Material.WoodPlanks,
                Position = Vector3.new(0, GY + 9.5, -10),
                Anchored = true,
                CanQuery = false,
                Parent = World.Folder,
        })
        local welcomeGui = Util.Make("SurfaceGui", { Face = Enum.NormalId.Front, Parent = welcomeBoard })
        newLabel({
                Name = "Title",
                Size = UDim2.new(1, -24, 0.58, 0),
                Position = UDim2.new(0, 12, 0.08, 0),
                BackgroundTransparency = 1,
                Text = "WAVE HUNT",
                TextColor3 = theme.Accent,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = welcomeGui,
        })
        newLabel({
                Name = "Subtitle",
                Size = UDim2.new(1, -24, 0.2, 0),
                Position = UDim2.new(0, 12, 0.72, 0),
                BackgroundTransparency = 1,
                Text = "SURVIS A LA VAGUE - REFUGE-TOI VITE",
                TextColor3 = theme.PanelText,
                TextScaled = true,
                Font = Enum.Font.Gotham,
                Parent = welcomeGui,
        })
        for _, sx in ipairs({ -18, 18 }) do
                makePart({
                        Name = "DirectionPost",
                        Size = Vector3.new(0.9, 5.4, 0.9),
                        Color = theme.WoodDark,
                        Material = Enum.Material.Wood,
                        Position = Vector3.new(sx, GY + 2.7, -5),
                        Anchored = true,
                        Parent = World.Folder,
                })
                local directionBoard = makePart({
                        Name = "DirectionBoard",
                        Size = Vector3.new(7.5, 2.2, 0.5),
                        Color = theme.Wood,
                        Material = Enum.Material.Wood,
                        Position = Vector3.new(sx, GY + 4.7, -5),
                        Anchored = true,
                        Parent = World.Folder,
                })
                local directionGui = Util.Make("SurfaceGui", { Face = Enum.NormalId.Front, Parent = directionBoard })
                newLabel({
                        Name = "Label",
                        Size = UDim2.new(1, -8, 1, -8),
                        BackgroundTransparency = 1,
                        Text = "ZONES ->",
                        TextColor3 = theme.PanelText,
                        TextScaled = true,
                        Font = Enum.Font.GothamBlack,
                        Parent = directionGui,
                })
        end
end

local function buildRanch(index: number, center: Vector3, facing: number)
        local theme = Config.Theme
        local ranchFolder = Util.Make("Model", { Name = "Ranch" .. index, Parent = World.Folder })

        local floor = makePart({
                Name = "Floor",
                Size = Vector3.new(38, 1, 26),
                Color = theme.RanchFloor,
                Material = Enum.Material.WoodPlanks,
                Position = center,
                Anchored = true,
                Parent = ranchFolder,
        })

        -- enclosure slot area (rear half): fence posts + slot pads
        local slotsFolder = Util.Make("Folder", { Name = "Slots", Parent = ranchFolder })
        local rearCenter = center + Vector3.new(0, 0, facing * 6)
        local fenceColor = theme.FenceWood
        local fencePosts = {
                { -12.5, 12.5 }, { -12.5, 0 }, { -12.5, -12.5 },
                { 12.5, 12.5 }, { 12.5, 0 }, { 12.5, -12.5 },
        }
        for _, p in ipairs(fencePosts) do
                makePart({
                        Name = "FencePost",
                        Size = Vector3.new(1, 6, 1),
                        Color = fenceColor,
                        Material = Enum.Material.WoodPlanks,
                        Position = rearCenter + Vector3.new(p[1], 3, p[2] * facing),
                        Anchored = true,
                        Parent = slotsFolder,
                })
        end
        for _, xOff in ipairs({ -12.5, 0, 12.5 }) do
                makePart({
                        Name = "FenceRail",
                        Size = Vector3.new(26, 0.6, 0.6),
                        Color = fenceColor,
                        Material = Enum.Material.WoodPlanks,
                        Position = rearCenter + Vector3.new(xOff * 0 + 0, 5, 12.5 * facing),
                        Anchored = true,
                        Parent = slotsFolder,
                })
        end

        -- claim pad (front, plaza-facing)
        local claimPad = makePart({
                Name = "ClaimPad",
                Size = Vector3.new(9, 0.4, 9),
                Color = theme.ClaimPad,
                Material = Enum.Material.SmoothPlastic,
                Position = center - Vector3.new(0, 0, facing * 9),
                Anchored = true,
                Parent = ranchFolder,
        })
        Util.Make("SurfaceGui", {
                Face = Enum.NormalId.Top,
                Parent = claimPad,
        }, nil)
        local claimLabel = newLabel({
                Name = "ClaimLabel",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "RANCH " .. index,
                TextColor3 = Color3.fromRGB(255, 255, 255),
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = claimPad:FindFirstChildOfClass("SurfaceGui"),
        })

        -- collection pad (deliver catches here)
        local collectionPad = makePart({
                Name = "CollectionPad",
                Size = Vector3.new(7, 0.4, 7),
                Color = theme.SellPad,
                Material = Enum.Material.SmoothPlastic,
                Position = center - Vector3.new(13, 0, facing * 3),
                Anchored = true,
                Parent = ranchFolder,
        })
        local collectGui = Util.Make("SurfaceGui", { Face = Enum.NormalId.Top, Parent = collectionPad })
        newLabel({
                Name = "Label",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "LIVRAISON",
                TextColor3 = Color3.fromRGB(255, 255, 255),
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                Parent = collectGui,
        })

        -- dummy pad (training)
        local dummyPad = makePart({
                Name = "DummyPad",
                Size = Vector3.new(7, 0.4, 7),
                Color = theme.DummyPad,
                Material = Enum.Material.SmoothPlastic,
                Position = center + Vector3.new(13, 0, -facing * 3),
                Anchored = true,
                Parent = ranchFolder,
        })

        -- treadmill strip
        local treadmill = makePart({
                Name = "Treadmill",
                Size = Vector3.new(4, 0.5, 14),
                Color = theme.Stone,
                Material = Enum.Material.Concrete,
                Position = center + Vector3.new(13, 0.25, facing * 8),
                Anchored = true,
                Parent = ranchFolder,
        })

        -- owner sign
        local signPost = makePart({
                Name = "SignPost",
                Size = Vector3.new(0.8, 7, 0.8),
                Color = theme.WoodDark,
                Material = Enum.Material.Wood,
                Position = center + Vector3.new(-15, 3.5, -facing * 10),
                Anchored = true,
                Parent = ranchFolder,
        })
        local signBoard = makePart({
                Name = "SignBoard",
                Size = Vector3.new(7, 2.2, 0.4),
                Color = theme.OwnerSign,
                Material = Enum.Material.Wood,
                Position = signPost.Position + Vector3.new(3.5, 5.2, 0),
                Anchored = true,
                Parent = ranchFolder,
        })
        local signGui = Util.Make("SurfaceGui", { Face = Enum.NormalId.Front, Parent = signBoard })
        local signLabel = newLabel({
                Name = "SignLabel",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "LIBRE",
                TextColor3 = Color3.fromRGB(60, 60, 60),
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                Parent = signGui,
        })

        local ranch = {
                Index = index,
                Folder = ranchFolder,
                Floor = floor,
                ClaimPad = claimPad,
                ClaimLabel = claimLabel,
                CollectionPad = collectionPad,
                DummyPad = dummyPad,
                Treadmill = treadmill,
                SignLabel = signLabel,
                SlotsFolder = slotsFolder,
                Owner = nil,
                Center = center,
        }
        World.Ranches[index] = ranch
        return ranch
end

local function buildPlaza()
        local theme = Config.Theme
        local plazaLength = Config.Game.PlazaLength
        local half = Config.Game.CorridorWidth / 2

        makePart({
                Name = "PlazaFloor",
                Size = Vector3.new(Config.Game.CorridorWidth + 24, 2, plazaLength),
                Color = theme.Plaza,
                Material = Enum.Material.Concrete,
                Position = Vector3.new(0, -0.5, -plazaLength / 2),
                Anchored = true,
                Parent = World.Folder,
        })

        -- central fountain-ish statue: the WAVE obelisk (brand landmark)
        local obelisk = makePart({
                Name = "Obelisk",
                Size = Vector3.new(6, 26, 6),
                Color = theme.PrimaryDark,
                Material = Enum.Material.Slate,
                Position = Vector3.new(0, 13, -plazaLength / 2),
                Anchored = true,
                Parent = World.Folder,
        })
        makePart({
                Name = "ObeliskTip",
                Size = Vector3.new(3, 3, 3),
                Color = theme.Accent,
                Material = Enum.Material.Metal,
                Position = obelisk.Position + Vector3.new(0, 14.5, 0),
                Anchored = true,
                Parent = World.Folder,
        })

        -- shared sell pad near the obelisk
        local sellPad = makePart({
                Name = "SellPad",
                Size = Vector3.new(10, 0.4, 10),
                Color = theme.SellPad,
                Material = Enum.Material.SmoothPlastic,
                Position = Vector3.new(0, 0.2, -plazaLength / 2 - 0.0 + 14),
                Anchored = true,
                Parent = World.Folder,
        })
        local sellGui = Util.Make("SurfaceGui", { Face = Enum.NormalId.Top, Parent = sellPad })
        newLabel({
                Name = "Label",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "VENTE",
                TextColor3 = Color3.fromRGB(255, 255, 255),
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = sellGui,
        })
        World.SellPad = sellPad

        -- free chest pad (boost chest, like the reference's acquisition hook)
        local chestPad = makePart({
                Name = "FreeChestPad",
                Size = Vector3.new(8, 0.4, 8),
                Color = theme.Accent,
                Material = Enum.Material.SmoothPlastic,
                Position = Vector3.new(24, 0.2, -plazaLength / 2 + 14),
                Anchored = true,
                Parent = World.Folder,
        })
        World.FreeChestPad = chestPad

        -- ranches: 2 rows (X = +/-45), 4 columns along Z
        local colZ = { -15, -45, -75, -105 }
        for col = 1, 4 do
                local z = colZ[col]
                buildRanch(col, Vector3.new(-45, 0.5, z), 1)
                buildRanch(col + 4, Vector3.new(45, 0.5, z), 1)
        end

        -- back wall + side walls of the plaza
        makePart({
                Name = "PlazaBackWall",
                Size = Vector3.new(Config.Game.CorridorWidth + 24, Config.Game.WallHeight, 4),
                Color = theme.Stone,
                Material = Enum.Material.Concrete,
                Position = Vector3.new(0, Config.Game.WallHeight / 2, -plazaLength - 2),
                Anchored = true,
                Parent = World.Folder,
        })

        -- spawn
        Util.Make("SpawnLocation", {
                Name = "Spawn",
                Size = Vector3.new(12, 1, 12),
                Color = theme.PlazaAccent,
                Material = Enum.Material.Concrete,
                Position = Vector3.new(0, 0.5, -plazaLength + 22),
                Anchored = true,
                Neutral = true,
                Parent = World.Folder,
        })

        buildPlazaSignage()
end

--------------------------------------------------------------------
-- Corridor: zones, walls, gates, refuges
--------------------------------------------------------------------

local function buildZone(index: number)
        local zone = Config.Zones[index]
        local startZ = (index - 1) * Config.Game.ZoneLength
        local endZ = startZ + Config.Game.ZoneLength
        local half = Config.Game.CorridorWidth / 2
        local theme = Config.Theme

        makePart({
                Name = "Ground" .. index,
                Size = Vector3.new(Config.Game.CorridorWidth, 2, Config.Game.ZoneLength),
                Color = zone.Ground,
                Material = materialForGround(zone),
                Position = Vector3.new(0, -0.5, startZ + Config.Game.ZoneLength / 2),
                Anchored = true,
                Parent = World.Folder,
        })

        -- biome name stone on the ground at zone entrance
        local plateGui2 = makePart({
                Name = "ZonePlate" .. index,
                Size = Vector3.new(24, 0.4, 6),
                Color = theme.Stone,
                Material = Enum.Material.Concrete,
                Position = Vector3.new(0, 0.2, startZ + 8),
                Anchored = true,
                Parent = World.Folder,
        })
        local plateGui = Util.Make("SurfaceGui", { Face = Enum.NormalId.Top, Parent = plateGui2 })
        newLabel({
                Name = "ZoneLabel",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = zone.Name:upper(),
                TextColor3 = Color3.fromRGB(255, 255, 255),
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = plateGui,
        })

        decorateZone(index, startZ, endZ)
        decorateProps(index, startZ, endZ)
        buildZoneAmbience(index, startZ, endZ)
end

local function buildCorridorWalls()
        local theme = Config.Theme
        local half = Config.Game.CorridorWidth / 2
        local totalLength = Config.Game.ZoneCount * Config.Game.ZoneLength
        for _, side in ipairs({ -1, 1 }) do
                makePart({
                        Name = "CorridorWall" .. sideLabel(side),
                        Size = Vector3.new(Config.Game.WallThickness, Config.Game.WallHeight, totalLength),
                        Color = theme.Stone,
                        Material = Enum.Material.Concrete,
                        Position = Vector3.new(side * (half + 2), Config.Game.WallHeight / 2, totalLength / 2),
                        Anchored = true,
                        Parent = World.Folder,
                })
        end
        -- far end wall
        makePart({
                Name = "FarWall",
                Size = Vector3.new(Config.Game.CorridorWidth, Config.Game.WallHeight, Config.Game.WallThickness),
                Color = theme.Stone,
                Material = Enum.Material.Concrete,
                Position = Vector3.new(0, Config.Game.WallHeight / 2, totalLength + 2),
                Anchored = true,
                Parent = World.Folder,
        })
end

local function buildGates()
        local theme = Config.Theme
        local gates = {}
        for index = 2, Config.Game.ZoneCount do
                local zone = Config.Zones[index]
                local z = (index - 1) * Config.Game.ZoneLength
                local half = Config.Game.CorridorWidth / 2
                local gate = Util.Make("Model", { Name = "Gate" .. index, Parent = World.Folder })

                for _, side in ipairs({ -1, 1 }) do
                        makePart({
                                Name = "Pillar",
                                Size = Vector3.new(4, Config.Game.WallHeight + 4, 4),
                                Color = theme.Stone,
                                Material = Enum.Material.Concrete,
                                Position = Vector3.new(side * (half - 2), (Config.Game.WallHeight + 4) / 2, z),
                                Anchored = true,
                                Parent = gate,
                        })
                end
                local beam = makePart({
                        Name = "Beam",
                        Size = Vector3.new(Config.Game.CorridorWidth, 3, 3),
                        Color = theme.Wood,
                        Material = Enum.Material.Wood,
                        Position = Vector3.new(0, Config.Game.WallHeight + 4, z),
                        Anchored = true,
                        Parent = gate,
                })
                local beamGui = Util.Make("SurfaceGui", { Face = Enum.NormalId.Front, Parent = beam })
                newLabel({
                        Name = "Sign",
                        Size = UDim2.new(1, 0, 1, 0),
                        BackgroundTransparency = 1,
                        Text = zone.Name:upper() .. "  -  PORTEE " .. Util.Comma(zone.RangeRequired),
                        TextColor3 = Color3.fromRGB(255, 255, 255),
                        TextScaled = true,
                        Font = Enum.Font.GothamBlack,
                        Parent = beamGui,
                })

                -- range barrier (disabled when TrainingService unlocks the zone)
                local barrier = makePart({
                        Name = "Barrier",
                        Size = Vector3.new(Config.Game.CorridorWidth - 8, Config.Game.WallHeight, 1),
                        Color = zone.Accent,
                        Material = Enum.Material.SmoothPlastic,
                        Transparency = 0.75,
                        Position = Vector3.new(0, Config.Game.WallHeight / 2, z),
                        Anchored = true,
                        CanCollide = true,
                        Parent = gate,
                })

                table.insert(gates, { Zone = index, Barrier = barrier, Beam = beam })
        end
        World.Gates = gates
end

local function buildRefuges()
        local theme = Config.Theme
        local refuges = {}
        local totalLength = Config.Game.ZoneCount * Config.Game.ZoneLength
        local half = Config.Game.CorridorWidth / 2
        local spacing = Config.Refuges.Spacing
        local z = spacing / 2
        while z < totalLength do
                for _, side in ipairs({ -1, 1 }) do
                        local folder = Util.Make("Model", { Name = "Refuge", Parent = World.Folder })
                        local mouthX = side * (half - Config.Refuges.Depth / 2 - 2)
                        makePart({
                                Name = "Floor",
                                Size = Vector3.new(Config.Refuges.Depth, 1, Config.Refuges.Width),
                                Color = theme.Stone,
                                Material = Enum.Material.Concrete,
                                Position = Vector3.new(mouthX, -Config.Refuges.WallLip - 1, z),
                                Anchored = true,
                                Parent = folder,
                        })
                        -- sunken walls on 3 sides (open toward the corridor center)
                        makePart({
                                Name = "WallBack",
                                Size = Vector3.new(2, Config.Game.WallHeight, Config.Refuges.Width),
                                Color = theme.Stone,
                                Material = Enum.Material.Concrete,
                                Position = Vector3.new(mouthX + side * (Config.Refuges.Depth / 2), Config.Game.WallHeight / 2 - Config.Refuges.WallLip, z),
                                Anchored = true,
                                Parent = folder,
                        })
                        for _, dz in ipairs({ -1, 1 }) do
                                makePart({
                                        Name = "WallSide",
                                        Size = Vector3.new(Config.Refuges.Depth, Config.Game.WallHeight, 2),
                                        Color = theme.Stone,
                                        Material = Enum.Material.Concrete,
                                        Position = Vector3.new(mouthX, Config.Game.WallHeight / 2 - Config.Refuges.WallLip, z + dz * (Config.Refuges.Width / 2)),
                                        Anchored = true,
                                        Parent = folder,
                                })
                        end
                        -- lantern marker (warm, no neon) on its pole + warm beacon light
                        local lantern = makePart({
                                Name = "Lantern",
                                Shape = Enum.PartType.Ball,
                                Size = Vector3.new(1.6, 1.6, 1.6),
                                Color = theme.Accent,
                                Material = Enum.Material.Metal,
                                Position = Vector3.new(mouthX, 2, z),
                                Anchored = true,
                                CanCollide = false,
                                Parent = folder,
                        })
                        Util.Make("PointLight", {
                                Color = Color3.fromRGB(255, 190, 120),
                                Range = 22,
                                Brightness = 0.6,
                                Shadows = false,
                                Parent = lantern,
                        })
                        makePart({
                                Name = "LanternPole",
                                Size = Vector3.new(0.45, 4.7, 0.45),
                                Color = theme.WoodDark,
                                Material = Enum.Material.Wood,
                                Position = Vector3.new(mouthX, -1.15, z),
                                Anchored = true,
                                CanCollide = false,
                                CanQuery = false,
                                Parent = folder,
                        })
                        -- banner pole: fanion takes the accent of the NEXT zone down the corridor
                        local bannerX = mouthX - side * (Config.Refuges.Depth / 2 + 2.5)
                        local bannerZ = z + (Config.Refuges.Width / 2 - 2)
                        makePart({
                                Name = "BannerPole",
                                Size = Vector3.new(0.45, 8.5, 0.45),
                                Color = theme.WoodDark,
                                Material = Enum.Material.Wood,
                                Position = Vector3.new(bannerX, 4.25, bannerZ),
                                Anchored = true,
                                CanCollide = false,
                                CanQuery = false,
                                Parent = folder,
                        })
                        local flagZone = math.clamp(math.floor(z / Config.Game.ZoneLength) + 2, 1, Config.Game.ZoneCount)
                        makePart({
                                Name = "BannerFlag",
                                Size = Vector3.new(1.5, 1.1, 0.15),
                                Color = Config.Zones[flagZone].Accent,
                                Material = Enum.Material.SmoothPlastic,
                                Position = Vector3.new(bannerX - side * 0.9, 7.6, bannerZ),
                                Anchored = true,
                                CanCollide = false,
                                CanQuery = false,
                                Parent = folder,
                        })
                        -- discreet REFUGE marking on the alcove floor
                        local refugePlate = makePart({
                                Name = "RefugePlate",
                                Size = Vector3.new(6.5, 0.25, 2.8),
                                Color = theme.Background,
                                Material = Enum.Material.SmoothPlastic,
                                Position = Vector3.new(mouthX - side * 5.5, -3.35, z),
                                Anchored = true,
                                CanCollide = false,
                                CanQuery = false,
                                Parent = folder,
                        })
                        local refugeGui = Util.Make("SurfaceGui", { Face = Enum.NormalId.Top, Parent = refugePlate })
                        newLabel({
                                Name = "RefugeLabel",
                                Size = UDim2.new(1, -6, 1, -6),
                                BackgroundTransparency = 1,
                                Text = "REFUGE",
                                TextColor3 = theme.Accent,
                                TextScaled = true,
                                Font = Enum.Font.GothamBlack,
                                Parent = refugeGui,
                        })
                        table.insert(refuges, {
                                Center = Vector3.new(mouthX, -Config.Refuges.WallLip, z),
                                RadiusX = Config.Refuges.Depth / 2 + 3,
                                RadiusZ = Config.Refuges.Width / 2 + 3,
                        })
                end
                z += spacing
        end
        World.Refuges = refuges
end

--------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------

function MapService.Init()
        World = {
                Folder = Util.Make("Folder", { Name = "WaveHuntWorld", Parent = workspace }),
                Ranches = {},
                Gates = {},
                Refuges = {},
        }
        buildLighting()
        buildPlaza()
        for index = 1, Config.Game.ZoneCount do
                buildZone(index)
        end
        buildCorridorWalls()
        buildGates()
        buildRefuges()
end

function MapService.GetWorld(): { [string]: any }
        return World
end

function MapService.IsInRefuge(position: Vector3): boolean
        for _, refuge in ipairs(World.Refuges) do
                local dx = math.abs(position.X - refuge.Center.X)
                local dz = math.abs(position.Z - refuge.Center.Z)
                if position.Y <= 2 and dx <= refuge.RadiusX and dz <= refuge.RadiusZ then
                        return true
                end
        end
        return false
end

function MapService.ZoneAt(position: Vector3): number
        local z = position.Z
        if z < 0 then
                return 0 -- plaza
        end
        local zone = math.floor(z / Config.Game.ZoneLength) + 1
        return math.clamp(zone, 1, Config.Game.ZoneCount)
end

function MapService.GetRanchFor(player: Player): any
        for _, ranch in ipairs(World.Ranches) do
                if ranch.Owner == player then
                        return ranch
                end
        end
        return nil
end

return MapService
