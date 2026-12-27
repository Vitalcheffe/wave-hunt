--!strict
-- WAVE HUNT — RemoteService: creates every remote, throttles fire, exposes handlers.
--
-- RemoteFunction handlers are exposed through a transparent PROXY table:
-- assigning `RemoteService.Function(name).OnServerInvoke = handler` installs a
-- handler wrapped with the security guard (SecurityService.CanCall token bucket).
-- Every other proxy read/write forwards to the real RemoteFunction, so services
-- keep their exact API (.Name, .OnServerInvoke, ...).
--
-- COMPAT / ORDERING: RemoteService.Init runs BEFORE SecurityService is wired by
-- Main, so RemoteService must NOT require SecurityService (circular dependency +
-- ordering). The guard is injected instead: SecurityService.Init calls
-- RemoteService.SetGuard(SecurityService.CanCall). No guard set (or nil) =
-- passthrough, 100% legacy behavior.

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

-- Security guard injection point (set by SecurityService.Init, see header).
-- Signature: fn(player, remoteName) -> allowed; nil = passthrough.
local guard: ((player: Player, remoteName: string) -> boolean)? = nil

function RemoteService.SetGuard(fn: ((player: Player, remoteName: string) -> boolean)?)
        guard = fn
end

-- Wraps an RF handler: rate-limited players get nil (no response, docs contract).
-- No pcall around the handler: services own their error handling, the wrapper
-- swallows nothing except the rate limit (remote name travels with the guard).
local function guardedInvoke(remoteName: string, handler: any)
        return function(player: Player, ...)
                local check = guard
                if check then
                        local allowed = check(player, remoteName)
                        if not allowed then
                                return nil
                        end
                end
                return handler(player, ...)
        end
end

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

function RemoteService.Event(remoteName: string): RemoteEvent
        local r = remotes[remoteName] :: any
        return r :: RemoteEvent
end

-- Proxy over the real RemoteFunction: keeps the exact legacy call pattern
-- `RemoteService.Function(name).OnServerInvoke = handler` while transparently
-- rate-limiting the installed handler. Other keys read/write through.
function RemoteService.Function(remoteName: string): any
        local real = remotes[remoteName] :: any
        if not real then
                return nil
        end
        if not real:IsA("RemoteFunction") then
                return real
        end
        local proxy: { [any]: any } = {}
        setmetatable(proxy, {
                __index = function(_t: any, key: any): any
                        return real[key]
                end,
                __newindex = function(_t: any, key: any, value: any)
                        if key == "OnServerInvoke" then
                                real.OnServerInvoke = guardedInvoke(remoteName, value)
                        else
                                real[key] = value
                        end
                end,
        })
        return proxy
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
