--!strict
-- WAVE HUNT — Dock: the single top-right HUD navigation stack.
--
-- Every menu entry point (BOUTIQUE, RANCH, QUETES, CODEX, OPTIONS) is
-- registered here instead of each module building its own floating button.
-- Fixes the old 6px overlap between the quetes/codex buttons and gives the
-- HUD one coherent control column with:
--   - consistent styling (UIComponents.Button + DesignTokens)
--   - keyboard hint chips (F / R / Q / C / O)
--   - notification badges (claimable quests)
--   - press feedback + click sound + open-state tint
--
-- API:
--   Dock.Init(services)          -- build the ScreenGui (flushes queued defs)
--   Dock.Register(def)           -- def = {Key, Label, Hotkey?, OnToggle, Order?, Accent?}
--                                 -> returns { SetBadge(count:number), SetVisible(b), Button }
--   Dock.SetOpen(key, isOpen)    -- reflect the open state of a panel (tint)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Modules = script.Parent
local DesignTokens = require(Modules:WaitForChild("DesignTokens"))
local Motion = require(Modules:WaitForChild("Motion"))
local UIComponents = require(Modules:WaitForChild("UIComponents"))
local Icons = require(Modules:WaitForChild("Icons"))
local Responsive = require(Modules:WaitForChild("Responsive"))

local D = DesignTokens
local player = Players.LocalPlayer

local Dock = {}

local Services: { [string]: any } = {}
local gui: ScreenGui? = nil
local listFrame: Frame? = nil
local entries: { [string]: { [string]: any } } = {}
local pending: { DockDef } = {}

local mk = (function()
        local Shared = ReplicatedStorage:WaitForChild("Shared")
        local Util = require(Shared:WaitForChild("Util"))
        return Util.Make
end)()

local function label(props: { [string]: any }): TextLabel
        return mk("TextLabel", props) :: TextLabel
end

export type DockDef = {
        Key: string,
        Label: string,
        Hotkey: string?,
        OnToggle: () -> (),
        Order: number?,
        Accent: Color3?,
        Icon: string?,
}

export type DockEntry = {
        SetBadge: (number) -> (),
        SetVisible: (boolean) -> (),
        Button: TextButton,
}

function Dock.Init(services: { [string]: any })
        if gui ~= nil then
                return
        end
        Services = services
        local screenGui = mk("ScreenGui", {
                Name = "WaveHuntDock",
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                DisplayOrder = D.Layer.Panel, -- above raw HUD, under panels
                Parent = player:WaitForChild("PlayerGui"),
        }) :: ScreenGui
        gui = screenGui
        Responsive.Apply(screenGui)

        local holder = mk("Frame", {
                Name = "Dock",
                AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                Parent = screenGui,
        }) :: Frame
        -- anchor-true mount: the nav rail hugs the top-right corner at every
        -- viewport (no UIScale drift); buttons stack downward via AutomaticSize
        Responsive.Mount(screenGui, holder, { 1, -D.Space.M, 0, D.Space.M },
                { 0, D.Metrics.Dock.ButtonWidth, 0, 0 }, Vector2.new(1, 0))
        listFrame = holder

        mk("UIListLayout", {
                Padding = UDim.new(0, D.Space.S + 2),
                SortOrder = Enum.SortOrder.LayoutOrder,
                HorizontalAlignment = Enum.HorizontalAlignment.Right,
                Parent = holder,
        })

        -- flush defs queued before Init
        local queued = pending
        pending = {}
        for _, def in ipairs(queued) do
                Dock.Register(def)
        end
end

