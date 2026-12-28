--!strict
-- WAVE HUNT — CodexUI: the bestiary panel, rebuilt on the design system.
--
-- A collection interface players keep returning to, so it gets real
-- collection UX:
--   - species progress bar (animated) + variant chip in the header
--   - milestone chips (Config.Bestiary.Milestones) with unlocked styling
--   - zone filter chips (TOUTES + one per Config.Zones)
--   - rarity-colored cards; undiscovered species render as dark "???" silhouettes
--   - size dots (5) + material dots (5) filled by real server data
--   - click a discovered card for a detail strip (rarity, zone, variants,
--     catches, value) — data straight from the snapshot + Config, never invented
--   - staggered card entrance, Motion-driven open/close
--   - Dock entry (CODEX) + C key + ESC; backdrop click closes
--
-- Data contract (docs/INTERFACES.md) is unchanged:
--   RF_GetBestiary() -> {
--     Species = { { Id, Sizes = {n}, Materials = {n}, Count } },
--     SpeciesCount, VariantCount, Milestones = { [key] = true } }
--   RE_BestiaryUpdated pushes the same shape on new discoveries.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local Modules = script.Parent
local DesignTokens = require(Modules:WaitForChild("DesignTokens"))
local Motion = require(Modules:WaitForChild("Motion"))
local UIComponents = require(Modules:WaitForChild("UIComponents"))
local Responsive = require(Modules:WaitForChild("Responsive"))
local Dock = require(Modules:WaitForChild("Dock"))

local D = DesignTokens

local CodexUI = {}

local Services: { [string]: any } = {}

local player = Players.LocalPlayer

local mk = Util.Make

local gui: ScreenGui
local backdrop: Frame
local panel: Frame
local statsLabel: TextLabel
local speciesProgress: Frame
local variantChip: { [string]: any }
local milestoneStrip: Frame
local filterStrip: Frame
local detailStrip: Frame
local grid: ScrollingFrame

local visible = false
local lastSnapshot: { [string]: any }? = nil
local filterZone = 0 -- 0 = all zones
local lastCards: { Instance } = {}
local playClick: () -> ()

-- dot palettes (kept from the original identity: size = neutral ramp,
-- material = the four Config material colors)
local SIZE_DOT_COLORS = {
        D.Color.Surface4,
        Color3.fromRGB(150, 155, 160),
        Color3.fromRGB(185, 190, 195),
        Color3.fromRGB(220, 225, 228),
        Color3.fromRGB(245, 248, 250),
}
local MATERIAL_DOT_COLORS = {
        D.Color.Surface4,
        D.Color.Silver,
        D.Color.Gold,
        D.Color.Ruby,
        D.Color.Prism,
}

local function label(props: { [string]: any }): TextLabel
        return mk("TextLabel", props) :: TextLabel
end

local function frame(props: { [string]: any }): Frame
        return mk("Frame", props) :: Frame
end

local function rarityColor(rarity: string): Color3
        local color = D.Rarity[rarity]
        if color == nil then
                color = Util.RarityColor(rarity)
        end
        return color
end

--------------------------------------------------------------------
-- Filtering + detail
--------------------------------------------------------------------

local function speciesEntry(snapshot: { [string]: any }, speciesId: number): { [string]: any }?
        local speciesTable = snapshot.Species
        if type(speciesTable) ~= "table" then
                return nil
        end
        for _, entry in ipairs(speciesTable) do
                if type(entry) == "table" and entry.Id == speciesId then
                        return entry
                end
        end
        return nil
end

