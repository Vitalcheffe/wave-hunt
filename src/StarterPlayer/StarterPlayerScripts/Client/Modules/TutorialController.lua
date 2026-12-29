--!strict
-- WAVE HUNT — TutorialController: bottom-center step card driven by
-- RE_TutorialStep {Index, StepId, Title, Desc, Done}. Rebuilt on the design
-- system (DesignTokens + Motion + Responsive): token colors/type/radius,
-- all motion through the shared engine, no direct TweenService use.
-- Veteran arrival (Index=0 + Done) shows nothing; invalid payloads ignored.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local Modules = script.Parent
local DesignTokens = require(Modules:WaitForChild("DesignTokens"))
local Motion = require(Modules:WaitForChild("Motion"))
local UIComponents = require(Modules:WaitForChild("UIComponents"))
local Icons = require(Modules:WaitForChild("Icons"))
local Responsive = require(Modules:WaitForChild("Responsive"))

local D = DesignTokens

local TutorialController = {}

local Services: { [string]: any } = {}

local STEP_COUNT = #Config.Tutorial.Steps
local CARD_WIDTH = 440
local CARD_HEIGHT = 118
local COMPLETION_HOLD = 2.5

local gui: ScreenGui? = nil
local card: Frame? = nil
local cardScale: UIScale? = nil
local stroke: UIStroke? = nil
local titleLabel: TextLabel? = nil
local descLabel: TextLabel? = nil
local progressLabel: TextLabel? = nil
local chevron: Frame? = nil
local dots: { Frame } = {}

local shownIndex = 0 -- last step index rendered (0 = nothing shown yet)
local veteran = false -- arrival payload was Index=0 + Done: never display
local completionShown = false
local completionSession = 0
local fadeSession = 0

local dotPulseStop: (() -> ())? = nil
local chevronPulseStop: (() -> ())? = nil

--------------------------------------------------------------------
-- Build (100% procedural, on tokens, under the crosshair layer)
--------------------------------------------------------------------

