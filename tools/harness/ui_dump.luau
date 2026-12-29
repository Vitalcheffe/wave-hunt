-- WAVE HUNT — UI tree dumper (tools/harness/ui_dump.luau)
-- Boots the REAL server + the REAL client controllers (exact boot order of
-- client_scenario.luau), drives a gallery of UI scenes through the same
-- remote contracts, then prints ONE JSON tree of PlayerGui per scene on
-- stdout between ===SCENE=== markers.
--
--   luau tools/harness/ui_dump.luau > tools/render/output/dump.txt
--   python3 tools/render/ui_render.py tools/render/output/dump.txt
--
-- What this feeds: the approximation rasterizer (layout/contrast/hierarchy
-- inspection). What this is NOT: Roblox raster output. Fonts, gradients and
-- effects differ; geometry (UDim2 tree), colors, text and layering are the
-- real values built by the real game code.
--
-- Scene gallery (all through the real event pipeline):
--   boot      splash veil before the first stats dismissal
--   hud       stats applied, wave idle, dock, tutorial hidden
--   wave      MEGA warning at t-3 + vignette armed
--   sweep     wave sweeping, vignette engaged
--   capture   golden hour pill + alpha hero card + alpha bar + capture card
--   notify    toast stack, mixed kinds
--   tutorial  tutorial step card
--   shop      shop panel, ARMES tab (F key through InputBegan)
--   shop_fence shop panel, ENCLOS tab clicked through the real tab button
--   ranch     ranch panel (R key)
--   settings  settings panel (O key)
--   quests    quest hub (Q key) after a real RE_QuestUpdated payload
--   codex     codex open (SetVisible) — 24 real species cards
--   codex_detail codex with a card clicked -> detail strip
--   confirm   confirm dialog over the shop
--   *_phone   hud/wave/shop/codex/capture re-driven at 844x390 (landscape
--             phone) so Responsive's real clamped scale shows
--   *_tablet  hud at 1024x768

local Mock = require("./roblox_mock")

----------------------------------------------------------------------
-- module loading (server side, same as client_scenario.luau)
----------------------------------------------------------------------

local SharedFolder = Mock.Shared
local ServerModulesFolder = Mock.ModulesFolder

local MODULE_NAMES = {
        "Config", "Util",
        "EventHub", "RemoteService", "DataManager", "MapService", "SpeciesService",
        "WaveService", "WeaponService", "CaptureService", "RanchService",
        "TrainingService", "UpgradeService", "RebirthService", "MonetizationService",
        "LeaderboardService", "SecurityService", "QuestService", "SelfTest",
        "AlphaService", "BestiaryService", "EventService", "CreatureRecipes",
}

local function scriptFor(name: string, parent: any): any
        local inst = Mock.Instance.new("ModuleScript", name)
        inst.Parent = parent
        return inst
end

local sharedInstances: { [string]: any } = {}
sharedInstances.Config = scriptFor("Config", SharedFolder)
sharedInstances.Util = scriptFor("Util", SharedFolder)
local moduleInstances: { [string]: any } = {}
for _, name in ipairs(MODULE_NAMES) do
        if name ~= "Config" and name ~= "Util" then
                moduleInstances[name] = scriptFor(name, ServerModulesFolder)
        end
end
local MainInstance = Mock.Instance.new("Script", "Main")
MainInstance.Parent = rawget(ServerModulesFolder, "_parent")

local loaded: { [string]: any } = {}
local requireInstance: (any) -> any

local function loadByName(name: string): any
        if loaded[name] then
                return loaded[name]
        end
        local path
        if name == "Config" or name == "Util" then
                path = "./build/Shared/" .. name
        elseif name == "Main" then
                path = "./build/Server/Main.server"
        else
                path = "./build/Modules/" .. name
        end
        local wrapped = require(path)
        local scriptInst
        if name == "Config" or name == "Util" then
                scriptInst = sharedInstances[name]
        elseif name == "Main" then
                scriptInst = MainInstance
        else
                scriptInst = moduleInstances[name]
        end
        loaded[name] = wrapped(
                scriptInst, Mock.game, Mock.workspace, requireInstance,
                Mock.Instance, Mock.Color3, Mock.ColorSequence, Mock.CFrame, Mock.Enum, Mock.RaycastParams,
                Mock.NumberRange, Mock.NumberSequence, Mock.NumberSequenceKeypoint,
                Mock.Random, Mock.TweenInfo, Mock.UDim, Mock.UDim2, Mock.Vector2, Mock.Vector3,
                Mock.os, Mock.task, print, Mock.warn, Mock.ColorSequenceKeypoint, Mock.typeof
        )
        return loaded[name]
