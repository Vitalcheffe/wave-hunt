--!strict
-- WAVE HUNT — Notifications v2: the toast system (bottom-center stack).
--
-- Rebuilt for the visual-excellence wave:
--   - every toast carries an icon glyph (success check / error warn / info /
--     reward coin) + a colored identity rail — identity without tinting the
--     whole surface, so TEXT IS ALWAYS LIGHT-ON-DARK (v1 rendered reward and
--     warning toasts with dark text on the dark surface: invisible)
--   - queue capped at DesignTokens.Metrics.Toast.MaxVisible (3); overflow
--     retires the oldest instead of stacking into panel footers
--   - Motion-driven slide-in, hold, slide-out; interrupted safely
--   - server RE_Notify toasts + local Notifications.Show share one pipeline
--
-- API:
--   Notifications.Init(services)
--   Notifications.Show(text, kind?, opts?)   -- opts = { Duration, Title }
--   Notifications.SetReservedBottom(y?)      -- raise the stack above a band
--     (e.g. the tutorial card) by y px from the viewport bottom
--   Notifications.SetPanelBottom(y?)        -- while a modal is open: toasts
--     either squeeze below the panel or queue until it closes (never overlap)

local Players = game:GetService("Players")

local Modules = script.Parent
local DesignTokens = require(Modules:WaitForChild("DesignTokens"))
local Motion = require(Modules:WaitForChild("Motion"))
local UIComponents = require(Modules:WaitForChild("UIComponents"))
local Icons = require(Modules:WaitForChild("Icons"))
local Responsive = require(Modules:WaitForChild("Responsive"))

local D = DesignTokens
local player = Players.LocalPlayer

local Notifications = {}

local Services: { [string]: any } = {}
local gui: ScreenGui? = nil
local list: Frame? = nil
local liveToasts: { { Root: Frame, Token: number } } = {}
local toastSeq = 0
local reservedBottom: number? = nil
local panelBottomY: number? = nil
local paused = false
local queue: { { text: string, kind: string, opts: { [string]: any } } } = {}
local QUEUE_MAX = 4

local LIFETIME = 3.4

local mk = (function()
        local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
        local Util = require(Shared:WaitForChild("Util"))
        return Util.Make
end)()

local function label(props: { [string]: any }): TextLabel
        return mk("TextLabel", props) :: TextLabel
end

-- kind -> { Icon glyph, Color } — the RAIL and ICON carry the identity; the
-- text tone stays light for every kind (contrast guaranteed on Surface1)
local KINDS: { [string]: { Icon: string, Color: Color3 } } = {
        success = { Icon = "check", Color = D.Color.Success },
        error = { Icon = "warn", Color = D.Color.Danger },
        danger = { Icon = "warn", Color = D.Color.Danger },
        info = { Icon = "info", Color = D.Color.Info },
        warning = { Icon = "warn", Color = D.Color.Warning },
        reward = { Icon = "coin", Color = D.Color.Accent },
}

local function toastColor(kind: string): { Icon: string, Color: Color3 }
        local entry = KINDS[kind]
        if entry ~= nil then
                return entry
        end
        return KINDS.info
end

--------------------------------------------------------------------
-- Init
--------------------------------------------------------------------

