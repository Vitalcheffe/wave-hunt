--!strict
-- WAVE HUNT — SelfTest: boot-time invariant checks over Config.lua.
-- Pure data checks: no services, no remotes. Called once from Main.server.lua
-- before initAll(). A failure prints [WH-TEST] FAIL and counts; the game still
-- boots (failures are loud in Output, never fatal for players).

local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))

local SelfTest = {}

export type Check = { Name: string, Fn: () -> boolean }

local function near(a: number, b: number, tolerance: number): boolean
        return math.abs(a - b) <= tolerance
end

local function buildChecks(): { Check }
        local checks: { Check } = {}

        table.insert(checks, { Name = "24 especes, ids uniques, 4 par zone", Fn = function()
                local ids = {}
                local perZone = {}
                local count = 0
                for _, s in ipairs(Config.Species) do
                        if ids[s.Id] then
                                return false
                        end
                        ids[s.Id] = true
                        perZone[s.Zone] = (perZone[s.Zone] or 0) + 1
                        count += 1
                end
                if count ~= 24 then
                        return false
                end
                for zone = 1, Config.Game.ZoneCount do
                        if perZone[zone] ~= 4 then
                                return false
                        end
                end
                return true
        end })

        table.insert(checks, { Name = "8 armes, cooldowns positifs, des 1..4, couts croissants", Fn = function()
                local lastCost = -1
                local count = 0
                for i, w in ipairs(Config.Weapons) do
                        if w.Cooldown <= 0 or w.Dice < 1 or w.Dice > 4 or w.Cost < lastCost then
                                return false
                        end
                        if i ~= count + 1 then
                                return false
                        end
                        lastCost = w.Cost
                        count += 1
                end
                return count == 8
        end })

        table.insert(checks, { Name = "des: faces/weights alignes, somme des poids = 100", Fn = function()
                if #Config.Dice.Faces ~= #Config.Dice.Weights then
                        return false
                end
                local total = 0
                for _, w in ipairs(Config.Dice.Weights) do
                        total += w
                end
                return near(total, 100, 0.01)
        end })

        table.insert(checks, { Name = "tailles/materiaux: multiplicateurs et chances positifs", Fn = function()
                for _, s in ipairs(Config.Sizes) do
                        if s.Mult <= 0 or s.Chance <= 0 then
                                return false
                        end
                end
                for _, m in ipairs(Config.Materials) do
                        if m.Mult <= 0 or m.Chance <= 0 then
                                return false
                        end
                end
                return #Config.Sizes >= 3 and #Config.Materials >= 3
        end })

        table.insert(checks, { Name = "6 zones, RangeRequired strictement croissant", Fn = function()
                local last = -1
                local count = 0
                for i, z in ipairs(Config.Zones) do
                        if i ~= count + 1 or z.RangeRequired <= last then
                                return false
                        end
                        last = z.RangeRequired
                        count += 1
                end
                return count == Config.Game.ZoneCount
        end })

        table.insert(checks, { Name = "remotes: prefixes RE_/RF_, noms uniques", Fn = function()
                local seen = {}
                for key, name in pairs(Config.Remotes) do
                        local prefix = string.sub(name, 1, 3)
                        if prefix ~= "RE_" and prefix ~= "RF_" then
                                return false
                        end
                        if seen[name] then
                                return false
                        end
                        seen[name] = true
                        if Config.Remotes[key] ~= name then
                                return false
                        end
                end
                return true
        end })

        table.insert(checks, { Name = "sons: uniquement des rbxasset", Fn = function()
                for _key, id in pairs(Config.Sounds) do
                        if type(id) ~= "string" or string.sub(id, 1, 11) ~= "rbxasset://" then
                                return false
                        end
                end
                return true
        end })

        table.insert(checks, { Name = "tutoriel: 6 etapes avec ids/titres", Fn = function()
                if #Config.Tutorial.Steps ~= 6 then
                        return false
                end
                for _, step in ipairs(Config.Tutorial.Steps) do
                        if type(step.Id) ~= "string" or type(step.Title) ~= "string" or type(step.Desc) ~= "string" then
                                return false
                        end
                end
                return true
        end })

        table.insert(checks, { Name = "quetes: DailyCount <= pool, succes avec buts positifs", Fn = function()
                if Config.Quests.DailyCount > #Config.Quests.Pool then
                        return false
                end
                for _, q in ipairs(Config.Quests.Pool) do
                        if q.Goal <= 0 or type(q.Reward) ~= "table" then
                                return false
                        end
                end
                for _, a in ipairs(Config.Quests.Achievements) do
                        if a.Goal <= 0 or type(a.Name) ~= "string" then
                                return false
                        end
                end
                return true
        end })

        table.insert(checks, { Name = "enclos/tapis/rebirth: structures completes", Fn = function()
                if #Config.Enclosure.FenceLevels < 2 or Config.Enclosure.IncomeDivisor <= 0 then
                        return false
                end
                if #Config.Treadmill.Levels ~= 10 then
                        return false
                end
                if Config.Rebirth.BaseCost <= 0 or Config.Rebirth.CostGrowth <= 1 then
                        return false
                end
                return true
        end })

        return checks
end

function SelfTest.Run(): number
        local failures = 0
        local checks = buildChecks()
        for _, check in ipairs(checks) do
                local ok, result = pcall(check.Fn)
                if ok and result == true then
                        print("[WH-TEST] PASS  " .. check.Name)
                else
                        failures += 1
                        warn("[WH-TEST] FAIL  " .. check.Name)
                end
        end
        print("[WH-TEST] " .. tostring(#checks - failures) .. "/" .. tostring(#checks) .. " checks passed")
        return failures
end

return SelfTest