end

function requireInstance(inst: any): any
        return loadByName(tostring(rawget(inst, "Name")))
end

----------------------------------------------------------------------
-- client module loading (StarterPlayerScripts/Client/Modules tree)
----------------------------------------------------------------------

local CLIENT_NAMES = {
        "DesignTokens", "Motion", "UIComponents", "Icons", "Responsive", "Dock",
        "Notifications", "SoundController", "CameraController",
        "InputController", "CrosshairFX", "UIController", "DiceFXController",
        "QuestUI", "CodexUI", "TutorialController",
}

local clientModulesFolder = Mock.Instance.new("Folder", "Modules")
local clientFolder = Mock.Instance.new("Folder", "Client")
local starterScripts = Mock.Instance.new("Folder", "StarterPlayerScripts")
clientModulesFolder.Parent = clientFolder
clientFolder.Parent = starterScripts

local clientInstances: { [string]: any } = {}
for _, name in ipairs(CLIENT_NAMES) do
        local inst = Mock.Instance.new("ModuleScript", name)
        inst.Parent = clientModulesFolder
        clientInstances[name] = inst
end

local clientLoaded: { [string]: any } = {}
local requireClientInstance: (any) -> any

local function loadClient(name: string): any
        if clientLoaded[name] then
                return clientLoaded[name]
        end
        local wrapped = require("./build/Client/" .. name)
        clientLoaded[name] = wrapped(
                clientInstances[name], Mock.game, Mock.workspace, requireClientInstance,
                Mock.Instance, Mock.Color3, Mock.ColorSequence, Mock.CFrame, Mock.Enum, Mock.RaycastParams,
                Mock.NumberRange, Mock.NumberSequence, Mock.NumberSequenceKeypoint,
                Mock.Random, Mock.TweenInfo, Mock.UDim, Mock.UDim2, Mock.Vector2, Mock.Vector3,
                Mock.os, Mock.task, print, Mock.warn, Mock.ColorSequenceKeypoint, Mock.typeof
        )
        return clientLoaded[name]
end

function requireClientInstance(inst: any): any
        if rawget(inst, "_parent") == clientModulesFolder then
                return loadClient(tostring(rawget(inst, "Name")))
        end
        return requireInstance(inst)
end

----------------------------------------------------------------------
-- boot the real server, then the real client controllers
----------------------------------------------------------------------

loadByName("Main")

local alice = Mock.addPlayer(1001, "Alice")
Mock.spawnCharacter(alice, Mock.Vector3.new(0, 3, -20))
Mock.run(3) -- ranch auto-claim + profile load

local playerGui = alice:FindFirstChild("PlayerGui")

-- Responsive v2: mounted clusters live inside a transparent "<Name>_Mount"
-- wrapper; resolve either shape.
local function topCluster(gui: any, name: string): any
        local direct = gui:FindFirstChild(name)
        if direct ~= nil then
                return direct
        end
        local wrap = gui:FindFirstChild(name .. "_Mount")
        if wrap ~= nil then
                return wrap:FindFirstChild(name)
        end
        return nil
end


local Config = loaded.Config

local RemoteProxy = {}
function RemoteProxy.Get(name: string): any
        return Mock.Remotes:WaitForChild(Config.Remotes[name] or name)
end
function RemoteProxy.Event(name: string): any
        return RemoteProxy.Get(name)
end
function RemoteProxy.Function(name: string): any
        return RemoteProxy.Get(name)
end

