--!strict
-- WAVE HUNT — AlphaService: zone bosses (the multiplayer chase).
-- An Alpha is a powered-up variant of one of the zone's species (weighted to
-- the Legendary), visibly bigger, faster, with a live HP bar billboard. It
-- takes Config.Alphas.Hits shots to down; every hit makes it flee deeper into
-- its zone. Downed, the normal capture pipeline resolves with a guaranteed
-- material floor and value multiplier. Spawns and kills are announced
-- server-wide: everyone on the server hunts the same boss.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))
local CreatureRecipes = require(script.Parent:WaitForChild("CreatureRecipes"))

local AlphaService = {}

local Services: { [string]: any } = {}

local World: { [string]: any }

-- id -> animal entry (subset of SpeciesService's animals map)
local alphas: { [number]: { [string]: any } } = {}

-- rarity weight for the boss pick: the zone legend leads the roster
local RARITY_WEIGHT: { [string]: number } = {
        Commun = 1,
        Rare = 2,
        Epique = 3,
        Legendaire = 6,
}

--------------------------------------------------------------------
-- Boss visual: HP bar billboard above the model
--------------------------------------------------------------------

local function attachHPBillboard(animal: { [string]: any }, species: { [string]: any })
        local primary = animal.Model.PrimaryPart
        if not primary then
                return
        end
        local billboard = Util.Make("BillboardGui", {
                Name = "AlphaBar",
                Size = UDim2.new(0, 190, 0, 44),
                StudsOffset = Vector3.new(0, 13, 0),
                AlwaysOnTop = true,
                MaxDistance = 700,
                Parent = primary,
        })
        Util.Make("TextLabel", {
                Name = "Title",
                Size = UDim2.new(1, 0, 0, 18),
                BackgroundTransparency = 1,
                Text = "ALPHA " .. species.Name,
                TextColor3 = Util.RarityColor(species.Rarity),
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                TextStrokeTransparency = 0.25,
                Parent = billboard,
        })
        local barBack = Util.Make("Frame", {
                Name = "BarBack",
                Size = UDim2.new(1, -8, 0, 12),
                Position = UDim2.new(0, 4, 0, 24),
                BackgroundColor3 = Color3.fromRGB(35, 30, 30),
                BackgroundTransparency = 0.15,
                Parent = billboard,
        })
        Util.Make("UICorner", { CornerRadius = UDim.new(1, 0), Parent = barBack })
        local fill = Util.Make("Frame", {
                Name = "Fill",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundColor3 = Color3.fromRGB(190, 45, 75),
                Parent = barBack,
        })
        Util.Make("UICorner", { CornerRadius = UDim.new(1, 0), Parent = fill })
        animal.HPFill = fill
        animal.HPMax = Config.Alphas.Hits
end

local function updateHPBar(animal: { [string]: any })
        local fill = animal.HPFill
        if fill and animal.HPMax and animal.HPMax > 0 then
                fill.Size = UDim2.new(math.clamp(animal.HP / animal.HPMax, 0, 1), 0, 1, 0)
        end
end

--------------------------------------------------------------------
-- Spawn
--------------------------------------------------------------------

local function pickAlphaSpecies(zoneIndex: number): { [string]: any }
        local roster = {}
        local weights = {}
        for _, s in ipairs(Config.Species) do
                if s.Zone == zoneIndex then
                        table.insert(roster, s)
                        table.insert(weights, RARITY_WEIGHT[s.Rarity] or 1)
                end
        end
        if #roster == 0 then
                return Config.Species[1]
        end
        return roster[Util.WeightedPick(weights)]
end

local function alphaAliveIn(zoneIndex: number): number
        local count = 0
        for _, alpha in pairs(alphas) do
                if not alpha.Dead and alpha.Zone == zoneIndex then
                        count += 1
                end
        end
        return count
end

-- Called by the SpeciesService spawn loop (before a normal spawn attempt).
-- Returns the registered animal when an Alpha spawned, nil otherwise.
function AlphaService.MaybeSpawn(zoneIndex: number): { [string]: any }?
        if alphaAliveIn(zoneIndex) >= Config.Alphas.MaxAlivePerZone then
                return nil
        end
        if math.random() >= Config.Alphas.SpawnChance then
                return nil
        end
        local species = pickAlphaSpecies(zoneIndex)
        local scale = (species.Scale or 1) * 1.35

        local zoneStart = (zoneIndex - 1) * Config.Game.ZoneLength
        local position = Vector3.new(
                (math.random() - 0.5) * (Config.Game.CorridorWidth - 50),
                0.55,
                zoneStart + 24 + math.random() * (Config.Game.ZoneLength - 48)
        )
        local spawnCFrame = CFrame.lookAt(position, position + Vector3.new(0, 0, -1))

        local anim: { [string]: any } = {}
        local model = CreatureRecipes.Build(species, scale, anim)
        model.Parent = World.Folder
        model:PivotTo(spawnCFrame)

        -- the alpha look: warm crimson rim light on the whole silhouette
        if model.PrimaryPart then
                Util.Make("Highlight", {
                        Name = "AlphaRim",
                        FillColor = Color3.fromRGB(150, 30, 45),
                        FillTransparency = 0.82,
                        OutlineColor = Color3.fromRGB(230, 80, 90),
                        OutlineTransparency = 0.1,
                        DepthMode = Enum.HighlightDepthMode.Occluded,
                        Parent = model,
                })
        end

        local animal = {
                Id = Services.SpeciesService.NextId(),
                Kind = "Alpha",
                Model = model,
                Species = species,
                Zone = zoneIndex,
                Home = position,
                Target = position,
                BasePivot = spawnCFrame,
                Anim = anim,
                NextMoveAt = 0,
                Dead = false,
                HP = Config.Alphas.Hits,
                WalkSpeed = Config.Game.WildWalkSpeed * Config.Alphas.HitSpeedMult,
                ExpiresAt = os.clock() + Config.Alphas.Lifetime,
        }
        model:SetAttribute("AnimalId", animal.Id)
        model:SetAttribute("Kind", "Alpha")
        Services.SpeciesService.Register(animal)
        alphas[animal.Id] = animal
        attachHPBillboard(animal, species)
        updateHPBar(animal)

        if Config.Alphas.AnnounceSpawn then
                Services.RemoteService.Broadcast(Config.Remotes.RE_EventBanner, {
                        Kind = "AlphaSpawn",
                        Zone = zoneIndex,
                        ZoneName = Config.Zones[zoneIndex].Name,
                        Species = species.Name,
                })
        end
        return animal
end

--------------------------------------------------------------------
-- Shot resolution (called from WeaponService.onFire)
--------------------------------------------------------------------

-- Returns "hit" (boss still standing), "down" (kill resolves normally in
-- WeaponService), or nil (boss already gone: reject the shot).
function AlphaService.OnShot(player: Player, animal: { [string]: any }): string?
        if animal.Dead then
                return nil
        end
        animal.HP -= 1
        updateHPBar(animal)

        if animal.HP > 0 then
                -- flee deeper into the zone: the chase is the game
                local zoneEnd = animal.Zone * Config.Game.ZoneLength
                local pivot = animal.Model:GetPivot().Position
                local fleeZ = math.min(pivot.Z + Config.Alphas.FleeDepth, zoneEnd - 14)
                animal.Target = Vector3.new(
                        math.clamp(pivot.X, -(Config.Game.CorridorWidth / 2 - 30), Config.Game.CorridorWidth / 2 - 30),
                        pivot.Y,
                        fleeZ
                )
                animal.Walking = true
                animal.NextMoveAt = 0
                return "hit"
        end

        -- downed: the catch data (floors + multiplier) is applied by WeaponService
        alphas[animal.Id] = nil
        if Config.Alphas.AnnounceDown then
                Services.RemoteService.Broadcast(Config.Remotes.RE_EventBanner, {
                        Kind = "AlphaDown",
                        By = player.Name,
                        Species = animal.Species.Name,
                        Zone = animal.Zone,
                })
        end
        Services.DataManager.AddStat(player, "AlphaKills", 1)
        return "down"
end

-- live HP snapshot for the client hitmarker payload
function AlphaService.GetHPInfo(animal: { [string]: any }): { [string]: any }
        local speciesName = "Alpha"
        local species = animal.Species
        if species then
                speciesName = species.Name
        end
        return {
                HP = animal.HP,
                Max = animal.HPMax or Config.Alphas.Hits,
                Species = speciesName,
        }
end

--------------------------------------------------------------------
-- Expiry sweep: an un-downed boss escapes (despawn) after its lifetime
--------------------------------------------------------------------

function AlphaService.Start()
        RunService.Heartbeat:Connect(function(_dt)
                local now = os.clock()
                for id, animal in pairs(alphas) do
                        if not animal.Dead and now > animal.ExpiresAt then
                                alphas[id] = nil
                                Services.SpeciesService.Despawn(id)
                        end
                end
        end)
end

function AlphaService.Init(services: { [string]: any })
        Services = services
        World = Services.MapService.GetWorld()
end

return AlphaService
