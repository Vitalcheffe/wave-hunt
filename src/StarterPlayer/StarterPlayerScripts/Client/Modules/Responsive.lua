--!strict
-- WAVE HUNT — Responsive: one shared viewport-scaling + safe-area manager.
--
-- Every ScreenGui in the game applies the SAME responsive rule so panels and
-- HUD never disagree about size:
--   scale = clamp(viewportWidth / REFERENCE_WIDTH, MIN_SCALE, MAX_SCALE)
-- plus, on very wide-but-short viewports (phones in landscape), a secondary
-- height clamp so fixed-height panels stay fully visible.
--
-- All signal connections are REGISTERED per ScreenGui and CLEANED via
-- Release() (the previous hand-rolled implementations leaked one listener
-- per camera swap).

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

-- [gui] = { Scale = UIScale, Conns = { RBXScriptConnection } }
local registry: { [ScreenGui]: { [string]: any } } = {}
setmetatable(registry, { __mode = "k" })

local function viewport(): (number, number)
	local camera = workspace.CurrentCamera
	if camera == nil then
		return Responsive.REFERENCE_WIDTH, Responsive.REFERENCE_HEIGHT
	end
	local size = camera.ViewportSize
	return size.X, size.Y
end

-- computed scale for the current viewport; exposed for modules that need to
-- convert a px budget (e.g. toast stacking height)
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

-- Attach a responsive UIScale to a ScreenGui (idempotent). Returns the scale.
function Responsive.Apply(gui: ScreenGui): UIScale
	local existing = registry[gui]
	if existing ~= nil and existing.Scale ~= nil then
		return existing.Scale :: UIScale
	end
	local scale = Instance.new("UIScale")
	scale.Name = "ResponsiveScale"
	scale.Scale = Responsive.Scale()
	scale.Parent = gui

	local state = { Scale = scale, Conns = {} :: { RBXScriptConnection } }
	registry[gui] = state

	-- re-evaluate at a low cadence; a lerp-free jump only happens when the
	-- computed target differs by >0.01 (resize, rotation, camera swap)
	table.insert(state.Conns, RunService.Heartbeat:Connect(function()
		local target = Responsive.Scale()
		if math.abs(scale.Scale - target) > 0.01 then
			scale.Scale = target
		end
	end))

	return scale
end

function Responsive.Release(gui: ScreenGui)
	local state = registry[gui]
	if state == nil then
		return
	end
	for _, conn in ipairs(state.Conns) do
		conn:Disconnect()
	end
	if state.Scale ~= nil then
		(state.Scale :: UIScale):Destroy()
	end
	registry[gui] = nil
end

return Responsive