local Notifications = loadClient("Notifications")
local SoundController = loadClient("SoundController")
local Dock = loadClient("Dock")
local CameraController = loadClient("CameraController")
local InputController = loadClient("InputController")
local CrosshairFX = loadClient("CrosshairFX")
local UIController = loadClient("UIController")
local DiceFXController = loadClient("DiceFXController")
local QuestUI = loadClient("QuestUI")
local CodexUI = loadClient("CodexUI")
local TutorialController = loadClient("TutorialController")

local Services: { [string]: any } = {}
Services.RemoteService = RemoteProxy
Services.SoundController = SoundController
Services.Notifications = Notifications
Services.Dock = Dock
Services.UIController = UIController

Notifications.Init(Services)
SoundController.Init(Services)
Dock.Init(Services)
UIController.Init(Services)

Services.CameraController = CameraController
Services.InputController = InputController
Services.CrosshairFX = CrosshairFX
Services.DiceFX = DiceFXController
Services.QuestUI = QuestUI
Services.CodexUI = CodexUI

CameraController.Init(Services)
InputController.Init(Services)
CrosshairFX.Init(Services)
CameraController.Start()
InputController.Start()
CrosshairFX.Start()

DiceFXController.Init(Services)
QuestUI.Init(Services)
QuestUI.Start()
CodexUI.Init(Services)
CodexUI.Start()
TutorialController.Init(Services)

----------------------------------------------------------------------
-- JSON serializer (compact, one line per scene)
----------------------------------------------------------------------

local ESCAPE_MAP = {
        ["\""] = "\\\"",
        ["\\"] = "\\\\",
        ["\n"] = "\\n",
        ["\r"] = "\\r",
        ["\t"] = "\\t",
}

local function jstr(s: string): string
        return "\"" .. string.gsub(s, "[\"\\\n\r\t]", ESCAPE_MAP) .. "\""
end

local function jnum(n: number): string
        if n ~= n then
                return "0" -- NaN never appears in the tree
        end
        if n == math.huge or n == -math.huge then
                return "9e99"
        end
        if math.floor(n) == n and math.abs(n) < 1e15 then
                return string.format("%d", n)
        end
        return string.format("%.5g", n)
end

local encodeValue: (any) -> string

local function encodeTable(t: { any }): string
        -- array when the first slot is populated
        if rawget(t, 1) ~= nil or next(t) == nil then
                local parts = {}
                for _, v in ipairs(t) do
                        table.insert(parts, encodeValue(v))
                end
                return "[" .. table.concat(parts, ",") .. "]"
        end
        local parts = {}
        for k, v in pairs(t) do
                table.insert(parts, jstr(tostring(k)) .. ":" .. encodeValue(v))
        end
        return "{" .. table.concat(parts, ",") .. "}"
end

encodeValue = function(v: any): string
        local tv = type(v)
        if tv == "string" then
                return jstr(v)
        elseif tv == "number" then
                return jnum(v)
        elseif tv == "boolean" then
                return tostring(v)
        elseif tv == "table" then
                return encodeTable(v)
        elseif tv == "nil" then
                return "null"
        end
        return "null"
end

----------------------------------------------------------------------
-- value converters (mock datatypes -> plain JSON values)
----------------------------------------------------------------------

local function hexColor(c: any): string?
        if type(c) ~= "table" then
                return nil
        end
        local r = c.r or c.R
        local g = c.g or c.G
        local b = c.b or c.B
        if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then
                return nil
        end
        return string.format("#%02X%02X%02X",
                math.floor(math.clamp(r, 0, 1) * 255 + 0.5),
                math.floor(math.clamp(g, 0, 1) * 255 + 0.5),
                math.floor(math.clamp(b, 0, 1) * 255 + 0.5))
end

local function convUDim(u: any): { number }
        if type(u) ~= "table" then
                return { 0, 0 }
        end
        return { u.Scale or 0, u.Offset or 0 }
end

local function convUDim2(u: any): { { number } }
        if type(u) ~= "table" then
                return { { 0, 0 }, { 0, 0 } }
        end
        return { convUDim(u.X), convUDim(u.Y) }
end

local function convVec2(v: any): { number }
        if type(v) ~= "table" then
                return { 0, 0 }
        end
        return { v.X or 0, v.Y or 0 }
end

local function convEnum(e: any): string?
        if type(e) == "table" and type(e.Name) == "string" then
                return e.Name
        end
        return nil
