--!strict
-- WAVE HUNT — CodexUI v2: the bestiary, rebuilt as the game's flagship
-- collection interface.
--
--   - header: book glyph + CODEX + live species/variant counters + animated
--     collection progress
--   - milestone chips (auto-width, unlocked styling) with REAL unlock
--     detection: crossing a milestone fires an in-panel celebration banner
--   - zone filter chips colored with each zone's real Accent; sort toggle
--     (PAR ZONE / PAR RARETE) reshuffles the grid
--   - species cards: rarity rail + rarity-tinted surface + creature mark
--     (real archetype + body colors from Config); undiscovered species render
--     as dark silhouettes with a lock hint — never a fake name or number
--   - size/material dot rows + catch count filled by real server data
--   - detail strip: ViewportFrame creature preview (procedural low-poly model
--     from the real species definition) + stat rows + zone chip
--   - staggered card entrance, Motion-driven open/close
--   - Dock entry (CODEX) + C key + ESC; backdrop click closes; open state is
--     reported to UIController so world-FX suppression stays exact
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
local Icons = require(Modules:WaitForChild("Icons"))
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
local milestoneStrip: Frame
local filterStrip: Frame
local detailStrip: Frame
local detailPreview: ViewportFrame
local grid: ScrollingFrame
local milestoneBanner: Frame
local milestoneBannerLabel: TextLabel
local milestoneBannerStop: (() -> ())? = nil

local visible = false
local lastSnapshot: { [string]: any }? = nil
local lastMilestones: { [string]: boolean } = {}
local filterZone = 0 -- 0 = all zones
local sortMode = "Zone" -- "Zone" | "Rarity"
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
-- Sorting + species order
--------------------------------------------------------------------

local function sortedSpecies(): { { [string]: any } }
        local list = {}
        for _, species in ipairs(Config.Species) do
                table.insert(list, species)
        end
        if sortMode == "Rarity" then
                local rank: { [string]: number } = {}
                for index, name in ipairs(D.RarityOrder) do
                        rank[name] = index
                end
                table.sort(list, function(a, b)
                        local ra = rank[a.Rarity] or 99
                        local rb = rank[b.Rarity] or 99
                        if ra ~= rb then
                                return ra < rb
                        end
                        return (a.Id or 0) < (b.Id or 0)
                end)
        end
        return list
end

--------------------------------------------------------------------
-- Detail strip (v2: ViewportFrame preview + stat rows)
--------------------------------------------------------------------

-- Procedural low-poly creature for the ViewportFrame preview: real archetype
-- (Bird/Quad), real body/accent colors, real scale. Blocks only — exactly the
-- vocabulary of the game world. Inert in the headless harness (no renderer),
-- a genuine creature preview inside Roblox.
local function buildCreaturePreview(parent: Instance, species: { [string]: any })
        local world = mk("WorldModel", {
                Name = "CreatureModel",
                Parent = parent,
        })
        local body = species.Body or Color3.fromRGB(200, 200, 200)
        local accent = species.Accent or body
        local scale = species.Scale or 1

        local function part(props: { [string]: any }): BasePart
                return mk("Part", props) :: BasePart
        end
        local function place(p: BasePart, x: number, y: number, z: number, w: number, h: number, d: number, color: Color3)
                p.Size = Vector3.new(w, h, d) * scale
                p.Color = color
                p.Anchored = true
                p.CanCollide = false
                p.CanQuery = false
                p.CanTouch = false
                p.Material = Enum.Material.SmoothPlastic
                p.CFrame = CFrame.new(Vector3.new(x, y, z) * scale)
                p.Parent = world
        end

        if tostring(species.Archetype or "Quad") == "Bird" then
                place(part({ Name = "Body" }), 0, 0.9, 0, 1.0, 0.9, 1.2, body)
                place(part({ Name = "Head" }), 0.9, 1.4, 0, 0.5, 0.5, 0.5, body)
                place(part({ Name = "Beak" }), 1.25, 1.4, 0, 0.2, 0.2, 0.3, accent)
                place(part({ Name = "Wing" }), 0, 1.1, 0.7, 1.0, 0.25, 0.7, accent)
                place(part({ Name = "Leg1" }), 0.3, 0.35, 0, 0.15, 0.7, 0.15, accent)
                place(part({ Name = "Leg2" }), 0.3, 0.35, 0.3, 0.15, 0.7, 0.15, accent)
        else
                place(part({ Name = "Body" }), 0, 0.9, 0, 1.3, 0.8, 2.0, body)
                place(part({ Name = "Head" }), 1.0, 1.3, 0, 0.6, 0.6, 0.6, body)
                place(part({ Name = "Snout" }), 1.45, 1.1, 0, 0.3, 0.3, 0.4, accent)
                place(part({ Name = "HornL" }), 1.0, 1.7, 0.25, 0.15, 0.35, 0.15, accent)
                place(part({ Name = "HornR" }), 1.0, 1.7, -0.25, 0.15, 0.35, 0.15, accent)
                place(part({ Name = "Tail" }), -0.8, 1.1, 0, 0.25, 0.25, 0.7, accent)
                for _, legPos in ipairs({ { 0.5, 0.7 }, { 0.5, -0.7 }, { -0.5, 0.7 }, { -0.5, -0.7 } }) do
                        place(part({ Name = "Leg" }), legPos[1], 0.35, legPos[2], 0.22, 0.7, 0.22, body)
                end
        end
        return world
