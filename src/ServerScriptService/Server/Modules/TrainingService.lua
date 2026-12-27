--!strict
-- WAVE HUNT — TrainingService: dummy per ranch, range gain per shot,
-- zone gate unlocks, dummy tier visuals.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local TrainingService = {}

local Services: { [string]: any } = {}

local World: { [string]: any }

local dummyHitStamps: { [number]: number } = {}

local function buildDummy(ranch: { [string]: any }, tierIndex: number)
        -- clear old dummy
        for _, child in ipairs(ranch.Folder:GetChildren()) do
                if child.Name == "TrainingDummy" then
                        child:Destroy()
                end
        end
        local tier = Config.Training[tierIndex]
        local dummy = Util.Make("Model", { Name = "TrainingDummy", Parent = ranch.Folder })
        local pos = ranch.DummyPad.Position + Vector3.new(0, 0, 0)
        -- body
        Util.Make("Part", {
                Name = "Body",
                Size = Vector3.new(4, 6, 3),
                Color = tier.Color,
                Material = Enum.Material.SmoothPlastic,
                Position = pos + Vector3.new(0, 3.5, 0),
                Anchored = true,
                CanCollide = false,
                Parent = dummy,
        })
        local head = Util.Make("Part", {
                Name = "Head",
                Size = Vector3.new(3, 3, 3),
                Color = tier.Color,
                Material = Enum.Material.SmoothPlastic,
                Position = pos + Vector3.new(0, 8, 0),
                Anchored = true,
                CanCollide = false,
                Parent = dummy,
        })
        -- target rings on the torso (readable "shoot me" affordance)
        Util.Make("Part", {
                Name = "Ring",
                Shape = Enum.PartType.Cylinder,
                Size = Vector3.new(0.4, 3.6, 3.6),
                Color = Color3.fromRGB(240, 240, 240),
                Material = Enum.Material.SmoothPlastic,
                Position = pos + Vector3.new(0, 4, 1.7),
                Anchored = true,
                CanCollide = false,
                Parent = dummy,
        })
        Util.Make("Part", {
                Name = "Ring2",
                Shape = Enum.PartType.Cylinder,
                Size = Vector3.new(0.4, 1.8, 1.8),
                Color = Color3.fromRGB(200, 70, 60),
                Material = Enum.Material.SmoothPlastic,
                Position = pos + Vector3.new(0, 4, 1.9),
                Anchored = true,
                CanCollide = false,
                Parent = dummy,
        })
        local billboard = Util.Make("BillboardGui", {
                Name = "Info",
                Size = UDim2.new(0, 170, 0, 30),
                StudsOffset = Vector3.new(0, 4, 0),
                AlwaysOnTop = false,
                MaxDistance = 250,
                Parent = head,
        })
        Util.Make("TextLabel", {
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = tier.Name .. "  (+" .. tostring(tier.Gain) .. "/tir)",
                TextColor3 = Color3.fromRGB(235, 235, 235),
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                TextStrokeTransparency = 0.4,
                Parent = billboard,
        })
        ranch.DummyModel = dummy
end

--------------------------------------------------------------------
-- Range gain
--------------------------------------------------------------------

local dummyIds: { [number]: number } = {}
local nextDummyId = 1

function TrainingService.Init(services: { [string]: any })
        Services = services
        World = Services.MapService.GetWorld()
        for _, ranch in ipairs(World.Ranches) do
                buildDummy(ranch, 1)
                dummyIds[ranch.Index] = nextDummyId
                nextDummyId += 1
        end
end

function TrainingService.GetDummyIdFor(ranchIndex: number): number
        return dummyIds[ranchIndex] or 0
end

-- RE_Fire with TargetKind == "Dummy" routes here (WeaponService validates
-- ownership/distance, then calls this)
function TrainingService.AddHitRange(player: Player, amount: number)
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        local gain = amount
        -- free chest boost: 2x Range gain while active (contract: FreeChestBoostTime)
        if Services.MonetizationService.IsChestActive(player) then
                gain *= 2
        end
        profile.Range += gain
        Services.DataManager.AddStat(player, "RangeReached", profile.Range)
        local stats = player:FindFirstChild("leaderstats")
        if stats then
                local range = stats:FindFirstChild("Range")
                if range then
                        (range :: IntValue).Value = math.floor(profile.Range)
                end
        end
        TrainingService.CheckGates(player)
end

function TrainingService.DummyShot(player: Player)
        local now = os.clock()
        local last = dummyHitStamps[player.UserId]
        if last and now - last < Config.Range.DummyHitThrottle then
                return
        end
        dummyHitStamps[player.UserId] = now
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        local tier = Config.Training[profile.TrainingLevel]
        local gain = Config.Range.DummyBaseGain * tier.Gain
        gain *= Config.Rebirth.RangeGainMult ^ profile.Rebirths
        Services.DataManager.AddStat(player, "DummyHits", 1)
        TrainingService.AddHitRange(player, gain)
end

function TrainingService.SetTier(player: Player)
        local ranch = Services.MapService.GetRanchFor(player)
        if not ranch then
                return
        end
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        buildDummy(ranch, profile.TrainingLevel)
end

--------------------------------------------------------------------
-- Zone gates
--------------------------------------------------------------------

function TrainingService.CheckGates(player: Player)
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        for _, gate in ipairs(World.Gates) do
                local required = Config.Zones[gate.Zone].RangeRequired
                local unlocked = profile.Range >= required
                local wasEnabled = gate.Barrier.CanCollide
                if unlocked and wasEnabled then
                        gate.Barrier.CanCollide = false
                        gate.Barrier.Transparency = 1
                        Services.RemoteService.Notify(player, "Zone devenue accessible : " .. Config.Zones[gate.Zone].Name .. " !", "success")
                elseif not unlocked and not wasEnabled then
                        -- keep unlocked once unlocked (range never decreases)
                end
        end
end

function TrainingService.Start()
        -- unlock gates for everyone as ranges grow (incl. returning players on join)
        task.spawn(function()
                while true do
                        task.wait(5)
                        for _, player in ipairs(Players:GetPlayers()) do
                                TrainingService.CheckGates(player)
                        end
                end
        end)
end

return TrainingService