end

local function convGradient(cs: any): { { any } }?
        if type(cs) ~= "table" then
                return nil
        end
        local stops = {}
        if type(cs.a) == "table" and type(cs.a.Time) == "number" then
                -- keypoints form
                for _, kp in ipairs(cs.a) do
                        table.insert(stops, { kp.Time or 0, hexColor(kp.Color) })
                end
                if type(cs.b) == "table" and type(cs.b.Time) == "number" then
                        table.insert(stops, { cs.b.Time or 1, hexColor(cs.b.Color) })
                end
        else
                local a = hexColor(cs.a)
                local b = hexColor(cs.b)
                if a ~= nil then
                        table.insert(stops, { 0, a })
                        table.insert(stops, { 1, b or a })
                end
        end
        if #stops >= 2 then
                return stops
        end
        return nil
end

----------------------------------------------------------------------
-- instance serializer
----------------------------------------------------------------------

local function serializeInst(inst: any): { [string]: any }
        local node: { [string]: any } = {}
        local className = tostring(rawget(inst, "ClassName"))
        node.class = className
        node.name = tostring(rawget(inst, "Name"))

        local props: { [string]: any } = {}

        if className == "ScreenGui" then
                props.displayOrder = inst.DisplayOrder
                if props.displayOrder == nil then
                        props.displayOrder = 0
                end
                -- Enabled is stored in the mock's _props table (normal index)
                local enabled = inst.Enabled
                if enabled == false then
                        props.enabled = false
                end
        end

        if className == "UIScale" then
                local s = rawget(inst, "Scale")
                if type(s) == "number" then
                        props.scale = s
                end
        end

        local guiObject = className ~= "UICorner" and className ~= "UIStroke"
                and className ~= "UIScale" and className ~= "UIListLayout"
                and className ~= "UIGridLayout" and className ~= "UIGradient"
                and className ~= "UITextSizeConstraint" and className ~= "UIPadding"

        if guiObject then
                local pos = inst.Position
                if pos ~= nil then
                        props.pos = convUDim2(pos)
                end
                local size = inst.Size
                if size ~= nil then
                        props.size = convUDim2(size)
                end
                local anchor = inst.AnchorPoint
                if anchor ~= nil then
                        props.anchor = convVec2(anchor)
                end
                local rotation = inst.Rotation
                if type(rotation) == "number" and rotation ~= 0 then
                        props.rot = rotation
                end
                local visible = inst.Visible
                if visible == false then
                        props.visible = false
                end
                local zIndex = inst.ZIndex
                if type(zIndex) == "number" then
                        props.z = zIndex
                end
                local bg = inst.BackgroundColor3
                local bgHex = hexColor(bg)
                if bgHex ~= nil then
                        props.bg = bgHex
                end
                local bgT = inst.BackgroundTransparency
                if type(bgT) == "number" and bgT ~= 0 then
                        props.bgT = bgT
                end
                local border = inst.BorderSizePixel
                if type(border) == "number" and border > 0 then
                        props.border = border
                end
                local clips = inst.ClipsDescendants
                if clips == true then
                        props.clips = true
                end
                local auto = inst.AutomaticSize
                if auto ~= nil and type(auto) == "table" and auto.Name ~= nil and auto.Name ~= "None" then
                        props.autosize = auto.Name
                end
                local layoutOrder = inst.LayoutOrder
                if type(layoutOrder) == "number" and layoutOrder ~= 0 then
                        props.order = layoutOrder
                end

                -- text carriers
                if className == "TextLabel" or className == "TextButton" then
                        local text = inst.Text
                        if type(text) == "string" and #text > 0 then
                                props.text = text
                        end
                        local tc = hexColor(inst.TextColor3)
                        if tc ~= nil then
                                props.color = tc
                        end
                        local tt = inst.TextTransparency
                        if type(tt) == "number" and tt > 0 then
                                props.textT = tt
                        end
                        local ts = inst.TextSize
                        if type(ts) == "number" and ts > 0 then
                                props.textSize = ts
                        end
                        local font = convEnum(inst.Font)
                        if font ~= nil then
                                props.font = font
                        end
                        local xa = convEnum(inst.TextXAlignment)
                        if xa ~= nil and xa ~= "Center" then
                                props.xalign = xa
                        end
                        local ya = convEnum(inst.TextYAlignment)
                        if ya ~= nil and ya ~= "Center" then
                                props.yalign = ya
                        end
                        if inst.TextWrapped == true then
                                props.wrapped = true
                        end
                        if inst.TextScaled == true then
                                props.scaled = true
                        end
                        local strokeT = inst.TextStrokeTransparency
                        if type(strokeT) == "number" and strokeT < 1 then
                                props.textStroke = strokeT
                        end
                end

                if className == "ScrollingFrame" then
                        local canvas = inst.CanvasSize
                        if canvas ~= nil then
                                props.canvas = convUDim2(canvas)
                        end
                        local sbt = inst.ScrollBarThickness
                        if type(sbt) == "number" then
                                props.scrollbar = sbt
                        end
                end
        end

        if className == "UICorner" then
                local cr = inst.CornerRadius
                if cr ~= nil then
                        props.radius = convUDim(cr)
                end
        end
        if className == "UIStroke" then
                local c = hexColor(inst.Color)
                if c ~= nil then
                        props.strokeColor = c
                end
                local th = inst.Thickness
                if type(th) == "number" then
                        props.thickness = th
                end
                local tr = inst.Transparency
                if type(tr) == "number" then
                        props.strokeT = tr
                end
        end
        if className == "UIListLayout" then
                local p = inst.Padding
                if p ~= nil then
                        props.padding = convUDim(p)
                end
                local fd = convEnum(inst.FillDirection)
                if fd ~= nil then
                        props.direction = fd
                end
                local ha = convEnum(inst.HorizontalAlignment)
                if ha ~= nil and ha ~= "Left" then
                        props.halign = ha
                end
                local va = convEnum(inst.VerticalAlignment)
                if va ~= nil and va ~= "Top" then
                        props.valign = va
                end
        end
        if className == "UIGradient" then
                local stops = convGradient(inst.Color)
                if stops ~= nil then
                        props.gradient = stops
                end
                local rot = inst.Rotation
                if type(rot) == "number" then
                        props.gradientRot = rot
                end
        end
        if className == "UITextSizeConstraint" then
                local mx = inst.MaxTextSize
                if type(mx) == "number" then
                        props.maxText = mx
                end
                local mn = inst.MinTextSize
                if type(mn) == "number" then
                        props.minText = mn
                end
        end

        if next(props) ~= nil then
                node.props = props
        end

        local children = {}
        for _, child in ipairs(inst:GetChildren()) do
                local cn = tostring(rawget(child, "ClassName"))
                -- skip non-visual helper instances the renderer cannot use
                if cn ~= "BillboardGui" and cn ~= "SurfaceGui"
                        and cn ~= "Part" and cn ~= "Camera" and cn ~= "WorldModel" then
                        table.insert(children, serializeInst(child))
                end
        end
        if #children > 0 then
                node.ch = children
        end
        return node
