--!strict
-- WAVE HUNT — Main.client.lua: bootstraps the client controllers.
--
-- Boot order matters:
--   Notifications + Sound + Dock first (shared plumbing),
--   then UIController (HUD/panels, registers Shop/Ranch/Settings in the dock),
--   then feel controllers (camera/input/crosshair),
--   then retention layers (dice fx, quests, codex — register their dock entries),
--   finally the tutorial.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterPlayerScripts = script.Parent :: Instance

local Modules = StarterPlayerScripts:WaitForChild("Client"):WaitForChild("Modules")

local RemoteProxy = {}
do
        -- tiny shared proxy so controllers can reach remotes before any init order
        local remotesFolder = ReplicatedStorage:WaitForChild("Remotes")
        local Shared = ReplicatedStorage:WaitForChild("Shared")
        local Config = require(Shared:WaitForChild("Config"))

        function RemoteProxy.Get(name: string): any
                return remotesFolder:WaitForChild(Config.Remotes[name] or name)
        end

        function RemoteProxy.Event(name: string): any
                return RemoteProxy.Get(name)
        end

        function RemoteProxy.Function(name: string): any
                return RemoteProxy.Get(name)
        end
end

local UIController = require(Modules:WaitForChild("UIController"))
local Notifications = require(Modules:WaitForChild("Notifications"))
local SoundController = require(Modules:WaitForChild("SoundController"))
local CameraController = require(Modules:WaitForChild("CameraController"))
local InputController = require(Modules:WaitForChild("InputController"))
local CrosshairFX = require(Modules:WaitForChild("CrosshairFX"))
local DiceFXController = require(Modules:WaitForChild("DiceFXController"))
local QuestUI = require(Modules:WaitForChild("QuestUI"))
local TutorialController = require(Modules:WaitForChild("TutorialController"))
local CodexUI = require(Modules:WaitForChild("CodexUI"))
local Dock = require(Modules:WaitForChild("Dock"))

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

-- shooting feel: camera aim -> input pipeline -> crosshair/tracers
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

-- dopamine + retention layers
DiceFXController.Init(Services)
QuestUI.Init(Services)
QuestUI.Start()
CodexUI.Init(Services)
CodexUI.Start()
TutorialController.Init(Services)

print("[WaveHunt] client bootstrap complete")