local function renderDetail(species: { [string]: any }, entry: { [string]: any }?)
        if detailStrip == nil then
                return
        end
        for _, child in ipairs(detailStrip:GetChildren()) do
                if child:IsA("GuiObject") then
                        child:Destroy()
                end
        end
        if species == nil then
                detailStrip.Visible = false
                return
        end
        local color = rarityColor(species.Rarity)
        detailStrip.Visible = true

        local name = label({
                Name = "DetailName",
                Position = UDim2.new(0, D.Space.M, 0, 8),
                Size = UDim2.new(0.5, -2 * D.Space.M, 0, 24),
                BackgroundTransparency = 1,
                Text = species.Name,
                TextColor3 = color,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 5,
                Parent = detailStrip,
        })
        UIComponents.ApplyFont(name, "Title")

        local zoneName = "Zone ?"
        local zoneDef = Config.Zones[species.Zone]
        if type(zoneDef) == "table" and zoneDef.Name ~= nil then
                zoneName = tostring(zoneDef.Name)
        end

        local sizesCount = 0
        local materialsCount = 0
        local caught = 0
        if entry ~= nil then
                sizesCount = #entry.Sizes
                materialsCount = #entry.Materials
                caught = entry.Count
        end

        local meta = label({
                Name = "DetailMeta",
                Position = UDim2.new(0, D.Space.M, 0, 34),
                Size = UDim2.new(1, -2 * D.Space.M, 0, 18),
                BackgroundTransparency = 1,
                Text = string.format(
                        "%s  -  %s  -  Valeur de base %s $",
                        string.upper(species.Rarity),
                        zoneName,
                        Util.Short(species.Value)
                ),
                TextColor3 = D.Color.TextMuted,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 5,
                Parent = detailStrip,
        })
        UIComponents.ApplyFont(meta, "Caption")

        local variantLine = "Capture la pour remplir la ligne"
        if entry ~= nil then
                variantLine = string.format(
                        "Captures %d   -   Tailles %d/5   -   Materiaux %d/5   =   %d variantes vues",
                        caught,
                        math.min(sizesCount, 5),
                        math.min(materialsCount, 5),
                        math.min(sizesCount, 5) * math.min(materialsCount, 5)
                )
        end
        local variants = label({
                Name = "DetailVariants",
                Position = UDim2.new(0, D.Space.M, 0, 54),
                Size = UDim2.new(1, -2 * D.Space.M, 0, 18),
                BackgroundTransparency = 1,
                Text = variantLine,
                TextColor3 = entry ~= nil and D.Color.Text or D.Color.TextFaint,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 5,
                Parent = detailStrip,
        })
        UIComponents.ApplyFont(variants, "Caption")

        Motion.Play(detailStrip, { BackgroundTransparency = 0.02 }, "Enter", "DetailIn")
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
                        ZIndex = 4,
                        Parent = parent,
                })
                mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = dot })
                if not caught then
                        dot.BackgroundTransparency = 0.85
                        dot.Size = UDim2.new(0, 7, 0, 7)
                        dot.Position = UDim2.new(0, startX + (i - 1) * spacing + 2, 0, yOffset + 2)
                end
        end
end