end

----------------------------------------------------------------------
-- scene dump
----------------------------------------------------------------------

local function currentViewport(): (number, number)
        local cam = Mock.ClientCamera
        local size = cam.ViewportSize
        return size.X, size.Y
end

local sceneCount = 0

local function dumpScene(name: string)
        local vw, vh = currentViewport()
        local root = { class = "PlayerGui", ch = {} }
        for _, sg in ipairs(playerGui:GetChildren()) do
                table.insert(root.ch, serializeInst(sg))
        end
        sceneCount += 1
        io_write("===SCENE=== " .. name .. " " .. jstr(string.format("%dx%d", vw, vh)))
        io_write(encodeValue(root))
end

-- no io library in the Luau sandbox: emit through print (stdout)
io_write = print

----------------------------------------------------------------------
-- scene drivers
----------------------------------------------------------------------

local statsRemote = Mock.Remotes:WaitForChild("RE_StatsUpdated")
local waveRemote = Mock.Remotes:WaitForChild("RE_WaveUpdate")
local captureRemote = Mock.Remotes:WaitForChild("RE_CaptureResult")
local eventRemote = Mock.Remotes:WaitForChild("RE_EventBanner")
local shotRemote = Mock.Remotes:WaitForChild("RE_ShotResult")
local questRemote = Mock.Remotes:WaitForChild("RE_QuestUpdated")
local tutorialRemote = Mock.Remotes:WaitForChild("RE_TutorialStep")
local notifyRemote = Mock.Remotes:WaitForChild("RE_Notify")
local UserInputService = Mock.UserInputService

