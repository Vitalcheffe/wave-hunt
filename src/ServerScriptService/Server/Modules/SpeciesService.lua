--!strict
-- WAVE HUNT — SpeciesService: wild spawning, wandering, billboards, mystery
-- crates, wave sweeps. Creature LOOKS are delegated to CreatureRecipes
-- (rich recipes per archetype + one signature per species Id, <= 22 parts).
-- One Heartbeat loop steps every wild animal (anchored, CFrame-animated):
--   * wander motion runs every frame (PivotTo on the ground pivot + gentle bob)
--   * limb/segment/pulse animation runs at 8 Hz via a time accumulator in this
--     same loop (no per-creature timers), only for animals within ~150 studs
--     of at least one player; aura dust emitters are gated at 80 studs.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))
local CreatureRecipes = require(script.Parent:WaitForChild("CreatureRecipes"))

local SpeciesService = {}

local Services: { [string]: any } = {}

local nextId = 1

local animals: { [number]: { [string]: any } } = {}

local zoneRosters: { [number]: { { [string]: any } } } = {}

local World: { [string]: any }

-- integrated server-side animation tuning
local TAU = math.pi * 2
local ANIM_INTERVAL = 0.125 -- 8 Hz accumulator (limbs, sways, pulse)
local NEAR_DIST = 150 -- limb animation only near players
local animAcc = 0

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
        -- species.Scale finally drives the silhouette (girafe, mammouth, kraken...)
        local scale = (species.Scale or 1) * (0.9 + math.random() * 0.3)

        local zoneStart = (zoneIndex - 1) * Config.Game.ZoneLength
        local position = Vector3.new(
                (math.random() - 0.5) * (Config.Game.CorridorWidth - 40),
                0.55, -- corridor floor top is Y 0.5: recipes pivot creatures at their feet
                zoneStart + 12 + math.random() * (Config.Game.ZoneLength - 24)
        )

        local anim: { [string]: any } = {}
        local model = CreatureRecipes.Build(species, scale, anim)
        model.Parent = World.Folder
        model:SetAttribute("AnimalId", nextId)
        model:SetAttribute("Kind", "Animal")
        local spawnCFrame = CFrame.lookAt(position, position + Vector3.new(0, 0, -1))
        model:PivotTo(spawnCFrame)

        local animal = {
                Id = nextId,
                Kind = "Animal",
                Model = model,
                Species = species,
                Zone = zoneIndex,
                Home = position,
                Target = position,
                BasePivot = spawnCFrame,
                Anim = anim,
                NextMoveAt = 0,
                Dead = false,
        }
        nextId += 1
        animals[animal.Id] = animal
        attachBillboard(animal)
        return animal
end

-- assigns the forward-declared local from spawnAnimal: a `local function`
-- here would SHADOW it and leave the upvalue nil (crashes the spawn loop
-- on every mystery roll in production)
function buildMysteryCrate(zoneIndex: number): { [string]: any }
        local zoneStart = (zoneIndex - 1) * Config.Game.ZoneLength
        local position = Vector3.new(
                (math.random() - 0.5) * (Config.Game.CorridorWidth - 60),
                2,
                zoneStart + 20 + math.random() * (Config.Game.ZoneLength - 40)
        )
        local model = Util.Make("Model", { Name = "Mystery" }) :: Model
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

        -- engraved rings on both side faces (8 thin segments each)
        local crateDark = Config.Theme.MysteryCrate:Lerp(Color3.new(0, 0, 0), 0.45)
        for _, face in ipairs({ -1, 1 }) do
                for i = 1, 8 do
                        local a = math.rad(i * 45)
                        local radius = 2.15
                        Util.Make("Part", {
                                Name = "Ring",
                                Size = Vector3.new(1.7, 0.28, 0.14),
                                Color = crateDark,
                                Material = Enum.Material.SmoothPlastic,
                                Anchored = true,
                                CanCollide = false,
                                CFrame = CFrame.new(
                                        position.X + math.cos(a) * radius,
                                        position.Y + math.sin(a) * radius,
                                        position.Z + face * 3.07
                                ) * CFrame.Angles(0, 0, a + math.pi / 2),
                                Parent = model,
                        })
                end
        end

        -- soft violet dust drifting above the lid (deliberately NOT flashy neon)
        local dustPoint = Util.Make("Attachment", {
                Name = "MysteryPoint",
                Position = Vector3.new(0, 4.4, 0),
                Parent = crate,
        })
        Util.Make("ParticleEmitter", {
                Name = "MysteryDust",
                Rate = 4,
                Lifetime = NumberRange.new(1.5, 2.6),
                Speed = NumberRange.new(0.4, 1.0),
                SpreadAngle = Vector2.new(18, 18),
                EmissionDirection = Enum.NormalId.Top,
                Acceleration = Vector3.new(0, 0.5, 0),
                Size = NumberSequence.new(0.5, 0),
                Transparency = NumberSequence.new(0.5, 1),
                Color = ColorSequence.new(Config.Theme.MysteryCrate),
                LightEmission = 0.2,
                LightInfluence = 1,
                RotSpeed = NumberRange.new(-30, 30),
                Parent = dustPoint,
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
                Size = UDim2.new(0, 170, 0, 34),
                StudsOffset = Vector3.new(0, 6, 0),
                AlwaysOnTop = false,
                MaxDistance = 400,
                Parent = crate,
        })
        Util.Make("TextLabel", {
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "MYSTÈRE",
                TextColor3 = Color3.fromRGB(222, 200, 240),
                TextStrokeColor3 = crateDark,
                TextStrokeTransparency = 0.2,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                Parent = billboard,
        })
        return animal
