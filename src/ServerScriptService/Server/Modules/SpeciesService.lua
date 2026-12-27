--!strict
-- WAVE HUNT — SpeciesService: wild spawning, procedural creature builds,
-- wandering, billboards, mystery crates, wave sweeps.
-- One Heartbeat loop steps every wild animal (anchored, CFrame-animated).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local SpeciesService = {}

local Services: { [string]: any } = {}

local nextId = 1

local animals: { [number]: { [string]: any } } = {}

local zoneRosters: { [number]: { { [string]: any } } } = {}

local World: { [string]: any }

--------------------------------------------------------------------
-- Creature builder (archetypes, chunky flat-color low-poly)
--------------------------------------------------------------------

local function buildCreature(species: { [string]: any }, scale: number): Model
        local model = Util.Make("Model", { Name = species.Name })
        local bodyColor = species.Body
        local accent = species.Accent
        local arch = species.Archetype
        local s = scale

        local function part(name: string, size: Vector3, color: Color3, pos: Vector3, material: Enum.Material?): Part
                local p = Util.Make("Part", {
                        Name = name,
                        Size = size,
                        Color = color,
                        Material = material or Enum.Material.SmoothPlastic,
                        Anchored = true,
                        CanCollide = false,
                        TopSurface = Enum.SurfaceType.Smooth,
                        BottomSurface = Enum.SurfaceType.Smooth,
                        Parent = model,
                })
                p.Position = pos
                return p
        end

        local primary: Part
        if arch == "Quad" then
                primary = part("Body", Vector3.new(6 * s, 4.5 * s, 9 * s), bodyColor, Vector3.new(0, 4 * s, 0))
                part("Head", Vector3.new(4 * s, 4 * s, 4 * s), bodyColor, Vector3.new(0, 6.5 * s, 5.5 * s))
                part("Snout", Vector3.new(2 * s, 1.6 * s, 1.6 * s), accent, Vector3.new(0, 5.8 * s, 7.3 * s))
                part("EyeL", Vector3.new(0.7 * s, 0.7 * s, 0.4 * s), Color3.fromRGB(30, 30, 35), Vector3.new(-1.3 * s, 7 * s, 7.3 * s))
                part("EyeR", Vector3.new(0.7 * s, 0.7 * s, 0.4 * s), Color3.fromRGB(30, 30, 35), Vector3.new(1.3 * s, 7 * s, 7.3 * s))
                part("EarL", Vector3.new(1.1 * s, 1.3 * s, 0.6 * s), accent, Vector3.new(-1.5 * s, 9 * s, 5 * s))
                part("EarR", Vector3.new(1.1 * s, 1.3 * s, 0.6 * s), accent, Vector3.new(1.5 * s, 9 * s, 5 * s))
                part("HornL", Vector3.new(0.9 * s, 2.2 * s, 0.9 * s), accent, Vector3.new(-1.4 * s, 9.6 * s, 6.2 * s))
                part("HornR", Vector3.new(0.9 * s, 2.2 * s, 0.9 * s), accent, Vector3.new(1.4 * s, 9.6 * s, 6.2 * s))
                part("Tail", Vector3.new(1.2 * s, 1.2 * s, 3 * s), accent, Vector3.new(0, 5 * s, -5.4 * s))
                for _, legPos in ipairs({ { -2, -3 }, { 2, -3 }, { -2, 3 }, { 2, 3 } }) do
                        part("Leg", Vector3.new(1.6 * s, 2 * s, 1.6 * s), accent, Vector3.new(legPos[1] * s, 1 * s, legPos[2] * s))
                end
        elseif arch == "Biped" then
                primary = part("Body", Vector3.new(5 * s, 7 * s, 4 * s), bodyColor, Vector3.new(0, 7 * s, 0))
                part("Head", Vector3.new(4 * s, 3.6 * s, 4 * s), bodyColor, Vector3.new(0, 11.5 * s, 0))
                part("Face", Vector3.new(2.8 * s, 1.4 * s, 0.5 * s), accent, Vector3.new(0, 11.4 * s, 2.1 * s))
                part("EyeL", Vector3.new(0.7 * s, 0.7 * s, 0.4 * s), Color3.fromRGB(30, 30, 35), Vector3.new(-1.1 * s, 12 * s, 2.1 * s))
                part("EyeR", Vector3.new(0.7 * s, 0.7 * s, 0.4 * s), Color3.fromRGB(30, 30, 35), Vector3.new(1.1 * s, 12 * s, 2.1 * s))
                part("ArmL", Vector3.new(1.6 * s, 5.5 * s, 1.6 * s), accent, Vector3.new(-3.4 * s, 7.5 * s, 0))
                part("ArmR", Vector3.new(1.6 * s, 5.5 * s, 1.6 * s), accent, Vector3.new(3.4 * s, 7.5 * s, 0))
                part("LegL", Vector3.new(2 * s, 3.6 * s, 2 * s), accent, Vector3.new(-1.6 * s, 1.8 * s, 0))
                part("LegR", Vector3.new(2 * s, 3.6 * s, 2 * s), accent, Vector3.new(1.6 * s, 1.8 * s, 0))
        elseif arch == "Serpent" then
                primary = part("Head", Vector3.new(3.4 * s, 3.4 * s, 4.6 * s), bodyColor, Vector3.new(0, 2.4 * s, 4 * s))
                part("EyeL", Vector3.new(0.6 * s, 0.6 * s, 0.4 * s), Color3.fromRGB(220, 70, 70), Vector3.new(-1.2 * s, 3.2 * s, 6.1 * s))
                part("EyeR", Vector3.new(0.6 * s, 0.6 * s, 0.4 * s), Color3.fromRGB(220, 70, 70), Vector3.new(1.2 * s, 3.2 * s, 6.1 * s))
                for i = 1, 5 do
                        local seg = 3.2 - i * 0.35
                        local segColor = bodyColor
                        if i % 2 == 0 then
                                segColor = accent
                        end
                        part("Seg" .. i, Vector3.new(seg * s, seg * s, 3.2 * s), segColor, Vector3.new(0, 1.8 * s, 1.6 * s - i * 3 * s))
                end
                part("Tongue", Vector3.new(0.5 * s, 0.5 * s, 1.6 * s), Color3.fromRGB(220, 90, 90), Vector3.new(0, 2.2 * s, 6.8 * s))
        elseif arch == "Bird" then
                primary = part("Body", Vector3.new(3.4 * s, 3.6 * s, 5 * s), bodyColor, Vector3.new(0, 4 * s, 0))
                part("Head", Vector3.new(2.6 * s, 2.6 * s, 2.6 * s), bodyColor, Vector3.new(0, 6.4 * s, 2.4 * s))
                part("Beak", Vector3.new(1 * s, 1 * s, 2.2 * s), accent, Vector3.new(0, 6.4 * s, 4.4 * s))
                part("EyeL", Vector3.new(0.5 * s, 0.5 * s, 0.4 * s), Color3.fromRGB(30, 30, 35), Vector3.new(-1.1 * s, 6.9 * s, 3.5 * s))
                part("EyeR", Vector3.new(0.5 * s, 0.5 * s, 0.4 * s), Color3.fromRGB(30, 30, 35), Vector3.new(1.1 * s, 6.9 * s, 3.5 * s))
                part("WingL", Vector3.new(0.7 * s, 2.4 * s, 4 * s), accent, Vector3.new(-2.2 * s, 4.6 * s, 0))
                part("WingR", Vector3.new(0.7 * s, 2.4 * s, 4 * s), accent, Vector3.new(2.2 * s, 4.6 * s, 0))
                part("LegL", Vector3.new(0.7 * s, 2.2 * s, 0.7 * s), accent, Vector3.new(-0.9 * s, 1.1 * s, 0))
                part("LegR", Vector3.new(0.7 * s, 2.2 * s, 0.7 * s), accent, Vector3.new(0.9 * s, 1.1 * s, 0))
                part("TailFeather", Vector3.new(1.6 * s, 0.7 * s, 3.2 * s), accent, Vector3.new(0, 4.2 * s, -3.8 * s))
        else -- Blob
                primary = part("Body", Vector3.new(7 * s, 5.5 * s, 7 * s), bodyColor, Vector3.new(0, 3.4 * s, 0))
                part("EyeL", Vector3.new(1 * s, 1 * s, 0.4 * s), Color3.fromRGB(25, 25, 30), Vector3.new(-1.6 * s, 4.6 * s, 3.6 * s))
                part("EyeR", Vector3.new(1 * s, 1 * s, 0.4 * s), Color3.fromRGB(25, 25, 30), Vector3.new(1.6 * s, 4.6 * s, 3.6 * s))
                part("Mouth", Vector3.new(2.4 * s, 0.8 * s, 0.4 * s), accent, Vector3.new(0, 3 * s, 3.6 * s))
                for i = 1, 6 do
                        local angle = math.rad(i * 60)
                        part("Tentacle", Vector3.new(1 * s, 3.6 * s, 1 * s), accent, Vector3.new(math.cos(angle) * 3.2 * s, 0.9 * s, math.sin(angle) * 3.2 * s))
                end
        end

        model.PrimaryPart = primary
        return model
