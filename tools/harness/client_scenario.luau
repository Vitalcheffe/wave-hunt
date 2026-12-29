-- WAVE HUNT — client UI harness (tools/harness/client_scenario.luau)
-- Boots the REAL server (so every remote exists and answers), then boots the
-- REAL rebuilt client controllers for a simulated LocalPlayer, drives every
-- UI-facing remote contract, toggles panels through the input pipeline, and
-- asserts the UI tree structure and state transitions:
--
--   ScreenGui layering, boot splash dismissal, HUD cluster updates, wave pill
--   escalation, capture card, Golden Hour pill, alpha hero card + health bar,
--   quest badge, codex render from real bestiary data, dock entries, shop /
--   ranch / settings panels, notifications toasts, tutorial card.
--
-- Run:  python3 tools/build_harness.py && luau tools/harness/client_scenario.luau
--
-- What this proves: the UI construction + event handling code paths run
-- end to end against the real server responses with zero runtime errors.
-- What this cannot prove: pixel-level appearance (needs Roblox Studio).

local Mock = require("./roblox_mock")

local REAL_T0 = os.clock()

----------------------------------------------------------------------
-- module loading (server side, same as scenario.luau)
----------------------------------------------------------------------

local SharedFolder = Mock.Shared
local ServerModulesFolder = Mock.ModulesFolder

local MODULE_NAMES = {
        "Config", "Util",
        "EventHub", "RemoteService", "DataManager", "MapService", "SpeciesService",
        "WaveService", "WeaponService", "CaptureService", "RanchService",
        "TrainingService", "UpgradeService", "RebirthService", "MonetizationService",
        "LeaderboardService", "SecurityService", "QuestService", "SelfTest",
        "AlphaService", "BestiaryService", "EventService", "CreatureRecipes",
}

local function scriptFor(name: string, parent: any): any
        local inst = Mock.Instance.new("ModuleScript", name)
        inst.Parent = parent
        return inst
end

local sharedInstances: { [string]: any } = {}
sharedInstances.Config = scriptFor("Config", SharedFolder)
sharedInstances.Util = scriptFor("Util", SharedFolder)
local moduleInstances: { [string]: any } = {}
for _, name in ipairs(MODULE_NAMES) do
        if name ~= "Config" and name ~= "Util" then
                moduleInstances[name] = scriptFor(name, ServerModulesFolder)
        end
end
local MainInstance = Mock.Instance.new("Script", "Main")
MainInstance.Parent = rawget(ServerModulesFolder, "_parent")

local loaded: { [string]: any } = {}
local requireInstance: (any) -> any

local function loadByName(name: string): any
        if loaded[name] then
                return loaded[name]
        end
        local path
        if name == "Config" or name == "Util" then
                path = "./build/Shared/" .. name
        elseif name == "Main" then
                path = "./build/Server/Main.server"
        else
                path = "./build/Modules/" .. name
        end
        local wrapped = require(path)
        local scriptInst
        if name == "Config" or name == "Util" then
                scriptInst = sharedInstances[name]
        elseif name == "Main" then
                scriptInst = MainInstance
        else
                scriptInst = moduleInstances[name]
        end
        loaded[name] = wrapped(
                scriptInst, Mock.game, Mock.workspace, requireInstance,
                Mock.Instance, Mock.Color3, Mock.ColorSequence, Mock.CFrame, Mock.Enum, Mock.RaycastParams,
                Mock.NumberRange, Mock.NumberSequence, Mock.NumberSequenceKeypoint,
                Mock.Random, Mock.TweenInfo, Mock.UDim, Mock.UDim2, Mock.Vector2, Mock.Vector3,
                Mock.os, Mock.task, print, Mock.warn, Mock.ColorSequenceKeypoint, Mock.typeof
        )
        return loaded[name]
end

function requireInstance(inst: any): any
        return loadByName(tostring(rawget(inst, "Name")))
end

