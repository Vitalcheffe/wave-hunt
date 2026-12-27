--!strict
-- WAVE HUNT — QuestUI: retention hub (daily quests, achievements, daily bonus
-- streak, weekly codes). Builds its own ScreenGui (charcoal panels, brass gold
-- accents, Gotham, UICorner + subtle UIStroke — same conventions as UIController).
--
-- HUD button "QUETES" sits independently under the top-right HUD panel with a
-- red badge = claimable rewards (quests + achievements + today's streak bonus).
-- The Q key is owned HERE (F = shop and R = ranch stay in UIController).
--
-- Wiring (Main.client.lua):
--   local QuestUI = require(Modules:WaitForChild("QuestUI"))
--   QuestUI.Init(Services)   -- builds the HUD button + panel
--   QuestUI.Start()          -- connects RE_QuestUpdated + the Q key
-- Public API: QuestUI.Toggle() / QuestUI.SetVisible(bool).
--
-- Data contract (docs/INTERFACES.md): RE_QuestUpdated payload
-- { Date, Quests = { {Id, Desc, Goal, Progress, Complete, Claimed, Reward} },
--   Achievements = { ... same ... }, Streak = { Count, ClaimedToday, NextReward } }.
-- Claims: RF_ClaimReward("Quest" | "Achievement" | "Daily", id?) -> {Ok, Err?, Reward?}.
-- Codes: RF_ClaimCode(code) -> {Ok, Kind?} or {Ok = false, Err = "FORMAT" | "UNKNOWN" | "ALREADY"}.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local QuestUI = {}

local Services: { [string]: any } = {}

local player = Players.LocalPlayer

local mk = Util.Make
local THEME = Config.Theme

--------------------------------------------------------------------
-- State (filled by RE_QuestUpdated)
--------------------------------------------------------------------

local gui: ScreenGui
local viewportScale: UIScale
local questButton: TextButton
local badgeFrame: Frame
local badgeLabel: TextLabel
local panel: Frame
local achList: ScrollingFrame
local codeInput: TextBox

local tabButtons: { { Button: TextButton, Key: string } } = {}
local tabPages: { [string]: Frame } = {}
local activeTab = "Quests"

local gotPayload = false
local lastQuests: { [number]: any } = {}
local lastAchievements: { [number]: any } = {}
local streakCount = 0
local streakClaimedToday = false
local streakNextReward = 0
local claimInFlight = false

--------------------------------------------------------------------
-- Small helpers (same style as UIController)
--------------------------------------------------------------------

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
        if Services.Notifications then
                Services.Notifications.Show(text, kind)
        end
end

local function playCue(key: string)
        if Services.SoundController then
                Services.SoundController.Play(key)
        end
end

-- Human-readable reward text, mirrors QuestService.rewardText (server FR format).
local function rewardText(reward: any): string
        local parts: { string } = {}
        if type(reward) == "table" then
                local cash = reward.Cash
                if type(cash) == "number" and cash > 0 then
                        table.insert(parts, "+" .. Util.Short(cash) .. " $")
                end
                local potion = reward.LuckPotion
                if type(potion) == "number" and potion > 0 then
                        table.insert(parts, "Potion Chance " .. tostring(math.floor(potion)) .. " min")
                end
        end
        local text = table.concat(parts, " + ")
        if text == "" then
                return "-"
        end
        return text
end

local function clearChildren(container: Instance)
        for _, child in ipairs(container:GetChildren()) do
                child:Destroy()
        end
end

-- Scroll container keeps its UIListLayout: only card frames are rebuilt.
local function clearCards(scroll: ScrollingFrame)
        for _, child in ipairs(scroll:GetChildren()) do
                if child:IsA("Frame") then
                        child:Destroy()
                end
        end
end

local function pagePlaceholder(parent: Instance, text: string)
        frame({
                Name = "Placeholder",
                Size = UDim2.new(1, 0, 0, 60),
                BackgroundTransparency = 1,
                Parent = parent,
        })
        label({
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = text,
                TextColor3 = THEME.MutedText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                Parent = parent,
        })
end

-- Rounded track + green fill (same recipe as the HUD range bar).
local function progressBar(props: { Parent: Instance, Position: UDim2, Size: UDim2, Ratio: number })
        local track = frame({
                Name = "Track",
                Position = props.Position,
                Size = props.Size,
                BackgroundColor3 = Color3.fromRGB(35, 38, 41),
                Parent = props.Parent,
        })
        mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = track })
        local fill = frame({
                Name = "Fill",
                Size = UDim2.new(math.clamp(props.Ratio, 0, 1), 0, 1, 0),
                BackgroundColor3 = THEME.Primary,
                Parent = track,
        })
        mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = fill })