local function renderCards(snapshot: { [string]: any })
        -- wipe children
        for _, child in ipairs(grid:GetChildren()) do
                if child:IsA("GuiObject") then
                        child:Destroy()
                end
        end
        lastCards = {}

        local cardWidth = 196
        local cardHeight = 104
        local columns = 3
        local padX = 10
        local padY = 10

        local index = 0
        for _, species in ipairs(Config.Species) do
                if filterZone ~= 0 and species.Zone ~= filterZone then
                        continue
                end
                index += 1
                local col = (index - 1) % columns
                local row = math.floor((index - 1) / columns)
                local entry = speciesEntry(snapshot, species.Id)
                local discovered = entry ~= nil
                local color = rarityColor(species.Rarity)

                local card = UIComponents.Card({
                        Name = "CodexCard",
                        Accent = discovered == true and color or D.Color.Surface4,
                        Parent = grid,
                })
                card.Size = UDim2.new(0, cardWidth, 0, cardHeight)
                card.Position = UDim2.new(0, col * (cardWidth + padX), 0, row * (cardHeight + padY))
                card.BackgroundColor3 = D.Color.Surface2
                if not discovered then
                        card.BackgroundTransparency = 0.35
                end
                -- layout-safe entrance scale (populated by the stagger below)
                local cardScale = Instance.new("UIScale")
                cardScale.Name = "PanelScale"
                cardScale.Scale = 0.92
                cardScale.Parent = card

                local nameText = "???"
                local nameColor = D.Color.TextFaint
                if discovered then
                        nameText = species.Name
                        nameColor = color
                end
                local nameLabel = label({
                        Name = "Name",
                        Size = UDim2.new(1, -44, 0, 22),
                        Position = UDim2.new(0, 12, 0, 8),
                        BackgroundTransparency = 1,
                        Text = nameText,
                        TextColor3 = nameColor,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        TextTruncate = Enum.TextTruncate.AtEnd,
                        ZIndex = 4,
                        Parent = card,
                })
                UIComponents.ApplyFont(nameLabel, "Subhead")

                local zoneLabel = label({
                        Name = "Zone",
                        AnchorPoint = Vector2.new(1, 0),
                        Position = UDim2.new(1, -10, 0, 10),
                        Size = UDim2.new(0, 26, 0, 16),
                        BackgroundTransparency = 1,
                        Text = "Z" .. tostring(species.Zone),
                        TextColor3 = D.Color.TextFaint,
                        TextXAlignment = Enum.TextXAlignment.Right,
                        ZIndex = 4,
                        Parent = card,
                })
                UIComponents.ApplyFont(zoneLabel, "Micro")

                if discovered then
                        local sizesCount = #entry.Sizes
                        local materialsCount = #entry.Materials
                        local tagLine = label({
                                Name = "Tags",
                                Size = UDim2.new(1, -24, 0, 12),
                                Position = UDim2.new(0, 12, 0, 34),
                                BackgroundTransparency = 1,
                                Text = "TAILLES   MATERIAUX",
                                TextColor3 = D.Color.TextFaint,
                                TextXAlignment = Enum.TextXAlignment.Left,
                                ZIndex = 4,
                                Parent = card,
                        })
                        UIComponents.ApplyFont(tagLine, "Micro")
                        dotRow(card, SIZE_DOT_COLORS, sizesCount, 50)
                        dotRow(card, MATERIAL_DOT_COLORS, materialsCount, 66)
                        local countLabel = label({
                                Name = "Count",
                                AnchorPoint = Vector2.new(1, 1),
                                Position = UDim2.new(1, -10, 1, -8),
                                Size = UDim2.new(0, 60, 0, 16),
                                BackgroundTransparency = 1,
                                Text = "x" .. tostring(entry.Count),
                                TextColor3 = D.Color.Text,
                                TextXAlignment = Enum.TextXAlignment.Right,
                                ZIndex = 4,
                                Parent = card,
                        })
                        UIComponents.ApplyFont(countLabel, "Caption")
                        countLabel.Font = D.Font.Mono
                else
                        local hint = label({
                                Name = "Undiscovered",
                                Size = UDim2.new(1, -24, 0, 34),
                                Position = UDim2.new(0, 12, 1, -44),
                                BackgroundTransparency = 1,
                                Text = "Pas encore capture",
                                TextColor3 = D.Color.TextFaint,
                                TextXAlignment = Enum.TextXAlignment.Left,
                                ZIndex = 4,
                                Parent = card,
                        })
                        UIComponents.ApplyFont(hint, "Caption")
                end

                -- click for the detail strip (discovered cards only)
                local hit = mk("TextButton", {
                        Name = "Hit",
                        Size = UDim2.new(1, 0, 1, 0),
                        BackgroundTransparency = 1,
                        Text = "",
                        ZIndex = 6,
                        Parent = card,
                }) :: TextButton
                Motion.Press(hit)
                hit.MouseButton1Click:Connect(function()
                        if discovered then
                                renderDetail(species, entry)
                        else
                                renderDetail(species, nil)
                        end
                end)

                table.insert(lastCards, card)
        end

        local rows = math.ceil(math.max(index, 1) / columns)
        grid.CanvasSize = UDim2.new(0, 0, 0, rows * (cardHeight + padY) + 8)

        -- staggered entrance (layout-safe UIScale pops)
        Motion.Stagger(lastCards, function(card: Instance)
                local scale = card:FindFirstChild("PanelScale") :: UIScale?
                if scale ~= nil then
                        Motion.Play(scale :: Instance, { Scale = 1 }, "Pop", "CardIn")
                end
        end)
