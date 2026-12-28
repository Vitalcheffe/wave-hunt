--!strict
-- WAVE HUNT — RanchService: claim pads, enclosure slots, income loop,
-- auras, sell pad + RF_RanchAction, stat payloads for the HUD.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local RanchService = {}

local Services: { [string]: any } = {}

local World: { [string]: any }

--------------------------------------------------------------------
-- Claiming
--------------------------------------------------------------------

local function onClaimTouched(ranch: { [string]: any }, hit: BasePart)
        if ranch.Owner then
                return
        end
        local character = hit.Parent
        if not character or not character:IsA("Model") then
                return
        end
        local player = Players:GetPlayerFromCharacter(character)
        if not player then
                return
        end
        -- one ranch per player
        for _, r in ipairs(World.Ranches) do
                if r.Owner == player then
                        return
                end
        end
        ranch.Owner = player
        ranch.ClaimPad.Color = Config.Theme.ClaimPadReady
        ranch.ClaimLabel.Text = player.Name
        ranch.SignLabel.Text = player.Name
        ranch.SignLabel.TextColor3 = Config.Theme.Primary
        Services.RemoteService.Notify(player, "Ranch revendique ! Tire sur les animaux de la Prairie", "success")
        RanchService.RebuildFence(player)
        Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated):FireClient(player, { Event = "Claimed" })
        Services.EventHub.Fire("ranch", player, { Event = "Claimed" })
end

--------------------------------------------------------------------
-- Slots / fences
--------------------------------------------------------------------

function RanchService.GetSlots(profile: { [string]: any }): number
        return Config.Enclosure.FenceLevels[profile.FenceLevel].Slots
end

-- rebuild fence visuals + slot pads for a ranch
function RanchService.RebuildFence(player: Player)
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        local ranch = Services.MapService.GetRanchFor(player)
        if not ranch then
                return
        end
        local slots = RanchService.GetSlots(profile)
        -- clear old slot pads
        for _, child in ipairs(ranch.SlotsFolder:GetChildren()) do
                if child.Name == "SlotPad" then
                        child:Destroy()
                end
        end
        local layout = {
                { -8, 4 }, { 0, 4 }, { 8, 4 },
                { -8, -4 }, { 0, -4 }, { 8, -4 },
                { -8, 0 }, { 0, 0 }, { 8, 0 },
                { -4, 8 }, { 4, 8 }, { 0, 8 },
        }
        for i = 1, slots do
                local pos = layout[i]
                if not pos then
                        break
                end
                local rearCenter = ranch.Center + Vector3.new(0, 0, 6)
                Util.Make("Part", {
                        Name = "SlotPad",
                        Size = Vector3.new(4, 0.3, 4),
                        Color = Color3.fromRGB(120, 105, 80),
                        Material = Enum.Material.Wood,
                        Position = rearCenter + Vector3.new(pos[1], 0.3, pos[2]),
                        Anchored = true,
                        Parent = ranch.SlotsFolder,
                })
        end
        -- parked animal models render: clear + re-render all
        RanchService.RenderAnimals(player)
end

