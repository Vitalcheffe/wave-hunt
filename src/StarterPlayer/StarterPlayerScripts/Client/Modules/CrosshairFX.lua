--!strict
--[[
        WAVE HUNT — CrosshairFX: crosshair + complete shot feedback.
        - ScreenGui "WH_Crosshair" (DisplayOrder 20 > UIController,
          IgnoreGuiInset, ResetOnSpawn = false), fully procedural:
          center dot + 4 traits + discrete circle (UIStroke).
        - Traits and circle tighten while aiming (CameraController.IsAiming,
          polled by the scan loop, tweened positions, no per-frame cost).
        - Target scan at ~7 Hz (not every frame): Animal/Mystery model under
          the crosshair within the estimated player Range -> circle turns
          Theme.Accent + "CIBLE - distance" tag (no client species registry:
          the server billboard already shows the species name).
        - RE_ShotResult: Ok = true -> white hitmarker (4 diagonal traits,
          0.12 s flash) + Hit sound + CameraController recoil kick;
          refused -> red hitmarker + Deny sound + blinking "TROP LOIN" /
          "ZONE VERROUILLEE" tag for RANGE / ZONE reasons (0.6 s).
        - Every local shot (before the server answers, through the
          InputController shot listener): warm-white Beam tracer from the
          HumanoidRootPart to the impact point (destroyed after 0.08 s) +
          ephemeral impact puff ParticleEmitter. Fire / Hit / Deny sounds go
          through SoundController.Play.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local InputController = require(script.Parent:WaitForChild("InputController"))
local CameraController = require(script.Parent:WaitForChild("CameraController"))

local CrosshairFX = {}

local Services: { [string]: any } = {}

local player = Players.LocalPlayer
local mk = Util.Make
local THEME = Config.Theme

local WARM_WHITE = Color3.fromRGB(255, 240, 220)
local REST_GAP = 10
local AIM_GAP = 4
local LINE_LEN = 9
local CIRCLE_REST = 36
local CIRCLE_AIM = 22
local SCAN_INTERVAL = 0.14
local TRACER_LIFETIME = 0.08
local PUFF_LIFETIME = 0.6
local MIN_SCAN_LENGTH = 120

local gui: ScreenGui
local circle: Frame
local circleStroke: UIStroke
local targetLabel: TextLabel
local denyLabel: TextLabel
local alphaLabel: TextLabel
local alphaTween: Tween?
local lines: { Frame } = {}
local hitTraits: { Frame } = {}

local spreadTweens: { Tween } = {}
local hitTweens: { Tween } = {}
local circleTween: Tween? = nil
local denyTween: Tween? = nil

local rangeValue: number = Config.Range.StartRange
local targetActive = false
local aimState = false
local scanning = false
local started = false

--------------------------------------------------------------------
-- Crosshair layout helpers
--------------------------------------------------------------------

local function spreadPos(index: number, gap: number): UDim2
        if index == 1 then
                return UDim2.new(0.5, 0, 0.5, -gap)
        elseif index == 2 then
                return UDim2.new(0.5, 0, 0.5, gap)
        elseif index == 3 then
                return UDim2.new(0.5, -gap, 0.5, 0)
        end
        return UDim2.new(0.5, gap, 0.5, 0)
end

local function applySpread(gap: number)
        for index, line in ipairs(lines) do
                line.Position = spreadPos(index, gap)
        end
end

local function tweenSpread(gap: number)
        for _, old in ipairs(spreadTweens) do
                old:Cancel()
        end
        spreadTweens = {}
        for index, line in ipairs(lines) do
                local tween = TweenService:Create(
                        line,
                        TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                        { Position = spreadPos(index, gap) }
                )
                tween:Play()
                table.insert(spreadTweens, tween)
        end
end

local function tweenCircle(size: number)
        if circleTween then
                circleTween:Cancel()
                circleTween = nil
        end
        circleTween = TweenService:Create(
                circle,
                TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                { Size = UDim2.new(0, size, 0, size) }
        )
        circleTween:Play()
end

--------------------------------------------------------------------
-- Tracer + impact puff (every local shot, before the server answers)
--------------------------------------------------------------------

local function spawnPuff(position: Vector3, small: boolean)
        local part = mk("Part", {
                Name = "WH_ImpactPuff",
                Size = Vector3.new(0.3, 0.3, 0.3),
                Transparency = 1,
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                CanTouch = false,
                CFrame = CFrame.new(position),
                Parent = workspace,
        })
        local emitter = mk("ParticleEmitter", {
                Name = "Puff",
                Rate = 0,
                Enabled = false,
                Lifetime = NumberRange.new(0.2, 0.4),
                Speed = NumberRange.new(6, 14),
                SpreadAngle = Vector2.new(180, 180),
                Size = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.32),
                        NumberSequenceKeypoint.new(1, 0),
                }),
                Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.2),
                        NumberSequenceKeypoint.new(1, 1),
                }),
                Color = ColorSequence.new(WARM_WHITE, Color3.fromRGB(170, 168, 160)),
                LightEmission = 0.4,
                Drag = 4,
                Acceleration = Vector3.new(0, -20, 0),
                Parent = part,
        }) :: ParticleEmitter
        if small then
                emitter:Emit(5)
        else
                emitter:Emit(12)
        end
        task.delay(PUFF_LIFETIME, function()
                if part.Parent then
                        part:Destroy()
                end
        end)
