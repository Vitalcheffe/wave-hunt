--!strict
-- WAVE HUNT — CaptureService: catch entity, grab, carry, deliver, drop.
-- Carries float above the carrier's head (server CFrame animation).
-- Killer has priority for 10s; then anyone. Wave hit => drop on the spot.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local CaptureService = {}

local Services: { [string]: any } = {}

local catches: { [number]: { [string]: any } } = {}
local carriers: { [Player]: { [string]: any } } = {}
local nextCatchId = 1

local World: { [string]: any }

local function speciesById(id: number): { [string]: any }
        for _, s in ipairs(Config.Species) do
                if s.Id == id then
                        return s
                end
        end
        return Config.Species[1]
end

-- visual of the catch: mini creature tinted by material factor
local function buildCatchModel(data: { [string]: any }): Model
        local species = speciesById(data.SpeciesId)
        local sizeMult = Config.Sizes[data.SizeIdx].Mult
        local scale = 0.55 + math.log10(sizeMult + 1) * 0.22
        local model = Services.SpeciesService.BuildCreatureFor(species, scale)
        if data.MaterialIdx == 2 then
                for _, p in ipairs(model:GetDescendants()) do
                        if p:IsA("BasePart") then
                                p.Material = Enum.Material.Metal
                                p.Color = Config.Theme.MaterialSilver
                        end
                end
        elseif data.MaterialIdx == 3 then
                for _, p in ipairs(model:GetDescendants()) do
                        if p:IsA("BasePart") then
                                p.Material = Enum.Material.Metal
                                p.Color = Config.Theme.MaterialGold
                        end
                end
        elseif data.MaterialIdx == 4 then
                for _, p in ipairs(model:GetDescendants()) do
                        if p:IsA("BasePart") then
                                p.Material = Enum.Material.Glass
                                p.Color = Config.Theme.MaterialRuby
                        end
                end
        elseif data.MaterialIdx == 5 then
                for _, p in ipairs(model:GetDescendants()) do
                        if p:IsA("BasePart") then
                                p.Material = Enum.Material.ForceField
                                p.Color = Config.Theme.MaterialPrism
                        end
                end
        end
        return model
end

local function attachCatchBillboard(catchData: { [string]: any }, model: Model)
        local species = speciesById(catchData.SpeciesId)
        local size = Config.Sizes[catchData.SizeIdx]
        local billboard = Util.Make("BillboardGui", {
                Name = "Info",
                Size = UDim2.new(0, 150, 0, 34),
                StudsOffset = Vector3.new(0, 7, 0),
                AlwaysOnTop = false,
                MaxDistance = 300,
                Parent = model.PrimaryPart,
        })
        Util.Make("TextLabel", {
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = species.Name .. " " .. size.Name,
                TextColor3 = Util.RarityColor(species.Rarity),
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                TextStrokeTransparency = 0.4,
                Parent = billboard,
        })
end

--------------------------------------------------------------------
-- Spawn catch where the animal fell
--------------------------------------------------------------------

function CaptureService.SpawnCatch(killer: Player, position: Vector3, data: { [string]: any })
        local model = buildCatchModel(data)
        model.Parent = World.Folder
        model:PivotTo(CFrame.new(position + Vector3.new(0, 3, 0)))
        local catch = {
                Id = nextCatchId,
                Data = data,
                Model = model,
                Killer = killer,
                KillerUntil = os.clock() + 10,
                GrabbedBy = nil,
                DroppedAt = nil,
                ExpiresAt = os.clock() + 120,
                Dead = false,
        }
        nextCatchId += 1
        catches[catch.Id] = catch
        attachCatchBillboard(data, model)

        local primary = model.PrimaryPart
        local touchConn
        touchConn = primary.Touched:Connect(function(hit: BasePart)
                local character = hit.Parent
                if not character or not character:IsA("Model") then
                        return
                end
                local player = Players:GetPlayerFromCharacter(character)
                if not player or catch.Dead or catch.GrabbedBy then
                        return
                end
                if os.clock() < catch.KillerUntil and player ~= catch.Killer then
                        return -- priority window for the killer
                end
                if carriers[player] then
                        return -- already carrying
                end
                touchConn:Disconnect()
                CaptureService.Grab(player, catch)
        end)
        return catch
end

--------------------------------------------------------------------
-- Carry state
--------------------------------------------------------------------

function CaptureService.IsCarrying(player: Player): boolean
        return carriers[player] ~= nil
end

function CaptureService.CarriedData(player: Player): { [string]: any }?
        local entry = carriers[player]
        if entry then
                return entry.Data
        end
        return nil
end

function CaptureService.Grab(player: Player, catch: { [string]: any })
        catch.Dead = true
        catches[catch.Id] = nil
        carriers[player] = {
                Data = catch.Data,
                Model = catch.Model,
        }
        CaptureService.ApplyCarrySpeed(player)
        -- stat events: steals = grabbing a catch you did not kill yourself
        Services.DataManager.AddStat(player, "Grabs", 1)
        if catch.Killer ~= player then
                Services.DataManager.AddStat(player, "Steals", 1)
        end
        Services.RemoteService.Notify(player, "Prise en main ! Ramene-la a ton ranch", "info")
end

function CaptureService.ApplyCarrySpeed(player: Player)
        local character = player.Character
        if character then
                local humanoid = character:FindFirstChildOfClass("Humanoid")
                if humanoid then
                        local base = Services.UpgradeService.GetWalkSpeed(player)
                        if carriers[player] then
                                humanoid.WalkSpeed = base * Config.Game.CarryWalkMult
                        else
                                humanoid.WalkSpeed = base
                        end
                end
        end
