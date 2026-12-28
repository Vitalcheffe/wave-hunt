--!strict
--[[
        WAVE HUNT — DiceFXController: the 3D-world half of the capture dopamine peak.
        UIController owns the screen layer (dice overlay + capture banner); this module
        owns the world layer only, inside the WH_ClientFX workspace folder:

          - 1..4 ivory dice (1.6 studs, near-black numbers on every face via SurfaceGui)
            spawn ~7 studs above RE_CaptureResult.Pos, tumble (RenderStepped +
            CFrame.fromAxisAngle accumulation) along a parabolic toss arc,
          - each die lands staggered 0.15 s apart (one Dice cue per landing), reveals
            its rolled face (payload.Dice[i]) through a pop-in billboard + squash,
          - then a big "LUCK x{N}" billboard above the dice: 0 -> overshoot -> 1 pop,
            color tiers (<10 white, 10-24 Theme.Accent gold, 25-99 hot orange,
            >=100 red),
          - confetti bursts from Luck >= 25; Luck >= 100 adds a second burst,
            a full-screen white flash (Transparency 0.85 -> 1 in 0.25 s) and a 0.2 s
            camera shake (Humanoid.CameraOffset, saved value restored on every exit),
          - Cash cue ends the sequence; everything fades and is destroyed ~4 s in.
          - A newer capture terminates the running sequence immediately (cap).

        All client-side, all parts Anchored, 100% procedural (Util.Make only).
        Invalid payloads are silently ignored; a missing SoundController never raises.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local Modules = script.Parent
local DesignTokens = require(Modules:WaitForChild("DesignTokens"))
local Motion = require(Modules:WaitForChild("Motion"))

local DiceFXController = {}

local Services: { [string]: any } = {}

local player = Players.LocalPlayer

local mk = Util.Make

local D = DesignTokens
local THEME = Config.Theme

--------------------------------------------------------------------
-- Tuning (world FX only; screen timing stays in UIController)
--------------------------------------------------------------------

local FX_FOLDER = "WH_ClientFX"
local MAX_DICE = 4
local DIE_SIZE = 1.6
local SPAWN_HEIGHT = 7 -- dice appear ~7 studs above the capture point
local LAND_HEIGHT = 0.9 -- rest hover (half die + margin) above Pos
local FLIGHT_TIME = 1.0 -- base tumble duration (first die)
local LAND_STAGGER = 0.15 -- landing offset per extra die = sound stagger
local ARC_HEIGHT = 1.6 -- parabolic lift during the toss
local ROLL_INTERVAL = 0.1 -- face flicker while tumbling
local LUCK_HEIGHT = 9.5 -- LUCK billboard height above Pos
local LUCK_REVEAL_DELAY = 0.05
local CASH_DELAY = 1.2 -- Cash cue after the last landing
local CLEANUP_AT = 4.0 -- fade + destroy the whole sequence
local FADE_TIME = 0.45
local TERMINATE_FADE = 0.2 -- fast fade when a newer capture takes over
local SHAKE_TIME = 0.2
local SHAKE_AMPLITUDE = 0.3
local FLASH_TIME = 0.25
local FLASH_DISPLAY_ORDER = D.Layer.DiceFlash -- above every permanent layer, under the crosshair
local CONFETTI_BURST = 130 -- inside the 100-150 band
local CONFETTI_DOUBLE_DELAY = 0.15

local BILL_START = UDim2.fromScale(0.01, 0.01)
local BILL_FINAL = UDim2.fromScale(0.055, 0.05) -- scale-based: readable far away
local LUCK_START = UDim2.fromScale(0.01, 0.004)
local LUCK_FINAL = UDim2.fromScale(0.26, 0.09)

-- world-FX palette via DesignTokens.FX (single source of visual truth)
local IVORY = D.FX.DiceIvory -- #F2EDE4
local INK = D.FX.DiceInk -- near-black pips / numbers
local WHITE_BRIGHT = D.FX.LuckBright
local ORANGE_HOT = D.FX.LuckHot
local RED_HOT = D.FX.LuckMyth

local DIE_SIDES = {
        Enum.NormalId.Front,
        Enum.NormalId.Back,
        Enum.NormalId.Top,
        Enum.NormalId.Bottom,
        Enum.NormalId.Left,
        Enum.NormalId.Right,
}

--------------------------------------------------------------------
-- Types
--------------------------------------------------------------------

type DieState = {
        part: BasePart,
        bill: BillboardGui,
        billLabel: TextLabel,
        faceLabels: { TextLabel },
        value: number,
        startPos: Vector3,
        endPos: Vector3,
        flight: number,
        spinAxis: Vector3,
        spinSpeed: number,
        yaw: number,
        rot: CFrame,
        landed: boolean,
        nextRoll: number,
}

type Seq = {
        id: number,
        folder: Folder?,
        dice: { DieState },
        startTime: number,
        conn: RBXScriptConnection?,
        destroyed: boolean,
        flashGui: ScreenGui?,
        luckPanel: Frame?,
        luckLabel: TextLabel?,
        luckStroke: UIStroke?,
}

--------------------------------------------------------------------
-- State
--------------------------------------------------------------------

local fxRoot: Folder? = nil
local active: Seq? = nil
local seqId = 0
local started = false

-- camera shake bookkeeping: the pre-shake CameraOffset is ALWAYS restored
local shakeConn: RBXScriptConnection? = nil
local shakeHumanoid: Humanoid? = nil
local shakeOrigin: Vector3? = nil

--------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------

local function rand(minV: number, maxV: number): number
        return minV + math.random() * (maxV - minV)
end

local function randomAxis(): Vector3
        local axis = Vector3.new(rand(-1, 1), rand(-1, 1), rand(-1, 1))
        if axis.Magnitude < 0.001 then
                axis = Vector3.new(0, 1, 0)
        end
        return axis.Unit
end

local function randomFaceText(): string
        local pool = Config.Dice.Faces
        return tostring(pool[math.random(1, #pool)])
end

-- SoundController.Play(key) is the verified API; the pcall keeps the FX
-- layer bulletproof even if the controller is absent or evolves.
local function playSound(key: string)
        local ctrl = Services.SoundController
        if not ctrl then
                return
        end
        pcall(function()
                ctrl.Play(key)
        end)
end

local function luckColor(luck: number): Color3
        if luck < 10 then
                return WHITE_BRIGHT
        elseif luck < 25 then
                return THEME.Accent
        elseif luck < 100 then
                return ORANGE_HOT
        end
        return RED_HOT
end

--------------------------------------------------------------------
-- Camera shake (Luck >= 100): ±0.3 offset for 0.2 s, restore guaranteed
--------------------------------------------------------------------

local function stopShake()
        if shakeConn then
                shakeConn:Disconnect()
                shakeConn = nil
        end
        local humanoid = shakeHumanoid
        local origin = shakeOrigin
        if humanoid and origin then
                humanoid.CameraOffset = origin
        end
        shakeHumanoid = nil
        shakeOrigin = nil
end

local function startShake()
        stopShake()
        local character = player.Character
        if not character then
                return
        end
        local humanoid = character:FindFirstChildOfClass("Humanoid") :: Humanoid?
        if not humanoid then
                return
        end
        shakeHumanoid = humanoid
        shakeOrigin = humanoid.CameraOffset
        local elapsed = 0
        shakeConn = RunService.RenderStepped:Connect(function(dt: number)
                elapsed += dt
                local current: Humanoid? = shakeHumanoid
                local origin: Vector3? = shakeOrigin
                if elapsed >= SHAKE_TIME or not current or not origin then
                        stopShake()
                        return
                end
                current.CameraOffset = origin + Vector3.new(
                        rand(-SHAKE_AMPLITUDE, SHAKE_AMPLITUDE),
                        rand(-SHAKE_AMPLITUDE, SHAKE_AMPLITUDE),
                        rand(-SHAKE_AMPLITUDE, SHAKE_AMPLITUDE)
                )
        end)
end

--------------------------------------------------------------------
-- Full-screen white flash (Luck >= 100)
--------------------------------------------------------------------

local function screenFlash(seq: Seq)
        local playerGui = player:FindFirstChildOfClass("PlayerGui")
        if not playerGui then
                return
        end
        local gui = mk("ScreenGui", {
                Name = "WH_DiceFlash",
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                DisplayOrder = FLASH_DISPLAY_ORDER,
                Parent = playerGui,
        }) :: ScreenGui
        seq.flashGui = gui
        local flash = mk("Frame", {
                Name = "Flash",
                Size = UDim2.fromScale(1, 1),
                BackgroundColor3 = Color3.new(1, 1, 1),
                BackgroundTransparency = 0.85,
                BorderSizePixel = 0,
                Parent = gui,
        }) :: Frame
        Motion.PlayFor(flash, { BackgroundTransparency = 1 }, FLASH_TIME, "Linear", "Flash")
        task.delay(FLASH_TIME + 0.05, function()
                if gui.Parent then
                        gui:Destroy()
                end
        end)
end

--------------------------------------------------------------------
-- Dice: build, tumble, land
--------------------------------------------------------------------

local function randomizeFaces(d: DieState)
        for _, lbl in ipairs(d.faceLabels) do
                lbl.Text = randomFaceText()
        end
end

local function landDie(d: DieState)
        d.landed = true
        d.part.CFrame = CFrame.new(d.endPos) * CFrame.Angles(0, d.yaw, 0)
        for _, lbl in ipairs(d.faceLabels) do
                lbl.Text = tostring(d.value)
        end
        -- face reveal: billboard pops 0 -> 1 with overshoot
        d.bill.Enabled = true
        Motion.PlayFor(d.bill, { Size = BILL_FINAL }, 0.28, "BackOut", "BillPop")
        -- small squash bounce on the cube
        Motion.PlayFor(d.part, {
                Size = Vector3.new(DIE_SIZE * 1.24, DIE_SIZE * 0.7, DIE_SIZE * 1.24),
        }, 0.07, "QuadIn", "Squash")
        task.delay(0.07, function()
                if d.part.Parent ~= nil then
                        Motion.PlayFor(d.part, { Size = Vector3.new(DIE_SIZE, DIE_SIZE, DIE_SIZE) }, 0.2, "BackOut", "Squash")
                end
        end)
        playSound("Dice")
end

local function stepSeq(seq: Seq, dt: number)
        if seq.destroyed then
                return
        end
        local now = os.clock()
        local allLanded = true
        for _, d in ipairs(seq.dice) do
                if not d.landed then
                        allLanded = false
                        local t = (now - seq.startTime) / d.flight
                        if t >= 1 then
                                landDie(d)
                        else
                                if now >= d.nextRoll then
                                        d.nextRoll = now + ROLL_INTERVAL
                                        randomizeFaces(d)
                                end
                                local k = math.clamp(t, 0, 1)
                                local base = d.startPos:Lerp(d.endPos, k)
                                local lift = math.sin(math.pi * k) * ARC_HEIGHT
                                d.rot = d.rot * CFrame.fromAxisAngle(d.spinAxis, d.spinSpeed * dt)
                                d.part.CFrame = CFrame.new(base.X, base.Y + lift, base.Z) * d.rot
                        end
                end
        end
        if allLanded and seq.conn then
                seq.conn:Disconnect()
                seq.conn = nil
        end
end

local function makeDie(folder: Folder, basePos: Vector3, index: number, count: number, value: number): DieState
        local angle = (index - 1) / count * math.pi * 2 + rand(-0.5, 0.5)
        local radius = 1.5 + math.random() * 1.1
        local endPos = basePos + Vector3.new(math.cos(angle) * radius, LAND_HEIGHT, math.sin(angle) * radius)
        local startPos = endPos + Vector3.new(rand(-0.9, 0.9), SPAWN_HEIGHT - LAND_HEIGHT, rand(-0.9, 0.9))
        local rot = CFrame.fromAxisAngle(randomAxis(), rand(0, math.pi * 2))

        local part = mk("Part", {
                Name = "Die" .. tostring(index),
                Size = Vector3.new(DIE_SIZE, DIE_SIZE, DIE_SIZE),
                Color = IVORY,
                Material = Enum.Material.SmoothPlastic,
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                CanTouch = false,
                CastShadow = false,
                CFrame = CFrame.new(startPos) * rot,
                Parent = folder,
        }) :: Part

        -- rolled number on every face (near-black on ivory), flickers while tumbling
        local faceLabels: { TextLabel } = {}
        for _, side in ipairs(DIE_SIDES) do
                local sg = mk("SurfaceGui", {
                        Name = "Face",
                        Face = side,
                        SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
                        PixelsPerStud = 110,
                        LightInfluence = 0.35,
                        Parent = part,
                }) :: SurfaceGui
                table.insert(faceLabels, mk("TextLabel", {
                        Name = "Pips",
                        Size = UDim2.fromScale(1, 1),
                        BackgroundTransparency = 1,
                        Text = randomFaceText(),
                        TextColor3 = INK,
                        TextScaled = true,
                        Font = Enum.Font.GothamBlack,
                        Parent = sg,
                }) :: TextLabel)
        end

        -- per-die value billboard (scale-based size = constant screen footprint,
        -- readable from far; capped at 250 studs, never on top of UI)
        local bill = mk("BillboardGui", {
                Name = "DieValue",
                Size = BILL_START,
                AlwaysOnTop = false,
                MaxDistance = 250,
                StudsOffset = Vector3.new(0, 1.45, 0),
                Enabled = false,
                Parent = part,
        }) :: BillboardGui
        local billLabel = mk("TextLabel", {
                Name = "Num",
                Size = UDim2.fromScale(1, 1),
                BackgroundTransparency = 1,
                Text = tostring(value),
                TextColor3 = INK,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = bill,
        }) :: TextLabel
        mk("UIStroke", {
                Color = WHITE_BRIGHT,
                Thickness = 3,
                Parent = billLabel,
        })

        return {
                part = part,
                bill = bill,
                billLabel = billLabel,
                faceLabels = faceLabels,
                value = value,
                startPos = startPos,
                endPos = endPos,
                flight = FLIGHT_TIME + (index - 1) * LAND_STAGGER,
                spinAxis = randomAxis(),
                spinSpeed = rand(5.5, 10.5),
                yaw = rand(0, math.pi * 2),
                rot = rot,
                landed = false,
                nextRoll = 0,
        }
end

--------------------------------------------------------------------
-- LUCK reveal + confetti tiers
--------------------------------------------------------------------

local function revealLuck(seq: Seq, folder: Folder, pos: Vector3, luck: number)
        if seq.destroyed then
                return
        end
        local color = luckColor(luck)
        local anchor = mk("Part", {
                Name = "LuckAnchor",
                Size = Vector3.new(0.4, 0.4, 0.4),
                Transparency = 1,
                Anchored = true,
                CanCollide = false,
                CanQuery = false,
                CanTouch = false,
                CastShadow = false,
                CFrame = CFrame.new(pos + Vector3.new(0, LUCK_HEIGHT, 0)),
                Parent = folder,
        }) :: Part

        local bill = mk("BillboardGui", {
                Name = "LuckCall",
                Size = LUCK_START,
                AlwaysOnTop = false,
                MaxDistance = 250,
                Parent = anchor,
        }) :: BillboardGui
        local panel = mk("Frame", {
                Name = "Panel",
                Size = UDim2.fromScale(1, 1),
                BackgroundColor3 = THEME.Background,
                BackgroundTransparency = 0.1,
                Parent = bill,
        }) :: Frame
        mk("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = panel })
        seq.luckPanel = panel
        seq.luckStroke = mk("UIStroke", {
                Color = color,
                Thickness = 3,
                Transparency = 0.1,
                Parent = panel,
        }) :: UIStroke
        seq.luckLabel = mk("TextLabel", {
                Name = "Text",
                Size = UDim2.fromScale(1, 1),
                BackgroundTransparency = 1,
                Text = "LUCK x" .. Util.Short(luck),
                TextColor3 = color,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = panel,
        }) :: TextLabel

        -- 0 -> 1 with overshoot: Back easing pops past the final size, then settles
        Motion.PlayFor(bill, { Size = LUCK_FINAL }, 0.35, "BackOut", "LuckPop")

        if luck >= 25 then
                playSound("BigLuck")
                local emitter = mk("ParticleEmitter", {
                        Name = "Confetti",
                        Texture = "rbxasset://textures/particles/sparkles_main.dds",
                        Color = ColorSequence.new({
                                ColorSequenceKeypoint.new(0, THEME.Accent),
                                ColorSequenceKeypoint.new(0.45, ORANGE_HOT),
                                ColorSequenceKeypoint.new(1, RED_HOT),
                        }),
                        Lifetime = NumberRange.new(1.2, 1.2),
                        Speed = NumberRange.new(20, 40),
                        SpreadAngle = Vector2.new(180, 180),
                        Rotation = NumberRange.new(-180, 180),
                        RotSpeed = NumberRange.new(-220, 220),
                        Size = NumberSequence.new({
                                NumberSequenceKeypoint.new(0, 0.5),
                                NumberSequenceKeypoint.new(1, 0.14),
                        }),
                        Transparency = NumberSequence.new({
                                NumberSequenceKeypoint.new(0, 0),
                                NumberSequenceKeypoint.new(0.7, 0.15),
                                NumberSequenceKeypoint.new(1, 1),
                        }),
                        Drag = 1.5,
                        Acceleration = Vector3.new(0, -28, 0),
                        LightEmission = 0.5,
                        Enabled = false,
                        Parent = anchor,
                }) :: ParticleEmitter
                emitter:Emit(CONFETTI_BURST)
                if luck >= 100 then
                        -- double burst + flash + camera shake for the mythical rolls
                        task.delay(CONFETTI_DOUBLE_DELAY, function()
                                if seq.destroyed then
                                        return
                                end
                                if emitter.Parent then
                                        emitter:Emit(CONFETTI_BURST)
                                end
                        end)
                        screenFlash(seq)
                        startShake()
                end
        end
end

--------------------------------------------------------------------
-- Sequence teardown (fade + Destroy) and concurrency cap
--------------------------------------------------------------------

local function destroySeq(seq: Seq, fade: number)
        if seq.destroyed then
                return
        end
        seq.destroyed = true
        if seq.conn then
                seq.conn:Disconnect()
                seq.conn = nil
        end
        if seq.flashGui and seq.flashGui.Parent then
                seq.flashGui:Destroy()
        end
        seq.flashGui = nil
        local folder = seq.folder
        seq.folder = nil
        if folder and folder.Parent then
                for _, d in ipairs(seq.dice) do
                        Motion.PlayFor(d.part, { Transparency = 1 }, fade, "Linear", "Fade")
                        Motion.PlayFor(d.bill, { Size = BILL_START }, fade, "Linear", "Fade")
                        Motion.PlayFor(d.billLabel, { TextTransparency = 1 }, fade, "Linear", "Fade")
                        for _, lbl in ipairs(d.faceLabels) do
                                Motion.PlayFor(lbl, { TextTransparency = 1 }, fade, "Linear", "Fade")
                        end
                end
                if seq.luckLabel then
                        Motion.PlayFor(seq.luckLabel, { TextTransparency = 1 }, fade, "Linear", "Fade")
                end
                if seq.luckPanel then
                        Motion.PlayFor(seq.luckPanel, { BackgroundTransparency = 1 }, fade, "Linear", "Fade")
                end
                if seq.luckStroke then
                        Motion.PlayFor(seq.luckStroke, { Transparency = 1 }, fade, "Linear", "Fade")
                end
                task.delay(fade + 0.05, function()
                        if folder.Parent then
                                folder:Destroy()
                        end
                end)
        elseif folder then
                folder:Destroy()
        end
end

--------------------------------------------------------------------
-- Sequence start
--------------------------------------------------------------------

local function startSequence(payload: { [string]: any }, pos: Vector3)
        local faces: { number } = {}
        if type(payload.Dice) == "table" then
                for _, f in ipairs(payload.Dice :: { any }) do
                        if #faces >= MAX_DICE then
                                break
                        end
                        local n = tonumber(f)
                        if n ~= nil and n >= 1 and n <= 9999 then
                                table.insert(faces, math.floor(n))
                        end
                end
        end
        if #faces == 0 then
                table.insert(faces, 1)
        end
        local luck = tonumber(payload.Luck)
        if luck == nil then
                luck = 1
        end
        if luck < 1 then
                luck = 1
        end

        -- concurrency cap: the previous sequence ends immediately
        if active then
                destroySeq(active, TERMINATE_FADE)
        end

        seqId += 1
        local folder = mk("Folder", {
                Name = "DiceSeq_" .. tostring(seqId),
                Parent = fxRoot,
        }) :: Folder
        local seq: Seq = {
                id = seqId,
                folder = folder,
                dice = {},
                startTime = 0,
                conn = nil,
                destroyed = false,
                flashGui = nil,
                luckPanel = nil,
                luckLabel = nil,
                luckStroke = nil,
        }
        active = seq

        local count = #faces
        for i, value in ipairs(faces) do
                table.insert(seq.dice, makeDie(folder, pos, i, count, value))
        end

        seq.startTime = os.clock()
        seq.conn = RunService.RenderStepped:Connect(function(dt: number)
                stepSeq(seq, dt)
        end)

        local lastLand = FLIGHT_TIME + (count - 1) * LAND_STAGGER
        task.delay(lastLand + LUCK_REVEAL_DELAY, function()
                if seq.destroyed then
                        return
                end
                revealLuck(seq, folder, pos, luck)
        end)
        task.delay(lastLand + CASH_DELAY, function()
                if seq.destroyed then
                        return
                end
                playSound("Cash")
        end)
        task.delay(CLEANUP_AT, function()
                if seq.destroyed then
                        return
                end
                if active == seq then
                        active = nil
                end
                destroySeq(seq, FADE_TIME)
        end)
end

--------------------------------------------------------------------
-- Remote entry point
--------------------------------------------------------------------

local function onCapture(payload: any)
        if type(payload) ~= "table" then
                return
        end
        local pos = payload.Pos :: Vector3?
        if typeof(pos) ~= "Vector3" or pos == nil then
                return
        end
        if pos.X ~= pos.X or pos.Y ~= pos.Y or pos.Z ~= pos.Z then
                return -- NaN coordinates
        end
        if pos.Magnitude > 100000 then
                return -- absurd coordinates
        end
        startSequence(payload :: { [string]: any }, pos)
end

--------------------------------------------------------------------
-- Lifecycle (same pattern as the other client controllers)
--------------------------------------------------------------------

local function ensureRoot()
        if fxRoot and fxRoot.Parent then
                return
        end
        fxRoot = mk("Folder", { Name = FX_FOLDER, Parent = workspace }) :: Folder
end

function DiceFXController.Init(services: { [string]: any })
        Services = services
        ensureRoot()
        DiceFXController.Start()
end

function DiceFXController.Start()
        if started then
                return
        end
        if Services.RemoteService == nil then
                return -- Init not called yet: never block the client bootstrap
        end
        started = true
        Services.RemoteService.Event(Config.Remotes.RE_CaptureResult).OnClientEvent:Connect(onCapture)
end

return DiceFXController
