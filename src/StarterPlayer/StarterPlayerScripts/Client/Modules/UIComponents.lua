--!strict
-- WAVE HUNT — UIComponents v2: the reusable component factory. Every panel in
-- the game is assembled from these primitives, all styled exclusively from
-- DesignTokens (via the Icons library for iconography). Panels never set
-- colors/radii/durations inline.
--
-- v2 upgrades (visual excellence wave):
--   Panel      — real header BAND (icon chip + title + optional subtitle +
--                 accent rule) + optional footer action bar + close button
--   Button     — icon slot, hover lift state (desktop), auto-width option
--   Card       — icon slot column + rarity rail + content + action structure
--   TabBar     — icon+label tabs, sliding pill indicator, respects Name
--   Chip/Badge — auto-width from estimated text metrics (no more clipped text)
--   StatChip   — icon + value + label inline stat display
--   EmptyState — icon-forward empty list placeholder
--
-- Components kept from v1 (API stable): ProgressBar, SectionLabel, Scroller,
-- FitCanvas, Ticker, ListLayout, StyleButton, ApplyFont.

local Modules = script.Parent
local DesignTokens = require(Modules:WaitForChild("DesignTokens"))
local Motion = require(Modules:WaitForChild("Motion"))
local Icons = require(Modules:WaitForChild("Icons"))
local Responsive = require(Modules:WaitForChild("Responsive"))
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
-- Typography (unchanged contract)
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
-- Panel v2 — header band + body + optional footer
--------------------------------------------------------------------