end

-- state: "ready" (clickable gold), "claimed" (TERMINE), "locked" (grayed).
local function claimButton(props: { Parent: Instance, Position: UDim2, Size: UDim2, AnchorPoint: Vector2?, State: string, Text: string?, OnClick: (() -> ())? }): TextButton
        local anchor = props.AnchorPoint or Vector2.new(1, 0.5)
        local btn = button({
                Name = "Claim",
                AnchorPoint = anchor,
                Position = props.Position,
                Size = props.Size,
                Text = props.Text or "RECLAMER",
                AutoButtonColor = false,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = props.Parent,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = btn })
        if props.State == "ready" then
                btn.BackgroundColor3 = THEME.Accent
                btn.TextColor3 = THEME.Background
                btn.MouseButton1Click:Connect(function()
                        if props.OnClick then
                                props.OnClick()
                        end
                end)
        elseif props.State == "claimed" then
                btn.BackgroundColor3 = Color3.fromRGB(62, 66, 70)
                btn.TextColor3 = THEME.Success
        else
                btn.BackgroundColor3 = Color3.fromRGB(70, 60, 58)
                btn.TextColor3 = THEME.MutedText
        end
        return btn
end

--------------------------------------------------------------------
-- Claims: RF_ClaimReward(kind, id) — server is authoritative
--------------------------------------------------------------------

local ERR_TEXTS: { [string]: string } = {
        NOT_COMPLETE = "Objectif pas encore atteint",
        ALREADY = "Deja reclame",
        UNKNOWN = "Recompense inconnue",
        NO_PROFILE = "Serveur pas encore pret",
}

local function invokeClaim(kind: string, id: string?)
        if claimInFlight then
                return
        end
        claimInFlight = true
        task.spawn(function()
                local result: any = nil
                local ok, err = pcall(function()
                        local rf = Services.RemoteService.Function(Config.Remotes.RF_ClaimReward)
                        result = rf:InvokeServer(kind, id)
                end)
                claimInFlight = false
                if ok and type(result) == "table" and result.Ok == true then
                        playCue("Quest")
                        notify("Recompense recuperee : " .. rewardText(result.Reward), "success")
                        return
                end
                local text = "Serveur indisponible"
                if ok then
                        if type(result) == "table" and type(result.Err) == "string" then
                                text = ERR_TEXTS[result.Err] or ("Erreur : " .. result.Err)
                        else
                                text = "Recompense indisponible"
                        end
                else
                        text = "Serveur indisponible"
                        if err then
                                text = "Erreur : " .. tostring(err)
                        end
                end
                notify(text, "error")
        end)
end

--------------------------------------------------------------------
-- Red badge on the HUD button: claimable quests + achievements + daily bonus
--------------------------------------------------------------------

local function updateBadge()
        local count = 0
        for _, quest in ipairs(lastQuests) do
                if quest.Complete == true and quest.Claimed ~= true then
                        count += 1
                end
        end
        for _, achievement in ipairs(lastAchievements) do
                if achievement.Complete == true and achievement.Claimed ~= true then
                        count += 1
                end
        end
        if not streakClaimedToday then
                count += 1
        end
        if badgeFrame and badgeLabel then
                badgeLabel.Text = tostring(count)
                badgeFrame.Visible = count > 0
        end
end

--------------------------------------------------------------------
-- Tab 1: QUETES DU JOUR (3 quests, progress bar + reward + claim)
--------------------------------------------------------------------

