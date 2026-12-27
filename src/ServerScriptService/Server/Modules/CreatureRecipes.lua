--!strict
-- WAVE HUNT — CreatureRecipes: procedural build recipes per archetype plus
-- one short visual SIGNATURE per species Id (keyed by Id, see Signatures).
--
-- Conventions shared by every creature:
--   * forward = -Z (Roblox look direction), ground plane = Y 0 in build space
--   * model pivot = ground center (WorldPivot is forced to the origin), so
--     PivotTo(CFrame) plants the creature's feet exactly on the given point
--   * every part is Anchored and CanCollide false
--   * static parts are welded (WeldConstraint) to the PrimaryPart; parts that
--     the server animates (legs, wings, arms, segments, tentacle tips) stay
--     unwelded and are driven by CFrame in SpeciesService's movement loop
--   * hard budget: 22 parts per creature (addPart refuses beyond the cap)
--
-- Animation metadata (bob, limbs, sways, pulse) is written into the optional
-- `anim` table passed to CreatureRecipes.Build. When nil (caught creatures,
-- parked ranch displays) the same recipe builds a fully welded static model.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local CreatureRecipes = {}

local MAX_PARTS = 22
local TAU = math.pi * 2

local EYE_COLOR = Color3.fromRGB(25, 25, 32)
local EYE_REFLECT = 0.15 -- white specular glint on the glossy black eye
local SNAKE_EYE = Color3.fromRGB(200, 55, 45)

type Ctx = {
        Species: { [string]: any },
        S: number,
        Model: Model,
        Primary: BasePart?,
        Count: number,
        Anim: { [string]: any }?,
        AuraY: number,
        Names: { [string]: BasePart },
        Animated: { [BasePart]: boolean },
}

--------------------------------------------------------------------
-- Ctx primitives
--------------------------------------------------------------------

local function newCtx(species: { [string]: any }, scale: number, anim: { [string]: any }?): Ctx
        return {
                Species = species,
                S = scale,
                Model = Util.Make("Model", { Name = species.Name }),
                Primary = nil,
                Count = 0,
                Anim = anim,
                AuraY = 6 * scale,
                Names = {},
                Animated = {},
        } :: Ctx
end

-- Core part factory. `props` may carry Shape (cylinders) or any extra property.
local function addPart(c: Ctx, name: string, size: Vector3, color: Color3, cf: CFrame, props: { [string]: any }?): BasePart?
        if c.Count >= MAX_PARTS then
                return nil
        end
        c.Count += 1
        local base: { [string]: any } = {
                Name = name,
                Size = size,
                Color = color,
                Material = Enum.Material.SmoothPlastic,
                Anchored = true,
                CanCollide = false,
                TopSurface = Enum.SurfaceType.Smooth,
                BottomSurface = Enum.SurfaceType.Smooth,
                CFrame = cf,
                Parent = c.Model,
        }
        if props then
                for key, value in pairs(props) do
                        base[key] = value
                end
        end
        local p = Util.Make("Part", base) :: BasePart
        c.Names[name] = p
        return p
end

-- Organic rounded mass: ellipsoid via a SpecialMesh sphere (cheap, no assets).
local function addBlob(c: Ctx, name: string, size: Vector3, color: Color3, cf: CFrame): BasePart?
        local p = addPart(c, name, size, color, cf, nil)
        if p then
                Util.Make("SpecialMesh", { MeshType = Enum.MeshType.Sphere, Parent = p })
        end
        return p
end

-- Straight capsule between two points (legs, tentacles, tusks, beaks...).
local function addLimb(c: Ctx, name: string, from: Vector3, to: Vector3, diam: number, color: Color3): BasePart?
        local delta = to - from
        local dir = delta.Unit
        local up = Vector3.new(0, 1, 0)
        if math.abs(dir:Dot(up)) > 0.99 then
                up = Vector3.new(0, 0, 1)
        end
        local zAxis = dir:Cross(up).Unit
        local yAxis = zAxis:Cross(dir).Unit
        local cf = CFrame.fromMatrix((from + to) / 2, dir, yAxis, zAxis)
        return addPart(c, name, Vector3.new(delta.Magnitude, diam, diam), color, cf, { Shape = Enum.PartType.Cylinder })
end

-- Glossy black eye with a soft white specular reflection (Reflectance 0.15).
local function addEye(c: Ctx, name: string, pos: Vector3, size: Vector3, color: Color3?): BasePart?
        local eyeColor = EYE_COLOR
        if color then
                eyeColor = color
        end
        local p = addBlob(c, name, size, eyeColor, CFrame.new(pos))
        if p then
                p.Reflectance = EYE_REFLECT
        end
        return p
end

-- Soft luminous eye (blobs only): Neon, muted tint, small size.
local function addGlowEye(c: Ctx, name: string, pos: Vector3, size: Vector3, color: Color3): BasePart?
        local p = addBlob(c, name, size, color, CFrame.new(pos))
        if p then
                p.Material = Enum.Material.Neon
        end
        return p
end

local function removePart(c: Ctx, name: string)
        local p = c.Names[name]
        if p then
                p:Destroy()
                c.Names[name] = nil
                c.Animated[p] = nil
                c.Count -= 1
        end
end

local function weldStatic(c: Ctx, p: BasePart)
        if c.Primary and p ~= c.Primary then
                Util.Make("WeldConstraint", { Part0 = c.Primary, Part1 = p, Parent = c.Model })
        end
end