function Notifications.Init(services: { [string]: any })
        if gui ~= nil then
                return
        end
        Services = services
        local screenGui = mk("ScreenGui", {
                Name = "WaveHuntNotifications",
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                DisplayOrder = D.Layer.Notifications,
                Parent = player:WaitForChild("PlayerGui"),
        }) :: ScreenGui
        gui = screenGui
        Responsive.Apply(screenGui)

        list = mk("Frame", {
                Name = "List",
                AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                ClipsDescendants = false,
                Parent = screenGui,
        }) :: Frame
        -- anchor-true mount: the toast lane owns the band above the weapon bar
        -- at every viewport; the stack grows upward from its bottom anchor
        Responsive.Mount(screenGui, list, { 0.5, 0, 1, -96 },
                { 0, D.Metrics.Toast.Width, 0, 0 }, Vector2.new(0.5, 1))
        mk("UIListLayout", {
                Padding = UDim.new(0, D.Space.S),
                SortOrder = Enum.SortOrder.LayoutOrder,
                HorizontalAlignment = Enum.HorizontalAlignment.Center,
                Parent = list,
        })

        -- server push toasts
        local remotes = game:GetService("ReplicatedStorage"):WaitForChild("Remotes")
        local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
        local Config = require(Shared:WaitForChild("Config"))
        local notifyRemote = remotes:WaitForChild(Config.Remotes.RE_Notify, 20)
        if notifyRemote ~= nil then
                (notifyRemote :: RemoteEvent).OnClientEvent:Connect(function(payload: any)
                        if type(payload) ~= "table" then
                                return
                        end
                        Notifications.Show(tostring(payload.Text or ""), tostring(payload.Kind or "info"))
                end)
        end
end

--------------------------------------------------------------------
-- Reserved band + modal-aware stacking
--------------------------------------------------------------------

-- Raise the stack above a persistent band (e.g. the tutorial card).
-- y is a DESKTOP-px budget: converted with the responsive scale so the
-- reservation matches the scaled band at every viewport.
function Notifications.SetReservedBottom(y: number?)
        reservedBottom = y
        if list ~= nil and gui ~= nil then
                local bottom = math.max(y or 96, 96)
                local wrapper = Responsive.MountOf(list)
                if wrapper ~= nil then
                        local s = Responsive.Scale()
                        wrapper.Position = UDim2.new(0.5, 0, 1, -bottom * s)
                else
                        list.Position = UDim2.new(0.5, 0, 1, -bottom)
                end
        end
end

-- While a modal panel is open: toasts never overlap it — they queue and
-- drain the moment the panel closes. A visible stack is retired gracefully.
function Notifications.SetPanelBottom(y: number?)
        panelBottomY = y
        local shouldPause = y ~= nil
        if shouldPause ~= paused then
                paused = shouldPause
                if paused then
                        -- retire the visible stack quietly (they dim under the
                        -- backdrop anyway; removing avoids any overlap)
                        for _, item in ipairs(liveToasts) do
                                Motion.Play(item.Root, { BackgroundTransparency = 1 }, "Fade", "Retire")
                                task.delay(0.2, function()
                                        item.Root:Destroy()
                                end)
                        end
                        liveToasts = {}
                else
                        -- drain the queued toasts in arrival order
                        local pending = queue
                        queue = {}
                        for _, item in ipairs(pending) do
                                Notifications.Show(item.text, item.kind, item.opts)
                        end
                end
        end
end

--------------------------------------------------------------------
-- Show
--------------------------------------------------------------------

