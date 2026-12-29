--!strict
-- WAVE HUNT — Icons: procedural vector icon library.
--
-- The game's visual identity is text-heavy; this module gives every surface a
-- real icon language WITHOUT external assets (no ImageLabels, no decal IDs,
-- no network): every icon is a tree of Frames, UICorners and UIStrokes drawn
-- from DesignTokens colors, fraction-based so one definition scales to any
-- slot size.
--
-- Usage:
--   local icon = Icons.Create("coin", {
--       Parent = btn, Position = UDim2..., Size = 20,
--       Color = D.Color.Accent, ZIndex = 4, AnchorPoint = ...,
--   })
--   Icons.Creature(speciesTable, { Parent, Size, Color?, Silhouette = true })
--     -- archetype-aware creature mark (Bird/Quad/Boss) tinted with species colors
--
-- Thickness of strokes is computed from the requested pixel size at build
-- time (icons are rebuilt when panels re-render, so this stays crisp).
-- Mock-safe: Frame/UICorner/UIStroke only.

local Modules = script.Parent
local DesignTokens = require(Modules:WaitForChild("DesignTokens"))
local Util = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Util"))

local Icons = {}

local D = DesignTokens
local mk = Util.Make

local function rect(props: { [string]: any }): Frame
        return mk("Frame", props) :: Frame
end

local function pill(container: Instance, color: Color3, fx: number, fy: number,
                   fw: number, fh: number, z: number, rot: number?, name: string?)
        local bar = rect({
                Name = name or "P",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(fx, 0, fy, 0),
                Size = UDim2.new(fw, 0, fh, 0),
                BackgroundColor3 = color,
                BorderSizePixel = 0,
                Rotation = rot or 0,
                ZIndex = z,
                Parent = container,
        })
        mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = bar })
        return bar
end

local function dot(container: Instance, color: Color3, fx: number, fy: number,
                  fd: number, z: number, name: string?)
        local c = rect({
                Name = name or "D",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(fx, 0, fy, 0),
                Size = UDim2.new(fd, 0, fd, 0),
                BackgroundColor3 = color,
                BorderSizePixel = 0,
                ZIndex = z,
                Parent = container,
        })
        mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = c })
        return c
end

local function ring(container: Instance, color: Color3, fx: number, fy: number,
                   fd: number, thickness: number, z: number, name: string?)
        local r = rect({
                Name = name or "R",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(fx, 0, fy, 0),
                Size = UDim2.new(fd, 0, fd, 0),
                BackgroundTransparency = 1,
                ZIndex = z,
                Parent = container,
        })
        mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = r })
        mk("UIStroke", {
                Name = "S",
                Color = color,
                Thickness = thickness,
                Transparency = 0.04,
                Parent = r,
        })
        return r
end

-- square plate (rounded-rect solid)
local function plate(container: Instance, color: Color3, fx: number, fy: number,
                     fw: number, fh: number, rad: number, z: number, name: string?)
        local p = rect({
                Name = name or "Plate",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(fx, 0, fy, 0),
                Size = UDim2.new(fw, 0, fh, 0),
                BackgroundColor3 = color,
                BorderSizePixel = 0,
                ZIndex = z,
                Parent = container,
        })
        mk("UICorner", { CornerRadius = UDim.new(rad, 0), Parent = p })
        return p
end

--------------------------------------------------------------------
-- Icon glyph table. Each fn(container, color, th, z).
-- th = pixel thickness at this build size.
--------------------------------------------------------------------

local GLYPHS: { [string]: (any, Color3, number, number) -> () } = {}

GLYPHS.crosshair = function(c, col, th, z)
        ring(c, col, 0.5, 0.5, 0.86, th, z)
        dot(c, col, 0.5, 0.5, 0.16, z)
        -- 4 ticks
        pill(c, col, 0.5, 0.13, 0.10, 0.14, z)
        pill(c, col, 0.5, 0.87, 0.10, 0.14, z)
        pill(c, col, 0.13, 0.5, 0.14, 0.10, z)
        pill(c, col, 0.87, 0.5, 0.14, 0.10, z)
end

GLYPHS.wave = function(c, col, th, z)
        -- breaking-wave crest as a chevron peak over a swell baseline with
        -- a droplet — reads as water, never as a stacked-bars menu glyph
        pill(c, col, 0.33, 0.40, 0.46, 0.15, z, 52)
        pill(c, col, 0.67, 0.40, 0.46, 0.15, z, -52)
        pill(c, col, 0.5, 0.78, 0.86, 0.15, z)
        dot(c, col, 0.20, 0.64, 0.14, z)
