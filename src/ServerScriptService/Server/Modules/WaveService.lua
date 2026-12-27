--!strict
-- WAVE HUNT — WaveService: the metronome. Idle -> Warning -> Sweep -> Idle.
-- The wall sweeps from the far end of its MaxZone toward the plaza.
-- Refuge = safe. Carrying = drop + knockback. Ground catches = destroyed.
--
-- Spectacle layer (all server-side, parts replicate for free):
--   * water wall in 4 layers (glass body, dense inner face, foam crest, rear
--     slab) ALL positioned every tick by the internal moveWave(frontZ) —
--     fixes the old bug where WaveFoam was parented to the moving wall while
--     keeping a world-space Position (it never followed the sweep).
--   * spray emitters at the base + droplets at the crest (default texture).
--   * debris crates/planks resting ahead of the front, pushed by a short
--     tween when the wall reaches them, re-scattered every ~2s.
--   * spatial splash loop in the wall (speed per wave type) + 3 horn beeps
--     from the plaza during Warning, driven purely by phase transitions.
--   * ground foam patches left behind the front, tweened to fade, capped.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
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

--------------------------------------------------------------------
-- Wall geometry (world coordinates; every layer is moved by moveWave)
--------------------------------------------------------------------

local WALL_WIDTH = Config.Game.CorridorWidth + 30
local WALL_THICK = Config.Wave.WaveThickness
local BODY_HEIGHT = Config.Game.WallHeight + 26
local BODY_Y = 11
local MID_HEIGHT = 34
local MID_Y = 9
local FOAM_HEIGHT = 5
local FOAM_Y = 30
local BACK_HEIGHT = 30
local BACK_Y = 6
local IDLE_Z = -400

local SPLASH_SPEED_BY_TYPE = { Prime = 0.85, Rapide = 1.05, Mega = 0.75 }
local FOAM_PATCH_CAP = 10
local FOAM_PATCH_INTERVAL = 1.4
local DEBRIS_RESCATTER = 2

local waveAssembly: Model? = nil
local waveWall: Part? = nil
local waveMid: Part? = nil
local waveFoam: Part? = nil
local waveBack: Part? = nil
local waveSplash: Sound? = nil
local waveHorn: Sound? = nil
local debris: { { [string]: any } } = {}
local foamPatches: { Part } = {}
local sincePatch = 0
local lastScatter = 0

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

--------------------------------------------------------------------
-- Wave visuals
--------------------------------------------------------------------

