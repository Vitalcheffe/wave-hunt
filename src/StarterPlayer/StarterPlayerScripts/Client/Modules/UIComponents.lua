--!strict
-- WAVE HUNT — UIComponents: the reusable component factory. Every panel in
-- the game is assembled from these primitives, all styled exclusively from
-- DesignTokens. Panels never set colors/radii/durations inline.
--
-- Components:
--   UIComponents.Panel      — panel shell (header + optional tabs + body + footer)
--   UIComponents.Button     — TextButton with variants + full state handling
--   UIComponents.Card       — list card with accent rail + slots for content
--   UIComponents.ProgressBar— track + fill + optional label overlay
--   UIComponents.Badge      — small pill (counts, rarity chips)
--   UIComponents.Chip       — icon-ish text chip (zone, material, state)
--   UIComponents.EmptyState — icon + title + hint for empty lists
--   UIComponents.SectionLabel — small uppercase divider label
--   UIComponents.ListLayout — UIListLayout wrapper
--   UIComponents.HeaderBar  — panel header with title + close button
--   UIComponents.TabBar     — animated tab strip (sliding indicator)
--   UIComponents.Scroller   — ScrollingFrame wrapper with correct canvas sizing
--   UIComponents.Ticker     — animated counter label
--   UIComponents.StyleButton— instant restyle of a Button's variant state

local Modules = script.Parent
local DesignTokens = require(Modules:WaitForChild("DesignTokens"))
local Motion = require(Modules:WaitForChild("Motion"))
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Util = require(Shared:WaitForChild("Util"))

local UIComponents = {}

local D = DesignTokens
local mk = Util.Make

local function label(props: { [string]: any }): TextLabel
        return mk("TextLabel", props) :: TextLabel
end

local function frame(props: { [string]: any }): Frame
        return mk("Frame", props) :: Frame
end

--------------------------------------------------------------------
-- Small shared helpers
--------------------------------------------------------------------

local function applyFont(target: TextLabel | TextButton, role: string)
        target.Font = D.Font.Head
        local size = D.Text.Head
        if role == "Display" then
                target.Font = D.Font.Display
                size = D.Text.Display
        elseif role == "Title" then
                target.Font = D.Font.Title
                size = D.Text.Title
        elseif role == "Subhead" then
                target.Font = D.Font.Head
                size = D.Text.Subhead
        elseif role == "Body" then
                target.Font = D.Font.Body
                size = D.Text.Body
        elseif role == "Caption" then
                target.Font = D.Font.Body
                size = D.Text.Caption
        elseif role == "Micro" then
                target.Font = D.Font.Body
                size = D.Text.Micro
        end
        target.TextScaled = true
        local cap = Instance.new("UITextSizeConstraint")
        cap.MaxTextSize = size
        cap.MinTextSize = math.max(6, math.floor(size * 0.45))
        cap.Parent = target
end

UIComponents.ApplyFont = applyFont

--------------------------------------------------------------------
-- Panel — the shell every modal panel uses
--------------------------------------------------------------------

