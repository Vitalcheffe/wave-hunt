--!strict
-- WAVE HUNT — UIController: HUD, weapon bar, wave banner, dice overlay,
-- capture banner, shop panel (F), ranch panel (R), zone fog lerp.
-- Style: charcoal panels, warm brass accents, bright natural world. No neon slop.
-- Vague UI quetes: QuestUI.lua owns the Q key and its own ScreenGui. Only two
-- contained retouches here: HUD "Zone suivante" hint + viewport-driven UIScale.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local UIController = {}

local Services: { [string]: any } = {}

local player = Players.LocalPlayer

local gui: ScreenGui
local mobileScale: UIScale

local mk = Util.Make

local function label(props: { [string]: any }): TextLabel
        return mk("TextLabel", props) :: TextLabel
end

local function frame(props: { [string]: any }): Frame
        return mk("Frame", props) :: Frame
end

local function button(props: { [string]: any }): TextButton
        return mk("TextButton", props) :: TextButton
end

local THEME = Config.Theme

--------------------------------------------------------------------
-- HUD: cash / income / range bar
--------------------------------------------------------------------

local cashLabel: TextLabel
local incomeLabel: TextLabel
local rangeLabel: TextLabel
local rangeBar: Frame
local rangeFill: Frame
local carriedBanner: Frame
local carriedLabel: TextLabel
local nextZoneLabel: TextLabel

local function buildHUD()
        local panel = frame({
                Name = "HUD",
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, -12, 0, 12),
                Size = UDim2.new(0, 260, 0, 140),
                BackgroundColor3 = THEME.Background,
                BackgroundTransparency = 0.12,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 10), Parent = panel })
        mk("UIStroke", { Color = THEME.AccentDark, Thickness = 1.5, Transparency = 0.35, Parent = panel })

        cashLabel = label({
                Name = "Cash",
                Size = UDim2.new(1, -20, 0, 42),
                Position = UDim2.new(0, 10, 0, 8),
                BackgroundTransparency = 1,
                Text = "0 $",
                TextColor3 = THEME.Accent,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = panel,
        })
        incomeLabel = label({
                Name = "Income",
                Size = UDim2.new(1, -20, 0, 22),
                Position = UDim2.new(0, 10, 0, 52),
                BackgroundTransparency = 1,
                Text = "+0 $/s",
                TextColor3 = THEME.MutedText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = panel,
        })

        rangeBar = frame({
                Name = "RangeBar",
                Size = UDim2.new(1, -20, 0, 14),
                Position = UDim2.new(0, 10, 0, 82),
                BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                Parent = panel,
        })
        mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = rangeBar })
        rangeFill = frame({
                Name = "Fill",
                Size = UDim2.new(0.1, 0, 1, 0),
                BackgroundColor3 = THEME.Primary,
                Parent = rangeBar,
        })
        mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = rangeFill })
        rangeLabel = label({
                Name = "RangeText",
                Size = UDim2.new(1, -20, 0, 16),
                Position = UDim2.new(0, 10, 0, 100),
                BackgroundTransparency = 1,
                Text = "Portee 80",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = panel,
        })

        -- "Zone suivante" hint (retouche minimale, vague UI quetes): filled by applyStats
        nextZoneLabel = label({
                Name = "NextZone",
                Size = UDim2.new(1, -20, 0, 16),
                Position = UDim2.new(0, 10, 0, 118),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = THEME.MutedText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = panel,
        })

        carriedBanner = frame({
                Name = "CarriedBanner",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, 12, 1, -12),
                Size = UDim2.new(0, 300, 0, 44),
                BackgroundColor3 = THEME.PrimaryDark,
                Visible = false,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = carriedBanner })
        carriedLabel = label({
                Size = UDim2.new(1, -16, 1, 0),
                Position = UDim2.new(0, 8, 0, 0),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                Parent = carriedBanner,
        })
end

--------------------------------------------------------------------
-- Wave banner (top-center)
--------------------------------------------------------------------

local wavePill: Frame
local waveLabel: TextLabel

local function buildWaveBanner()
        wavePill = frame({
                Name = "WaveBanner",
                AnchorPoint = Vector2.new(0.5, 0),
                Position = UDim2.new(0.5, 0, 0, 12),
                Size = UDim2.new(0, 340, 0, 40),
                BackgroundColor3 = THEME.Background,
                BackgroundTransparency = 0.15,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = wavePill })
        mk("UIStroke", { Color = THEME.MutedText, Thickness = 1, Transparency = 0.5, Parent = wavePill })
        waveLabel = label({
                Size = UDim2.new(1, -16, 1, 0),
                Position = UDim2.new(0, 8, 0, 0),
                BackgroundTransparency = 1,
                Text = "VAGUE DANS 100 s",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                Parent = wavePill,
        })
end

-- Live wave pill update, driven by RE_WaveUpdate and by stats.Wave.
-- The wave color is derived CLIENT-side (the server no longer ships a Color
-- field in the payload): Config.Wave.Types[Type].Color, guarded for a nil
-- or unknown Type.
local function updateWavePill(phase: string, typeName: string, countdown: number?)
        if phase == "Sweep" then
                local waveType = Config.Wave.Types[typeName]
                local pillColor = THEME.Danger
                if waveType and waveType.Color then
                        pillColor = waveType.Color
                end
                wavePill.BackgroundColor3 = pillColor
                waveLabel.Text = "VAGUE " .. string.upper(typeName) .. " EN COURS !"
        elseif phase == "Warning" then
                wavePill.BackgroundColor3 = THEME.WaveWarning
                waveLabel.Text = "VAGUE " .. string.upper(typeName) .. " DANS " .. tostring(countdown) .. " s"
        else
                wavePill.BackgroundColor3 = THEME.Background
                waveLabel.Text = "Prochaine vague dans " .. tostring(countdown) .. " s"
        end
end

