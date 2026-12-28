--!strict
--[[
        WAVE HUNT — CameraController: aim-down-sights layer.
        - Base mode: the stock Roblox camera is never broken. CameraType is
          NOT touched at any point (the shoulder offset works in the default
          first/third person pipeline).
        - Aim (RMB hold on PC, "VISEE" hold button on mobile):
            FOV 70 -> 40 (TweenService, ~0.18 s),
            Humanoid.CameraOffset = right-shoulder offset (2.2, 0.6, 0),
            UserInputService.MouseDeltaSensitivity = 0.55.
          Everything restores on release, on death and on respawn
          (CharacterAdded + Humanoid.Died).
        - CameraController.Kick(): small recoil FOV pulse (40 -> 42 -> 40)
          while aiming. CrosshairFX calls it on successful shots.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local CameraController = {}

local Services: { [string]: any } = {}

local player = Players.LocalPlayer

local AIM_FOV = 40
local AIM_KICK_FOV = 42
local AIM_TWEAK_TIME = 0.18
local AIM_SENSITIVITY = 0.55
local AIM_OFFSET = Vector3.new(2.2, 0.6, 0)
local KICK_OUT_TIME = 0.05
local KICK_BACK_TIME = 0.1

local aiming = false
local preAimFov = 70
-- saved user state: restoring aim release must not clobber the player's own
-- mouse sensitivity or a pre-existing CameraOffset
local preAimSensitivity: number? = nil
local preAimOffset: Vector3? = nil
local fovTween: Tween? = nil
local humanoidConn: RBXScriptConnection? = nil
local started = false

--------------------------------------------------------------------
-- FOV helpers
--------------------------------------------------------------------

local function currentHumanoid(): Humanoid?
        local character = player.Character
        if not character then
                return nil
        end
        return character:FindFirstChildOfClass("Humanoid")
end

local function cancelFovTween()
        if fovTween then
                fovTween:Cancel()
                fovTween = nil
        end
end

local function tweenFov(target: number, seconds: number)
        local camera = workspace.CurrentCamera
        if not camera then
                return
        end
        cancelFovTween()
        fovTween = TweenService:Create(
                camera,
                TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                { FieldOfView = target }
        )
        fovTween:Play()
end

--------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------

function CameraController.IsAiming(): boolean
        return aiming
end

function CameraController.SetAiming(on: boolean)
        if aiming == on then
                return
        end
        aiming = on
        if on then
                local camera = workspace.CurrentCamera
                if camera then
                        preAimFov = camera.FieldOfView
                end
                tweenFov(AIM_FOV, AIM_TWEAK_TIME)
                preAimSensitivity = UserInputService.MouseDeltaSensitivity
                UserInputService.MouseDeltaSensitivity = AIM_SENSITIVITY
                local humanoid = currentHumanoid()
                if humanoid then
                        preAimOffset = humanoid.CameraOffset
                        humanoid.CameraOffset = AIM_OFFSET
                end
        else
                tweenFov(preAimFov, AIM_TWEAK_TIME)
                if preAimSensitivity ~= nil then
                        UserInputService.MouseDeltaSensitivity = preAimSensitivity
                        preAimSensitivity = nil
                end
                local humanoid = currentHumanoid()
                if humanoid then
                        if preAimOffset ~= nil then
                                humanoid.CameraOffset = preAimOffset
                                preAimOffset = nil
                        else
                                humanoid.CameraOffset = Vector3.zero
                        end
                end
        end
end

-- Recoil pulse while aiming (40 -> 42 -> 40). No-op outside aim mode so the
-- base FOV is never perturbed.
function CameraController.Kick()
        if not aiming then
                return
        end
        tweenFov(AIM_KICK_FOV, KICK_OUT_TIME)
        task.delay(KICK_OUT_TIME, function()
                if aiming then
                        tweenFov(AIM_FOV, KICK_BACK_TIME)
                end
        end)
end

--------------------------------------------------------------------
-- Character lifecycle (restore on death / respawn)
--------------------------------------------------------------------

local function bindCharacter(character: Model)
        if humanoidConn then
                humanoidConn:Disconnect()
                humanoidConn = nil
        end
        local humanoid = character:WaitForChild("Humanoid", 5)
        if not humanoid then
                return
        end
        humanoidConn = (humanoid :: Humanoid).Died:Connect(function()
                CameraController.SetAiming(false)
        end)
end

--------------------------------------------------------------------
-- Input (PC RMB + mobile hold button, same pipeline)
--------------------------------------------------------------------

local function onAimAction(_actionName: string, inputState: Enum.UserInputState, _inputObject: InputObject): Enum.ContextActionResult
        if inputState == Enum.UserInputState.Begin then
                CameraController.SetAiming(true)
        elseif inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
                CameraController.SetAiming(false)
        end
        return Enum.ContextActionResult.Pass
end

--------------------------------------------------------------------
-- Init / Start
--------------------------------------------------------------------

function CameraController.Init(services: { [string]: any })
        Services = services
end

function CameraController.Start()
        if started then
                return
        end
        started = true

        -- PC: RMB hold = aim. Begin respects GameProcessed (UI clicks);
        -- End always releases, even over a panel.
        UserInputService.InputBegan:Connect(function(input, processed)
                if processed then
                        return
                end
                if input.UserInputType == Enum.UserInputType.MouseButton2 then
                        CameraController.SetAiming(true)
                end
        end)
        UserInputService.InputEnded:Connect(function(input, _processed)
                if input.UserInputType == Enum.UserInputType.MouseButton2 then
                        CameraController.SetAiming(false)
                end
        end)

        -- death / respawn restore
        player.CharacterAdded:Connect(function(character)
                CameraController.SetAiming(false)
                bindCharacter(character)
        end)
        local existing = player.Character
        if existing then
                bindCharacter(existing)
        end

        -- Mobile: optional hold button (same pipeline as RMB)
        if UserInputService.TouchEnabled then
                local wantsButton = not UserInputService.MouseEnabled
                -- BindActionAtPriority: ContextActionService has NO SetPriority
                -- (found via luau-lsp analyze with Roblox global types)
                ContextActionService:BindActionAtPriority(
                        "WH_Aim",
                        onAimAction,
                        wantsButton,
                        Enum.ContextActionPriority.High.Value
                )
                if wantsButton then
                        ContextActionService:SetTitle("WH_Aim", "VISEE")
                        ContextActionService:SetPosition("WH_Aim", UDim2.new(1, -180, 1, -240))
                end
        end
end

return CameraController