end

--------------------------------------------------------------------
-- Billboards
--------------------------------------------------------------------

local function attachBillboard(animal: { [string]: any })
        local species = animal.Species
        local billboard = Util.Make("BillboardGui", {
                Name = "Info",
                Size = UDim2.new(0, 14 * 10, 0, 40),
                StudsOffset = Vector3.new(0, 11, 0),
                AlwaysOnTop = false,
                MaxDistance = 400,
                Parent = animal.Model.PrimaryPart,
        })
        Util.Make("TextLabel", {
                Name = "Name",
                Size = UDim2.new(1, 0, 0.55, 0),
                BackgroundTransparency = 1,
                Text = species.Name,
                TextColor3 = Util.RarityColor(species.Rarity),
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                TextStrokeTransparency = 0.4,
                Parent = billboard,
        })
        Util.Make("TextLabel", {
                Name = "Value",
                Size = UDim2.new(1, 0, 0.45, 0),
                Position = UDim2.new(0, 0, 0.55, 0),
                BackgroundTransparency = 1,
                Text = species.Rarity .. "  -  " .. Util.Short(species.Value) .. " $",
                TextColor3 = Color3.fromRGB(235, 235, 235),
                TextScaled = true,
                Font = Enum.Font.Gotham,
                TextStrokeTransparency = 0.5,
                Parent = billboard,
        })