local function pressKey(keyCode: any)
        UserInputService.InputBegan:Fire({ KeyCode = keyCode, UserInputType = nil }, false)
end

local function fireStats(cash: number, income: number, range: number, rebirths: number, phase: string, waveType: string, countdown: number)
        statsRemote.OnClientEvent:Fire({
                Cash = cash, Income = income, Range = range, Rebirths = rebirths,
                Carried = false,
                Wave = { Phase = phase, Type = waveType, Countdown = countdown },
        })
end

----------------------------------------------------------------------
-- SCENE: boot (splash veil, pre-stats)
----------------------------------------------------------------------

Mock.run(0.35)
dumpScene("boot")

-- let the splash fully dismiss for every other scene
Mock.run(2.2)

----------------------------------------------------------------------
-- SCENE: hud (stats applied, wave idle)
----------------------------------------------------------------------

fireStats(123456, 420, 250, 1, "Idle", "Prime", 88)
Mock.run(0.6)
dumpScene("hud")

----------------------------------------------------------------------
-- SCENE: wave (MEGA warning, t-3)
----------------------------------------------------------------------

waveRemote.OnClientEvent:Fire({ Phase = "Warning", Type = "Mega", Countdown = 3 })
Mock.run(0.4)
dumpScene("wave")

----------------------------------------------------------------------
-- SCENE: sweep (vignette engaged)
----------------------------------------------------------------------

waveRemote.OnClientEvent:Fire({ Phase = "Sweep", Type = "Mega", Countdown = 0 })
Mock.run(0.4)
dumpScene("sweep")

----------------------------------------------------------------------
-- SCENE: capture (golden hour + alpha + capture card — rich alert state)
----------------------------------------------------------------------

eventRemote.OnClientEvent:Fire({ Kind = "GoldenHour", Phase = "Start", Duration = 90 })
eventRemote.OnClientEvent:Fire({ Kind = "AlphaSpawn", Species = "Taureau Titan", Zone = 2 })
shotRemote.OnClientEvent:Fire({ Ok = true, Alpha = { HP = 600, Max = 1000 } })
captureRemote.OnClientEvent:Fire({
        Species = { Name = "Lapin Sprint", Rarity = "Rare", Value = 240 },
        SizeName = "Moyen", MaterialName = "Bois", Value = 240,
        OneIn = "1 in 45", Dice = { 2, 3 }, Luck = 6,
        Pos = Mock.Vector3.new(0, 3, -50),
})
Mock.run(0.9)
dumpScene("capture")

-- release the alert layer for the quieter scenes
eventRemote.OnClientEvent:Fire({ Kind = "GoldenHour", Phase = "End" })
Mock.run(0.3)

----------------------------------------------------------------------
-- SCENE: notify (toast stack)
----------------------------------------------------------------------

notifyRemote.OnClientEvent:Fire({ Kind = "reward", Text = "Recompense recuperee : +500 $" })
notifyRemote.OnClientEvent:Fire({ Kind = "info", Text = "Heure d'or : chance x2 pendant 90 s" })
notifyRemote.OnClientEvent:Fire({ Kind = "warning", Text = "Vague MEGA dans 30 s" })
notifyRemote.OnClientEvent:Fire({ Kind = "error", Text = "Trop loin : rapproche-toi" })
Mock.run(0.4)
dumpScene("notify")

----------------------------------------------------------------------
-- SCENE: tutorial (step card)
----------------------------------------------------------------------

tutorialRemote.OnClientEvent:Fire({ Index = 1, StepId = "shoot", Title = "ETAPE 1", Desc = "Tire sur un animal sauvage", Done = false })
Mock.run(0.4)
dumpScene("tutorial")

----------------------------------------------------------------------
-- SCENE: shop (ARMES tab via F)
----------------------------------------------------------------------

