--!strict
-- WAVE HUNT — CodexUI: the bestiary panel (collection codex).
-- Builds its own ScreenGui (same conventions: charcoal panels, brass accents,
-- Gotham, UICorner + UIStroke, viewport UIScale like QuestUI). A HUD button
-- "CODEX" sits under the QuestUI button; the C key toggles the panel.
--
-- Data contract (docs/INTERFACES.md):
--   RF_GetBestiary() -> {
--     Species = { { Id, Sizes = {n}, Materials = {n}, Count } },
--     SpeciesCount, VariantCount, Milestones = { [key] = true } }
--   RE_BestiaryUpdated pushes the same shape on new discoveries.
--
-- Render: one card per Config.Species entry (24): name (rarity color), zone,
-- 5 size dots + 5 material dots (filled = caught combo), catch count.
-- Undiscovered species stay dark as "???" silhouettes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local CodexUI = {}

local Services: { [string]: any } = {}

local player = Players.LocalPlayer

local mk = Util.Make
local THEME = Config.Theme

local gui: ScreenGui
local viewportScale: UIScale
local panel: Frame
local headerStats: TextLabel
local milestoneBar: TextLabel
local grid: ScrollingFrame
local hudButton: TextButton

local visible = false
local lastSnapshot: { [string]: any }? = nil

local SIZE_DOT_COLORS = {
        Color3.fromRGB(120, 124, 128),
        Color3.fromRGB(150, 155, 160),
        Color3.fromRGB(185, 190, 195),
        Color3.fromRGB(220, 225, 228),
        Color3.fromRGB(245, 248, 250),
}
local MATERIAL_DOT_COLORS = {
        Color3.fromRGB(110, 112, 115),
        THEME.MaterialSilver,
        THEME.MaterialGold,
        THEME.MaterialRuby,
        THEME.MaterialPrism,
}

local function label(props: { [string]: any }): TextLabel
        return mk("TextLabel", props) :: TextLabel
end

local function frame(props: { [string]: any }): Frame
        return mk("Frame", props) :: Frame
end

local function button(props: { [string]: any }): TextButton
        return mk("TextButton", props) :: TextButton
end

local function notify(text: string, kind: string)
        local notifications = Services.Notifications
        if notifications then
                notifications.Show(text, kind)
        end
end

--------------------------------------------------------------------
-- Card rendering
--------------------------------------------------------------------

local function dotRow(parent: Instance, colors: { Color3 }, caughtCount: number, yOffset: number)
        local spacing = 16
        local startX = 10
        for i = 1, #colors do
                local caught = i <= caughtCount
                local dot = frame({
                        Name = "Dot",
                        Size = UDim2.new(0, 11, 0, 11),
                        Position = UDim2.new(0, startX + (i - 1) * spacing, 0, yOffset),
                        BackgroundColor3 = colors[i],
                        BackgroundTransparency = 0.1,
                        Parent = parent,
                })
                mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = dot })
                if not caught then
                        dot.BackgroundTransparency = 0.85
                        dot.Size = UDim2.new(0, 7, 0, 7)
                end
        end
end

