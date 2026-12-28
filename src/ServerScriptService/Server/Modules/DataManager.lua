--!strict
-- WAVE HUNT — DataManager: profiles, leaderstats, DataStore persistence.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))
local EventHub = require(script.Parent:WaitForChild("EventHub"))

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
                Stats = {
                        Shots = 0,
                        Kills = 0,
                        Grabs = 0,
                        Steals = 0,
                        Delivers = 0,
                        DummyHits = 0,
                        WaveSurvived = 0,
                        BestLuck = 0,
                        SpeciesSeen = 0,
                        RangeReached = 0,
                        Rebirths = 0,
                        AlphaKills = 0,
                        VariantsSeen = 0,
                },
                SpeciesSeenMap = {},
                Bestiary = {},
                BestiaryMilestones = {},
                LastSeenAt = 0,
                Quests = { Date = "", Entries = {} },
                Achievements = {},
                Streak = { LastDay = 0, Count = 0, ClaimedToday = false },
                Tutorial = { Step = 0, Done = false },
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

-- MAX-type stat keys: the profile value is max(current, incoming absolute value)
local MAX_STATS: { [string]: boolean } = { BestLuck = true, RangeReached = true, SpeciesSeen = true, VariantsSeen = true }

-- Central stat mutation. Fires EventHub "stat" so quests / achievements /
-- tutorial react without any of the producer modules knowing about them.
function DataManager.AddStat(player: Player, key: string, delta: number)
        local profile = profiles[player.UserId]
        if not profile or type(key) ~= "string" then
                return
        end
        local stats = profile.Stats
        if MAX_STATS[key] then
                local incoming = math.floor(delta)
                -- max-type keys added after a profile was created (RangeReached
                -- joined the stat set later) must not compare against nil
                local current = stats[key] or 0
                if incoming > current then
                        stats[key] = incoming
                        EventHub.Fire("stat", player, { Key = key, Value = incoming, Delta = incoming })
                end
                return
        end
        if stats[key] == nil then
                stats[key] = 0
        end
        stats[key] += delta
        EventHub.Fire("stat", player, { Key = key, Value = stats[key], Delta = delta })
end

-- Marks a species as delivered-seen; returns true the first time only.
function DataManager.MarkSpeciesSeen(player: Player, speciesId: number): boolean
        local profile = profiles[player.UserId]
        if not profile then
                return false
        end
        if profile.SpeciesSeenMap[speciesId] then
                return false
        end
        profile.SpeciesSeenMap[speciesId] = true
        DataManager.AddStat(player, "SpeciesSeen", #profile.SpeciesSeenMap)
        return true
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
        local speciesSeen = {}
        for speciesId, _seen in pairs(profile.SpeciesSeenMap) do
                table.insert(speciesSeen, speciesId)
        end
        -- codex: compact arrays { speciesId, {sizeIdxs}, {materialIdxs}, count }
        local bestiary = {}
        for speciesId, entry in pairs(profile.Bestiary) do
                local sizes = {}
                for idx in pairs(entry.Sizes) do
                        table.insert(sizes, idx)
                end
                local materials = {}
                for idx in pairs(entry.Materials) do
                        table.insert(materials, idx)
                end
                table.insert(bestiary, { speciesId, sizes, materials, entry.Count })
        end
        local bestiaryMilestones = {}
        for key, granted in pairs(profile.BestiaryMilestones) do
                if granted then
                        table.insert(bestiaryMilestones, key)
                end
        end
        local questEntries = {}
        for _, entry in ipairs(profile.Quests.Entries) do
                table.insert(questEntries, { entry.Id, entry.Progress, entry.Claimed })
        end
        local achievements = {}
        for achId, ach in pairs(profile.Achievements) do
                if ach.Claimed then
                        table.insert(achievements, achId)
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
                Stats = profile.Stats,
                SpeciesSeen = speciesSeen,
                Bestiary = bestiary,
                BestiaryMilestones = bestiaryMilestones,
                LastSeenAt = os.time(),
                Quests = { Date = profile.Quests.Date, Entries = questEntries },
                Achievements = achievements,
                Streak = { LastDay = profile.Streak.LastDay, Count = profile.Streak.Count, ClaimedToday = profile.Streak.ClaimedToday },
                Tutorial = { Step = profile.Tutorial.Step, Done = profile.Tutorial.Done },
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
        if type(data.Stats) == "table" then
                for key, value in pairs(data.Stats) do
                        if type(value) == "number" and profile.Stats[key] ~= nil then
                                profile.Stats[key] = math.max(0, math.floor(value))
                        end
                end
        end
        if type(data.SpeciesSeen) == "table" then
                for _, speciesId in ipairs(data.SpeciesSeen) do
                        if type(speciesId) == "number" then
                                profile.SpeciesSeenMap[speciesId] = true
                        end
                end
        end
        if type(data.Bestiary) == "table" then
                for _, entry in ipairs(data.Bestiary) do
                        if type(entry) == "table" and type(entry[1]) == "number" then
                                local sizes = {}
                                if type(entry[2]) == "table" then
                                        for _, idx in ipairs(entry[2]) do
                                                if type(idx) == "number" then
                                                        sizes[Util.Clamp(idx, 1, #Config.Sizes)] = true
                                                end
                                        end
                                end
                                local materials = {}
                                if type(entry[3]) == "table" then
                                        for _, idx in ipairs(entry[3]) do
                                                if type(idx) == "number" then
                                                        materials[Util.Clamp(idx, 1, #Config.Materials)] = true
                                                end
                                        end
                                end
                                local count = tonumber(entry[4]) or 0
                                profile.Bestiary[entry[1]] = {
                                        Sizes = sizes,
                                        Materials = materials,
                                        Count = math.max(0, math.floor(count)),
                                }
                        end
                end
        end
        if type(data.BestiaryMilestones) == "table" then
                for _, key in ipairs(data.BestiaryMilestones) do
                        if type(key) == "string" then
                                profile.BestiaryMilestones[key] = true
                        end
                end
        end
        if type(data.LastSeenAt) == "number" and data.LastSeenAt > 0 then
                profile.LastSeenAt = math.floor(data.LastSeenAt)
        end
        if type(data.Quests) == "table" and type(data.Quests.Date) == "string" and type(data.Quests.Entries) == "table" then
                profile.Quests.Date = data.Quests.Date
                for _, entry in ipairs(data.Quests.Entries) do
                        if type(entry) == "table" and type(entry[1]) == "string" then
                                table.insert(profile.Quests.Entries, {
                                        Id = entry[1],
                                        Progress = tonumber(entry[2]) or 0,
                                        Claimed = entry[3] == true,
                                })
                        end
                end
        end
        if type(data.Achievements) == "table" then
                for _, achId in ipairs(data.Achievements) do
                        if type(achId) == "string" then
                                profile.Achievements[achId] = { Claimed = true }
                        end
                end
        end
        if type(data.Streak) == "table" then
                if type(data.Streak.LastDay) == "number" then
                        profile.Streak.LastDay = data.Streak.LastDay
                end
                if type(data.Streak.Count) == "number" then
                        profile.Streak.Count = math.max(0, math.floor(data.Streak.Count))
                end
                profile.Streak.ClaimedToday = data.Streak.ClaimedToday == true
        end
        if type(data.Tutorial) == "table" then
                if type(data.Tutorial.Step) == "number" then
                        profile.Tutorial.Step = math.max(0, math.floor(data.Tutorial.Step))
                end
                profile.Tutorial.Done = data.Tutorial.Done == true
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