pressKey(Mock.Enum.KeyCode.F)
Mock.run(0.5)
dumpScene("shop")

----------------------------------------------------------------------
-- SCENE: shop_fence (ENCLOS tab clicked through the real tab button)
----------------------------------------------------------------------

local shopPanel = topCluster(playerGui:FindFirstChild("WaveHuntPanels"), "ShopPanel")
local shopTabStrip = shopPanel:FindFirstChild("Tabs") -- UIComponents.TabBar root (respects props.Name)
local fenceTab = shopTabStrip:FindFirstChild("Tab_Fence")
fenceTab.MouseButton1Click:Fire()
Mock.run(0.4)
dumpScene("shop_fence")

pressKey(Mock.Enum.KeyCode.Escape)
Mock.run(0.4)

----------------------------------------------------------------------
-- SCENE: ranch (R)
----------------------------------------------------------------------

pressKey(Mock.Enum.KeyCode.R)
Mock.run(0.5)
dumpScene("ranch")

pressKey(Mock.Enum.KeyCode.Escape)
Mock.run(0.4)

----------------------------------------------------------------------
-- SCENE: settings (O)
----------------------------------------------------------------------

pressKey(Mock.Enum.KeyCode.O)
Mock.run(0.5)
dumpScene("settings")

pressKey(Mock.Enum.KeyCode.Escape)
Mock.run(0.4)

----------------------------------------------------------------------
-- SCENE: quests (Q) after a real quest payload
----------------------------------------------------------------------

questRemote.OnClientEvent:Fire({
        Date = "2026-12-28",
        Quests = {
                { Id = "q1", Desc = "Tire 10 fois", Goal = 10, Progress = 7, Complete = false, Claimed = false, Reward = { Cash = 500 } },
                { Id = "q2", Desc = "Capture 3 lapins", Goal = 3, Progress = 3, Complete = true, Claimed = false, Reward = { Cash = 800 } },
                { Id = "q3", Desc = "Attrape 5 especes differentes", Goal = 5, Progress = 2, Complete = false, Claimed = false, Reward = { Cash = 1200 } },
        },
        Achievements = {},
        Streak = { Count = 3, ClaimedToday = false, NextReward = 800 },
})
Mock.run(0.3)
pressKey(Mock.Enum.KeyCode.Q)
Mock.run(0.5)
dumpScene("quests")

pressKey(Mock.Enum.KeyCode.Escape)
Mock.run(0.4)

----------------------------------------------------------------------
-- SCENE: codex (open) + codex_detail (card clicked)
----------------------------------------------------------------------

CodexUI.SetVisible(true)
Mock.run(0.6) -- SetVisible fetches the (empty) server bestiary first

-- realistic mixed state pushed as a live discovery update (the way the
-- panel receives new data in a real session): 7 of 24 species caught
local bestiaryRemote = Mock.Remotes:WaitForChild("RE_BestiaryUpdated")
bestiaryRemote.OnClientEvent:Fire({
        SpeciesCount = 7,
        VariantCount = 5,
        Species = {
                { Id = 1, Count = 12, Sizes = { "Petit", "Moyen" }, Materials = { "Bois" } },
                { Id = 2, Count = 4, Sizes = { "Petit", "Moyen", "Grand" }, Materials = { "Bois", "Pierre" } },
                { Id = 3, Count = 1, Sizes = { "Moyen" }, Materials = { "Bois" } },
                { Id = 5, Count = 2, Sizes = { "Moyen" }, Materials = { "Bois", "Fer" } },
                { Id = 6, Count = 1, Sizes = { "Petit" }, Materials = { "Bois" } },
                { Id = 9, Count = 3, Sizes = { "Moyen", "Grand" }, Materials = { "Pierre" } },
                { Id = 10, Count = 1, Sizes = { "Moyen" }, Materials = { "Bois" } },
        },
        Milestones = { s1 = true, s3 = true, v1 = true },
})
Mock.run(0.3)
dumpScene("codex")

local codexGui = playerGui:FindFirstChild("WaveHuntCodex")
local codexPanel = topCluster(codexGui, "CodexPanel")
local anyCard = nil
for _, child in ipairs(codexPanel:FindFirstChild("Grid"):GetChildren()) do
        if child.Name == "CodexCard" then
                anyCard = child
                break
        end