local function renderCards(snapshot: { [string]: any })
        -- wipe children
        for _, child in ipairs(grid:GetChildren()) do
                if child:IsA("Frame") then
                        child:Destroy()
                end
        end
        local byId: { [number]: { [string]: any } } = {}
        if type(snapshot.Species) == "table" then
                for _, entry in ipairs(snapshot.Species) do
                        if type(entry) == "table" then
                                byId[entry.Id] = entry
                        end
                end
        end

        local cardWidth = 186
        local cardHeight = 92
        local columns = 3
        local padX = 10
        local padY = 8

        for index, species in ipairs(Config.Species) do
                local col = (index - 1) % columns
                local row = math.floor((index - 1) / columns)
                local card = frame({
                        Name = "Card",
                        Size = UDim2.new(0, cardWidth, 0, cardHeight),
                        Position = UDim2.new(0, col * (cardWidth + padX), 0, row * (cardHeight + padY)),
                        BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                        Parent = grid,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = card })

                local entry = byId[species.Id]
                local discovered = entry ~= nil

                local nameText = "???"
                local nameColor = Color3.fromRGB(90, 92, 96)
                if discovered then
                        nameText = species.Name
                        nameColor = Util.RarityColor(species.Rarity)
                end
                label({
                        Name = "Name",
                        Size = UDim2.new(0.72, 0, 0, 22),
                        Position = UDim2.new(0, 8, 0, 6),
                        BackgroundTransparency = 1,
                        Text = nameText,
                        TextColor3 = nameColor,
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        Parent = card,
                })
                label({
                        Name = "Zone",
                        Size = UDim2.new(0.26, 0, 0, 16),
                        Position = UDim2.new(1, -52, 0, 7),
                        BackgroundTransparency = 1,
                        Text = "Z" .. tostring(species.Zone),
                        TextColor3 = THEME.MutedText,
                        TextScaled = true,
                        Font = Enum.Font.Gotham,
                        Parent = card,
                })

                if discovered then
                        -- dots: how many of the 5 sizes / 5 materials were caught
                        local sizesCount = #entry.Sizes
                        local materialsCount = #entry.Materials
                        label({
                                Name = "Tags",
                                Size = UDim2.new(1, -86, 0, 14),
                                Position = UDim2.new(0, 8, 0, 30),
                                BackgroundTransparency = 1,
                                Text = "TAILLES   MATERIAUX",
                                TextColor3 = THEME.MutedText,
                                TextSize = 10,
                                Font = Enum.Font.Gotham,
                                TextXAlignment = Enum.TextXAlignment.Left,
                                Parent = card,
                        })
                        dotRow(card, SIZE_DOT_COLORS, sizesCount, 48)
                        dotRow(card, MATERIAL_DOT_COLORS, materialsCount, 64)
                        label({
                                Name = "Count",
                                Size = UDim2.new(0.35, 0, 0, 14),
                                Position = UDim2.new(1, -58, 0, 62),
                                BackgroundTransparency = 1,
                                Text = "x" .. tostring(entry.Count),
                                TextColor3 = THEME.PanelText,
                                TextSize = 12,
                                Font = Enum.Font.GothamBold,
                                TextXAlignment = Enum.TextXAlignment.Right,
                                Parent = card,
                        })
                else
                        label({
                                Name = "Undiscovered",
                                Size = UDim2.new(1, -16, 0, 34),
                                Position = UDim2.new(0, 8, 1, -40),
                                BackgroundTransparency = 1,
                                Text = "Pas encore capture",
                                TextColor3 = Color3.fromRGB(105, 108, 112),
                                TextSize = 12,
                                Font = Enum.Font.Gotham,
                                Parent = card,
                })
                end
        end

        local rows = math.ceil(#Config.Species / columns)
        grid.CanvasSize = UDim2.new(0, 0, 0, rows * (cardHeight + padY) + 8)
end

--------------------------------------------------------------------
-- Header + milestones
--------------------------------------------------------------------

local function renderHeader(snapshot: { [string]: any })
        local speciesCount = tonumber(snapshot.SpeciesCount) or 0
        local variantCount = tonumber(snapshot.VariantCount) or 0
        headerStats.Text = string.format("%d / %d especes   -   %d variantes", speciesCount, #Config.Species, variantCount)

        local parts: { string } = {}
        for _, def in ipairs(Config.Bestiary.Milestones) do
                local key = nil
                local labelName = nil
                if def.Species then
                        key = "s" .. tostring(def.Species)
                        labelName = tostring(def.Species) .. " especes"
                else
                        key = "v" .. tostring(def.Variants)
                        labelName = tostring(def.Variants) .. " variantes"
                end
                local unlocked = false
                if type(snapshot.Milestones) == "table" then
                        unlocked = snapshot.Milestones[key] == true
                end
                local mark = "[ ]"
                if unlocked then
                        mark = "[x]"
                end
                table.insert(parts, mark .. " " .. labelName)
        end
        milestoneBar.Text = table.concat(parts, "   ")
end

local function render()
        local snapshot = lastSnapshot
        if type(snapshot) ~= "table" then
                return
        end
        renderHeader(snapshot)
        renderCards(snapshot)
end

local function fetch()
        local rf = Services.RemoteService.Function(Config.Remotes.RF_GetBestiary)
        local ok, result = pcall(function()
                return rf:InvokeServer()
        end)
        if ok and type(result) == "table" then
                lastSnapshot = result
                if visible then
                        render()
                end
        end
end

--------------------------------------------------------------------
-- Panel + HUD button
--------------------------------------------------------------------

function CodexUI.Toggle()
        visible = not visible
        panel.Visible = visible
        if visible then
                fetch()
        end
end

function CodexUI.SetVisible(value: boolean)
        visible = value
        panel.Visible = value
        if visible then
                fetch()
        end
end

local function buildPanel()
        panel = frame({
                Name = "CodexPanel",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Size = UDim2.new(0, 620, 0, 500),
                BackgroundColor3 = THEME.Background,
                BackgroundTransparency = 0.08,
                Visible = false,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 12), Parent = panel })
        mk("UIStroke", { Color = THEME.Accent, Thickness = 2, Transparency = 0.2, Parent = panel })

        label({
                Name = "Title",
                Size = UDim2.new(0.5, 0, 0, 34),
                Position = UDim2.new(0, 16, 0, 6),
                BackgroundTransparency = 1,
                Text = "CODEX",
                TextColor3 = THEME.Accent,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = panel,
        })
        headerStats = label({
                Name = "Stats",
                Size = UDim2.new(0.5, -16, 0, 26),
                Position = UDim2.new(0.5, 0, 0, 10),
                BackgroundTransparency = 1,
                Text = "0 / 24 especes",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                TextXAlignment = Enum.TextXAlignment.Right,
                Parent = panel,
        })
        milestoneBar = label({
                Name = "Milestones",
                Size = UDim2.new(1, -32, 0, 18),
                Position = UDim2.new(0, 16, 0, 40),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = THEME.MutedText,
                TextSize = 12,
                Font = Enum.Font.Gotham,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = panel,
        })

        grid = mk("ScrollingFrame", {
                Name = "Grid",
                Size = UDim2.new(1, -24, 1, -102),
                Position = UDim2.new(0, 12, 0, 64),
                BackgroundTransparency = 1,
                ScrollBarThickness = 4,
                CanvasSize = UDim2.new(0, 0, 0, 0),
                Parent = panel,
        }) :: ScrollingFrame
        mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = grid })

        local close = button({
                Name = "Close",
                Size = UDim2.new(0, 90, 0, 30),
                Position = UDim2.new(1, -106, 1, -40),
                BackgroundColor3 = Color3.fromRGB(60, 58, 55),
                Text = "FERMER (C)",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                Parent = panel,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = close })
        close.MouseButton1Click:Connect(function()
                CodexUI.SetVisible(false)
        end)