--------------------------------------------------------------------
-- Animation metadata (consumed by SpeciesService's movement loop)
--------------------------------------------------------------------

-- Rotation of one part around a shoulder/hip joint (relative to the pivot).
local function animLimb(c: Ctx, p: BasePart, hipPos: Vector3, axis: string, ampWalk: number, ampIdle: number, phase: number, freq: number)
        if not c.Anim then
                return
        end
        local hip = CFrame.new(hipPos)
        table.insert(c.Anim.Limbs, {
                Part = p,
                Off = p.CFrame,
                Hip = hip,
                HipInv = hip:Inverse(),
                Axis = axis,
                AmpWalk = ampWalk,
                AmpIdle = ampIdle,
                Phase = phase,
                Freq = freq,
        })
        c.Animated[p] = true
end

-- Lateral positional sway of one part (snake segments).
local function animSway(c: Ctx, p: BasePart, dir: Vector3, amp: number, phase: number, freq: number)
        if not c.Anim then
                return
        end
        table.insert(c.Anim.Sways, {
                Part = p,
                Pos = p.Position,
                Rot = p.CFrame.Rotation,
                Dir = dir.Unit,
                Amp = amp,
                Phase = phase,
                Freq = freq,
        })
        c.Animated[p] = true
end

-- Soft size pulsation (blob body).
local function animPulse(c: Ctx, p: BasePart, freq: number)
        if not c.Anim then
                return
        end
        c.Anim.Pulse = { Part = p, Base = p.Size, Freq = freq }
        c.Animated[p] = true
end

local function setBob(c: Ctx, walkAmp: number, idleAmp: number, walkFreq: number, idleFreq: number)
        if c.Anim then
                c.Anim.Bob = { WalkAmp = walkAmp, IdleAmp = idleAmp, WalkFreq = walkFreq, IdleFreq = idleFreq }
        end
end

--------------------------------------------------------------------
-- AURA (species with Aura > 0): subtle gold Highlight + discreet dust
--------------------------------------------------------------------

local function attachAura(model: Model, primary: BasePart, auraY: number): ParticleEmitter
        Util.Make("Highlight", {
                Name = "AuraGlow",
                FillColor = Config.Theme.MaterialGold,
                FillTransparency = 0.85,
                OutlineColor = Config.Theme.MaterialGold,
                OutlineTransparency = 0.4,
                DepthMode = Enum.HighlightDepthMode.OccludedOnly,
                Parent = model,
        })
        -- auraY is GROUND-relative (build space); an Attachment is positioned
        -- relative to its parent part, so convert with the part's build-space Y
        -- (attachAura runs before the first PivotTo, still in build coordinates).
        local relY = auraY - primary.Position.Y
        local point = Util.Make("Attachment", {
                Name = "AuraPoint",
                Position = Vector3.new(0, relY, 0),
                Parent = primary,
        })
        return Util.Make("ParticleEmitter", {
                Name = "AuraDust",
                Rate = 6,
                Lifetime = NumberRange.new(1.2, 2.2),
                Speed = NumberRange.new(0.4, 0.9),
                SpreadAngle = Vector2.new(25, 25),
                EmissionDirection = Enum.NormalId.Top,
                Acceleration = Vector3.new(0, 0.8, 0),
                Size = NumberSequence.new(0.4, 0),
                Transparency = NumberSequence.new(0.55, 1),
                Color = ColorSequence.new(Config.Theme.MaterialGold),
                LightEmission = 0.3,
                LightInfluence = 1,
                RotSpeed = NumberRange.new(-40, 40),
                Parent = point,
        }) :: ParticleEmitter
end

--------------------------------------------------------------------
-- ARCHETYPE RECIPES
--------------------------------------------------------------------

local function buildQuad(c: Ctx)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent

        local torso = addBlob(c, "Body", Vector3.new(5.2 * s, 4.2 * s, 8.6 * s), body, CFrame.new(0, 3.9 * s, 0))
        c.Primary = torso
        c.AuraY = 6.6 * s

        addBlob(c, "Neck", Vector3.new(2.2 * s, 3.6 * s, 2.4 * s), body, CFrame.new(0, 5.8 * s, -3.9 * s))
        addBlob(c, "Head", Vector3.new(3.1 * s, 2.9 * s, 3.4 * s), body, CFrame.new(0, 7.0 * s, -5.1 * s))
        addBlob(c, "Snout", Vector3.new(1.9 * s, 1.5 * s, 1.8 * s), accent, CFrame.new(0, 6.5 * s, -6.9 * s))
        addEye(c, "EyeL", Vector3.new(-1.3 * s, 7.5 * s, -5.95 * s), Vector3.new(0.55 * s, 0.62 * s, 0.3 * s))
        addEye(c, "EyeR", Vector3.new(1.3 * s, 7.5 * s, -5.95 * s), Vector3.new(0.55 * s, 0.62 * s, 0.3 * s))
        addBlob(c, "EarL", Vector3.new(0.85 * s, 1.6 * s, 0.5 * s), accent, CFrame.new(-1.15 * s, 8.6 * s, -4.8 * s))
        addBlob(c, "EarR", Vector3.new(0.85 * s, 1.6 * s, 0.5 * s), accent, CFrame.new(1.15 * s, 8.6 * s, -4.8 * s))
        addBlob(c, "Tail", Vector3.new(0.95 * s, 0.95 * s, 2.6 * s), accent, CFrame.new(0, 4.9 * s, 5.5 * s))

        -- four legs with accent hooves, swinging in diagonal pairs around the hip
        local legPlan = {
                { -1.7, -2.7, 0 },
                { 1.7, -2.7, math.pi },
                { -1.7, 2.7, math.pi },
                { 1.7, 2.7, 0 },
        }
        for i, plan in ipairs(legPlan) do
                local x = plan[1] * s
                local z = plan[2] * s
                local hip = Vector3.new(x, 2.95 * s, z)
                local leg = addLimb(c, "Leg" .. i, Vector3.new(x, 2.95 * s, z), Vector3.new(x, 0.75 * s, z), 1.25 * s, body)
                local hoof = addLimb(c, "Hoof" .. i, Vector3.new(x, 0.8 * s, z), Vector3.new(x, 0.06 * s, z), 1.42 * s, accent)
                if leg then
                        animLimb(c, leg, hip, "X", 0.3, 0.03, plan[3], 2.2)
                end
                if hoof then
                        animLimb(c, hoof, hip, "X", 0.3, 0.03, plan[3], 2.2)
                end
        end

        setBob(c, 0.14 * s, 0.05 * s, 2.2, 0.8)
end

local function buildBird(c: Ctx)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent

        local torso = addBlob(c, "Body", Vector3.new(3.2 * s, 3.2 * s, 4.8 * s), body, CFrame.new(0, 3.4 * s, 0.3 * s))
        c.Primary = torso
        c.AuraY = 5.4 * s

        addBlob(c, "Head", Vector3.new(2.5 * s, 2.5 * s, 2.5 * s), body, CFrame.new(0, 5.8 * s, -1.7 * s))
        addLimb(c, "Beak", Vector3.new(0, 5.6 * s, -3.0 * s), Vector3.new(0, 5.45 * s, -4.3 * s), 0.75 * s, accent)
        addEye(c, "EyeL", Vector3.new(-0.95 * s, 6.1 * s, -2.55 * s), Vector3.new(0.45 * s, 0.5 * s, 0.3 * s))
        addEye(c, "EyeR", Vector3.new(0.95 * s, 6.1 * s, -2.55 * s), Vector3.new(0.45 * s, 0.5 * s, 0.3 * s))

        -- flat feathered wings, flapping around the forward axis at the shoulder
        local wingL = addBlob(c, "WingL", Vector3.new(2.7 * s, 0.5 * s, 3.5 * s), accent, CFrame.new(-2.15 * s, 4.3 * s, -0.1 * s))
        local wingR = addBlob(c, "WingR", Vector3.new(2.7 * s, 0.5 * s, 3.5 * s), accent, CFrame.new(2.15 * s, 4.3 * s, -0.1 * s))
        if wingL then
                animLimb(c, wingL, Vector3.new(-0.8 * s, 4.3 * s, -0.1 * s), "Z", -0.35, -0.05, 0, 2.4)
        end
        if wingR then
                animLimb(c, wingR, Vector3.new(0.8 * s, 4.3 * s, -0.1 * s), "Z", 0.35, 0.05, 0, 2.4)
        end

        addLimb(c, "LegL", Vector3.new(-0.85 * s, 2.2 * s, 0.3 * s), Vector3.new(-0.85 * s, 0.06 * s, 0.3 * s), 0.42 * s, accent)
        addLimb(c, "LegR", Vector3.new(0.85 * s, 2.2 * s, 0.3 * s), Vector3.new(0.85 * s, 0.06 * s, 0.3 * s), 0.42 * s, accent)
        addBlob(c, "Tail", Vector3.new(1.5 * s, 0.55 * s, 2.7 * s), accent, CFrame.new(0, 3.7 * s, 3.1 * s))

        setBob(c, 0.16 * s, 0.09 * s, 1.8, 1.1)
end

local function buildBiped(c: Ctx)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent

        local torso = addBlob(c, "Body", Vector3.new(4.6 * s, 5.4 * s, 3.4 * s), body, CFrame.new(0, 5.2 * s, 0))
        c.Primary = torso
        c.AuraY = 8.4 * s

        addBlob(c, "ShoulderL", Vector3.new(2.1 * s, 1.9 * s, 2.1 * s), body, CFrame.new(-2.65 * s, 7.3 * s, 0))
        addBlob(c, "ShoulderR", Vector3.new(2.1 * s, 1.9 * s, 2.1 * s), body, CFrame.new(2.65 * s, 7.3 * s, 0))
        addBlob(c, "Head", Vector3.new(2.8 * s, 2.7 * s, 2.9 * s), body, CFrame.new(0, 9.5 * s, -0.3 * s))
        addEye(c, "EyeL", Vector3.new(-0.85 * s, 9.8 * s, -1.35 * s), Vector3.new(0.5 * s, 0.65 * s, 0.3 * s))
        addEye(c, "EyeR", Vector3.new(0.85 * s, 9.8 * s, -1.35 * s), Vector3.new(0.5 * s, 0.65 * s, 0.3 * s))

        -- long heavy arms swinging from the shoulder
        local armL = addBlob(c, "ArmL", Vector3.new(1.5 * s, 5.2 * s, 1.5 * s), accent, CFrame.new(-3.55 * s, 4.9 * s, 0))
        local armR = addBlob(c, "ArmR", Vector3.new(1.5 * s, 5.2 * s, 1.5 * s), accent, CFrame.new(3.55 * s, 4.9 * s, 0))
        if armL then
                animLimb(c, armL, Vector3.new(-2.65 * s, 7.3 * s, 0), "X", 0.28, 0.04, 0, 1.7)
        end
        if armR then
                animLimb(c, armR, Vector3.new(2.65 * s, 7.3 * s, 0), "X", 0.28, 0.04, math.pi, 1.7)
        end

        addBlob(c, "LegL", Vector3.new(2.0 * s, 3.2 * s, 2.0 * s), accent, CFrame.new(-1.35 * s, 1.75 * s, 0))
        addBlob(c, "LegR", Vector3.new(2.0 * s, 3.2 * s, 2.0 * s), accent, CFrame.new(1.35 * s, 1.75 * s, 0))

        setBob(c, 0.1 * s, 0.04 * s, 1.7, 0.6)
end

local function buildSerpent(c: Ctx)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent

        local head = addBlob(c, "Head", Vector3.new(2.9 * s, 2.7 * s, 3.7 * s), body, CFrame.new(0, 1.7 * s, -3.2 * s))
        c.Primary = head
        c.AuraY = 3.6 * s

        addEye(c, "EyeL", Vector3.new(-1.25 * s, 2.3 * s, -4.25 * s), Vector3.new(0.5 * s, 0.55 * s, 0.3 * s), SNAKE_EYE)
        addEye(c, "EyeR", Vector3.new(1.25 * s, 2.3 * s, -4.25 * s), Vector3.new(0.5 * s, 0.55 * s, 0.3 * s), SNAKE_EYE)
        addLimb(c, "Tongue", Vector3.new(0, 1.5 * s, -4.9 * s), Vector3.new(0, 1.4 * s, -6.6 * s), 0.32 * s, accent)

        -- 5 decreasing segments chained with a static S-curve, each overlapping
        -- the previous one so the lateral undulation never opens a gap
        local segLens = { 3.0, 2.55, 2.1, 1.65, 1.2 }
        local z = -0.8
        for i, len in ipairs(segLens) do
                local segColor = body
                if i % 2 == 0 then
                        segColor = accent
                end
                local x = math.sin(i * 0.95) * 0.85
                local seg = addBlob(c, "Seg" .. i, Vector3.new(len * s, len * s, len * s), segColor, CFrame.new(x * s, 1.6 * s, z * s))
                if seg then
                        animSway(c, seg, Vector3.new(1, 0, 0), 0.4 * s, i * 0.9, 1.6)
                end
                if i < #segLens then
                        z += (len + segLens[i + 1]) / 2 - 0.5
                end
        end

        setBob(c, 0.06 * s, 0.03 * s, 1.6, 0.7)
end

local function buildBlob(c: Ctx)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent
        local glow = accent:Lerp(Color3.new(1, 1, 1), 0.3)

        local torso = addBlob(c, "Body", Vector3.new(6.4 * s, 5.0 * s, 6.4 * s), body, CFrame.new(0, 2.9 * s, 0))
        c.Primary = torso
        c.AuraY = 5.6 * s

        addGlowEye(c, "EyeL", Vector3.new(-1.5 * s, 3.6 * s, -2.8 * s), Vector3.new(0.85 * s, 1.05 * s, 0.3 * s), glow)
        addGlowEye(c, "EyeR", Vector3.new(1.5 * s, 3.6 * s, -2.8 * s), Vector3.new(0.85 * s, 1.05 * s, 0.3 * s), glow)
        addBlob(c, "Mouth", Vector3.new(1.7 * s, 0.5 * s, 0.3 * s), accent, CFrame.new(0, 2.2 * s, -2.75 * s))

        -- 6 curved tentacles (two segments each); the tips yaw softly around
        -- their attachment point so the joint never opens
        for i = 1, 6 do
                local a = math.rad(i * 60)
                local rx = math.cos(a)
                local rz = math.sin(a)
                addLimb(c, "Tentacle" .. i, Vector3.new(rx * 2.0 * s, 2.2 * s, rz * 2.0 * s), Vector3.new(rx * 3.3 * s, 1.0 * s, rz * 3.3 * s), 0.8 * s, body)
                local tip = addLimb(c, "TentacleTip" .. i, Vector3.new(rx * 3.3 * s, 1.0 * s, rz * 3.3 * s), Vector3.new(rx * 4.1 * s, 0.5 * s, rz * 4.1 * s), 0.5 * s, accent)
                if tip then
                        animLimb(c, tip, Vector3.new(rx * 3.3 * s, 1.0 * s, rz * 3.3 * s), "Y", 0.18, 0.06, i * 1.05, 1.1)
                end
        end

        if torso then
                animPulse(c, torso, 0.9)
        end
        setBob(c, 0.06 * s, 0.04 * s, 1.0, 0.7)
end

--------------------------------------------------------------------
-- SIGNATURES — one short build flourish per species Id
--------------------------------------------------------------------

local Signatures: { [number]: (c: Ctx) -> () } = {}

-- Id 1: Coq Eclair — crete, bavette, queue majestueuse
Signatures[1] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        addBlob(c, "Crest1", Vector3.new(0.5 * s, 0.7 * s, 1.0 * s), accent, CFrame.new(0, 7.35 * s, -1.6 * s))
        addBlob(c, "Crest2", Vector3.new(0.45 * s, 0.5 * s, 0.7 * s), accent, CFrame.new(0, 7.6 * s, -0.8 * s))
        addBlob(c, "Wattle", Vector3.new(0.5 * s, 0.8 * s, 0.5 * s), accent, CFrame.new(0, 5.0 * s, -3.0 * s))
        addBlob(c, "PlumeL", Vector3.new(1.1 * s, 0.45 * s, 2.2 * s), accent, CFrame.new(-0.55 * s, 3.9 * s, 3.3 * s))
        addBlob(c, "PlumeR", Vector3.new(1.1 * s, 0.45 * s, 2.2 * s), accent, CFrame.new(0.55 * s, 3.9 * s, 3.3 * s))
end

-- Id 2: Lapin Sprint — grandes oreilles + queue bouffie
Signatures[2] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        removePart(c, "EarL")
        removePart(c, "EarR")
        removePart(c, "Tail")
        addBlob(c, "EarL", Vector3.new(0.85 * s, 3.3 * s, 0.5 * s), accent, CFrame.new(-0.95 * s, 9.7 * s, -4.9 * s))
        addBlob(c, "EarR", Vector3.new(0.85 * s, 3.3 * s, 0.5 * s), accent, CFrame.new(0.95 * s, 9.7 * s, -4.9 * s))
        addBlob(c, "TailPuff", Vector3.new(1.6 * s, 1.6 * s, 1.6 * s), accent, CFrame.new(0, 4.7 * s, 5.3 * s))
end

-- Id 3: Vache Blindee — plaque dorsale + cloche
Signatures[3] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        addBlob(c, "Plate", Vector3.new(4.0 * s, 1.0 * s, 5.6 * s), accent, CFrame.new(0, 6.15 * s, 0.6 * s))
        addBlob(c, "Bell", Vector3.new(0.7 * s, 0.9 * s, 0.7 * s), accent, CFrame.new(0, 5.1 * s, -5.5 * s))
end

-- Id 4: Taureau Titan — cornes (remplacent les oreilles) + bosse
Signatures[4] = function(c)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent
        removePart(c, "EarL")
        removePart(c, "EarR")
        addLimb(c, "HornL", Vector3.new(-0.9 * s, 8.4 * s, -5.0 * s), Vector3.new(-2.3 * s, 9.7 * s, -5.7 * s), 0.55 * s, accent)
        addLimb(c, "HornR", Vector3.new(0.9 * s, 8.4 * s, -5.0 * s), Vector3.new(2.3 * s, 9.7 * s, -5.7 * s), 0.55 * s, accent)
        addBlob(c, "Hump", Vector3.new(3.4 * s, 1.6 * s, 3.0 * s), body, CFrame.new(0, 6.7 * s, -2.4 * s))
end

-- Id 5: Zebre Fulgurant — rayures Accent (hoops finement epais)
Signatures[5] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        local stripZ = { -2.6, -0.7, 1.2, 3.1 }
        for i, zPos in ipairs(stripZ) do
                addBlob(c, "Stripe" .. i, Vector3.new(5.5 * s, 4.5 * s, 0.6 * s), accent, CFrame.new(0, 3.9 * s, zPos * s))
        end
        addBlob(c, "StripeNeck", Vector3.new(2.5 * s, 3.8 * s, 0.55 * s), accent, CFrame.new(0, 5.8 * s, -3.9 * s))
end

-- Id 6: Girafe Sismique — cou sur-etage, tete hissee, mottes Accent
Signatures[6] = function(c)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent
        removePart(c, "Head")
        removePart(c, "Snout")
        removePart(c, "EyeL")
        removePart(c, "EyeR")
        addBlob(c, "Neck2", Vector3.new(2.0 * s, 3.0 * s, 2.2 * s), body, CFrame.new(0, 7.9 * s, -4.3 * s))
        addBlob(c, "Head", Vector3.new(3.0 * s, 2.8 * s, 3.4 * s), body, CFrame.new(0, 9.7 * s, -5.0 * s))
        addBlob(c, "Snout", Vector3.new(1.8 * s, 1.4 * s, 1.7 * s), accent, CFrame.new(0, 9.2 * s, -6.4 * s))
        addEye(c, "EyeL", Vector3.new(-1.25 * s, 10.2 * s, -6.1 * s), Vector3.new(0.55 * s, 0.62 * s, 0.3 * s))
        addEye(c, "EyeR", Vector3.new(1.25 * s, 10.2 * s, -6.1 * s), Vector3.new(0.55 * s, 0.62 * s, 0.3 * s))
        addBlob(c, "Patch1", Vector3.new(1.4 * s, 0.35 * s, 1.4 * s), accent, CFrame.new(-0.95 * s, 5.97 * s, -0.2 * s))
        addBlob(c, "Patch2", Vector3.new(1.4 * s, 0.35 * s, 1.4 * s), accent, CFrame.new(0.95 * s, 5.97 * s, 1.4 * s))
        addBlob(c, "Patch3", Vector3.new(1.5 * s, 0.35 * s, 1.5 * s), accent, CFrame.new(0, 6.05 * s, -1.8 * s))
        addBlob(c, "Patch4", Vector3.new(1.5 * s, 0.35 * s, 1.5 * s), accent, CFrame.new(0, 6.05 * s, 2.6 * s))
        c.AuraY = 10.6 * s
end

-- Id 7: Rhinoceros Blinde — double corne + plaque frontale
Signatures[7] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        addLimb(c, "HornMain", Vector3.new(0, 7.7 * s, -6.4 * s), Vector3.new(0, 9.0 * s, -8.0 * s), 0.7 * s, accent)
        addLimb(c, "HornBack", Vector3.new(0, 7.3 * s, -5.2 * s), Vector3.new(0, 8.1 * s, -6.4 * s), 0.5 * s, accent)
        addBlob(c, "Armor", Vector3.new(4.4 * s, 1.1 * s, 5.2 * s), accent, CFrame.new(0, 6.2 * s, 0.8 * s))
end

-- Id 8: Lion Souverain — criniere en couronne de 5 houppes
Signatures[8] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        local tufts = {
                { -1.9, 7.9, -5.4 },
                { 1.9, 7.9, -5.4 },
                { -1.25, 8.55, -4.9 },
                { 1.25, 8.55, -4.9 },
                { 0, 9.2, -4.7 },
        }
        for i, t in ipairs(tufts) do
                addBlob(c, "Mane" .. i, Vector3.new(1.6 * s, 1.8 * s, 1.3 * s), accent, CFrame.new(t[1] * s, t[2] * s, t[3] * s))
        end
end

-- Id 9: Toucan Plasma — tres gros bec (2 segments) + poitrine claire
Signatures[9] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        removePart(c, "Beak")
        addLimb(c, "BeakBase", Vector3.new(0, 5.7 * s, -3.0 * s), Vector3.new(0, 5.75 * s, -4.5 * s), 1.05 * s, accent)
        addLimb(c, "BeakTip", Vector3.new(0, 5.75 * s, -4.5 * s), Vector3.new(0, 5.5 * s, -5.9 * s), 0.7 * s, accent)
        addBlob(c, "Chest", Vector3.new(2.1 * s, 1.9 * s, 0.7 * s), accent, CFrame.new(0, 3.3 * s, -1.9 * s))
end

-- Id 10: Panthere Ombre — taches dorsales Accent
Signatures[10] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        local spots = {
                { 0, 6.05, -1.2 },
                { 0, 6.05, 0.8 },
                { -1.0, 5.95, 2.0 },
                { 1.0, 5.95, -2.2 },
        }
        for i, t in ipairs(spots) do
                addBlob(c, "Spot" .. i, Vector3.new(0.7 * s, 0.25 * s, 0.7 * s), accent, CFrame.new(t[1] * s, t[2] * s, t[3] * s))
        end
end

-- Id 11: Gorille Broyeur — poitrail, crete sagittale, fourrure dorsale
Signatures[11] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        addBlob(c, "Chest", Vector3.new(3.0 * s, 3.2 * s, 0.8 * s), accent, CFrame.new(0, 5.4 * s, -1.5 * s))
        addBlob(c, "Crest", Vector3.new(0.7 * s, 0.5 * s, 1.1 * s), accent, CFrame.new(0, 11.0 * s, -0.5 * s))
        addBlob(c, "BackFur", Vector3.new(3.4 * s, 1.0 * s, 2.6 * s), accent, CFrame.new(0, 8.0 * s, 0.9 * s))
end

-- Id 12: Anaconda Royal — 2 segments supplementaires (chaine de 7)
Signatures[12] = function(c)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent
        local seg6 = addBlob(c, "Seg6", Vector3.new(0.95 * s, 0.95 * s, 0.95 * s), accent, CFrame.new(0, 1.6 * s, 6.3 * s))
        local seg7 = addBlob(c, "Seg7", Vector3.new(0.65 * s, 0.65 * s, 0.8 * s), body, CFrame.new(0, 1.6 * s, 7.0 * s))
        if seg6 then
                animSway(c, seg6, Vector3.new(1, 0, 0), 0.4 * s, 6 * 0.9, 1.6)
        end
        if seg7 then
                animSway(c, seg7, Vector3.new(1, 0, 0), 0.4 * s, 7 * 0.9, 1.6)
        end
end

-- Id 13: Fennec Mirage — immenses oreilles
Signatures[13] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        removePart(c, "EarL")
        removePart(c, "EarR")
        addBlob(c, "EarL", Vector3.new(0.95 * s, 3.4 * s, 0.5 * s), accent, CFrame.new(-1.05 * s, 9.8 * s, -4.9 * s))
        addBlob(c, "EarR", Vector3.new(0.95 * s, 3.4 * s, 0.5 * s), accent, CFrame.new(1.05 * s, 9.8 * s, -4.9 * s))
end

-- Id 14: Vautour Tempete — collerette de plumes
Signatures[14] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        addBlob(c, "Ruff1", Vector3.new(1.0 * s, 0.9 * s, 0.9 * s), accent, CFrame.new(-1.35 * s, 5.9 * s, -1.4 * s))
        addBlob(c, "Ruff2", Vector3.new(1.0 * s, 0.9 * s, 0.9 * s), accent, CFrame.new(1.35 * s, 5.9 * s, -1.4 * s))
        addBlob(c, "Ruff3", Vector3.new(1.0 * s, 0.9 * s, 0.9 * s), accent, CFrame.new(0, 6.3 * s, -0.6 * s))
end

-- Id 15: Scorpion Cuirasse — pinces + queue recourbee dard forward
Signatures[15] = function(c)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent
        addLimb(c, "ClawArmL", Vector3.new(-1.3 * s, 1.9 * s, -3.4 * s), Vector3.new(-2.7 * s, 1.8 * s, -5.0 * s), 0.75 * s, body)
        addLimb(c, "ClawArmR", Vector3.new(1.3 * s, 1.9 * s, -3.4 * s), Vector3.new(2.7 * s, 1.8 * s, -5.0 * s), 0.75 * s, body)
        addBlob(c, "ClawL", Vector3.new(1.3 * s, 0.95 * s, 2.0 * s), accent, CFrame.new(-3.3 * s, 1.7 * s, -5.9 * s))
        addBlob(c, "ClawR", Vector3.new(1.3 * s, 0.95 * s, 2.0 * s), accent, CFrame.new(3.3 * s, 1.7 * s, -5.9 * s))
        local seg1 = addBlob(c, "TailSeg1", Vector3.new(1.7 * s, 1.7 * s, 1.7 * s), body, CFrame.new(0, 2.6 * s, 6.7 * s))
        local seg2 = addBlob(c, "TailSeg2", Vector3.new(1.4 * s, 1.4 * s, 1.4 * s), accent, CFrame.new(0, 4.1 * s, 7.5 * s))
        local seg3 = addBlob(c, "TailSeg3", Vector3.new(1.1 * s, 1.1 * s, 1.1 * s), body, CFrame.new(0, 5.4 * s, 7.3 * s))
        addLimb(c, "Sting", Vector3.new(0, 6.0 * s, 7.0 * s), Vector3.new(0, 6.1 * s, 6.0 * s), 0.45 * s, accent)
        addBlob(c, "StingTip", Vector3.new(0.6 * s, 0.9 * s, 0.9 * s), accent, CFrame.new(0, 5.8 * s, 5.7 * s))
        if seg1 then
                animSway(c, seg1, Vector3.new(1, 0, 0), 0.3 * s, 6 * 0.9, 1.6)
        end
        if seg2 then
                animSway(c, seg2, Vector3.new(1, 0, 0), 0.3 * s, 7 * 0.9, 1.6)
        end
        if seg3 then
                animSway(c, seg3, Vector3.new(1, 0, 0), 0.3 * s, 8 * 0.9, 1.6)
        end
end

-- Id 16: Cobra Pharaon — capuchon evante + 2 segments
Signatures[16] = function(c)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent
        addBlob(c, "HoodL", Vector3.new(2.8 * s, 3.6 * s, 0.7 * s), accent, CFrame.new(-1.5 * s, 2.3 * s, -1.5 * s) * CFrame.Angles(0, -0.35, 0))
        addBlob(c, "HoodR", Vector3.new(2.8 * s, 3.6 * s, 0.7 * s), accent, CFrame.new(1.5 * s, 2.3 * s, -1.5 * s) * CFrame.Angles(0, 0.35, 0))
        local seg6 = addBlob(c, "Seg6", Vector3.new(0.95 * s, 0.95 * s, 0.95 * s), body, CFrame.new(0, 1.6 * s, 6.3 * s))
        local seg7 = addBlob(c, "Seg7", Vector3.new(0.65 * s, 0.65 * s, 0.8 * s), accent, CFrame.new(0, 1.6 * s, 7.0 * s))
        if seg6 then
                animSway(c, seg6, Vector3.new(1, 0, 0), 0.4 * s, 6 * 0.9, 1.6)
        end
        if seg7 then
                animSway(c, seg7, Vector3.new(1, 0, 0), 0.4 * s, 7 * 0.9, 1.6)
        end
end

-- Id 17: Harfang Glacial — cornes de plumes + disque facial
Signatures[17] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        addBlob(c, "FeatherHornL", Vector3.new(0.5 * s, 1.0 * s, 0.5 * s), accent, CFrame.new(-0.9 * s, 7.1 * s, -1.6 * s))
        addBlob(c, "FeatherHornR", Vector3.new(0.5 * s, 1.0 * s, 0.5 * s), accent, CFrame.new(0.9 * s, 7.1 * s, -1.6 * s))
        addBlob(c, "FaceDisc", Vector3.new(2.4 * s, 2.0 * s, 0.5 * s), accent, CFrame.new(0, 5.95 * s, -2.45 * s))
end

-- Id 18: Loup Arctique — collerette + queue epaisse a pointe
Signatures[18] = function(c)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent
        addBlob(c, "RuffL", Vector3.new(1.3 * s, 1.2 * s, 1.9 * s), accent, CFrame.new(-1.0 * s, 8.3 * s, -4.3 * s))
        addBlob(c, "RuffR", Vector3.new(1.3 * s, 1.2 * s, 1.9 * s), accent, CFrame.new(1.0 * s, 8.3 * s, -4.3 * s))
        removePart(c, "Tail")
        addBlob(c, "Tail", Vector3.new(1.3 * s, 1.1 * s, 3.0 * s), accent, CFrame.new(0, 5.1 * s, 5.6 * s))
        addBlob(c, "TailTip", Vector3.new(0.9 * s, 0.9 * s, 1.1 * s), body, CFrame.new(0, 5.4 * s, 7.0 * s))
end

-- Id 19: Mammouth Ancien — trompe (2 segments), defenses courbees, oreilles XL
Signatures[19] = function(c)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent
        removePart(c, "Snout")
        removePart(c, "EarL")
        removePart(c, "EarR")
        addLimb(c, "Trunk1", Vector3.new(0, 6.7 * s, -6.3 * s), Vector3.new(0, 5.3 * s, -7.5 * s), 1.05 * s, body)
        addLimb(c, "Trunk2", Vector3.new(0, 5.3 * s, -7.5 * s), Vector3.new(0, 3.7 * s, -7.9 * s), 0.8 * s, body)
        addLimb(c, "TuskL", Vector3.new(-1.0 * s, 6.0 * s, -6.0 * s), Vector3.new(-2.5 * s, 6.9 * s, -7.5 * s), 0.55 * s, accent)
        addLimb(c, "TuskR", Vector3.new(1.0 * s, 6.0 * s, -6.0 * s), Vector3.new(2.5 * s, 6.9 * s, -7.5 * s), 0.55 * s, accent)
        addBlob(c, "EarL", Vector3.new(1.6 * s, 2.1 * s, 0.5 * s), body, CFrame.new(-1.8 * s, 7.7 * s, -4.0 * s))
        addBlob(c, "EarR", Vector3.new(1.6 * s, 2.1 * s, 0.5 * s), body, CFrame.new(1.8 * s, 7.7 * s, -4.0 * s))
end

-- Id 20: Yeti Ecarlate — chale, touffes de bras, visage
Signatures[20] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        addBlob(c, "Shawl", Vector3.new(4.8 * s, 1.2 * s, 3.2 * s), accent, CFrame.new(0, 7.8 * s, 0.2 * s))
        addBlob(c, "FurL", Vector3.new(1.8 * s, 1.5 * s, 1.8 * s), accent, CFrame.new(-3.55 * s, 3.1 * s, 0))
        addBlob(c, "FurR", Vector3.new(1.8 * s, 1.5 * s, 1.8 * s), accent, CFrame.new(3.55 * s, 3.1 * s, 0))
        addBlob(c, "Face", Vector3.new(1.9 * s, 1.7 * s, 0.5 * s), accent, CFrame.new(0, 9.5 * s, -1.45 * s))
end

-- Id 21: Croc Abyssal — nageoire dorsale + dents
Signatures[21] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        addBlob(c, "Dorsal", Vector3.new(0.5 * s, 2.0 * s, 2.4 * s), accent, CFrame.new(0, 6.8 * s, 1.4 * s))
        addBlob(c, "ToothL", Vector3.new(0.3 * s, 0.55 * s, 0.3 * s), Color3.fromRGB(240, 240, 235), CFrame.new(-0.5 * s, 5.5 * s, -6.9 * s))
        addBlob(c, "ToothR", Vector3.new(0.3 * s, 0.55 * s, 0.3 * s), Color3.fromRGB(240, 240, 235), CFrame.new(0.5 * s, 5.5 * s, -6.9 * s))
end

-- Id 22: Heron Spectral — cou sur-etage, aigrettes fines
Signatures[22] = function(c)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent
        removePart(c, "Head")
        removePart(c, "Beak")
        removePart(c, "EyeL")
        removePart(c, "EyeR")
        addBlob(c, "Neck2", Vector3.new(1.15 * s, 2.8 * s, 1.35 * s), body, CFrame.new(0, 6.2 * s, -2.0 * s))
        addBlob(c, "Head", Vector3.new(2.3 * s, 2.3 * s, 2.5 * s), body, CFrame.new(0, 8.3 * s, -2.2 * s))
        addLimb(c, "Beak", Vector3.new(0, 8.15 * s, -3.4 * s), Vector3.new(0, 8.0 * s, -5.0 * s), 0.55 * s, accent)
        addEye(c, "EyeL", Vector3.new(-0.85 * s, 8.6 * s, -3.1 * s), Vector3.new(0.42 * s, 0.48 * s, 0.3 * s))
        addEye(c, "EyeR", Vector3.new(0.85 * s, 8.6 * s, -3.1 * s), Vector3.new(0.42 * s, 0.48 * s, 0.3 * s))
        addBlob(c, "CrestL", Vector3.new(0.25 * s, 1.0 * s, 0.25 * s), accent, CFrame.new(-0.5 * s, 9.6 * s, -1.8 * s))
        addBlob(c, "CrestR", Vector3.new(0.25 * s, 1.0 * s, 0.25 * s), accent, CFrame.new(0.5 * s, 9.6 * s, -1.8 * s))
        c.AuraY = 8.8 * s
end

-- Id 23: Tortue Millenaire — carapace dome + bourrelet
Signatures[23] = function(c)
        local s = c.S
        local accent = c.Species.Accent
        addBlob(c, "Shell", Vector3.new(5.7 * s, 2.5 * s, 8.0 * s), accent, CFrame.new(0, 5.9 * s, 0.3 * s))
        addBlob(c, "ShellRim", Vector3.new(6.0 * s, 1.0 * s, 8.3 * s), accent, CFrame.new(0, 5.2 * s, 0.3 * s))
end

-- Id 24: Kraken Emeraude — 2 bras frontaux levees et recourbees
Signatures[24] = function(c)
        local s = c.S
        local body = c.Species.Body
        local accent = c.Species.Accent
        local sides = { -1, 1 }
        for i, side in ipairs(sides) do
                addLimb(c, "Arm" .. i, Vector3.new(side * 1.8 * s, 2.6 * s, -2.3 * s), Vector3.new(side * 2.7 * s, 3.2 * s, -5.4 * s), 0.7 * s, body)
                local tip = addLimb(c, "ArmTip" .. i, Vector3.new(side * 2.7 * s, 3.2 * s, -5.4 * s), Vector3.new(side * 3.3 * s, 4.4 * s, -6.9 * s), 0.5 * s, accent)
                if tip then
                        animLimb(c, tip, Vector3.new(side * 2.7 * s, 3.2 * s, -5.4 * s), "Y", 0.16, 0.05, i * math.pi, 1.1)
                end
        end
        c.AuraY = 5.8 * s
end

--------------------------------------------------------------------
-- Public build entry
--------------------------------------------------------------------

-- Builds a creature model. When `anim` is provided, per-part animation data
-- (Limbs / Sways / Pulse / Bob) is written into it; when nil, every part is
-- welded and the model is fully static (caught creatures, ranch displays).
function CreatureRecipes.Build(species: { [string]: any }, scale: number, anim: { [string]: any }?): Model
        local c = newCtx(species, scale, anim)
        if anim then
                anim.Archetype = species.Archetype
                anim.Limbs = {}
                anim.Sways = {}
        end

        local arch = species.Archetype
        if arch == "Quad" then
                buildQuad(c)
        elseif arch == "Bird" then
                buildBird(c)
        elseif arch == "Biped" then
                buildBiped(c)
        elseif arch == "Serpent" then
                buildSerpent(c)
        else
                buildBlob(c)
        end

        local sig = Signatures[species.Id]
        if sig then
                sig(c)
        end

        local primary = c.Primary
        if primary then
                -- weld everything that is not animated (recipe rule: welded si non-anime)
                for _, p in pairs(c.Names) do
                        if not c.Animated[p] then
                                weldStatic(c, p)
                        end
                end
                c.Model.PrimaryPart = primary
                c.Model.WorldPivot = CFrame.new(0, 0, 0)
        end

        if (species.Aura or 0) > 0 and primary then
                local emitter = attachAura(c.Model, primary, c.AuraY)
                if anim then
                        anim.Emitters = { { Emitter = emitter, MaxDist = 80 } }
                end
        end

        return c.Model
end

return CreatureRecipes
