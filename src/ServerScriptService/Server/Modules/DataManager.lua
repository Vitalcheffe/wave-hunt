--!strict
-- WAVE HUNT — DataManager: profiles, leaderstats, DataStore persistence.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local DataManager = {}

local store: DataStore? = nil

local profiles: { [number]: { [string]: any } } = {}

local function newProfile(): { [string]: any }
        local weaponsOwned: { [number]: boolean } = {}
        weaponsOwned[1] = true -- free Lance-Pierre Pro
        return {
                Range = Config.Range.StartRange,
                Rebirths = 0,
                FenceLevel = 1,
                BaseLevel = 1,
                TrainingLevel = 1,
                TreadmillLevel = 1,
                WeaponsOwned = weaponsOwned,
                CurrentWeapon = 1,
                Animals = {},
                RanchIndex = 0,
                CodesUsed = {},
                LuckPotionUntil = 0,
                FreeChestAt = 0,
                Cash = Config.Economy.StartingCash,
        }
end

function DataManager.Init()
        local ok, result = pcall(function()
                return DataStoreService:GetDataStore("WaveHunt_v1")
        end)
        if ok then
                store = result
        end
end

function DataManager.GetProfile(player: Player): { [string]: any }
        return profiles[player.UserId]
end

function DataManager.GetCash(player: Player): number
        local profile = profiles[player.UserId]
        if profile then
                return profile.Cash
        end
        return 0
end

function DataManager.AddCash(player: Player, amount: number)
        local profile = profiles[player.UserId]
        if profile then
                profile.Cash += amount
                local stats = player:FindFirstChild("leaderstats")
                if stats then
                        local cash = stats:FindFirstChild("Cash")
                        if cash then
                                (cash :: IntValue).Value = math.max(0, math.floor(profile.Cash))
                        end
                end
        end
end

function DataManager.SetCash(player: Player, amount: number)
        local profile = profiles[player.UserId]
        if profile then
                profile.Cash = amount
                local stats = player:FindFirstChild("leaderstats")
                if stats then
                        local cash = stats:FindFirstChild("Cash")
                        if cash then
                                (cash :: IntValue).Value = math.max(0, math.floor(amount))
                        end
                end
        end
end

local function serialize(profile: { [string]: any }): { [string]: any }
        local animals = {}
        for i, a in ipairs(profile.Animals) do
                animals[i] = { a.SpeciesId, a.SizeIdx, a.MaterialIdx, a.Value }
        end
        local weapons = {}
        for id: number, owned: boolean in pairs(profile.WeaponsOwned) do
                if owned then
                        table.insert(weapons, id)
                end
        end
        local codesUsed = {}
        for code, _used in pairs(profile.CodesUsed) do
                if _used then
                        table.insert(codesUsed, code)
                end
        end
        return {
                Range = profile.Range,
                Rebirths = profile.Rebirths,
                FenceLevel = profile.FenceLevel,
                BaseLevel = profile.BaseLevel,
                TrainingLevel = profile.TrainingLevel,
                TreadmillLevel = profile.TreadmillLevel,
                Weapons = weapons,
                CurrentWeapon = profile.CurrentWeapon,
                Animals = animals,
                RanchIndex = profile.RanchIndex,
                CodesUsed = codesUsed,
                LuckPotionUntil = profile.LuckPotionUntil,
                FreeChestAt = profile.FreeChestAt,
                Cash = profile.Cash,
        }
end