end

local function renderDetail(species: { [string]: any }, entry: { [string]: any }?)
        if detailStrip == nil then
                return
        end
        for _, child in ipairs(detailStrip:GetChildren()) do
                if child.Name ~= "Preview" then
                        child:Destroy()
                end
        end
        -- rebuild the preview model for this species (real definition)
        local preview = detailStrip:FindFirstChild("Preview")
        if preview ~= nil then
                for _, child in ipairs((preview :: Instance):GetChildren()) do
                        child:Destroy()
                end
                if species ~= nil then
                        buildCreaturePreview(preview :: Instance, species)
                end
        end
        if species == nil then
                detailStrip.Visible = false
                -- no selection: the grid reclaims the detail band — no dead
                -- strip of dark panel below the last row
                grid.Size = UDim2.new(1, -2 * D.Space.L, 1, -(D.Metrics.Panel.Header + 82 + 16))
                return
        end
        local color = rarityColor(species.Rarity)
        detailStrip.Visible = true
        grid.Size = UDim2.new(1, -2 * D.Space.L, 1, -(D.Metrics.Panel.Header + 82 + 116))

        local name = label({
                Name = "DetailName",
                Position = UDim2.new(0, 132, 0, 8),
                Size = UDim2.new(0.5, -140, 0, 24),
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
                Position = UDim2.new(0, 132, 0, 34),
                Size = UDim2.new(1, -148, 0, 18),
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
                Position = UDim2.new(0, 132, 0, 54),
                Size = UDim2.new(1, -148, 0, 18),
                BackgroundTransparency = 1,
                Text = variantLine,
                TextColor3 = entry ~= nil and D.Color.Text or D.Color.TextFaint,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 5,
                Parent = detailStrip,
        })
        UIComponents.ApplyFont(variants, "Caption")

        -- zone chip in the detail header (real zone accent)
        UIComponents.Chip({
                Name = "DetailZone",
                Text = zoneName,
                BackgroundColor = D.Color.Surface3,
                TextColor = D.Color.Text,
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, -D.Space.M, 0, 10),
                LayoutOrder = 4,
                Parent = detailStrip,
        })

        Motion.Play(detailStrip, { BackgroundTransparency = 0.02 }, "Enter", "DetailIn")
end

--------------------------------------------------------------------
-- Filtering + detail entry lookup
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

--------------------------------------------------------------------
-- Card rendering (v2: rarity-tinted + creature marks)
--------------------------------------------------------------------

