--!strict
-- WAVE HUNT — QuestUI v2: retention hub (daily quests, achievements, daily
-- bonus streak, weekly codes), rebuilt on the design system v2.
--
--   - Panel shell with scroll glyph + live subtitle (claimable count)
--   - TabBar v2 with per-tab icons: QUETES / SUCCES / BONUS / CODES
--   - quest cards: scroll icon + progress bar with inline counter + reward
--     chip + claim state (ready gold / locked dim / claimed success)
--   - achievement cards with trophy identity
--   - bonus streak: connected day path with potion markers, today highlighted
--   - HUD button "QUETES" sits in the Dock with a red badge = claimable
--     rewards (quests + achievements + today's streak bonus)
--   - open state reported to UIController (world-FX suppression + deferred
--     celebration alerts stay exact)
-- The Q key is owned HERE (F = shop and R = ranch stay in UIController).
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
local Icons = require(Modules:WaitForChild("Icons"))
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
local panelSubtitle: TextLabel
local achList: ScrollingFrame
local codeInput: TextBox

local tabStrip: { [string]: any }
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
                if child:IsA("GuiObject") then
                        child:Destroy()
                end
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
        UIComponents.EmptyState({
                Icon = "scroll",
                Title = text,
                Hint = "",
                Parent = parent,
        })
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
                Icon = "coin",
                IconSize = 12,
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
-- Red badge on the dock entry: claimable quests + achievements + daily bonus
--------------------------------------------------------------------

local dockEntry: { [string]: any }? = nil

local function claimableCount(): number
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
        return count
end

local function updateBadge()
        if dockEntry ~= nil and dockEntry.SetBadge ~= nil then
                dockEntry.SetBadge(claimableCount())
        end
        if panelSubtitle ~= nil then
                local n = claimableCount()
                if n > 0 then
                        panelSubtitle.Text = tostring(n) .. " recompense(s) prete(s)"
                else
                        panelSubtitle.Text = "Objectifs quotidiens et paliers"
                end
        end
end

--------------------------------------------------------------------
-- Tab 1: QUETES DU JOUR (3 quests, progress + reward + claim)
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
                local shell = UIComponents.Card({
                        Name = "QuestCard" .. tostring(index),
                        Size = UDim2.new(1, -12, 0, 112),
                        Position = UDim2.new(0, 0, 0, (index - 1) * 120),
                        Accent = cardAccent,
                        Icon = "scroll",
                        IconColor = cardAccent,
                        LayoutOrder = index,
                        Parent = page,
                })
                local card = shell.Root
                local cardScale = Instance.new("UIScale")
                cardScale.Name = "CardScale"
                cardScale.Scale = 0.94
                cardScale.Parent = card

                local cardTitle = label({
                        Size = UDim2.new(1, 0, 0, 24),
                        Position = UDim2.new(0, 0, 0, 6),
                        BackgroundTransparency = 1,
                        Text = tostring(quest.Desc or "Quete"),
                        TextColor3 = D.Color.Text,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        TextTruncate = Enum.TextTruncate.AtEnd,
                        ZIndex = 3,
                        Parent = shell.Content,
                })
                UIComponents.ApplyFont(cardTitle, "Subhead")

                -- reward chip (real reward value)
                UIComponents.Chip({
                        Name = "RewardChip",
                        Text = rewardText(quest.Reward),
                        BackgroundColor = D.Color.Surface3,
                        TextColor = D.Color.Accent,
                        Position = UDim2.new(0, 0, 0, 32),
                        Z = 3,
                        Parent = shell.Content,
                })

                local goal = tonumber(quest.Goal) or 1
                local progress = tonumber(quest.Progress) or 0
                local ratio = 0
                if goal > 0 then
                        ratio = progress / goal
                end
                local bar = UIComponents.ProgressBar({
                        Position = UDim2.new(0, 0, 1, -26),
                        Size = UDim2.new(1, -130, 0, 14),
                        FillColor = complete and D.Color.Success or D.Color.Primary,
                        Z = 3,
                        Parent = shell.Content,
                })
                bar.Fill.Size = UDim2.new(math.clamp(ratio, 0, 1), 0, 1, 0)
                local counter = label({
                        Size = UDim2.new(0, 110, 0, 14),
                        Position = UDim2.new(1, -118, 1, -26),
                        BackgroundTransparency = 1,
                        Text = tostring(progress) .. "/" .. tostring(goal),
                        TextColor3 = D.Color.TextMuted,
                        TextXAlignment = Enum.TextXAlignment.Right,
                        ZIndex = 3,
                        Parent = shell.Content,
                })
                UIComponents.ApplyFont(counter, "Caption")
                counter.Font = D.Font.Mono

                local questId = tostring(quest.Id or "")
                claimButton({
                        Parent = shell.Action,
                        Position = UDim2.new(1, 0, 0.5, 0),
                        Size = UDim2.new(0, 130, 0, 44),
                        State = state,
                        OnClick = function()
                                invokeClaim("Quest", questId)
                        end,
                })
        end
        -- entrance stagger
        local cards: { Instance } = {}
        for _, child in ipairs(page:GetChildren()) do
                if child:IsA("GuiObject") and string.sub(child.Name, 1, 9) == "QuestCard" then
                        table.insert(cards, child)
                end
        end
        if #cards > 0 then
                Motion.Stagger(cards, function(card: Instance)
                        local scale = card:FindFirstChild("CardScale") :: UIScale?
                        if scale ~= nil then
                                Motion.Play(scale :: Instance, { Scale = 1 }, "Pop", "CardIn")
                        end
                end)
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
                local shell = UIComponents.Card({
                        Name = "AchievementCard" .. tostring(index),
                        Size = UDim2.new(1, -8, 0, 64),
                        Accent = achAccent,
                        Icon = "trophy",
                        IconColor = achAccent,
                        LayoutOrder = index,
                        Parent = achList,
                })
                local achTitle = label({
                        Size = UDim2.new(1, 0, 0, 22),
                        Position = UDim2.new(0, 0, 0, 6),
                        BackgroundTransparency = 1,
                        Text = tostring(achievement.Name or "Succes"),
                        TextColor3 = D.Color.Text,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        TextTruncate = Enum.TextTruncate.AtEnd,
                        ZIndex = 3,
                        Parent = shell.Content,
                })
                UIComponents.ApplyFont(achTitle, "Subhead")
                local achReward = label({
                        Size = UDim2.new(1, 0, 0, 16),
                        Position = UDim2.new(0, 0, 0, 28),
                        BackgroundTransparency = 1,
                        Text = "Recompense : " .. rewardText(achievement.Reward),
                        TextColor3 = D.Color.Accent,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        TextTruncate = Enum.TextTruncate.AtEnd,
                        ZIndex = 3,
                        Parent = shell.Content,
                })
                UIComponents.ApplyFont(achReward, "Caption")
                local goal = tonumber(achievement.Goal) or 1
                local progress = tonumber(achievement.Progress) or 0
                local ratio = 0
                if goal > 0 then
                        ratio = progress / goal
                end
                local bar = UIComponents.ProgressBar({
                        Position = UDim2.new(0, 0, 1, -14),
                        Size = UDim2.new(1, -170, 0, 10),
                        FillColor = complete and D.Color.Success or D.Color.Primary,
                        Z = 3,
                        Parent = shell.Content,
                })
                bar.Fill.Size = UDim2.new(math.clamp(ratio, 0, 1), 0, 1, 0)
                label({
                        Size = UDim2.new(0, 100, 0, 10),
                        Position = UDim2.new(1, -160, 1, -14),
                        BackgroundTransparency = 1,
                        Text = tostring(progress) .. "/" .. tostring(goal),
                        TextColor3 = D.Color.TextMuted,
                        TextXAlignment = Enum.TextXAlignment.Right,
                        ZIndex = 3,
                        Parent = shell.Content,
                }).Font = D.Font.Mono
                local achievementId = tostring(achievement.Id or "")
                claimButton({
                        Parent = shell.Action,
                        Position = UDim2.new(1, 0, 0.5, 0),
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
-- Tab 3: BONUS QUOTIDIEN — connected streak path + today's claim
--------------------------------------------------------------------

local function renderBonusPage(page: Frame)
        clearChildren(page)
        if not gotPayload then
                pagePlaceholder(page, "Connexion au serveur...")
                return
        end
        local header = label({
                Size = UDim2.new(1, -16, 0, 24),
                Position = UDim2.new(0, 8, 0, 4),
                BackgroundTransparency = 1,
                Text = "Serie : " .. tostring(streakCount) .. " jour(s)   |   Bonus du jour : " .. Util.Short(streakNextReward) .. " $",
                TextColor3 = D.Color.Text,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = page,
        })
        local cap = Config.Retention.StreakCap
        -- connected streak path: day tokens joined by segment rails
        for day = 1, cap do
                local amount = Config.Retention.StreakBase * (Config.Retention.StreakGrowth ^ (day - 1))
                local filled = day <= streakCount
                local isToday = day == streakCount + 1 and not streakClaimedToday
                local tokenColor = D.Color.Surface2
                local dayColor = D.Color.Text
                local amountColor = D.Color.TextMuted
                if filled then
                        tokenColor = D.Color.Accent
                        dayColor = D.Color.TextOnAccent
                        amountColor = D.Color.TextOnAccent
                elseif isToday then
                        tokenColor = D.Color.Surface3
                        dayColor = D.Color.Accent
                end
                local token = frame({
                        Name = "Token" .. tostring(day),
                        Position = UDim2.new((day - 1) / cap, 4, 0, 36),
                        Size = UDim2.new(1 / cap, -8, 0, 92),
                        BackgroundColor3 = tokenColor,
                        BackgroundTransparency = filled and 0 or 0.25,
                        BorderSizePixel = 0,
                        Parent = page,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = token })
                if not filled then
                        mk("UIStroke", {
                                Color = isToday and D.Color.Accent or D.Color.AccentDark,
                                Thickness = isToday and D.Stroke.Standard or D.Stroke.Hairline,
                                Transparency = isToday and 0.25 or 0.6,
                                Parent = token,
                        })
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
                        local potionRow = frame({
                                Name = "PotionMark",
                                Position = UDim2.new(0, 4, 0, 58),
                                Size = UDim2.new(1, -8, 0, 16),
                                BackgroundTransparency = 1,
                                Parent = token,
                        })
                        Icons.Create("potion", {
                                Parent = potionRow,
                                Position = UDim2.new(0.5, 22, 0.5, 0),
                                AnchorPoint = Vector2.new(1, 0.5),
                                Size = 10,
                                Color = filled and dayColor or D.Color.TextMuted,
                                ZIndex = 3,
                        })
                        local potionText = label({
                                Size = UDim2.new(1, -8, 0, 14),
                                Position = UDim2.new(0, 4, 0, 1),
                                BackgroundTransparency = 1,
                                Text = "POTION",
                                TextColor3 = filled and dayColor or D.Color.TextMuted,
                                TextScaled = true,
                                Font = Enum.Font.GothamBold,
                                Parent = potionRow,
                        })
                        potionText.TextXAlignment = Enum.TextXAlignment.Right
                end
                -- connector segment between tokens
                if day < cap then
                        local connector = frame({
                                Name = "Link" .. tostring(day),
                                AnchorPoint = Vector2.new(0, 0.5),
                                Position = UDim2.new(day / cap, 0, 0, 82),
                                Size = UDim2.new(1 / cap, 0, 0, 3),
                                BackgroundColor3 = day < streakCount and D.Color.Accent or D.Color.Surface3,
                                BackgroundTransparency = day < streakCount and 0.3 or 0.6,
                                BorderSizePixel = 0,
                                ZIndex = 2,
                                Parent = page,
                        })
                        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = connector })
                end
        end
        local status = label({
                Name = "Status",
                Size = UDim2.new(1, -16, 0, 22),
                Position = UDim2.new(0, 8, 0, 144),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.Accent,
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
                status.TextColor3 = D.Color.TextMuted
        else
                status.Text = "Bonus d'aujourd'hui pret : " .. Util.Short(streakNextReward) .. " $"
                status.TextColor3 = D.Color.Accent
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
-- Tab dispatch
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
        UIComponents.SectionLabel({
                Text = "CODE HEBDOMADAIRE",
                Position = UDim2.new(0, 8, 0, 8),
                Parent = page,
        })
        label({
                Size = UDim2.new(1, -16, 0, 22),
                Position = UDim2.new(0, 8, 0, 26),
                BackgroundTransparency = 1,
                Text = "Recompenses en cash ou potion. Un essai par code.",
                TextColor3 = D.Color.TextMuted,
                TextScaled = true,
                Font = Enum.Font.Gotham,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = page,
        })
        local bar = frame({
                Name = "CodeBar",
                Size = UDim2.new(1, -16, 0, 44),
                Position = UDim2.new(0, 8, 0, 56),
                BackgroundTransparency = 1,
                Parent = page,
        })
        codeInput = mk("TextBox", {
                Name = "CodeInput",
                Size = UDim2.new(0.62, 0, 1, 0),
                Position = UDim2.new(0, 0, 0, 0),
                BackgroundColor3 = D.Color.Surface2,
                PlaceholderText = "ENTRE UN CODE",
                Text = "",
                TextColor3 = D.Color.Text,
                PlaceholderColor3 = D.Color.TextFaint,
                ClearTextOnFocus = false,
                Parent = bar,
        }) :: TextBox
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = codeInput })
        mk("UIStroke", {
                Color = D.Color.Surface4,
                Thickness = D.Stroke.Hairline,
                Transparency = 0.4,
                Parent = codeInput,
        })
        local validate = UIComponents.Button({
                Name = "CodeValidate",
                Size = UDim2.new(0.35, 0, 1, 0),
                Position = UDim2.new(0.64, 0, 0, 0),
                Text = "VALIDER",
                Icon = "code",
                IconSize = 12,
                Variant = "Primary",
                Z = 4,
                Parent = bar,
        })
        validate.MouseButton1Click:Connect(submitCode)
        codeInput.FocusLost:Connect(function(enterPressed)
                if enterPressed then
                        submitCode()
                end
        end)
        label({
                Size = UDim2.new(1, -16, 0, 40),
                Position = UDim2.new(0, 8, 0, 112),
                BackgroundTransparency = 1,
                Text = "Les codes changent chaque semaine. Reste a l'affut du serveur officiel !",
                TextColor3 = D.Color.TextMuted,
                TextWrapped = true,
                Font = Enum.Font.Gotham,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = page,
        })
end

--------------------------------------------------------------------
-- Build: panel shell, tabs, pages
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
        local shell = UIComponents.Panel({
                Name = "QuestPanel",
                Title = "QUETES & BONUS",
                Subtitle = "Objectifs quotidiens et paliers",
                Icon = "scroll",
                Size = UDim2.new(0, 640, 0, 520),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Parent = gui,
        })
        panel = shell.Root
        panelSubtitle = shell.Subtitle
        shell.Close.MouseButton1Click:Connect(function()
                QuestUI.SetVisible(false)
        end)
        mk("UIScale", { Name = "PanelScale", Scale = 1, Parent = panel })

        tabStrip = UIComponents.TabBar({
                Name = "Tabs",
                Size = UDim2.new(1, -16, 0, 36),
                Position = UDim2.new(0, 8, 0, D.Metrics.Panel.Header + 2),
                Tabs = {
                        { Key = "Quests", Text = "QUETES", Icon = "scroll" },
                        { Key = "Achievements", Text = "SUCCES", Icon = "trophy" },
                        { Key = "Bonus", Text = "BONUS", Icon = "coin" },
                        { Key = "Codes", Text = "CODES", Icon = "code" },
                },
                OnSelect = switchTab,
                Parent = panel,
        })

        -- page 1: daily quests
        local questsPage = frame({
                Name = "QuestsPage",
                Size = UDim2.new(1, -16, 1, -100),
                Position = UDim2.new(0, 8, 0, D.Metrics.Panel.Header + 44),
                BackgroundTransparency = 1,
                Visible = true,
                Parent = panel,
        })
        tabPages["Quests"] = questsPage

        -- page 2: achievements (scrolling)
        achList = mk("ScrollingFrame", {
                Name = "AchievementsPage",
                Size = UDim2.new(1, -16, 1, -100),
                Position = UDim2.new(0, 8, 0, D.Metrics.Panel.Header + 44),
                BackgroundTransparency = 1,
                ScrollBarThickness = 4,
                ScrollBarImageColor3 = D.Color.AccentDark,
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
                Size = UDim2.new(1, -16, 1, -100),
                Position = UDim2.new(0, 8, 0, D.Metrics.Panel.Header + 44),
                BackgroundTransparency = 1,
                Visible = false,
                Parent = panel,
        })
        tabPages["Bonus"] = bonusPage

        -- page 4: codes (static)
        local codesPage = frame({
                Name = "CodesPage",
                Size = UDim2.new(1, -16, 1, -100),
                Position = UDim2.new(0, 8, 0, D.Metrics.Panel.Header + 44),
                BackgroundTransparency = 1,
                Visible = false,
                Parent = panel,
        })
        tabPages["Codes"] = codesPage
        buildCodesPage(codesPage)
end

--------------------------------------------------------------------
-- Open / close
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
        -- report open state so UIController suppression stays exact
        if Services.UIController ~= nil and Services.UIController.OnExternalPanel ~= nil then
                pcall(function()
                        Services.UIController.OnExternalPanel(target)
                end)
        end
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
                Icon = "scroll",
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
