--!strict
-- WAVE HUNT — SoundController: pooled rbxasset cues with pitch/volume layers.
-- Public API:
--   Play(key: string, pitch: number?, volume: number?)  -- 1-arg calls stay valid
--   SetMasterVolume(0..1)  -- scales every cue through the SoundGroup
--   SetAmbience(enabled)   -- toggles the barely-audible zone ambience bed
-- Wave layers consume RE_WaveUpdate: klaxon triplet on Warning, final 3 s
-- ticks, soft Splash pad during Sweep, clean fade back to Idle. No music.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local SoundController = {}

local Services: { [string]: any } = {}

local group: SoundGroup

--------------------------------------------------------------------
-- Pool: reusable Sound instances, 4 per key max, round-robin playback
--------------------------------------------------------------------

local POOL_SIZE = 4
local pools: { [string]: { Sound } } = {}
local poolIndex: { [string]: number } = {}
local warnedKeys: { [string]: boolean } = {}

local BASE_VOLUMES: { [string]: number } = {
        WaveHorn = 0.6,
}

--------------------------------------------------------------------
-- Wave layers (RE_WaveUpdate). The event repeats every ~1 s during
-- Warning/Sweep, so cues fire ONLY on phase transitions, plus final
-- countdown ticks inside the last 3 seconds of Warning.
--------------------------------------------------------------------

local lastPhase = "Idle"
local hornSession = 0
local countdownTick = -1

local HORN_PITCHES = { 0.9, 1.0, 1.1 }

-- Sweep pad: one looping Splash voice, pitch keyed by the wave type
local NAPPE_PITCH: { [string]: number } = {
        Prime = 0.85,
        Rapide = 1.05,
        Mega = 0.7,
}
local NAPPE_VOLUME = 0.35
local nappe: Sound? = nil
local nappeTween: Tween? = nil

--------------------------------------------------------------------
-- Zone ambience: Prairie/plaza stay silent; the rest is a whisper.
-- Every = base seconds between cues, jittered pseudo-randomly.
--------------------------------------------------------------------

type AmbienceCue = {
        Sound: string,
        Pitch: number,
        Volume: number,
        Every: number,
}

local AMBIENCE: { [number]: { AmbienceCue } } = {
        [2] = { { Sound = "Click", Pitch = 0.5, Volume = 0.03, Every = 7 } },
        [3] = { { Sound = "Splash", Pitch = 1.4, Volume = 0.02, Every = 9 } },
        [4] = { { Sound = "Click", Pitch = 0.35, Volume = 0.04, Every = 8 } },
        [5] = { { Sound = "Splash", Pitch = 0.5, Volume = 0.03, Every = 10 } },
        [6] = {
                { Sound = "Splash", Pitch = 0.8, Volume = 0.02, Every = 6 },
                { Sound = "Click", Pitch = 1.8, Volume = 0.02, Every = 9 },
        },
}

local ambienceEnabled = true
local ambienceAlive = true
local ambienceTimers: { [string]: { number } } = {}

-- master volume (0..1), applied through the SoundGroup so every cue obeys it
local masterVolume = 1

--------------------------------------------------------------------
-- Internals
--------------------------------------------------------------------

local function ensureGroup(): SoundGroup
        if not group then
                group = Util.Make("SoundGroup", { Volume = 0.8 * masterVolume, Parent = SoundService })
        end
        return group
end

local function baseVolume(key: string): number
        local v = BASE_VOLUMES[key]
        if v == nil then
                return 0.35
        end
        return v
end

-- missing sound -> warn once, then stay silent forever (no spam)
local function warnOnce(key: string)
        if warnedKeys[key] then
                return
        end
        warnedKeys[key] = true
        warn("[WaveHunt][Sound] son absent de Config.Sounds: " .. tostring(key))
end

local function makePooledSound(key: string, asset: string): Sound
        return Util.Make("Sound", {
                Name = "WaveHuntSound_" .. key,
                SoundId = asset,
                Volume = 0.35,
                SoundGroup = ensureGroup(),
                Parent = SoundService,
        })