local function renderQuestsPage(page: Frame)
        clearChildren(page)
        if not gotPayload then
                pagePlaceholder(page, "Connexion au serveur...")
                return
        end
        if #lastQuests == 0 then
                pagePlaceholder(page, "Aucune quete du jour : reviens demain !")
                return
        end
        local y = 0
        for index, quest in ipairs(lastQuests) do
                if index > Config.Quests.DailyCount then
                        break
                end
                local complete = quest.Complete == true
                local claimed = quest.Claimed == true
                local state = "locked"
                if claimed then
                        state = "claimed"
                elseif complete then
                        state = "ready"
                end
                local card = frame({
                        Name = "QuestCard" .. tostring(index),
                        Size = UDim2.new(1, -12, 0, 112),
                        Position = UDim2.new(0, 0, 0, y),
                        BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                        Parent = page,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = card })
                label({
                        Size = UDim2.new(1, -160, 0, 24),
                        Position = UDim2.new(0, 10, 0, 8),
                        BackgroundTransparency = 1,
                        Text = tostring(quest.Desc or "Quete"),
                        TextColor3 = THEME.PanelText,
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        Parent = card,
                })
                label({
                        Size = UDim2.new(1, -160, 0, 20),
                        Position = UDim2.new(0, 10, 0, 34),
                        BackgroundTransparency = 1,
                        Text = "Recompense : " .. rewardText(quest.Reward),
                        TextColor3 = THEME.Accent,
                        TextScaled = true,
                        Font = Enum.Font.Gotham,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        Parent = card,
                })
                local goal = tonumber(quest.Goal) or 1
                local progress = tonumber(quest.Progress) or 0
                local ratio = 0
                if goal > 0 then
                        ratio = progress / goal
                end
                progressBar({
                        Parent = card,
                        Position = UDim2.new(0, 10, 0, 72),
                        Size = UDim2.new(0, 300, 0, 14),
                        Ratio = ratio,
                })
                label({
                        Size = UDim2.new(0, 120, 0, 14),
                        Position = UDim2.new(0, 318, 0, 72),
                        BackgroundTransparency = 1,
                        Text = tostring(progress) .. "/" .. tostring(goal),
                        TextColor3 = THEME.MutedText,
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        Parent = card,
                })
                local questId = tostring(quest.Id or "")
                claimButton({
                        Parent = card,
                        Position = UDim2.new(1, -10, 0.5, 0),
                        Size = UDim2.new(0, 130, 0, 44),
                        State = state,
                        OnClick = function()
                                invokeClaim("Quest", questId)
                        end,
                })
                y += 120
        end
end

--------------------------------------------------------------------
-- Tab 2: SUCCES — scrollable list of the 12 achievements
--------------------------------------------------------------------

local function renderAchievementsPage()
        clearCards(achList)
        if not gotPayload then
                local holder = frame({
                        Name = "Placeholder",
                        Size = UDim2.new(1, -8, 0, 60),
                        BackgroundTransparency = 1,
                        Parent = achList,
                })
                label({
                        Size = UDim2.new(1, 0, 1, 0),
                        BackgroundTransparency = 1,
                        Text = "Connexion au serveur...",
                        TextColor3 = THEME.MutedText,
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        Parent = holder,
                })
                achList.CanvasSize = UDim2.new(0, 0, 0, 60)
                return
        end
        local y = 0
        for index, achievement in ipairs(lastAchievements) do
                local complete = achievement.Complete == true
                local claimed = achievement.Claimed == true
                local state = "locked"
                if claimed then
                        state = "claimed"
                elseif complete then
                        state = "ready"
                end
                local card = frame({
                        Name = "AchievementCard" .. tostring(index),
                        Size = UDim2.new(1, -8, 0, 64),
                        BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                        LayoutOrder = index,
                        Parent = achList,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = card })
                label({
                        Size = UDim2.new(1, -140, 0, 22),
                        Position = UDim2.new(0, 10, 0, 6),
                        BackgroundTransparency = 1,
                        Text = tostring(achievement.Name or "Succes"),
                        TextColor3 = THEME.PanelText,
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        Parent = card,
                })
                label({
                        Size = UDim2.new(1, -140, 0, 16),
                        Position = UDim2.new(0, 10, 0, 28),
                        BackgroundTransparency = 1,
                        Text = "Recompense : " .. rewardText(achievement.Reward),
                        TextColor3 = THEME.Accent,
                        TextScaled = true,
                        Font = Enum.Font.Gotham,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        Parent = card,
                })
                local goal = tonumber(achievement.Goal) or 1
                local progress = tonumber(achievement.Progress) or 0
                local ratio = 0
                if goal > 0 then
                        ratio = progress / goal
                end
                progressBar({
                        Parent = card,
                        Position = UDim2.new(0, 10, 0, 48),
                        Size = UDim2.new(0, 200, 0, 10),
                        Ratio = ratio,
                })
                label({
                        Size = UDim2.new(0, 120, 0, 10),
                        Position = UDim2.new(0, 218, 0, 48),
                        BackgroundTransparency = 1,
                        Text = tostring(progress) .. "/" .. tostring(goal),
                        TextColor3 = THEME.MutedText,
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        Parent = card,
                })
                local achievementId = tostring(achievement.Id or "")
                claimButton({
                        Parent = card,
                        Position = UDim2.new(1, -10, 0.5, 0),
                        Size = UDim2.new(0, 110, 0, 42),
                        State = state,
                        OnClick = function()
                                invokeClaim("Achievement", achievementId)
                        end,
                })
                y += 70
        end
        achList.CanvasSize = UDim2.new(0, 0, 0, y)