local function dotRow(parent: Instance, colors: { Color3 }, caughtCount: number, yOffset: number, startX: number)
        local spacing = 16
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

        -- vertical collection cards, 4-up: the panel is 700px wide, so 4
        -- columns of 158 + 3 gutters of 10 = 662 fills the content band with
        -- no dead right gutter (the 3-up layout left ~50px of unused width)
        local cardWidth = 158
        local cardHeight = 130
        local columns = 4
        local padX = 10
        local padY = 10

        local index = 0
        for _, species in ipairs(sortedSpecies()) do
                if filterZone ~= 0 and species.Zone ~= filterZone then
                        continue
                end
                index += 1
                local col = (index - 1) % columns
                local row = math.floor((index - 1) / columns)
                local entry = speciesEntry(snapshot, species.Id)
                local discovered = entry ~= nil
                local color = rarityColor(species.Rarity)

                local cardShell = UIComponents.Card({
                        Name = "CodexCard",
                        Accent = discovered == true and color or D.Color.Surface4,
                        Parent = grid,
                })
                local card = cardShell.Root
                card.Size = UDim2.new(0, cardWidth, 0, cardHeight)
                card.Position = UDim2.new(0, col * (cardWidth + padX), 0, row * (cardHeight + padY))
                if discovered then
                        -- rarity tint over the base surface (subtle, readable)
                        card.BackgroundColor3 = color:Lerp(D.Color.Surface2, 0.78)
                else
                        card.BackgroundColor3 = D.Color.Surface2
                        card.BackgroundTransparency = 0.35
                end
                -- rarity rail on the left edge: rarity reads even on locked
                -- cards (real data — a visible LEGENDAIRE hole pulls collection)
                local rarityRail = frame({
                        Name = "RarityRail",
                        AnchorPoint = Vector2.new(0, 0.5),
                        Position = UDim2.new(0, 0, 0.5, 0),
                        Size = UDim2.new(0, 3, 1, -10),
                        BackgroundColor3 = color,
                        BackgroundTransparency = discovered == true and 0.2 or 0.55,
                        BorderSizePixel = 0,
                        ZIndex = 4,
                        Parent = card,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.S), Parent = rarityRail })
                -- layout-safe entrance scale (populated by the stagger below)
                local cardScale = Instance.new("UIScale")
                cardScale.Name = "PanelScale"
                cardScale.Scale = 0.92
                cardScale.Parent = card

                -- creature mark centered top: real archetype/colors when
                -- discovered, dark silhouette when locked
                local markChip = frame({
                        Name = "MarkChip",
                        AnchorPoint = Vector2.new(0.5, 0),
                        Position = UDim2.new(0.5, 0, 0, 10),
                        Size = UDim2.new(0, 44, 0, 44),
                        BackgroundColor3 = discovered == true and color or D.Color.Surface3,
                        BackgroundTransparency = 0.9,
                        BorderSizePixel = 0,
                        ZIndex = 3,
                        Parent = card,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = markChip })
                if discovered then
                        Icons.Creature(species, {
                                Name = "Icon_Creature",
                                Parent = markChip,
                                Position = UDim2.new(0.5, 0, 0.5, 0),
                                AnchorPoint = Vector2.new(0.5, 0.5),
                                Size = 34,
                                ZIndex = 4,
                        })
                else
                        Icons.Creature(species, {
                                Name = "Icon_Creature",
                                Parent = markChip,
                                Position = UDim2.new(0.5, 0, 0.5, 0),
                                AnchorPoint = Vector2.new(0.5, 0.5),
                                Size = 34,
                                Color = D.Color.Surface4,
                                ZIndex = 4,
                        })
                end

                local nameText = "???"
                local nameColor = D.Color.TextFaint
                if discovered then
                        nameText = species.Name
                        nameColor = color
                end
                local nameLabel = label({
                        Name = "Name",
                        AnchorPoint = Vector2.new(0.5, 0),
                        Position = UDim2.new(0.5, 0, 0, 58),
                        Size = UDim2.new(0, cardWidth - 14, 0, 20),
                        BackgroundTransparency = 1,
                        Text = nameText,
                        TextColor3 = nameColor,
                        ZIndex = 4,
                        Parent = card,
                })
                UIComponents.ApplyFont(nameLabel, "Subhead")

                -- one metadata line carries rarity + zone (the corner "Z1" tag
                -- and the mystery of what rarity is left to catch both live
                -- here now — real data either way)
                local meta = label({
                        Name = "Meta",
                        AnchorPoint = Vector2.new(0.5, 0),
                        Position = UDim2.new(0.5, 0, 0, 80),
                        Size = UDim2.new(0, cardWidth - 14, 0, 14),
                        BackgroundTransparency = 1,
                        Text = string.upper(species.Rarity) .. "  ·  Z" .. tostring(species.Zone),
                        TextColor3 = discovered == true and D.Color.TextMuted or D.Color.TextFaint,
                        ZIndex = 4,
                        Parent = card,
                })
                UIComponents.ApplyFont(meta, "Micro")

                if discovered then
                        local sizesCount = #entry.Sizes
                        local materialsCount = #entry.Materials
                        -- two centered dot rows: sizes then materials
                        local dotsSpan = 4 * 16
                        dotRow(card, SIZE_DOT_COLORS, sizesCount, 98, (cardWidth - dotsSpan) / 2)
                        dotRow(card, MATERIAL_DOT_COLORS, materialsCount, 114, (cardWidth - dotsSpan) / 2)
                        local countLabel = label({
                                Name = "Count",
                                AnchorPoint = Vector2.new(1, 1),
                                Position = UDim2.new(1, -8, 1, -4),
                                Size = UDim2.new(0, 44, 0, 16),
                                BackgroundTransparency = 1,
                                Text = "x" .. tostring(entry.Count),
                                TextColor3 = D.Color.Text,
                                TextXAlignment = Enum.TextXAlignment.Right,
                                ZIndex = 4,
                                Parent = card,
                        })
                        UIComponents.ApplyFont(countLabel, "Micro")
                        countLabel.Font = D.Font.Mono
                else
                        local hint = label({
                                Name = "Undiscovered",
                                AnchorPoint = Vector2.new(0.5, 0),
                                Position = UDim2.new(0.5, 0, 0, 100),
                                Size = UDim2.new(0, cardWidth - 16, 0, 14),
                                BackgroundTransparency = 1,
                                Text = "Pas encore capture",
                                TextColor3 = D.Color.TextFaint,
                                ZIndex = 4,
                                Parent = card,
                        })
                        UIComponents.ApplyFont(hint, "Micro")
                        Icons.Create("lock", {
                                Name = "LockMark",
                                Parent = card,
                                Position = UDim2.new(1, -8, 0, 6),
                                AnchorPoint = Vector2.new(0.5, 0.5),
                                Size = 11,
                                Color = D.Color.TextFaint,
                                ZIndex = 4,
                        })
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
        -- ONE source of truth for the counters: the header stats line carries
        -- both species and variant progress (the old floating "VARIANTES N"
        -- chip duplicated it and drifted)
        statsLabel.Text = string.format(
                "%d / %d especes  ·  %d variantes vues",
                speciesCount,
                total,
                variantCount
        )
        if speciesProgress.Parent ~= nil then
                Motion.Fill(speciesProgress, math.clamp(speciesCount / math.max(total, 1), 0, 1), "CodexProgress")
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