end

-- round-robin acquire: grow the pool only when every voice is busy, cap 4
local function acquire(key: string, asset: string): Sound
        local list = pools[key]
        if not list then
                list = {}
                pools[key] = list
        end
        if #list == 0 then
                local first = makePooledSound(key, asset)
                table.insert(list, first)
                poolIndex[key] = 1
                return first
        end
        local allBusy = true
        for _, sound in ipairs(list) do
                if not sound.IsPlaying then
                        allBusy = false
                        break
                end
        end
        if allBusy and #list < POOL_SIZE then
                table.insert(list, makePooledSound(key, asset))
        end
        local idx = (poolIndex[key] or 0) % #list + 1
        poolIndex[key] = idx
        return list[idx]
end

--------------------------------------------------------------------
-- Sweep pad (nappe)
--------------------------------------------------------------------

local function killNappeTween()
        if nappeTween then
                nappeTween:Cancel()
                nappeTween = nil
        end
end

local function fadeNappe(target: number, seconds: number)
        killNappeTween()
        local sound = nappe
        if not sound then
                return
        end
        nappeTween = TweenService:Create(
                sound,
                TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                { Volume = target }
        )
        nappeTween:Play()
end

local function ensureNappe(): Sound?
        local asset = Config.Sounds.Splash
        if asset == nil then
                return nil
        end
        if not nappe then
                nappe = Util.Make("Sound", {
                        Name = "WaveHuntNappe",
                        SoundId = asset,
                        Looped = true,
                        Volume = 0,
                        PlaybackSpeed = 0.85,
                        SoundGroup = ensureGroup(),
                        Parent = SoundService,
                })
        end
        return nappe
end

local function startNappe(waveType: string)
        local sound = ensureNappe()
        if not sound then
                return
        end
        local pitch = NAPPE_PITCH[waveType]
        if pitch == nil then
                pitch = NAPPE_PITCH.Prime
        end
        killNappeTween()
        sound.PlaybackSpeed = pitch
        sound.Volume = 0
        if not sound.IsPlaying then
                sound:Play()
        end
        fadeNappe(NAPPE_VOLUME, 1.5)
end

-- end of wave: no player-data cue here, just a clean fade out
local function stopNappe()
        local sound = nappe
        if not sound then
                return
        end
        if not sound.IsPlaying then
                killNappeTween()
                return
        end
        fadeNappe(0, 1.2)
        local tween = nappeTween
        if tween then
                tween.Completed:Once(function(state: Enum.PlaybackState)
                        if state == Enum.PlaybackState.Completed and sound.Volume <= 0.01 then
                                sound:Stop()
                        end
                end)
        end
end

--------------------------------------------------------------------
-- Warning layer: klaxon triplet + final 3 s countdown ticks
--------------------------------------------------------------------

local function scheduleKlaxon(session: number)
        local spacing = Config.Wave.WarningTime / 4
        if spacing < 0.1 then
                spacing = 0.1
        end
        for i, pitch in ipairs(HORN_PITCHES) do
                local at = (i - 1) * spacing
                if at <= 0 then
                        SoundController.Play("WaveHorn", pitch)
                else
                        task.delay(at, function()
                                if session == hornSession then
                                        SoundController.Play("WaveHorn", pitch)
                                end
                        end)
                end
        end
end

local function tickCountdown(payload: any)
        if lastPhase ~= "Warning" then
                return
        end
        local remaining = payload.Countdown
        if type(remaining) ~= "number" then
                return
        end
        if remaining <= 0 or remaining > 3 then
                return
        end
        local bucket = math.floor(remaining)
        if bucket == countdownTick then
                return
        end
        countdownTick = bucket
        SoundController.Play("Click", 1.5)
end

--------------------------------------------------------------------
-- Zone ambience loop (1 s heartbeat, character Z -> biome)
--------------------------------------------------------------------

local function zoneIndexForZ(z: number): number
        if z < 0 then
                return 0 -- plaza: calm
        end
        local idx = math.floor(z / Config.Game.ZoneLength) + 1
        if idx < 1 or idx > Config.Game.ZoneCount then
                return 0
        end
        return idx
