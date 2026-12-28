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

local Modules = script.Parent
local DesignTokens = require(Modules:WaitForChild("DesignTokens"))
local Motion = require(Modules:WaitForChild("Motion"))
local UIComponents = require(Modules:WaitForChild("UIComponents"))
local Responsive = require(Modules:WaitForChild("Responsive"))
local Dock = require(Modules:WaitForChild("Dock"))

local D = DesignTokens

local QuestUI = {}

local Services: { [string]: any } = {}

local player = Players.LocalPlayer

local mk = Util.Make
local THEME = Config.Theme

--------------------------------------------------------------------
-- State (filled by RE_QuestUpdated)
--------------------------------------------------------------------

local gui: ScreenGui
local backdrop: Frame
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

-- Rounded track + green fill (design-system ProgressBar, animated fills)
local function progressBar(props: { Parent: Instance, Position: UDim2, Size: UDim2, Ratio: number })
        local bar = UIComponents.ProgressBar({
                Position = props.Position,
                Size = props.Size,
                FillColor = D.Color.Primary,
                Z = 3,
                Parent = props.Parent,
        })
        bar.Fill.Size = UDim2.new(math.clamp(props.Ratio, 0, 1), 0, 1, 0)
end

-- state: "ready" (clickable gold), "claimed" (TERMINE), "locked" (grayed).
local function claimButton(props: { Parent: Instance, Position: UDim2, Size: UDim2, AnchorPoint: Vector2?, State: string, Text: string?, OnClick: (() -> ())? }): TextButton
        local anchor = props.AnchorPoint or Vector2.new(1, 0.5)
        local btn = UIComponents.Button({
                Name = "Claim",
                AnchorPoint = anchor,
                Position = props.Position,
                Size = props.Size,
                Text = props.Text or "RECLAMER",
                Variant = "Accent",
                Z = 3,
                Parent = props.Parent,
        })
        if props.State == "ready" then
                UIComponents.StyleButton(btn, "Accent", true)
                btn.MouseButton1Click:Connect(function()
                        if props.OnClick then
                                props.OnClick()
                        end
                end)
        elseif props.State == "claimed" then
                UIComponents.StyleButton(btn, "Secondary", false)
                btn.Text = "TERMINE"
                btn.TextColor3 = D.Color.Success
                btn.TextTransparency = 0
        else
                UIComponents.StyleButton(btn, "Secondary", false)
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

local dockEntry: { [string]: any }? = nil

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
        if dockEntry ~= nil and dockEntry.SetBadge ~= nil then
                dockEntry.SetBadge(count)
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
                local cardAccent = D.Color.Accent
                if complete then
                        cardAccent = D.Color.Success
                end
                local card = UIComponents.Card({
                        Name = "QuestCard" .. tostring(index),
                        Size = UDim2.new(1, -12, 0, 112),
                        Position = UDim2.new(0, 0, 0, y),
                        Accent = cardAccent,
                        Parent = page,
                })
                local cardTitle = label({
                        Size = UDim2.new(1, -160, 0, 24),
                        Position = UDim2.new(0, 14, 0, 8),
                        BackgroundTransparency = 1,
                        Text = tostring(quest.Desc or "Quete"),
                        TextColor3 = D.Color.Text,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        TextTruncate = Enum.TextTruncate.AtEnd,
                        ZIndex = 3,
                        Parent = card,
                })
                UIComponents.ApplyFont(cardTitle, "Subhead")
                local cardReward = label({
                        Size = UDim2.new(1, -160, 0, 20),
                        Position = UDim2.new(0, 14, 0, 34),
                        BackgroundTransparency = 1,
                        Text = "Recompense : " .. rewardText(quest.Reward),
                        TextColor3 = D.Color.Accent,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        TextTruncate = Enum.TextTruncate.AtEnd,
                        ZIndex = 3,
                        Parent = card,
                })
                UIComponents.ApplyFont(cardReward, "Caption")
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
                        TextColor3 = D.Color.TextMuted,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        ZIndex = 3,
                        Parent = card,
                }).Font = D.Font.Mono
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
                local achAccent = D.Color.Ruby
                if claimed then
                        achAccent = D.Color.Success
                end
                local card = UIComponents.Card({
                        Name = "AchievementCard" .. tostring(index),
                        Size = UDim2.new(1, -8, 0, 64),
                        Accent = achAccent,
                        LayoutOrder = index,
                        Parent = achList,
                })
                local achTitle = label({
                        Size = UDim2.new(1, -140, 0, 22),
                        Position = UDim2.new(0, 14, 0, 6),
                        BackgroundTransparency = 1,
                        Text = tostring(achievement.Name or "Succes"),
                        TextColor3 = D.Color.Text,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        TextTruncate = Enum.TextTruncate.AtEnd,
                        ZIndex = 3,
                        Parent = card,
                })
                UIComponents.ApplyFont(achTitle, "Subhead")
                local achReward = label({
                        Size = UDim2.new(1, -140, 0, 16),
                        Position = UDim2.new(0, 14, 0, 28),
                        BackgroundTransparency = 1,
                        Text = "Recompense : " .. rewardText(achievement.Reward),
                        TextColor3 = D.Color.Accent,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        TextTruncate = Enum.TextTruncate.AtEnd,
                        ZIndex = 3,
                        Parent = card,
                })
                UIComponents.ApplyFont(achReward, "Caption")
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
                        TextColor3 = D.Color.TextMuted,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        ZIndex = 3,
                        Parent = card,
                }).Font = D.Font.Mono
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

local function buildBackdropLayer()
        backdrop = frame({
                Name = "QuestBackdrop",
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
                QuestUI.SetVisible(false)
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
        -- panel scale for the shared Motion.EnterPanel/ExitPanel pop
        mk("UIScale", { Name = "PanelScale", Scale = 1, Parent = panel })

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
-- Build: panel shell, tabs, pages
--------------------------------------------------------------------

function QuestUI.SetVisible(value: boolean)
        if not panel then
                return
        end
        local target = value == true
        if panel.Visible == target then
                return
        end
        Dock.SetOpen("Quests", target)
        if target then
                -- cross-family exclusivity: close any open shop-family panel
                if Services.UIController ~= nil then
                        Services.UIController.ClosePanels()
                end
                backdrop.Visible = true
                Motion.Play(backdrop, { BackgroundTransparency = 0.42 }, "Enter", "QuestBackdrop")
                panel.Visible = true
                Motion.EnterPanel(panel)
                playCue("Click")
                renderTab()
        else
                Motion.Play(backdrop, { BackgroundTransparency = 1 }, "Exit", "QuestBackdrop")
                task.delay(D.Motion.Duration.Quick, function()
                        if panel.Visible == false then
                                backdrop.Visible = false
                        end
                end)
                Motion.ExitPanel(panel)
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
                DisplayOrder = D.Layer.Panel, -- same layer as other panels
                Parent = player:WaitForChild("PlayerGui"),
        })
        Responsive.Apply(gui)

        buildBackdropLayer()
        buildPanel()

        -- unified dock entry (badge counts claimable rewards)
        dockEntry = Dock.Register({
                Key = "Quests",
                Label = "QUETES",
                Hotkey = "Q",
                Order = 3,
                Accent = D.Color.Accent,
                OnToggle = function()
                        QuestUI.Toggle()
                end,
        })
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
                elseif input.KeyCode == Enum.KeyCode.Escape and panel.Visible then
                        QuestUI.SetVisible(false)
                end
        end)
end

return QuestUI