-- UIComponents.Panel({
--   Name, Title, Size = UDim2, Position, Parent,
--   Layer = 2 (z baseline), AccentColor = tokens.Accent,
-- })
-- Returns { Root, Header, Body, Footer, Title }.
function UIComponents.Panel(props: { [string]: any }): { [string]: any }
        local root = frame({
                Name = props.Name or "Panel",
                AnchorPoint = props.AnchorPoint or Vector2.new(0.5, 0.5),
                Position = props.Position or UDim2.new(0.5, 0, 0.5, 0),
                Size = props.Size,
                BackgroundColor3 = D.Color.Surface1,
                BackgroundTransparency = 0.04,
                Visible = false,
                ZIndex = props.Z or 2,
                Parent = props.Parent,
        })
        -- subtle vertical glass gradient
        mk("UIGradient", {
                Color = ColorSequence.new({
                        ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
                        ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 196, 202)),
                }),
                Rotation = 90,
                Parent = root,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.L), Parent = root })
        mk("UIStroke", {
                Color = props.AccentColor or D.Color.AccentDark,
                Thickness = D.Stroke.Standard,
                Transparency = D.Stroke.PanelTransparency,
                Parent = root,
        })
        local scale = Instance.new("UIScale")
        scale.Name = "PanelScale"
        scale.Parent = root

        -- header
        local header = frame({
                Name = "Header",
                Size = UDim2.new(1, 0, 0, D.Metrics.Panel.Header),
                BackgroundTransparency = 1,
                ZIndex = 3,
                Parent = root,
        })
        local title = label({
                Name = "Title",
                Size = UDim2.new(1, -60, 1, 0),
                Position = UDim2.new(0, D.Space.L, 0, 0),
                BackgroundTransparency = 1,
                Text = props.Title or "PANEL",
                TextColor3 = D.Color.Accent,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 3,
                Parent = header,
        })
        applyFont(title, "Title")
        -- accent underline under the header
        mk("Frame", {
                Name = "HeaderRule",
                Size = UDim2.new(1, -2 * D.Space.L, 0, 2),
                Position = UDim2.new(0, D.Space.L, 1, -1),
                BackgroundColor3 = D.Color.Accent,
                BorderSizePixel = 0,
                BackgroundTransparency = 0.45,
                ZIndex = 3,
                Parent = header,
        })
        local close = UIComponents.Button({
                Name = "Close",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -D.Space.S, 0.5, 0),
                Size = UDim2.new(0, 34, 0, 30),
                Text = "X",
                Variant = "Ghost",
                Z = 3,
                Parent = header,
        })

        return {
                Root = root,
                Header = header,
                Title = title,
                Close = close,
                PanelScale = scale,
        }
end

--------------------------------------------------------------------
-- Button — variants with full state handling
--------------------------------------------------------------------

-- Variants:
--   Primary   — hunt green, high emphasis (purchase, claim)
--   Accent    — brass gold, celebratory/hero (rebirth, equip best)
--   Secondary — raised charcoal (most actions)
--   Danger    — destructive (sell, tout vendre)
--   Ghost     — borderless quiet (close, tabs inactive, chips)
-- States: idle / hover(raise) / press(scale+veil via Motion.Press) /
--         disabled (dim + no click)
function UIComponents.Button(props: { [string]: any }): TextButton
        local variant = props.Variant or "Secondary"
        local btn = mk("TextButton", {
                Name = props.Name or "Button",
                AnchorPoint = props.AnchorPoint,
                Position = props.Position,
                Size = props.Size or UDim2.new(0, D.Metrics.Button.Standard, 0, 36),
                BackgroundColor3 = D.Color.Surface2,
                BackgroundTransparency = 0,
                Text = props.Text or "",
                TextColor3 = D.Color.Text,
                AutoButtonColor = false,
                ZIndex = props.Z or 2,
                LayoutOrder = props.LayoutOrder or 0,
                Parent = props.Parent,
        }) :: TextButton
        applyFont(btn, props.FontRole or "Head")
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = btn })
        UIComponents.StyleButton(btn, variant, true)
        Motion.Press(btn)

        if props.OnClick then
                btn.MouseButton1Click:Connect(props.OnClick)
        end
        return btn
end