end
if anyCard ~= nil then
        anyCard:FindFirstChild("Hit").MouseButton1Click:Fire()
end
Mock.run(0.4)
dumpScene("codex_detail")

CodexUI.SetVisible(false)
Mock.run(0.5)

----------------------------------------------------------------------
-- SCENE: confirm dialog over the shop
----------------------------------------------------------------------

pressKey(Mock.Enum.KeyCode.F)
Mock.run(0.5)
UIController.ShowConfirmDialog({
        Title = "TOUT VENDRE",
        Message = "Vendre tous les animaux de l'enclos ?",
        ConfirmText = "VENDRE",
        OnConfirm = function() end,
})
Mock.run(0.4)
dumpScene("confirm")

pressKey(Mock.Enum.KeyCode.Escape)
Mock.run(0.4)
-- second escape: the first one only released the confirm dialog, the shop
-- beneath it is still open — close it so the phone re-drives start clean
pressKey(Mock.Enum.KeyCode.Escape)
Mock.run(0.4)

----------------------------------------------------------------------
-- PHONE VIEWPORT (844x390) — Responsive's real clamped scale
----------------------------------------------------------------------

Mock.ClientCamera.ViewportSize = Mock.Vector2.new(844, 390)
Mock.run(0.2) -- heartbeat re-evaluates every UIScale

fireStats(123456, 420, 250, 1, "Idle", "Prime", 88)
Mock.run(0.5)
dumpScene("hud_phone")

waveRemote.OnClientEvent:Fire({ Phase = "Warning", Type = "Mega", Countdown = 3 })
Mock.run(0.4)
dumpScene("wave_phone")

pressKey(Mock.Enum.KeyCode.F)
Mock.run(0.5)
dumpScene("shop_phone")
pressKey(Mock.Enum.KeyCode.Escape)
Mock.run(0.4)

CodexUI.SetVisible(true)
Mock.run(0.6)
bestiaryRemote.OnClientEvent:Fire({ -- live state persists on the phone drive
        SpeciesCount = 7, VariantCount = 5,
        Species = {
                { Id = 1, Count = 12, Sizes = { "Petit", "Moyen" }, Materials = { "Bois" } },
                { Id = 2, Count = 4, Sizes = { "Petit", "Moyen", "Grand" }, Materials = { "Bois", "Pierre" } },
                { Id = 3, Count = 1, Sizes = { "Moyen" }, Materials = { "Bois" } },
                { Id = 5, Count = 2, Sizes = { "Moyen" }, Materials = { "Bois", "Fer" } },
                { Id = 6, Count = 1, Sizes = { "Petit" }, Materials = { "Bois" } },
                { Id = 9, Count = 3, Sizes = { "Moyen", "Grand" }, Materials = { "Pierre" } },
                { Id = 10, Count = 1, Sizes = { "Moyen" }, Materials = { "Bois" } },
        },
        Milestones = { s1 = true, s3 = true, v1 = true },
})
Mock.run(0.3)
dumpScene("codex_phone")
CodexUI.SetVisible(false)
Mock.run(0.5)

captureRemote.OnClientEvent:Fire({
        Species = { Name = "Lapin Sprint", Rarity = "Rare", Value = 240 },
        SizeName = "Moyen", MaterialName = "Bois", Value = 240,
        OneIn = "1 in 45", Dice = { 2, 3 }, Luck = 6,
        Pos = Mock.Vector3.new(0, 3, -50),
})
Mock.run(0.9)
dumpScene("capture_phone")

----------------------------------------------------------------------
-- TABLET VIEWPORT (1024x768)
----------------------------------------------------------------------

Mock.ClientCamera.ViewportSize = Mock.Vector2.new(1024, 768)
Mock.run(0.2)
fireStats(123456, 420, 250, 1, "Idle", "Prime", 88)
Mock.run(0.5)
dumpScene("hud_tablet")

----------------------------------------------------------------------
-- summary + error surface
----------------------------------------------------------------------

print("===DUMPDONE=== scenes=" .. tostring(sceneCount))