--------------------------------------------------------------------
-- Golden Hour banner (below the wave pill) + alpha alert toasts
--------------------------------------------------------------------

local goldenPill: Frame
local goldenLabel: TextLabel
local goldenRunning = false

local function buildGoldenBanner()
        goldenPill = frame({
                Name = "GoldenBanner",
                AnchorPoint = Vector2.new(0.5, 0),
                Position = UDim2.new(0.5, 0, 0, 58),
                Size = UDim2.new(0, 430, 0, 34),
                BackgroundColor3 = THEME.MaterialGold,
                BackgroundTransparency = 0.1,
                Visible = false,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = goldenPill })
        mk("UIStroke", { Color = THEME.AccentDark, Thickness = 1.5, Transparency = 0.3, Parent = goldenPill })
        goldenLabel = label({
                Size = UDim2.new(1, -16, 1, 0),
                Position = UDim2.new(0, 8, 0, 0),
                BackgroundTransparency = 1,
                Text = "HEURE D'OR",
                TextColor3 = Color3.fromRGB(50, 40, 20),
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = goldenPill,
        })
end

-- server-wide surge countdown (one driver at a time)
local function startGoldenCountdown(duration: number)
        if goldenRunning then
                return
        end
        goldenRunning = true
        task.spawn(function()
                local endsAt = os.clock() + duration
                while os.clock() < endsAt do
                        local left = math.ceil(endsAt - os.clock())
                        goldenLabel.Text = "HEURE D'OR ! Chance x2 - Revenus x1.5 - " .. tostring(left) .. " s"
                        task.wait(1)
                end
                goldenRunning = false
                goldenPill.Visible = false
        end)
end

local function onEventBanner(payload: { [string]: any })
        if type(payload) ~= "table" then
                return
        end
        local kind = payload.Kind
        if kind == "GoldenHour" then
                if payload.Phase == "Start" then
                        goldenPill.Visible = true
                        startGoldenCountdown(tonumber(payload.Duration) or 90)
                else
                        goldenPill.Visible = false
                end
        elseif kind == "AlphaSpawn" then
                if Services.Notifications then
                        Services.Notifications.Show(
                                "ALERTE ALPHA : " .. tostring(payload.Species) .. " rode en Zone " .. tostring(payload.Zone) .. " !",
                                "info"
                        )
                end
        elseif kind == "AlphaDown" then
                if Services.Notifications then
                        Services.Notifications.Show(
                                tostring(payload.By) .. " a abattu l'ALPHA " .. tostring(payload.Species) .. " !",
                                "success"
                        )
                end
        end
end

--------------------------------------------------------------------
-- Weapon bar (bottom-center)
--------------------------------------------------------------------

local weaponButtons: { { [string]: any } } = {}
local InvokeSetWeapon: (number) -> ()
local refreshRanch: (any) -> ()
local refreshAll: () -> ()

local function buildWeaponBar()
        local bar = frame({
                Name = "WeaponBar",
                AnchorPoint = Vector2.new(0.5, 1),
                Position = UDim2.new(0.5, 0, 1, -12),
                Size = UDim2.new(0, 8 * 74 - 10, 0, 64),
                BackgroundColor3 = THEME.Background,
                BackgroundTransparency = 0.25,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 10), Parent = bar })
        for id = 1, #Config.Weapons do
                local weapon = Config.Weapons[id]
                local btn = button({
                        Name = "Weapon" .. id,
                        Size = UDim2.new(0, 64, 0, 52),
                        Position = UDim2.new(0, (id - 1) * 74 + 6, 0, 6),
                        BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                        Text = "",
                        AutoButtonColor = true,
                        Parent = bar,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = btn })
                label({
                        Name = "Key",
                        Size = UDim2.new(0, 20, 0, 16),
                        Position = UDim2.new(0, 4, 0, 2),
                        BackgroundTransparency = 1,
                        Text = tostring(id),
                        TextColor3 = THEME.MutedText,
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        Parent = btn,
                })
                label({
                        Name = "Dice",
                        Size = UDim2.new(1, -8, 0, 18),
                        Position = UDim2.new(0, 4, 0, 18),
                        BackgroundTransparency = 1,
                        Text = tostring(weapon.Dice) .. "x D",
                        TextColor3 = THEME.Accent,
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        Parent = btn,
                })
                local costLabel = label({
                        Name = "Cost",
                        Size = UDim2.new(1, -8, 0, 14),
                        Position = UDim2.new(0, 4, 0, 36),
                        BackgroundTransparency = 1,
                        Text = Util.Short(weapon.Cost) .. " $",
                        TextColor3 = THEME.MutedText,
                        TextScaled = true,
                        Font = Enum.Font.Gotham,
                        Parent = btn,
                })
                table.insert(weaponButtons, { Button = btn, Cost = costLabel, Id = id })
                btn.MouseButton1Click:Connect(function()
                        local profile = Services.StatsCache
                        InvokeSetWeapon(id)
                end)
        end
end

local function refreshWeaponBar(ranchState: { [string]: any })
        if not ranchState then
                return
        end
        local owned: { [number]: boolean } = {}
        for _, id in ipairs(ranchState.WeaponsOwned or {}) do
                owned[id] = true
        end
        for _, entry in ipairs(weaponButtons) do
                local isOwned = owned[entry.Id]
                local isCurrent = ranchState.CurrentWeapon == entry.Id
                if isCurrent then
                        entry.Button.BackgroundColor3 = THEME.Primary
                elseif isOwned then
                        entry.Button.BackgroundColor3 = Color3.fromRGB(62, 66, 70)
                else
                        entry.Button.BackgroundColor3 = Color3.fromRGB(40, 42, 45)
                end
                if isOwned then
                        if ranchState.CurrentWeapon == entry.Id then
                                entry.Cost.Text = "EN MAIN"
                        else
                                entry.Cost.Text = "ACHETE"
                        end
                else
                        entry.Cost.Text = Util.Short(Config.Weapons[entry.Id].Cost) .. " $"
                end
        end
