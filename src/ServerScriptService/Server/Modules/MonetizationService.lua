--!strict
-- WAVE HUNT — MonetizationService: gamepasses, ProcessReceipt, luck potion,
-- free chest (2x Money + 2x Range gain), luck multiplier for HUD.

local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local MonetizationService = {}

local Services: { [string]: any } = {}

local passCache: { [number]: { [string]: boolean } } = {}
local chestUntil: { [number]: number } = {}
local potionUntil: { [number]: number } = {}
local chestTouchStamps: { [number]: number } = {}

--------------------------------------------------------------------
-- Passes
--------------------------------------------------------------------

local function checkPass(player: Player, passKey: string): boolean
        local id = Config.Gamepasses[passKey]
        if id == 0 then
                return false
        end
        local ok, owns = pcall(function()
                return MarketplaceService:UserOwnsGamePassAsync(player.UserId, id)
        end)
        return ok and owns == true
end

function MonetizationService.GetPasses(player: Player): { [string]: boolean }
        local cached = passCache[player.UserId]
        if cached then
                return cached
        end
        local result = {
                DoubleCash = false,
                LuckyCharm = false,
                VIP = false,
                SpeedBoost = false,
        }
        pcall(function()
                result.DoubleCash = checkPass(player, "DoubleCash")
                result.LuckyCharm = checkPass(player, "LuckyCharm")
                result.VIP = checkPass(player, "VIP")
                result.SpeedBoost = checkPass(player, "SpeedBoost")
        end)
        passCache[player.UserId] = result
        return result
end

--------------------------------------------------------------------
-- Luck multiplier (for HUD display)
--------------------------------------------------------------------

function MonetizationService.IsPotionActive(player: Player): boolean
        -- single source of truth: profile.LuckPotionUntil (session-scoped);
        -- legacy internal table kept for receipts processed before profile load
        local profileUntil = 0
        local profile = Services.DataManager.GetProfile(player)
        if profile then
                profileUntil = profile.LuckPotionUntil
        end
        local until_ = profileUntil
        if (potionUntil[player.UserId] or 0) > until_ then
                until_ = potionUntil[player.UserId]
        end
        return until_ > os.clock()
end

-- Grants a luck potion: unified entry point for receipts, codes, quests,
-- achievements, streaks and the tutorial.
function MonetizationService.ApplyPotion(player: Player, minutes: number)
        local until_ = os.clock() + minutes * 60
        potionUntil[player.UserId] = until_
        local profile = Services.DataManager.GetProfile(player)
        if profile then
                profile.LuckPotionUntil = until_
        end
end

function MonetizationService.GetLuckMult(player: Player): number
        local mult = 1
        local passes = MonetizationService.GetPasses(player)
        if passes.LuckyCharm then
                mult *= Config.GamepassEffects.LuckyCharm
        end
        if MonetizationService.IsPotionActive(player) then
                mult *= Config.DevProductRewards.LuckyPotion.Mult
        end
        return mult
end

--------------------------------------------------------------------
-- Free chest: 2x Money + 2x Range gain for FreeChestBoostTime seconds
--------------------------------------------------------------------

function MonetizationService.IsChestActive(player: Player): boolean
        return (chestUntil[player.UserId] or 0) > os.clock()
end

local function onChestTouched(hit: BasePart)
        local character = hit.Parent
        if not character or not character:IsA("Model") then
                return
        end
        local player = Players:GetPlayerFromCharacter(character)
        if not player then
                return
        end
        -- touch spam guard: Touched fires for every limb contact; without this a
        -- player standing on the pad is notified many times per second
        local lastTouch = chestTouchStamps[player.UserId] or 0
        local now = os.clock()
        if now - lastTouch < 2 then
                return
        end
        chestTouchStamps[player.UserId] = now
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        local last = profile.FreeChestAt or 0
        if now < last then
                local remaining = math.ceil(last - now)
                Services.RemoteService.Notify(player, "Coffre disponible dans " .. tostring(remaining) .. " s", "info")
                return
        end
        profile.FreeChestAt = now + Config.Game.FreeChestInterval
        chestUntil[player.UserId] = now + Config.Game.FreeChestBoostTime
        Services.RemoteService.Notify(player, "COFFRE : x2 Argent + x2 Portee pendant " .. tostring(math.floor(Config.Game.FreeChestBoostTime / 60)) .. " min !", "success")
end

--------------------------------------------------------------------
-- ProcessReceipt
--------------------------------------------------------------------