end

--------------------------------------------------------------------
-- Integrated creature animation (8 Hz, inside the movement loop)
--------------------------------------------------------------------

local function stepAnimations(now: number)
        local roots: { Vector3 } = {}
        for _, player in ipairs(Players:GetPlayers()) do
                local character = player.Character
                if character then
                        local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
                        if root then
                                table.insert(roots, root.Position)
                        end
                end
        end
        for _, animal in pairs(animals) do
                if not animal.Dead and animal.Kind ~= "Mystery" then
                        -- (mystery crates have no Anim table; alphas and animals do)
                        local anim = animal.Anim
                        if anim then
                                local pivot = animal.Model:GetPivot()
                                local dist = math.huge
                                for _, rootPos in ipairs(roots) do
                                        local d = (rootPos - pivot.Position).Magnitude
                                        if d < dist then
                                                dist = d
                                        end
                                end
                                if dist <= NEAR_DIST then
                                        for _, limb in ipairs(anim.Limbs or {}) do
                                                local amp = limb.AmpWalk
                                                if not animal.Walking then
                                                        amp = limb.AmpIdle
                                                end
                                                local a = math.sin(now * limb.Freq * TAU + limb.Phase) * amp
                                                if limb.Axis == "Z" then
                                                        limb.Part.CFrame = pivot * limb.Hip * CFrame.Angles(0, 0, a) * limb.HipInv * limb.Off
                                                elseif limb.Axis == "Y" then
                                                        limb.Part.CFrame = pivot * limb.Hip * CFrame.Angles(0, a, 0) * limb.HipInv * limb.Off
                                                else
                                                        limb.Part.CFrame = pivot * limb.Hip * CFrame.Angles(a, 0, 0) * limb.HipInv * limb.Off
                                                end
                                        end
                                        for _, sway in ipairs(anim.Sways or {}) do
                                                local d = math.sin(now * sway.Freq * TAU + sway.Phase) * sway.Amp
                                                sway.Part.CFrame = pivot * (
                                                        CFrame.new(
                                                                sway.Pos.X + sway.Dir.X * d,
                                                                sway.Pos.Y + sway.Dir.Y * d,
                                                                sway.Pos.Z + sway.Dir.Z * d
                                                        ) * sway.Rot
                                                )
                                        end
                                        local pulse = anim.Pulse
                                        if pulse then
                                                pulse.Part.Size = pulse.Base * (1 + math.sin(now * pulse.Freq * TAU) * 0.05)
                                        end
                                end
                                -- aura dust stays discreet: emitted only when a player is close
                                for _, entry in ipairs(anim.Emitters or {}) do
                                        local shouldEmit = dist <= entry.MaxDist
                                        if entry.Emitter.Enabled ~= shouldEmit then
                                                entry.Emitter.Enabled = shouldEmit
                                        end
                                end
                        end
                end
        end
