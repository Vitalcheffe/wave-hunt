--!strict
-- WAVE HUNT — WeaponService: fire validation, dice rolls, luck math, factors.
-- THE dopamine engine. luck = product of dice faces, then chances via
-- chance_i = 1 - (1 - p_i)^luck (Util.LuckChance), per factor independently.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local WeaponService = {}

local Services: { [string]: any } = {}

--------------------------------------------------------------------
-- Luck math
--------------------------------------------------------------------

function WeaponService.RollDice(diceCount: number): { number }
        local faces = {}
        for _ = 1, diceCount do
                local idx = Util.WeightedPick(Config.Dice.Weights)
                table.insert(faces, Config.Dice.Faces[idx])
        end
        return faces
end

function WeaponService.ComputeLuck(faces: { number }, player: Player): number
        local luck = 1
        for _, face in ipairs(faces) do
                luck *= face
        end
        local passes = Services.MonetizationService.GetPasses(player)
        if passes.LuckyCharm then
                luck *= Config.GamepassEffects.LuckyCharm
        end
        if Services.MonetizationService.IsPotionActive(player) then
                luck *= Config.DevProductRewards.LuckyPotion.Mult
        end
        -- server-wide Golden Hour surge (pre-cap, same as every other boost)
        if Services.EventService then
                luck *= Services.EventService.LuckMult()
        end
        -- LUCK is capped: keeps rare tiers rare even with 4 dice + every boost stacked
        -- (see docs/BALANCE.md, constat 2 - saturation de la chance)
        return Util.Clamp(luck, 1, Config.Dice.LuckCap)
end

-- roll a factor table (Sizes or Materials) with luck-scaled chances
function WeaponService.RollFactor(factors: { { [string]: any } }, luck: number): number
        local chances = {}
        local total = 0
        for _, f in ipairs(factors) do
                local c = Util.LuckChance(f.Chance, luck)
                table.insert(chances, c)
                total += c
        end
        local roll = math.random() * total
        local acc = 0
        for i, c in ipairs(chances) do
                acc += c
                if roll <= acc then
                        return i
                end
        end
        return #factors
end

--------------------------------------------------------------------
-- Fire handling
--------------------------------------------------------------------