end

local function spawnTracer(from: Vector3, to: Vector3)
        local character = player.Character
        if not character then
                return
        end
        local root = character:FindFirstChild("HumanoidRootPart")
        if not root then
                return
        end
        local originAttach = mk("Attachment", {
                Name = "WH_TracerOrigin",
                Position = Vector3.new(0.6, -0.35, -0.9),
                Parent = root,
        })
        local impactPart = mk("Part", {
                Name = "WH_TracerImpact",
                Size = Vector3.new(0.2, 0.2, 0.2),
                Transparency = 1,
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                CanTouch = false,
                CFrame = CFrame.new(to),
                Parent = workspace,
        })
        local impactAttach = mk("Attachment", {
                Name = "WH_TracerImpact",
                Parent = impactPart,
        })
        local beam = mk("Beam", {
                Name = "WH_Tracer",
                Attachment0 = originAttach,
                Attachment1 = impactAttach,
                FaceCamera = true,
                Segments = 1,
                Width0 = 0.14,
                Width1 = 0.05,
                Color = ColorSequence.new(WARM_WHITE),
                Transparency = NumberSequence.new({
                        NumberSequenceKeypoint.new(0, 0.1),
                        NumberSequenceKeypoint.new(0.7, 0.5),
                        NumberSequenceKeypoint.new(1, 1),
                }),
                LightEmission = 0.8,
                LightInfluence = 0,
                Brightness = 3,
                Parent = workspace,
        })
        task.delay(TRACER_LIFETIME, function()
                if beam.Parent then
                        beam:Destroy()
                end
                if impactPart.Parent then
                        impactPart:Destroy()
                end
                if originAttach.Parent then
                        originAttach:Destroy()
                end
        end)
end

--------------------------------------------------------------------
-- Hitmarker + deny tag
--------------------------------------------------------------------

local function flashHitmarker(color: Color3)
        for _, trait in ipairs(hitTraits) do
                trait.Visible = true
                trait.BackgroundColor3 = color
                trait.BackgroundTransparency = 0
        end
        for _, old in ipairs(hitTweens) do
                old:Cancel()
        end
        hitTweens = {}
        for _, trait in ipairs(hitTraits) do
                local tween = TweenService:Create(
                        trait,
                        TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                        { BackgroundTransparency = 1 }
                )
                tween:Play()
                table.insert(hitTweens, tween)
        end
end

local function blinkDeny(text: string)
        if denyTween then
                denyTween:Cancel()
                denyTween = nil
        end
        denyLabel.Text = text
        denyLabel.TextTransparency = 0
        denyTween = TweenService:Create(
                denyLabel,
                TweenInfo.new(0.1, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, 3, true),
                { TextTransparency = 1 }
        )
        denyTween.Completed:Connect(function(state)
                if state == Enum.PlaybackState.Completed then
                        denyLabel.TextTransparency = 1
                end
        end)
        denyTween:Play()
end

-- ALPHA boss feedback: gold HP readout that fades slower (the fight is long)
local function blinkAlpha(text: string)
        if alphaTween then
                alphaTween:Cancel()
                alphaTween = nil
        end
        alphaLabel.Text = text
        alphaLabel.TextTransparency = 0
        alphaTween = TweenService:Create(
                alphaLabel,
                TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                { TextTransparency = 1 }
        )
        alphaTween.Completed:Connect(function(state)
                if state == Enum.PlaybackState.Completed then
                        alphaLabel.TextTransparency = 1
                end
        end)
        alphaTween:Play()
end

--------------------------------------------------------------------
-- Shot listener (registered on InputController)
--------------------------------------------------------------------