function Dock.Register(def: DockDef): DockEntry
        if gui == nil or listFrame == nil then
                table.insert(pending, def)
                return {
                        SetBadge = function(_count: number) end,
                        SetVisible = function(_value: boolean) end,
                        Button = mk("TextButton", { Text = "" }) :: TextButton, -- inert stub
                }
        end

        local accent = def.Accent or D.Color.Accent
        local order = def.Order or 10
        local touch = Responsive.IsTouch()
        local btnHeight = touch and D.Metrics.Dock.ButtonHeightTouch or D.Metrics.Dock.ButtonHeight

        local btn = UIComponents.Button({
                Name = "Dock_" .. def.Key,
                Size = UDim2.new(0, D.Metrics.Dock.ButtonWidth, 0, btnHeight),
                Text = "",
                Variant = "Secondary",
                Z = 2,
                LayoutOrder = order,
                Parent = listFrame :: Frame,
        }) :: TextButton

        -- left accent rail keyed to the entry identity
        mk("Frame", {
                Name = "Rail",
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 0, 0.5, 0),
                Size = UDim2.new(0, 3, 1, -8),
                BackgroundColor3 = accent,
                BorderSizePixel = 0,
                ZIndex = 3,
                Parent = btn,
        })

        -- entry glyph: the icon carries the identity, colorized by accent
        local iconPad = 12
        if def.Icon ~= nil then
                Icons.Create(def.Icon, {
                        Name = "EntryIcon",
                        Parent = btn,
                        Position = UDim2.new(0, D.Space.M, 0.5, 0),
                        AnchorPoint = Vector2.new(0, 0.5),
                        Size = 16,
                        Color = accent,
                        ZIndex = 3,
                })
                iconPad = D.Space.M + 18 + D.Space.S
        end

        local textWidthPad = 16
        if def.Hotkey ~= nil and not touch then
                textWidthPad = 34
        end
        local text = label({
                Name = "Text",
                Size = UDim2.new(1, -textWidthPad - iconPad, 1, 0),
                Position = UDim2.new(0, iconPad, 0, 0),
                BackgroundTransparency = 1,
                Text = def.Label,
                TextColor3 = D.Color.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 3,
                Parent = btn,
        })
        UIComponents.ApplyFont(text, "Subhead")

        -- keyboard hint chip (desktop convention; hidden on touch devices)
        if def.Hotkey ~= nil and not touch then
                local hint = label({
                        Name = "Hotkey",
                        AnchorPoint = Vector2.new(1, 0.5),
                        Position = UDim2.new(1, -8, 0.5, 0),
                        Size = UDim2.new(0, 20, 0, 20),
                        BackgroundColor3 = D.Color.Surface0,
                        BackgroundTransparency = 0.25,
                        Text = def.Hotkey,
                        TextColor3 = D.Color.TextMuted,
                        ZIndex = 3,
                        Parent = btn,
                })
                UIComponents.ApplyFont(hint, "Micro")
                mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.S), Parent = hint })
                mk("UIStroke", {
                        Color = D.Color.Surface4,
                        Thickness = D.Stroke.Hairline,
                        Transparency = 0.5,
                        Parent = hint,
                })
        end

        -- badge (quest claims, new codex species)
        local badgeFrame = mk("Frame", {
                Name = "Badge",
                AnchorPoint = Vector2.new(1, 1),
                Position = UDim2.new(1, -4, 1, -4),
                Size = UDim2.new(0, 18, 0, 18),
                BackgroundColor3 = D.Color.Danger,
                Visible = false,
                ZIndex = 6,
                BorderSizePixel = 0,
                Parent = btn,
        }) :: Frame
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = badgeFrame })
        local badgeText = label({
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "!",
                TextColor3 = Color3.new(1, 1, 1),
                ZIndex = 7,
                Parent = badgeFrame,
        })
        UIComponents.ApplyFont(badgeText, "Micro")

        btn.MouseButton1Click:Connect(function()
                if Services.SoundController then
                        Services.SoundController.Play("Click")
                end
                def.OnToggle()
        end)

        entries[def.Key] = { Button = btn, Def = def, Badge = badgeFrame, Text = text }

        return {
                SetBadge = function(count: number)
                        local show = type(count) == "number" and count > 0
                        badgeFrame.Visible = show == true
                        if show == true then
                                badgeText.Text = tostring(math.min(math.floor(count), 9))
                                Motion.Play(badgeFrame, { Size = UDim2.new(0, 22, 0, 22) }, "Pop", "BadgePop")
                                task.delay(D.Motion.Duration.Fast, function()
                                        if badgeFrame.Parent ~= nil then
                                                Motion.Play(badgeFrame, { Size = UDim2.new(0, 18, 0, 18) }, "Tick", "BadgePop")
                                        end
                                end)
                        end
                end,
                SetVisible = function(value: boolean)
                        btn.Visible = value == true
                end,
                Button = btn,
        }
end

-- Reflect the open/closed state of a panel on its dock entry.
function Dock.SetOpen(key: string, isOpen: boolean)
        local entry = entries[key]
        if entry == nil then
                return
        end
        if isOpen then
                entry.Button.BackgroundColor3 = D.Color.Primary
                entry.Text.TextColor3 = Color3.new(1, 1, 1)
                local icon = entry.Button:FindFirstChild("EntryIcon")
                if icon ~= nil then
                        local accent = entry.Def.Accent or D.Color.Accent
                        for _, child in ipairs((icon :: Instance):GetChildren()) do
                                if child:IsA("GuiObject") then
                                        (child :: GuiObject).BackgroundColor3 = accent
                                end
                                if child:IsA("UIStroke") then
                                        (child :: UIStroke).Color = accent
                                end
                        end
                end
        else
                UIComponents.StyleButton(entry.Button, "Secondary", true)
                entry.Text.TextColor3 = D.Color.Text
        end
end

function Dock.ScreenGui(): ScreenGui?
        return gui
end

return Dock