end

--------------------------------------------------------------------
-- Header + milestones + filters
--------------------------------------------------------------------

local function renderHeader(snapshot: { [string]: any })
        local speciesCount = tonumber(snapshot.SpeciesCount) or 0
        local variantCount = tonumber(snapshot.VariantCount) or 0
        local total = #Config.Species
        statsLabel.Text = string.format("%d / %d especes  -  %d variantes vues", speciesCount, total, variantCount)
        if speciesProgress.Parent ~= nil then
                Motion.Fill(speciesProgress, math.clamp(speciesCount / math.max(total, 1), 0, 1), "CodexProgress")
        end
        if variantChip.Text ~= nil then
                variantChip.Text.Text = "VARIANTES " .. tostring(variantCount)
        end
end

local function buildMilestoneChips(snapshot: { [string]: any })
        for _, child in ipairs(milestoneStrip:GetChildren()) do
                if child:IsA("GuiObject") then
                        child:Destroy()
                end
        end
        local unlockedCount = 0
        for index, def in ipairs(Config.Bestiary.Milestones) do
                local key = ""
                local chipText = ""
                if def.Species ~= nil then
                        key = "s" .. tostring(def.Species)
                        chipText = tostring(def.Species) .. " ESPECES"
                else
                        key = "v" .. tostring(def.Variants)
                        chipText = tostring(def.Variants) .. " VARIANTES"
                end
                local unlocked = false
                if type(snapshot.Milestones) == "table" then
                        unlocked = snapshot.Milestones[key] == true
                end
                if unlocked then
                        unlockedCount += 1
                end
                UIComponents.Chip({
                        Name = "Milestone",
                        Text = chipText,
                        BackgroundColor = unlocked == true and D.Color.Accent or D.Color.Surface2,
                        TextColor = unlocked == true and D.Color.TextOnAccent or D.Color.TextFaint,
                        Accent = unlocked == true and D.Color.AccentGlow or nil,
                        LayoutOrder = index,
                        Parent = milestoneStrip,
                })
        end
        return unlockedCount
end

local function buildFilterChips()
        for _, child in ipairs(filterStrip:GetChildren()) do
                if child:IsA("GuiObject") then
                        child:Destroy()
                end
        end
        mk("UIListLayout", {
                Padding = UDim.new(0, 6),
                FillDirection = Enum.FillDirection.Horizontal,
                SortOrder = Enum.SortOrder.LayoutOrder,
                Parent = filterStrip,
        })

        local function zoneChip(chipText: string, zoneValue: number, order: number)
                local active = filterZone == zoneValue
                local chip = UIComponents.Chip({
                        Name = "Filter_" .. tostring(zoneValue),
                        Text = chipText,
                        BackgroundColor = active == true and D.Color.Primary or D.Color.Surface2,
                        TextColor = active == true and Color3.new(1, 1, 1) or D.Color.TextMuted,
                        LayoutOrder = order,
                        Parent = filterStrip,
                })
                local hit = mk("TextButton", {
                        Name = "Hit",
                        Size = UDim2.new(1, 0, 1, 0),
                        BackgroundTransparency = 1,
                        Text = "",
                        ZIndex = 5,
                        Parent = chip.Root,
                }) :: TextButton
                Motion.Press(hit)
                hit.MouseButton1Click:Connect(function()
                        if filterZone ~= zoneValue then
                                filterZone = zoneValue
                                playClick()
                                local snapshot = lastSnapshot
                                if type(snapshot) == "table" then
                                        buildFilterChips()
                                        renderCards(snapshot)
                                end
                        end
                end)
        end

        zoneChip("TOUTES", 0, 0)
        for zoneIndex = 1, Config.Game.ZoneCount do
                local zoneDef = Config.Zones[zoneIndex]
                local name = "Z" .. tostring(zoneIndex)
                if type(zoneDef) == "table" and zoneDef.Name ~= nil then
                        name = tostring(zoneDef.Name)
                end
                zoneChip(string.upper(name), zoneIndex, zoneIndex)
        end