function RanchService.RenderAnimals(player: Player)
        local ranch = Services.MapService.GetRanchFor(player)
        if not ranch then
                return
        end
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        for _, child in ipairs(ranch.SlotsFolder:GetChildren()) do
                if child.Name == "ParkedAnimal" then
                        child:Destroy()
                end
        end
        local layout = {
                { -8, 4 }, { 0, 4 }, { 8, 4 },
                { -8, -4 }, { 0, -4 }, { 8, -4 },
                { -8, 0 }, { 0, 0 }, { 8, 0 },
                { -4, 8 }, { 4, 8 }, { 0, 8 },
        }
        for i, animal in ipairs(profile.Animals) do
                local pos = layout[i]
                if not pos then
                        break
                end
                local species = nil
                for _, s in ipairs(Config.Species) do
                        if s.Id == animal.SpeciesId then
                                species = s
                                break
                        end
                end
                if species then
                        local scale = 0.75 + math.log10(Config.Sizes[animal.SizeIdx].Mult + 1) * 0.3
                        local model = Services.SpeciesService.BuildCreatureFor(species, scale)
                        local rearCenter = ranch.Center + Vector3.new(0, 0, 6)
                        model:PivotTo(CFrame.new(rearCenter + Vector3.new(pos[1], 0.4, pos[2])))
                        model.Name = "ParkedAnimal"
                        if animal.MaterialIdx == 2 then
                                for _, p in ipairs(model:GetDescendants()) do
                                        if p:IsA("BasePart") then
                                                p.Material = Enum.Material.Metal
                                                p.Color = Config.Theme.MaterialSilver
                                        end
                                end
                        elseif animal.MaterialIdx == 3 then
                                for _, p in ipairs(model:GetDescendants()) do
                                        if p:IsA("BasePart") then
                                                p.Material = Enum.Material.Metal
                                                p.Color = Config.Theme.MaterialGold
                                        end
                                end
                        elseif animal.MaterialIdx == 4 then
                                for _, p in ipairs(model:GetDescendants()) do
                                        if p:IsA("BasePart") then
                                                p.Material = Enum.Material.Glass
                                                p.Color = Config.Theme.MaterialRuby
                                        end
                                end
                        elseif animal.MaterialIdx == 5 then
                                for _, p in ipairs(model:GetDescendants()) do
                                        if p:IsA("BasePart") then
                                                p.Material = Enum.Material.ForceField
                                                p.Color = Config.Theme.MaterialPrism
                                        end
                                end
                        end
                        model.Parent = ranch.SlotsFolder
                end
        end
end

--------------------------------------------------------------------
-- Income loop
--------------------------------------------------------------------

function RanchService.ComputeIncome(player: Player): number
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return 0
        end
        local base = 0
        for _, animal in ipairs(profile.Animals) do
                base += animal.Value / Config.Enclosure.IncomeDivisor
        end
        local aura = 0
        local seenSpecies: { [number]: boolean } = {}
        for _, animal in ipairs(profile.Animals) do
                local species = nil
                for _, s in ipairs(Config.Species) do
                        if s.Id == animal.SpeciesId then
                                species = s
                                break
                        end
                end
                if species and species.Aura > 0 and not seenSpecies[species.Id] then
                        aura += species.Aura
                        seenSpecies[species.Id] = true
                end
        end
        local passes = Services.MonetizationService.GetPasses(player)
        local chest = Services.MonetizationService.IsChestActive(player)
        local income = base * (1 + aura)
        income *= (1 + Config.BaseLevels.IncomeBonus) ^ (profile.BaseLevel - 1) -- multiplicative (contract)
        income *= 2 ^ profile.Rebirths
        if passes.VIP then
                income *= Config.GamepassEffects.VIP
        end
        if passes.DoubleCash then
                income *= Config.GamepassEffects.DoubleCash
        end
        if chest then
                income *= 2
        end
        -- server-wide Golden Hour surge applies to everyone's production
        if Services.EventService then
                income *= Services.EventService.IncomeMult()
        end
        return income
end

--------------------------------------------------------------------
-- Offline income: ranches keep producing while you are away (half rate,
-- capped; the cap grows with rebirths). Granted once on rejoin.
--------------------------------------------------------------------

function RanchService.GrantOfflineIncome(player: Player): number
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return 0
        end
        local lastSeen = tonumber(profile.LastSeenAt) or 0
        if lastSeen <= 0 then
                return 0
        end
        local away = os.time() - lastSeen
        if away < Config.OfflineIncome.MinAway then
                return 0
        end
        local income = RanchService.ComputeIncome(player)
        if income <= 0 then
                return 0
        end
        local capHours = math.min(
                Config.OfflineIncome.BaseCapHours + profile.Rebirths * Config.OfflineIncome.CapPerRebirthHours,
                Config.OfflineIncome.MaxCapHours
        )
        local effectiveSeconds = math.min(away, capHours * 3600)
        local grant = math.floor(income * Config.OfflineIncome.Rate * effectiveSeconds)
        if grant <= 0 then
                return 0
        end
        Services.DataManager.AddCash(player, grant)
        local hours = effectiveSeconds / 3600
        Services.RemoteService.Notify(
                player,
                string.format("Production hors-ligne : +%s $ (%.1f h banked)", Util.Short(grant), hours),
                "success"
        )
        return grant
