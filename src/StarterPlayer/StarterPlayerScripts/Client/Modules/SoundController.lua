--!strict
-- WAVE HUNT — SoundController: rbxasset cues for fire, dice, cash, wave,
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
	local sound = ensureSound(key, asset, key == "WaveHorn" and 0.6 or 0.35)
	sound:Play()
end

function SoundController.Init(services: { [string]: any })
	Services = services
	group = Util.Make("SoundGroup", { Volume = 0.8, Parent = SoundService })

	-- wave klaxon on warning phase
	Services.RemoteService.Event(Config.Remotes.RE_WaveUpdate).OnClientEvent:Connect(function(payload)
		if type(payload) ~= "table" then
			return
		end
		if payload.Phase == "Warning" then
			SoundController.Play("WaveHorn")
		elseif payload.Phase == "Sweep" then
			SoundController.Play("Alarm")
		end
	end)
end

return SoundController