end

InvokeSetWeapon = function(id: number)
        local rf = Services.RemoteService.Function(Config.Remotes.RF_SetWeapon)
        rf:InvokeServer(id)
        refreshRanch(nil)
end

--------------------------------------------------------------------
-- Rebirth bar (HUD bottom-left): persistent button + Rebirths badge
--------------------------------------------------------------------

local rebirthButton: TextButton
local rebirthCountLabel: TextLabel

local function buildRebirthBar()
        local panel = frame({
                Name = "RebirthBar",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, 12, 1, -64),
                Size = UDim2.new(0, 250, 0, 46),
                BackgroundColor3 = THEME.Background,
                BackgroundTransparency = 0.12,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 10), Parent = panel })
        mk("UIStroke", { Color = THEME.AccentDark, Thickness = 1.5, Transparency = 0.35, Parent = panel })

        -- persistent Rebirths count badge ("R3") next to the button
        local badge = frame({
                Name = "Count",
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 6, 0.5, 0),
                Size = UDim2.new(0, 46, 1, -12),
                BackgroundColor3 = THEME.Accent,
                Parent = panel,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = badge })
        rebirthCountLabel = label({
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "R0",
                TextColor3 = THEME.Background,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = badge,
        })

        rebirthButton = button({
                Name = "Rebirth",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -6, 0.5, 0),
                Size = UDim2.new(1, -62, 1, -12),
                BackgroundColor3 = THEME.Accent,
                Text = "REBIRTH  -- $",
                TextColor3 = THEME.Background,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                AutoButtonColor = true,
                Parent = panel,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = rebirthButton })
        rebirthButton.MouseButton1Click:Connect(function()
                local rf = Services.RemoteService.Function(Config.Remotes.RF_Rebirth)
                local ok, result = pcall(function()
                        return rf:InvokeServer()
                end)
                if ok and type(result) == "table" and result.Ok == true then
                        if Services.SoundController then
                                Services.SoundController.Play("Rebirth")
                        end
                        if Services.Notifications then
                                Services.Notifications.Show("Rebirth ! x2 revenus permanents", "success")
                        end
                        refreshAll()
                        return
                end
                local errText = "Rebirth indisponible"
                if not ok then
                        errText = tostring(result)
                elseif type(result) == "table" and result.Err then
                        errText = tostring(result.Err)
                end
                if Services.Notifications then
                        Services.Notifications.Show(errText, "error")
                end
        end)
end

-- NextRebirthCost is the new field name; RebirthCost tolerated during migration.
local function refreshRebirth(stats: { [string]: any })
        if not stats then
                return
        end
        local cost = stats.NextRebirthCost or stats.RebirthCost or 0
        if type(cost) ~= "number" then
                cost = 0
        end
        local rebirths = stats.Rebirths or 0
        if type(rebirths) ~= "number" then
                rebirths = 0
        end
        local cash = stats.Cash
        if type(cash) ~= "number" then
                cash = 0
        end
        rebirthCountLabel.Text = "R" .. tostring(rebirths)
        rebirthButton.Text = "REBIRTH  " .. Util.Short(cost) .. " $"
        if cash >= cost then
                rebirthButton.BackgroundColor3 = THEME.Accent
                rebirthButton.TextColor3 = THEME.Background
        else
                rebirthButton.BackgroundColor3 = Color3.fromRGB(70, 60, 58)
                rebirthButton.TextColor3 = THEME.MutedText
        end
end

--------------------------------------------------------------------
-- Dice overlay + capture banner (center)
--------------------------------------------------------------------

local overlayFrame: Frame
local overlayDice: TextLabel
local overlayLuck: TextLabel
local capturePanel: Frame
local captureTitle: TextLabel
local captureDetails: TextLabel

local function buildOverlays()
        overlayFrame = frame({
                Name = "DiceOverlay",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, -120),
                Size = UDim2.new(0, 420, 0, 120),
                BackgroundTransparency = 1,
                Visible = false,
                Parent = gui,
        })
        overlayDice = label({
                Size = UDim2.new(1, 0, 0, 60),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = overlayFrame,
        })
        overlayLuck = label({
                Size = UDim2.new(1, 0, 0, 48),
                Position = UDim2.new(0, 0, 0, 62),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = THEME.Accent,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = overlayFrame,
        })

        capturePanel = frame({
                Name = "CaptureBanner",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, 40),
                Size = UDim2.new(0, 480, 0, 130),
                BackgroundColor3 = THEME.Background,
                BackgroundTransparency = 0.1,
                Visible = false,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 12), Parent = capturePanel })
        mk("UIStroke", { Color = THEME.Accent, Thickness = 2, Transparency = 0.2, Parent = capturePanel })
        captureTitle = label({
                Size = UDim2.new(1, -24, 0, 44),
                Position = UDim2.new(0, 12, 0, 8),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = THEME.Accent,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = capturePanel,
        })
        captureDetails = label({
                Size = UDim2.new(1, -24, 0, 66),
                Position = UDim2.new(0, 12, 0, 54),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.Gotham,
                Parent = capturePanel,
        })
end

