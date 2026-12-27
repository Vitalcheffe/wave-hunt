--!strict
-- WAVE HUNT — RebirthService: RF_Rebirth, wipes and permanent multipliers.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local RebirthService = {}

local Services: { [string]: any } = {}

local function onRebirth(player: Player): any
        if not Services.RemoteService.CanRebirth(player) then
                return { Ok = false, Err = "THROTTLE" }
        end
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return { Ok = false, Err = "NO_PROFILE" }
        end
        local cost = math.floor(Config.Rebirth.BaseCost * Config.Rebirth.CostGrowth ^ profile.Rebirths)
        if profile.Cash < cost then
                return { Ok = false, Err = "CASH", Cost = cost }
        end

        -- WIPE
        Services.DataManager.SetCash(player, 0)
        profile.Animals = {}
        profile.FenceLevel = 1
        profile.BaseLevel = 1
        -- KEEP: Weapons, Treadmill, Training
        profile.Rebirths += 1
        Services.DataManager.AddStat(player, "Rebirths", 1)

        Services.RanchService.RebuildFence(player)
        Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated):FireClient(player, { Event = "Rebirth" })
        Services.RemoteService.Notify(player, "REBIRTH " .. tostring(profile.Rebirths) .. " ! Revenus x2 permanent, portee gagnee x1.25", "success")
        return { Ok = true }
end

function RebirthService.Init(services: { [string]: any })
        Services = services
        Services.RemoteService.Function(Config.Remotes.RF_Rebirth).OnServerInvoke = onRebirth
end

return RebirthService