end

--------------------------------------------------------------------
-- Sell
--------------------------------------------------------------------

local function sellAnimal(player: Player, animalIndex: number): boolean
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return false
        end
        local animal = profile.Animals[animalIndex]
        if not animal then
                return false
        end
        local refund = math.floor(animal.Value * Config.Enclosure.SellRatio)
        table.remove(profile.Animals, animalIndex)
        Services.DataManager.AddCash(player, refund)
        Services.RemoteService.Notify(player, "Vendu pour " .. Util.Short(refund) .. " $", "success")
        RanchService.RenderAnimals(player)
        Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated):FireClient(player, { Event = "AnimalOut" })
        return true
end

local function onRanchAction(player: Player, action: any, animalIndex: any): any
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return { Ok = false, Err = "NO_PROFILE" }
        end
        local kind = tostring(action)
        if kind == "Sell" then
                local idx = math.floor(tonumber(animalIndex) or 0)
                if sellAnimal(player, idx) then
                        return { Ok = true }
                end
                return { Ok = false, Err = "INVALID_INDEX" }
        elseif kind == "SellAll" then
                if #profile.Animals == 0 then
                        return { Ok = false, Err = "EMPTY" }
                end
                local total = 0
                for _, animal in ipairs(profile.Animals) do
                        total += math.floor(animal.Value * Config.Enclosure.SellRatio)
                end
                profile.Animals = {}
                Services.DataManager.AddCash(player, total)
                RanchService.RenderAnimals(player)
                Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated):FireClient(player, { Event = "AnimalOut" })
                Services.RemoteService.Notify(player, "Tout vendu pour " .. Util.Short(total) .. " $", "success")
                return { Ok = true }
        elseif kind == "EquipBest" then
                -- best animals fill the active slots (Value desc); surplus auto-sold at SellRatio
                local slots = RanchService.GetSlots(profile)
                table.sort(profile.Animals, function(a, b)
                        return a.Value > b.Value
                end)
                local total = 0
                while #profile.Animals > slots do
                        local surplus = table.remove(profile.Animals)
                        total += math.floor(surplus.Value * Config.Enclosure.SellRatio)
                end
                if total > 0 then
                        Services.DataManager.AddCash(player, total)
                        Services.RemoteService.Notify(player, "EquipBest : surplus vendu pour " .. Util.Short(total) .. " $", "success")
                end
                RanchService.RenderAnimals(player)
                Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated):FireClient(player, { Event = "AnimalOut" })
                return { Ok = true }
        end
        return { Ok = false, Err = "UNKNOWN_ACTION" }
end

-- stepping on the shared sell pad sells everything carried-only? No: opens nothing.
-- (sell flows through the ranch panel; the pad stays a shortcut for SellAll)
local function onSellPadTouched(hit: BasePart)
        local character = hit.Parent
        if not character or not character:IsA("Model") then
                return
        end
        local player = Players:GetPlayerFromCharacter(character)
        if not player then
                return
        end
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        if #profile.Animals == 0 then
                return
        end
        -- throttle per player via a simple clock map
        local now = os.clock()
        local last = player:GetAttribute("SellPadAt") or 0
        if now - last < 2 then
                return
        end
        player:SetAttribute("SellPadAt", now)
        onRanchAction(player, "SellAll", nil)
end

--------------------------------------------------------------------
-- Stats payload (RF_GetStats / RE_StatsUpdated)
--------------------------------------------------------------------

