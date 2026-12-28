--!strict
--[[
        WAVE HUNT — InputController: complete shooting pipeline.
        - Registers through UIController.SetShootHandler (Mouse1 is already
          wired there, GameProcessed input is already filtered by UIController,
          so no shot ever fires while a panel swallows the click).
        - Shoot(): raycast from the CENTER of the screen (ViewportPointToRay on
          the viewport center), identical on PC and mobile. Excludes the local
          character + the camera.
            - model with attribute Kind "Animal"/"Mystery" ->
              RE_Fire { TargetKind, TargetId, Distance }
            - model named "TrainingDummy" -> RE_Fire Dummy
            - anything else -> light miss feedback (small impact puff through
              the shot listener)
        - Client cooldown gate per weapon: the last known weapon id is kept
          from RE_StatsUpdated payload.CurrentWeapon (type-guarded, the stats
          payload does not always carry it) and seeded/refreshed from
          RF_GetRanchState on a light poll. Window =
          Config.Weapons[id].Cooldown + 0.02 margin. No spam.
        - Mobile: ContextActionService touch button "TIR" (high priority,
          conservative spot above the jump button). The default thumbstick is
          never touched.
        - Every local shot is forwarded to the registered shot listener
          (CrosshairFX) for tracers, impact puffs and sounds.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local UIController = require(script.Parent:WaitForChild("UIController"))

local InputController = {}

local Services: { [string]: any } = {}

local player = Players.LocalPlayer

export type ShotInfo = {
        Kind: "Target" | "Dummy" | "Miss",
        Impact: Vector3?,
}

local COOLDOWN_MARGIN = 0.02
local RAY_LENGTH = 1000
local WEAPON_POLL_INTERVAL = 3

local shotListener: ((ShotInfo) -> ())? = nil
local currentWeaponId = 1
local lastShotAt = 0
local started = false
local weaponPollRunning = false

--------------------------------------------------------------------
-- Cooldown gate (client-side mirror of the per-weapon server window)
--------------------------------------------------------------------

local function cooldownWindow(): number
        local base = Config.Game.FireThrottle
        local weapon = Config.Weapons[currentWeaponId]
        if weapon and weapon.Cooldown then
                base = weapon.Cooldown
        end
        return base + COOLDOWN_MARGIN
end

local function trackWeaponId(weaponId: number)
        if Config.Weapons[weaponId] then
                currentWeaponId = weaponId
        end
end

local function refreshWeaponId()
        if not Services.RemoteService then
                return
        end
        local rf = Services.RemoteService.Function(Config.Remotes.RF_GetRanchState)
        local ok, ranchState = pcall(function()
                return rf:InvokeServer()
        end)
        if ok and type(ranchState) == "table" then
                local wid = ranchState.CurrentWeapon
                if type(wid) == "number" then
                        trackWeaponId(wid)
                end
        end
end

local function weaponPollLoop()
        while weaponPollRunning do
                task.wait(WEAPON_POLL_INTERVAL)
                if weaponPollRunning then
                        refreshWeaponId()
                end
        end
end

--------------------------------------------------------------------
-- Shot dispatch
--------------------------------------------------------------------

local function emitShot(info: ShotInfo)
        local listener = shotListener
        if listener then
                listener(info)
        end
end

local function centerRayParams(): RaycastParams
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        local exclude: { Instance } = {}
        local character = player.Character
        if character then
                table.insert(exclude, character)
        end
        local camera = workspace.CurrentCamera
        if camera then
                table.insert(exclude, camera)
        end
        -- FilterDescendantsInstances (classic, writable): the newer Exclude
        -- property is READ-ONLY and errors when assigned
        params.FilterDescendantsInstances = exclude
        return params
end

-- PC and mobile share this exact pipeline: ray from the screen center.
-- Cooldown is stamped only AFTER the camera check so a nil-camera edge
-- case never eats the player's next shot window.
function InputController.Shoot()
        local camera = workspace.CurrentCamera
        if not camera then
                return
        end
        local now = os.clock()
        if now - lastShotAt < cooldownWindow() then
                return
        end
        lastShotAt = now

        local viewport = camera.ViewportSize
        local ray = camera:ViewportPointToRay(viewport.X / 2, viewport.Y / 2)
        local result = workspace:Raycast(ray.Origin, ray.Direction * RAY_LENGTH, centerRayParams())
        if not result then
                -- sky shot: trigger feedback only (the listener plays the cue)
                emitShot({ Kind = "Miss", Impact = nil })
                return
        end

        local distance = (result.Position - camera.CFrame.Position).Magnitude
        local model = result.Instance:FindFirstAncestorOfClass("Model")
        local kind: any = nil
        if model then
                kind = model:GetAttribute("Kind")
        end

        if model then
                if kind == "Animal" or kind == "Mystery" then
                        local id = model:GetAttribute("AnimalId")
                        if id then
                                Services.RemoteService.Event(Config.Remotes.RE_Fire):FireServer({
                                        TargetKind = kind,
                                        TargetId = id,
                                        Distance = distance,
                                })
                                emitShot({ Kind = "Target", Impact = result.Position })
                                return
                        end
                elseif model.Name == "TrainingDummy" then
                        Services.RemoteService.Event(Config.Remotes.RE_Fire):FireServer({
                                TargetKind = "Dummy",
                                TargetId = 0,
                                Distance = 0,
                        })
                        emitShot({ Kind = "Dummy", Impact = result.Position })
                        return
                end
        end

        -- shot in the void: light feedback only (small puff on the hit point)
        emitShot({ Kind = "Miss", Impact = result.Position })
end

function InputController.SetShotListener(fn: ((ShotInfo) -> ())?)
        shotListener = fn
end

--------------------------------------------------------------------
-- Mobile trigger (touch button only; default thumbstick untouched)
--------------------------------------------------------------------

local function onShootAction(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
        if inputState == Enum.UserInputState.Begin then
                InputController.Shoot()
        end
        return Enum.ContextActionResult.Pass
end

--------------------------------------------------------------------
-- Init / Start (same Services-table pattern as the other client modules)
--------------------------------------------------------------------

function InputController.Init(services: { [string]: any })
        Services = services
end

function InputController.Start()
        if started then
                return
        end
        started = true

        -- replaces the default mouse-aim shoot inside UIController
        UIController.SetShootHandler(InputController.Shoot)

        if Services.RemoteService then
                Services.RemoteService.Event(Config.Remotes.RE_StatsUpdated).OnClientEvent:Connect(function(payload)
                        if type(payload) ~= "table" then
                                return
                        end
                        local wid = payload.CurrentWeapon
                        if type(wid) == "number" then
                                trackWeaponId(wid)
                        end
                end)
                refreshWeaponId()
                weaponPollRunning = true
                task.spawn(weaponPollLoop)
        end

        -- mobile trigger button: conservative spot above the jump button
        if UserInputService.TouchEnabled then
                local wantsButton = not UserInputService.MouseEnabled
                -- BindActionAtPriority: ContextActionService has NO SetPriority
                -- (found via luau-lsp analyze with Roblox global types)
                ContextActionService:BindActionAtPriority(
                        "WH_Shoot",
                        onShootAction,
                        wantsButton,
                        Enum.ContextActionPriority.High.Value
                )
                if wantsButton then
                        ContextActionService:SetTitle("WH_Shoot", "TIR")
                        ContextActionService:SetPosition("WH_Shoot", UDim2.new(1, -90, 1, -240))
                end
        end
end

function InputController.Stop()
        weaponPollRunning = false
end

return InputController