-- UIComponents.Panel({
--   Name, Title, Subtitle?, Icon? (Icons glyph name), AccentColor?,
--   Size, Position, Parent, FooterHeight? (adds a footer bar), Z
-- })
-- Returns { Root, Header, Body, Footer?, Title, Close, PanelScale }.
function UIComponents.Panel(props: { [string]: any }): { [string]: any }
        local headerH = D.Metrics.Panel.Header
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
        local scale = Instance.new("UIScale")
        scale.Name = "PanelScale"
        scale.Parent = root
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
        -- Anchor-true responsive placement: the panel keeps its centered design
        -- anchor at EVERY viewport and shrinks its offsets by the responsive
        -- scale (no root-UIScale drift toward the screen origin on phones).
        -- Reuses the PanelScale entrance scaler as the mount scaler.
        local pos = props.Position or UDim2.new(0.5, 0, 0.5, 0)
        local size = props.Size or UDim2.new(0, 400, 0, 300)
        Responsive.Mount(
                props.Parent :: ScreenGui,
                root,
                { pos.X.Scale, pos.X.Offset, pos.Y.Scale, pos.Y.Offset },
                { size.X.Scale, size.X.Offset, size.Y.Scale, size.Y.Offset },
                props.AnchorPoint or Vector2.new(0.5, 0.5)
        )

        -- header band: darker plate that reads as a real title bar
        local header = frame({
                Name = "Header",
                Size = UDim2.new(1, 0, 0, headerH),
                BackgroundColor3 = D.Color.Surface0,
                BackgroundTransparency = 0.35,
                BorderSizePixel = 0,
                ZIndex = 3,
                Parent = root,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.L), Parent = header })
        -- band underline
        mk("Frame", {
                Name = "BandRule",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, 0, 1, 0),
                Size = UDim2.new(1, 0, 0, 1),
                BackgroundColor3 = D.Color.Accent,
                BackgroundTransparency = 0.55,
                BorderSizePixel = 0,
                ZIndex = 4,
                Parent = header,
        })

        -- icon chip (identity of the panel)
        local iconX = D.Space.M
        if props.Icon ~= nil then
                local chip = frame({
                        Name = "IconChip",
                        AnchorPoint = Vector2.new(0, 0.5),
                        Position = UDim2.new(0, D.Space.M, 0.5, 0),
                        Size = UDim2.new(0, 30, 0, 30),
                        BackgroundColor3 = D.Color.Accent,
                        BackgroundTransparency = 0.86,
                        BorderSizePixel = 0,
                        ZIndex = 4,
                        Parent = header,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.S), Parent = chip })
                Icons.Create(props.Icon, {
                        Parent = chip,
                        Position = UDim2.new(0.5, 0, 0.5, 0),
                        AnchorPoint = Vector2.new(0.5, 0.5),
                        Size = 18,
                        Color = D.Color.Accent,
                        ZIndex = 5,
                })
                iconX = D.Space.M + 30 + D.Space.S
        end

        local title = label({
                Name = "Title",
                Size = UDim2.new(1, -60 - iconX, 0, props.Subtitle ~= nil and 24 or headerH - 12),
                Position = UDim2.new(0, iconX, 0, props.Subtitle ~= nil and 5 or 6),
                BackgroundTransparency = 1,
                Text = props.Title or "PANEL",
                TextColor3 = D.Color.Accent,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 4,
                Parent = header,
        })
        applyFont(title, "Title")
        local subtitle
        if props.Subtitle ~= nil then
                subtitle = label({
                        Name = "Subtitle",
                        Size = UDim2.new(1, -60 - iconX, 0, 16),
                        Position = UDim2.new(0, iconX, 0, 28),
                        BackgroundTransparency = 1,
                        Text = props.Subtitle,
                        TextColor3 = D.Color.TextMuted,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        TextTruncate = Enum.TextTruncate.AtEnd,
                        ZIndex = 4,
                        Parent = header,
                })
                applyFont(subtitle, "Micro")
        end

        local close = UIComponents.Button({
                Name = "Close",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -D.Space.S, 0.5, 0),
                Size = UDim2.new(0, 36, 0, 30),
                Text = "",
                Icon = "close",
                IconSize = 16,
                IconColor = D.Color.Text,
                Variant = "Ghost",
                Z = 5,
                Parent = header,
        })

        local footer
        if props.FooterHeight ~= nil then
                footer = frame({
                        Name = "Footer",
                        AnchorPoint = Vector2.new(0, 1),
                        Position = UDim2.new(0, 0, 1, 0),
                        Size = UDim2.new(1, 0, 0, props.FooterHeight),
                        BackgroundColor3 = D.Color.Surface0,
                        BackgroundTransparency = 0.5,
                        BorderSizePixel = 0,
                        ZIndex = 3,
                        Parent = root,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.L), Parent = footer })
                mk("Frame", {
                        Name = "FooterRule",
                        AnchorPoint = Vector2.new(0, 0),
                        Position = UDim2.new(0, D.Space.L, 0, 0),
                        Size = UDim2.new(1, -2 * D.Space.L, 0, 1),
                        BackgroundColor3 = D.Color.Accent,
                        BackgroundTransparency = 0.6,
                        BorderSizePixel = 0,
                        ZIndex = 4,
                        Parent = footer,
                })
        end

        return {
                Root = root,
                Header = header,
                Footer = footer,
                Title = title,
                Subtitle = subtitle,
                Close = close,
                PanelScale = scale,
        }
end

--------------------------------------------------------------------
-- Button v2 — variants, icon slot, hover, auto-width
--------------------------------------------------------------------

