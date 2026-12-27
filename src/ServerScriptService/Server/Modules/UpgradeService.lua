--!strict
-- WAVE HUNT — UpgradeService: RF_BuyUpgrade for Weapon / Fence / Base /
-- Training / Treadmill, tributes (cash + living animals), walkspeed.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local UpgradeService = {}

local Services: { [string]: any } = {}

--------------------------------------------------------------------
-- Tribute consumption (lowest-value first, rarity >= required)
--------------------------------------------------------------------

local function consumeTribute(profile: { [string]: any }, tribute: { [string]: any }): boolean
        local requiredIdx = Util.RarityIndex(tribute.Rarity)
        local needed = tribute.Count
        -- collect candidates
        local candidates: { { { [string]: any } } } = {}
        for i, animal in ipairs(profile.Animals) do
                local species = nil
                for _, s in ipairs(Config.Species) do
                        if s.Id == animal.SpeciesId then
                                species = s
                                break
                        end
                end
                if species then
                        local rIdx = Util.RarityIndex(species.Rarity)
                        if rIdx >= requiredIdx then
                                table.insert(candidates, { i, animal, species })
                        end
                end
        end
        if #candidates < needed then
                return false
        end
        table.sort(candidates, function(a, b)
                return a[2].Value < b[2].Value
        end)
        local toRemove = {}
        for k = 1, needed do
                table.insert(toRemove, candidates[k][1])
        end
        table.sort(toRemove, function(a, b)
                return a > b
        end)
        for _, i in ipairs(toRemove) do
                table.remove(profile.Animals, i)
        end
        return true
end

--------------------------------------------------------------------
-- Walkspeed (treadmill + carry + speed pass)
--------------------------------------------------------------------

function UpgradeService.GetWalkSpeed(player: Player): number
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return 16
        end
        local speed = 16 + (profile.TreadmillLevel - 1) * Config.Treadmill.SpeedPerLevel
        local passes = Services.MonetizationService.GetPasses(player)
        if passes.SpeedBoost then
                speed *= 1 + Config.GamepassEffects.SpeedBoost
        end
        return speed
end

function UpgradeService.ApplyWalkSpeed(player: Player)
        local character = player.Character
        if not character then
                return
        end
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if not humanoid then
                return
        end
        Services.CaptureService.ApplyCarrySpeed(player)
end

--------------------------------------------------------------------
-- Buy handler
--------------------------------------------------------------------

-- level-based kinds: the client may send the target level id; it must be
-- exactly current+1 (no skips). nil id => current+1 (backward compat).
local function nextLevelFor(id: any, currentLevel: number): (boolean, number)
        local requested = tonumber(id)
        if requested == nil then
                return true, currentLevel + 1
        end
        requested = math.floor(requested)
        if requested ~= currentLevel + 1 then
                return false, 0
        end
        return true, requested
end

