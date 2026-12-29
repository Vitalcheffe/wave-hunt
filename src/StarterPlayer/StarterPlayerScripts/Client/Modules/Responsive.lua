--!strict
-- WAVE HUNT — Responsive v2: anchor-true wrapper + inner UIScale.
--
-- WHY v2 EXISTS: v1 attached one UIScale to every ScreenGui. In the engine a
-- UIScale under a ScreenGui scales ALL resolved geometry toward the screen
-- origin, so edge-anchored HUD (weapon bar, zone plate) and centered panels
-- DRIFT toward the top-left on small viewports. v2 instead gives every
-- top-level cluster a transparent anchor-true WRAPPER:
--
--   wrapper  : Position/Size computed in code — UDim2 scale components stay
--              literal (edge/center anchors stay TRUE at every viewport),
--              offsets multiplied by the responsive scale
--   cluster  : reparented inside the wrapper at (0,0), keeps its desktop
--              literal Size, and carries an inner UIScale so the whole
--              subtree scales uniformly around the wrapper's top-left
--
-- The cluster therefore lands exactly where the desktop design anchored it,
-- at exactly the scaled size, at every viewport — no drift, no internal
-- breakage. Relayout re-applies on viewport changes (resize, rotation).
--
-- Rules (unchanged from v1):
--   scale = clamp(viewportWidth / REFERENCE_WIDTH, MIN_SCALE, MAX_SCALE)
--   landscape phones (height-starved) shrink a touch more.
--
-- Motion note: code that re-positions or re-sizes a mounted cluster must
-- target the WRAPPER (Responsive.MountOf(el)) and multiply new offsets by
-- Responsive.Scale() — the cluster itself stays pinned at (0,0) inside.
-- All connections are registered per ScreenGui and cleaned via Release();
-- the mount registry is weak-keyed so destroyed elements drop out.

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")

local Responsive = {}

-- reference design viewport (desktop / large tablet)
Responsive.REFERENCE_WIDTH = 1280
Responsive.REFERENCE_HEIGHT = 720
Responsive.MIN_SCALE = 0.62
Responsive.MAX_SCALE = 1.08

local player = Players.LocalPlayer

-- [gui] = { Conns = { RBXScriptConnection } } (weak keys: dead guis drop out)
local registry: { [ScreenGui]: { [string]: any } } = {}
setmetatable(registry, { __mode = "k" })

-- mount registry (weak keys: destroyed wrappers drop out of the sweep)
-- [cluster] = { wrapper: Frame, pos: {sx, ox, sy, oy}, size: {sw, ow, sh, oh} }
local mounts: { [GuiObject]: { [string]: any } } = {}
setmetatable(mounts, { __mode = "k" })

local sharedConn: RBXScriptConnection? = nil
local lastScale = -1

local function viewport(): (number, number)
        local camera = workspace.CurrentCamera
        if camera == nil then
                return Responsive.REFERENCE_WIDTH, Responsive.REFERENCE_HEIGHT
        end
        local size = camera.ViewportSize
        return size.X, size.Y
end

-- computed scale for the current viewport; exposed for modules that need to
-- convert a px budget (e.g. toast stacking height, motion size literals)
function Responsive.Scale(): number
        local w, h = viewport()
        local base = math.clamp(w / Responsive.REFERENCE_WIDTH, Responsive.MIN_SCALE, Responsive.MAX_SCALE)
        -- landscape phones: height-starved viewports shrink UI a touch more
        local heightRatio = h / Responsive.REFERENCE_HEIGHT
        if heightRatio < 0.6 then
                local extra = math.clamp(heightRatio / 0.6, 0.72, 1)
                return math.max(Responsive.MIN_SCALE, base * extra)
        end
        return base
end

function Responsive.IsTouch(): boolean
        return UserInputService.TouchEnabled and not UserInputService.MouseEnabled
end

function Responsive.SafeMargins(): (number, number)
        local _, h = viewport()
        if h / Responsive.REFERENCE_HEIGHT < 0.7 then
                return 10, 10
        end
        return 12, 12
end