end

local function bobFor(animal: { [string]: any }, now: number): number
        local anim = animal.Anim
        if not anim or not anim.Bob then
                return 0
        end
        local bob = anim.Bob
        if animal.Walking then
                return math.sin(now * bob.WalkFreq * TAU) * bob.WalkAmp
        end
        return math.sin(now * bob.IdleFreq * TAU) * bob.IdleAmp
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
                                local base = animal.BasePivot :: CFrame
                                local toTarget = (animal.Target - base.Position) * Vector3.new(1, 0, 1)
                                if toTarget.Magnitude <= 0.8 then
                                        animal.Walking = false
                                        animal.NextMoveAt = now + 1.5 + math.random() * 2.5
                                else
                                        local dir = toTarget.Unit
                                        local speed = animal.WalkSpeed or Config.Game.WildWalkSpeed
                                        local step = math.min(speed * dt, toTarget.Magnitude)
                                        local newPos = base.Position + dir * step
                                        animal.BasePivot = CFrame.lookAt(newPos, newPos + dir)
                                end
                                -- one PivotTo per frame carries wander + gentle bob together
                                animal.Model:PivotTo((animal.BasePivot :: CFrame) * CFrame.new(0, bobFor(animal, now), 0))
                        end
                end
        end
        animAcc = math.min(animAcc + dt, ANIM_INTERVAL * 2) -- clamp long hitches
        while animAcc >= ANIM_INTERVAL do
                animAcc -= ANIM_INTERVAL
                stepAnimations(now)
        end
end

--------------------------------------------------------------------
-- Material skin (shared with CaptureService for caught creatures)
--------------------------------------------------------------------

-- Standard (idx 1) keeps the original smooth colors; the other factors
-- restyle every part of the model.
function SpeciesService.ApplyMaterial(model: Model, materialIdx: number?)
        local idx = materialIdx or 1
        if idx <= 1 then
                return
        end
        local theme = Config.Theme
        for _, p in ipairs(model:GetDescendants()) do
                if p:IsA("BasePart") then
                        if idx == 2 then
                                p.Material = Enum.Material.Metal
                                p.Color = theme.MaterialSilver
                                p.Reflectance = 0.35
                        elseif idx == 3 then
                                p.Material = Enum.Material.Metal
                                p.Color = theme.MaterialGold
                                p.Reflectance = 0.5
                        elseif idx == 4 then
                                p.Material = Enum.Material.Glass
                                p.Color = theme.MaterialRuby
                                p.Transparency = 0.15
                        elseif idx == 5 then
                                p.Material = Enum.Material.ForceField
                                p.Color = theme.MaterialPrism
                        end
                end
        end
        if idx == 5 and model.PrimaryPart then
                local primary = model.PrimaryPart :: BasePart
                if not primary:FindFirstChild("PrismSparks") then
                        Util.Make("ParticleEmitter", {
                                Name = "PrismSparks",
                                Rate = 3,
                                Lifetime = NumberRange.new(0.6, 1.2),
                                Speed = NumberRange.new(0.5, 1.5),
                                SpreadAngle = Vector2.new(180, 180),
                                Size = NumberSequence.new(0.35, 0),
                                Transparency = NumberSequence.new(0.3, 1),
                                Color = ColorSequence.new(theme.MaterialPrism),
                                LightEmission = 0.6,
                                LightInfluence = 0.4,
                                Parent = primary,
                        })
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

-- Registry API for AlphaService bosses: they live in the SAME animals map
-- (one motion loop, one wave sweep) but are built and managed by their own
-- module. Register hands the entry over; NextId mints a unique id.
function SpeciesService.NextId(): number
        local id = nextId
        nextId += 1
        return id
end

function SpeciesService.Register(animal: { [string]: any })
        animals[animal.Id] = animal
end

function SpeciesService.BuildCreatureFor(species: { [string]: any }, scale: number): Model
        return CreatureRecipes.Build(species, scale, nil)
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
                                        -- alpha attempt first: a boss spawn occupies a zone slot
                                        local alpha = Services.AlphaService.MaybeSpawn(zoneIndex)
                                        if not alpha then
                                                spawnAnimal(zoneIndex)
                                        end
                                end
                        end
                end
        end)
end

return SpeciesService
