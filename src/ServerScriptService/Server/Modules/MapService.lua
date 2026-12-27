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
			-- lantern marker (warm, no neon)
			makePart({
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