end

playClick = function()
        if Services.SoundController then
                Services.SoundController.Play("Click", 1.0, 0.5)
        end
end

--------------------------------------------------------------------
-- Render pipeline
--------------------------------------------------------------------

local function render()
        local snapshot = lastSnapshot
        if type(snapshot) ~= "table" then
                return
        end
        renderHeader(snapshot)
        buildMilestoneChips(snapshot)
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
-- Open / close (backdrop + Motion inside this ScreenGui)
--------------------------------------------------------------------

local function setBackdropShow(show: boolean)
        if show then
                backdrop.Visible = true
                Motion.Play(backdrop, { BackgroundTransparency = 0.42 }, "Enter", "CodexBackdrop")
        else
                Motion.Play(backdrop, { BackgroundTransparency = 1 }, "Exit", "CodexBackdrop")
                task.delay(D.Motion.Duration.Quick, function()
                        if not visible then
                                backdrop.Visible = false
                        end
                end)
        end
end

function CodexUI.Toggle()
        if visible then
                CodexUI.SetVisible(false)
        else
                CodexUI.SetVisible(true)
        end
end

function CodexUI.SetVisible(value: boolean)
        local target = value == true
        if visible == target then
                return
        end
        visible = target
        Dock.SetOpen("Codex", visible)
        if visible then
                -- cross-family exclusivity: close any open shop-family panel
                if Services.UIController ~= nil then
                        Services.UIController.ClosePanels()
                end
                setBackdropShow(true)
                panel.Visible = true
                Motion.EnterPanel(panel)
                fetch()
        else
                setBackdropShow(false)
                Motion.ExitPanel(panel)
                detailStrip.Visible = false
        end
end

--------------------------------------------------------------------
-- Build
--------------------------------------------------------------------

local function buildBackdropLayer()
        backdrop = frame({
                Name = "CodexBackdrop",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundColor3 = Color3.new(0, 0, 0),
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 1,
                Parent = gui,
        })
        local closer = mk("TextButton", {
                Name = "Closer",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "",
                ZIndex = 1,
                Parent = backdrop,
        }) :: TextButton
        closer.MouseButton1Click:Connect(function()
                CodexUI.SetVisible(false)
        end)
end