function WaveService.BuildWall()
        local folder = Services.MapService.GetWorld().Folder
        waveAssembly = Util.Make("Model", { Name = "WaveAssembly", Parent = folder }) :: Model

        -- main translucent body (glass)
        waveWall = Util.Make("Part", {
                Name = "WaveWall",
                Size = Vector3.new(WALL_WIDTH, BODY_HEIGHT, WALL_THICK),
                Color = Config.Theme.WaveWall,
                Material = Enum.Material.Glass,
                Transparency = 0.45,
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                CanTouch = false,
                CastShadow = false,
                Position = Vector3.new(0, BODY_Y, IDLE_Z),
                Parent = waveAssembly,
        }) :: Part

        -- denser inner layer, bulging toward the travel direction
        waveMid = Util.Make("Part", {
                Name = "WaveMid",
                Size = Vector3.new(WALL_WIDTH, MID_HEIGHT, WALL_THICK - 4),
                Color = Config.Theme.WaveWall,
                Material = Enum.Material.Glass,
                Transparency = 0.25,
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                CanTouch = false,
                CastShadow = false,
                Position = Vector3.new(0, MID_Y, IDLE_Z - 2.5),
                Parent = waveAssembly,
        }) :: Part

        -- white foam crest riding the top of the wall
        waveFoam = Util.Make("Part", {
                Name = "WaveFoam",
                Size = Vector3.new(WALL_WIDTH, FOAM_HEIGHT, WALL_THICK + 6),
                Color = Config.Theme.WaveFoam,
                Material = Enum.Material.SmoothPlastic,
                Transparency = 0.1,
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                CanTouch = false,
                CastShadow = false,
                Position = Vector3.new(0, FOAM_Y, IDLE_Z - 1.5),
                Parent = waveAssembly,
        }) :: Part

        -- rear slab: reads as thick water massing behind the crest
        waveBack = Util.Make("Part", {
                Name = "WaveBack",
                Size = Vector3.new(WALL_WIDTH, BACK_HEIGHT, WALL_THICK - 6),
                Color = Config.Theme.WaveWall,
                Material = Enum.Material.Glass,
                Transparency = 0.6,
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                CanTouch = false,
                CastShadow = false,
                Position = Vector3.new(0, BACK_Y, IDLE_Z + 6),
                Parent = waveAssembly,
        }) :: Part

        -- spray emitters (default particle texture only, white, short life)
        local baseAttachment = Util.Make("Attachment", {
                Name = "SprayBase",
                Position = Vector3.new(0, -BODY_HEIGHT / 2 + 12, -WALL_THICK / 2 - 1),
                Parent = waveWall,
        }) :: Attachment
        Util.Make("ParticleEmitter", {
                Name = "SprayBase",
                Color = ColorSequence.new(Config.Theme.WaveFoam),
                Size = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 2.6),
                        NumberSequenceKeypoint.new(1, 0.6),
                }),
                Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.3),
                        NumberSequenceKeypoint.new(1, 1),
                }),
                Lifetime = NumberRange.new(0.5, 0.9),
                Speed = NumberRange.new(16, 28),
                SpreadAngle = Vector2.new(30, 30),
                Acceleration = Vector3.new(0, -35, 0),
                Drag = 2,
                Rotation = NumberRange.new(-180, 180),
                RotSpeed = NumberRange.new(-90, 90),
                Rate = 32,
                EmissionDistance = 150,
                EmissionDirection = Enum.NormalId.Front,
                Parent = baseAttachment,
        })

        local topAttachment = Util.Make("Attachment", {
                Name = "SprayTop",
                Position = Vector3.new(0, BODY_HEIGHT / 2 - 4, -WALL_THICK / 2),
                Parent = waveWall,
        }) :: Attachment
        Util.Make("ParticleEmitter", {
                Name = "SprayTop",
                Color = ColorSequence.new(Config.Theme.WaveFoam),
                Size = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 1.3),
                        NumberSequenceKeypoint.new(1, 0.35),
                }),
                Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.25),
                        NumberSequenceKeypoint.new(1, 1),
                }),
                Lifetime = NumberRange.new(0.7, 1.2),
                Speed = NumberRange.new(5, 10),
                SpreadAngle = Vector2.new(18, 18),
                Acceleration = Vector3.new(0, -45, 0),
                Drag = 1.5,
                Rate = 25,
                EmissionDistance = 150,
                EmissionDirection = Enum.NormalId.Front,
                Parent = topAttachment,
        })

        -- spatial rush loop inside the wall (started/stopped with the Sweep phase)
        waveSplash = Util.Make("Sound", {
                Name = "WaveRush",
                SoundId = Config.Sounds.Splash,
                Looped = true,
                Volume = 0.5,
                RollOffMaxDistance = 400,
                PlaybackSpeed = 0.85,
                Parent = waveWall,
        }) :: Sound

        -- plaza horn post (invisible): 3 alarm beeps during the Warning window
        local hornPost = Util.Make("Part", {
                Name = "WaveHornPost",
                Size = Vector3.new(2, 2, 2),
                Transparency = 1,
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                CanTouch = false,
                CastShadow = false,
                Position = Vector3.new(0, 12, -Config.Game.PlazaLength + 40),
                Parent = folder,
        }) :: Part
        waveHorn = Util.Make("Sound", {
                Name = "WaveHorn",
                SoundId = Config.Sounds.WaveHorn,
                Volume = 0.55,
                RollOffMaxDistance = 450,
                PlaybackSpeed = 0.9,
                Parent = hornPost,
        }) :: Sound

        -- debris: crates and planks the wave carries along
        local debrisColors = { Config.Theme.Crate, Config.Theme.Wood, Config.Theme.WoodDark }
        local debrisMaterials = { Enum.Material.WoodPlanks, Enum.Material.Wood }
        for i = 1, 7 do
                local colorIdx = ((i - 1) % #debrisColors) + 1
                local matIdx = ((i - 1) % #debrisMaterials) + 1
                local part = Util.Make("Part", {
                        Name = "WaveDebris" .. i,
                        Size = Vector3.new(2 + math.random() * 1.4, 1.6 + math.random() * 1.2, 2 + math.random() * 1.6),
                        Color = debrisColors[colorIdx],
                        Material = debrisMaterials[matIdx],
                        Transparency = 1,
                        Anchored = true,
                        CanCollide = false,
                        CanQuery = false,
                        CanTouch = false,
                        CastShadow = false,
                        Position = Vector3.new(0, -80, 0),
                        Parent = waveAssembly,
                }) :: Part
                table.insert(debris, { Part = part, Flying = false })
        end
end

local function scatterDebris(entry: { [string]: any }, frontZ: number)
        local part = entry.Part :: Part
        local halfY = part.Size.Y / 2
        local x = (math.random() - 0.5) * (Config.Game.CorridorWidth - 24)
        local z = frontZ - (14 + math.random() * 80)
        entry.Flying = false
        part.Transparency = 0
        part.CFrame = CFrame.new(Vector3.new(x, 0.5 + halfY, z))
                * CFrame.Angles(0, math.rad((math.random() - 0.5) * 110), 0)
end

local function pushDebris(entry: { [string]: any }, frontZ: number)
        entry.Flying = true
        local part = entry.Part :: Part
        local restY = 0.5 + part.Size.Y / 2
        local x = part.Position.X + (math.random() - 0.5) * 16
        local target = CFrame.new(Vector3.new(x, restY + 1.2, frontZ - 26))
                * CFrame.Angles(
                        math.rad((math.random() - 0.5) * 80),
                        math.rad((math.random() - 0.5) * 180),
                        math.rad((math.random() - 0.5) * 40)
                )
        TweenService:Create(part, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
                CFrame = target,
        }):Play()
end

local function hideDebris()
        for _, entry in ipairs(debris) do
                entry.Flying = false
                entry.Part.Transparency = 1
                entry.Part.CFrame = CFrame.new(0, -80, 0)
        end
end

local function spawnFoamPatch(frontZ: number)
        local alive: { Part } = {}
        for _, patch in ipairs(foamPatches) do
                if patch.Parent then
                        table.insert(alive, patch)
                end
        end
        foamPatches = alive
        if #foamPatches >= FOAM_PATCH_CAP then
                return
        end
        if not waveAssembly then
                return
        end
        local patch = Util.Make("Part", {
                Name = "WaveFoamPatch",
                Size = Vector3.new(8 + math.random() * 9, 0.25, 5 + math.random() * 5),
                Color = Config.Theme.WaveFoam,
                Material = Enum.Material.SmoothPlastic,
                Transparency = 0.3,
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                CanTouch = false,
                CastShadow = false,
                CFrame = CFrame.new(Vector3.new(
                        (math.random() - 0.5) * (Config.Game.CorridorWidth - 16),
                        0.62,
                        frontZ + 12 + math.random() * 55
                )),
                Parent = waveAssembly,
        }) :: Part
        table.insert(foamPatches, patch)
        TweenService:Create(patch, TweenInfo.new(3.6, Enum.EasingStyle.Linear), { Transparency = 1 }):Play()
        task.delay(3.8, function()
                patch:Destroy()
        end)
end

-- THE one place that positions the wall: body + layers + debris, every tick.
local function moveWave(frontZ: number)
        if not waveWall then
                return
        end
        waveWall.Position = Vector3.new(0, BODY_Y, frontZ)
        if waveMid then
                waveMid.Position = Vector3.new(0, MID_Y, frontZ - 2.5)
        end
        if waveFoam then
                waveFoam.Position = Vector3.new(0, FOAM_Y, frontZ - 1.5)
        end
        if waveBack then
                waveBack.Position = Vector3.new(0, BACK_Y, frontZ + 6)
        end

        local now = os.clock()
        for _, entry in ipairs(debris) do
                local dz = (entry.Part :: Part).Position.Z
                if not entry.Flying and math.abs(dz - frontZ) <= WALL_THICK / 2 then
                        pushDebris(entry, frontZ)
                end
        end
        if now - lastScatter >= DEBRIS_RESCATTER then
                lastScatter = now
                for _, entry in ipairs(debris) do
                        if (entry.Part :: Part).Position.Z > frontZ + WALL_THICK / 2 then
                                scatterDebris(entry, frontZ)
                        end
                end
        end
end

--------------------------------------------------------------------
-- Phase helpers (sounds start/stop ONLY on transitions, no new remote)
--------------------------------------------------------------------

local function playHornSequence()
        if not waveHorn then
                return
        end
        task.spawn(function()
                for beep = 1, 3 do
                        if waveHorn then
                                waveHorn:Play()
                        end
                        if beep < 3 then
                                task.wait(3.5)
                        end
                end
        end)
end

local function beginSweep()
        if not waveWall then
                return
        end
        moveWave(state.Front)
        lastScatter = os.clock()
        for _, entry in ipairs(debris) do
                scatterDebris(entry, state.Front)
        end
        if waveSplash then
                local playback = SPLASH_SPEED_BY_TYPE[state.Type]
                if not playback then
                        playback = 0.85
                end
                waveSplash.PlaybackSpeed = playback
                waveSplash:Play()
        end
end

local function endSweep()
        if waveSplash then
                waveSplash:Stop()
        end
        hideDebris()
end

local function resetWave()
        if waveWall then
                moveWave(IDLE_Z)
        end
        if waveSplash then
                waveSplash:Stop()
        end
        hideDebris()
end

--------------------------------------------------------------------
-- Pass effects (unchanged gameplay contract)
--------------------------------------------------------------------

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

        -- spectacle: wall layers follow the front, debris + foam trail
        moveWave(newFront)
        sincePatch += dt
        if sincePatch >= FOAM_PATCH_INTERVAL then
                sincePatch = 0
                spawnFoamPatch(newFront)
        end

        if newFront <= -Config.Game.PlazaLength then
                return false -- sweep finished
        end
        return true
end

--------------------------------------------------------------------
-- Public API (unchanged: BuildWall, Init, Start, GetState)
--------------------------------------------------------------------

function WaveService.Start()
        task.spawn(function()
                while true do
                        -- IDLE
                        state.Phase = "Idle"
                        state.Countdown = intervalFor()
                        resetWave()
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

                        -- WARNING: 3 horn beeps from the plaza across the 10s window
                        state.Phase = "Warning"
                        state.Countdown = Config.Wave.WarningTime
                        playHornSequence()
                        while state.Countdown > 0 do
                                broadcast()
                                task.wait(1)
                                state.Countdown -= 1
                        end

                        -- SWEEP
                        state.Phase = "Sweep"
                        state.Front = state.MaxZone * Config.Game.ZoneLength
                        beginSweep()
                        Services.SpeciesService.WaveWarn(state.MaxZone)
                        broadcast()
                        local sweeping = true
                        local sincePush = 0.5
                        sincePatch = 0
                        while sweeping do
                                local dt = RunService.Heartbeat:Wait()
                                sweeping = sweepStep(dt)
                                sincePush += dt
                                if sincePush >= 0.5 then
                                        sincePush = 0
                                        broadcast()
                                end
                        end
                        endSweep()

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
