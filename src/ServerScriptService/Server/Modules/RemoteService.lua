--!strict
-- WAVE HUNT — RemoteService: creates every remote, throttles fire, exposes handlers.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local RemoteService = {}

local folder: Folder? = nil
local remotes: { [string]: RBXScriptSignal | RemoteEvent | RemoteFunction } = {}

local fireStamps: { [number]: number } = {}
local statsStamps: { [number]: number } = {}
local rebirthStamps: { [number]: number } = {}

function RemoteService.Init(parent: Instance)
        folder = parent :: Folder
        local names: { string } = {}
        for _name: string, remoteName: string in pairs(Config.Remotes) do
                table.insert(names, remoteName)
        end
        table.sort(names)
        for _, remoteName: string in ipairs(names) do
                local isFunction = string.sub(remoteName, 1, 3) == "RF_"
                local inst: Instance
                if isFunction then
                        inst = Instance.new("RemoteFunction")
                else
                        inst = Instance.new("RemoteEvent")
                end
                inst.Name = remoteName
                inst.Parent = folder
                remotes[remoteName] = inst
        end
end

function RemoteService.Get(remoteName: string): RemoteEvent | RemoteFunction
        return remotes[remoteName] :: any
end

function RemoteService.Event(remoteName: string): RBXScriptSignal
        local r = remotes[remoteName] :: any
        return r.OnServerEvent :: RBXScriptSignal
end

function RemoteService.Function(remoteName: string): any
        local r = remotes[remoteName] :: any
        return r :: any
end

-- Throttles ----------------------------------------------------------------

function RemoteService.CanFire(player: Player, cooldown: number?): boolean
        local now = os.clock()
        local window = Config.Game.FireThrottle
        if cooldown then
                window = cooldown
        end
        local last = fireStamps[player.UserId]
        if last and now - last < window then
                return false
        end
        fireStamps[player.UserId] = now
        return true
end

function RemoteService.CanPushStats(player: Player): boolean
        local now = os.clock()
        local last = statsStamps[player.UserId]
        if last and now - last < Config.Game.StatsThrottle then
                return false
        end
        statsStamps[player.UserId] = now
        return true
end

function RemoteService.CanRebirth(player: Player): boolean
        local now = os.clock()
        local last = rebirthStamps[player.UserId]
        if last and now - last < 1 then
                return false
        end
        rebirthStamps[player.UserId] = now
        return true
end

-- Server->client pushes ------------------------------------------------------

function RemoteService.PushStats(player: Player, payload: { [string]: any })
        local event = remotes[Config.Remotes.RE_StatsUpdated] :: any
        if event then
                event:FireClient(player, payload)
        end
end

function RemoteService.Broadcast(remoteName: string, payload: { [string]: any })
        local event = remotes[remoteName] :: any
        if event then
                event:FireAllClients(payload)
        end
end

function RemoteService.Notify(player: Player, text: string, kind: string)
        local event = remotes[Config.Remotes.RE_Notify] :: any
        if event then
                event:FireClient(player, { Text = text, Kind = kind })
        end
end

-- Cleanup
Players.PlayerRemoving:Connect(function(player)
        fireStamps[player.UserId] = nil
        statsStamps[player.UserId] = nil
        rebirthStamps[player.UserId] = nil
end)

return RemoteService
