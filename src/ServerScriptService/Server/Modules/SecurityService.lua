--!strict
--[[
        WAVE HUNT — SecurityService
        Server-authoritative hardening (docs/INTERFACES.md, section "SecurityService").

        1. Remote rate limiting: token bucket per (player, remote name), consumed by
           every RemoteFunction handler through RemoteService.SetGuard. Rate =
           Config.Security.RemoteRates[name] or Config.Security.MaxRemoteRate.
           Exceeding = silent drop (RF gets no response, no warn spam).
        2. Walkspeed sanity: if humanoid.WalkSpeed exceeds the expected profile speed
           (UpgradeService.GetWalkSpeed, carry-adjusted) by more than SpeedTolerance
           for more than SpeedGraceSeconds continuously, it is reset to expected
           (correction, no kick).
        3. Teleport sanity: horizontal HumanoidRootPart movement above
           TeleportStudsPerStep inside a single Heartbeat (same character instance)
           is rolled back to the previous position. Wave knockback (~40 studs/s) and
           respawns stay far below the threshold / on a new character instance.

        Debug: player attribute "WH_SecurityFlags" = number of interventions.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local SecurityService = {}

local Services: { [string]: any } = {}

type Bucket = { Tokens: number, Last: number }
type TeleportState = { Character: Instance?, Position: Vector3? }

-- token buckets: [userId][remoteName] -> bucket
local buckets: { [number]: { [string]: Bucket } } = {}
-- debug interventions: [userId] -> count (mirrored on the player attribute)
local flags: { [number]: number } = {}
-- walkspeed: [userId] -> seconds of continuous overshoot
local speedViolations: { [number]: number } = {}
-- teleport: [userId] -> tracked character instance + last root position
local teleportStates: { [number]: TeleportState } = {}
-- players already wired for tracking (join + already-present players)
local tracked: { [number]: boolean } = {}

local FLAGS_ATTRIBUTE = "WH_SecurityFlags"

--------------------------------------------------------------------
-- Debug flags
--------------------------------------------------------------------

-- increments the intervention counter + mirrors it as a player attribute
local function bumpFlags(player: Player): number
        local count = (flags[player.UserId] or 0) + 1
        flags[player.UserId] = count
        pcall(function()
                player:SetAttribute(FLAGS_ATTRIBUTE, count)
        end)
        return count
end

-- visible intervention (rare: walkspeed correction, teleport rollback)
local function flag(player: Player, reason: string)
        local count = bumpFlags(player)
        warn("[SecurityService] intervention '" .. reason .. "' sur " .. player.Name .. " (total: " .. tostring(count) .. ")")
end

--------------------------------------------------------------------
-- Token-bucket rate limiter (consumed through RemoteService.SetGuard)
--------------------------------------------------------------------

local function rateFor(remoteName: string): number
        local rate = Config.Security.RemoteRates[remoteName]
        if not rate then
                return Config.Security.MaxRemoteRate
        end
        return rate
end

-- Consumes one token; true if the call is allowed.
-- Capacity = max(rate, 1) so sub-1/s remotes (RF_Rebirth = 0.5) still accept
-- their first call, then refill smoothly at their configured rate.
function SecurityService.CanCall(player: Player, remoteName: string): boolean
        local rate = rateFor(remoteName)
        local capacity = math.max(rate, 1)
        local now = os.clock()
        local perPlayer = buckets[player.UserId]
        if not perPlayer then
                perPlayer = {}
                buckets[player.UserId] = perPlayer
        end
        local bucket = perPlayer[remoteName]
        if not bucket then
                bucket = { Tokens = capacity, Last = now }
                perPlayer[remoteName] = bucket
        end
        local elapsed = now - bucket.Last
        bucket.Last = now
        local tokens = bucket.Tokens + elapsed * rate
        if tokens > capacity then
                tokens = capacity
        end
        if tokens >= 1 then
                bucket.Tokens = tokens - 1
                return true
        end
        bucket.Tokens = tokens
        -- silent drop (docs contract): counter only, no console spam
        bumpFlags(player)
        return false
end

--------------------------------------------------------------------
-- Walkspeed sanity (correction, no kick)
--------------------------------------------------------------------

local function fetchHumanoid(character: Instance): Humanoid?
        local ok, found = pcall(function()
                return character:FindFirstChildOfClass("Humanoid")
        end)
        if not ok then
                return nil
        end
        return found :: Humanoid?
end

local function stepWalkSpeed(player: Player, dt: number)
        local character = player.Character
        if not character then
                speedViolations[player.UserId] = nil
                return
        end
        local expected = Services.UpgradeService.GetWalkSpeed(player)
        if Services.CaptureService.IsCarrying(player) then
                expected *= Config.Game.CarryWalkMult
        end
        local humanoid = fetchHumanoid(character)
        if not humanoid then
                return
        end
        local hum: Humanoid = humanoid :: Humanoid
        local ok, current = pcall(function()
                return hum.WalkSpeed
        end)
        if not ok then
                return
        end
        local tolerance = expected * Config.Security.SpeedTolerance + 0.5
        if current > tolerance then
                local acc = (speedViolations[player.UserId] or 0) + dt
                speedViolations[player.UserId] = acc
                if acc > Config.Security.SpeedGraceSeconds then
                        local target = expected
                        pcall(function()
                                hum.WalkSpeed = target
                        end)
                        speedViolations[player.UserId] = 0
                        flag(player, "walkspeed")
                end
        else
                -- conforming again: reset the accumulation
                speedViolations[player.UserId] = nil
        end
end

--------------------------------------------------------------------
-- Teleport sanity (rollback, same character instance only)
--------------------------------------------------------------------

local function stepTeleport(player: Player)
        local character = player.Character
        if not character then
                return
        end
        local state = teleportStates[player.UserId]
        if not state then
                state = { Character = character, Position = nil }
                teleportStates[player.UserId] = state
        end
        if state.Character ~= character then
                -- safety net (normally handled by CharacterAdded in trackPlayer):
                -- new character instance = respawn, never a false positive
                state.Character = character
                state.Position = nil
        end
        local okRoot, rootObj = pcall(function()
                return character:FindFirstChild("HumanoidRootPart")
        end)
        if not okRoot or not rootObj then
                return
        end
        local root = rootObj :: BasePart
        local ok, pos = pcall(function()
                return root.Position
        end)
        if not ok then
                return
        end
        local previous = state.Position
        if not previous then
                -- guard: no last position yet -> record and skip this tick
                state.Position = pos
                return
        end
        local dx = pos.X - previous.X
        local dz = pos.Z - previous.Z
        local horizontal = math.sqrt(dx * dx + dz * dz)
        if horizontal > Config.Security.TeleportStudsPerStep then
                local rollback = previous :: Vector3
                pcall(function()
                        root.CFrame = CFrame.new(rollback)
                end)
                state.Position = previous
                flag(player, "teleport")
                return
        end
        state.Position = pos
end

--------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------

function SecurityService.Init(services: { [string]: any })
        Services = services
        -- Guard injection: RemoteService must NOT require SecurityService directly
        -- (circular dependency + ordering: RemoteService.Init runs first in Main).
        -- From here on, every RF handler installed via RemoteService.Function(name)
        -- is filtered through SecurityService.CanCall(player, name).
        Services.RemoteService.SetGuard(SecurityService.CanCall)
        -- purge channels: leaving players free their buckets/counters
        Players.PlayerRemoving:Connect(function(player)
                buckets[player.UserId] = nil
                flags[player.UserId] = nil
                speedViolations[player.UserId] = nil
                teleportStates[player.UserId] = nil
                tracked[player.UserId] = nil
        end)
end

local function trackPlayer(player: Player)
        if tracked[player.UserId] then
                return
        end
        tracked[player.UserId] = true
        teleportStates[player.UserId] = { Character = player.Character, Position = nil }
        pcall(function()
                player:SetAttribute(FLAGS_ATTRIBUTE, flags[player.UserId] or 0)
        end)
        player.CharacterAdded:Connect(function(character: Model)
                -- teleport tracking resets per character (respawn = new instance)
                local state = teleportStates[player.UserId]
                if state then
                        state.Character = character
                        state.Position = nil
                end
        end)
end

function SecurityService.Start()
        for _, player in ipairs(Players:GetPlayers()) do
                trackPlayer(player)
        end
        Players.PlayerAdded:Connect(trackPlayer)
        RunService.Heartbeat:Connect(function(dt: number)
                for _, player in ipairs(Players:GetPlayers()) do
                        stepWalkSpeed(player, dt)
                        stepTeleport(player)
                end
        end)
end

return SecurityService