local function buildGui()
        local player = Players.LocalPlayer
        gui = Util.Make("ScreenGui", {
                Name = "WaveHuntTutorial",
                ResetOnSpawn = false,
                DisplayOrder = -1, -- stays under the HUD / crosshair layer (default 0)
                Parent = player:WaitForChild("PlayerGui"),
        }) :: ScreenGui?
        -- shared responsive scale (cardScale below stays reserved for the pop)
        Responsive.Apply(gui :: ScreenGui)

        card = Util.Make("Frame", {
                Name = "Card",
                BackgroundColor3 = D.Color.Surface1,
                BackgroundTransparency = 0.06,
                Visible = false,
                Parent = gui,
        }) :: Frame?
        -- anchor-true mount: the card owns the band above the weapon bar at
        -- every viewport (bottom-center, offsets x responsive scale)
        Responsive.Mount(gui :: ScreenGui, card :: Frame,
                { 0.5, 0, 1, -104 }, { 0, CARD_WIDTH, 0, CARD_HEIGHT }, Vector2.new(0.5, 1))
        Util.Make("UICorner", { CornerRadius = UDim.new(0, D.Radius.L), Parent = card })
        stroke = Util.Make("UIStroke", {
                Color = D.Color.Accent,
                Thickness = D.Stroke.Standard,
                Transparency = D.Stroke.PanelTransparency,
                Parent = card,
        }) :: UIStroke?
        cardScale = Util.Make("UIScale", { Scale = 1, Parent = card }) :: UIScale?

        titleLabel = Util.Make("TextLabel", {
                Name = "Title",
                Position = UDim2.new(0, D.Space.L + 44, 0, 10),
                Size = UDim2.new(1, -184, 0, 22),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.Accent,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = card,
        }) :: TextLabel?
        local title = titleLabel :: TextLabel
        UIComponents.ApplyFont(title, "Subhead")
        title.Font = D.Font.Display
        -- step identity glyph (target mark) at the card's left column
        local stepChip = Util.Make("Frame", {
                Name = "StepChip",
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, D.Space.M, 0.5, 0),
                Size = UDim2.new(0, 36, 0, 36),
                BackgroundColor3 = D.Color.Accent,
                BackgroundTransparency = 0.86,
                BorderSizePixel = 0,
                ZIndex = 3,
                Parent = card,
        })
        Util.Make("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = stepChip })
        local stepIcon = Util.Make("TextLabel", {
                Name = "StepIcon",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "",
                ZIndex = 4,
                Parent = stepChip,
        })
        Icons.Create("crosshair", {
                Name = "StepMark",
                Parent = stepIcon,
                Position = UDim2.new(0.5, 0, 0.5, 0),
                AnchorPoint = Vector2.new(0.5, 0.5),
                Size = 18,
                Color = D.Color.Accent,
                ZIndex = 4,
        })

        progressLabel = Util.Make("TextLabel", {
                Name = "Progress",
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, -D.Space.M, 0, 12),
                Size = UDim2.new(0, 110, 0, 18),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.TextMuted,
                TextXAlignment = Enum.TextXAlignment.Right,
                Parent = card,
        }) :: TextLabel?
        UIComponents.ApplyFont(progressLabel :: TextLabel, "Caption")

        descLabel = Util.Make("TextLabel", {
                Name = "Desc",
                Position = UDim2.new(0, D.Space.L + 44, 0, 34),
                Size = UDim2.new(1, -2 * D.Space.L - 44, 0, 46),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.Text,
                TextWrapped = true,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Top,
                Parent = card,
        }) :: TextLabel?
        UIComponents.ApplyFont(descLabel :: TextLabel, "Body")

        local dotsRow = Util.Make("Frame", {
                Name = "Dots",
                Position = UDim2.new(0, D.Space.L, 1, -26),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 16),
                BackgroundTransparency = 1,
                Parent = card,
        })
        Util.Make("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal,
                HorizontalAlignment = Enum.HorizontalAlignment.Left,
                VerticalAlignment = Enum.VerticalAlignment.Center,
                Padding = UDim.new(0, 10),
                SortOrder = Enum.SortOrder.LayoutOrder,
                Parent = dotsRow,
        })
        for i = 1, STEP_COUNT do
                local dot = Util.Make("Frame", {
                        Name = "Dot" .. tostring(i),
                        Size = UDim2.new(0, 10, 0, 10),
                        BackgroundColor3 = D.Color.TextFaint,
                        BackgroundTransparency = 0.45,
                        LayoutOrder = i,
                        Parent = dotsRow,
                }) :: Frame
                Util.Make("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = dot })
                dots[i] = dot
        end

        -- chevron pointer: small 45-degree rotated frame under the card
        chevron = Util.Make("Frame", {
                Name = "Chevron",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 1, 12),
                Size = UDim2.new(0, 12, 0, 12),
                Rotation = 45,
                BackgroundColor3 = D.Color.Accent,
                BackgroundTransparency = 0.15,
                Visible = false,
                Parent = card,
        }) :: Frame?
        Util.Make("UICorner", { CornerRadius = UDim.new(0, 2), Parent = chevron })
end

--------------------------------------------------------------------
-- Rendering helpers (all motion via Motion.*)
--------------------------------------------------------------------

local function setDotState(dot: Frame, state: string)
        if state == "done" then
                dot.BackgroundColor3 = D.Color.Success
                dot.BackgroundTransparency = 0
                dot.Size = UDim2.new(0, 10, 0, 10)
        elseif state == "current" then
                dot.BackgroundColor3 = D.Color.Accent
                dot.BackgroundTransparency = 0
                dot.Size = UDim2.new(0, 12, 0, 12)
        else
                dot.BackgroundColor3 = D.Color.TextFaint
                dot.BackgroundTransparency = 0.45
                dot.Size = UDim2.new(0, 10, 0, 10)
        end