end

local function buildHudButton()
        hudButton = button({
                Name = "CodexButton",
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, -12, 0, 194),
                Size = UDim2.new(0, 120, 0, 34),
                BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                Text = "CODEX (C)",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = hudButton })
        mk("UIStroke", { Color = THEME.AccentDark, Thickness = 1.5, Transparency = 0.35, Parent = hudButton })
        hudButton.MouseButton1Click:Connect(function()
                CodexUI.Toggle()
        end)
end

local function bindViewportSignals()
        local camera = workspace.CurrentCamera
        local function applyScale()
                if camera then
                        viewportScale.Scale = math.clamp(camera.ViewportSize.X / 1280, 0.72, 1)
                end
        end
        applyScale()
        if camera then
                camera:GetPropertyChangedSignal("ViewportSize"):Connect(applyScale)
        end
        workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
                local newCamera = workspace.CurrentCamera
                if newCamera then
                        newCamera:GetPropertyChangedSignal("ViewportSize"):Connect(applyScale)
                end
                applyScale()
        end)
end

--------------------------------------------------------------------
-- Init / Start
--------------------------------------------------------------------

function CodexUI.Init(services: { [string]: any })
        Services = services
        gui = mk("ScreenGui", {
                Name = "WaveHuntCodex",
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                DisplayOrder = 1,
                Parent = player:WaitForChild("PlayerGui"),
        })
        viewportScale = mk("UIScale", { Scale = 1, Parent = gui }) :: UIScale
        buildHudButton()
        buildPanel()
        bindViewportSignals()
end

function CodexUI.Start()
        -- live codex updates while the panel is open
        Services.RemoteService.Event(Config.Remotes.RE_BestiaryUpdated).OnClientEvent:Connect(function(payload)
                if type(payload) ~= "table" then
                        return
                end
                lastSnapshot = payload
                if visible then
                        render()
                end
        end)

        -- C toggles the codex
        UserInputService.InputBegan:Connect(function(input, processed)
                if processed then
                        return
                end
                if input.KeyCode == Enum.KeyCode.C then
                        CodexUI.Toggle()
                end
        end)
end

return CodexUI