----------------------------------------------------------------------
-- client module loading: StarterPlayerScripts/Client/Modules tree
----------------------------------------------------------------------

local CLIENT_NAMES = {
        "DesignTokens", "Motion", "UIComponents", "Icons", "Responsive", "Dock",
        "Notifications", "SoundController", "CameraController",
        "InputController", "CrosshairFX", "UIController", "DiceFXController",
        "QuestUI", "CodexUI", "TutorialController",
}

local clientModulesFolder = Mock.Instance.new("Folder", "Modules")
local clientFolder = Mock.Instance.new("Folder", "Client")
local starterScripts = Mock.Instance.new("Folder", "StarterPlayerScripts")
clientModulesFolder.Parent = clientFolder
clientFolder.Parent = starterScripts

local clientInstances: { [string]: any } = {}
for _, name in ipairs(CLIENT_NAMES) do
        local inst = Mock.Instance.new("ModuleScript", name)
        inst.Parent = clientModulesFolder
        clientInstances[name] = inst
end

local clientLoaded: { [string]: any } = {}
local requireClientInstance: (any) -> any

local function loadClient(name: string): any
        if clientLoaded[name] then
                return clientLoaded[name]
        end
        local wrapped = require("./build/Client/" .. name)
        clientLoaded[name] = wrapped(
                clientInstances[name], Mock.game, Mock.workspace, requireClientInstance,
                Mock.Instance, Mock.Color3, Mock.ColorSequence, Mock.CFrame, Mock.Enum, Mock.RaycastParams,
                Mock.NumberRange, Mock.NumberSequence, Mock.NumberSequenceKeypoint,
                Mock.Random, Mock.TweenInfo, Mock.UDim, Mock.UDim2, Mock.Vector2, Mock.Vector3,
                Mock.os, Mock.task, print, Mock.warn, Mock.ColorSequenceKeypoint, Mock.typeof
        )
        return clientLoaded[name]
end

function requireClientInstance(inst: any): any
        -- client module -> client loader; Shared module (Config/Util) -> server loader
        if rawget(inst, "_parent") == clientModulesFolder then
                return loadClient(tostring(rawget(inst, "Name")))
        end
        return requireInstance(inst)
end

----------------------------------------------------------------------
-- assertions
----------------------------------------------------------------------

local results = { pass = 0, fail = 0 }


-- Resolve a top-level HUD/panel cluster. Responsive v2 wraps every mounted
-- cluster in a transparent "<Name>_Mount" frame, so lookups accept both the
-- legacy direct child and the wrapper's inner cluster.
local function top(gui: any, name: string): any
        local direct = gui:FindFirstChild(name)
        if direct ~= nil then
                return direct
        end
        local wrap = gui:FindFirstChild(name .. "_Mount")
        if wrap ~= nil then
                return wrap:FindFirstChild(name)
        end
        return nil
end

local function check(name: string, condition: boolean, detail: string?)
        if condition then
                results.pass += 1
                print("[PASS] " .. name)
        else
                results.fail += 1
                print("[FAIL] " .. name .. (detail and ("  (" .. detail .. ")") or ""))
        end
end

----------------------------------------------------------------------
-- BOOT the real server (creates every remote), then join a player
----------------------------------------------------------------------

print(string.format("[%.2fs] == boot: server ==", os.clock() - REAL_T0))
loadByName("Main")

local alice = Mock.addPlayer(1001, "Alice")
Mock.spawnCharacter(alice, Mock.Vector3.new(0, 3, -20))
Mock.run(3) -- ranch auto-claim + profile load

local playerGui = alice:FindFirstChild("PlayerGui")
check("player has PlayerGui container", playerGui ~= nil)

----------------------------------------------------------------------
-- remote access + client Services (mirrors Main.client.lua wiring)
----------------------------------------------------------------------

local Config = loaded.Config

local RemoteProxy = {}
function RemoteProxy.Get(name: string): any
        return Mock.Remotes:WaitForChild(Config.Remotes[name] or name)