-- restyle an existing button to a variant (also used to flip states)
function UIComponents.StyleButton(btn: TextButton, variant: string, enabled: boolean)
        local bg = D.Color.Surface2
        local text = D.Color.Text
        local strokeColor = nil
        local strokeTransparency = D.Stroke.ControlTransparency
        if variant == "Primary" then
                bg = D.Color.Primary
                text = Color3.new(1, 1, 1)
                strokeColor = D.Color.PrimaryDeep
        elseif variant == "Accent" then
                bg = D.Color.Accent
                text = D.Color.Background
                strokeColor = D.Color.AccentDark
        elseif variant == "Secondary" then
                bg = D.Color.Surface3
                strokeColor = D.Color.Surface4
        elseif variant == "Danger" then
                bg = D.Color.Danger
                text = Color3.new(1, 1, 1)
                strokeColor = D.Color.DangerDeep
        elseif variant == "Ghost" then
                bg = D.Color.Surface2
                strokeColor = D.Color.Surface4
        end
        btn.BackgroundColor3 = bg
        btn.TextColor3 = text
        local stroke = btn:FindFirstChild("VariantStroke") :: UIStroke?
        if stroke == nil then
                stroke = mk("UIStroke", {
                        Name = "VariantStroke",
                        Thickness = D.Stroke.Hairline,
                        Transparency = strokeTransparency,
                        Parent = btn,
                }) :: UIStroke
        end
        if strokeColor ~= nil then
                (stroke :: UIStroke).Color = strokeColor
        end
        if enabled then
                btn.AutoButtonColor = false
                btn.BackgroundTransparency = 0
                btn.TextTransparency = 0
                (stroke :: UIStroke).Transparency = strokeTransparency
                btn.Active = true
        else
                btn.BackgroundColor3 = D.Color.Surface2
                btn.TextColor3 = D.Color.TextMuted
                btn.BackgroundTransparency = 0.35
                btn.TextTransparency = 0.35
                (stroke :: UIStroke).Transparency = 0.75
                btn.Active = false
        end
end

--------------------------------------------------------------------
-- Card — list card with an accent rail (rarity/status color)
--------------------------------------------------------------------

-- UIComponents.Card({ Parent, Height, Accent = Color3, LayoutOrder })
-- Returns the card frame. Caller adds content children.
function UIComponents.Card(props: { [string]: any }): Frame
        local height = props.Height or D.Metrics.Card.ShopHeight
        local card = frame({
                Name = props.Name or "Card",
                Size = UDim2.new(1, 0, 0, height),
                BackgroundColor3 = D.Color.Surface2,
                BackgroundTransparency = 0.05,
                BorderSizePixel = 0,
                ZIndex = props.Z or 2,
                LayoutOrder = props.LayoutOrder or 0,
                Parent = props.Parent,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = card })
        mk("UIStroke", {
                Color = D.Color.Surface4,
                Thickness = D.Stroke.Hairline,
                Transparency = D.Stroke.CardTransparency,
                Parent = card,
        })
        -- accent rail: 3px left strip in the card's identity color
        local rail = frame({
                Name = "Rail",
                Size = UDim2.new(0, 3, 1, -8),
                Position = UDim2.new(0, D.Space.XS, 0.5, 0),
                AnchorPoint = Vector2.new(0, 0.5),
                BackgroundColor3 = props.Accent or D.Color.Accent,
                BorderSizePixel = 0,
                ZIndex = 3,
                Parent = card,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.S), Parent = rail })
        return card
end

--------------------------------------------------------------------
-- ProgressBar
--------------------------------------------------------------------

-- UIComponents.ProgressBar({ Parent, Height = 10, FillColor, LabelText })
-- Returns { Track, Fill, Label }.
function UIComponents.ProgressBar(props: { [string]: any }): { [string]: any }
        local height = props.Height or 10
        local track = frame({
                Name = "ProgressTrack",
                Size = props.Size or UDim2.new(1, 0, 0, height),
                BackgroundColor3 = D.Color.Surface0,
                BackgroundTransparency = 0.15,
                BorderSizePixel = 0,
                ZIndex = props.Z or 2,
                LayoutOrder = props.LayoutOrder or 0,
                Parent = props.Parent,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = track })
        local fill = frame({
                Name = "ProgressFill",
                Size = UDim2.new(0, 0, 1, 0),
                BackgroundColor3 = props.FillColor or D.Color.Primary,
                BorderSizePixel = 0,
                ZIndex = (props.Z or 2) + 1,
                Parent = track,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = fill })
        mk("UIGradient", {
                Color = ColorSequence.new({
                        ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
                        ColorSequenceKeypoint.new(1, Color3.fromRGB(205, 210, 216)),
                }),
                Parent = fill,
        })
        local textLabel: TextLabel? = nil
        if props.LabelText then
                textLabel = label({
                        Name = "ProgressLabel",
                        Size = UDim2.new(1, -8, 1, 0),
                        Position = UDim2.new(0, D.Space.XS, 0, 0),
                        BackgroundTransparency = 1,
                        Text = props.LabelText,
                        TextColor3 = D.Color.Text,
                        ZIndex = (props.Z or 2) + 2,
                        Parent = track,
                })
                applyFont(textLabel, "Micro")
        end
        return { Track = track, Fill = fill, Label = textLabel }