-- Variants:
--   Primary   — hunt green, high emphasis (purchase, claim)
--   Accent    — brass gold, celebratory/hero (rebirth, equip best)
--   Secondary — raised charcoal (most actions)
--   Danger    — destructive (sell, tout vendre)
--   Ghost     — borderless quiet (close, tabs inactive, chips)
-- States: idle / hover(raise+lift) / press(scale+veil via Motion.Press) /
--         disabled (dim + no click + no hover)
-- Extra props: Icon (glyph name), IconSize?, AutoWidth (true = width from
-- text metrics + icon + padding), IconColor?
function UIComponents.Button(props: { [string]: any }): TextButton
        local variant = props.Variant or "Secondary"
        local text = props.Text or ""
        local iconSize = props.IconSize or 16
        local iconPad = props.Icon ~= nil and (iconSize + D.Space.S) or 0
        local width = props.Size ~= nil and props.Size.X.Offset or D.Metrics.Button.Standard
        if props.AutoWidth == true then
                width = math.ceil(D.TextWidth(text, props.FontRole or "Head")
                        + iconPad + 2 * D.Space.L)
                if props.MinWidth ~= nil and width < props.MinWidth then
                        width = props.MinWidth
                end
        end
        local height = props.Size ~= nil and props.Size.Y.Offset or 36
        local btn = mk("TextButton", {
                Name = props.Name or "Button",
                AnchorPoint = props.AnchorPoint,
                Position = props.Position,
                Size = props.Size or UDim2.new(0, width, 0, height),
                BackgroundColor3 = D.Color.Surface2,
                BackgroundTransparency = 0,
                Text = text,
                TextColor3 = D.Color.Text,
                AutoButtonColor = false,
                ZIndex = props.Z or 2,
                LayoutOrder = props.LayoutOrder or 0,
                Parent = props.Parent,
        }) :: TextButton
        if props.AutoWidth == true then
                btn.Size = UDim2.new(0, width, 0, height)
        end
        applyFont(btn, props.FontRole or "Head")
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = btn })
        UIComponents.StyleButton(btn, variant, true)

        -- icon slot: glyph on the left, text centered in the remaining space
        if props.Icon ~= nil then
                local iconColor = props.IconColor or btn.TextColor3
                Icons.Create(props.Icon, {
                        Name = "BtnIcon",
                        Parent = btn,
                        Position = UDim2.new(0, D.Space.M, 0.5, 0),
                        AnchorPoint = Vector2.new(0, 0.5),
                        Size = iconSize,
                        Color = iconColor,
                        ZIndex = 4,
                })
                btn.TextXAlignment = Enum.TextXAlignment.Right
        end

        -- hover lift (desktop): light veil brightens on enter, restores on leave
        local hoverable = props.Hover ~= false
        if hoverable then
                local veil = mk("Frame", {
                        Name = "HoverVeil",
                        Size = UDim2.new(1, 0, 1, 0),
                        BackgroundColor3 = Color3.new(1, 1, 1),
                        BackgroundTransparency = 1,
                        BorderSizePixel = 0,
                        ZIndex = 3,
                        Parent = btn,
                }) :: Frame
                mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = veil })
                btn.MouseEnter:Connect(function()
                        if btn.Active == true then
                                Motion.Play(veil, { BackgroundTransparency = 1 - D.State.HoverLift }, "Fade", "Hover")
                        end
                end)
                btn.MouseLeave:Connect(function()
                        Motion.Play(veil, { BackgroundTransparency = 1 }, "Fade", "Hover")
                end)
        end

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
        -- keep the icon tint in sync with the text color (recursive walk:
        -- glyph plates carry BackgroundColor3, ring strokes carry Color)
        local icon = btn:FindFirstChild("BtnIcon")
        if icon ~= nil then
                local tint = btn.TextColor3
                local function recolor(node: Instance)
                        for _, child in ipairs(node:GetChildren()) do
                                if child:IsA("GuiObject") then
                                        (child :: GuiObject).BackgroundColor3 = tint
                                end
                                if child:IsA("UIStroke") then
                                        (child :: UIStroke).Color = tint
                                end
                                if child:IsA("GuiObject") or child:IsA("Frame") then
                                        recolor(child)
                                end
                        end
                end
                recolor(icon :: Instance)
        end
end

--------------------------------------------------------------------
-- Card v2 — icon slot + rail + content + action structure
--------------------------------------------------------------------