end

--------------------------------------------------------------------
-- Tab 3: BONUS QUOTIDIEN — 7 streak tokens + today's claim
--------------------------------------------------------------------

local function renderBonusPage(page: Frame)
        clearChildren(page)
        if not gotPayload then
                pagePlaceholder(page, "Connexion au serveur...")
                return
        end
        label({
                Size = UDim2.new(1, -16, 0, 24),
                Position = UDim2.new(0, 8, 0, 4),
                BackgroundTransparency = 1,
                Text = "Serie : " .. tostring(streakCount) .. " jour(s)   |   Bonus du jour : " .. Util.Short(streakNextReward) .. " $",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = page,
        })
        local cap = Config.Retention.StreakCap
        for day = 1, cap do
                local amount = Config.Retention.StreakBase * (Config.Retention.StreakGrowth ^ (day - 1))
                local filled = day <= streakCount
                local tokenColor = Color3.fromRGB(45, 48, 52)
                local dayColor = THEME.Accent
                local amountColor = THEME.MutedText
                if filled then
                        tokenColor = THEME.Accent
                        dayColor = THEME.Background
                        amountColor = THEME.Background
                end
                local token = frame({
                        Name = "Token" .. tostring(day),
                        Position = UDim2.new((day - 1) / cap, 4, 0, 36),
                        Size = UDim2.new(1 / cap, -8, 0, 92),
                        BackgroundColor3 = tokenColor,
                        Parent = page,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = token })
                if not filled then
                        mk("UIStroke", { Color = THEME.AccentDark, Thickness = 1, Transparency = 0.6, Parent = token })
                end
                label({
                        Size = UDim2.new(1, -8, 0, 18),
                        Position = UDim2.new(0, 4, 0, 6),
                        BackgroundTransparency = 1,
                        Text = "J" .. tostring(day),
                        TextColor3 = dayColor,
                        TextScaled = true,
                        Font = Enum.Font.GothamBlack,
                        Parent = token,
                })
                label({
                        Size = UDim2.new(1, -8, 0, 24),
                        Position = UDim2.new(0, 4, 0, 30),
                        BackgroundTransparency = 1,
                        Text = Util.Short(amount) .. " $",
                        TextColor3 = amountColor,
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        Parent = token,
                })
                if day >= Config.Retention.StreakPotionAt then
                        label({
                                Size = UDim2.new(1, -8, 0, 14),
                                Position = UDim2.new(0, 4, 0, 60),
                                BackgroundTransparency = 1,
                                Text = "POTION",
                                TextColor3 = dayColor,
                                TextScaled = true,
                                Font = Enum.Font.GothamBold,
                                Parent = token,
                        })
                end
        end
        local status = label({
                Name = "Status",
                Size = UDim2.new(1, -16, 0, 22),
                Position = UDim2.new(0, 8, 0, 144),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = THEME.Accent,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                Parent = page,
        })
        local bonusState = "ready"
        if streakClaimedToday then
                bonusState = "claimed"
        end
        if streakClaimedToday then
                status.Text = "Reviens demain pour x2 !"
                status.TextColor3 = THEME.MutedText
        else
                status.Text = "Bonus d'aujourd'hui pret : " .. Util.Short(streakNextReward) .. " $"
                status.TextColor3 = THEME.Accent
        end
        claimButton({
                Parent = page,
                AnchorPoint = Vector2.new(0.5, 0),
                Position = UDim2.new(0.5, 0, 0, 180),
                Size = UDim2.new(0, 280, 0, 48),
                State = bonusState,
                Text = "RECLAMER LE BONUS",
                OnClick = function()
                        invokeClaim("Daily", nil)
                end,
        })
