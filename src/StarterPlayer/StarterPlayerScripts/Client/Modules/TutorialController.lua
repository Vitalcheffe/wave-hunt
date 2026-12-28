--!strict
-- WAVE HUNT — TutorialController: bottom-center step card driven by
-- RE_TutorialStep {Index, StepId, Title, Desc, Done}. Charcoal card, gold
-- GothamBlack title, 6 pulsing dots, chevron pointer, never blocks: any
-- invalid payload is ignored. Veteran arrival (Index=0 + Done) shows nothing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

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

local pulseTween: Tween? = nil
local popTween: Tween? = nil
local chevronTween: Tween? = nil

local Responsive = require(script.Parent:WaitForChild("Responsive"))

--------------------------------------------------------------------
-- Build (100% procedural, charcoal + gold, under the crosshair layer)
--------------------------------------------------------------------

local function buildGui()
        local player = Players.LocalPlayer
        gui = Util.Make("ScreenGui", {
                Name = "WaveHuntTutorial",
                ResetOnSpawn = false,
                DisplayOrder = -1, -- stays under the HUD / crosshair layer (default 0)
                Parent = player:WaitForChild("PlayerGui"),
        })
        -- shared responsive scale (cardScale below stays reserved for the pop)
        Responsive.Apply(gui :: ScreenGui)

        card = Util.Make("Frame", {
                Name = "Card",
                AnchorPoint = Vector2.new(0.5, 1),
                Position = UDim2.new(0.5, 0, 1, -104), -- above the weapon bar
                Size = UDim2.new(0, CARD_WIDTH, 0, CARD_HEIGHT),
                BackgroundColor3 = Config.Theme.Background,
                BackgroundTransparency = 0.06,
                Visible = false,
                Parent = gui,
        })
        Util.Make("UICorner", { CornerRadius = UDim.new(0, 12), Parent = card })
        stroke = Util.Make("UIStroke", {
                Color = Config.Theme.Accent,
                Thickness = 2,
                Transparency = 0.3,
                Parent = card,
        })
        cardScale = Util.Make("UIScale", { Scale = 1, Parent = card })

        titleLabel = Util.Make("TextLabel", {
                Name = "Title",
                Position = UDim2.new(0, 16, 0, 10),
                Size = UDim2.new(1, -140, 0, 22),
                BackgroundTransparency = 1,
                Font = Enum.Font.GothamBlack,
                Text = "",
                TextColor3 = Config.Theme.Accent,
                TextSize = 19,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = card,
        })

        progressLabel = Util.Make("TextLabel", {
                Name = "Progress",
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, -14, 0, 10),
                Size = UDim2.new(0, 110, 0, 22),
                BackgroundTransparency = 1,
                Font = Enum.Font.GothamBold,
                Text = "",
                TextColor3 = Config.Theme.MutedText,
                TextSize = 14,
                TextXAlignment = Enum.TextXAlignment.Right,
                Parent = card,
        })

        descLabel = Util.Make("TextLabel", {
                Name = "Desc",
                Position = UDim2.new(0, 16, 0, 34),
                Size = UDim2.new(1, -32, 0, 46),
                BackgroundTransparency = 1,
                Font = Enum.Font.Gotham,
                Text = "",
                TextColor3 = Config.Theme.PanelText,
                TextSize = 14,
                TextWrapped = true,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Top,
                Parent = card,
        })

        local dotsRow = Util.Make("Frame", {
                Name = "Dots",
                Position = UDim2.new(0, 16, 1, -26),
                Size = UDim2.new(1, -32, 0, 16),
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
                        BackgroundColor3 = Config.Theme.MutedText,
                        BackgroundTransparency = 0.45,
                        LayoutOrder = i,
                        Parent = dotsRow,
                })
                Util.Make("UICorner", { CornerRadius = UDim.new(1, 0), Parent = dot })
                dots[i] = dot
        end

        -- chevron pointer: small 45-degree rotated frame under the card
        chevron = Util.Make("Frame", {
                Name = "Chevron",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 1, 12),
                Size = UDim2.new(0, 12, 0, 12),
                Rotation = 45,
                BackgroundColor3 = Config.Theme.Accent,
                BackgroundTransparency = 0.15,
                Visible = false,
                Parent = card,
        })
        Util.Make("UICorner", { CornerRadius = UDim.new(0, 2), Parent = chevron })