end

--------------------------------------------------------------------
-- Spawning
--------------------------------------------------------------------

local buildMysteryCrate: (number) -> { [string]: any }

local function spawnAnimal(zoneIndex: number)
        local roster = zoneRosters[zoneIndex]
        if not roster or #roster == 0 then
                return
        end
        -- mystery crate?
        if math.random() < Config.Game.MysteryChance then
                return buildMysteryCrate(zoneIndex)
        end
        local weights = {}
        for _, s in ipairs(roster) do
                local rarityWeight = Config.RarityWeights[s.Rarity] or 0.1
                table.insert(weights, rarityWeight)
        end
        local species = roster[Util.WeightedPick(weights)]
        local scale = 0.9 + math.random() * 0.3

        local zoneStart = (zoneIndex - 1) * Config.Game.ZoneLength
        local position = Vector3.new(
                (math.random() - 0.5) * (Config.Game.CorridorWidth - 40),
                1,
                zoneStart + 12 + math.random() * (Config.Game.ZoneLength - 24)
        )

        local model = buildCreature(species, scale)
        model.Parent = World.Folder
        model:SetAttribute("AnimalId", nextId)
        model:SetAttribute("Kind", "Animal")
        model:PivotTo(CFrame.lookAt(position, position + Vector3.new(0, 0, -1)))

        local animal = {
                Id = nextId,
                Kind = "Animal",
                Model = model,
                Species = species,
                Zone = zoneIndex,
                Home = position,
                Target = position,
                NextMoveAt = 0,
                Dead = false,
        }
        nextId += 1
        animals[animal.Id] = animal
        attachBillboard(animal)
        return animal
end

local function buildMysteryCrate(zoneIndex: number): { [string]: any }
        local zoneStart = (zoneIndex - 1) * Config.Game.ZoneLength
        local position = Vector3.new(
                (math.random() - 0.5) * (Config.Game.CorridorWidth - 60),
                2,
                zoneStart + 20 + math.random() * (Config.Game.ZoneLength - 40)
        )
        local model = Util.Make("Model", { Name = "Mystery" })
        local crate = Util.Make("Part", {
                Name = "Crate",
                Size = Vector3.new(6, 6, 6),
                Color = Config.Theme.MysteryCrate,
                Material = Enum.Material.Wood,
                Anchored = true,
                CanCollide = false,
                Position = position,
                Parent = model,
        })
        Util.Make("Part", {
                Name = "Lid",
                Size = Vector3.new(6.6, 1.2, 6.6),
                Color = Config.Theme.Accent,
                Material = Enum.Material.Wood,
                Anchored = true,
                CanCollide = false,
                Position = position + Vector3.new(0, 3.4, 0),
                Parent = model,
        })
        model.PrimaryPart = crate
        model.Parent = World.Folder
        model:SetAttribute("AnimalId", nextId)
        model:SetAttribute("Kind", "Mystery")
        local animal = {
                Id = nextId,
                Kind = "Mystery",
                Model = model,
                Species = nil,
                Zone = zoneIndex,
                Home = position,
                Target = position,
                NextMoveAt = 0,
                Dead = false,
        }
        nextId += 1
        animals[animal.Id] = animal
        local billboard = Util.Make("BillboardGui", {
                Name = "Info",
                Size = UDim2.new(0, 160, 0, 30),
                StudsOffset = Vector3.new(0, 6, 0),
                AlwaysOnTop = false,
                MaxDistance = 400,
                Parent = crate,
        })
        Util.Make("TextLabel", {
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "? MYSTERE ?",
                TextColor3 = Config.Theme.MysteryCrate,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                TextStrokeTransparency = 0.3,
                Parent = billboard,
        })
        return animal