local function buildPanel()
        local shell = UIComponents.Panel({
                Name = "CodexPanel",
                Title = "CODEX",
                Size = UDim2.new(0, D.Metrics.Panel.CodexWidth + 40, 0, D.Metrics.Panel.CodexHeight + 60),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Parent = gui,
        })
        panel = shell.Root
        shell.Close.MouseButton1Click:Connect(function()
                CodexUI.SetVisible(false)
        end)

        -- header stats (right side of the header)
        statsLabel = label({
                Name = "Stats",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -48, 0.5, 0),
                Size = UDim2.new(0, 250, 0, 22),
                BackgroundTransparency = 1,
                Text = "0 / 24 especes",
                TextColor3 = D.Color.Text,
                TextXAlignment = Enum.TextXAlignment.Right,
                ZIndex = 3,
                Parent = panel,
        })
        UIComponents.ApplyFont(statsLabel, "Caption")

        local progress = UIComponents.ProgressBar({
                Name = "SpeciesProgress",
                Position = UDim2.new(0, D.Space.L, 0, D.Metrics.Panel.Header + 6),
                Size = UDim2.new(1, -2 * D.Space.L - 130, 0, 8),
                FillColor = D.Color.Accent,
                Parent = panel,
                Z = 3,
        })
        speciesProgress = progress.Fill

        variantChip = UIComponents.Chip({
                Name = "VariantChip",
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, -D.Space.L, 0, D.Metrics.Panel.Header + 2),
                Size = UDim2.new(0, 120, 0, 18),
                Text = "VARIANTES 0",
                TextColor = D.Color.Text,
                Parent = panel,
        })

        milestoneStrip = frame({
                Name = "Milestones",
                Position = UDim2.new(0, D.Space.L, 0, D.Metrics.Panel.Header + 22),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 22),
                BackgroundTransparency = 1,
                ZIndex = 3,
                Parent = panel,
        }) :: Frame
        mk("UIListLayout", {
                Padding = UDim.new(0, 6),
                FillDirection = Enum.FillDirection.Horizontal,
                SortOrder = Enum.SortOrder.LayoutOrder,
                Parent = milestoneStrip,
        })

        filterStrip = frame({
                Name = "Filters",
                Position = UDim2.new(0, D.Space.L, 0, D.Metrics.Panel.Header + 50),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 24),
                BackgroundTransparency = 1,
                ZIndex = 3,
                Parent = panel,
        }) :: Frame
        buildFilterChips()

        grid = mk("ScrollingFrame", {
                Name = "Grid",
                Position = UDim2.new(0, D.Space.L, 0, D.Metrics.Panel.Header + 82),
                Size = UDim2.new(1, -2 * D.Space.L, 1, -(D.Metrics.Panel.Header + 82 + 116)),
                BackgroundTransparency = 1,
                ScrollBarThickness = 4,
                ScrollBarImageColor3 = D.Color.AccentDark,
                CanvasSize = UDim2.new(0, 0, 0, 0),
                ZIndex = 3,
                Parent = panel,
        }) :: ScrollingFrame

        -- detail strip (bottom of the panel)
        detailStrip = frame({
                Name = "Detail",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, D.Space.L, 1, -D.Space.M),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 84),
                BackgroundColor3 = D.Color.Surface2,
                BackgroundTransparency = 0.02,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 4,
                Parent = panel,
        }) :: Frame
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = detailStrip })
        mk("UIStroke", {
                Color = D.Color.AccentDark,
                Thickness = D.Stroke.Hairline,
                Transparency = 0.4,
                Parent = detailStrip,
        })
end

--------------------------------------------------------------------
-- Init / Start
--------------------------------------------------------------------

function CodexUI.Init(services: { [string]: any })
        if gui ~= nil then
                return
        end
        Services = services
        gui = mk("ScreenGui", {
                Name = "WaveHuntCodex",
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                DisplayOrder = D.Layer.Panel, -- same layer as other panels
                Parent = player:WaitForChild("PlayerGui"),
        }) :: ScreenGui
        Responsive.Apply(gui)
        buildBackdropLayer()
        buildPanel()

        Dock.Register({
                Key = "Codex",
                Label = "CODEX",
                Hotkey = "C",
                Order = 4,
                Accent = D.Color.Ruby,
                OnToggle = function()
                        CodexUI.Toggle()
                end,
        })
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

        -- C toggles the codex; ESC closes whichever panel family is on top
        UserInputService.InputBegan:Connect(function(input, processed)
                if processed then
                        return
                end
                if input.KeyCode == Enum.KeyCode.C then
                        CodexUI.Toggle()
                elseif input.KeyCode == Enum.KeyCode.Escape and visible then
                        CodexUI.SetVisible(false)
                end
        end)
end

return CodexUI