local function buyUpgrade(player: Player, kind: any, id: any): any
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return { Ok = false, Err = "NO_PROFILE" }
        end
        local k = tostring(kind)

        if k == "Weapon" then
                local weaponId = math.floor(tonumber(id) or 0)
                local weapon = Config.Weapons[weaponId]
                if not weapon then
                        return { Ok = false, Err = "INVALID" }
                end
                if profile.WeaponsOwned[weaponId] then
                        return { Ok = false, Err = "OWNED" }
                end
                -- sequential weapon buying
                local prev = Config.Weapons[weaponId - 1]
                if prev and not profile.WeaponsOwned[weaponId - 1] then
                        return { Ok = false, Err = "BUY_PREVIOUS" }
                end
                if profile.Cash < weapon.Cost then
                        return { Ok = false, Err = "CASH" }
                end
                Services.DataManager.AddCash(player, -weapon.Cost)
                profile.WeaponsOwned[weaponId] = true
                profile.CurrentWeapon = weaponId
                Services.RemoteService.Notify(player, weapon.Name .. " achete ! " .. tostring(weapon.Dice) .. " des", "success")
                Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated):FireClient(player, { Event = "Purchased" })
                return { Ok = true }

        elseif k == "Fence" then
                local stepOk, nextLevel = nextLevelFor(id, profile.FenceLevel)
                if not stepOk then
                        return { Ok = false, Err = "SKIP" }
                end
                local fence = Config.Enclosure.FenceLevels[nextLevel]
                if not fence then
                        return { Ok = false, Err = "MAX" }
                end
                if profile.Cash < fence.Cost then
                        return { Ok = false, Err = "CASH" }
                end
                if fence.Tribute then
                        local ok = consumeTribute(profile, fence.Tribute)
                        if not ok then
                                return { Ok = false, Err = "TRIBUTE", Need = fence.Tribute }
                        end
                end
                Services.DataManager.AddCash(player, -fence.Cost)
                profile.FenceLevel = nextLevel
                Services.RanchService.RebuildFence(player)
                Services.RemoteService.Notify(player, fence.Name .. " : " .. tostring(fence.Slots) .. " emplacements", "success")
                Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated):FireClient(player, { Event = "Purchased" })
                return { Ok = true }

        elseif k == "Base" then
                local stepOk, nextLevel = nextLevelFor(id, profile.BaseLevel)
                if not stepOk then
                        return { Ok = false, Err = "SKIP" }
                end
                local base = Config.BaseLevels.Levels[nextLevel]
                if not base then
                        return { Ok = false, Err = "MAX" }
                end
                if profile.Cash < base.Cost then
                        return { Ok = false, Err = "CASH" }
                end
                if base.Tribute then
                        local ok = consumeTribute(profile, base.Tribute)
                        if not ok then
                                return { Ok = false, Err = "TRIBUTE", Need = base.Tribute }
                        end
                end
                Services.DataManager.AddCash(player, -base.Cost)
                profile.BaseLevel = nextLevel
                Services.RemoteService.Notify(player, "Ranch niveau " .. tostring(nextLevel) .. " ! Revenus +6%", "success")
                Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated):FireClient(player, { Event = "Purchased" })
                return { Ok = true }

        elseif k == "Training" then
                local stepOk, nextLevel = nextLevelFor(id, profile.TrainingLevel)
                if not stepOk then
                        return { Ok = false, Err = "SKIP" }
                end
                local tier = Config.Training[nextLevel]
                if not tier then
                        return { Ok = false, Err = "MAX" }
                end
                if profile.Cash < tier.Cost then
                        return { Ok = false, Err = "CASH" }
                end
                Services.DataManager.AddCash(player, -tier.Cost)
                profile.TrainingLevel = nextLevel
                Services.TrainingService.SetTier(player)
                Services.RemoteService.Notify(player, tier.Name .. " : +" .. tostring(tier.Gain) .. " portee par tir", "success")
                Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated):FireClient(player, { Event = "Purchased" })
                return { Ok = true }

        elseif k == "Pass" then
                Services.MonetizationService.PromptPass(player, tostring(id))
                return { Ok = true }

        elseif k == "Treadmill" then
                local stepOk, nextLevel = nextLevelFor(id, profile.TreadmillLevel)
                if not stepOk then
                        return { Ok = false, Err = "SKIP" }
                end
                local level = Config.Treadmill.Levels[nextLevel]
                if not level then
                        return { Ok = false, Err = "MAX" }
                end
                if profile.Cash < level.Cost then
                        return { Ok = false, Err = "CASH" }
                end
                if level.Tribute then
                        local ok = consumeTribute(profile, level.Tribute)
                        if not ok then
                                return { Ok = false, Err = "TRIBUTE", Need = level.Tribute }
                        end
                end
                Services.DataManager.AddCash(player, -level.Cost)
                profile.TreadmillLevel = nextLevel
                UpgradeService.ApplyWalkSpeed(player)
                Services.RemoteService.Notify(player, "Tapis niveau " .. tostring(nextLevel) .. " ! Vitesse +1.5", "success")
                Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated):FireClient(player, { Event = "Purchased" })
                return { Ok = true }
        end

        return { Ok = false, Err = "UNKNOWN_KIND" }
end

--------------------------------------------------------------------
-- Init
--------------------------------------------------------------------

function UpgradeService.Init(services: { [string]: any })
        Services = services
        Services.RemoteService.Function(Config.Remotes.RF_BuyUpgrade).OnServerInvoke = buyUpgrade
        Players.PlayerAdded:Connect(function(player)
                player.CharacterAdded:Connect(function(_character)
                        task.wait(1)
                        UpgradeService.ApplyWalkSpeed(player)
                end)
        end)
end

return UpgradeService
