--!strict
-- WAVE HUNT — EventService: Golden Hour server-wide surges.
-- Every 15-25 min (randomized, first one 4 min after boot) the whole server
-- enters Golden Hour for 90 s: luck rolls x2 (applied pre-cap in
-- WeaponService.ComputeLuck) and ranch income x1.5 (RanchService.ComputeIncome).
-- Banner broadcasts ride RE_EventBanner; the world warms up its ambient light
-- for the duration (server-side Lighting, replicated to everyone).
--
-- The surge is deliberately a COMMUNAL spike: it never starts during a wave
-- sweep (players are busy surviving) and re-checks every few seconds.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local EventService = {}

local Services: { [string]: any } = {}

local active = false
local endsAt = 0

-- warm golden world tint (subtle: the ambient lerps toward the accent)
local BASE_AMBIENT = Color3.fromRGB(140, 140, 140)
local GOLD_AMBIENT = Color3.fromRGB(178, 158, 118)

--------------------------------------------------------------------
-- State API (consumed by WeaponService / RanchService)
--------------------------------------------------------------------

function EventService.IsActive(): boolean
        return active
end

function EventService.LuckMult(): number
        if active then
                return Config.GoldenHour.LuckMult
        end
        return 1
end

function EventService.IncomeMult(): number
        if active then
                return Config.GoldenHour.IncomeMult
        end
        return 1
end

--------------------------------------------------------------------
-- Surge lifecycle
--------------------------------------------------------------------

local function waveBusy(): boolean
        local wave = Services.WaveService
        if wave and wave.GetState then
                local state = wave.GetState()
                local phase = state and state.Phase
                if phase == "Warning" or phase == "Sweep" then
                        return true
                end
        end
        return false
end

local function startSurge()
        active = true
        endsAt = os.clock() + Config.GoldenHour.Duration
        Lighting.Ambient = GOLD_AMBIENT
        Services.RemoteService.Broadcast(Config.Remotes.RE_EventBanner, {
                Kind = "GoldenHour",
                Phase = "Start",
                Duration = Config.GoldenHour.Duration,
                LuckMult = Config.GoldenHour.LuckMult,
                IncomeMult = Config.GoldenHour.IncomeMult,
        })
end

local function endSurge()
        active = false
        Lighting.Ambient = BASE_AMBIENT
        Services.RemoteService.Broadcast(Config.Remotes.RE_EventBanner, {
                Kind = "GoldenHour",
                Phase = "End",
        })
end

function EventService.Start()
        task.spawn(function()
                task.wait(Config.GoldenHour.FirstDelay)
                while true do
                        -- never start on top of a wave: the surge waits
                        local waited = 0
                        while waveBusy() and waited < 60 do
                                task.wait(4)
                                waited += 4
                        end
                        startSurge()
                        task.wait(Config.GoldenHour.Duration)
                        endSurge()
                        local nextIn = Config.GoldenHour.MinInterval
                                + math.random() * (Config.GoldenHour.MaxInterval - Config.GoldenHour.MinInterval)
                        task.wait(nextIn)
                end
        end)
        -- safety: if Start's task.wait chain is interrupted longer than the
        -- surge, force-end when time runs out (heartbeat watchdog)
        RunService.Heartbeat:Connect(function(_dt)
                if active and os.clock() > endsAt then
                        endSurge()
                end
        end)
end

function EventService.Init(services: { [string]: any })
        Services = services
        -- capture the real base ambient (MapService set it at boot)
        local ok, result = pcall(function()
                return Lighting.Ambient
        end)
        if ok and result then
                BASE_AMBIENT = result
        end
end

return EventService