end

--------------------------------------------------------------------
-- Badge + Chip
--------------------------------------------------------------------

-- count badge: small pill ("3", "R2", "x8")
function UIComponents.Badge(props: { [string]: any }): { [string]: any }
        local bg = props.BackgroundColor or D.Color.Accent
        local badge = frame({
                Name = props.Name or "Badge",
                Size = props.Size or UDim2.new(0, 34, 0, 20),
                BackgroundColor3 = bg,
                BorderSizePixel = 0,
                ZIndex = props.Z or 4,
                Parent = props.Parent,
                AnchorPoint = props.AnchorPoint,
                Position = props.Position,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = badge })
        local text = label({
                Name = "Text",
                Size = UDim2.new(1, -4, 1, 0),
                Position = UDim2.new(0, D.Space.XXS, 0, 0),
                BackgroundTransparency = 1,
                Text = props.Text or "",
                TextColor3 = props.TextColor or D.Color.Background,
                ZIndex = (props.Z or 4) + 1,
                Parent = badge,
        })
        applyFont(text, "Micro")
        return { Root = badge, Text = text }
end

-- text chip: zone names, materials, statuses ("ACHETE", "ACTIF")
function UIComponents.Chip(props: { [string]: any }): { [string]: any }
        local chip = frame({
                Name = props.Name or "Chip",
                Size = props.Size or UDim2.new(0, 86, 0, 20),
                BackgroundColor3 = props.BackgroundColor or D.Color.Surface3,
                BackgroundTransparency = 0.1,
                BorderSizePixel = 0,
                ZIndex = props.Z or 3,
                LayoutOrder = props.LayoutOrder or 0,
                Parent = props.Parent,
                AnchorPoint = props.AnchorPoint,
                Position = props.Position,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = chip })
        local text = label({
                Name = "Text",
                Size = UDim2.new(1, -8, 1, 0),
                Position = UDim2.new(0, D.Space.XS, 0, 0),
                BackgroundTransparency = 1,
                Text = props.Text or "",
                TextColor3 = props.TextColor or D.Color.Text,
                ZIndex = (props.Z or 3) + 1,
                Parent = chip,
        })
        applyFont(text, "Caption")
        if props.Accent then
                mk("UIStroke", {
                        Color = props.Accent,
                        Thickness = D.Stroke.Hairline,
                        Transparency = 0.25,
                        Parent = chip,
                })
        end
        return { Root = chip, Text = text }
end

--------------------------------------------------------------------
-- EmptyState — icon + title + hint
--------------------------------------------------------------------