--------------------------------------------------------------------
-- Mount: wrap one top-level cluster with an anchor-true wrapper
--------------------------------------------------------------------
-- gui    : the ScreenGui that owns the cluster
-- el     : the top-level GuiObject (currently a direct child of gui)
-- pos    : { sx, ox, sy, oy } base Position components (offsets are px at scale 1)
-- size   : { sw, ow, sh, oh } base Size components of the CLUSTER (desktop px)
-- anchor : the cluster's design AnchorPoint (the wrapper takes it over)
--
-- After the call, `el` lives inside a transparent wrapper at (0,0) with its
-- desktop-literal size and an inner UIScale; the wrapper holds the true
-- anchor. Responsive.MountOf(el) returns the wrapper for retargeted motion.
function Responsive.Mount(gui: ScreenGui, el: GuiObject, pos: { number }, size: { number }, anchor: Vector2?)
        local s = Responsive.Scale()
        local a = anchor or Vector2.new(0, 0)
        local wrapper = Instance.new("Frame")
        wrapper.Name = el.Name .. "_Mount"
        wrapper.BackgroundTransparency = 1
        wrapper.BorderSizePixel = 0
        wrapper.AnchorPoint = a
        wrapper.Position = UDim2.new(pos[1], pos[2] * s, pos[3], pos[4] * s)
        wrapper.Size = UDim2.new(size[1], size[2] * s, size[3], size[4] * s)
        wrapper.ZIndex = el.ZIndex
        -- The wrapper itself never governs visibility: the cluster's own
        -- Visible flag stays the single source (child hidden under a visible
        -- transparent wrapper renders nothing, so no signal syncing needed).
        wrapper.Parent = gui

        -- The cluster keeps its DESIGN anchor and pins at the wrapper's
        -- equivalent point (wrapper == cluster base size, so the pin makes
        -- the cluster fill the wrapper exactly, rendered at x s). Keeping the
        -- design anchor means Size tweens on the cluster grow symmetrically
        -- in the intended direction at EVERY viewport, unscaled literals.
        el.AnchorPoint = a
        el.Position = UDim2.new(a.X, 0, a.Y, 0)
        el.Size = UDim2.new(size[1], size[2], size[3], size[4])
        -- reuse the cluster's own UIScale when it has one (e.g. a panel's
        -- PanelScale entrance scaler) so a cluster never carries two scalers
        local scaler: UIScale? = nil
        for _, child in ipairs(el:GetChildren()) do
                if child.ClassName == "UIScale" then
                        scaler = child :: UIScale
                        break
                end
        end
        if scaler == nil then
                local fresh = Instance.new("UIScale")
                fresh.Name = "ResponsiveScale"
                fresh.Parent = el
                scaler = fresh
        end
        scaler.Scale = s
        el.Parent = wrapper

        mounts[el] = { wrapper = wrapper, pos = pos, size = size, scaler = scaler }
        return wrapper
end

-- The anchor-true wrapper that owns a mounted cluster's placement.
function Responsive.MountOf(el: GuiObject): Frame?
        local m = mounts[el]
        if m ~= nil then
                return m.wrapper
        end
        return nil
end

-- Update a mounted wrapper's placement from new base components (offsets
-- are desktop px; they are multiplied by the current scale here).
function Responsive.Remount(el: GuiObject, pos: { number }, size: { number })
        local m = mounts[el]
        if m == nil then
                return
        end
        m.pos = pos
        m.size = size
        local s = Responsive.Scale()
        local wrapper = m.wrapper :: Frame
        wrapper.Position = UDim2.new(pos[1], pos[2] * s, pos[3], pos[4] * s)
        wrapper.Size = UDim2.new(size[1], size[2] * s, size[3], size[4] * s)
end

-- Show/hide a mounted cluster through the wrapper (visibility of the cluster
-- itself stays true — the wrapper carries the state).
function Responsive.SetMountedVisible(el: GuiObject, visible: boolean)
        local m = mounts[el]
        if m ~= nil then
                local wrapFrame = m.wrapper
                if wrapFrame ~= nil then
                        wrapFrame.Visible = visible
                end
        else
                el.Visible = visible
        end
end

local function relayoutAll()
        local s = Responsive.Scale()
        for _, m in pairs(mounts) do
                local wrapFrame = m.wrapper
                if wrapFrame ~= nil and wrapFrame.Parent ~= nil then
                        local pos = m.pos
                        local size = m.size
                        wrapFrame.Position = UDim2.new(pos[1], pos[2] * s, pos[3], pos[4] * s)
                        wrapFrame.Size = UDim2.new(size[1], size[2] * s, size[3], size[4] * s)
                        local scaler = m.scaler
                        if scaler ~= nil and scaler.Parent ~= nil then
                                scaler.Scale = s
                        end
                end
        end
end

local function ensureHeartbeat()
        if sharedConn ~= nil then
                return
        end
        lastScale = Responsive.Scale()
        sharedConn = RunService.Heartbeat:Connect(function()
                local target = Responsive.Scale()
                if math.abs(target - lastScale) > 0.01 then
                        lastScale = target
                        relayoutAll()
                end
        end)
end

-- Register a ScreenGui with the responsive system (idempotent). Returns the
-- current scale. v2 attaches NO UIScale to the ScreenGui itself — clusters
-- opt into Mount().
function Responsive.Apply(gui: ScreenGui): number
        local existing = registry[gui]
        if existing ~= nil then
                return Responsive.Scale()
        end
        local state = { Conns = {} :: { RBXScriptConnection } }
        registry[gui] = state
        ensureHeartbeat()
        return Responsive.Scale()
end

function Responsive.Release(gui: ScreenGui)
        local state = registry[gui]
        if state == nil then
                return
        end
        for _, conn in ipairs(state.Conns) do
                conn:Disconnect()
        end
        registry[gui] = nil
end

return Responsive