local function showCapture(result: { [string]: any })
        -- animal impact cue, fired on RE_CaptureResult arrival
        if Services.SoundController then
                Services.SoundController.Play("Hit")
        end
        -- dice spin
        overlayFrame.Visible = true
        capturePanel.Visible = false
        task.spawn(function()
                local faces = result.Dice or { 1 }
                local steps = 14
                for i = 1, steps do
                        local shown = {}
                        for _, f in ipairs(faces) do
                                table.insert(shown, tostring(math.random(1, 9)))
                        end
                        overlayDice.Text = table.concat(shown, "  x  ")
                        task.wait(0.07)
                end
                local shown = {}
                for _, f in ipairs(faces) do
                        table.insert(shown, tostring(f))
                end
                overlayDice.Text = table.concat(shown, "  x  ")
                overlayLuck.Text = "LUCK x" .. Util.Short(result.Luck or 1)
                if Services.SoundController then
                        Services.SoundController.Play("Dice")
                end
                task.wait(1.1)
                overlayFrame.Visible = false
                -- capture banner
                local species = result.Species
                if type(species) ~= "table" then
                        species = {}
                end
                captureTitle.Text = (species.Name or "?") .. " attrape !"
                local detailLines = {
                        (species.Rarity or "?") .. "  -  " .. (result.SizeName or ""),
                        (result.MaterialName or "") .. "  -  " .. Util.Short(result.Value or 0) .. " $",
                        "Chance : " .. tostring(result.OneIn or "?"),
                }
                captureDetails.Text = table.concat(detailLines, "  |  ")
                capturePanel.Visible = true
                if Services.SoundController then
                        Services.SoundController.Play("Catch")
                end
                task.wait(2.2)
                capturePanel.Visible = false
        end)
end

--------------------------------------------------------------------
-- Shop panel (F) + Ranch panel (R)
--------------------------------------------------------------------

local shopPanel: Frame
local shopContent: Frame
local shopTabs: { { [string]: any } } = {}
local activeTab = "Weapon"

local function shopItemCard(props: { [string]: any }, y: number): Frame
        local card = frame({
                Name = "Card",
                Size = UDim2.new(1, -12, 0, 62),
                Position = UDim2.new(0, 6, 0, y),
                BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                Parent = props.Parent,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = card })
        label({
                Size = UDim2.new(0.6, 0, 0, 26),
                Position = UDim2.new(0, 10, 0, 6),
                BackgroundTransparency = 1,
                Text = props.Title or "",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = card,
        })
        label({
                Size = UDim2.new(0.6, 0, 0, 20),
                Position = UDim2.new(0, 10, 0, 34),
                BackgroundTransparency = 1,
                Text = props.Sub or "",
                TextColor3 = THEME.MutedText,
                TextScaled = true,
                Font = Enum.Font.Gotham,
                TextXAlignment = Enum.TextXAlignment.Left,
                Parent = card,
        })
        local buy = button({
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.new(0, 120, 0, 40),
                Text = props.PriceText or "",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                Parent = card,
        })
        if props.Affordable then
                buy.BackgroundColor3 = THEME.Primary
        else
                buy.BackgroundColor3 = Color3.fromRGB(70, 60, 58)
        end
        mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = buy })
        buy.MouseButton1Click:Connect(function()
                if props.OnBuy then
                        props.OnBuy()
                end
        end)
        return card
end

local function clearShopContent()
        for _, child in ipairs(shopContent:GetChildren()) do
                child:Destroy()
        end
end

local function tributeText(tribute: { [string]: any }?): string
        if not tribute then
                return ""
        end
        return "Tribut : " .. tostring(tribute.Count) .. " animal " .. tostring(tribute.Rarity) .. "+"
end