-- REAL milestone detection: compare the previous unlocked set with the new
-- one; a new key = a real celebration moment (data driven, never invented).
local function checkMilestoneCelebration(snapshot: { [string]: any })
        if type(snapshot.Milestones) ~= "table" then
                return
        end
        local firstSeen = nil
        for key, value in pairs(snapshot.Milestones) do
                if value == true and lastMilestones[key] ~= true then
                        if firstSeen == nil then
                                firstSeen = key
                        end
                end
        end
        -- store the full current set
        lastMilestones = {}
        for key, value in pairs(snapshot.Milestones) do
                if value == true then
                        lastMilestones[key] = true
                end
        end
        if firstSeen ~= nil then
                local text = "PALIER DEBLOQUE"
                for _, def in ipairs(Config.Bestiary.Milestones) do
                        local key = def.Species ~= nil and ("s" .. tostring(def.Species)) or ("v" .. tostring(def.Variants))
                        if key == firstSeen then
                                text = def.Species ~= nil
                                        and ("PALIER : " .. tostring(def.Species) .. " ESPECES")
                                        or ("PALIER : " .. tostring(def.Variants) .. " VARIANTES")
                        end
                end
                milestoneBannerLabel.Text = text
                milestoneBanner.Visible = true
                playClick()
                if Services.SoundController ~= nil then
                        pcall(function()
                                Services.SoundController.Play("BigLuck", 1.0, 0.7)
                        end)
                end
                if milestoneBannerStop ~= nil then
                        milestoneBannerStop()
                end
                milestoneBannerStop = Motion.Cycle(
                        milestoneBanner,
                        { BackgroundTransparency = 0.06 },
                        { BackgroundTransparency = 0.22 },
                        0.4,
                        "MilestonePulse"
                )
                task.delay(2.6, function()
                        if milestoneBannerStop ~= nil then
                                milestoneBannerStop()
                                milestoneBannerStop = nil
                        end
                        if milestoneBanner.Parent ~= nil then
                                milestoneBanner.Visible = false
                        end
                end)
        end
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

        local function zoneChip(chipText: string, zoneValue: number, order: number, accent: Color3?)
                local active = filterZone == zoneValue
                local chip = UIComponents.Chip({
                        Name = "Filter_" .. tostring(zoneValue),
                        Text = chipText,
                        BackgroundColor = active == true and D.Color.Primary or D.Color.Surface2,
                        TextColor = active == true and Color3.new(1, 1, 1) or D.Color.TextMuted,
                        Accent = accent,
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

        zoneChip("TOUTES", 0, 0, nil)
        for zoneIndex = 1, Config.Game.ZoneCount do
                local zoneDef = Config.Zones[zoneIndex]
                local name = "Z" .. tostring(zoneIndex)
                local accent: Color3? = nil
                if type(zoneDef) == "table" then
                        if zoneDef.Name ~= nil then
                                name = tostring(zoneDef.Name)
                        end
                        if zoneDef.Accent ~= nil then
                                accent = zoneDef.Accent
                        end
                end
                zoneChip(string.upper(name), zoneIndex, zoneIndex, accent)
        end

        -- sort toggle, visually DISCONNECTED from the zone filters: a hairline
        -- divider + a quiet chip labeled TRI : — never reads as a second
        -- selected filter (the old accent-yellow version did)
        local divider = frame({
                Name = "SortDivider",
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 0, 0.5, 0),
                Size = UDim2.new(0, 1, 0, 14),
                BackgroundColor3 = D.Color.Surface4,
                BorderSizePixel = 0,
                LayoutOrder = 80,
                ZIndex = 3,
                Parent = filterStrip,
        })
        local sortChip = UIComponents.Chip({
                Name = "SortChip",
                Text = "TRI : " .. (sortMode == "Rarity" and "RARETE" or "ZONE"),
                BackgroundColor = D.Color.Surface2,
                TextColor = D.Color.TextMuted,
                LayoutOrder = 90,
                Parent = filterStrip,
        })
        local sortHit = mk("TextButton", {
                Name = "Hit",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "",
                ZIndex = 5,
                Parent = sortChip.Root,
        }) :: TextButton
        Motion.Press(sortHit)
        sortHit.MouseButton1Click:Connect(function()
                if sortMode == "Zone" then
                        sortMode = "Rarity"
                else
                        sortMode = "Zone"
                end
                playClick()
                sortChip.Text.Text = "TRI : " .. (sortMode == "Rarity" and "RARETE" or "ZONE")
                local snapshot = lastSnapshot
                if type(snapshot) == "table" then
                        renderCards(snapshot)
                end
        end)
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
        -- report the open state so UIController can suppress world-FX + defer
        -- celebration alerts exactly while the codex owns the screen
        if Services.UIController ~= nil and Services.UIController.OnExternalPanel ~= nil then
                pcall(function()
                        Services.UIController.OnExternalPanel(visible)
                end)
        end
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
                Subtitle = "Collection des especes",
                Icon = "book",
                Size = UDim2.new(0, D.Metrics.Panel.CodexWidth + 40, 0, D.Metrics.Panel.CodexHeight + 60),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Parent = gui,
        })
        panel = shell.Root
        shell.Close.MouseButton1Click:Connect(function()
                CodexUI.SetVisible(false)
        end)

        -- header stats (right side of the header band — 0.5 of the header
        -- height, NOT 0.5 of the panel: the old scale-Y anchor floated the
        -- counter mid-grid over the cards)
        statsLabel = label({
                Name = "Stats",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -48, 0, D.Metrics.Panel.Header / 2),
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
                -- bottom inset shrinks to 16 (detail hidden) and grows to 116
                -- when a card selection shows the detail strip (renderDetail)
                Size = UDim2.new(1, -2 * D.Space.L, 1, -(D.Metrics.Panel.Header + 82 + 16)),
                BackgroundTransparency = 1,
                ScrollBarThickness = 4,
                ScrollBarImageColor3 = D.Color.AccentDark,
                CanvasSize = UDim2.new(0, 0, 0, 0),
                ZIndex = 3,
                Parent = panel,
        }) :: ScrollingFrame

        -- detail strip (bottom of the panel): preview + stat rows
        detailStrip = frame({
                Name = "Detail",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, D.Space.L, 1, -D.Space.M),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 92),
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
        -- ViewportFrame creature preview (left column): real species model
        detailPreview = mk("ViewportFrame", {
                Name = "Preview",
                Position = UDim2.new(0, D.Space.M, 0.5, 0),
                AnchorPoint = Vector2.new(0, 0.5),
                Size = UDim2.new(0, 108, 0, 76),
                BackgroundColor3 = D.Color.Surface0,
                BackgroundTransparency = 0.35,
                BorderSizePixel = 0,
                ZIndex = 5,
                Parent = detailStrip,
        }) :: ViewportFrame
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = detailPreview })
        local previewCam = mk("Camera", {
                Name = "PreviewCam",
                CFrame = CFrame.new(Vector3.new(2.4, 2.4, 4.6)) * CFrame.Angles(-0.35, 0.6, 0),
                Parent = detailPreview,
        })
        ;(detailPreview :: any).CurrentCamera = previewCam

        -- milestone celebration banner (inside the codex gui, non-blocking)
        milestoneBanner = frame({
                Name = "MilestoneBanner",
                BackgroundColor3 = D.Color.Accent,
                BackgroundTransparency = 0.06,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 8,
                Parent = gui,
        }) :: Frame
        -- anchor-true mount: top-center at every viewport (offsets x scale)
        Responsive.Mount(gui, milestoneBanner, { 0.5, 0, 0, 8 },
                { 0, 300, 0, 38 }, Vector2.new(0.5, 0))
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = milestoneBanner })
        mk("UIStroke", {
                Color = D.Color.AccentGlow,
                Thickness = D.Stroke.Standard,
                Transparency = 0.2,
                Parent = milestoneBanner,
        })
        Icons.Create("trophy", {
                Name = "TrophyMark",
                Parent = milestoneBanner,
                Position = UDim2.new(0, D.Space.M, 0.5, 0),
                AnchorPoint = Vector2.new(0, 0.5),
                Size = 16,
                Color = D.Color.TextOnAccent,
                ZIndex = 9,
        })
        milestoneBannerLabel = label({
                Name = "Text",
                Size = UDim2.new(1, -16 - 24, 1, 0),
                Position = UDim2.new(0, D.Space.M + 24, 0, 0),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.TextOnAccent,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 9,
                Parent = milestoneBanner,
        })
        UIComponents.ApplyFont(milestoneBannerLabel, "Subhead")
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
                Icon = "book",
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
                checkMilestoneCelebration(payload)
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