local function onLocalShot(info: InputController.ShotInfo)
        if Services.SoundController then
                Services.SoundController.Play("Fire")
        end
        local impact = info.Impact
        if not impact then
                return
        end
        if info.Kind == "Miss" then
                spawnPuff(impact, true)
                return
        end
        local character = player.Character
        if character then
                local root = character:FindFirstChild("HumanoidRootPart")
                if root then
                        spawnTracer((root :: BasePart).Position, impact)
                end
        end
        spawnPuff(impact, false)
end

--------------------------------------------------------------------
-- Target scan (~7 Hz): accent circle + "CIBLE - distance" tag
--------------------------------------------------------------------

local function scanOnce(): (boolean, number)
        local camera = workspace.CurrentCamera
        if not camera then
                return false, 0
        end
        local viewport = camera.ViewportSize
        local ray = camera:ViewportPointToRay(viewport.X / 2, viewport.Y / 2)
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        local exclude: { Instance } = { camera }
        local character = player.Character
        if character then
                table.insert(exclude, character)
        end
        -- FilterDescendantsInstances (classic, writable): Exclude is READ-ONLY
        params.FilterDescendantsInstances = exclude
        local scanLength = math.max(rangeValue, MIN_SCAN_LENGTH)
        local result = workspace:Raycast(ray.Origin, ray.Direction * scanLength, params)
        if not result then
                return false, 0
        end
        local model = result.Instance:FindFirstAncestorOfClass("Model")
        if not model then
                return false, 0
        end
        local kind = model:GetAttribute("Kind")
        if kind ~= "Animal" and kind ~= "Mystery" then
                return false, 0
        end
        local distance = (result.Position - camera.CFrame.Position).Magnitude
        if distance > rangeValue then
                return false, 0
        end
        return true, distance
end

local function scanLoop()
        while scanning do
                local aimingNow = CameraController.IsAiming()
                if aimingNow ~= aimState then
                        aimState = aimingNow
                        if aimingNow then
                                tweenSpread(AIM_GAP)
                                tweenCircle(CIRCLE_AIM)
                        else
                                tweenSpread(REST_GAP)
                                tweenCircle(CIRCLE_REST)
                        end
                end

                local found, distance = scanOnce()
                if found ~= targetActive then
                        targetActive = found
                        if found then
                                circleStroke.Color = THEME.Accent
                                circleStroke.Transparency = 0.15
                                targetLabel.TextTransparency = 0
                        else
                                circleStroke.Color = WARM_WHITE
                                circleStroke.Transparency = 0.45
                                targetLabel.TextTransparency = 1
                        end
                end
                if found then
                        targetLabel.Text = "CIBLE - " .. Util.Short(distance)
                end
                task.wait(SCAN_INTERVAL)
        end
end

--------------------------------------------------------------------
-- GUI construction (procedural only)
--------------------------------------------------------------------