end

local function pulseDot(dot: Frame)
        if dotPulseStop ~= nil then
                dotPulseStop()
        end
        dotPulseStop = Motion.Cycle(
                dot,
                { BackgroundTransparency = 0, Size = UDim2.new(0, 12, 0, 12) },
                { BackgroundTransparency = 0.55, Size = UDim2.new(0, 13, 0, 13) },
                0.3,
                "DotPulse"
        )
end

local function renderDots(index: number)
        if dotPulseStop ~= nil then
                dotPulseStop()
                dotPulseStop = nil
        end
        for i, dot in ipairs(dots) do
                local state = "upcoming"
                if i < index then
                        state = "done"
                elseif i == index then
                        state = "current"
                end
                setDotState(dot, state)
        end
        if index >= 1 and index <= STEP_COUNT then
                pulseDot(dots[index])
        end
end

local function startChevronPulse()
        local target = chevron
        if target == nil then
                return
        end
        if chevronPulseStop ~= nil then
                chevronPulseStop()
        end
        target.Visible = true
        target.Position = UDim2.new(0.5, 0, 1, 12)
        chevronPulseStop = Motion.Cycle(
                target :: Frame,
                { Position = UDim2.new(0.5, 0, 1, 12) },
                { Position = UDim2.new(0.5, 0, 1, 20) },
                0.38,
                "ChevronPulse"
        )
end

local function popCard()
        local scale = cardScale
        if scale == nil then
                return
        end
        -- relative to the responsive scale: cardScale IS the mount scaler
        local s = Responsive.Scale()
        scale.Scale = s * 0.92
        Motion.Play(scale :: Instance, { Scale = s * 1.06 }, "Quick", "CardPop")
        task.delay(D.Motion.Duration.Fast, function()
                local target = cardScale
                if target ~= nil then
                        Motion.Play(target :: Instance, { Scale = Responsive.Scale() }, "Tick", "CardPop")
                end
        end)
end

local function showCard(titleText: string, descText: string, progressText: string, index: number)
        local frame = card
        local title = titleLabel
        local desc = descLabel
        local progress = progressLabel
        local edge = stroke
        if frame == nil or title == nil or desc == nil or progress == nil or edge == nil then
                return
        end
        frame.BackgroundTransparency = 0.06
        edge.Transparency = D.Stroke.PanelTransparency
        title.TextTransparency = 0
        desc.TextTransparency = 0
        progress.TextTransparency = 0
        title.Text = titleText
        desc.Text = descText
        progress.Text = progressText
        frame.Visible = true
        renderDots(index)
        startChevronPulse()
        -- lane discipline: the card owns the band above the weapon bar, so
        -- the toast stack reserves the space ABOVE the card (never overlaps)
        if Services.Notifications ~= nil then
                Services.Notifications.SetReservedBottom(104 + CARD_HEIGHT + 10)
        end
end

local function fadeOutCard()
        fadeSession += 1
        local session = fadeSession
        local frame = card
        local edge = stroke
        local title = titleLabel
        local desc = descLabel
        local progress = progressLabel
        if dotPulseStop ~= nil then
                dotPulseStop()
                dotPulseStop = nil
        end
        if chevronPulseStop ~= nil then
                chevronPulseStop()
                chevronPulseStop = nil
        end
        if chevron ~= nil then
                (chevron :: Frame).Visible = false
        end
        if frame == nil or edge == nil or title == nil or desc == nil or progress == nil then
                return
        end
        -- lane release: the toast stack returns to its home above the weapon bar
        if Services.Notifications ~= nil then
                Services.Notifications.SetReservedBottom(nil)
        end
        Motion.Play(frame :: Instance, { BackgroundTransparency = 1 }, "Exit", "CardFade")
        Motion.Play(edge :: Instance, { Transparency = 1 }, "Exit", "CardFade")
        Motion.Play(title :: Instance, { TextTransparency = 1 }, "Exit", "CardFade")
        Motion.Play(desc :: Instance, { TextTransparency = 1 }, "Exit", "CardFade")
        Motion.Play(progress :: Instance, { TextTransparency = 1 }, "Exit", "CardFade")
        for _, dot in ipairs(dots) do
                Motion.Play(dot, { BackgroundTransparency = 1 }, "Exit", "CardFade")
        end
        task.delay(D.Motion.Duration.Quick, function()
                local target = card
                if session == fadeSession and target ~= nil then
                        (target :: Frame).Visible = false
                end
        end)