local function deserialize(data: { [string]: any }?): { [string]: any }
        local profile = newProfile()
        if not data then
                return profile
        end
        if type(data.Range) == "number" then
                profile.Range = data.Range
        end
        if type(data.Rebirths) == "number" then
                profile.Rebirths = data.Rebirths
        end
        if type(data.FenceLevel) == "number" then
                profile.FenceLevel = Util.Clamp(data.FenceLevel, 1, #Config.Enclosure.FenceLevels)
        end
        if type(data.BaseLevel) == "number" then
                profile.BaseLevel = Util.Clamp(data.BaseLevel, 1, #Config.BaseLevels.Levels)
        end
        if type(data.TrainingLevel) == "number" then
                profile.TrainingLevel = Util.Clamp(data.TrainingLevel, 1, #Config.Training)
        end
        if type(data.TreadmillLevel) == "number" then
                profile.TreadmillLevel = Util.Clamp(data.TreadmillLevel, 1, #Config.Treadmill.Levels)
        end
        if type(data.Weapons) == "table" then
                for _, id: number in ipairs(data.Weapons) do
                        if Config.Weapons[id] then
                                profile.WeaponsOwned[id] = true
                        end
                end
        end
        if type(data.CurrentWeapon) == "number" and profile.WeaponsOwned[data.CurrentWeapon] then
                profile.CurrentWeapon = data.CurrentWeapon
        end
        if type(data.Animals) == "table" then
                for _, a: any in ipairs(data.Animals) do
                        if type(a) == "table" then
                                local speciesId = a[1]
                                local species = nil
                                for _, s in ipairs(Config.Species) do
                                        if s.Id == speciesId then
                                                species = s
                                                break
                                        end
                                end
                                if species then
                                        local sizeIdx = Util.Clamp(tonumber(a[2]) or 1, 1, #Config.Sizes)
                                        local materialIdx = Util.Clamp(tonumber(a[3]) or 1, 1, #Config.Materials)
                                        local value = tonumber(a[4]) or species.Value
                                        table.insert(profile.Animals, {
                                                SpeciesId = speciesId,
                                                SizeIdx = sizeIdx,
                                                MaterialIdx = materialIdx,
                                                Value = value,
                                        })
                                end
                        end
                end
        end
        if type(data.RanchIndex) == "number" then
                profile.RanchIndex = Util.Clamp(math.floor(data.RanchIndex), 0, Config.Game.RanchCount)
        end
        if type(data.CodesUsed) == "table" then
                for _, code in ipairs(data.CodesUsed) do
                        if type(code) == "string" and Config.Codes[code] then
                                profile.CodesUsed[code] = true
                        end
                end
        end
        if type(data.LuckPotionUntil) == "number" then
                profile.LuckPotionUntil = 0 -- potions never persist
        end
        if type(data.FreeChestAt) == "number" then
                profile.FreeChestAt = 0
        end
        if type(data.Cash) == "number" then
                profile.Cash = math.max(0, data.Cash)
        end
        return profile
end

function DataManager.Save(player: Player): boolean
        local profile = profiles[player.UserId]
        if not profile or not store then
                return false
        end
        local key = "Player_" .. player.UserId
        local data = serialize(profile)
        for attempt = 1, Config.Game.SaveRetries do
                local ok, err = pcall(function()
                        store:SetAsync(key, data)
                end)
                if ok then
                        return true
                else
                        task.wait(2)
                end
        end
        return false
end

function DataManager.Load(player: Player)
        -- leaderstats first (visible even if load fails)
        local stats = Instance.new("Folder")
        stats.Name = "leaderstats"
        local cash = Instance.new("IntValue")
        cash.Name = "Cash"
        cash.Value = Config.Economy.StartingCash
        cash.Parent = stats
        local range = Instance.new("IntValue")
        range.Name = "Range"
        range.Value = Config.Range.StartRange
        range.Parent = stats
        stats.Parent = player

        local profile = nil
        if store then
                local key = "Player_" .. player.UserId
                local ok, data = pcall(function()
                        return store:GetAsync(key)
                end)
                if ok then
                        profile = deserialize(data)
                else
                        profile = newProfile()
                end
        else
                profile = newProfile()
        end

        profiles[player.UserId] = profile
        cash.Value = math.floor(profile.Cash)
        range.Value = math.floor(profile.Range)
end

function DataManager.Start()
        task.spawn(function()
                while true do
                        task.wait(Config.Game.AutosaveInterval)
                        for _, player in ipairs(Players:GetPlayers()) do
                                DataManager.Save(player)
                        end
                end
        end)

        Players.PlayerRemoving:Connect(function(player)
                DataManager.Save(player)
                profiles[player.UserId] = nil
        end)

        game:BindToClose(function()
                for _, player in ipairs(Players:GetPlayers()) do
                        DataManager.Save(player)
                end
        end)
end

return DataManager