end

GLYPHS.coin = function(c, col, th, z)
        ring(c, col, 0.5, 0.5, 0.88, th + 0.5, z)
        ring(c, col, 0.5, 0.5, 0.42, th * 0.75, z + 1)
end

GLYPHS.dice = function(c, col, th, z)
        plate(c, col, 0.5, 0.5, 0.78, 0.78, 0.20, z)
        dot(c, D.Color.Surface0, 0.32, 0.32, 0.15, z + 1)
        dot(c, D.Color.Surface0, 0.5, 0.5, 0.15, z + 1)
        dot(c, D.Color.Surface0, 0.68, 0.68, 0.15, z + 1)
end

GLYPHS.paw = function(c, col, th, z)
        dot(c, col, 0.5, 0.72, 0.42, z)
        dot(c, col, 0.19, 0.38, 0.17, z)
        dot(c, col, 0.5, 0.28, 0.17, z)
        dot(c, col, 0.81, 0.38, 0.17, z)
end

GLYPHS.lock = function(c, col, th, z)
        ring(c, col, 0.5, 0.42, 0.52, th, z)          -- shackle (lower half covered)
        plate(c, col, 0.5, 0.72, 0.60, 0.42, 0.10, z + 1) -- body
        dot(c, D.Color.Surface0, 0.5, 0.72, 0.12, z + 2)
end

GLYPHS.check = function(c, col, _th, z)
        pill(c, col, 0.35, 0.60, 0.13, 0.30, z, 45)
        pill(c, col, 0.58, 0.47, 0.14, 0.62, z, -45)
end

GLYPHS.close = function(c, col, _th, z)
        pill(c, col, 0.5, 0.5, 0.15, 0.82, z, 45)
        pill(c, col, 0.5, 0.5, 0.15, 0.82, z, -45)
end

GLYPHS.arrowup = function(c, col, _th, z)
        pill(c, col, 0.5, 0.58, 0.16, 0.52, z)
        pill(c, col, 0.36, 0.40, 0.16, 0.34, z, 45)
        pill(c, col, 0.64, 0.40, 0.16, 0.34, z, -45)
end

GLYPHS.arrowdown = function(c, col, _th, z)
        pill(c, col, 0.5, 0.42, 0.16, 0.52, z)
        pill(c, col, 0.36, 0.60, 0.16, 0.34, z, -45)
        pill(c, col, 0.64, 0.60, 0.16, 0.34, z, 45)
end

GLYPHS.ranch = function(c, col, _th, z)
        pill(c, col, 0.38, 0.30, 0.13, 0.42, z, 40)
        pill(c, col, 0.62, 0.30, 0.13, 0.42, z, -40)
        plate(c, col, 0.5, 0.68, 0.72, 0.42, 0.06, z)
        plate(c, col, 0.5, 0.68, 0.13, 0.42, 0.02, z + 1) -- door gap via darker inset
end

GLYPHS.fence = function(c, col, _th, z)
        -- fence: tall posts with rails that stop SHORT of the edges — an
        -- open pen, never the closed "#" hash shape
        pill(c, col, 0.24, 0.52, 0.12, 0.62, z)
        pill(c, col, 0.50, 0.52, 0.12, 0.62, z)
        pill(c, col, 0.76, 0.52, 0.12, 0.62, z)
        pill(c, col, 0.50, 0.38, 0.44, 0.11, z)
        pill(c, col, 0.50, 0.62, 0.44, 0.11, z)
end

GLYPHS.treadmill = function(c, col, th, z)
        ring(c, col, 0.28, 0.66, 0.30, th, z)
        ring(c, col, 0.72, 0.66, 0.30, th, z)
        pill(c, col, 0.5, 0.44, 0.72, 0.12, z, -6)
end

GLYPHS.speed = function(c, col, _th, z)
        pill(c, col, 0.32, 0.62, 0.13, 0.40, z, 50)
        pill(c, col, 0.44, 0.50, 0.13, 0.40, z, 50)
        pill(c, col, 0.68, 0.62, 0.13, 0.40, z, 50)
        pill(c, col, 0.80, 0.50, 0.13, 0.40, z, 50)
end