end

--------------------------------------------------------------------
-- Tab dispatch + tab visuals
--------------------------------------------------------------------

local function renderTab()
        local questsPage = tabPages["Quests"]
        if activeTab == "Quests" and questsPage then
                renderQuestsPage(questsPage)
        elseif activeTab == "Achievements" then
                renderAchievementsPage()
        elseif activeTab == "Bonus" and tabPages["Bonus"] then
                renderBonusPage(tabPages["Bonus"])
        end
end

local function switchTab(key: string)
        activeTab = key
        for _, entry in ipairs(tabButtons) do
                if entry.Key == activeTab then
                        entry.Button.BackgroundColor3 = THEME.Primary
                else
                        entry.Button.BackgroundColor3 = Color3.fromRGB(45, 48, 52)
                end
        end
        for pageKey, page in pairs(tabPages) do
                page.Visible = pageKey == activeTab
        end
        renderTab()
end

--------------------------------------------------------------------
-- Tab 4: CODES — TextBox + VALIDER -> RF_ClaimCode
--------------------------------------------------------------------

local function submitCode()
        if not codeInput then
                return
        end
        local raw = codeInput.Text
        if raw == "" then
                notify("Entre un code d'abord", "info")
                return
        end
        task.spawn(function()
                local result: any = nil
                local ok = pcall(function()
                        local rf = Services.RemoteService.Function(Config.Remotes.RF_ClaimCode)
                        result = rf:InvokeServer(raw)
                end)
                if ok and type(result) == "table" and result.Ok == true then
                        codeInput.Text = ""
                        playCue("Quest")
                        notify("Code accepte : recompense envoyee !", "success")
                        updateBadge()
                        return
                end
                local text = "Code invalide"
                if ok then
                        if type(result) == "table" then
                                if result.Err == "FORMAT" then
                                        text = "Format de code invalide"
                                elseif result.Err == "UNKNOWN" then
                                        text = "Code inconnu"
                                elseif result.Err == "ALREADY" then
                                        text = "Code deja utilise"
                                end
                        end
                else
                        text = "Serveur indisponible"
                end
                notify(text, "error")
        end)
end

local function buildCodesPage(page: Frame)
        label({
                Size = UDim2.new(1, -16, 0, 22),
                Position = UDim2.new(0, 8, 0, 8),
                BackgroundTransparency = 1,
                Text = "Codes hebdo : recompenses en cash ou potion. Un essai par code.",
                TextColor3 = THEME.MutedText,
                TextScaled = true,
                Font = Enum.Font.Gotham,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = page,
        })
        local bar = frame({
                Name = "CodeBar",
                Size = UDim2.new(1, -16, 0, 44),
                Position = UDim2.new(0, 8, 0, 40),
                BackgroundTransparency = 1,
                Parent = page,
        })
        codeInput = mk("TextBox", {
                Name = "CodeInput",
                Size = UDim2.new(0.62, 0, 1, 0),
                Position = UDim2.new(0, 0, 0, 0),
                BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                PlaceholderText = "ENTRE UN CODE",
                Text = "",
                TextColor3 = THEME.PanelText,
                PlaceholderColor3 = THEME.MutedText,
                TextSize = 16,
                Font = Enum.Font.GothamBold,
                ClearTextOnFocus = false,
                Parent = bar,
        }) :: TextBox
        mk("UICorner", { CornerRadius = UDim.new(0, 6), Parent = codeInput })
        local validate = button({
                Name = "CodeValidate",
                Size = UDim2.new(0.35, 0, 1, 0),
                Position = UDim2.new(0.64, 0, 0, 0),
                BackgroundColor3 = THEME.Accent,
                Text = "VALIDER",
                TextColor3 = THEME.Background,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                AutoButtonColor = true,
                Parent = bar,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 6), Parent = validate })
        validate.MouseButton1Click:Connect(submitCode)
        codeInput.FocusLost:Connect(function(enterPressed)
                if enterPressed then
                        submitCode()
                end
        end)
        label({
                Size = UDim2.new(1, -16, 0, 40),
                Position = UDim2.new(0, 8, 0, 96),
                BackgroundTransparency = 1,
                Text = "Les codes changent chaque semaine. Reste a l'affut du serveur officiel !",
                TextColor3 = THEME.MutedText,
                TextScaled = true,
                Font = Enum.Font.Gotham,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = page,
        })