local function processReceipt(receiptInfo): Enum.ProductPurchaseDecision
        local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
        if not player then
                -- enum item is NotProcessedYet (NOT NotProcessed): Roblox retries later
                return Enum.ProductPurchaseDecision.NotProcessedYet
        end
        local productId = receiptInfo.ProductId
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                -- enum item is NotProcessedYet (NOT NotProcessed): Roblox retries later
                return Enum.ProductPurchaseDecision.NotProcessedYet
        end

        -- match by Config.DevProducts name (IDs filled in by the owner)
        local matched: string? = nil
        for key, id in pairs(Config.DevProducts) do
                if id ~= 0 and id == productId then
                        matched = key
                        break
                end
        end
        if not matched then
                -- unmatched product: grant a default cash pack so receipts never void
                Services.DataManager.AddCash(player, Config.DevProductRewards.CashPack1.Amount * 2 ^ profile.Rebirths)
                return Enum.ProductPurchaseDecision.PurchaseGranted
        end

        if matched == "CashPack1" or matched == "CashPack2" then
                local amount = Config.DevProductRewards[matched].Amount * 2 ^ profile.Rebirths
                Services.DataManager.AddCash(player, amount)
                Services.RemoteService.Notify(player, "+" .. Util.Short(amount) .. " $ !", "success")
        elseif matched == "LuckyPotion" then
                MonetizationService.ApplyPotion(player, Config.DevProductRewards.LuckyPotion.Minutes)
                Services.RemoteService.Notify(player, "Potion de chance active !", "success")
        end
        return Enum.ProductPurchaseDecision.PurchaseGranted
end

--------------------------------------------------------------------
-- Pass purchase prompts (client shows buttons, server prompts)
--------------------------------------------------------------------

local function onPromptPass(player: Player, passKey: string)
        local id = Config.Gamepasses[passKey]
        if not id or id == 0 then
                Services.RemoteService.Notify(player, "Ce gamepass n'est pas encore configure", "error")
                return
        end
        pcall(function()
                MarketplaceService:PromptGamePassPurchase(player, id)
        end)
end

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, _passId: number, purchased: boolean)
        if purchased then
                passCache[player.UserId] = nil -- refetch
                MonetizationService.GetPasses(player)
                Services.RemoteService.Notify(player, "Merci pour ton soutien ! Boost actif", "success")
        end
end)

--------------------------------------------------------------------
-- Weekly codes (one redemption per player, persisted as profile.CodesUsed)
--------------------------------------------------------------------

local function onClaimCode(player: Player, rawCode: any): any
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return { Ok = false, Err = "NO_PROFILE" }
        end
        if type(rawCode) ~= "string" then
                return { Ok = false, Err = "FORMAT" }
        end
        local trimmed = string.gsub(rawCode, "%s", "")
        local code = string.upper(trimmed)
        local def = Config.Codes[code]
        if not def then
                return { Ok = false, Err = "UNKNOWN" }
        end
        if profile.CodesUsed[code] then
                return { Ok = false, Err = "ALREADY" }
        end
        profile.CodesUsed[code] = true
        if def.Kind == "Cash" then
                Services.DataManager.AddCash(player, def.Amount)
                Services.RemoteService.Notify(player, "Code active : +" .. Util.Short(def.Amount) .. " $ !", "success")
        elseif def.Kind == "LuckPotion" then
                MonetizationService.ApplyPotion(player, def.Minutes)
                Services.RemoteService.Notify(player, "Code active : x2 chance pendant " .. tostring(def.Minutes) .. " min !", "success")
        end
        return { Ok = true, Kind = def.Kind }
end

--------------------------------------------------------------------
-- Init
--------------------------------------------------------------------

function MonetizationService.PromptPass(player: Player, passKey: string)
        onPromptPass(player, passKey)
end

function MonetizationService.Init(services: { [string]: any })
        Services = services
        local world = Services.MapService.GetWorld()
        if world.FreeChestPad then
                world.FreeChestPad.Touched:Connect(onChestTouched)
        end
        Services.RemoteService.Function(Config.Remotes.RF_ClaimCode).OnServerInvoke = onClaimCode
        MarketplaceService.ProcessReceipt = processReceipt
        -- per-player session maps are freed on leave (no slow leak across a
        -- long server lifetime)
        Players.PlayerRemoving:Connect(function(player: Player)
                passCache[player.UserId] = nil
                chestUntil[player.UserId] = nil
                potionUntil[player.UserId] = nil
                chestTouchStamps[player.UserId] = nil
        end)
end

function MonetizationService.IsChestBonusRange(player: Player): boolean
        return MonetizationService.IsChestActive(player)
end

return MonetizationService