local function buildGui()
        if gui then
                return
        end
        gui = mk("ScreenGui", {
                Name = "WH_Crosshair",
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                DisplayOrder = 20,
                Parent = player:WaitForChild("PlayerGui"),
        }) :: ScreenGui

        mk("Frame", {
                Name = "Dot",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Size = UDim2.new(0, 3, 0, 3),
                BackgroundColor3 = WARM_WHITE,
                BorderSizePixel = 0,
                Parent = gui,
        })

        local lineDefs = {
                { Anchor = Vector2.new(0.5, 1), Size = UDim2.new(0, 2, 0, LINE_LEN) },
                { Anchor = Vector2.new(0.5, 0), Size = UDim2.new(0, 2, 0, LINE_LEN) },
                { Anchor = Vector2.new(1, 0.5), Size = UDim2.new(0, LINE_LEN, 0, 2) },
                { Anchor = Vector2.new(0, 0.5), Size = UDim2.new(0, LINE_LEN, 0, 2) },
        }
        for _, def in ipairs(lineDefs) do
                local line = mk("Frame", {
                        Name = "Line",
                        AnchorPoint = def.Anchor,
                        Position = UDim2.new(0.5, 0, 0.5, 0),
                        Size = def.Size,
                        BackgroundColor3 = WARM_WHITE,
                        BackgroundTransparency = 0.15,
                        BorderSizePixel = 0,
                        Parent = gui,
                }) :: Frame
                table.insert(lines, line)
        end
        applySpread(REST_GAP)

        circle = mk("Frame", {
                Name = "Circle",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Size = UDim2.new(0, CIRCLE_REST, 0, CIRCLE_REST),
                BackgroundTransparency = 1,
                Parent = gui,
        }) :: Frame
        mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = circle })
        circleStroke = mk("UIStroke", {
                Color = WARM_WHITE,
                Thickness = 1.5,
                Transparency = 0.45,
                Parent = circle,
        }) :: UIStroke

        targetLabel = mk("TextLabel", {
                Name = "TargetTag",
                AnchorPoint = Vector2.new(0.5, 0),
                Position = UDim2.new(0.5, 0, 0.5, 26),
                Size = UDim2.new(0, 220, 0, 18),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = THEME.Accent,
                TextTransparency = 1,
                TextStrokeTransparency = 0.6,
                TextSize = 14,
                Font = Enum.Font.GothamBold,
                Parent = gui,
        }) :: TextLabel

        denyLabel = mk("TextLabel", {
                Name = "DenyTag",
                AnchorPoint = Vector2.new(0.5, 1),
                Position = UDim2.new(0.5, 0, 0.5, -26),
                Size = UDim2.new(0, 260, 0, 20),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = THEME.Danger,
                TextTransparency = 1,
                TextStrokeTransparency = 0.6,
                TextSize = 15,
                Font = Enum.Font.GothamBlack,
                Parent = gui,
        }) :: TextLabel

        -- ALPHA tag: gold HP readout under the crosshair while a boss fight runs
        alphaLabel = mk("TextLabel", {
                Name = "AlphaTag",
                AnchorPoint = Vector2.new(0.5, 1),
                Position = UDim2.new(0.5, 0, 0.5, -48),
                Size = UDim2.new(0, 220, 0, 20),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = THEME.MaterialGold,
                TextTransparency = 1,
                TextStrokeTransparency = 0.5,
                TextSize = 15,
                Font = Enum.Font.GothamBlack,
                Parent = gui,
        }) :: TextLabel

        local traitDefs = {
                { Pos = UDim2.new(0.5, -9, 0.5, -9), Rot = 45 },
                { Pos = UDim2.new(0.5, 9, 0.5, -9), Rot = -45 },
                { Pos = UDim2.new(0.5, -9, 0.5, 9), Rot = -45 },
                { Pos = UDim2.new(0.5, 9, 0.5, 9), Rot = 45 },
        }
        for _, def in ipairs(traitDefs) do
                local trait = mk("Frame", {
                        Name = "HitTrait",
                        AnchorPoint = Vector2.new(0.5, 0.5),
                        Position = def.Pos,
                        Size = UDim2.new(0, 12, 0, 2),
                        Rotation = def.Rot,
                        BackgroundColor3 = WARM_WHITE,
                        BackgroundTransparency = 1,
                        BorderSizePixel = 0,
                        Visible = false,
                        Parent = gui,
                }) :: Frame
                table.insert(hitTraits, trait)
        end
end

--------------------------------------------------------------------
-- Init / Start / Stop
--------------------------------------------------------------------

function CrosshairFX.Init(services: { [string]: any })
        Services = services
        buildGui()
end

function CrosshairFX.Start()
        if started or not gui or not Services.RemoteService then
                return
        end
        started = true

        -- local shot feedback (tracer + puff + Fire cue) on every trigger pull
        InputController.SetShotListener(onLocalShot)

        -- server verdict: hitmarker + sounds + recoil kick + deny tags
        Services.RemoteService.Event(Config.Remotes.RE_ShotResult).OnClientEvent:Connect(function(payload)
                if type(payload) ~= "table" then
                        return
                end
                if payload.Ok == true then
                        -- ALPHA boss chip: gold hitmarker + HP readout
                        local alphaInfo = payload.Alpha
                        if type(alphaInfo) == "table" then
                                flashHitmarker(THEME.MaterialGold)
                                blinkAlpha("ALPHA " .. tostring(alphaInfo.HP) .. " / " .. tostring(alphaInfo.Max))
                                if Services.SoundController then
                                        Services.SoundController.Play("Hit")
                                end
                                CameraController.Kick()
                                return
                        end
                        flashHitmarker(WARM_WHITE)
                        if Services.SoundController then
                                Services.SoundController.Play("Hit")
                        end
                        CameraController.Kick()
                        return
                end
                flashHitmarker(THEME.Danger)
                if Services.SoundController then
                        Services.SoundController.Play("Deny")
                end
                local reason = payload.Reason
                if reason == "RANGE" then
                        blinkDeny("TROP LOIN")
                elseif reason == "ZONE" then
                        blinkDeny("ZONE VERROUILLEE")
                end
        end)

        -- estimated player Range for the accent-circle scan
        Services.RemoteService.Event(Config.Remotes.RE_StatsUpdated).OnClientEvent:Connect(function(payload)
                if type(payload) ~= "table" then
                        return
                end
                local value = payload.Range
                if type(value) == "number" then
                        rangeValue = value
                end
        end)

        scanning = true
        task.spawn(scanLoop)
end

function CrosshairFX.Stop()
        scanning = false
end

return CrosshairFX