end

--------------------------------------------------------------------
-- Build: HUD button + badge, panel shell, tabs, pages
--------------------------------------------------------------------

local function buildTopButton()
        questButton = button({
                Name = "QuestsButton",
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, -12, 0, 160),
                Size = UDim2.new(0, 150, 0, 40),
                BackgroundColor3 = THEME.Background,
                BackgroundTransparency = 0.12,
                Text = "QUETES",
                TextColor3 = THEME.Accent,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                AutoButtonColor = true,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 10), Parent = questButton })
        mk("UIStroke", { Color = THEME.AccentDark, Thickness = 1.5, Transparency = 0.35, Parent = questButton })
        -- red claimable-reward badge, parked just LEFT of the button (independent
        -- anchored position, never touches the existing HUD layout)
        badgeFrame = frame({
                Name = "ClaimBadge",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -166, 0, 180),
                Size = UDim2.new(0, 24, 0, 24),
                BackgroundColor3 = THEME.Danger,
                Visible = false,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = badgeFrame })
        badgeLabel = label({
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "0",
                TextColor3 = Color3.fromRGB(255, 255, 255),
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = badgeFrame,
        })
        questButton.MouseButton1Click:Connect(function()
                QuestUI.Toggle()
        end)
end

local function buildPanel()
        panel = frame({
                Name = "QuestPanel",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Size = UDim2.new(0, 640, 0, 520),
                BackgroundColor3 = THEME.Background,
                BackgroundTransparency = 0.05,
                Visible = false,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 12), Parent = panel })
        mk("UIStroke", { Color = THEME.Accent, Thickness = 2, Transparency = 0.2, Parent = panel })

        label({
                Size = UDim2.new(1, -90, 0, 30),
                Position = UDim2.new(0, 8, 0, 6),
                BackgroundTransparency = 1,
                Text = "QUETES & BONUS",
                TextColor3 = THEME.Accent,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = panel,
        })
        local close = button({
                Name = "Close",
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, -8, 0, 6),
                Size = UDim2.new(0, 30, 0, 30),
                BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                Text = "X",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                AutoButtonColor = true,
                Parent = panel,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 6), Parent = close })
        close.MouseButton1Click:Connect(function()
                QuestUI.SetVisible(false)
        end)

        -- tab row (same recipe as the shop tabs)
        local tabBar = frame({
                Name = "Tabs",
                Size = UDim2.new(1, -16, 0, 36),
                Position = UDim2.new(0, 8, 0, 42),
                BackgroundTransparency = 1,
                Parent = panel,
        })
        local tabs = {
                { Key = "Quests", Text = "QUETES" },
                { Key = "Achievements", Text = "SUCCES" },
                { Key = "Bonus", Text = "BONUS" },
                { Key = "Codes", Text = "CODES" },
        }
        for i, tab in ipairs(tabs) do
                local b = button({
                        Size = UDim2.new(1 / #tabs, -4, 1, 0),
                        Position = UDim2.new((i - 1) / #tabs, 4, 0, 0),
                        BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                        Text = tab.Text,
                        TextColor3 = THEME.PanelText,
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        AutoButtonColor = true,
                        Parent = tabBar,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, 6), Parent = b })
                table.insert(tabButtons, { Button = b, Key = tab.Key })
                b.MouseButton1Click:Connect(function()
                        switchTab(tab.Key)
                end)
        end

        -- page 1: daily quests
        local questsPage = frame({
                Name = "QuestsPage",
                Size = UDim2.new(1, -16, 1, -96),
                Position = UDim2.new(0, 8, 0, 88),
                BackgroundTransparency = 1,
                Visible = true,
                Parent = panel,
        })
        tabPages["Quests"] = questsPage

        -- page 2: achievements (scrolling)
        achList = mk("ScrollingFrame", {
                Name = "AchievementsPage",
                Size = UDim2.new(1, -16, 1, -96),
                Position = UDim2.new(0, 8, 0, 88),
                BackgroundTransparency = 1,
                ScrollBarThickness = 4,
                CanvasSize = UDim2.new(0, 0, 0, 0),
                BorderSizePixel = 0,
                Visible = false,
                Parent = panel,
        }) :: ScrollingFrame
        mk("UIListLayout", {
                Padding = UDim.new(0, 6),
                SortOrder = Enum.SortOrder.LayoutOrder,
                Parent = achList,
        })
        tabPages["Achievements"] = achList

        -- page 3: daily bonus
        local bonusPage = frame({
                Name = "BonusPage",
                Size = UDim2.new(1, -16, 1, -96),
                Position = UDim2.new(0, 8, 0, 88),
                BackgroundTransparency = 1,
                Visible = false,
                Parent = panel,
        })
        tabPages["Bonus"] = bonusPage

        -- page 4: codes (static)
        local codesPage = frame({
                Name = "CodesPage",
                Size = UDim2.new(1, -16, 1, -96),
                Position = UDim2.new(0, 8, 0, 88),
                BackgroundTransparency = 1,
                Visible = false,
                Parent = panel,
        })
        tabPages["Codes"] = codesPage
        buildCodesPage(codesPage)
end

--------------------------------------------------------------------
-- MOBILE-SCALING: same viewport rule as UIController (keeps both guis aligned)
--------------------------------------------------------------------

local function applyViewportScale()
        local camera = workspace.CurrentCamera
        if not camera or not viewportScale then
                return
        end
        viewportScale.Scale = math.clamp(camera.ViewportSize.X / 1280, 0.72, 1)
end

local function bindViewportSignals()
        applyViewportScale()
        local camera = workspace.CurrentCamera
        if camera then
                camera:GetPropertyChangedSignal("ViewportSize"):Connect(applyViewportScale)
        end
        workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
                applyViewportScale()
                local nextCamera = workspace.CurrentCamera
                if nextCamera then
                        nextCamera:GetPropertyChangedSignal("ViewportSize"):Connect(applyViewportScale)
                end
        end)