function Notifications.Show(text: string, kind: string?, opts: { [string]: any }?)
        if gui == nil or list == nil then
                return
        end
        local clean = text:gsub("%s+", " ")
        if #clean == 0 then
                return
        end
        -- paused (a modal owns the screen): queue instead of overlapping it
        if paused then
                if #queue >= QUEUE_MAX then
                        table.remove(queue, 1)
                end
                table.insert(queue, { text = clean, kind = kind or "info", opts = opts })
                return
        end
        local style = toastColor(kind or "info")
        local duration = (opts and opts.Duration) or LIFETIME

        -- cap visible toasts: retire the oldest when over budget
        while #liveToasts >= D.Metrics.Toast.MaxVisible do
                local oldest = table.remove(liveToasts, 1)
                if oldest ~= nil then
                        Motion.Play(oldest.Root, { BackgroundTransparency = 1 }, "Fade", "Retire")
                        task.delay(0.18, function()
                                oldest.Root:Destroy()
                        end)
                end
        end

        toastSeq += 1
        local token = toastSeq

        local toast = mk("Frame", {
                Name = "Toast_" .. tostring(token),
                Size = UDim2.new(1, 0, 0, D.Metrics.Toast.Height),
                BackgroundColor3 = D.Color.Surface1,
                BackgroundTransparency = 0.06,
                BorderSizePixel = 0,
                ZIndex = 2,
                Parent = list,
        }) :: Frame
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = toast })
        mk("UIStroke", {
                Color = style.Color,
                Thickness = D.Stroke.Standard,
                Transparency = 0.4,
                Parent = toast,
        })
        -- identity rail (left edge, kind color)
        local rail = mk("Frame", {
                Name = "Rail",
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, D.Space.XS, 0.5, 0),
                Size = UDim2.new(0, 3, 1, -8),
                BackgroundColor3 = style.Color,
                BorderSizePixel = 0,
                ZIndex = 3,
                Parent = toast,
        }) :: Frame
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.S), Parent = rail })
        -- kind glyph next to the rail
        local icon = Icons.Create(style.Icon, {
                Name = "ToastIcon",
                Parent = toast,
                Position = UDim2.new(0, D.Space.M, 0.5, 0),
                AnchorPoint = Vector2.new(0, 0.5),
                Size = 14,
                Color = style.Color,
                ZIndex = 3,
        })

        local textLabel = label({
                Name = "Text",
                Size = UDim2.new(1, -(D.Space.M * 2 + 26), 1, 0),
                Position = UDim2.new(0, D.Space.M + 22, 0, 0),
                BackgroundTransparency = 1,
                Text = clean,
                TextColor3 = D.Color.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 3,
                Parent = toast,
        })
        UIComponents.ApplyFont(textLabel, "Subhead")

        local entry = { Root = toast, Token = token }
        table.insert(liveToasts, entry)

        -- entrance: fade + settle (staggered feel via the layout pad)
        toast.BackgroundTransparency = 1
        textLabel.TextTransparency = 1
        rail.BackgroundTransparency = 1
        Motion.Play(toast, { BackgroundTransparency = 0.06 }, "Enter", "ToastIn")
        Motion.Play(textLabel, { TextTransparency = 0 }, "Enter", "ToastIn")
        Motion.Play(rail, { BackgroundTransparency = 0 }, "Fade", "ToastIn")
        if icon ~= nil then
                for _, child in ipairs((icon :: Instance):GetChildren()) do
                        if child:IsA("GuiObject") then
                                (child :: GuiObject).BackgroundTransparency = 1
                                Motion.Play(child :: GuiObject, { BackgroundTransparency = 0 }, "Fade", "ToastIn")
                        end
                end
        end
        if Services.SoundController then
                Services.SoundController.Play("Click", 1.15, 0.5)
        end

        -- auto-retire after LIFETIME (token-guarded so a recycle never kills a new toast)
        task.delay(duration, function()
                if toast.Parent == nil then
                        return
                end
                local current = nil
                for _, item in ipairs(liveToasts) do
                        if item.Token == token then
                                current = item
                                break
                        end
                end
                if current ~= nil then
                        for index, item in ipairs(liveToasts) do
                                if item.Token == token then
                                        table.remove(liveToasts, index)
                                        break
                                end
                        end
                end
                Motion.Play(toast, { BackgroundTransparency = 1 }, "Exit", "ToastOut")
                Motion.Play(textLabel, { TextTransparency = 1 }, "Exit", "ToastOut")
                Motion.Play(rail, { BackgroundTransparency = 1 }, "Exit", "ToastOut")
                if icon ~= nil then
                        for _, child in ipairs((icon :: Instance):GetChildren()) do
                                if child:IsA("GuiObject") then
                                        Motion.Play(child :: GuiObject, { BackgroundTransparency = 1 }, "Exit", "ToastOut")
                                end
                        end
                end
                task.delay(0.25, function()
                        toast:Destroy()
                end)
        end)
end

return Notifications