GLYPHS.gear = function(c, col, th, z)
        ring(c, col, 0.5, 0.5, 0.56, th, z)
        for i = 0, 7 do
                local ang = math.rad(i * 45)
                local fx = 0.5 + math.cos(ang) * 0.40
                local fy = 0.5 + math.sin(ang) * 0.40
                pill(c, col, fx, fy, 0.13, 0.13, z + 1, i * 45)
        end
end

GLYPHS.trophy = function(c, col, _th, z)
        plate(c, col, 0.5, 0.36, 0.54, 0.36, 0.06, z)
        pill(c, col, 0.5, 0.56, 0.10, 0.16, z)          -- stem
        plate(c, col, 0.5, 0.78, 0.40, 0.11, 0.03, z)     -- base
        pill(c, col, 0.26, 0.36, 0.09, 0.24, z)          -- handles
        pill(c, col, 0.74, 0.36, 0.09, 0.24, z)
end

GLYPHS.star = function(c, col, _th, z)
        plate(c, col, 0.5, 0.5, 0.52, 0.52, 0.03, z)
        local overlay = plate(c, col, 0.5, 0.5, 0.52, 0.52, 0.03, z + 1, "Rot")
        overlay.Rotation = 45
end

GLYPHS.shield = function(c, col, _th, z)
        plate(c, col, 0.5, 0.40, 0.66, 0.52, 0.14, z)
        pill(c, col, 0.42, 0.72, 0.13, 0.40, z, 50)
        pill(c, col, 0.58, 0.72, 0.13, 0.40, z, -50)
end

GLYPHS.clock = function(c, col, th, z)
        ring(c, col, 0.5, 0.5, 0.86, th, z)
        pill(c, col, 0.5, 0.37, 0.09, 0.26, z + 1)
        pill(c, col, 0.58, 0.5, 0.20, 0.09, z + 1)
end

GLYPHS.sun = function(c, col, th, z)
        ring(c, col, 0.5, 0.5, 0.46, th, z)
        for i = 0, 7 do
                local ang = math.rad(i * 45)
                local fx = 0.5 + math.cos(ang) * 0.36
                local fy = 0.5 + math.sin(ang) * 0.36
                pill(c, col, fx, fy, 0.09, 0.17, z + 1, i * 45)
        end
end

GLYPHS.scroll = function(c, col, th, z)
        plate(c, col, 0.5, 0.5, 0.56, 0.62, 0.06, z)
        pill(c, col, 0.5, 0.22, 0.70, 0.13, z + 1)       -- rolled top
        pill(c, col, 0.5, 0.78, 0.70, 0.13, z + 1)       -- rolled bottom
        pill(c, col, 0.5, 0.5, 0.26, 0.07, z + 2)        -- text lines
        pill(c, col, 0.5, 0.63, 0.34, 0.07, z + 2)
end

GLYPHS.book = function(c, col, th, z)
        plate(c, col, 0.33, 0.5, 0.42, 0.64, 0.06, z)
        plate(c, col, 0.67, 0.5, 0.42, 0.64, 0.06, z)
        pill(c, col, 0.5, 0.5, 0.10, 0.66, z + 1)        -- spine
end

GLYPHS.boss = function(c, col, th, z)
        ring(c, col, 0.5, 0.56, 0.50, th, z)
        pill(c, col, 0.26, 0.26, 0.11, 0.30, z, 35)     -- horns
        pill(c, col, 0.74, 0.26, 0.11, 0.30, z, -35)
        dot(c, col, 0.5, 0.5, 0.13, z + 1)
end

GLYPHS.warn = function(c, col, th, z)
        local d = plate(c, col, 0.5, 0.42, 0.62, 0.62, 0.04, z, "Rot")
        d.Rotation = 45
        pill(c, D.Color.Surface0, 0.5, 0.46, 0.09, 0.22, z + 1)
        dot(c, D.Color.Surface0, 0.5, 0.66, 0.09, z + 1)
end

GLYPHS.info = function(c, col, th, z)
        ring(c, col, 0.5, 0.5, 0.86, th, z)
        dot(c, col, 0.5, 0.30, 0.11, z + 1)
        pill(c, col, 0.5, 0.58, 0.10, 0.30, z + 1)
end

GLYPHS.sound = function(c, col, _th, z)
        pill(c, col, 0.26, 0.56, 0.12, 0.42, z)
        pill(c, col, 0.50, 0.50, 0.12, 0.62, z)
        pill(c, col, 0.74, 0.44, 0.12, 0.80, z)
end

