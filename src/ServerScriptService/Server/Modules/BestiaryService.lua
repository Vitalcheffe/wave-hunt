--!strict
-- WAVE HUNT — BestiaryService: the collection codex.
-- Tracks, per player, which (species x size x material) combinations were
-- EVER caught — every kill marks the roll it produced (normal, mystery and
-- alpha alike). Milestones (species discovered / variants logged) auto-grant
-- their reward the moment they are crossed.
--
-- Remotes: RF_GetBestiary (full snapshot on demand) and RE_BestiaryUpdated
-- (pushed when a session adds new discoveries, throttled per player).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local BestiaryService = {}

local Services: { [string]: any } = {}

local LAST_PUSH_INTERVAL = 1.5 -- seconds between RE_BestiaryUpdated pushes
local lastPush: { [number]: number } = {}

--------------------------------------------------------------------
-- Profile accessors
--------------------------------------------------------------------

local function bestiaryOf(profile: { [string]: any }): { [string]: any }
        local b = profile.Bestiary
        if type(b) ~= "table" then
                b = {}
                profile.Bestiary = b
        end
        return b
end

local function entryFor(profile: { [string]: any }, speciesId: number): { [string]: any }
        local b = bestiaryOf(profile)
        local entry = b[speciesId]
        if type(entry) ~= "table" then
                entry = { Sizes = {}, Materials = {}, Count = 0 }
                b[speciesId] = entry
        end
        if type(entry.Sizes) ~= "table" then
                entry.Sizes = {}
        end
        if type(entry.Materials) ~= "table" then
                entry.Materials = {}
        end
        return entry
end

--------------------------------------------------------------------
-- Counts (milestone math)
--------------------------------------------------------------------

local function speciesCount(profile: { [string]: any }): number
        local b = profile.Bestiary
        if type(b) ~= "table" then
                return 0
        end
        local count = 0
        for _speciesId, entry in pairs(b) do
                if type(entry) == "table" and type(entry.Sizes) == "table" and type(entry.Materials) == "table" then
                        local hasAny = next(entry.Sizes) ~= nil or next(entry.Materials) ~= nil
                        if hasAny then
                                count += 1
                        end
                end
        end
        return count
end

-- A "variant" is any mark beyond the first size / first material of a
-- species: the base silhouette everyone gets, the extras are the collection.
local function variantCount(profile: { [string]: any }): number
        local b = profile.Bestiary
        if type(b) ~= "table" then
                return 0
        end
        local count = 0
        for _speciesId, entry in pairs(b) do
                if type(entry) == "table" then
                        local sizes = 0
                        for _ in pairs(entry.Sizes or {}) do
                                sizes += 1
                        end
                        local materials = 0
                        for _ in pairs(entry.Materials or {}) do
                                materials += 1
                        end
                        if sizes > 0 then
                                count += (sizes - 1) + math.max(materials - 1, 0)
                        elseif materials > 0 then
                                count += materials - 1
                        end
                end
        end
        return count
end

--------------------------------------------------------------------
-- Milestones
--------------------------------------------------------------------

local function milestoneKey(def: { [string]: any }): string
        if def.Species then
                return "s" .. tostring(def.Species)
        end
        return "v" .. tostring(def.Variants)
end

local function rewardText(reward: any): string
        if type(reward) ~= "table" then
                return ""
        end
        local parts = {}
        if type(reward.Cash) == "number" then
                table.insert(parts, Util.Short(reward.Cash) .. " $")
        end
        if type(reward.LuckPotion) == "number" then
                table.insert(parts, "potion " .. tostring(reward.LuckPotion) .. " min")
        end
        return table.concat(parts, " + ")
end

-- Evaluates every milestone against the CURRENT counts; new ones are
-- granted and marked in profile.BestiaryMilestones.
local function evaluateMilestones(player: Player, profile: { [string]: any })
        local species = speciesCount(profile)
        local variants = variantCount(profile)
        for _, def in ipairs(Config.Bestiary.Milestones) do
                local key = milestoneKey(def)
                if not profile.BestiaryMilestones[key] then
                        local reached = false
                        if def.Species then
                                reached = species >= def.Species
                        elseif def.Variants then
                                reached = variants >= def.Variants
                        end
                        if reached then
                                profile.BestiaryMilestones[key] = true
                                Services.QuestService.GrantReward(player, def.Reward)
                                Services.RemoteService.Notify(
                                        player,
                                        "Codex : " .. def.Name .. " debloque (" .. rewardText(def.Reward) .. ")",
                                        "success"
                                )
                        end
                end
        end
end

--------------------------------------------------------------------
-- Push
--------------------------------------------------------------------

function BestiaryService.Snapshot(profile: { [string]: any }): { [string]: any }
        local b = profile.Bestiary
        local species = {}
        if type(b) == "table" then
                for speciesId, entry in pairs(b) do
                        if type(entry) == "table" then
                                local sizes = {}
                                for idx in pairs(entry.Sizes or {}) do
                                        table.insert(sizes, idx)
                                end
                                local materials = {}
                                for idx in pairs(entry.Materials or {}) do
                                        table.insert(materials, idx)
                                end
                                table.sort(sizes)
                                table.sort(materials)
                                table.insert(species, {
                                        Id = speciesId,
                                        Sizes = sizes,
                                        Materials = materials,
                                        Count = entry.Count or 0,
                                })
                        end
                end
                table.sort(species, function(a, bb)
                        return a.Id < bb.Id
                end)
        end
        return {
                Species = species,
                SpeciesCount = speciesCount(profile),
                VariantCount = variantCount(profile),
                Milestones = profile.BestiaryMilestones,
        }
end

local function pushBestiary(player: Player, force: boolean)
        local now = os.clock()
        local last = lastPush[player.UserId]
        if not force and last and now - last < LAST_PUSH_INTERVAL then
                return
        end
        lastPush[player.UserId] = now
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        local snapshot = BestiaryService.Snapshot(profile)
        Services.RemoteService.Event(Config.Remotes.RE_BestiaryUpdated):FireClient(player, snapshot)
end

--------------------------------------------------------------------
-- Marking (called by WeaponService for EVERY kill's roll)
--------------------------------------------------------------------

-- Returns true when this kill taught the codex something new.
function BestiaryService.OnCapture(player: Player, speciesId: number, sizeIdx: number, materialIdx: number): boolean
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return false
        end
        local entry = entryFor(profile, speciesId)
        local newInfo = false
        if not entry.Sizes[sizeIdx] then
                entry.Sizes[sizeIdx] = true
                newInfo = true
        end
        if not entry.Materials[materialIdx] then
                entry.Materials[materialIdx] = true
                newInfo = true
        end
        entry.Count += 1
        if newInfo then
                evaluateMilestones(player, profile)
                pushBestiary(player, false)
                -- max-type stat feeds the codex achievements (variants_30/80)
                Services.DataManager.AddStat(player, "VariantsSeen", variantCount(profile))
        end
        return newInfo
end

--------------------------------------------------------------------
-- RF + lifecycle
--------------------------------------------------------------------

local function onGetBestiary(player: Player): { [string]: any }?
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return nil
        end
        return BestiaryService.Snapshot(profile)
end

function BestiaryService.Init(services: { [string]: any })
        Services = services
        Services.RemoteService.Function(Config.Remotes.RF_GetBestiary).OnServerInvoke = onGetBestiary
        Players.PlayerRemoving:Connect(function(player)
                lastPush[player.UserId] = nil
        end)
end

return BestiaryService