function UIComponents.EmptyState(props: { [string]: any }): Frame
        local root = frame({
                Name = "EmptyState",
                Size = UDim2.new(1, 0, 0, props.Height or 120),
                BackgroundTransparency = 1,
                LayoutOrder = props.LayoutOrder or 0,
                Parent = props.Parent,
        })
        local icon = label({
                Name = "Icon",
                Size = UDim2.new(0, 44, 0, 30),
                Position = UDim2.new(0.5, 0, 0, 0),
                AnchorPoint = Vector2.new(0.5, 0),
                BackgroundTransparency = 1,
                Text = props.Icon or "o",
                TextColor3 = D.Color.TextFaint,
                ZIndex = 2,
                Parent = root,
        })
        applyFont(icon, "Title")
        local title = label({
                Name = "Title",
                Size = UDim2.new(1, -24, 0, 22),
                Position = UDim2.new(0, D.Space.M, 0, 34),
                BackgroundTransparency = 1,
                Text = props.Title or "Vide",
                TextColor3 = D.Color.TextMuted,
                ZIndex = 2,
                Parent = root,
        })
        applyFont(title, "Head")
        local hint = label({
                Name = "Hint",
                Size = UDim2.new(1, -24, 0, 32),
                Position = UDim2.new(0, D.Space.M, 0, 58),
                BackgroundTransparency = 1,
                Text = props.Hint or "",
                TextColor3 = D.Color.TextFaint,
                TextWrapped = true,
                ZIndex = 2,
                Parent = root,
        })
        applyFont(hint, "Body")
        return root
end

--------------------------------------------------------------------
-- SectionLabel — uppercase divider
--------------------------------------------------------------------

function UIComponents.SectionLabel(props: { [string]: any }): TextLabel
        local section = label({
                Name = props.Name or "Section",
                Size = props.Size or UDim2.new(1, 0, 0, 18),
                BackgroundTransparency = 1,
                Text = props.Text or "",
                TextColor3 = D.Color.TextMuted,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = props.Z or 2,
                LayoutOrder = props.LayoutOrder or 0,
                Parent = props.Parent,
        })
        applyFont(section, "Caption")
        return section
end

--------------------------------------------------------------------
-- TabBar — animated tab strip with sliding indicator
--------------------------------------------------------------------