-- UIComponents.Card({ Parent, Height?, Accent?, Icon? (glyph name),
--   IconColor?, LayoutOrder, IconSlot? (px, default 44) })
-- Returns { Root, Rail, IconChip, Content, Action } — callers mount their
-- labels inside Content (full remaining width) and buttons inside Action.
function UIComponents.Card(props: { [string]: any }): { [string]: any }
        local height = props.Height or D.Metrics.Card.ShopHeight
        local accent = props.Accent or D.Color.Accent
        -- the factory honors the caller's placement contract: Position /
        -- AnchorPoint / Size when provided (default: full-width row at the
        -- caller's layout position). Silently dropping them stacked the quest
        -- cards on top of each other in the live game.
        local card = frame({
                Name = props.Name or "Card",
                AnchorPoint = props.AnchorPoint,
                Position = props.Position,
                Size = props.Size or UDim2.new(1, 0, 0, height),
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
        -- accent rail: left strip in the card's identity color
        local rail = frame({
                Name = "Rail",
                Size = UDim2.new(0, 3, 1, -8),
                Position = UDim2.new(0, D.Space.XS, 0.5, 0),
                AnchorPoint = Vector2.new(0, 0.5),
                BackgroundColor3 = accent,
                BorderSizePixel = 0,
                ZIndex = 3,
                Parent = card,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.S), Parent = rail })

        -- icon slot: rounded square with a soft identity tint + glyph
        local iconChip
        local contentX = 12
        if props.Icon ~= nil then
                local slot = props.IconSlot or D.Metrics.Card.IconSlot
                iconChip = frame({
                        Name = "IconChip",
                        AnchorPoint = Vector2.new(0, 0.5),
                        Position = UDim2.new(0, D.Space.M, 0.5, 0),
                        Size = UDim2.new(0, slot, 0, slot),
                        BackgroundColor3 = accent,
                        BackgroundTransparency = 0.88,
                        BorderSizePixel = 0,
                        ZIndex = 3,
                        Parent = card,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = iconChip })
                Icons.Create(props.Icon, {
                        Parent = iconChip,
                        Position = UDim2.new(0.5, 0, 0.5, 0),
                        AnchorPoint = Vector2.new(0.5, 0.5),
                        Size = math.floor(slot * 0.52),
                        Color = props.IconColor or accent,
                        ZIndex = 4,
                })
                contentX = D.Space.M + slot + D.Space.S
        end

        local content = frame({
                Name = "Content",
                Position = UDim2.new(0, contentX, 0, 4),
                Size = UDim2.new(1, -contentX - 10, 1, -8),
                BackgroundTransparency = 1,
                ZIndex = 3,
                Parent = card,
        })
        local action = frame({
                Name = "Action",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.new(0, 140, 1, -12),
                BackgroundTransparency = 1,
                ZIndex = 3,
                Parent = card,
        })

        return {
                Root = card,
                Rail = rail,
                IconChip = iconChip,
                Content = content,
                Action = action,
        }
end

--------------------------------------------------------------------
-- ProgressBar (contract unchanged)
--------------------------------------------------------------------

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
-- Badge + Chip (auto-width: text never clips again)
--------------------------------------------------------------------

local function autoSize(base: number, text: string, role: string,
                       padX: number, min: number): number
        return math.max(min, math.ceil(D.TextWidth(text, role) + padX))
end

function UIComponents.Badge(props: { [string]: any }): { [string]: any }
        local bg = props.BackgroundColor or D.Color.Accent
        local text = props.Text or ""
        local w = props.Size ~= nil and props.Size.X.Offset
                or autoSize(34, text, "Micro", D.Space.L, 20)
        local h = props.Size ~= nil and props.Size.Y.Offset or 20
        local badge = frame({
                Name = props.Name or "Badge",
                Size = UDim2.new(0, w, 0, h),
                BackgroundColor3 = bg,
                BorderSizePixel = 0,
                ZIndex = props.Z or 4,
                Parent = props.Parent,
                AnchorPoint = props.AnchorPoint,
                Position = props.Position,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = badge })
        local textLabel = label({
                Name = "Text",
                Size = UDim2.new(1, -4, 1, 0),
                Position = UDim2.new(0, D.Space.XXS, 0, 0),
                BackgroundTransparency = 1,
                Text = text,
                TextColor3 = props.TextColor or D.Color.Background,
                ZIndex = (props.Z or 4) + 1,
                Parent = badge,
        })
        applyFont(textLabel, "Micro")
        return { Root = badge, Text = textLabel }
end

-- text chip: zone names, materials, milestones — auto width unless Size given
function UIComponents.Chip(props: { [string]: any }): { [string]: any }
        local text = props.Text or ""
        local w = props.Size ~= nil and props.Size.X.Offset
                or autoSize(86, text, "Caption", 2 * D.Space.M, 30)
        local h = props.Size ~= nil and props.Size.Y.Offset or 20
        local chip = frame({
                Name = props.Name or "Chip",
                Size = UDim2.new(0, w, 0, h),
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
        local textLabel = label({
                Name = "Text",
                Size = UDim2.new(1, -8, 1, 0),
                Position = UDim2.new(0, D.Space.XS, 0, 0),
                BackgroundTransparency = 1,
                Text = text,
                TextColor3 = props.TextColor or D.Color.Text,
                ZIndex = (props.Z or 3) + 1,
                Parent = chip,
        })
        applyFont(textLabel, "Caption")
        if props.Accent then
                mk("UIStroke", {
                        Color = props.Accent,
                        Thickness = D.Stroke.Hairline,
                        Transparency = 0.25,
                        Parent = chip,
                })
        end
        return { Root = chip, Text = textLabel }
end

--------------------------------------------------------------------
-- StatChip — icon + value + label (inline HUD/panel stat)
--------------------------------------------------------------------

-- UIComponents.StatChip({ Parent, Icon, Value = "250", Label = "PORTEE",
--   Color?, IconColor? }) -> { Root }
function UIComponents.StatChip(props: { [string]: any }): { [string]: any }
        local valueText = tostring(props.Value or "")
        local w = autoSize(70, valueText, "Subhead", 2 * D.Space.M + 16, 56)
        local root = frame({
                Name = props.Name or "StatChip",
                Size = UDim2.new(0, w, 0, 26),
                BackgroundColor3 = D.Color.Surface2,
                BackgroundTransparency = 0.25,
                BorderSizePixel = 0,
                ZIndex = props.Z or 3,
                LayoutOrder = props.LayoutOrder or 0,
                Parent = props.Parent,
                AnchorPoint = props.AnchorPoint,
                Position = props.Position,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = root })
        Icons.Create(props.Icon or "coin", {
                Parent = root,
                Position = UDim2.new(0, D.Space.S, 0.5, 0),
                AnchorPoint = Vector2.new(0, 0.5),
                Size = 12,
                Color = props.IconColor or D.Color.Accent,
                ZIndex = 4,
        })
        local value = label({
                Name = "Value",
                Size = UDim2.new(1, -16 - D.Space.S, 0, 16),
                Position = UDim2.new(0, 16 + D.Space.S, 0, 3),
                BackgroundTransparency = 1,
                Text = valueText,
                TextColor3 = props.Color or D.Color.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 4,
                Parent = root,
        })
        applyFont(value, "Subhead")
        if props.Label ~= nil then
                local under = label({
                        Name = "Label",
                        Size = UDim2.new(1, -16 - D.Space.S, 0, 9),
                        Position = UDim2.new(0, 16 + D.Space.S, 0, 15),
                        BackgroundTransparency = 1,
                        Text = tostring(props.Label),
                        TextColor3 = D.Color.TextFaint,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        ZIndex = 4,
                        Parent = root,
                })
                applyFont(under, "Micro")
                root.Size = UDim2.new(0, w, 0, 30)
                root.Position = props.Position
        end
        return { Root = root, Value = value }
end

--------------------------------------------------------------------
-- EmptyState — icon-forward placeholder
--------------------------------------------------------------------

function UIComponents.EmptyState(props: { [string]: any }): Frame
        local root = frame({
                Name = "EmptyState",
                Size = UDim2.new(1, 0, 0, props.Height or 120),
                BackgroundTransparency = 1,
                LayoutOrder = props.LayoutOrder or 0,
                Parent = props.Parent,
        })
        local iconChip = frame({
                Name = "IconChip",
                AnchorPoint = Vector2.new(0.5, 0),
                Position = UDim2.new(0.5, 0, 0, 0),
                Size = UDim2.new(0, 52, 0, 52),
                BackgroundColor3 = D.Color.Accent,
                BackgroundTransparency = 0.9,
                BorderSizePixel = 0,
                ZIndex = 2,
                Parent = root,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.L), Parent = iconChip })
        Icons.Create(props.Icon or "paw", {
                Parent = iconChip,
                Position = UDim2.new(0.5, 0, 0.5, 0),
                AnchorPoint = Vector2.new(0.5, 0.5),
                Size = 26,
                Color = D.Color.TextFaint,
                ZIndex = 3,
        })
        local title = label({
                Name = "Title",
                Size = UDim2.new(1, -24, 0, 22),
                Position = UDim2.new(0, D.Space.M, 0, 60),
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
                Position = UDim2.new(0, D.Space.M, 0, 84),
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
-- SectionLabel — uppercase divider with an accent tick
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
-- TabBar v2 — icon+label tabs, sliding pill indicator, Name respected
--------------------------------------------------------------------

-- UIComponents.TabBar({
--   Parent, Name, Size, Tabs = { {Key, Label, Icon?} }, OnSelect
-- }) -> { Root, Select(key) }
function UIComponents.TabBar(props: { [string]: any }): { [string]: any }
        local tabs = props.Tabs
        local root = frame({
                Name = props.Name or "TabBar",
                Size = props.Size or UDim2.new(1, 0, 0, D.Metrics.Panel.TabBar),
                BackgroundTransparency = 1,
                Parent = props.Parent,
        })
        -- pill track: one soft well under the tabs
        local well = frame({
                Name = "Well",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, 0, 1, -2),
                Size = UDim2.new(1, 0, 0, 30),
                BackgroundColor3 = D.Color.Surface0,
                BackgroundTransparency = 0.45,
                BorderSizePixel = 0,
                ZIndex = 2,
                Parent = root,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = well })
        -- sliding indicator pill on top of the well
        local indicator = frame({
                Name = "Indicator",
                AnchorPoint = Vector2.new(0, 0),
                Position = UDim2.new(0, 2, 1, -30),
                Size = UDim2.new(1 / #tabs, -4, 0, 28),
                BackgroundColor3 = D.Color.Primary,
                BackgroundTransparency = 0.15,
                BorderSizePixel = 0,
                ZIndex = 3,
                Parent = root,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = indicator })
        mk("UIStroke", {
                Color = D.Color.Accent,
                Thickness = D.Stroke.Hairline,
                Transparency = 0.45,
                Parent = indicator,
        })

        local buttons: { [string]: TextButton } = {}
        local activeKey: string? = nil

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
                        Position = UDim2.new((index - 1) * width, 2, 1, -30),
                        Size = UDim2.new(width, -4, 0, 28),
                }, "Quick", "TabIndicator")
        end

        local function paintTab(key: string)
                for tabKey, other in pairs(buttons) do
                        if tabKey == key then
                                other.TextColor3 = Color3.new(1, 1, 1)
                        else
                                other.TextColor3 = D.Color.TextMuted
                        end
                end
        end

        for i, tab in ipairs(tabs) do
                local btn = mk("TextButton", {
                        Name = "Tab_" .. tab.Key,
                        Size = UDim2.new(1 / #tabs, -4, 1, -6),
                        Position = UDim2.new((i - 1) / #tabs, 2, 0, 2),
                        BackgroundTransparency = 1,
                        Text = tab.Label,
                        TextColor3 = D.Color.TextMuted,
                        AutoButtonColor = false,
                        ZIndex = 4,
                        Parent = root,
                }) :: TextButton
                applyFont(btn, "Caption")
                if tab.Icon ~= nil then
                        Icons.Create(tab.Icon, {
                                Name = "TabIcon",
                                Parent = btn,
                                Position = UDim2.new(0, D.Space.M, 0.5, 0),
                                AnchorPoint = Vector2.new(0, 0.5),
                                Size = 12,
                                Color = D.Color.TextMuted,
                                ZIndex = 5,
                        })
                        btn.TextXAlignment = Enum.TextXAlignment.Right
                end
                Motion.Press(btn)
                buttons[tab.Key] = btn
                btn.MouseButton1Click:Connect(function()
                        if activeKey ~= tab.Key then
                                activeKey = tab.Key
                                setIndicator(tab.Key)
                                paintTab(tab.Key)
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
                activeKey = key
                setIndicator(key)
                paintTab(key)
        end

        -- default: first tab active without firing OnSelect
        if tabs[1] then
                select(tabs[1].Key)
        end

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
-- Scroller — ScrollingFrame with proper canvas sizing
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