local function renderShopTab(stats: { [string]: any }, ranchState: { [string]: any })
        clearShopContent()
        local y = 8
        local rf = Services.RemoteService.Function(Config.Remotes.RF_BuyUpgrade)
        -- affordability compares need a real number (default 0 on partial payloads)
        local cash = 0
        if type(stats.Cash) == "number" then
                cash = stats.Cash
        end
        if activeTab == "Weapon" then
                for id = 1, #Config.Weapons do
                        local w = Config.Weapons[id]
                        local owned = table.find(ranchState.WeaponsOwned or {}, id) ~= nil
                        local current = ranchState.CurrentWeapon == id
                        local title = w.Name
                        if current then
                                title = w.Name .. "  [EN MAIN]"
                        end
                        local priceText = Util.Short(w.Cost) .. " $"
                        if owned then
                                priceText = "ACHETE"
                        end
                        local card = shopItemCard({
                                Title = title,
                                Sub = tostring(w.Dice) .. " des par tir",
                                PriceText = priceText,
                                Affordable = true,
                                OnBuy = function()
                                        if not owned then
                                                rf:InvokeServer("Weapon", id)
                                        else
                                                InvokeSetWeapon(id)
                                        end
                                        refreshAll()
                                end,
                                Parent = shopContent,
                        }, y)
                        y += 70
                end
        elseif activeTab == "Fence" then
                for i = 1, #Config.Enclosure.FenceLevels do
                        local f = Config.Enclosure.FenceLevels[i]
                        local state: string? = nil
                        if i < (ranchState.FenceLevel or 1) then
                                state = "TERMINE"
                        elseif i == ranchState.FenceLevel then
                                state = "ACTUEL"
                        end
                        if state then
                                shopItemCard({
                                        Title = f.Name .. "  [" .. state .. "]",
                                        Sub = tostring(f.Slots) .. " emplacements",
                                        PriceText = "-",
                                        Affordable = false,
                                        OnBuy = nil,
                                        Parent = shopContent,
                                }, y)
                        else
                                shopItemCard({
                                        Title = f.Name,
                                        Sub = tostring(f.Slots) .. " emplacements  " .. tributeText(f.Tribute),
                                        PriceText = Util.Short(f.Cost) .. " $",
                                        Affordable = cash >= f.Cost,
                                        OnBuy = function()
                                                rf:InvokeServer("Fence", i)
                                                refreshAll()
                                        end,
                                        Parent = shopContent,
                                }, y)
                        end
                        y += 70
                end
        elseif activeTab == "Treadmill" then
                for i = 2, #Config.Treadmill.Levels do
                        local lv = Config.Treadmill.Levels[i]
                        if i <= (ranchState.TreadmillLevel or 1) then
                                shopItemCard({
                                        Title = "Tapis niveau " .. tostring(i) .. "  [ACHETE]",
                                        Sub = "+1.5 vitesse",
                                        PriceText = "-",
                                        Affordable = false,
                                        OnBuy = nil,
                                        Parent = shopContent,
                                }, y)
                        else
                                shopItemCard({
                                        Title = "Tapis niveau " .. tostring(i),
                                        Sub = "+1.5 vitesse  " .. tributeText(lv.Tribute),
                                        PriceText = Util.Short(lv.Cost) .. " $",
                                        Affordable = cash >= lv.Cost,
                                        OnBuy = function()
                                                rf:InvokeServer("Treadmill", i)
                                                refreshAll()
                                        end,
                                        Parent = shopContent,
                                }, y)
                        end
                        y += 70
                end
        elseif activeTab == "Base" then
                for i = 2, #Config.BaseLevels.Levels do
                        local lv = Config.BaseLevels.Levels[i]
                        if i <= (ranchState.BaseLevel or 1) then
                                shopItemCard({
                                        Title = "Ranch niveau " .. tostring(i) .. "  [ACHETE]",
                                        Sub = "+6% revenus",
                                        PriceText = "-",
                                        Affordable = false,
                                        OnBuy = nil,
                                        Parent = shopContent,
                                }, y)
                        else
                                shopItemCard({
                                        Title = "Ranch niveau " .. tostring(i),
                                        Sub = "+6% revenus d'enclos  " .. tributeText(lv.Tribute),
                                        PriceText = Util.Short(lv.Cost) .. " $",
                                        Affordable = cash >= lv.Cost,
                                        OnBuy = function()
                                                rf:InvokeServer("Base", i)
                                                refreshAll()
                                        end,
                                        Parent = shopContent,
                                }, y)
                        end
                        y += 70
                end
        elseif activeTab == "Training" then
                for i = 2, #Config.Training do
                        local t = Config.Training[i]
                        if i <= (ranchState.TrainingLevel or 1) then
                                shopItemCard({
                                        Title = t.Name .. "  [ACHETE]",
                                        Sub = "+" .. tostring(t.Gain) .. " portee par tir sur le mannequin",
                                        PriceText = "-",
                                        Affordable = false,
                                        OnBuy = nil,
                                        Parent = shopContent,
                                }, y)
                        else
                                shopItemCard({
                                        Title = t.Name,
                                        Sub = "+" .. tostring(t.Gain) .. " portee par tir sur le mannequin",
                                        PriceText = Util.Short(t.Cost) .. " $",
                                        Affordable = cash >= t.Cost,
                                        OnBuy = function()
                                                rf:InvokeServer("Training", i)
                                                refreshAll()
                                        end,
                                        Parent = shopContent,
                                }, y)
                        end
                        y += 70
                end
        elseif activeTab == "Pass" then
                local passes = {
                        { Key = "LuckyCharm", Title = "Porte-Bonheur", Sub = "x1.5 LUCK sur chaque tir", Price = "ACHETER" },
                        { Key = "DoubleCash", Title = "Double Cash", Sub = "x2 revenus d'enclos", Price = "ACHETER" },
                        { Key = "VIP", Title = "VIP", Sub = "x1.5 revenus + badge", Price = "ACHETER" },
                        { Key = "SpeedBoost", Title = "Bottes de Vitesse", Sub = "+25% vitesse", Price = "ACHETER" },
                }
                for _, pass in ipairs(passes) do
                        local owned = stats.Passes and stats.Passes[pass.Key]
                        local title = pass.Title
                        if owned then
                                title = pass.Title .. "  [ACTIF]"
                        end
                        local priceText = pass.Price
                        if owned then
                                priceText = "ACTIF"
                        end
                        shopItemCard({
                                Title = title,
                                Sub = pass.Sub,
                                PriceText = priceText,
                                Affordable = not owned,
                                OnBuy = function()
                                        rf:InvokeServer("Pass", pass.Key)
                                end,
                                Parent = shopContent,
                        }, y)
                        y += 70
                end
        end
end

local ranchPanel: Frame
local ranchList: ScrollingFrame
local ranchInfo: TextLabel

local function buildRanchPanel()
        ranchPanel = frame({
                Name = "RanchPanel",
                AnchorPoint = Vector2.new(1, 1),
                Position = UDim2.new(1, -12, 1, -70),
                Size = UDim2.new(0, 360, 0, 420),
                BackgroundColor3 = THEME.Background,
                BackgroundTransparency = 0.1,
                Visible = false,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 10), Parent = ranchPanel })
        mk("UIStroke", { Color = THEME.AccentDark, Thickness = 1.5, Transparency = 0.35, Parent = ranchPanel })
        label({
                Size = UDim2.new(1, -16, 0, 30),
                Position = UDim2.new(0, 8, 0, 6),
                BackgroundTransparency = 1,
                Text = "MON RANCH",
                TextColor3 = THEME.Accent,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = ranchPanel,
        })
        ranchList = mk("ScrollingFrame", {
                Name = "List",
                Size = UDim2.new(1, -16, 0, 292),
                Position = UDim2.new(0, 8, 0, 40),
                BackgroundTransparency = 1,
                ScrollBarThickness = 4,
                CanvasSize = UDim2.new(0, 0, 0, 0),
                Parent = ranchPanel,
        }) :: ScrollingFrame
        ranchInfo = label({
                Size = UDim2.new(1, -16, 0, 20),
                Position = UDim2.new(0, 8, 0, 338),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = THEME.MutedText,
                TextScaled = true,
                Font = Enum.Font.Gotham,
                Parent = ranchPanel,
        })
        local equipBest = button({
                Name = "EquipBest",
                Size = UDim2.new(0, 168, 0, 44),
                Position = UDim2.new(0, 8, 0, 364),
                BackgroundColor3 = THEME.Accent,
                Text = "EQUIP BEST",
                TextColor3 = THEME.Background,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = ranchPanel,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = equipBest })
        equipBest.MouseButton1Click:Connect(function()
                local rf = Services.RemoteService.Function(Config.Remotes.RF_RanchAction)
                local ok, result = pcall(function()
                        return rf:InvokeServer("EquipBest", nil)
                end)
                if ok and type(result) == "table" and result.Ok == true then
                        if Services.Notifications then
                                Services.Notifications.Show("Equip BEST : meilleurs animaux gardes !", "success")
                        end
                        refreshAll()
                        return
                end
                local errText = "Equip BEST indisponible"
                if not ok then
                        errText = tostring(result)
                elseif type(result) == "table" and result.Err then
                        errText = tostring(result.Err)
                end
                if Services.Notifications then
                        Services.Notifications.Show(errText, "error")
                end
        end)
        local sellAll = button({
                Size = UDim2.new(0, 170, 0, 44),
                Position = UDim2.new(0, 182, 0, 364),
                BackgroundColor3 = THEME.Danger,
                Text = "TOUT VENDRE (60%)",
                TextColor3 = THEME.PanelText,
                TextScaled = true,
                Font = Enum.Font.GothamBold,
                Parent = ranchPanel,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = sellAll })
        sellAll.MouseButton1Click:Connect(function()
                local rf = Services.RemoteService.Function(Config.Remotes.RF_RanchAction)
                rf:InvokeServer("SellAll", nil)
                refreshAll()
        end)
