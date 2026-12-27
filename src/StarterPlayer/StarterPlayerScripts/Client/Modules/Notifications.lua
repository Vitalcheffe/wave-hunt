--!strict
-- WAVE HUNT — Notifications: stacked toasts, bottom-center. Kinds:
-- info (neutral), success (green), error (red).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local Notifications = {}

local Services: { [string]: any } = {}

local gui: ScreenGui
local list: Frame

local LIFETIME = 3

local function kindColor(kind: string): Color3
        if kind == "success" then
                return Config.Theme.Success
        elseif kind == "error" then
                return Config.Theme.Danger
        end
        return Config.Theme.PrimaryDark
end

function Notifications.Show(text: string, kind: string)
        if not list then
                return
        end
        local toast = Util.Make("TextLabel", {
                Name = "Toast",
                Size = UDim2.new(1, -12, 0, 34),
                BackgroundColor3 = kindColor(kind),
                Text = text,
                TextColor3 = Config.Theme.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                TextWrapped = false,
                Parent = list,
        }) :: TextLabel
        Util.Make("UICorner", { CornerRadius = UDim.new(0, 8), Parent = toast })
        -- slide in
        toast.Position = UDim2.new(0, 0, 0, 10)
        local tweenInfo = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        local tween = TweenService:Create(toast, tweenInfo, { Position = UDim2.new(0, 0, 0, 0) })
        tween:Play()
        task.delay(LIFETIME, function()
                if toast.Parent then
                        local fade = TweenService:Create(
                                toast,
                                TweenInfo.new(0.3),
                                { BackgroundTransparency = 1, TextTransparency = 1 }
                        )
                        fade:Play()
                        fade.Completed:Wait()
                        toast:Destroy()
                end
        end)
end

function Notifications.Init(services: { [string]: any })
        Services = services
        local player = Players.LocalPlayer
        gui = Util.Make("ScreenGui", {
                Name = "WaveHuntNotifications",
                ResetOnSpawn = false,
                Parent = player:WaitForChild("PlayerGui"),
        })
        list = Util.Make("Frame", {
                Name = "List",
                AnchorPoint = Vector2.new(0.5, 1),
                Position = UDim2.new(0.5, 0, 1, -90),
                Size = UDim2.new(0, 460, 0, 200),
                BackgroundTransparency = 1,
                Parent = gui,
        })
        Util.Make("UIListLayout", {
                Padding = UDim.new(0, 6),
                SortOrder = Enum.SortOrder.LayoutOrder,
                Parent = list,
        })
        Services.RemoteService.Event(Config.Remotes.RE_Notify).OnClientEvent:Connect(function(payload)
                if type(payload) == "table" then
                        Notifications.Show(tostring(payload.Text or ""), tostring(payload.Kind or "info"))
                end
        end)
end

return Notifications