-- UIComponents.TabBar({
--   Parent, Tabs = { {Key="Weapon", Label="ARMES"}, ... },
--   OnSelect = function(key) end
-- })
-- Returns { Root, Select(key) }.
function UIComponents.TabBar(props: { [string]: any }): { [string]: any }
        local tabs = props.Tabs
        local root = frame({
                Name = "TabBar",
                Size = props.Size or UDim2.new(1, 0, 0, D.Metrics.Panel.TabBar),
                BackgroundTransparency = 1,
                Parent = props.Parent,
        })
        -- sliding indicator under the active tab
        local indicator = frame({
                Name = "Indicator",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, 0, 1, -2),
                Size = UDim2.new(1 / #tabs, 0, 0, 2),
                BackgroundColor3 = D.Color.Accent,
                BorderSizePixel = 0,
                ZIndex = 3,
                Parent = root,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = indicator })

        local buttons: { [string]: TextButton } = {}
        local activeKey: string? = nil
        local suppressFirst = true

        local function setIndicator(key: string)
                local index = 1
                for i, tab in ipairs(tabs) do
                        if tab.Key == key then
                                index = i
                                break
                        end
                end
                local width = 1 / #tabs
                Motion.Play(indicator, {
                        Position = UDim2.new((index - 1) * width, 0, 1, -2),
                        Size = UDim2.new(width, 0, 0, 2),
                }, "Quick", "TabIndicator")
        end

        for i, tab in ipairs(tabs) do
                local btn = mk("TextButton", {
                        Name = "Tab_" .. tab.Key,
                        Size = UDim2.new(1 / #tabs, -4, 1, -6),
                        Position = UDim2.new((i - 1) / #tabs, 2, 0, 0),
                        BackgroundTransparency = 1,
                        Text = tab.Label,
                        TextColor3 = D.Color.TextMuted,
                        AutoButtonColor = false,
                        ZIndex = 2,
                        Parent = root,
                }) :: TextButton
                applyFont(btn, "Caption")
                Motion.Press(btn)
                buttons[tab.Key] = btn
                btn.MouseButton1Click:Connect(function()
                        if activeKey ~= tab.Key then
                                activeKey = tab.Key
                                setIndicator(tab.Key)
                                for key, other in pairs(buttons) do
                                        if key == tab.Key then
                                                other.TextColor3 = D.Color.Accent
                                        else
                                                other.TextColor3 = D.Color.TextMuted
                                        end
                                end
                                if props.OnSelect then
                                        props.OnSelect(tab.Key)
                                end
                        end
                end)
        end

        local function select(key: string)
                local btn = buttons[key]
                if btn == nil then
                        return
                end
                local tabBtn = btn :: TextButton
                activeKey = key
                setIndicator(key)
                for otherKey, other in pairs(buttons) do
                        if otherKey == key then
                                other.TextColor3 = D.Color.Accent
                        else
                                other.TextColor3 = D.Color.TextMuted
                        end
                end
        end

        -- default: first tab active without firing OnSelect
        if tabs[1] then
                select(tabs[1].Key)
        end
        suppressFirst = false

        return {
                Root = root,
                Select = function(key: string)
                        if activeKey ~= key then
                                select(key)
                        end
                end,
        }
end

--------------------------------------------------------------------
-- Scroller — ScrollingFrame with proper canvas sizing helper
--------------------------------------------------------------------

function UIComponents.Scroller(props: { [string]: any }): ScrollingFrame
        local scroller = mk("ScrollingFrame", {
                Name = props.Name or "Scroller",
                Size = props.Size,
                Position = props.Position,
                BackgroundTransparency = 1,
                ScrollBarThickness = 4,
                ScrollBarImageColor3 = D.Color.AccentDark,
                BorderSizePixel = 0,
                CanvasSize = UDim2.new(0, 0, 0, 0),
                ZIndex = props.Z or 2,
                Parent = props.Parent,
        }) :: ScrollingFrame
        if props.Layout == "List" then
                mk("UIListLayout", {
                        Padding = UDim.new(0, props.Padding or D.Space.S),
                        SortOrder = Enum.SortOrder.LayoutOrder,
                        Parent = scroller,
                })
        end
        return scroller
end

-- measure children and set the canvas height (call after re-render).
-- UIListLayout.AbsoluteContentSize is the modern API for the laid-out extent
-- (ScrollingFrame.AbsoluteContentSize no longer exists on the Roblox API).
function UIComponents.FitCanvas(scroller: ScrollingFrame, extraPadding: number?)
        local total = 0
        for _, child in ipairs(scroller:GetChildren()) do
                if child:IsA("UIListLayout") then
                        total = (child :: UIListLayout).AbsoluteContentSize.Y
                        break
                end
        end
        scroller.CanvasSize = UDim2.new(0, 0, 0, total + (extraPadding or 0))
end

--------------------------------------------------------------------
-- Ticker — animated counter label
--------------------------------------------------------------------

function UIComponents.Ticker(props: { [string]: any }): { [string]: any }
        local tick = label({
                Name = props.Name or "Ticker",
                Size = props.Size,
                Position = props.Position,
                AnchorPoint = props.AnchorPoint,
                BackgroundTransparency = 1,
                Text = props.Text or "0",
                TextColor3 = props.TextColor or D.Color.Accent,
                TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left,
                ZIndex = props.Z or 2,
                Parent = props.Parent,
        })
        applyFont(tick, props.FontRole or "Display")
        local format = props.Format or function(n: number)
                return Util.Short(n)
        end
        local value = props.Value or 0
        return {
                Label = tick,
                Value = value,
                Set = function(newValue: number)
                        local old = value
                        value = newValue
                        Motion.Counter(tick, old, newValue, format)
                end,
        }
end

--------------------------------------------------------------------
-- ListLayout wrapper
--------------------------------------------------------------------

function UIComponents.ListLayout(props: { [string]: any }): UIListLayout
        return mk("UIListLayout", {
                Padding = UDim.new(0, props.Padding or D.Space.S),
                FillDirection = props.FillDirection or Enum.FillDirection.Vertical,
                SortOrder = Enum.SortOrder.LayoutOrder,
                HorizontalAlignment = props.HorizontalAlignment or Enum.HorizontalAlignment.Left,
                Parent = props.Parent,
        }) :: UIListLayout
end

return UIComponents