end

local function renderRanchPanel(stats: { [string]: any }, ranchState: { [string]: any })
        if not ranchState or not ranchState.Animals then
                return
        end
        for _, child in ipairs(ranchList:GetChildren()) do
                child:Destroy()
        end
        local y = 0
        for _, animal in ipairs(ranchState.Animals) do
                local card = frame({
                        Size = UDim2.new(1, -8, 0, 54),
                        Position = UDim2.new(0, 0, 0, y),
                        BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                        Parent = ranchList,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = card })
                local nameText = (animal.Name or "?") .. " " .. (animal.Size or "")
                label({
                        Size = UDim2.new(1, -110, 0, 24),
                        Position = UDim2.new(0, 8, 0, 4),
                        BackgroundTransparency = 1,
                        Text = nameText,
                        TextColor3 = Util.RarityColor(animal.Rarity),
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        Parent = card,
                })
                local detailText = (animal.Material or "") .. "  -  " .. Util.Short(animal.Income or 0) .. " $/s"
                if (animal.Aura or 0) > 0 then
                        detailText = detailText .. "  -  AURA"
                end
                label({
                        Size = UDim2.new(1, -110, 0, 20),
                        Position = UDim2.new(0, 8, 0, 28),
                        BackgroundTransparency = 1,
                        Text = detailText,
                        TextColor3 = THEME.MutedText,
                        TextScaled = true,
                        Font = Enum.Font.Gotham,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        Parent = card,
                })
                local sell = button({
                        AnchorPoint = Vector2.new(1, 0),
                        Position = UDim2.new(1, -8, 0, 8),
                        Size = UDim2.new(0, 90, 0, 38),
                        BackgroundColor3 = THEME.Danger,
                        Text = "VENDRE",
                        TextColor3 = THEME.PanelText,
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        Parent = card,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, 8), Parent = sell })
                sell.MouseButton1Click:Connect(function()
                        local rf = Services.RemoteService.Function(Config.Remotes.RF_RanchAction)
                        rf:InvokeServer("Sell", animal.Index)
                        refreshAll()
                end)
                y += 62
        end
        ranchList.CanvasSize = UDim2.new(0, 0, 0, y)
        ranchInfo.Text = tostring(#ranchState.Animals) .. "/" .. tostring(ranchState.Slots or 5) .. " emplacements"
end

--------------------------------------------------------------------
-- Shooting: raycast on click (handler overridable by InputController)
--------------------------------------------------------------------

local shootHandler: (() -> ())? = nil

-- InputController replaces the default mouse-aim shoot with the full
-- pipeline (center-screen ray, cooldown gate, mobile button, tracers).
function UIController.SetShootHandler(fn: (() -> ())?)
        shootHandler = fn
end

local function onShoot()
        local camera = workspace.CurrentCamera
        local mouse = player:GetMouse()
        local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        local character = player.Character
        local exclude: { Instance } = { character or camera }
        -- FilterDescendantsInstances (classic, writable): Exclude is READ-ONLY
        params.FilterDescendantsInstances = exclude
        local result = workspace:Raycast(ray.Origin, ray.Direction * 1000, params)
        if not result then
                return
        end
        local instance = result.Instance
        local model = instance:FindFirstAncestorOfClass("Model")
        if not model then
                return
        end
        local kind = model:GetAttribute("Kind")
        if kind == "Animal" or kind == "Mystery" then
                local id = model:GetAttribute("AnimalId")
                if id then
                        local distance = (result.Position - camera.CFrame.Position).Magnitude
                        Services.RemoteService.Event(Config.Remotes.RE_Fire):FireServer({
                                TargetKind = kind,
                                TargetId = id,
                                Distance = distance,
                        })
                        if Services.SoundController then
                                Services.SoundController.Play("Fire")
                        end
                end
        elseif model.Name == "TrainingDummy" then
                Services.RemoteService.Event(Config.Remotes.RE_Fire):FireServer({
                        TargetKind = "Dummy",
                        TargetId = 0,
                        Distance = 0,
                })
                if Services.SoundController then
                        Services.SoundController.Play("Fire")
                end
        end
end

--------------------------------------------------------------------
-- Refresh + events
--------------------------------------------------------------------

local lastStats: { [string]: any } = nil
local lastRanch: { [string]: any } = nil
local lastCash: number? = nil
local lastCashSoundAt = 0

local function applyStats(stats: { [string]: any })
        if not stats or type(stats.Cash) ~= "number" then
                return
        end
        lastStats = stats
        -- cash cue: only on increase, throttled to one per 2 s
        if lastCash ~= nil and stats.Cash > lastCash then
                local now = os.clock()
                if now - lastCashSoundAt >= 2 then
                        lastCashSoundAt = now
                        if Services.SoundController then
                                Services.SoundController.Play("Cash")
                        end
                end
        end
        lastCash = stats.Cash
        refreshRebirth(stats)
        cashLabel.Text = Util.Short(stats.Cash) .. " $"
        incomeLabel.Text = "+" .. Util.Short(stats.Income or 0) .. " $/s"
        rangeLabel.Text = "Portee " .. Util.Short(stats.Range or 0) .. "   |   Rebirths " .. tostring(stats.Rebirths or 0)
        -- next locked zone: first Config.Zones entry with RangeRequired above current range
        local playerRange = stats.Range or 0
        if type(playerRange) ~= "number" then
                playerRange = 0
        end
        local nextZone: { [string]: any }? = nil
        for _, zone in ipairs(Config.Zones) do
                local required = zone.RangeRequired
                if type(required) == "number" and playerRange < required then
                        nextZone = zone
                        break
                end
        end
        if nextZone then
                nextZoneLabel.Text = "Zone suivante : " .. tostring(nextZone.Name) .. " (" .. Util.Short(nextZone.RangeRequired) .. ")"
        else
                nextZoneLabel.Text = "Toutes les zones debloquees"
        end
        local maxRange = Config.Zones[Config.Game.ZoneCount].RangeRequired
        rangeFill.Size = UDim2.new(math.clamp((stats.Range or 0) / maxRange, 0.02, 1), 0, 1, 0)
        carriedBanner.Visible = stats.Carried == true
        if stats.Carried then
                carriedLabel.Text = "TRANSPORTE : " .. tostring(stats.CarriedName or "prise") .. " - ramene-la au ranch !"
        end
        local wave = stats.Wave
        if wave then
                local phase = wave.Phase
                if type(phase) ~= "string" then
                        phase = "Idle"
                end
                updateWavePill(phase, tostring(wave.Type or ""), wave.Countdown)
        end
end

refreshRanch = function(_ignored)
        local rf = Services.RemoteService.Function(Config.Remotes.RF_GetRanchState)
        local ok, ranchState = pcall(function()
                return rf:InvokeServer()
        end)
        if ok and type(ranchState) == "table" then
                lastRanch = ranchState
                refreshWeaponBar(ranchState)
                if ranchPanel.Visible then
                        renderRanchPanel(lastStats or {}, ranchState)
                end
                if shopPanel.Visible then
                        renderShopTab(lastStats or {}, ranchState)
                end
        end
end

refreshAll = function()
        refreshRanch(nil)
end

--------------------------------------------------------------------
-- Zone fog lerp (client atmosphere)
--------------------------------------------------------------------

local function zoneFogLoop()
        RunService.Heartbeat:Connect(function()
                local character = player.Character
                local root = character and character:FindFirstChild("HumanoidRootPart")
                if not root then
                        return
                end
                local z = (root :: BasePart).Position.Z
                local zoneIndex = math.clamp(math.floor(z / Config.Game.ZoneLength) + 1, 1, Config.Game.ZoneCount)
                local zone = Config.Zones[zoneIndex]
                Lighting.FogColor = Lighting.FogColor:Lerp(zone.Fog, 0.02)
        end)
end

--------------------------------------------------------------------
-- Init
--------------------------------------------------------------------

function UIController.Init(services: { [string]: any })
        Services = services
        gui = mk("ScreenGui", {
                Name = "WaveHuntHUD",
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                Parent = player:WaitForChild("PlayerGui"),
        })

        -- MOBILE-SCALING (vague UI quetes, contained change): one global UIScale on
        -- this ScreenGui driven by viewport width, scale = clamp(viewportX / 1280, 0.72, 1).
        -- Fixed-offset panels (shop 560x480, ranch 360x420, HUD 260x140) stay readable
        -- on small screens. QuestUI.lua applies the same rule to its own ScreenGui so
        -- both stay aligned.
        mobileScale = mk("UIScale", { Scale = 1, Parent = gui }) :: UIScale
        local function applyMobileScale()
                local camera = workspace.CurrentCamera
                if not camera then
                        return
                end
                mobileScale.Scale = math.clamp(camera.ViewportSize.X / 1280, 0.72, 1)
        end
        local function bindCameraSignals(camera: Camera?)
                if camera then
                        camera:GetPropertyChangedSignal("ViewportSize"):Connect(applyMobileScale)
                end
        end
        applyMobileScale()
        bindCameraSignals(workspace.CurrentCamera)
        workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
                applyMobileScale()
                bindCameraSignals(workspace.CurrentCamera)
        end)

        buildHUD()
        buildWaveBanner()
        buildGoldenBanner()
        buildWeaponBar()
        buildOverlays()
        buildRanchPanel()
        buildRebirthBar()

        -- shop panel shell
        shopPanel = frame({
                Name = "ShopPanel",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Size = UDim2.new(0, 560, 0, 480),
                BackgroundColor3 = THEME.Background,
                BackgroundTransparency = 0.08,
                Visible = false,
                Parent = gui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 12), Parent = shopPanel })
        mk("UIStroke", { Color = THEME.Accent, Thickness = 2, Transparency = 0.2, Parent = shopPanel })
        label({
                Size = UDim2.new(1, -16, 0, 34),
                Position = UDim2.new(0, 8, 0, 6),
                BackgroundTransparency = 1,
                Text = "BOUTIQUE",
                TextColor3 = THEME.Accent,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = shopPanel,
        })
        local tabBar = frame({
                Name = "Tabs",
                Size = UDim2.new(1, -16, 0, 34),
                Position = UDim2.new(0, 8, 0, 42),
                BackgroundTransparency = 1,
                Parent = shopPanel,
        })
        local tabs = {
                { Key = "Weapon", Label = "ARMES" },
                { Key = "Training", Label = "ENTRAINEMENT" },
                { Key = "Fence", Label = "ENCLOS" },
                { Key = "Treadmill", Label = "TAPIS" },
                { Key = "Base", Label = "RANCH" },
                { Key = "Pass", Label = "PASSES" },
        }
        for i, tab in ipairs(tabs) do
                local b = button({
                        Size = UDim2.new(1 / #tabs, -4, 1, 0),
                        Position = UDim2.new((i - 1) / #tabs, 4, 0, 0),
                        BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                        Text = tab.Label,
                        TextColor3 = THEME.PanelText,
                        TextScaled = true,
                        Font = Enum.Font.GothamBold,
                        Parent = tabBar,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, 6), Parent = b })
                table.insert(shopTabs, { Button = b, Key = tab.Key })
                b.MouseButton1Click:Connect(function()
                        activeTab = tab.Key
                        for _, entry in ipairs(shopTabs) do
                                if entry.Key == activeTab then
                                        entry.Button.BackgroundColor3 = THEME.Primary
                                else
                                        entry.Button.BackgroundColor3 = Color3.fromRGB(45, 48, 52)
                                end
                        end
                        refreshAll()
                end)
        end
        shopContent = mk("ScrollingFrame", {
                Name = "Content",
                Size = UDim2.new(1, -16, 1, -124),
                Position = UDim2.new(0, 8, 0, 84),
                BackgroundTransparency = 1,
                ScrollBarThickness = 4,
                CanvasSize = UDim2.new(0, 0, 0, 0),
                Parent = shopPanel,
        }) :: ScrollingFrame

        -- weekly code entry bar (bottom of the shop)
        local codeBar = frame({
                Name = "CodeBar",
                Size = UDim2.new(1, -16, 0, 34),
                Position = UDim2.new(0, 8, 1, -42),
                BackgroundTransparency = 1,
                Parent = shopPanel,
        })
        local codeInput = mk("TextBox", {
                Name = "CodeInput",
                Size = UDim2.new(0.62, 0, 1, 0),
                Position = UDim2.new(0, 0, 0, 0),
                BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                PlaceholderText = "CODE HEBDO",
                Text = "",
                TextColor3 = THEME.PanelText,
                PlaceholderColor3 = THEME.MutedText,
                TextSize = 16,
                Font = Enum.Font.GothamBold,
                ClearTextOnFocus = false,
                Parent = codeBar,
        }) :: TextBox
        mk("UICorner", { CornerRadius = UDim.new(0, 6), Parent = codeInput })
        local codeButton = button({
                Name = "CodeApply",
                Size = UDim2.new(0.35, 0, 1, 0),
                Position = UDim2.new(0.64, 0, 0, 0),
                BackgroundColor3 = THEME.Primary,
                Text = "ACTIVER",
                TextColor3 = Color3.fromRGB(255, 255, 255),
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = codeBar,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, 6), Parent = codeButton })
        local function submitCode()
                local raw = codeInput.Text
                if raw == "" then
                        if Services.Notifications then
                                Services.Notifications.Show("Entre un code d'abord", "info")
                        end
                        return
                end
                local result = nil
                local ok = pcall(function()
                        local rf = Services.RemoteService.Function("RF_ClaimCode")
                        result = rf:InvokeServer(raw)
                end)
                local errText = "Code inconnu"
                if not ok then
                        errText = "Serveur indisponible"
                elseif result and result.Ok then
                        codeInput.Text = ""
                        return
                elseif result and result.Err == "ALREADY" then
                        errText = "Code deja utilise"
                elseif result and result.Err == "UNKNOWN" then
                        errText = "Code inconnu"
                end
                if Services.Notifications then
                        Services.Notifications.Show(errText, "error")
                end
        end
        codeButton.MouseButton1Click:Connect(submitCode)
        codeInput.FocusLost:Connect(function(enterPressed)
                if enterPressed then
                        submitCode()
                end
        end)

        -- toggles
        UserInputService.InputBegan:Connect(function(input, processed)
                if processed then
                        return
                end
                if input.KeyCode == Enum.KeyCode.F then
                        shopPanel.Visible = not shopPanel.Visible
                        refreshAll()
                elseif input.KeyCode == Enum.KeyCode.R then
                        ranchPanel.Visible = not ranchPanel.Visible
                        refreshAll()
                elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
                        local handler = shootHandler
                        if handler then
                                handler()
                        else
                                onShoot()
                        end
                end
        end)

        -- events
        Services.RemoteService.Event(Config.Remotes.RE_StatsUpdated).OnClientEvent:Connect(applyStats)
        Services.RemoteService.Event(Config.Remotes.RE_WaveUpdate).OnClientEvent:Connect(function(payload)
                if type(payload) ~= "table" then
                        return
                end
                local phase = payload.Phase
                if type(phase) ~= "string" then
                        phase = "Idle"
                end
                updateWavePill(phase, tostring(payload.Type or ""), payload.Countdown)
        end)
        Services.RemoteService.Event(Config.Remotes.RE_CaptureResult).OnClientEvent:Connect(showCapture)
        Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated).OnClientEvent:Connect(function(_payload)
                refreshAll()
        end)
        Services.RemoteService.Event(Config.Remotes.RE_EventBanner).OnClientEvent:Connect(onEventBanner)

        zoneFogLoop()

        -- initial pull (poll until server ready)
        task.spawn(function()
                for _ = 1, 30 do
                        local rf = Services.RemoteService.Function(Config.Remotes.RF_GetStats)
                        local ok, stats = pcall(function()
                                return rf:InvokeServer()
                        end)
                        if ok and type(stats) == "table" and stats.Cash then
                                applyStats(stats)
                                break
                        end
                        task.wait(0.5)
                end
                refreshAll()
        end)
end

return UIController
