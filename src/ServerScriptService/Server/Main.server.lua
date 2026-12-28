--!strict
-- WAVE HUNT — Main.server.lua: bootstrap. Order matters.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local Modules = ServerScriptService:WaitForChild("Server"):WaitForChild("Modules")

local RemoteService = require(Modules:WaitForChild("RemoteService"))
local DataManager = require(Modules:WaitForChild("DataManager"))
local EventHub = require(Modules:WaitForChild("EventHub"))
local MapService = require(Modules:WaitForChild("MapService"))
local LeaderboardService = require(Modules:WaitForChild("LeaderboardService"))
local SpeciesService = require(Modules:WaitForChild("SpeciesService"))
local WaveService = require(Modules:WaitForChild("WaveService"))
local WeaponService = require(Modules:WaitForChild("WeaponService"))
local CaptureService = require(Modules:WaitForChild("CaptureService"))
local RanchService = require(Modules:WaitForChild("RanchService"))
local TrainingService = require(Modules:WaitForChild("TrainingService"))
local UpgradeService = require(Modules:WaitForChild("UpgradeService"))
local RebirthService = require(Modules:WaitForChild("RebirthService"))
local MonetizationService = require(Modules:WaitForChild("MonetizationService"))
local SecurityService = require(Modules:WaitForChild("SecurityService"))
local QuestService = require(Modules:WaitForChild("QuestService"))
local AlphaService = require(Modules:WaitForChild("AlphaService"))
local BestiaryService = require(Modules:WaitForChild("BestiaryService"))
local EventService = require(Modules:WaitForChild("EventService"))
local SelfTest = require(Modules:WaitForChild("SelfTest"))

SelfTest.Run()

local remotesFolder = ReplicatedStorage:WaitForChild("Remotes")

local Services: { [string]: any } = {}

local function initAll()
        RemoteService.Init(remotesFolder)
        Services.RemoteService = RemoteService
        Services.EventHub = EventHub
        Services.DataManager = DataManager
        Services.MapService = MapService
        Services.SpeciesService = SpeciesService
        Services.WaveService = WaveService
        Services.WeaponService = WeaponService
        Services.CaptureService = CaptureService
        Services.RanchService = RanchService
        Services.TrainingService = TrainingService
        Services.UpgradeService = UpgradeService
        Services.RebirthService = RebirthService
        Services.MonetizationService = MonetizationService
        Services.LeaderboardService = LeaderboardService
        Services.SecurityService = SecurityService
        Services.QuestService = QuestService
        Services.AlphaService = AlphaService
        Services.BestiaryService = BestiaryService
        Services.EventService = EventService

        DataManager.Init()
        MapService.Init()
        LeaderboardService.Init(Services)
        SpeciesService.Init(Services)
        WaveService.Init(Services)
        WeaponService.Init(Services)
        CaptureService.Init(Services)
        RanchService.Init(Services)
        TrainingService.Init(Services)
        UpgradeService.Init(Services)
        RebirthService.Init(Services)
        MonetizationService.Init(Services)
        SecurityService.Init(Services)
        QuestService.Init(Services)
        AlphaService.Init(Services)
        BestiaryService.Init(Services)
        EventService.Init(Services)

        DataManager.Start()
        SpeciesService.Start()
        WaveService.Start()
        RanchService.Start()
        TrainingService.Start()
        LeaderboardService.Start()
        SecurityService.Start()
        QuestService.Start()
        EventService.Start()
end

initAll()

local function onPlayerAdded(player: Player)
        DataManager.Load(player)
        player.CharacterAdded:Connect(function(_character)
                task.delay(1.5, function()
                        UpgradeService.ApplyWalkSpeed(player)
                end)
        end)
        -- auto-reclaim: returning players get their saved ranch back (or a free one)
        task.spawn(function()
                task.wait(2)
                local profile = DataManager.GetProfile(player)
                local world = MapService.GetWorld()
                if not profile or not world then
                        return
                end
                -- offline income first: the ranch produced while they were away
                RanchService.GrantOfflineIncome(player)
                for _, ranch in ipairs(world.Ranches) do
                        if ranch.Owner == player then
                                return
                        end
                end
                local chosen: { [string]: any }? = nil
                local savedIndex = tonumber(profile.RanchIndex)
                if savedIndex then
                        for _, ranch in ipairs(world.Ranches) do
                                if ranch.Index == savedIndex and ranch.Owner == nil then
                                        chosen = ranch
                                end
                                end
                end
                if not chosen then
                        for _, ranch in ipairs(world.Ranches) do
                                if ranch.Owner == nil then
                                        chosen = ranch
                                        break
                                end
                                end
                end
                if chosen then
                                chosen.Owner = player
                                profile.RanchIndex = chosen.Index
                                chosen.ClaimPad.Color = Config.Theme.ClaimPadReady
                                chosen.ClaimLabel.Text = player.Name
                                chosen.SignLabel.Text = player.Name
                                chosen.SignLabel.TextColor3 = Config.Theme.Primary
                                RanchService.RebuildFence(player)
                                RemoteService.Notify(player, "Ranch attribue : RANCH " .. tostring(chosen.Index), "success")
                                EventHub.Fire("ranch", player, { Event = "Claimed" })
                        end
        end)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
        task.spawn(onPlayerAdded, player)
end

Players.PlayerRemoving:Connect(function(player)
        -- profile is NOT required here: DataManager's own handler may have nulled it already.
        local ranch = MapService.GetRanchFor(player)
        if ranch then
                ranch.Owner = nil
                ranch.ClaimPad.Color = Config.Theme.ClaimPad
                ranch.ClaimLabel.Text = "RANCH " .. ranch.Index
                ranch.SignLabel.Text = "LIBRE"
                ranch.SignLabel.TextColor3 = Color3.fromRGB(60, 60, 60)
                for _, child in ipairs(ranch.SlotsFolder:GetChildren()) do
                        if child.Name == "SlotPad" or child.Name == "ParkedAnimal" then
                                child:Destroy()
                        end
                end
        end
end)

print("[WaveHunt] server bootstrap complete")