end
function RemoteProxy.Event(name: string): any
        return RemoteProxy.Get(name)
end
function RemoteProxy.Function(name: string): any
        return RemoteProxy.Get(name)
end

local Notifications = loadClient("Notifications")
local SoundController = loadClient("SoundController")
local Dock = loadClient("Dock")
local CameraController = loadClient("CameraController")
local InputController = loadClient("InputController")
local CrosshairFX = loadClient("CrosshairFX")
local UIController = loadClient("UIController")
local DiceFXController = loadClient("DiceFXController")
local QuestUI = loadClient("QuestUI")
local CodexUI = loadClient("CodexUI")
local TutorialController = loadClient("TutorialController")

local Services: { [string]: any } = {}
Services.RemoteService = RemoteProxy
Services.SoundController = SoundController
Services.Notifications = Notifications
Services.Dock = Dock
Services.UIController = UIController

----------------------------------------------------------------------
-- BOOT the real client controllers (same order as Main.client.lua)
----------------------------------------------------------------------

print(string.format("[%.2fs] == boot: client controllers ==", os.clock() - REAL_T0))
Notifications.Init(Services)
SoundController.Init(Services)
Dock.Init(Services)
UIController.Init(Services)

-- feel layer: camera aim -> input pipeline -> crosshair/tracers (same order
-- as Main.client.lua)
Services.CameraController = CameraController
Services.InputController = InputController
Services.CrosshairFX = CrosshairFX
Services.DiceFX = DiceFXController
Services.QuestUI = QuestUI
Services.CodexUI = CodexUI

CameraController.Init(Services)
InputController.Init(Services)
CrosshairFX.Init(Services)
CameraController.Start()
InputController.Start()
CrosshairFX.Start()

DiceFXController.Init(Services)
QuestUI.Init(Services)
QuestUI.Start()
CodexUI.Init(Services)
CodexUI.Start()
TutorialController.Init(Services)

local function gui(name: string): any
        return playerGui:FindFirstChild(name)
end

print(string.format("[%.2fs] client boot done", os.clock() - REAL_T0))

----------------------------------------------------------------------
-- SCENARIO C0 — feel layer: crosshair + aim + shot pipeline
----------------------------------------------------------------------

print(string.format("[%.2fs] == C0: feel layer ==", os.clock() - REAL_T0))
local crosshairGui = gui("WH_Crosshair")
check("crosshair gui built", crosshairGui ~= nil)
check("crosshair circle built", crosshairGui:FindFirstChild("Circle") ~= nil)
check("crosshair deny tag built", crosshairGui:FindFirstChild("DenyTag") ~= nil)
check("crosshair alpha tag built", crosshairGui:FindFirstChild("AlphaTag") ~= nil)

-- ADS: FOV tightens through Motion, restores the saved FOV on release
local camera = Mock.ClientCamera
CameraController.SetAiming(true)
Mock.run(0.3)
check("aim tightens the FOV", camera.FieldOfView == 40, tostring(camera.FieldOfView))
CameraController.SetAiming(false)
Mock.run(0.3)
check("aim release restores the FOV", camera.FieldOfView == 70, tostring(camera.FieldOfView))

-- shot pipeline: center-ray miss runs the cooldown + feedback path clean
InputController.Shoot()
Mock.run(0.2)
check("shot pipeline runs clean", true)

----------------------------------------------------------------------
-- SCENARIO C1 — ScreenGui layering + HUD structure
----------------------------------------------------------------------

print(string.format("[%.2fs] == C1: ScreenGui layering ==", os.clock() - REAL_T0))
check("HUD gui created", gui("WaveHuntHUD") ~= nil)
check("panels gui created", gui("WaveHuntPanels") ~= nil)
check("alerts gui created", gui("WaveHuntAlerts") ~= nil)
check("boot splash gui created", gui("WaveHuntBoot") ~= nil)
check("dock gui created", gui("WaveHuntDock") ~= nil)
check("notifications gui created", gui("WaveHuntNotifications") ~= nil)
check("codex gui created", gui("WaveHuntCodex") ~= nil)
check("quest gui created", gui("WaveHuntQuestUI") ~= nil)
check("tutorial gui created", gui("WaveHuntTutorial") ~= nil)

