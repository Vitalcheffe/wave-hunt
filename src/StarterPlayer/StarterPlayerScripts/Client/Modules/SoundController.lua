--!strict
-- WAVE HUNT — SoundController: rbxasset cues for fire, hit, dice, cash, wave,
-- capture, rebirth. Volume is modest; the klaxon sells the wave.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local SoundController = {}

local Services: { [string]: any } = {}

local group: SoundGroup

local sounds: { [string]: Sound } = {}

-- Previous wave phase seen on RE_WaveUpdate. That event repeats every 0.5-1 s
-- during Warning/Sweep, so the cues below fire ONLY on phase transitions
-- (klaxon machine-gun fix): WaveHorn on Idle->Warning, Alarm on Warning->Sweep.
local lastPhase = "Idle"

local function ensureSound(key: string, asset: string, volume: number, playbackSpeed: number?): Sound
	local existing = sounds[key]
	if existing then
		return existing
	end
	local sound = Util.Make("Sound", {
		Name = key,
		SoundId = asset,
		Volume = volume,
		PlaybackSpeed = playbackSpeed or 1,
		SoundGroup = group,
		Parent = SoundService,
	})
	sounds[key] = sound
	return sound
end

function SoundController.Play(key: string)
	local asset = Config.Sounds[key]
	if not asset then
		return
	end
	local volume = 0.35
	if key == "WaveHorn" then
		volume = 0.6
	end
	local sound = ensureSound(key, asset, volume)
	sound:Play()
end

function SoundController.Init(services: { [string]: any })
	Services = services
	group = Util.Make("SoundGroup", { Volume = 0.8, Parent = SoundService })

	-- wave klaxon on warning phase (transition only)
	Services.RemoteService.Event(Config.Remotes.RE_WaveUpdate).OnClientEvent:Connect(function(payload)
		if type(payload) ~= "table" then
			return
		end
		local phase = payload.Phase
		if phase ~= "Warning" and phase ~= "Sweep" then
			phase = "Idle"
		end
		if phase == "Warning" and lastPhase == "Idle" then
			SoundController.Play("WaveHorn")
		elseif phase == "Sweep" and lastPhase == "Warning" then
			SoundController.Play("Alarm")
		end
		lastPhase = phase
	end)
end

return SoundController