GLYPHS.potion = function(c, col, th, z)
        pill(c, col, 0.5, 0.26, 0.14, 0.20, z)          -- neck
        dot(c, col, 0.5, 0.64, 0.46, z)                 -- bulb
        pill(c, col, 0.5, 0.12, 0.26, 0.09, z + 1)      -- cork
end

GLYPHS.zone = function(c, col, th, z)
        local d = plate(c, col, 0.5, 0.40, 0.44, 0.44, 0.03, z, "Rot")
        d.Rotation = 45
        dot(c, col, 0.5, 0.70, 0.16, z + 1)
        pill(c, col, 0.5, 0.72, 0.13, 0.30, z + 1)
end

GLYPHS.rebirth = function(c, col, th, z)
        ring(c, col, 0.5, 0.5, 0.72, th, z)
        pill(c, col, 0.62, 0.24, 0.14, 0.24, z + 1, 45)
        pill(c, col, 0.74, 0.34, 0.14, 0.24, z + 1, -45)
end

GLYPHS.code = function(c, col, _th, z)
        pill(c, col, 0.34, 0.5, 0.13, 0.34, z, 60)
        pill(c, col, 0.66, 0.5, 0.13, 0.34, z, -60)
        pill(c, col, 0.5, 0.5, 0.09, 0.52, z + 1, 70)
end

--------------------------------------------------------------------
-- Public builder
--------------------------------------------------------------------

-- Icons.Create("coin", { Parent=..., Size=20, Color=..., ZIndex=, ... })
function Icons.Create(name: string, props: { [string]: any }): Frame
        local size = props.Size or 20
        local color = props.Color or D.Color.Accent
        local glyph = GLYPHS[name]
        local holder = rect({
                Name = props.Name or ("Icon_" .. name),
                Position = props.Position,
                AnchorPoint = props.AnchorPoint,
                Size = UDim2.new(0, size, 0, size),
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                ZIndex = props.ZIndex or 5,
                LayoutOrder = props.LayoutOrder or 0,
                Parent = props.Parent,
        })
        if glyph ~= nil then
                local th = math.max(1.4, size * 0.075)
                glyph(holder, color, th, props.ZIndex or 5)
        end
        return holder
end

-- Is a glyph name valid?
function Icons.Exists(name: string): boolean
        return GLYPHS[name] ~= nil
end

--------------------------------------------------------------------
-- Creature marks: archetype-aware silhouettes tinted from species data
--------------------------------------------------------------------

-- species = Config.Species entry (Archetype/Body/Accent/Scale used when given)
function Icons.Creature(species: { [string]: any }, props: { [string]: any }): Frame
        local size = props.Size or 48
        local archetype = tostring(species.Archetype or "Quad")
        local color = props.Color
        if color == nil then
                color = species.Body or D.Color.Accent
        end
        local holder = rect({
                Name = props.Name or "Icon_Creature",
                Position = props.Position,
                AnchorPoint = props.AnchorPoint,
                Size = UDim2.new(0, size, 0, size),
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                ZIndex = props.ZIndex or 5,
                Parent = props.Parent,
        })
        local th = math.max(1.4, size * 0.075)
        if archetype == "Bird" then
                dot(holder, color, 0.46, 0.55, 0.34, 5)          -- body
                dot(holder, color, 0.66, 0.40, 0.20, 5)          -- head
                pill(holder, color, 0.80, 0.40, 0.12, 0.10, 6, 40)  -- beak
                pill(holder, color, 0.40, 0.52, 0.22, 0.09, 6, -18) -- wing
                pill(holder, color, 0.22, 0.66, 0.14, 0.09, 6, 25)  -- tail
                pill(holder, color, 0.44, 0.78, 0.05, 0.14, 6)     -- leg
                pill(holder, color, 0.56, 0.78, 0.05, 0.14, 6)
        elseif archetype == "Boss" or archetype == "Alpha" then
                GLYPHS.boss(holder, color, th, 5)
        else
                -- Quad: body + head + 4 legs + tail
                plate(holder, color, 0.46, 0.48, 0.50, 0.30, 0.10, 5)
                dot(holder, color, 0.72, 0.40, 0.20, 5)
                pill(holder, color, 0.86, 0.44, 0.09, 0.08, 6, 30) -- ear/horn
                pill(holder, color, 0.28, 0.50, 0.15, 0.08, 6, -30) -- tail
                for _, lx in ipairs({ 0.28, 0.42, 0.54, 0.66 }) do
                        pill(holder, color, lx, 0.72, 0.07, 0.18, 5)
                end
        end
        return holder
end

return Icons
