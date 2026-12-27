--!strict
-- WAVE HUNT — WaveService: the metronome. Idle -> Warning -> Sweep -> Idle.
-- The wall sweeps from the far end of its MaxZone toward the plaza.
-- Refuge = safe. Carrying = drop + knockback. Ground catches = destroyed.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local WaveService = {}

local Services: { [string]: any } = {}

local state: { [string]: any } = {
        Phase = "Idle",
        Type = "Prime",
        Countdown = 0,
        Front = 0,
}

local waveWall: Part? = nil

local function broadcast()
        Services.RemoteService.Broadcast(Config.Remotes.RE_WaveUpdate, {
                Phase = state.Phase,
                Type = state.Type,
                Countdown = state.Countdown,
                MaxZone = state.MaxZone,
                Front = state.Front,
                Speed = state.Speed,
        })
end

local function pickWaveType(): string
        local names = { "Prime", "Rapide", "Mega" }
        local weights = {
                Config.Wave.Types.Prime.Weight,
                Config.Wave.Types.Rapide.Weight,
                Config.Wave.Types.Mega.Weight,
        }
        local idx = Util.WeightedPick(weights)
        return names[idx]
end

local function intervalFor(): number
        local base = Config.Wave.BaseInterval * (0.8 + math.random() * 0.4)
        return math.clamp(base, Config.Wave.IntervalMin, Config.Wave.IntervalMax)
end

function WaveService.BuildWall()
        waveWall = Util.Make("Part", {
                Name = "WaveWall",
                Size = Vector3.new(Config.Game.CorridorWidth + 30, Config.Game.WallHeight + 26, Config.Wave.WaveThickness),
                Color = Config.Theme.WaveWall,
                Material = Enum.Material.Glass,
                Transparency = 0.45,
                Anchored = true,
                CanCollide = false,
                Position = Vector3.new(0, Config.Game.WallHeight / 2 - 6, -400),
                Parent = Services.MapService.GetWorld().Folder,
        })
        -- foam crest
        Util.Make("Part", {
                Name = "WaveFoam",
                Size = Vector3.new(Config.Game.CorridorWidth + 30, 4, Config.Wave.WaveThickness + 4),
                Color = Config.Theme.WaveFoam,
                Material = Enum.Material.SmoothPlastic,
                Anchored = true,
                CanCollide = false,
                Position = Vector3.new(0, Config.Game.WallHeight + 20, -400),
                Parent = waveWall,
        })
end

local function applyPassEffects(player: Player, reward: number)
        local character = player.Character
        if not character then
                return
        end
        local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
        if not root then
                return
        end
        if Services.MapService.IsInRefuge(root.Position) then
                Services.DataManager.AddStat(player, "WaveSurvived", 1)
                if reward > 0 then
                        local carried = Services.CaptureService.IsCarrying(player)
                        if carried then
                                Services.DataManager.AddCash(player, reward)
                                Services.RemoteService.Notify(player, "Surf reussi ! +" .. Util.Short(reward) .. " $", "success")
                        end
                end
                return
        end
        -- not in refuge: hit!
        Services.CaptureService.WaveHit(player)
        root.AssemblyLinearVelocity = Vector3.new(0, 30, -60)
        -- contract: 1.5s stun. Restore is recalculated from the profile via
        -- ApplyWalkSpeed, so it can never stack stale values with carry/treadmill math.
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if humanoid then
                local stunned = pcall(function()
                        humanoid.WalkSpeed = 0
                end)
                if stunned then
                        task.delay(1.5, function()
                                if player.Parent == Players then
                                        Services.UpgradeService.ApplyWalkSpeed(player)
                                end
                        end)
                end
        end
end

local function sweepStep(dt: number): boolean
        local speed = state.Speed
        local oldFront = state.Front
        state.Front -= speed * dt
        local newFront = math.max(state.Front, -Config.Game.PlazaLength)

        -- players crossed by the front this tick
        for _, player in ipairs(Players:GetPlayers()) do
                local character = player.Character
                if character then
                        local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
                        if root then
                                local pz = root.Position.Z
                                if pz <= oldFront and pz > newFront then
                                        applyPassEffects(player, state.Reward)
                                end
                        end
                end
        end

        -- wave effects on catches and wild animals
        Services.CaptureService.WavePassSweep(oldFront, newFront)
        Services.SpeciesService.WavePassSweep(oldFront, newFront)

        if waveWall then
                waveWall.Position = Vector3.new(0, waveWall.Position.Y, newFront)
        end

        if newFront <= -Config.Game.PlazaLength then
                return false -- sweep finished
        end
        return true
end

function WaveService.Start()
        task.spawn(function()
                while true do
                        -- IDLE
                        state.Phase = "Idle"
                        state.Countdown = intervalFor()
                        if waveWall then
                                waveWall.Position = Vector3.new(0, waveWall.Position.Y, -400)
                        end
                        while state.Countdown > 0 do
                                broadcast()
                                task.wait(1)
                                state.Countdown -= 1
                        end

                        -- pick type
                        local typeName = pickWaveType()
                        local t = Config.Wave.Types[typeName]
                        state.Type = typeName
                        state.MaxZone = t.MaxZone
                        state.Color = t.Color
                        state.Speed = t.Speed
                        state.Reward = t.Reward

                        -- WARNING
                        state.Phase = "Warning"
                        state.Countdown = Config.Wave.WarningTime
                        while state.Countdown > 0 do
                                broadcast()
                                task.wait(1)
                                state.Countdown -= 1
                        end

                        -- SWEEP
                        state.Phase = "Sweep"
                        state.Front = state.MaxZone * Config.Game.ZoneLength
                        if waveWall then
                                waveWall.Position = Vector3.new(0, waveWall.Position.Y, state.Front)
                        end
                        Services.SpeciesService.WaveWarn(state.MaxZone)
                        broadcast()
                        local sweeping = true
                        local sincePush = 0.5
                        while sweeping do
                                local dt = RunService.Heartbeat:Wait()
                                sweeping = sweepStep(dt)
                                sincePush += dt
                                if sincePush >= 0.5 then
                                        sincePush = 0
                                        broadcast()
                                end
                        end

                        -- back to idle next loop
                        task.wait(3)
                end
        end)
end

function WaveService.Init(services: { [string]: any })
        Services = services
        WaveService.BuildWall()
end

function WaveService.GetState(): { [string]: any }
        return {
                Phase = state.Phase,
                Type = state.Type,
                Countdown = state.Countdown,
                Front = state.Front,
        }
end

return WaveService