end

--------------------------------------------------------------------
-- Step handling
--------------------------------------------------------------------

local function rewardLine(): string
        local reward = Config.Tutorial.Reward
        local parts: { string } = {}
        local cash = reward.Cash
        if type(cash) == "number" and cash > 0 then
                table.insert(parts, "+" .. Util.Short(cash) .. " $")
        end
        local minutes = reward.LuckPotionMinutes
        if type(minutes) == "number" and minutes > 0 then
                table.insert(parts, "Potion Chance " .. tostring(math.floor(minutes)) .. " min")
        end
        local line = table.concat(parts, " + ")
        if line == "" then
                return "Bien joue, chasseur !"
        end
        return "Récompense : " .. line
end

local function playCue(key: string)
        local sounds = Services.SoundController
        if sounds then
                sounds.Play(key)
        end
end

local function showCompletion()
        if completionShown then
                return
        end
        completionShown = true
        completionSession += 1
        local session = completionSession
        local label = "Étape " .. tostring(STEP_COUNT) .. "/" .. tostring(STEP_COUNT)
        showCard("TUTORIEL TERMINÉ", rewardLine(), label, STEP_COUNT + 1)
        popCard()
        playCue("Cash")
        task.delay(COMPLETION_HOLD, function()
                if session == completionSession then
                        fadeOutCard()
                end
        end)
end

local function applyStep(payload: any)
        if type(payload) ~= "table" then
                return
        end
        local index = payload.Index
        if type(index) ~= "number" then
                return
        end
        index = math.floor(index)
        if index < 0 or index > STEP_COUNT then
                return
        end
        if payload.Done == true then
                if index == 0 and shownIndex == 0 then
                        -- arrival payload of a finished tutorial: veteran, show nothing at all
                        veteran = true
                        return
                end
                showCompletion()
                return
        end
        if veteran then
                return
        end
        if index < 1 then
                return
        end
        if index < shownIndex then
                return -- regression (fast-forward settle): keep the newest step
        end
        local title = payload.Title
        local desc = payload.Desc
        if type(title) ~= "string" or title == "" then
                return
        end
        if type(desc) ~= "string" or desc == "" then
                return
        end
        if index == shownIndex then
                -- repeated push for the same step: refresh text only, no pop
                local titleTarget = titleLabel
                local descTarget = descLabel
                if titleTarget ~= nil and descTarget ~= nil then
                        titleTarget.Text = title
                        descTarget.Text = desc
                end
                return
        end
        shownIndex = index
        local label = "Étape " .. tostring(index) .. "/" .. tostring(STEP_COUNT)
        showCard(title, desc, label, index)
        popCard()
        playCue("Quest")
end

--------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------

function TutorialController.Start()
        if gui then
                return -- already started (idempotent)
        end
        if Services.RemoteService == nil then
                return -- Init not called yet: never block the client bootstrap
        end
        buildGui()
        Services.RemoteService.Event(Config.Remotes.RE_TutorialStep).OnClientEvent:Connect(function(payload)
                applyStep(payload)
        end)
end

function TutorialController.Init(services: { [string]: any })
        Services = services
        TutorialController.Start()
end

return TutorialController