function RanchService.BuildStats(player: Player): { [string]: any }
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return {}
        end
        local carried = Services.CaptureService.CarriedData(player)
        local wave = Services.WaveService.GetState()
        local nextRebirthCost = math.floor(Config.Rebirth.BaseCost * Config.Rebirth.CostGrowth ^ profile.Rebirths)
        -- carried rows are {SpeciesId, SizeIdx, MaterialIdx, Value}: resolve the species name
        local carriedName = nil
        if carried then
                local species = nil
                for _, s in ipairs(Config.Species) do
                        if s.Id == carried.SpeciesId then
                                species = s
                                break
                        end
                end
                if species then
                        carriedName = species.Name
                end
        end
        return {
                Cash = profile.Cash,
                Range = profile.Range,
                Income = RanchService.ComputeIncome(player),
                Rebirths = profile.Rebirths,
                NextRebirthCost = nextRebirthCost,
                AnimalCount = #profile.Animals,
                Slots = RanchService.GetSlots(profile),
                Carried = carried ~= nil,
                CarriedName = carriedName,
                CurrentWeapon = profile.CurrentWeapon,
                Wave = {
                        Phase = wave.Phase,
                        Type = wave.Type,
                        Countdown = wave.Countdown,
                        Front = wave.Front,
                },
                LuckMult = Services.MonetizationService.GetLuckMult(player),
                Passes = Services.MonetizationService.GetPasses(player),
        }
end

function RanchService.OnAnimalChanged(player: Player)
        RanchService.RenderAnimals(player)
        Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated):FireClient(player, { Event = "AnimalIn" })
end

--------------------------------------------------------------------
-- Init
--------------------------------------------------------------------

function RanchService.Init(services: { [string]: any })
        Services = services
        World = Services.MapService.GetWorld()
        for _, ranch in ipairs(World.Ranches) do
                ranch.ClaimPad.Touched:Connect(function(hit: BasePart)
                        onClaimTouched(ranch, hit)
                end)
        end
        World.SellPad.Touched:Connect(onSellPadTouched)
        Services.RemoteService.Function(Config.Remotes.RF_RanchAction).OnServerInvoke = onRanchAction
        Services.RemoteService.Function(Config.Remotes.RF_GetStats).OnServerInvoke = function(player: Player)
                return RanchService.BuildStats(player)
        end
        Services.RemoteService.Function(Config.Remotes.RF_GetRanchState).OnServerInvoke = function(player: Player)
                local profile = Services.DataManager.GetProfile(player)
                if not profile then
                        return {}
                end
                local ranch = Services.MapService.GetRanchFor(player)
                local ranchIndex = 0
                if ranch then
                        ranchIndex = ranch.Index
                end
                local animals = {}
                for i, animal in ipairs(profile.Animals) do
                        local species = nil
                        for _, s in ipairs(Config.Species) do
                                if s.Id == animal.SpeciesId then
                                        species = s
                                        break
                                end
                        end
                        if species then
                                table.insert(animals, {
                                        Index = i,
                                        Name = species.Name,
                                        Rarity = species.Rarity,
                                        Value = animal.Value,
                                        Income = animal.Value / Config.Enclosure.IncomeDivisor,
                                        Aura = species.Aura,
                                        Size = Config.Sizes[animal.SizeIdx].Name,
                                        Material = Config.Materials[animal.MaterialIdx].Name,
                                })
                        end
                end
                local weapons = {}
                for id, owned in pairs(profile.WeaponsOwned) do
                        if owned then
                                table.insert(weapons, id)
                        end
                end
                return {
                        Claimed = ranch ~= nil,
                        RanchIndex = ranchIndex,
                        SavedRanchIndex = profile.RanchIndex,
                        FenceLevel = profile.FenceLevel,
                        Slots = RanchService.GetSlots(profile),
                        Animals = animals,
                        BaseLevel = profile.BaseLevel,
                        TrainingLevel = profile.TrainingLevel,
                        TreadmillLevel = profile.TreadmillLevel,
                        WeaponsOwned = weapons,
                        CurrentWeapon = profile.CurrentWeapon,
                        SellRatio = Config.Enclosure.SellRatio,
                        Rebirths = profile.Rebirths,
                }
        end
end

function RanchService.Start()
        -- income every second
        task.spawn(function()
                while true do
                        task.wait(1)
                        for _, player in ipairs(Players:GetPlayers()) do
                                local income = RanchService.ComputeIncome(player)
                                if income > 0 then
                                        Services.DataManager.AddCash(player, income)
                                end
                                if Services.RemoteService.CanPushStats(player) then
                                        Services.RemoteService.PushStats(player, RanchService.BuildStats(player))
                                end
                        end
                end
        end)
end

return RanchService