end

local function runAmbienceLoop()
        local player = Players.LocalPlayer
        while ambienceAlive do
                task.wait(1)
                if not ambienceEnabled then
                        continue
                end
                local char = player.Character
                if not char then
                        continue
                end
                local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
                if not root then
                        continue
                end
                local zone = zoneIndexForZ(root.Position.Z)
                local cues = AMBIENCE[zone]
                if not cues then
                        ambienceTimers = {}
                        continue
                end
                local now = os.clock()
                local zoneKey = tostring(zone)
                local timers = ambienceTimers[zoneKey]
                if not timers then
                        timers = {}
                        for i, cue in ipairs(cues) do
                                timers[i] = now + cue.Every * (0.5 + math.random())
                        end
                        ambienceTimers[zoneKey] = timers
                end
                for i, cue in ipairs(cues) do
                        if now >= timers[i] then
                                SoundController.Play(cue.Sound, cue.Pitch, cue.Volume)
                                timers[i] = now + cue.Every * (0.75 + math.random() * 0.5)
                        end
                end
                for existingKey in pairs(ambienceTimers) do
                        if existingKey ~= zoneKey then
                                ambienceTimers[existingKey] = nil
                        end
                end
        end
end

--------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------

-- Backward compatible: Play(key). Extended: Play(key, pitch, volume).
-- A small random pitch drift (±5%) keeps repeated cues from wearing out.
function SoundController.Play(key: string, pitch: number?, volume: number?)
        if type(key) ~= "string" then
                return
        end
        local asset = Config.Sounds[key]
        if asset == nil then
                warnOnce(key)
                return
        end
        local wantedPitch = pitch
        if wantedPitch == nil then
                wantedPitch = 1
        end
        local wantedVolume = volume
        if wantedVolume == nil then
                wantedVolume = baseVolume(key)
        end
        local speed = wantedPitch * (0.95 + math.random() * 0.1)
        local sound = acquire(key, asset)
        sound.PlaybackSpeed = speed
        sound.Volume = math.clamp(wantedVolume, 0, 1)
        sound:Play()
end

-- 0..1; scales every cue of this controller through the SoundGroup
function SoundController.SetMasterVolume(value: number)
        if type(value) ~= "number" then
                return
        end
        masterVolume = math.clamp(value, 0, 1)
        if group then
                group.Volume = 0.8 * masterVolume
        end
end

-- current master volume (0..1); consumed by the Options slider
function SoundController.GetMasterVolume(): number
        return masterVolume
end

-- toggle the zone ambience bed (on by default)
function SoundController.SetAmbience(enabled: boolean)
        if type(enabled) ~= "boolean" then
                return
        end
        ambienceEnabled = enabled
        if not enabled then
                ambienceTimers = {}
        end
end

function SoundController.Init(services: { [string]: any })
        Services = services
        ensureGroup()

        -- wave layers on RE_WaveUpdate (transition-only cues + ticks + pad)
        Services.RemoteService.Event(Config.Remotes.RE_WaveUpdate).OnClientEvent:Connect(function(payload)
                if type(payload) ~= "table" then
                        return
                end
                local phase = payload.Phase
                if phase ~= "Warning" and phase ~= "Sweep" then
                        phase = "Idle"
                end
                if phase == "Warning" then
                        if lastPhase ~= "Warning" then
                                hornSession += 1
                                scheduleKlaxon(hornSession)
                                countdownTick = -1
                                stopNappe()
                        end
                        tickCountdown(payload)
                elseif phase == "Sweep" then
                        if lastPhase ~= "Sweep" then
                                hornSession += 1
                                countdownTick = -1
                                startNappe(tostring(payload.Type))
                        end
                else
                        if lastPhase ~= "Idle" then
                                hornSession += 1
                                countdownTick = -1
                                stopNappe()
                        end
                end
                lastPhase = phase
        end)

        task.spawn(runAmbienceLoop)
end

return SoundController