end

--------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------

function QuestUI.SetVisible(value: boolean)
        if not panel then
                return
        end
        panel.Visible = value == true
        if panel.Visible then
                playCue("Click")
                renderTab()
        end
end

function QuestUI.Toggle()
        if not panel then
                return
        end
        QuestUI.SetVisible(not panel.Visible)
end

function QuestUI.Init(services: { [string]: any })
        Services = services
        gui = mk("ScreenGui", {
                Name = "WaveHuntQuestUI",
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                DisplayOrder = 1,
                Parent = player:WaitForChild("PlayerGui"),
        })
        viewportScale = mk("UIScale", { Scale = 1, Parent = gui }) :: UIScale

        buildTopButton()
        buildPanel()
        bindViewportSignals()
end

function QuestUI.Start()
        -- live data: store + re-render active tab + refresh badge
        Services.RemoteService.Event(Config.Remotes.RE_QuestUpdated).OnClientEvent:Connect(function(payload)
                if type(payload) ~= "table" then
                        return
                end
                if type(payload.Quests) == "table" then
                        lastQuests = payload.Quests
                end
                if type(payload.Achievements) == "table" then
                        lastAchievements = payload.Achievements
                end
                if type(payload.Streak) == "table" then
                        local streak = payload.Streak
                        if type(streak.Count) == "number" then
                                streakCount = streak.Count
                        end
                        streakClaimedToday = streak.ClaimedToday == true
                        if type(streak.NextReward) == "number" then
                                streakNextReward = streak.NextReward
                        end
                end
                gotPayload = true
                updateBadge()
                if panel and panel.Visible then
                        renderTab()
                end
        end)

        -- Q toggles the hub (processed guard keeps the codes TextBox typing safe)
        UserInputService.InputBegan:Connect(function(input, processed)
                if processed then
                        return
                end
                if input.KeyCode == Enum.KeyCode.Q then
                        QuestUI.Toggle()
                end
        end)
end

return QuestUI
