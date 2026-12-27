--!strict
-- WAVE HUNT — Main.client.lua: bootstraps the client controllers.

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

local Services: { [string]: any } = {}
Services.RemoteService = RemoteProxy
Services.SoundController = SoundController
Services.Notifications = Notifications

Notifications.Init(Services)
SoundController.Init(Services)
UIController.Init(Services)

print("[WaveHunt] client bootstrap complete")