local hud = gui("WaveHuntHUD")
check("HUD status cluster built", top(hud, "StatusCluster") ~= nil)
check("HUD wave pill built", top(hud, "WavePill") ~= nil)
check("HUD golden pill built", top(hud, "GoldenPill") ~= nil)
check("HUD alpha health bar built", top(hud, "AlphaBar") ~= nil)
check("HUD weapon bar built", top(hud, "WeaponBar") ~= nil)
check("HUD weapon slots built", #(top(hud, "WeaponBar"):GetChildren()) >= 8)
check("HUD rebirth bar built", top(hud, "RebirthBar") ~= nil)
check("HUD carried banner built", top(hud, "CarriedBanner") ~= nil)
check("HUD vignette bands built", top(hud, "VignetteTop") ~= nil)

local dockGui = gui("WaveHuntDock")
local dockEntries = 0
for _, child in ipairs(top(dockGui, "Dock"):GetChildren()) do
        if tostring(child.Name):sub(1, 5) == "Dock_" then
                dockEntries += 1
        end
end
check("dock has 5 entries", dockEntries == 5, tostring(dockEntries))

----------------------------------------------------------------------
-- SCENARIO C2 — initial stats pull dismisses the boot splash
----------------------------------------------------------------------

print(string.format("[%.2fs] == C2: boot splash dismissal ==", os.clock() - REAL_T0))
-- BOOT_MIN (1.2 s) hold + Slow fade (0.5 s) + destroy margin (0.1 s): the
-- veil must still be present after the feel-layer checks (~0.8 s in) and
-- fully dismissed after this settle window.
Mock.run(2.2) -- initial RF_GetStats pull + min-display hold + dismiss animation

check("boot splash dismissed on first stats", gui("WaveHuntBoot") == nil, "boot gui still present")

local statusCluster = top(hud, "StatusCluster")
local cashLabel = statusCluster:FindFirstChild("Cash")
check("cash ticker rendered", cashLabel ~= nil)
check("cash text populated", cashLabel and #tostring(cashLabel.Text) > 0, tostring(cashLabel and cashLabel.Text))

----------------------------------------------------------------------
-- SCENARIO C3 — RE_StatsUpdated drives the HUD cluster
----------------------------------------------------------------------

print(string.format("[%.2fs] == C3: stats update ==", os.clock() - REAL_T0))
local statsRemote = Mock.Remotes:WaitForChild("RE_StatsUpdated")
statsRemote.OnClientEvent:Fire({
        Cash = 123456,
        Income = 420,
        Range = 250,
        Rebirths = 1,
        Carried = false,
        Wave = { Phase = "Idle", Type = "Prime", Countdown = 88 },
})
Mock.run(0.6) -- let the animated counter settle

check("cash ticker shows server cash", cashLabel ~= nil and tostring(cashLabel.Text) == "123K $", tostring(cashLabel and cashLabel.Text))
local incomeLabel = statusCluster:FindFirstChild("Income")
check("income line rendered", incomeLabel ~= nil and tostring(incomeLabel.Text) == "+420 $/s", tostring(incomeLabel and incomeLabel.Text))

-- zone plate (world anchor, bottom-right): derives the current zone from the
-- real Range vs Config.Zones thresholds (250 range = zone 2, Savane)
local zonePlate = top(hud, "ZonePlate")
check("zone plate built", zonePlate ~= nil)
local zoneName = zonePlate and zonePlate:FindFirstChild("ZoneName")
check("zone plate names the current zone", zoneName ~= nil and tostring(zoneName.Text):find("SAVANE") ~= nil, tostring(zoneName and zoneName.Text))
local zoneIndex = zonePlate and zonePlate:FindFirstChild("ZoneIndex")
check("zone plate carries the real index", zoneIndex ~= nil and tostring(zoneIndex.Text) == "Z2 / 6", tostring(zoneIndex and zoneIndex.Text))

----------------------------------------------------------------------
-- SCENARIO C4 — wave warning + sweep escalation + vignette
----------------------------------------------------------------------

print(string.format("[%.2fs] == C4: wave escalation ==", os.clock() - REAL_T0))
local waveRemote = Mock.Remotes:WaitForChild("RE_WaveUpdate")
local wavePill = top(hud, "WavePill")
local waveText = wavePill:FindFirstChild("Text")

waveRemote.OnClientEvent:Fire({ Phase = "Warning", Type = "Mega", Countdown = 5 })
Mock.run(0.1)
local waveCount = wavePill:FindFirstChild("Countdown")
check("warning text escalated", tostring(waveText.Text):find("MEGA") ~= nil and waveCount ~= nil and tostring(waveCount.Text):find("5") ~= nil, tostring(waveText.Text) .. " / " .. tostring(waveCount and waveCount.Text))

waveRemote.OnClientEvent:Fire({ Phase = "Sweep", Type = "Mega", Countdown = 0 })
Mock.run(0.1)
check("sweep phase colored", wavePill.BackgroundColor3 ~= nil)
local vignetteBand = top(hud, "VignetteTop")
check("danger vignette engaged", vignetteBand ~= nil and vignetteBand.BackgroundTransparency < 0.5, tostring(vignetteBand and vignetteBand.BackgroundTransparency))

waveRemote.OnClientEvent:Fire({ Phase = "Idle", Type = "Prime", Countdown = 100 })
Mock.run(0.8)
check("vignette released after sweep", vignetteBand.BackgroundTransparency > 0.9, tostring(vignetteBand.BackgroundTransparency))

----------------------------------------------------------------------
-- SCENARIO C5 — capture celebration card
----------------------------------------------------------------------

print(string.format("[%.2fs] == C5: capture card ==", os.clock() - REAL_T0))
local captureRemote = Mock.Remotes:WaitForChild("RE_CaptureResult")
captureRemote.OnClientEvent:Fire({
        Species = { Name = "Lapin Sprint", Rarity = "Rare", Value = 240 },
        SizeName = "Moyen",
        MaterialName = "Bois",
        Value = 240,
        OneIn = "1 in 45",
        Dice = { 2, 3 },
        Luck = 6,
        Pos = Mock.Vector3.new(0, 3, -50),
})
Mock.run(0.9) -- capture entrance + delayed value counter completes
local alerts = gui("WaveHuntAlerts")
local captureCard = top(alerts, "CaptureCard")
check("capture card visible", captureCard ~= nil and captureCard.Visible == true)
check("capture title carries species", captureCard:FindFirstChild("Title").Text:find("Lapin Sprint") ~= nil)
check("capture rarity chip colored", captureCard:FindFirstChild("RarityChip").Text == "RARE")
check("capture value shown", captureCard:FindFirstChild("Value").Text:find("240") ~= nil, captureCard:FindFirstChild("Value").Text)

-- the 3D world dice sequence spawns from the same capture payload
local clientFx = Mock.workspace:FindFirstChild("WH_ClientFX")
check("3D dice sequence spawned in world", clientFx ~= nil and #clientFx:GetChildren() >= 1)

----------------------------------------------------------------------
-- SCENARIO C6 — Golden Hour pill + alpha hero card + health bar
----------------------------------------------------------------------

print(string.format("[%.2fs] == C6: events + alpha ==", os.clock() - REAL_T0))
local eventRemote = Mock.Remotes:WaitForChild("RE_EventBanner")
eventRemote.OnClientEvent:Fire({ Kind = "GoldenHour", Phase = "Start", Duration = 90 })
Mock.run(0.2)
local goldenPill = top(hud, "GoldenPill")
check("golden hour pill visible", goldenPill.Visible == true)
check("golden hour countdown text", tostring(goldenPill:FindFirstChild("Text").Text):find("HEURE D'OR") ~= nil)

eventRemote.OnClientEvent:Fire({ Kind = "AlphaSpawn", Species = "Taureau Titan", Zone = 2 })
Mock.run(0.2)
local heroCard = top(alerts, "HeroCard")
check("alpha hero card visible", heroCard.Visible == true)
check("alpha hero title", heroCard:FindFirstChild("HeroTitle").Text == "ALPHA EN APPROCHE")

local shotRemote = Mock.Remotes:WaitForChild("RE_ShotResult")
shotRemote.OnClientEvent:Fire({ Ok = true, Alpha = { HP = 600, Max = 1000 } })
Mock.run(0.2)
local alphaBar = top(hud, "AlphaBar")
check("alpha health bar engaged", alphaBar.Visible == true)
check("alpha hp fill fraction", alphaBar:FindFirstChild("HPTrack"):FindFirstChild("HPFill").Size.X.Scale == 0.6, tostring(alphaBar:FindFirstChild("HPTrack"):FindFirstChild("HPFill").Size.X.Scale))

eventRemote.OnClientEvent:Fire({ Kind = "AlphaDown", By = "Alice", Species = "Taureau Titan" })
Mock.run(0.3)
check("alpha victory celebrated", heroCard:FindFirstChild("HeroTitle").Text == "ALPHA VAINCU !")

----------------------------------------------------------------------
-- SCENARIO C7 — quest payload drives the dock badge
----------------------------------------------------------------------

print(string.format("[%.2fs] == C7: quest badge ==", os.clock() - REAL_T0))
local questRemote = Mock.Remotes:WaitForChild("RE_QuestUpdated")
questRemote.OnClientEvent:Fire({
        Date = "2026-12-28",
        Quests = {
                { Id = "q1", Desc = "Tire 10 fois", Goal = 10, Progress = 10, Complete = true, Claimed = false, Reward = { Cash = 500 } },
                { Id = "q2", Desc = "Capture 3 lapins", Goal = 3, Progress = 1, Complete = false, Claimed = false, Reward = { Cash = 800 } },
                { Id = "q3", Desc = "Attrape 5 especes", Goal = 5, Progress = 2, Complete = false, Claimed = false, Reward = { Cash = 1200 } },
        },
        Achievements = {},
        Streak = { Count = 3, ClaimedToday = false, NextReward = 800 },
})
Mock.run(0.2)
local questDockButton = top(dockGui, "Dock"):FindFirstChild("Dock_Quests")
check("quest dock entry exists", questDockButton ~= nil)
check("claimable badge visible", questDockButton:FindFirstChild("Badge").Visible == true)

-- seed the full 3-daily state now; the card LAYOUT assertions run in C10
-- where the hub actually opens (pressKey is defined by then)

----------------------------------------------------------------------
-- SCENARIO C8 — panels open through the input pipeline (F/R/O keys)
----------------------------------------------------------------------

print(string.format("[%.2fs] == C8: panel toggles ==", os.clock() - REAL_T0))
local panelsGui = gui("WaveHuntPanels")
local UserInputService = Mock.UserInputService

local function pressKey(keyCode: any)
        UserInputService.InputBegan:Fire({ KeyCode = keyCode, UserInputType = nil }, false)
end

pressKey(Mock.Enum.KeyCode.F)
Mock.run(0.5)
local shopPanel = top(panelsGui, "ShopPanel")
check("shop panel opens on F", shopPanel.Visible == true)
check("shop panel has backdrop", panelsGui:FindFirstChild("Backdrop").Visible == true)
check("HUD cluster stands down behind a modal", hud.Enabled == false)

local shopCards = 0
for _, child in ipairs(shopPanel:FindFirstChild("Content"):GetChildren()) do
        if child.Name == "ShopCard" then
                shopCards += 1
        end
end
check("shop renders weapon cards", shopCards == #Config.Weapons, tostring(shopCards) .. " vs " .. tostring(#Config.Weapons))

pressKey(Mock.Enum.KeyCode.R)
Mock.run(0.5)
local ranchPanel = top(panelsGui, "RanchPanel")
check("ranch panel opens on R (shop closes)", ranchPanel.Visible == true and shopPanel.Visible == false)

pressKey(Mock.Enum.KeyCode.O)
Mock.run(0.5)
local settingsPanel = top(panelsGui, "SettingsPanel")
check("settings panel opens on O", settingsPanel.Visible == true)
check("settings has volume slider", settingsPanel:FindFirstChild("SliderRow") ~= nil)

pressKey(Mock.Enum.KeyCode.Escape)
Mock.run(0.5)
check("escape closes the active panel", settingsPanel.Visible == false)
check("HUD cluster returns when panels close", hud.Enabled == true)

----------------------------------------------------------------------
-- SCENARIO C9 — codex renders real bestiary data
----------------------------------------------------------------------

print(string.format("[%.2fs] == C9: codex ==", os.clock() - REAL_T0))
CodexUI.SetVisible(true)
Mock.run(0.5)
local codexGui = gui("WaveHuntCodex")
local codexPanel = top(codexGui, "CodexPanel")
check("codex panel visible", codexPanel.Visible == true)

local codexGrid = codexPanel:FindFirstChild("Grid")
local codexCards = 0
for _, child in ipairs(codexGrid:GetChildren()) do
        if child.Name == "CodexCard" then
                codexCards += 1
        end
end
check("codex renders all species cards", codexCards == #Config.Species, tostring(codexCards) .. " vs " .. tostring(#Config.Species))
check("codex stats line populated", #tostring(codexPanel:FindFirstChild("Stats").Text) > 0, tostring(codexPanel:FindFirstChild("Stats").Text))

-- zone filter: click the first zone chip -> only that zone's species remain
local firstZoneChip = codexPanel:FindFirstChild("Filters"):FindFirstChild("Filter_1")
firstZoneChip:FindFirstChild("Hit").MouseButton1Click:Fire()
Mock.run(0.2)
local zoneCards = 0
for _, child in ipairs(codexGrid:GetChildren()) do
        if child.Name == "CodexCard" then
                zoneCards += 1
        end
end
local expectedZone1 = 0
for _, species in ipairs(Config.Species) do
        if species.Zone == 1 then
                expectedZone1 += 1
        end
end
check("zone filter narrows the grid", zoneCards == expectedZone1, tostring(zoneCards) .. " vs " .. tostring(expectedZone1))

-- detail strip: click a card (undiscovered -> silhouette detail)
local anyCard = nil
for _, child in ipairs(codexGrid:GetChildren()) do
        if child.Name == "CodexCard" then
                anyCard = child
                break
        end
end
anyCard:FindFirstChild("Hit").MouseButton1Click:Fire()
Mock.run(0.2)
check("codex detail strip appears on card click", codexPanel:FindFirstChild("Detail").Visible == true)
check("codex detail shows base value", tostring(codexPanel:FindFirstChild("Detail"):FindFirstChild("DetailMeta").Text):find("Valeur de base") ~= nil)

CodexUI.SetVisible(false)
Mock.run(0.5)
check("codex closes cleanly", codexPanel.Visible == false)

----------------------------------------------------------------------
-- SCENARIO C10 — quest hub panel + notifications toast
----------------------------------------------------------------------

print(string.format("[%.2fs] == C10: quest hub + toasts ==", os.clock() - REAL_T0))
pressKey(Mock.Enum.KeyCode.Q)
Mock.run(0.5)
local questGui = gui("WaveHuntQuestUI")
local questPanel = top(questGui, "QuestPanel")
check("quest panel opens on Q", questPanel.Visible == true)
check("quest quest-card rendered", questPanel:FindFirstChild("QuestsPage"):FindFirstChild("QuestCard1") ~= nil)

-- Card factory honors explicit Position/Size (regression guard for the
-- "quest cards stacked at (0,0)" bug): three 112px rows on distinct offsets
local questPageCards = {}
for _, child in ipairs(questPanel:FindFirstChild("QuestsPage"):GetChildren()) do
        if string.sub(child.Name, 1, 9) == "QuestCard" then
                table.insert(questPageCards, child)
        end
end
check("quest hub renders 3 daily cards", #questPageCards == 3, tostring(#questPageCards))
local distinctRows = true
for i, a in ipairs(questPageCards) do
        for j, b in ipairs(questPageCards) do
                if i ~= j and a.Position.Y.Offset == b.Position.Y.Offset then
                        distinctRows = false
                end
        end
end
check("quest cards sit on distinct rows (no stacking)", distinctRows)
local firstCardHeight = questPageCards[1] and questPageCards[1].Size.Y.Offset or 0
check("quest cards honor caller Size (112px rows)", firstCardHeight == 112, tostring(firstCardHeight))
check("quest card rows spaced 120px", #questPageCards == 3
        and questPageCards[2].Position.Y.Offset - questPageCards[1].Position.Y.Offset == 120,
        questPageCards[2] and tostring(questPageCards[2].Position.Y.Offset) or "nil")

-- cross-family exclusivity: opening quests closes an open shop-family panel
pressKey(Mock.Enum.KeyCode.F)
Mock.run(0.4)
check("shop reopens via F", top(panelsGui, "ShopPanel").Visible == true)
pressKey(Mock.Enum.KeyCode.Q)
Mock.run(0.4)
check("opening quests closes the shop panel", top(panelsGui, "ShopPanel").Visible == false)

Notifications.Show("Recompense recuperee : +500 $", "success")
Mock.run(0.2)
local notifGui = gui("WaveHuntNotifications")
-- while a modal owns the screen the toast pauses in the queue (never overlaps)
check("toast queues behind the open quest hub", top(notifGui, "List"):FindFirstChild("Toast_1") == nil)

pressKey(Mock.Enum.KeyCode.Q) -- close the quest hub -> the queue drains
Mock.run(0.5)
check("toast drains when panels close", top(notifGui, "List"):FindFirstChild("Toast_1") ~= nil)

----------------------------------------------------------------------
-- SCENARIO C11 — tutorial card + confirm dialog
----------------------------------------------------------------------

print(string.format("[%.2fs] == C11: tutorial + confirm ==", os.clock() - REAL_T0))
local tutorialRemote = Mock.Remotes:WaitForChild("RE_TutorialStep")
tutorialRemote.OnClientEvent:Fire({ Index = 1, StepId = "shoot", Title = "ETAPE 1", Desc = "Tire sur un animal sauvage", Done = false })
Mock.run(0.3)
local tutorialGui = gui("WaveHuntTutorial")
check("tutorial card visible", top(tutorialGui, "Card").Visible == true)

UIController.ShowConfirmDialog({ Title = "TOUT VENDRE", Message = "Vendre tout ?", OnConfirm = function() end })
Mock.run(0.2)
check("confirm dialog visible", top(panelsGui, "ConfirmDialog").Visible == true)

----------------------------------------------------------------------
-- FINAL — zero runtime errors across the whole client boot + interactions
----------------------------------------------------------------------

Mock.run(2)
print(string.format("[%.2fs] == final sweep ==", os.clock() - REAL_T0))
check("zero client runtime errors", #Mock.runtimeErrors == 0, table.concat(Mock.runtimeErrors, " | "))

print(string.format("\nRESULT: %d pass / %d fail", results.pass, results.fail))
if results.fail > 0 or #Mock.runtimeErrors > 0 then
        print("CLIENT HARNESS FAILED")
        return 1
end
print("CLIENT HARNESS PASSED — client UI controllers verified end to end against the real server")
return 0