local function onFire(player: Player, payload: any)
        if type(payload) ~= "table" then
                return
        end
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        -- per-weapon cooldown: tiered fire rate differentiates same-dice weapons
        local weaponDef = Config.Weapons[profile.CurrentWeapon]
        local cooldown = Config.Game.FireThrottle
        if weaponDef and weaponDef.Cooldown then
                cooldown = weaponDef.Cooldown
        end
        if not Services.RemoteService.CanFire(player, cooldown) then
                return
        end
        local kind = tostring(payload.TargetKind)
        if kind == "Dummy" then
                local ranch = Services.MapService.GetRanchFor(player)
                if not ranch then
                        return
                end
                -- authoritative distance validation: dummy shots only within profile.Range
                local dummyCharacter = player.Character
                if not dummyCharacter then
                        return
                end
                local dummyRoot = dummyCharacter:FindFirstChild("HumanoidRootPart") :: BasePart?
                if not dummyRoot then
                        return
                end
                local dummyDistance = (ranch.DummyPad.Position - dummyRoot.Position).Magnitude
                if dummyDistance > profile.Range then
                        return -- silent reject: too far from own dummy
                end
                Services.TrainingService.DummyShot(player)
                return
        end
        local targetId = tonumber(payload.TargetId)
        if not targetId then
                return
        end
        local animal = Services.SpeciesService.GetAnimal(targetId)
        if not animal or animal.Dead then
                Services.RemoteService.Event(Config.Remotes.RE_ShotResult):FireClient(player, { Ok = false, Reason = "GONE" })
                return
        end

        local character = player.Character
        if not character then
                return
        end
        local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
        if not root then
                return
        end

        -- authoritative distance + zone-range validation
        local targetPos = animal.Model:GetPivot().Position
        local distance = (targetPos - root.Position).Magnitude
        local directionOk = (targetPos.Z - root.Position.Z) >= -20 -- no shooting backwards past you
        if not directionOk then
                Services.RemoteService.Event(Config.Remotes.RE_ShotResult):FireClient(player, { Ok = false, Reason = "BEHIND" })
                return
        end
        if distance > profile.Range then
                Services.RemoteService.Event(Config.Remotes.RE_ShotResult):FireClient(player, { Ok = false, Reason = "RANGE" })
                Services.RemoteService.Notify(player, "Trop loin ! Range " .. Util.Short(profile.Range), "error")
                return
        end

        local zone = animal.Zone
        local zoneRequired = Config.Zones[zone].RangeRequired
        if zoneRequired > profile.Range then
                Services.RemoteService.Event(Config.Remotes.RE_ShotResult):FireClient(player, { Ok = false, Reason = "ZONE" })
                Services.RemoteService.Notify(player, "Zone " .. Config.Zones[zone].Name .. " verrouillee (portee " .. Util.Short(zoneRequired) .. ")", "error")
                return
        end

        -- line-of-sight: something solid between shooter and target rejects the shot
        local rayParams = RaycastParams.new()
        rayParams.FilterType = Enum.RaycastFilterType.Exclude
        rayParams.FilterDescendantsInstances = { character, animal.Model }
        local los = workspace:Raycast(root.Position, targetPos - root.Position, rayParams)
        if los then
                Services.RemoteService.Event(Config.Remotes.RE_ShotResult):FireClient(player, { Ok = false, Reason = "BLOCKED" })
                return
        end

        -- ALPHA bosses: shots chip HP first; the kill resolves on the last hit.
        -- "hit" = boss still standing (feedback only), nil = it just expired,
        -- "down" = fall through and resolve the kill with the alpha floors.
        if animal.Kind == "Alpha" then
                local outcome = Services.AlphaService.OnShot(player, animal)
                if outcome == "hit" then
                        Services.DataManager.AddStat(player, "Shots", 1)
                        Services.TrainingService.AddHitRange(player, Config.Range.RangePerShot)
                        Services.RemoteService.Event(Config.Remotes.RE_ShotResult):FireClient(player, {
                                Ok = true,
                                TargetId = targetId,
                                Alpha = Services.AlphaService.GetHPInfo(animal),
                        })
                        return
                elseif outcome == nil then
                        Services.RemoteService.Event(Config.Remotes.RE_ShotResult):FireClient(player, { Ok = false, Reason = "GONE" })
                        return
                end
        end

        -- resolve species (mystery crates roll from higher zones)
        local species
        if animal.Kind == "Mystery" then
                species = Services.SpeciesService.RollMysterySpecies(zone)
        else
                species = animal.Species
        end

        -- DICE! the shot's luck
        local weapon = Config.Weapons[profile.CurrentWeapon]
        local faces = WeaponService.RollDice(weapon.Dice)
        local luck = WeaponService.ComputeLuck(faces, player)
        local sizeIdx = WeaponService.RollFactor(Config.Sizes, luck)
        local materialIdx = WeaponService.RollFactor(Config.Materials, luck)
        -- alpha floors: the boss kill is always at least Grande + Or
        local alphaKill = animal.Kind == "Alpha"
        if alphaKill then
                sizeIdx = math.max(sizeIdx, Config.Alphas.SizeFloor)
                materialIdx = math.max(materialIdx, Config.Alphas.MaterialFloor)
        end
        local size = Config.Sizes[sizeIdx]
        local material = Config.Materials[materialIdx]
        local value = species.Value * size.Mult * material.Mult
        if alphaKill then
                value *= Config.Alphas.ValueMult
        end

        -- stat events: shots/kills feed quests, achievements and the tutorial
        Services.DataManager.AddStat(player, "Shots", 1)
        Services.DataManager.AddStat(player, "Kills", 1)
        Services.DataManager.AddStat(player, "BestLuck", luck)

        -- every hit trains a tiny bit of range (+1 flat)
        Services.TrainingService.AddHitRange(player, Config.Range.RangePerShot)

        -- despawn target, spawn catch
        Services.SpeciesService.Despawn(targetId)

        local oneIn = 1 / math.max(size.Chance * material.Chance, 1e-9)

        Services.RemoteService.Event(Config.Remotes.RE_ShotResult):FireClient(player, { Ok = true, TargetId = targetId })

        Services.RemoteService.Event(Config.Remotes.RE_CaptureResult):FireClient(player, {
                Luck = luck,
                Dice = faces,
                Pos = targetPos,
                Alpha = alphaKill,
                Species = {
                        Id = species.Id,
                        Name = species.Name,
                        Rarity = species.Rarity,
                        Zone = species.Zone,
                        Value = species.Value,
                },
                Rarity = species.Rarity,
                SizeIdx = sizeIdx,
                SizeName = size.Name,
                MaterialIdx = materialIdx,
                MaterialName = material.Name,
                Value = value,
                OneIn = Util.OneIn(oneIn),
                Weapon = weapon.Name,
        })

        -- the catch spawns where the animal fell (targetPos cached BEFORE the
        -- despawn: the model starts fading out and must not be re-read)
        Services.CaptureService.SpawnCatch(player, targetPos, {
                SpeciesId = species.Id,
                SizeIdx = sizeIdx,
                MaterialIdx = materialIdx,
                Value = value,
        })

        -- codex: every roll teaches the bestiary its (size x material) combo
        Services.BestiaryService.OnCapture(player, species.Id, sizeIdx, materialIdx)
end

--------------------------------------------------------------------
-- Weapon switching
--------------------------------------------------------------------

local function onSetWeapon(player: Player, weaponId: number): any
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return { Ok = false, Err = "NO_PROFILE" }
        end
        weaponId = math.floor(tonumber(weaponId) or 0)
        if weaponId < 1 or weaponId > #Config.Weapons then
                return { Ok = false, Err = "INVALID" }
        end
        if not profile.WeaponsOwned[weaponId] then
                return { Ok = false, Err = "NOT_OWNED" }
        end
        profile.CurrentWeapon = weaponId
        return { Ok = true }
end

--------------------------------------------------------------------
-- Init
--------------------------------------------------------------------

function WeaponService.Init(services: { [string]: any })
        Services = services
        Services.RemoteService.Event(Config.Remotes.RE_Fire).OnServerEvent:Connect(onFire)
        Services.RemoteService.Function(Config.Remotes.RF_SetWeapon).OnServerInvoke = onSetWeapon
end

return WeaponService