end

-- deliver carried catch into the ranch via the collection pad touch
function CaptureService.TryDeliver(player: Player): boolean
        local entry = carriers[player]
        if not entry then
                return false
        end
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return false
        end
        local slots = Services.RanchService.GetSlots(profile)
        if #profile.Animals >= slots then
                Services.RemoteService.Notify(player, "Enclos plein ! Vends un animal ou ameliore ta cloture", "error")
                return false
        end
        local data = entry.Data
        table.insert(profile.Animals, {
                SpeciesId = data.SpeciesId,
                SizeIdx = data.SizeIdx,
                MaterialIdx = data.MaterialIdx,
                Value = data.Value,
        })
        entry.Model:Destroy()
        carriers[player] = nil
        CaptureService.ApplyCarrySpeed(player)
        local species = speciesById(data.SpeciesId)
        Services.RemoteService.Notify(player, species.Name .. " entre dans l'enclos !", "success")
        Services.DataManager.AddStat(player, "Delivers", 1)
        Services.DataManager.MarkSpeciesSeen(player, data.SpeciesId)
        Services.RanchService.OnAnimalChanged(player)
        return true
end

-- safe despawn: idempotent, guards double-destroy across expiry/sweep paths
local function despawnCatch(id: number, catch: { [string]: any })
        if catch.Dead then
                return
        end
        catch.Dead = true
        catches[id] = nil
        local model = catch.Model
        if model then
                pcall(function()
                        model:Destroy()
                end)
        end
end

-- wave hit a carrier: knock the catch out of their hands
function CaptureService.WaveHit(player: Player)
        local entry = carriers[player]
        if not entry then
                return
        end
        carriers[player] = nil
        CaptureService.ApplyCarrySpeed(player)
        local character = player.Character
        local position = Vector3.new(0, 3, 0)
        if character then
                local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
                if root then
                        position = root.Position + Vector3.new(0, 3, 0)
                end
        end
        -- the dropped catch: anyone can grab it during the window
        local drop = {
                Id = nextCatchId,
                Data = entry.Data,
                Model = entry.Model,
                Killer = player,
                KillerUntil = os.clock() + 2,
                GrabbedBy = nil,
                DroppedAt = os.clock(),
                ExpiresAt = os.clock() + Config.Game.DropGrabWindow,
                Dead = false,
        }
        nextCatchId += 1
        catches[drop.Id] = drop
        entry.Model:PivotTo(CFrame.new(position))
        Services.RemoteService.Notify(player, "Tu as lache ta prise !", "error")

        local primary = entry.Model.PrimaryPart
        local touchConn
        touchConn = primary.Touched:Connect(function(hit: BasePart)
                local character2 = hit.Parent
                if not character2 or not character2:IsA("Model") then
                        return
                end
                local grabber = Players:GetPlayerFromCharacter(character2)
                if not grabber or drop.Dead or drop.GrabbedBy then
                        return
                end
                if carriers[grabber] then
                        return
                end
                touchConn:Disconnect()
                CaptureService.Grab(grabber, drop)
        end)
end

-- the wave destroys catches (not carried) it passes over
function CaptureService.WavePassSweep(oldFront: number, newFront: number)
        for id, catch in pairs(catches) do
                if not catch.Dead then
                        local z = catch.Model:GetPivot().Position.Z
                        if z <= oldFront and z > newFront then
                                despawnCatch(id, catch)
                        end
                end
        end
end

--------------------------------------------------------------------
-- Animation loop: carried follows carrier; dropped bobs and expires
--------------------------------------------------------------------

local function stepCarries()
        local now = os.clock()
        for player, entry in pairs(carriers) do
                local character = player.Character
                if not character then
                        continue
                end
                local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
                if not root then
                        continue
                end
                local bob = math.sin(now * 3) * 0.4
                entry.Model:PivotTo(root.CFrame * CFrame.new(0, 6 + bob, 0))
        end
        -- every un-carried catch expires (spawned AND dropped): DroppedAt is display-only
        for id, catch in pairs(catches) do
                if not catch.Dead then
                        if now > catch.ExpiresAt then
                                despawnCatch(id, catch)
                        else
                                local bob = math.sin(now * 2 + catch.Id) * 0.5
                                local pivot = catch.Model:GetPivot().Position
                                catch.Model:PivotTo(CFrame.new(pivot.X, catch.Model:GetPivot().Y + bob, pivot.Z))
                        end
                end
        end
end

--------------------------------------------------------------------
-- Collection pad wiring
--------------------------------------------------------------------

function CaptureService.Init(services: { [string]: any })
        Services = services
        World = Services.MapService.GetWorld()
        for _, ranch in ipairs(World.Ranches) do
                ranch.CollectionPad.Touched:Connect(function(hit: BasePart)
                        local character = hit.Parent
                        if not character or not character:IsA("Model") then
                                return
                        end
                        local player = Players:GetPlayerFromCharacter(character)
                        if not player then
                                return
                        end
                        if ranch.Owner ~= player then
                                return
                        end
                        if carriers[player] then
                                CaptureService.TryDeliver(player)
                        end
                end)
        end
        RunService.Heartbeat:Connect(function(_dt)
                stepCarries()
        end)
        Players.PlayerRemoving:Connect(function(player)
                local entry = carriers[player]
                if entry then
                        entry.Model:Destroy()
                        carriers[player] = nil
                end
        end)
end

return CaptureService