end

--------------------------------------------------------------------
-- Rendering helpers
--------------------------------------------------------------------

local function setDotState(dot: Frame, state: string)
        if state == "done" then
                dot.BackgroundColor3 = Config.Theme.Success
                dot.BackgroundTransparency = 0
                dot.Size = UDim2.new(0, 10, 0, 10)
        elseif state == "current" then
                dot.BackgroundColor3 = Config.Theme.Accent
                dot.BackgroundTransparency = 0
                dot.Size = UDim2.new(0, 12, 0, 12)
        else
                dot.BackgroundColor3 = Config.Theme.MutedText
                dot.BackgroundTransparency = 0.45
                dot.Size = UDim2.new(0, 10, 0, 10)
        end
end

local function pulseDot(dot: Frame)
        if pulseTween then
                pulseTween:Cancel()
                pulseTween = nil
        end
        pulseTween = TweenService:Create(
                dot,
                TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
                { BackgroundTransparency = 0.55, Size = UDim2.new(0, 13, 0, 13) }
        )
        pulseTween:Play()
end

local function renderDots(index: number)
        if pulseTween then
                pulseTween:Cancel()
                pulseTween = nil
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
        if not target then
                return
        end
        if chevronTween then
                chevronTween:Cancel()
                chevronTween = nil
        end
        target.Visible = true
        target.Position = UDim2.new(0.5, 0, 1, 12)
        chevronTween = TweenService:Create(
                target,
                TweenInfo.new(0.75, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
                { Position = UDim2.new(0.5, 0, 1, 20) }
        )
        chevronTween:Play()
end

local function popCard()
        local scale = cardScale
        if not scale then
                return
        end
        if popTween then
                popTween:Cancel()
                popTween = nil
        end
        scale.Scale = 0.92
        popTween = TweenService:Create(
                scale,
                TweenInfo.new(0.13, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                { Scale = 1.06 }
        )
        local first = popTween
        first.Completed:Once(function(state: Enum.PlaybackState)
                local target = cardScale
                if state ~= Enum.PlaybackState.Completed or not target then
                        return
                end
                popTween = TweenService:Create(
                        target,
                        TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                        { Scale = 1 }
                )
                popTween:Play()
        end)
end

local function showCard(titleText: string, descText: string, progressText: string, index: number)
        local frame = card
        local title = titleLabel
        local desc = descLabel
        local progress = progressLabel
        local edge = stroke
        if not frame or not title or not desc or not progress or not edge then
                return
        end
        if popTween then
                popTween:Cancel()
                popTween = nil
        end
        frame.BackgroundTransparency = 0.06
        edge.Transparency = 0.3
        title.TextTransparency = 0
        desc.TextTransparency = 0
        progress.TextTransparency = 0
        title.Text = titleText
        desc.Text = descText
        progress.Text = progressText
        frame.Visible = true
        renderDots(index)
        startChevronPulse()
end

local function fadeOutCard()
        fadeSession += 1
        local session = fadeSession
        local frame = card
        local edge = stroke
        local title = titleLabel
        local desc = descLabel
        local progress = progressLabel
        if pulseTween then
                pulseTween:Cancel()
                pulseTween = nil
        end
        if chevronTween then
                chevronTween:Cancel()
                chevronTween = nil
        end
        if chevron then
                chevron.Visible = false
        end
        if not frame or not edge or not title or not desc or not progress then
                return
        end
        local info = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        TweenService:Create(frame, info, { BackgroundTransparency = 1 }):Play()
        TweenService:Create(edge, info, { Transparency = 1 }):Play()
        TweenService:Create(title, info, { TextTransparency = 1 }):Play()
        TweenService:Create(desc, info, { TextTransparency = 1 }):Play()
        TweenService:Create(progress, info, { TextTransparency = 1 }):Play()
        for _, dot in ipairs(dots) do
                TweenService:Create(dot, info, { BackgroundTransparency = 1 }):Play()
        end
        task.delay(0.5, function()
                local target = card
                if session == fadeSession and target then
                        target.Visible = false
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
                if titleTarget and descTarget then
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