end

--------------------------------------------------------------------
-- Motion loop (all wild animals)
--------------------------------------------------------------------

local function stepAnimals(dt: number)
        local now = os.clock()
        for _, animal in pairs(animals) do
                if not animal.Dead then
                        if animal.Kind == "Mystery" then
                                local bob = math.sin(now * 2 + animal.Id) * 0.3
                                animal.Model:PivotTo(CFrame.new(animal.Home + Vector3.new(0, bob, 0)))
                        else
                                if not animal.Walking and now >= animal.NextMoveAt then
                                        local angle = math.random() * math.pi * 2
                                        local dist = math.random() * Config.Game.WildWalkRadius
                                        animal.Target = animal.Home + Vector3.new(math.cos(angle) * dist, 0, math.sin(angle) * dist)
                                        animal.Walking = true
                                end
                                local pivot = animal.Model:GetPivot()
                                local toTarget = (animal.Target - pivot.Position) * Vector3.new(1, 0, 1)
                                if toTarget.Magnitude <= 0.8 then
                                        animal.Walking = false
                                        animal.NextMoveAt = now + 1.5 + math.random() * 2.5
                                else
                                        local dir = toTarget.Unit
                                        local step = math.min(Config.Game.WildWalkSpeed * dt, toTarget.Magnitude)
                                        local newPos = pivot.Position + dir * step
                                        animal.Model:PivotTo(CFrame.lookAt(newPos, newPos + dir))
                                end
                        end
                end
        end
end

-- Wave effects
--------------------------------------------------------------------

function SpeciesService.WaveWarn(maxZone: number)
        -- animals flee toward the plaza when the klaxon sounds (drama!)
        for _, animal in pairs(animals) do
                if animal.Zone <= maxZone then
                        animal.Target = animal.Home - Vector3.new(0, 0, 60)
                        animal.NextMoveAt = 0
                        -- keep the flee target: without Walking, the wander beat
                        -- re-picks a target around Home and cancels the flee
                        animal.Walking = true
                end
        end
end

function SpeciesService.WavePassSweep(oldFront: number, newFront: number)
        for _, animal in pairs(animals) do
                if not animal.Dead then
                        local z = animal.Model:GetPivot().Position.Z
                        if z <= oldFront and z > newFront then
                                SpeciesService.Despawn(animal.Id)
                        end
                end
        end
end

--------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------

function SpeciesService.BuildCreatureFor(species: { [string]: any }, scale: number): Model
        return buildCreature(species, scale)
end

function SpeciesService.GetAnimal(id: number): { [string]: any }
        return animals[id]
end

function SpeciesService.Despawn(id: number)
        local animal = animals[id]
        if animal and not animal.Dead then
                animal.Dead = true
                local model = animal.Model
                task.spawn(function()
                        for transparency = 0, 1, 0.2 do
                                for _, p in ipairs(model:GetDescendants()) do
                                        if p:IsA("BasePart") then
                                                p.Transparency = transparency
                                        elseif p:IsA("BillboardGui") then
                                                p.Enabled = false
                                        end
                                end
                                task.wait(0.05)
                        end
                        model:Destroy()
                end)
                animals[id] = nil
        end
end

-- roll a species from a HIGHER zone (mystery reward)
function SpeciesService.RollMysterySpecies(zoneIndex: number): { [string]: any }
        local pool: { { [string]: any } } = {}
        for z = zoneIndex + 1, Config.Game.ZoneCount do
                for _, s in ipairs(zoneRosters[z] or {}) do
                        table.insert(pool, s)
                end
        end
        if #pool == 0 then
                return zoneRosters[zoneIndex][1]
        end
        return pool[math.random(#pool)]
end

function SpeciesService.Init(services: { [string]: any })
        Services = services
        World = Services.MapService.GetWorld()
        zoneRosters = {}
        for _, species in ipairs(Config.Species) do
                zoneRosters[species.Zone] = zoneRosters[species.Zone] or {}
                table.insert(zoneRosters[species.Zone], species)
        end
end

function SpeciesService.Start()
        RunService.Heartbeat:Connect(function(dt)
                stepAnimals(dt)
        end)
        task.spawn(function()
                while true do
                        task.wait(Config.Game.WildSpawnInterval)
                        for zoneIndex = 1, Config.Game.ZoneCount do
                                local count = 0
                                for _, a in pairs(animals) do
                                        if a.Zone == zoneIndex and not a.Dead then
                                                count += 1
                                        end
                                end
                                if count < Config.Game.WildCapPerZone then
                                        spawnAnimal(zoneIndex)
                                end
                        end
                end
        end)
end

return SpeciesService
