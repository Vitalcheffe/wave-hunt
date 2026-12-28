--!strict
-- WAVE HUNT — UIController: the rebuilt player-facing shell.
--
-- Built entirely on DesignTokens + Motion + UIComponents + Responsive + Dock.
-- Owns:
--   HUD          — status cluster (top-left), wave stack (top-center),
--                  weapon bar (bottom-center), rebirth bar (bottom-left),
--                  carried banner, danger vignette
--   Panels       — backdrop + BOUTIQUE (F) / MON RANCH (R) / OPTIONS (O)
--                  + confirmation dialog
--   Alerts       — capture celebration card, alpha hero cards
--   Presentation — wave escalation, Golden Hour pill, alpha health bar,
--                  zone fog lerp
-- Remote contracts are unchanged: every listener below matches Config.Remotes.
-- Server remains authoritative; this module only renders state it receives.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")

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

local UIController = {}

local Services: { [string]: any } = {}
local player = Players.LocalPlayer
local mk = Util.Make

local THEME = Config.Theme

local function label(props: { [string]: any }): TextLabel
        return mk("TextLabel", props) :: TextLabel
end

local function frame(props: { [string]: any }): Frame
        return mk("Frame", props) :: Frame
end

--------------------------------------------------------------------
-- GUIs (layered per DesignTokens.Layer)
--------------------------------------------------------------------

local hudGui: ScreenGui
local panelGui: ScreenGui
local alertGui: ScreenGui
local bootGui: ScreenGui? = nil
local bootDismissed = false
local backdrop: Frame

--------------------------------------------------------------------
-- Panel manager: one open panel at a time, backdrop, dock tint, ESC.
--------------------------------------------------------------------

local panels: { [string]: { Root: Frame, OnOpen: (() -> ())?, OnClose: (() -> ())? } } = {}
local activePanelKey: string? = nil

local function notifyLocal(text: string, kind: string)
        if Services.Notifications then
                Services.Notifications.Show(text, kind)
        end
end

local function playSound(key: string, pitch: number?, volume: number?)
        if Services.SoundController then
                Services.SoundController.Play(key, pitch, volume)
        end
end

local function setBackdrop(show: boolean)
        if show then
                backdrop.Visible = true
                Motion.Play(backdrop, { BackgroundTransparency = 0.42 }, "Enter", "Backdrop")
        else
                Motion.Play(backdrop, { BackgroundTransparency = 1 }, "Exit", "Backdrop")
                task.delay(D.Motion.Duration.Quick, function()
                        if activePanelKey == nil then
                                backdrop.Visible = false
                        end
                end)
        end
end

local function animatePanelOut(panel: { [string]: any }, key: string)
        Dock.SetOpen(key, false)
        local root = panel.Root :: Frame
        root.Visible = true
        local scale = root:FindFirstChild("PanelScale") :: UIScale?
        if scale ~= nil then
                Motion.Play(scale :: Instance, { Scale = 0.96 }, "Exit", "PanelScaleExit")
        end
        task.delay(D.Motion.Duration.Quick, function()
                -- guard: a fast reopen must not hide a live panel
                if activePanelKey ~= key then
                        root.Visible = false
                        if scale ~= nil then
                                scale.Scale = 1
                        end
                end
        end)
end

local function closePanel(key: string)
        local panel = panels[key]
        if panel == nil then
                return
        end
        animatePanelOut(panel, key)
        panel.OnClose()
end

local function openPanel(key: string)
        local panel = panels[key]
        if panel == nil then
                return
        end
        -- exclusive panels: close the previous one instantly (no double backdrop)
        if activePanelKey ~= nil and activePanelKey ~= key then
                local previous = panels[activePanelKey]
                if previous ~= nil then
                        Dock.SetOpen(activePanelKey, false)
                        previous.Root.Visible = false
                        previous.OnClose()
                end
        end
        -- cross-family exclusivity: quests/codex panels are separate ScreenGuis;
        -- opening a shop-family panel closes them (SetVisible early-returns when closed)
        if Services.QuestUI ~= nil then
                Services.QuestUI.SetVisible(false)
        end
        if Services.CodexUI ~= nil then
                Services.CodexUI.SetVisible(false)
        end
        activePanelKey = key
        setBackdrop(true)
        Dock.SetOpen(key, true)
        panel.Root.Visible = true
        Motion.EnterPanel(panel.Root)
        panel.OnOpen()
end

local function togglePanel(key: string)
        if activePanelKey == key then
                local panel = panels[key]
                activePanelKey = nil
                setBackdrop(false)
                if panel ~= nil then
                        animatePanelOut(panel, key)
                        panel.OnClose()
                end
        else
                openPanel(key)
        end
end

local function closeActivePanel()
        if activePanelKey ~= nil then
                togglePanel(activePanelKey)
        end
end

--------------------------------------------------------------------
-- HUD — status cluster (top-left): cash hero, income, range, next zone
--------------------------------------------------------------------

local cashTicker: { [string]: any }
local incomeLabel: TextLabel
local rangeFill: Frame
local rangeLabel: TextLabel
local nextZoneLabel: TextLabel

local function buildStatusCluster()
        local panel = frame({
                Name = "StatusCluster",
                AnchorPoint = Vector2.new(0, 0),
                Position = UDim2.new(0, D.Space.M, 0, D.Space.M),
                Size = UDim2.new(0, 272, 0, 158),
                BackgroundColor3 = D.Color.Surface1,
                BackgroundTransparency = 0.08,
                BorderSizePixel = 0,
                ZIndex = 2,
                Parent = hudGui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.L), Parent = panel })
        mk("UIStroke", {
                Color = D.Color.AccentDark,
                Thickness = D.Stroke.Standard,
                Transparency = D.Stroke.PanelTransparency,
                Parent = panel,
        })

        -- cash hero with animated ticker
        cashTicker = UIComponents.Ticker({
                Name = "Cash",
                Position = UDim2.new(0, D.Space.M, 0, D.Space.S + 2),
                Size = UDim2.new(1, -2 * D.Space.M, 0, 40),
                TextColor = D.Color.Accent,
                Format = function(n: number)
                        return Util.Short(n) .. " $"
                end,
                Parent = panel,
        })

        incomeLabel = label({
                Name = "Income",
                Position = UDim2.new(0, D.Space.M, 0, 54),
                Size = UDim2.new(1, -2 * D.Space.M, 0, 18),
                BackgroundTransparency = 1,
                Text = "+0 $/s",
                TextColor3 = D.Color.Success,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 3,
                Parent = panel,
        })
        UIComponents.ApplyFont(incomeLabel, "Subhead")

        -- range progress (maxed at the last zone requirement)
        rangeLabel = label({
                Name = "RangeText",
                Position = UDim2.new(0, D.Space.M, 0, 78),
                Size = UDim2.new(1, -2 * D.Space.M, 0, 16),
                BackgroundTransparency = 1,
                Text = "Portee 0",
                TextColor3 = D.Color.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 3,
                Parent = panel,
        })
        UIComponents.ApplyFont(rangeLabel, "Caption")

        local progress = UIComponents.ProgressBar({
                Name = "Range",
                Position = UDim2.new(0, D.Space.M, 0, 98),
                Size = UDim2.new(1, -2 * D.Space.M, 0, 10),
                FillColor = D.Color.Primary,
                Parent = panel,
                Z = 3,
        })
        rangeFill = progress.Fill

        nextZoneLabel = label({
                Name = "NextZone",
                Position = UDim2.new(0, D.Space.M, 0, 116),
                Size = UDim2.new(1, -2 * D.Space.M, 0, 16),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.TextMuted,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 3,
                Parent = panel,
        })
        UIComponents.ApplyFont(nextZoneLabel, "Micro")
end

--------------------------------------------------------------------
-- HUD — wave stack (top-center): idle/warning/sweep pill, golden pill,
-- alpha health bar
--------------------------------------------------------------------

local wavePill: Frame
local waveLabel: TextLabel
local goldenPill: Frame
local goldenLabel: TextLabel
local alphaBar: Frame
local alphaFill: Frame
local alphaLabel: TextLabel
local goldenRunning = false
local alphaVisible = false
local lastAlphaMax = 0
local lastAlphaSpecies: string? = nil
local waveTickSeen = 99 -- last integer countdown we ticked at

local function pillShell(name: string, parent: ScreenGui, position: UDim2, size: UDim2, radius: number): (Frame, TextLabel)
        local pill = frame({
                Name = name,
                AnchorPoint = Vector2.new(0.5, 0),
                Position = position,
                Size = size,
                BackgroundColor3 = D.Color.Surface1,
                BackgroundTransparency = 0.1,
                BorderSizePixel = 0,
                ZIndex = 2,
                Parent = parent,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, radius), Parent = pill })
        local text = label({
                Name = "Text",
                Size = UDim2.new(1, -2 * D.Space.M, 1, 0),
                Position = UDim2.new(0, D.Space.M, 0, 0),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.Text,
                ZIndex = 3,
                Parent = pill,
        })
        UIComponents.ApplyFont(text, "Head")
        return pill, text
end

local function buildWaveStack()
        wavePill, waveLabel = pillShell("WavePill", hudGui, UDim2.new(0.5, 0, 0, D.Space.M), UDim2.new(0, 360, 0, 42), D.Radius.Pill)
        local stroke = mk("UIStroke", {
                Color = D.Color.Surface4,
                Thickness = D.Stroke.Standard,
                Transparency = 0.5,
                Parent = wavePill,
        }) :: UIStroke
        stroke.Name = "WaveStroke"

        goldenPill, goldenLabel = pillShell("GoldenPill", hudGui, UDim2.new(0.5, 0, 0, 62), UDim2.new(0, 460, 0, 34), D.Radius.Pill)
        goldenPill.BackgroundColor3 = D.Color.GoldenHour
        goldenPill.Visible = false
        local goldStroke = mk("UIStroke", {
                Color = D.Color.AccentGlow,
                Thickness = D.Stroke.Standard,
                Transparency = 0.25,
                Parent = goldenPill,
        }) :: UIStroke
        goldStroke.Name = "GoldStroke"
        goldenLabel.TextColor3 = D.Color.TextOnAccent
        goldenLabel.Font = D.Font.Display

        -- alpha health bar (hidden until an alpha is engaged)
        alphaBar = frame({
                Name = "AlphaBar",
                AnchorPoint = Vector2.new(0.5, 0),
                Position = UDim2.new(0.5, 0, 0, 104),
                Size = UDim2.new(0, 440, 0, 46),
                BackgroundColor3 = D.Color.Surface1,
                BackgroundTransparency = 0.06,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 2,
                Parent = hudGui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.L), Parent = alphaBar })
        mk("UIStroke", {
                Color = D.Color.Alpha,
                Thickness = D.Stroke.Bold,
                Transparency = 0.15,
                Parent = alphaBar,
        })
        alphaLabel = label({
                Name = "AlphaText",
                Position = UDim2.new(0, D.Space.M, 0, 4),
                Size = UDim2.new(1, -2 * D.Space.M, 0, 16),
                BackgroundTransparency = 1,
                Text = "ALPHA",
                TextColor3 = D.Color.Alpha,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 3,
                Parent = alphaBar,
        })
        UIComponents.ApplyFont(alphaLabel, "Caption")
        local hpTrack = frame({
                Name = "HPTrack",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, D.Space.M, 1, -6),
                Size = UDim2.new(1, -2 * D.Space.M, 0, 14),
                BackgroundColor3 = D.Color.Surface0,
                BackgroundTransparency = 0.15,
                BorderSizePixel = 0,
                ZIndex = 3,
                Parent = alphaBar,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = hpTrack })
        alphaFill = frame({
                Name = "HPFill",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundColor3 = D.Color.Alpha,
                BorderSizePixel = 0,
                ZIndex = 4,
                Parent = hpTrack,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = alphaFill })
end

-- Live wave pill update, driven by RE_WaveUpdate and by stats.Wave.
-- Danger colors derive client-side from Config.Wave.Types[Type].Color.
local function updateWavePill(phase: string, typeName: string, countdown: number?)
        local stroke = wavePill:FindFirstChild("WaveStroke") :: UIStroke?
        if phase == "Sweep" then
                local waveType = Config.Wave.Types[typeName]
                local pillColor = THEME.Danger
                if waveType ~= nil and waveType.Color ~= nil then
                        pillColor = waveType.Color
                end
                wavePill.BackgroundColor3 = pillColor
                waveLabel.Text = "VAGUE " .. string.upper(typeName) .. " EN COURS"
                waveLabel.TextColor3 = Color3.new(1, 1, 1)
                if stroke ~= nil then
                        stroke.Color = D.Color.WaveFoam
                        stroke.Transparency = 0.2
                end
                Motion.Play(wavePill, { Size = UDim2.new(0, 420, 0, 46) }, "Pop", "WaveSweep")
                -- hold: one restrained size settle back
                task.delay(D.Motion.Duration.Hero, function()
                        if wavePill.Parent ~= nil then
                                Motion.Play(wavePill, { Size = UDim2.new(0, 360, 0, 42) }, "Smooth", "WaveSweep")
                        end
                end)
        elseif phase == "Warning" then
                wavePill.BackgroundColor3 = D.Color.WaveWarning
                waveLabel.Text = "VAGUE " .. string.upper(typeName) .. " DANS " .. tostring(countdown or 0) .. " s"
                waveLabel.TextColor3 = D.Color.TextOnAccent
                if stroke ~= nil then
                        stroke.Color = D.Color.AccentGlow
                        stroke.Transparency = 0.25
                end
                -- escalation tick on 3 / 2 / 1
                local seconds = math.floor(tonumber(countdown) or 0)
                if seconds <= 3 and seconds >= 1 and waveTickSeen > seconds then
                        waveTickSeen = seconds
                        playSound("Click", 1.5, 0.6)
                        Motion.Shake(wavePill, 3)
                end
        else
                wavePill.BackgroundColor3 = D.Color.Surface1
                waveLabel.Text = "Prochaine vague dans " .. tostring(countdown or 0) .. " s"
                waveLabel.TextColor3 = D.Color.Text
                if stroke ~= nil then
                        stroke.Color = D.Color.Surface4
                        stroke.Transparency = 0.5
                end
                waveTickSeen = 99
        end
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
                        if goldenLabel.Parent == nil then
                                break
                        end
                        local left = math.ceil(endsAt - os.clock())
                        goldenLabel.Text = "HEURE D'OR ! Chance x2 - Revenus x1.5 - " .. tostring(left) .. " s"
                        task.wait(1)
                end
                goldenRunning = false
                if goldenPill.Parent ~= nil then
                        goldenPill.Visible = false
                end
        end)
end

local function showAlphaBar(speciesName: string, hp: number, maxHp: number)
        alphaVisible = true
        lastAlphaMax = maxHp
        alphaBar.Visible = true
        alphaLabel.Text = "ALPHA - " .. string.upper(speciesName) .. " - " .. Util.Short(hp) .. " / " .. Util.Short(maxHp)
        local fraction = 1
        if maxHp > 0 then
                fraction = math.clamp(hp / maxHp, 0, 1)
        end
        Motion.Fill(alphaFill, fraction, "AlphaHP")
        Motion.Play(alphaBar, { BackgroundTransparency = 0.06 }, "Enter", "AlphaShow")
end

local function hideAlphaBar(victory: boolean)
        if not alphaVisible then
                return
        end
        alphaVisible = false
        if victory then
                Motion.Play(alphaBar, { BackgroundTransparency = 1 }, "Exit", "AlphaShow")
                task.delay(D.Motion.Duration.Quick, function()
                        if not alphaVisible and alphaBar.Parent ~= nil then
                                alphaBar.Visible = false
                        end
                end)
        else
                alphaBar.Visible = false
        end
end

--------------------------------------------------------------------
-- HUD — danger vignette (screen edges respond to wave sweeps)
--------------------------------------------------------------------

local vignette: { Frame } = {}

local function buildVignette()
        local edges = {
                { Name = "Top", Anchor = Vector2.new(0, 0), Pos = UDim2.new(0, 0, 0, 0), Size = UDim2.new(1, 0, 0, 110), Rot = 90 },
                { Name = "Bottom", Anchor = Vector2.new(0, 1), Pos = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 110), Rot = 270 },
                { Name = "Left", Anchor = Vector2.new(0, 0), Pos = UDim2.new(0, 0, 0, 0), Size = UDim2.new(0, 110, 1, 0), Rot = 0 },
                { Name = "Right", Anchor = Vector2.new(1, 0), Pos = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0, 110, 1, 0), Rot = 180 },
        }
        for _, edge in ipairs(edges) do
                local band = frame({
                        Name = "Vignette" .. edge.Name,
                        AnchorPoint = edge.Anchor,
                        Position = edge.Pos,
                        Size = edge.Size,
                        BackgroundColor3 = D.Color.Wave,
                        BackgroundTransparency = 1,
                        BorderSizePixel = 0,
                        ZIndex = 1,
                        Parent = hudGui,
                })
                mk("UIGradient", {
                        Rotation = edge.Rot,
                        Transparency = NumberSequence.new({
                                NumberSequenceKeypoint.new(0, 0.05),
                                NumberSequenceKeypoint.new(1, 1),
                        }),
                        Parent = band,
                })
                table.insert(vignette, band)
        end
end

local vignetteLevel = -1

local function setVignette(intensity: number)
        -- intensity 0 (hidden) .. 1 (full danger); skip redundant retargets
        local clamped = math.clamp(intensity, 0, 1)
        if math.abs(clamped - vignetteLevel) < 0.01 then
                return
        end
        vignetteLevel = clamped
        local target = 1 - 0.75 * clamped
        for _, band in ipairs(vignette) do
                Motion.Play(band, { BackgroundTransparency = target }, "Smooth", "Vignette")
        end
end

--------------------------------------------------------------------
-- HUD — weapon bar (bottom-center) with owned/equipped/locked states
--------------------------------------------------------------------

local weaponSlots: { { [string]: any } } = {}
local InvokeSetWeapon: (number) -> ()
local refreshRanch: (any) -> ()
local refreshAll: () -> ()

local function buildWeaponBar()
        local count = #Config.Weapons
        local slotW, slotH, gap = 66, 58, 8
        local barWidth = count * slotW + (count - 1) * gap + 12
        local bar = frame({
                Name = "WeaponBar",
                AnchorPoint = Vector2.new(0.5, 1),
                Position = UDim2.new(0.5, 0, 1, -D.Space.M),
                Size = UDim2.new(0, barWidth, 0, slotH + 12),
                BackgroundColor3 = D.Color.Surface1,
                BackgroundTransparency = 0.14,
                BorderSizePixel = 0,
                ZIndex = 2,
                Parent = hudGui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.L), Parent = bar })
        mk("UIStroke", {
                Color = D.Color.AccentDark,
                Thickness = D.Stroke.Hairline,
                Transparency = D.Stroke.PanelTransparency,
                Parent = bar,
        })

        for id = 1, count do
                local weapon = Config.Weapons[id]
                local slot = frame({
                        Name = "Weapon" .. id,
                        Position = UDim2.new(0, (id - 1) * (slotW + gap) + 6, 0, 6),
                        Size = UDim2.new(0, slotW, 0, slotH),
                        BackgroundColor3 = D.Color.Surface2,
                        BorderSizePixel = 0,
                        ZIndex = 3,
                        Parent = bar,
                })
                mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = slot })
                local stroke = mk("UIStroke", {
                        Name = "SlotStroke",
                        Color = D.Color.Surface4,
                        Thickness = D.Stroke.Hairline,
                        Transparency = 0.6,
                        Parent = slot,
                }) :: UIStroke

                local keyLabel = label({
                        Name = "Key",
                        Position = UDim2.new(0, 4, 0, 2),
                        Size = UDim2.new(0, 18, 0, 14),
                        BackgroundTransparency = 1,
                        Text = tostring(id),
                        TextColor3 = D.Color.TextFaint,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        ZIndex = 4,
                        Parent = slot,
                })
                UIComponents.ApplyFont(keyLabel, "Micro")
                keyLabel.Font = D.Font.Mono

                local dice = label({
                        Name = "Dice",
                        Position = UDim2.new(0, 2, 0, 14),
                        Size = UDim2.new(1, -4, 0, 22),
                        BackgroundTransparency = 1,
                        Text = tostring(weapon.Dice) .. "x D",
                        TextColor3 = D.Color.Accent,
                        ZIndex = 4,
                        Parent = slot,
                })
                UIComponents.ApplyFont(dice, "Subhead")
                dice.Font = D.Font.Display

                local status = label({
                        Name = "Status",
                        Position = UDim2.new(0, 2, 1, -18),
                        Size = UDim2.new(1, -4, 0, 15),
                        BackgroundTransparency = 1,
                        Text = Util.Short(weapon.Cost) .. " $",
                        TextColor3 = D.Color.TextMuted,
                        ZIndex = 4,
                        Parent = slot,
                })
                UIComponents.ApplyFont(status, "Micro")

                local btn = mk("TextButton", {
                        Name = "Hit",
                        Size = UDim2.new(1, 0, 1, 0),
                        BackgroundTransparency = 1,
                        Text = "",
                        ZIndex = 5,
                        Parent = slot,
                }) :: TextButton
                Motion.Press(btn)
                btn.MouseButton1Click:Connect(function()
                        InvokeSetWeapon(id)
                end)

                table.insert(weaponSlots, {
                        Id = id,
                        Slot = slot,
                        Status = status,
                        Stroke = stroke,
                        Button = btn,
                })
        end
end

local function refreshWeaponBar(ranchState: { [string]: any })
        if ranchState == nil then
                return
        end
        local owned: { [number]: boolean } = {}
        for _, id in ipairs(ranchState.WeaponsOwned or {}) do
                owned[id] = true
        end
        for _, entry in ipairs(weaponSlots) do
                local isOwned = owned[entry.Id] == true
                local isCurrent = ranchState.CurrentWeapon == entry.Id
                if isCurrent then
                        entry.Slot.BackgroundColor3 = D.Color.Primary
                        entry.Stroke.Color = D.Color.AccentGlow
                        entry.Stroke.Transparency = 0.1
                        entry.Status.Text = "EN MAIN"
                        entry.Status.TextColor3 = Color3.new(1, 1, 1)
                elseif isOwned then
                        entry.Slot.BackgroundColor3 = D.Color.Surface3
                        entry.Stroke.Color = D.Color.Surface4
                        entry.Stroke.Transparency = 0.4
                        entry.Status.Text = "ACHETE"
                        entry.Status.TextColor3 = D.Color.TextMuted
                else
                        entry.Slot.BackgroundColor3 = D.Color.Surface2
                        entry.Stroke.Color = D.Color.Surface4
                        entry.Stroke.Transparency = 0.6
                        entry.Status.Text = Util.Short(Config.Weapons[entry.Id].Cost) .. " $"
                        entry.Status.TextColor3 = D.Color.TextMuted
                end
        end
end

InvokeSetWeapon = function(id: number)
        local rf = Services.RemoteService.Function(Config.Remotes.RF_SetWeapon)
        local ok, result = pcall(function()
                return rf:InvokeServer(id)
        end)
        if ok and type(result) == "table" and result.Ok == true then
                playSound("Click", 0.9, 0.6)
                refreshRanch(nil)
        end
end

--------------------------------------------------------------------
-- HUD — rebirth bar (bottom-left) + carried banner
--------------------------------------------------------------------

local rebirthBadge: TextLabel
local rebirthButton: TextButton
local carriedBanner: Frame
local carriedLabel: TextLabel
local carriedPulseStop: (() -> ())? = nil

local function buildRebirthBar()
        local panel = frame({
                Name = "RebirthBar",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, D.Space.M, 1, -D.Space.M),
                Size = UDim2.new(0, 258, 0, 48),
                BackgroundColor3 = D.Color.Surface1,
                BackgroundTransparency = 0.08,
                BorderSizePixel = 0,
                ZIndex = 2,
                Parent = hudGui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.L), Parent = panel })
        mk("UIStroke", {
                Color = D.Color.AccentDark,
                Thickness = D.Stroke.Standard,
                Transparency = D.Stroke.PanelTransparency,
                Parent = panel,
        })

        local badge = frame({
                Name = "Count",
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 6, 0.5, 0),
                Size = UDim2.new(0, 48, 1, -12),
                BackgroundColor3 = D.Color.Accent,
                BorderSizePixel = 0,
                ZIndex = 3,
                Parent = panel,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = badge })
        rebirthBadge = label({
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "R0",
                TextColor3 = D.Color.TextOnAccent,
                ZIndex = 4,
                Parent = badge,
        })
        rebirthBadge.Font = D.Font.Display
        UIComponents.ApplyFont(rebirthBadge, "Head")
        rebirthBadge.Font = D.Font.Display

        rebirthButton = mk("TextButton", {
                Name = "Rebirth",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -6, 0.5, 0),
                Size = UDim2.new(1, -62, 1, -12),
                BackgroundColor3 = D.Color.Accent,
                Text = "REBIRTH",
                TextColor3 = D.Color.TextOnAccent,
                AutoButtonColor = false,
                BorderSizePixel = 0,
                ZIndex = 3,
                Parent = panel,
        }) :: TextButton
        rebirthButton.Font = D.Font.Display
        UIComponents.ApplyFont(rebirthButton, "Subhead")
        rebirthButton.Font = D.Font.Display
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = rebirthButton })
        mk("UIStroke", {
                Color = D.Color.AccentDark,
                Thickness = D.Stroke.Hairline,
                Transparency = 0.3,
                Parent = rebirthButton,
        })
        Motion.Press(rebirthButton)
end

local function buildCarriedBanner()
        carriedBanner = frame({
                Name = "CarriedBanner",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, D.Space.M, 1, -70),
                Size = UDim2.new(0, 320, 0, 46),
                BackgroundColor3 = D.Color.Accent,
                BackgroundTransparency = 0.05,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 2,
                Parent = hudGui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.L), Parent = carriedBanner })
        mk("UIStroke", {
                Color = D.Color.AccentGlow,
                Thickness = D.Stroke.Standard,
                Transparency = 0.15,
                Parent = carriedBanner,
        })
        carriedLabel = label({
                Size = UDim2.new(1, -16, 1, 0),
                Position = UDim2.new(0, D.Space.M, 0, 0),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.TextOnAccent,
                ZIndex = 3,
                Parent = carriedBanner,
        })
        UIComponents.ApplyFont(carriedLabel, "Subhead")
end

local function setCarried(active: boolean, cargoName: string?)
        if active then
                if not carriedBanner.Visible then
                        carriedBanner.Visible = true
                        carriedBanner.Size = UDim2.new(0, 320, 0, 46)
                        Motion.Play(carriedBanner, { BackgroundTransparency = 0.05 }, "Pop", "CarriedIn")
                end
                carriedLabel.Text = "TRANSPORTE : " .. tostring(cargoName or "prise") .. " - ramene-la au ranch !"
                if carriedPulseStop == nil then
                        carriedPulseStop = Motion.Cycle(carriedBanner, { BackgroundTransparency = 0.05 }, { BackgroundTransparency = 0.3 }, 0.5, "CarriedPulse")
                end
        else
                carriedBanner.Visible = false
                if carriedPulseStop ~= nil then
                        carriedPulseStop()
                        carriedPulseStop = nil
                end
        end
end

-- NextRebirthCost is the new field name; RebirthCost tolerated during migration.
local function refreshRebirth(stats: { [string]: any })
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
        rebirthBadge.Text = "R" .. tostring(rebirths)
        rebirthButton.Text = "REBIRTH  " .. Util.Short(cost) .. " $"
        if cash >= cost and cost > 0 then
                UIComponents.StyleButton(rebirthButton, "Accent", true)
                rebirthButton.Font = D.Font.Display
        else
                UIComponents.StyleButton(rebirthButton, "Secondary", false)
                rebirthButton.Font = D.Font.Display
        end
end

local function onRebirthClicked()
        UIController.ShowConfirmDialog({
                Title = "REBIRTH",
                Message = "Redemarrer avec x2 revenus permanents et +25% de portee ? Le cash est conserve.",
                ConfirmText = "RENAITRE",
                Accent = true,
                OnConfirm = function()
                        local rf = Services.RemoteService.Function(Config.Remotes.RF_Rebirth)
                        local ok, result = pcall(function()
                                return rf:InvokeServer()
                        end)
                        if ok and type(result) == "table" and result.Ok == true then
                                playSound("Rebirth")
                                refreshAll()
                                return
                        end
                        local errText = "Rebirth indisponible"
                        if not ok then
                                errText = tostring(result)
                        elseif type(result) == "table" and result.Err ~= nil then
                                errText = "Rebirth : " .. tostring(result.Err)
                        end
                        notifyLocal(errText, "error")
                end,
        })
end

--------------------------------------------------------------------
-- Boot splash: first-join loading veil (wordmark + pulsing dots).
-- Dismissed on the first stats payload (or a 15 s failsafe). The veil
-- always lives at least BOOT_MIN seconds so an instant profile load
-- still reads as a deliberate entrance instead of a one-frame flash.
--------------------------------------------------------------------

local BOOT_MIN = 1.2 -- minimum veil display time (s)
local bootShownAt = 0

local function runBootDismiss()
        local veil = bootGui
        if veil == nil then
                return
        end
        bootGui = nil
        local root = veil:FindFirstChild("Root") :: Frame?
        if root ~= nil then
                Motion.Play(root, { BackgroundTransparency = 1 }, "Slow", "BootOut")
                local wordmark = root:FindFirstChild("Wordmark") :: TextLabel?
                local subtitle = root:FindFirstChild("Subtitle") :: TextLabel?
                if wordmark ~= nil then
                        Motion.Play(wordmark, { TextTransparency = 1 }, "Slow", "BootOut")
                end
                if subtitle ~= nil then
                        Motion.Play(subtitle, { TextTransparency = 1 }, "Slow", "BootOut")
                end
        end
        task.delay(D.Motion.Duration.Slow + 0.1, function()
                if veil.Parent ~= nil then
                        veil:Destroy()
                end
        end)
end

local function dismissBootSplash()
        if bootDismissed or bootGui == nil then
                return
        end
        bootDismissed = true
        local wait = BOOT_MIN - (os.clock() - bootShownAt)
        if wait <= 0 then
                runBootDismiss()
        else
                -- stats arrived inside the minimum display window: hold the
                -- veil for the remainder, then dismiss
                task.delay(wait, runBootDismiss)
        end
end

local function buildBootSplash()
        bootShownAt = os.clock()
        bootGui = mk("ScreenGui", {
                Name = "WaveHuntBoot",
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                DisplayOrder = D.Layer.Boot,
                Parent = player:WaitForChild("PlayerGui"),
        }) :: ScreenGui
        Responsive.Apply(bootGui :: ScreenGui)
        local root = frame({
                Name = "Root",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundColor3 = D.Color.Surface0,
                BackgroundTransparency = 0.02,
                BorderSizePixel = 0,
                ZIndex = 1,
                Parent = bootGui,
        })
        local wordmark = label({
                Name = "Wordmark",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.46, 0),
                Size = UDim2.new(0, 420, 0, 54),
                BackgroundTransparency = 1,
                Text = "WAVE HUNT",
                TextColor3 = D.Color.Accent,
                ZIndex = 2,
                Parent = root,
        })
        wordmark.Font = D.Font.Display
        UIComponents.ApplyFont(wordmark, "Display")
        wordmark.Font = D.Font.Display
        local subtitle = label({
                Name = "Subtitle",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.54, 0),
                Size = UDim2.new(0, 420, 0, 22),
                BackgroundTransparency = 1,
                Text = "Chargement du monde...",
                TextColor3 = D.Color.TextMuted,
                ZIndex = 2,
                Parent = root,
        })
        UIComponents.ApplyFont(subtitle, "Body")
        -- three pulsing dots under the subtitle
        for i = 1, 3 do
                local dot = frame({
                        Name = "BootDot" .. tostring(i),
                        AnchorPoint = Vector2.new(0.5, 0.5),
                        Position = UDim2.new(0.5, (i - 2) * 26, 0, 0),
                        Size = UDim2.new(0, 10, 0, 10),
                        BackgroundColor3 = D.Color.Accent,
                        BorderSizePixel = 0,
                        BackgroundTransparency = 0.15,
                        ZIndex = 2,
                        Parent = root,
                })
                dot.Position = UDim2.new(0.5, (i - 2) * 26, 0.62, 0)
                mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = dot })
                task.spawn(function()
                        local offset = (i - 1) * 0.22
                        task.wait(offset)
                        while dot.Parent ~= nil do
                                Motion.Play(dot, { BackgroundTransparency = 0.85 }, "Quick", "BootDot")
                                task.wait(0.34)
                                Motion.Play(dot, { BackgroundTransparency = 0.15 }, "Quick", "BootDot")
                                task.wait(0.34)
                        end
                end)
        end
        -- failsafe: never trap a player on the veil
        task.delay(15, dismissBootSplash)
end

--------------------------------------------------------------------
-- Alerts — capture celebration card + alpha hero cards
--------------------------------------------------------------------

local captureCard: Frame
local captureRail: Frame
local captureTitle: TextLabel
local captureRarity: TextLabel
local captureValue: TextLabel
local captureDetails: TextLabel
local captureSeq = 0

local heroCard: Frame
local heroTitle: TextLabel
local heroSub: TextLabel
local heroSeq = 0

local function rarityVisual(rarity: string): (Color3, string)
        local color = D.Rarity[rarity]
        if color == nil then
                color = Util.RarityColor(rarity)
        end
        return color, string.upper(rarity)
end

local function buildAlerts()
        -- capture celebration card
        captureCard = frame({
                Name = "CaptureCard",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, 96),
                Size = UDim2.new(0, 470, 0, 132),
                BackgroundColor3 = D.Color.Surface1,
                BackgroundTransparency = 0.04,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 2,
                Parent = alertGui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.XL), Parent = captureCard })
        mk("UIStroke", {
                Name = "CaptureStroke",
                Color = D.Color.Accent,
                Thickness = D.Stroke.Bold,
                Transparency = 0.15,
                Parent = captureCard,
        })
        captureRail = frame({
                Name = "Rail",
                Position = UDim2.new(0, 0, 0, 0),
                Size = UDim2.new(0, 5, 1, 0),
                BackgroundColor3 = D.Color.Accent,
                BorderSizePixel = 0,
                ZIndex = 3,
                Parent = captureCard,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.XL), Parent = captureRail })

        captureTitle = label({
                Name = "Title",
                Position = UDim2.new(0, D.Space.L, 0, 10),
                Size = UDim2.new(1, -3 * D.Space.L, 0, 30),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 3,
                Parent = captureCard,
        })
        captureTitle.Font = D.Font.Display
        UIComponents.ApplyFont(captureTitle, "Title")
        captureTitle.Font = D.Font.Display

        captureRarity = label({
                Name = "RarityChip",
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, -D.Space.L, 0, 12),
                Size = UDim2.new(0, 110, 0, 22),
                BackgroundColor3 = D.Color.Accent,
                BorderSizePixel = 0,
                Text = "",
                TextColor3 = D.Color.TextOnAccent,
                ZIndex = 4,
                Parent = captureCard,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = captureRarity })

        captureValue = label({
                Name = "Value",
                Position = UDim2.new(0, D.Space.L, 0, 44),
                Size = UDim2.new(1, -3 * D.Space.L, 0, 36),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.Accent,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 3,
                Parent = captureCard,
        })
        captureValue.Font = D.Font.Display
        UIComponents.ApplyFont(captureValue, "Display")
        captureValue.Font = D.Font.Display

        captureDetails = label({
                Name = "Details",
                Position = UDim2.new(0, D.Space.L, 0, 86),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 34),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.TextMuted,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 3,
                Parent = captureCard,
        })
        UIComponents.ApplyFont(captureDetails, "Body")

        -- alpha / event hero card (spawn + victory)
        heroCard = frame({
                Name = "HeroCard",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, -140),
                Size = UDim2.new(0, 430, 0, 104),
                BackgroundColor3 = D.Color.Surface1,
                BackgroundTransparency = 0.04,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 2,
                Parent = alertGui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.XL), Parent = heroCard })
        local heroStroke = mk("UIStroke", {
                Name = "HeroStroke",
                Color = D.Color.Alpha,
                Thickness = D.Stroke.Bold,
                Transparency = 0.1,
                Parent = heroCard,
        }) :: UIStroke
        heroStroke.Name = "HeroStroke"
        heroTitle = label({
                Name = "HeroTitle",
                Position = UDim2.new(0, D.Space.L, 0, 16),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 38),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.Alpha,
                ZIndex = 3,
                Parent = heroCard,
        })
        heroTitle.Font = D.Font.Display
        UIComponents.ApplyFont(heroTitle, "Title")
        heroTitle.Font = D.Font.Display
        heroSub = label({
                Name = "HeroSub",
                Position = UDim2.new(0, D.Space.L, 0, 58),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 30),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.Text,
                ZIndex = 3,
                Parent = heroCard,
        })
        UIComponents.ApplyFont(heroSub, "Subhead")
end

local function showCapture(result: { [string]: any })
        captureSeq += 1
        local token = captureSeq
        playSound("Hit")

        local species = result.Species
        if type(species) ~= "table" then
                species = {}
        end
        local rarity = tostring(species.Rarity or "Commun")
        local rarityColor, rarityText = rarityVisual(rarity)

        captureTitle.Text = (species.Name or "Creature") .. " attrape !"
        captureTitle.TextColor3 = rarityColor
        captureRail.BackgroundColor3 = rarityColor
        local captureStroke = captureCard:FindFirstChild("CaptureStroke") :: UIStroke?
        if captureStroke ~= nil then
                captureStroke.Color = rarityColor
        end
        captureRarity.Text = rarityText
        captureRarity.BackgroundColor3 = rarityColor

        local detailLines = {
                tostring(result.SizeName or ""),
                tostring(result.MaterialName or ""),
                "Chance : " .. tostring(result.OneIn or "?"),
        }
        captureDetails.Text = table.concat(detailLines, "   -   ")

        -- entrance
        captureCard.Visible = true
        Motion.Play(captureCard, { BackgroundTransparency = 0.04 }, "Enter", "CaptureIn")
        captureCard.Size = UDim2.new(0, 430, 0, 122)
        Motion.Play(captureCard, { Size = UDim2.new(0, 470, 0, 132) }, "Pop", "CaptureIn")
        captureValue.Text = Util.Short(result.Value or 0) .. " $"

        -- legendary pull: extra golden flash + big luck cue
        local isTopRarity = rarity == "Legendaire"
        if isTopRarity then
                playSound("BigLuck", 1.0, 0.9)
                Motion.Shake(captureCard, 5)
        end

        -- animated value counter (from 0 to the real server value)
        local targetValue = result.Value
        if type(targetValue) ~= "number" then
                targetValue = 0
        end
        task.delay(0.25, function()
                if captureCard.Parent ~= nil and captureSeq == token then
                        Motion.Counter(captureValue, 0, targetValue, function(n: number)
                                return Util.Short(n) .. " $"
                        end, "CaptureValue")
                        playSound("Catch")
                end
        end)

        task.delay(2.6, function()
                if captureCard.Parent ~= nil and captureSeq == token then
                        Motion.Play(captureCard, { BackgroundTransparency = 1 }, "Exit", "CaptureOut")
                        Motion.Play(captureCard, { Size = UDim2.new(0, 430, 0, 122) }, "Exit", "CaptureOut")
                        task.delay(D.Motion.Duration.Quick, function()
                                if captureSeq == token then
                                        captureCard.Visible = false
                                end
                        end)
                end
        end)
end

-- Hero announcement: alpha spawn / alpha down / custom event moments.
local function showHeroCard(titleText: string, subText: string, color: Color3)
        heroSeq += 1
        local token = heroSeq
        local stroke = heroCard:FindFirstChild("HeroStroke") :: UIStroke?
        heroTitle.Text = titleText
        heroTitle.TextColor3 = color
        heroSub.Text = subText
        if stroke ~= nil then
                stroke.Color = color
                stroke.Transparency = 0.1
        end
        heroCard.Visible = true
        heroCard.Size = UDim2.new(0, 380, 0, 94)
        Motion.Play(heroCard, { Size = UDim2.new(0, 430, 0, 104) }, "Pop", "HeroIn")
        Motion.Play(heroCard, { BackgroundTransparency = 0.04 }, "Enter", "HeroIn")
        playSound("Alarm", 1.0, 0.7)
        task.delay(3.0, function()
                if heroCard.Parent ~= nil and heroSeq == token then
                        Motion.Play(heroCard, { BackgroundTransparency = 1 }, "Exit", "HeroOut")
                        task.delay(D.Motion.Duration.Quick, function()
                                if heroSeq == token then
                                        heroCard.Visible = false
                                end
                        end)
                end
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
                        playSound("Cash", 0.8, 0.8)
                else
                        goldenPill.Visible = false
                end
        elseif kind == "AlphaSpawn" then
                lastAlphaSpecies = tostring(payload.Species or "ALPHA")
                showHeroCard(
                        "ALPHA EN APPROCHE",
                        tostring(payload.Species or "Creature") .. " rode en Zone " .. tostring(payload.Zone or "?"),
                        D.Color.Alpha
                )
                hideAlphaBar(false)
        elseif kind == "AlphaDown" then
                showHeroCard(
                        "ALPHA VAINCU !",
                        tostring(payload.By or "Un chasseur") .. " a abattu l'alpha " .. tostring(payload.Species or ""),
                        D.Color.Accent
                )
                playSound("BigLuck", 1.1, 1.0)
                hideAlphaBar(true)
        end
end

--------------------------------------------------------------------
-- Backdrop + confirmation dialog
--------------------------------------------------------------------

local confirmDialog: Frame
local confirmTitle: TextLabel
local confirmMessage: TextLabel
local confirmYes: TextButton
local confirmNo: TextButton
local confirmAction: (() -> ())? = nil

function UIController.ShowConfirmDialog(opts: { [string]: any })
        confirmTitle.Text = opts.Title or "CONFIRMER"
        confirmMessage.Text = opts.Message or ""
        confirmYes.Text = opts.ConfirmText or "CONFIRMER"
        if opts.Accent == true then
                UIComponents.StyleButton(confirmYes, "Accent", true)
                local stroke = confirmYes:FindFirstChild("VariantStroke") :: UIStroke?
                if stroke ~= nil then
                        stroke.Color = D.Color.AccentDark
                end
        else
                UIComponents.StyleButton(confirmYes, "Danger", true)
        end
        confirmAction = opts.OnConfirm
        confirmDialog.Visible = true
        confirmDialog.Size = UDim2.new(0, 340, 0, 172)
        Motion.Play(confirmDialog, { Size = UDim2.new(0, 360, 0, 182) }, "Pop", "ConfirmIn")
        playSound("Click", 0.8, 0.5)
end

local function hideConfirmDialog()
        confirmDialog.Visible = true
        Motion.Play(confirmDialog, { Size = UDim2.new(0, 340, 0, 172) }, "Exit", "ConfirmIn")
        Motion.Play(confirmDialog, { BackgroundTransparency = 1 }, "Exit", "ConfirmFade")
        task.delay(D.Motion.Duration.Quick, function()
                confirmDialog.Visible = false
                confirmDialog.BackgroundTransparency = 0.04
                confirmAction = nil
        end)
end

local function buildBackdrop()
        backdrop = frame({
                Name = "Backdrop",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundColor3 = Color3.new(0, 0, 0),
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 1,
                Parent = panelGui,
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
                closeActivePanel()
        end)

        -- confirmation dialog (topmost)
        confirmDialog = frame({
                Name = "ConfirmDialog",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Size = UDim2.new(0, 360, 0, 182),
                BackgroundColor3 = D.Color.Surface1,
                BackgroundTransparency = 0.04,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 10,
                Parent = panelGui,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.L), Parent = confirmDialog })
        mk("UIStroke", {
                Color = D.Color.AccentDark,
                Thickness = D.Stroke.Bold,
                Transparency = 0.2,
                Parent = confirmDialog,
        })
        confirmTitle = label({
                Name = "Title",
                Position = UDim2.new(0, D.Space.L, 0, D.Space.M),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 26),
                BackgroundTransparency = 1,
                Text = "CONFIRMER",
                TextColor3 = D.Color.Accent,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 11,
                Parent = confirmDialog,
        })
        confirmTitle.Font = D.Font.Display
        UIComponents.ApplyFont(confirmTitle, "Title")
        confirmTitle.Font = D.Font.Display
        confirmMessage = label({
                Name = "Message",
                Position = UDim2.new(0, D.Space.L, 0, 60),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 62),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.Text,
                TextWrapped = true,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Top,
                ZIndex = 11,
                Parent = confirmDialog,
        })
        UIComponents.ApplyFont(confirmMessage, "Body")
        confirmNo = UIComponents.Button({
                Name = "Cancel",
                AnchorPoint = Vector2.new(1, 1),
                Position = UDim2.new(1, -D.Space.L, 1, -D.Space.M),
                Size = UDim2.new(0, 120, 0, 38),
                Text = "ANNULER",
                Variant = "Ghost",
                Z = 11,
                Parent = confirmDialog,
        })
        confirmYes = UIComponents.Button({
                Name = "Confirm",
                AnchorPoint = Vector2.new(1, 1),
                Position = UDim2.new(1, -152, 1, -D.Space.M),
                Size = UDim2.new(0, 120, 0, 38),
                Text = "CONFIRMER",
                Variant = "Danger",
                Z = 11,
                Parent = confirmDialog,
        })
        confirmNo.MouseButton1Click:Connect(function()
                confirmAction = nil
                hideConfirmDialog()
        end)
        confirmYes.MouseButton1Click:Connect(function()
                local action = confirmAction
                confirmAction = nil
                hideConfirmDialog()
                if action ~= nil then
                        action()
                end
        end)
end

--------------------------------------------------------------------
-- Shop panel (F) — weapons, training, fence, treadmill, base, passes + codes
--------------------------------------------------------------------

local shopPanel: Frame
local shopScroller: ScrollingFrame
local shopTabStrip: { [string]: any }
local activeShopTab = "Weapon"
local codeInput: TextBox

local SHOP_TABS = {
        { Key = "Weapon", Label = "ARMES" },
        { Key = "Training", Label = "ENTRAINEMENT" },
        { Key = "Fence", Label = "ENCLOS" },
        { Key = "Treadmill", Label = "TAPIS" },
        { Key = "Base", Label = "RANCH" },
        { Key = "Pass", Label = "PASSES" },
}

local function tributeText(tribute: { [string]: any }?): string
        if tribute == nil then
                return ""
        end
        return "Tribut : " .. tostring(tribute.Count) .. " animal " .. tostring(tribute.Rarity) .. "+"
end

local function purchaseErrorText(err: string, need: any): string
        if err == "CASH" then
                return "Pas assez d'argent pour cet achat"
        elseif err == "OWNED" then
                return "Deja en ta possession"
        elseif err == "TRIBUTE" then
                if type(need) == "table" then
                        return "Tribut requis : " .. tostring(need.Count) .. " " .. tostring(need.Rarity) .. "+"
                end
                return "Tribut d'animaux requis"
        elseif err == "BUY_PREVIOUS" then
                return "Achete d'abord le niveau precedent"
        elseif err == "MAX" then
                return "Niveau maximum atteint"
        elseif err == "SKIP" then
                return "Niveau deja possede"
        elseif err == "NO_PROFILE" then
                return "Profil non charge, reessaie"
        end
        return "Achat impossible (" .. err .. ")"
end

local function shopItemCard(props: { [string]: any }, layoutOrder: number): Frame
        local accent = props.Accent or D.Color.Accent
        local card = UIComponents.Card({
                Name = props.Name or "ShopCard",
                Height = 64,
                Accent = accent,
                LayoutOrder = layoutOrder,
                Parent = shopScroller,
        })
        -- layout-safe entrance scale (UIListLayout owns Position; UIScale is free)
        local cardScale = Instance.new("UIScale")
        cardScale.Name = "CardScale"
        cardScale.Scale = 0.92
        cardScale.Parent = card

        local title = label({
                Name = "Title",
                Position = UDim2.new(0, 16, 0, 6),
                Size = UDim2.new(1, -160, 0, 24),
                BackgroundTransparency = 1,
                Text = props.Title or "",
                TextColor3 = D.Color.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 3,
                Parent = card,
        })
        UIComponents.ApplyFont(title, "Subhead")

        local sub = label({
                Name = "Sub",
                Position = UDim2.new(0, 16, 0, 32),
                Size = UDim2.new(1, -160, 0, 20),
                BackgroundTransparency = 1,
                Text = props.Sub or "",
                TextColor3 = D.Color.TextMuted,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 3,
                Parent = card,
        })
        UIComponents.ApplyFont(sub, "Caption")

        local buy = UIComponents.Button({
                Name = "Buy",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.new(0, 128, 0, 40),
                Text = props.PriceText or "",
                Variant = "Primary",
                Z = 3,
                Parent = card,
        })
        if props.Enabled == false then
                UIComponents.StyleButton(buy, "Primary", false)
        end
        buy.MouseButton1Click:Connect(function()
                if props.Enabled == false then
                        playSound("Deny")
                        Motion.Shake(buy, 2)
                        return
                end
                if props.OnBuy ~= nil then
                        props.OnBuy()
                end
        end)
        return card
end

local function afterPurchase(invokeOk: boolean, result: any)
        if invokeOk and type(result) == "table" and result.Ok == true then
                playSound("Cash", 1.1, 0.8)
                refreshAll()
                return
        end
        local errText = "Achat impossible"
        if not invokeOk then
                errText = "Serveur indisponible"
        elseif type(result) == "table" and result.Err ~= nil then
                errText = purchaseErrorText(tostring(result.Err), result.Need)
        end
        notifyLocal(errText, "error")
        playSound("Deny")
end

local function renderShopTab(stats: { [string]: any }, ranchState: { [string]: any })
        if shopScroller == nil then
                return
        end
        for _, child in ipairs(shopScroller:GetChildren()) do
                if child:IsA("GuiObject") then
                        child:Destroy()
                end
        end
        local rf = Services.RemoteService.Function(Config.Remotes.RF_BuyUpgrade)
        local cash = 0
        if type(stats.Cash) == "number" then
                cash = stats.Cash
        end
        local order = 0

        if activeShopTab == "Weapon" then
                for id = 1, #Config.Weapons do
                        order += 1
                        local weapon = Config.Weapons[id]
                        local owned = table.find(ranchState.WeaponsOwned or {}, id) ~= nil
                        local current = ranchState.CurrentWeapon == id
                        local priceText = Util.Short(weapon.Cost) .. " $"
                        local enabled = true
                        local accent = D.Color.Accent
                        if current then
                                priceText = "EN MAIN"
                                enabled = false
                                accent = D.Color.Primary
                        elseif owned then
                                priceText = "EQUIPER"
                                accent = D.Color.Primary
                        elseif cash < weapon.Cost then
                                enabled = false
                        end
                        shopItemCard({
                                Title = weapon.Name,
                                Sub = tostring(weapon.Dice) .. " des par tir",
                                PriceText = priceText,
                                Accent = accent,
                                Enabled = enabled,
                                OnBuy = function()
                                        if owned then
                                                InvokeSetWeapon(id)
                                        else
                                                local invokeOk, result = pcall(function()
                                                        return rf:InvokeServer("Weapon", id)
                                                end)
                                                afterPurchase(invokeOk, result)
                                        end
                                end,
                        }, order)
                end
        elseif activeShopTab == "Fence" then
                for i = 1, #Config.Enclosure.FenceLevels do
                        order += 1
                        local fence = Config.Enclosure.FenceLevels[i]
                        if i < (ranchState.FenceLevel or 1) then
                                shopItemCard({
                                        Title = fence.Name .. "  [TERMINE]",
                                        Sub = tostring(fence.Slots) .. " emplacements",
                                        PriceText = "-",
                                        Accent = D.Color.Success,
                                        Enabled = false,
                                }, order)
                        elseif i == ranchState.FenceLevel then
                                shopItemCard({
                                        Title = fence.Name .. "  [ACTUEL]",
                                        Sub = tostring(fence.Slots) .. " emplacements",
                                        PriceText = "-",
                                        Accent = D.Color.Primary,
                                        Enabled = false,
                                }, order)
                        else
                                local affordable = cash >= fence.Cost
                                shopItemCard({
                                        Title = fence.Name,
                                        Sub = tostring(fence.Slots) .. " emplacements  " .. tributeText(fence.Tribute),
                                        PriceText = Util.Short(fence.Cost) .. " $",
                                        Accent = D.Color.Primary,
                                        Enabled = affordable,
                                        OnBuy = function()
                                                local invokeOk, result = pcall(function()
                                                        return rf:InvokeServer("Fence", i)
                                                end)
                                                afterPurchase(invokeOk, result)
                                        end,
                                }, order)
                        end
                end
        elseif activeShopTab == "Treadmill" then
                for i = 2, #Config.Treadmill.Levels do
                        order += 1
                        local level = Config.Treadmill.Levels[i]
                        if i <= (ranchState.TreadmillLevel or 1) then
                                shopItemCard({
                                        Title = "Tapis niveau " .. tostring(i) .. "  [ACHETE]",
                                        Sub = "+1.5 vitesse d'entrainement",
                                        PriceText = "-",
                                        Accent = D.Color.Success,
                                        Enabled = false,
                                }, order)
                        else
                                shopItemCard({
                                        Title = "Tapis niveau " .. tostring(i),
                                        Sub = "+1.5 vitesse  " .. tributeText(level.Tribute),
                                        PriceText = Util.Short(level.Cost) .. " $",
                                        Accent = D.Color.Primary,
                                        Enabled = cash >= level.Cost,
                                        OnBuy = function()
                                                local invokeOk, result = pcall(function()
                                                        return rf:InvokeServer("Treadmill", i)
                                                end)
                                                afterPurchase(invokeOk, result)
                                        end,
                                }, order)
                        end
                end
        elseif activeShopTab == "Base" then
                for i = 2, #Config.BaseLevels.Levels do
                        order += 1
                        local level = Config.BaseLevels.Levels[i]
                        if i <= (ranchState.BaseLevel or 1) then
                                shopItemCard({
                                        Title = "Ranch niveau " .. tostring(i) .. "  [ACHETE]",
                                        Sub = "+6% revenus d'enclos",
                                        PriceText = "-",
                                        Accent = D.Color.Success,
                                        Enabled = false,
                                }, order)
                        else
                                shopItemCard({
                                        Title = "Ranch niveau " .. tostring(i),
                                        Sub = "+6% revenus d'enclos  " .. tributeText(level.Tribute),
                                        PriceText = Util.Short(level.Cost) .. " $",
                                        Accent = D.Color.Primary,
                                        Enabled = cash >= level.Cost,
                                        OnBuy = function()
                                                local invokeOk, result = pcall(function()
                                                        return rf:InvokeServer("Base", i)
                                                end)
                                                afterPurchase(invokeOk, result)
                                        end,
                                }, order)
                        end
                end
        elseif activeShopTab == "Training" then
                for i = 2, #Config.Training do
                        order += 1
                        local tier = Config.Training[i]
                        if i <= (ranchState.TrainingLevel or 1) then
                                shopItemCard({
                                        Title = tier.Name .. "  [ACHETE]",
                                        Sub = "+" .. tostring(tier.Gain) .. " portee par tir sur le mannequin",
                                        PriceText = "-",
                                        Accent = D.Color.Success,
                                        Enabled = false,
                                }, order)
                        else
                                shopItemCard({
                                        Title = tier.Name,
                                        Sub = "+" .. tostring(tier.Gain) .. " portee par tir sur le mannequin",
                                        PriceText = Util.Short(tier.Cost) .. " $",
                                        Accent = D.Color.Primary,
                                        Enabled = cash >= tier.Cost,
                                        OnBuy = function()
                                                local invokeOk, result = pcall(function()
                                                        return rf:InvokeServer("Training", i)
                                                end)
                                                afterPurchase(invokeOk, result)
                                        end,
                                }, order)
                        end
                end
        elseif activeShopTab == "Pass" then
                local passes = {
                        { Key = "LuckyCharm", Title = "Porte-Bonheur", Sub = "x1.5 LUCK sur chaque tir" },
                        { Key = "DoubleCash", Title = "Double Cash", Sub = "x2 revenus d'enclos" },
                        { Key = "VIP", Title = "VIP", Sub = "x1.5 revenus + badge exclusif" },
                        { Key = "SpeedBoost", Title = "Bottes de Vitesse", Sub = "+25% vitesse de deplacement" },
                }
                for _, pass in ipairs(passes) do
                        order += 1
                        local owned = stats.Passes ~= nil and stats.Passes[pass.Key] == true
                        local titleText = pass.Title
                        local priceText = "ACHETER"
                        local accent = D.Color.Gold
                        local enabled = true
                        if owned then
                                titleText = pass.Title .. "  [ACTIF]"
                                priceText = "ACTIF"
                                accent = D.Color.Success
                                enabled = false
                        end
                        shopItemCard({
                                Title = titleText,
                                Sub = pass.Sub,
                                PriceText = priceText,
                                Accent = accent,
                                Enabled = enabled,
                                OnBuy = function()
                                        local invokeOk, result = pcall(function()
                                                return rf:InvokeServer("Pass", pass.Key)
                                        end)
                                        afterPurchase(invokeOk, result)
                                end,
                        }, order)
                end
        end

        -- entrance stagger for the fresh cards (layout-safe UIScale pop)
        local cards: { Instance } = {}
        for _, child in ipairs(shopScroller:GetChildren()) do
                if child:IsA("GuiObject") and child.Name == "ShopCard" then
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
        UIComponents.FitCanvas(shopScroller)
end

local function submitCode()
        local raw = codeInput.Text
        if raw == "" then
                notifyLocal("Entre un code d'abord", "info")
                return
        end
        local result = nil
        local invokeOk = pcall(function()
                local rf = Services.RemoteService.Function(Config.Remotes.RF_ClaimCode)
                result = rf:InvokeServer(raw)
        end)
        if invokeOk and type(result) == "table" and result.Ok == true then
                codeInput.Text = ""
                playSound("Cash", 1.2, 0.9)
                return
        end
        local errText = "Code inconnu"
        if not invokeOk then
                errText = "Serveur indisponible"
        elseif type(result) == "table" and result.Err == "ALREADY" then
                errText = "Code deja utilise"
        elseif type(result) == "table" and result.Err == "FORMAT" then
                errText = "Format de code invalide"
        end
        notifyLocal(errText, "error")
        playSound("Deny")
end

local function buildShopPanel()
        local shell = UIComponents.Panel({
                Name = "ShopPanel",
                Title = "BOUTIQUE",
                Size = UDim2.new(0, D.Metrics.Panel.ShopWidth + 40, 0, D.Metrics.Panel.ShopHeight + 40),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Parent = panelGui,
        })
        shopPanel = shell.Root

        shopTabStrip = UIComponents.TabBar({
                Name = "Tabs",
                Position = UDim2.new(0, D.Space.L, 0, D.Metrics.Panel.Header + 4),
                Size = UDim2.new(1, -2 * D.Space.L, 0, D.Metrics.Panel.TabBar),
                Tabs = SHOP_TABS,
                OnSelect = function(key: string)
                        activeShopTab = key
                        refreshAll()
                end,
                Parent = shopPanel,
        })

        shopScroller = UIComponents.Scroller({
                Name = "Content",
                Position = UDim2.new(0, D.Space.L, 0, D.Metrics.Panel.Header + D.Metrics.Panel.TabBar + 8),
                Size = UDim2.new(1, -2 * D.Space.L, 1, -(D.Metrics.Panel.Header + D.Metrics.Panel.TabBar + 8 + 52)),
                Layout = "List",
                Padding = D.Space.S,
                Parent = shopPanel,
        }) :: ScrollingFrame

        -- weekly code entry bar (footer)
        local codeBar = frame({
                Name = "CodeBar",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, D.Space.L, 1, -D.Space.M),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 36),
                BackgroundTransparency = 1,
                ZIndex = 3,
                Parent = shopPanel,
        })
        codeInput = mk("TextBox", {
                Name = "CodeInput",
                Size = UDim2.new(0.62, -4, 1, 0),
                Position = UDim2.new(0, 0, 0, 0),
                BackgroundColor3 = D.Color.Surface2,
                PlaceholderText = "CODE HEBDO",
                Text = "",
                TextColor3 = D.Color.Text,
                PlaceholderColor3 = D.Color.TextFaint,
                ClearTextOnFocus = false,
                ZIndex = 4,
                Parent = codeBar,
        }) :: TextBox
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.M), Parent = codeInput })
        mk("UIStroke", {
                Color = D.Color.Surface4,
                Thickness = D.Stroke.Hairline,
                Transparency = 0.4,
                Parent = codeInput,
        })
        local codeButton = UIComponents.Button({
                Name = "CodeApply",
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, 0, 0, 0),
                Size = UDim2.new(0.38, -4, 1, 0),
                Text = "ACTIVER",
                Variant = "Primary",
                Z = 4,
                Parent = codeBar,
        })
        codeButton.MouseButton1Click:Connect(submitCode)
        codeInput.FocusLost:Connect(function(enterPressed)
                if enterPressed then
                        submitCode()
                end
        end)

        shell.Close.MouseButton1Click:Connect(function()
                closeActivePanel()
        end)

        panels["Shop"] = {
                Root = shopPanel,
                OnOpen = function()
                        refreshAll()
                end,
                OnClose = function() end,
        }
end

--------------------------------------------------------------------
-- Ranch panel (R) — animal list + actions
--------------------------------------------------------------------

local ranchPanel: Frame
local ranchList: ScrollingFrame
local ranchInfo: TextLabel

local function buildRanchPanel()
        local shell = UIComponents.Panel({
                Name = "RanchPanel",
                Title = "MON RANCH",
                Size = UDim2.new(0, D.Metrics.Panel.RanchWidth + 40, 0, D.Metrics.Panel.RanchHeight + 60),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Parent = panelGui,
        })
        ranchPanel = shell.Root

        ranchList = UIComponents.Scroller({
                Name = "List",
                Position = UDim2.new(0, D.Space.L, 0, D.Metrics.Panel.Header + 6),
                Size = UDim2.new(1, -2 * D.Space.L, 1, -(D.Metrics.Panel.Header + 6 + 108)),
                Layout = "List",
                Padding = D.Space.S,
                Parent = ranchPanel,
        }) :: ScrollingFrame

        ranchInfo = label({
                Name = "Info",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, D.Space.L, 1, -58),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 20),
                BackgroundTransparency = 1,
                Text = "",
                TextColor3 = D.Color.TextMuted,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 3,
                Parent = ranchPanel,
        })
        UIComponents.ApplyFont(ranchInfo, "Caption")

        local equipBest = UIComponents.Button({
                Name = "EquipBest",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, D.Space.L, 1, -D.Space.M),
                Size = UDim2.new(0, 176, 0, 42),
                Text = "EQUIP BEST",
                Variant = "Primary",
                Z = 3,
                Parent = ranchPanel,
        })
        equipBest.MouseButton1Click:Connect(function()
                local rf = Services.RemoteService.Function(Config.Remotes.RF_RanchAction)
                local ok, result = pcall(function()
                        return rf:InvokeServer("EquipBest", nil)
                end)
                if ok and type(result) == "table" and result.Ok == true then
                        playSound("Cash", 1.0, 0.7)
                        refreshAll()
                        return
                end
                local errText = "Equip BEST indisponible"
                if not ok then
                        errText = tostring(result)
                elseif type(result) == "table" and result.Err ~= nil then
                        errText = "Equip BEST : " .. tostring(result.Err)
                end
                notifyLocal(errText, "error")
        end)

        local sellAll = UIComponents.Button({
                Name = "SellAll",
                AnchorPoint = Vector2.new(1, 1),
                Position = UDim2.new(1, -D.Space.L, 1, -D.Space.M),
                Size = UDim2.new(0, 176, 0, 42),
                Text = "TOUT VENDRE (60%)",
                Variant = "Danger",
                Z = 3,
                Parent = ranchPanel,
        })
        sellAll.MouseButton1Click:Connect(function()
                UIController.ShowConfirmDialog({
                        Title = "TOUT VENDRE",
                        Message = "Vendre TOUS les animaux de l'enclos pour 60% de leur valeur ? Cette action est definitive.",
                        ConfirmText = "VENDRE TOUT",
                        Accent = false,
                        OnConfirm = function()
                                local rf = Services.RemoteService.Function(Config.Remotes.RF_RanchAction)
                                local ok, result = pcall(function()
                                        return rf:InvokeServer("SellAll", nil)
                                end)
                                if ok and type(result) == "table" and result.Ok == true then
                                        playSound("Cash", 0.9, 0.9)
                                        refreshAll()
                                        return
                                end
                                notifyLocal("Vente impossible", "error")
                        end,
                })
        end)

        shell.Close.MouseButton1Click:Connect(function()
                closeActivePanel()
        end)

        panels["Ranch"] = {
                Root = ranchPanel,
                OnOpen = function()
                        refreshAll()
                end,
                OnClose = function() end,
        }
end

local function renderRanchPanel(_stats: { [string]: any }, ranchState: { [string]: any })
        if ranchState == nil or ranchState.Animals == nil then
                return
        end
        for _, child in ipairs(ranchList:GetChildren()) do
                if child:IsA("GuiObject") then
                        child:Destroy()
                end
        end
        for index, animal in ipairs(ranchState.Animals) do
                local rarity = tostring(animal.Rarity or "Commun")
                local accent = D.Rarity[rarity]
                if accent == nil then
                        accent = Util.RarityColor(rarity)
                end
                local card = UIComponents.Card({
                        Name = "Animal",
                        Height = 56,
                        Accent = accent,
                        LayoutOrder = index,
                        Parent = ranchList,
                })
                local nameText = (animal.Name or "?") .. " " .. (animal.Size or "")
                local name = label({
                        Name = "Name",
                        Position = UDim2.new(0, 14, 0, 4),
                        Size = UDim2.new(1, -120, 0, 24),
                        BackgroundTransparency = 1,
                        Text = nameText,
                        TextColor3 = accent,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        TextTruncate = Enum.TextTruncate.AtEnd,
                        ZIndex = 3,
                        Parent = card,
                })
                UIComponents.ApplyFont(name, "Subhead")
                local detailText = (animal.Material or "") .. "  -  " .. Util.Short(animal.Income or 0) .. " $/s"
                if (animal.Aura or 0) > 0 then
                        detailText = detailText .. "  -  AURA"
                end
                local detail = label({
                        Name = "Detail",
                        Position = UDim2.new(0, 14, 0, 30),
                        Size = UDim2.new(1, -120, 0, 18),
                        BackgroundTransparency = 1,
                        Text = detailText,
                        TextColor3 = D.Color.TextMuted,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        TextTruncate = Enum.TextTruncate.AtEnd,
                        ZIndex = 3,
                        Parent = card,
                })
                UIComponents.ApplyFont(detail, "Micro")
                local sell = UIComponents.Button({
                        Name = "Sell",
                        AnchorPoint = Vector2.new(1, 0.5),
                        Position = UDim2.new(1, -8, 0.5, 0),
                        Size = UDim2.new(0, 96, 0, 36),
                        Text = "VENDRE",
                        Variant = "Danger",
                        Z = 3,
                        Parent = card,
                })
                sell.MouseButton1Click:Connect(function()
                        local rf = Services.RemoteService.Function(Config.Remotes.RF_RanchAction)
                        local ok, result = pcall(function()
                                return rf:InvokeServer("Sell", animal.Index)
                        end)
                        if ok and type(result) == "table" and result.Ok == true then
                                playSound("Cash", 1.0, 0.7)
                                refreshAll()
                        end
                end)
        end
        ranchInfo.Text = tostring(#ranchState.Animals) .. "/" .. tostring(ranchState.Slots or 5) .. " emplacements"
        UIComponents.FitCanvas(ranchList)
end

--------------------------------------------------------------------
-- Settings panel (O) — audio + motion preferences (client-side only)
--------------------------------------------------------------------

local settingsPanel: Frame

-- click/drag slider built on tokens (no hover requirement, big thumb)
local function buildSliderRow(parent: Frame, position: UDim2, width: number, initialFraction: number, onChange: (number) -> ())
        local row = frame({
                Name = "SliderRow",
                Position = position,
                Size = UDim2.new(1, -2 * D.Space.L, 0, 40),
                BackgroundTransparency = 1,
                ZIndex = 3,
                Parent = parent,
        })
        local sliderLabel = label({
                Name = "Label",
                Position = UDim2.new(0, 0, 0, 0),
                Size = UDim2.new(1, 0, 0, 16),
                BackgroundTransparency = 1,
                Text = "VOLUME GENERAL",
                TextColor3 = D.Color.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 4,
                Parent = row,
        })
        UIComponents.ApplyFont(sliderLabel, "Caption")

        local track = frame({
                Name = "Track",
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 0, 0.5, 10),
                Size = UDim2.new(1, 0, 0, 8),
                BackgroundColor3 = D.Color.Surface0,
                BackgroundTransparency = 0.1,
                BorderSizePixel = 0,
                ZIndex = 4,
                Parent = row,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = track })

        local fill = frame({
                Name = "Fill",
                Size = UDim2.new(initialFraction, 0, 1, 0),
                BackgroundColor3 = D.Color.Primary,
                BorderSizePixel = 0,
                ZIndex = 5,
                Parent = track,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = fill })

        local thumb = frame({
                Name = "Thumb",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(initialFraction, 0, 0.5, 0),
                Size = UDim2.new(0, 22, 0, 22),
                BackgroundColor3 = D.Color.Accent,
                BorderSizePixel = 0,
                ZIndex = 6,
                Parent = track,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = thumb })
        mk("UIStroke", {
                Color = D.Color.AccentGlow,
                Thickness = D.Stroke.Hairline,
                Transparency = 0.2,
                Parent = thumb,
        })

        local dragging = false
        local function applyFromX(mouseX: number)
                local absPos = track.AbsolutePosition.X
                local absWidth = math.max(track.AbsoluteSize.X, 1)
                local fraction = math.clamp((mouseX - absPos) / absWidth, 0, 1)
                fill.Size = UDim2.new(fraction, 0, 1, 0)
                thumb.Position = UDim2.new(fraction, 0, 0.5, 0)
                onChange(fraction)
        end
        thumb.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                        dragging = true
                end
        end)
        track.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                        dragging = true
                        applyFromX(input.Position.X)
                end
        end)
        UserInputService.InputChanged:Connect(function(input)
                if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
                        applyFromX(input.Position.X)
                end
        end)
        UserInputService.InputEnded:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                        dragging = false
                end
        end)
end

-- switch toggle: track + sliding thumb, tints to green when on
local function buildToggleRow(parent: Frame, position: UDim2, titleText: string, initial: boolean, onChange: (boolean) -> ())
        local row = frame({
                Name = "ToggleRow_" .. titleText,
                Position = position,
                Size = UDim2.new(1, -2 * D.Space.L, 0, 36),
                BackgroundTransparency = 1,
                ZIndex = 3,
                Parent = parent,
        })
        local rowLabel = label({
                Name = "Label",
                Position = UDim2.new(0, 0, 0, 0),
                Size = UDim2.new(1, -64, 1, 0),
                BackgroundTransparency = 1,
                Text = titleText,
                TextColor3 = D.Color.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 4,
                Parent = row,
        })
        UIComponents.ApplyFont(rowLabel, "Subhead")

        local sw = frame({
                Name = "Switch",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, 0, 0.5, 0),
                Size = UDim2.new(0, 52, 0, 26),
                BackgroundColor3 = D.Color.Success,
                BorderSizePixel = 0,
                ZIndex = 4,
                Parent = row,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = sw })
        local swStroke = mk("UIStroke", {
                Color = D.Color.Surface4,
                Thickness = D.Stroke.Hairline,
                Transparency = 0.4,
                Parent = sw,
        }) :: UIStroke
        local state = initial == true
        local initialKnobX = 0.22
        if state then
                initialKnobX = 0.78
        end
        local knob = frame({
                Name = "Knob",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(initialKnobX, 0, 0.5, 0),
                Size = UDim2.new(0, 18, 0, 18),
                BackgroundColor3 = Color3.new(1, 1, 1),
                BorderSizePixel = 0,
                ZIndex = 5,
                Parent = sw,
        })
        mk("UICorner", { CornerRadius = UDim.new(0, D.Radius.Pill), Parent = knob })

        local state = initial == true
        local function render()
                if state then
                        sw.BackgroundColor3 = D.Color.Success
                        swStroke.Transparency = 0.4
                        Motion.Play(knob, { Position = UDim2.new(0.78, 0, 0.5, 0) }, "Quick", "Knob")
                else
                        sw.BackgroundColor3 = D.Color.Surface3
                        swStroke.Transparency = 0.15
                        Motion.Play(knob, { Position = UDim2.new(0.22, 0, 0.5, 0) }, "Quick", "Knob")
                end
        end
        local btn = mk("TextButton", {
                Name = "Hit",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = "",
                ZIndex = 6,
                Parent = row,
        }) :: TextButton
        Motion.Press(btn)
        btn.MouseButton1Click:Connect(function()
                state = not state
                render()
                if state then
                        playSound("Click", 1.1, 0.6)
                else
                        playSound("Click", 0.9, 0.6)
                end
                onChange(state)
        end)
        render()
        return row
end

local function buildSettingsPanel()
        local shell = UIComponents.Panel({
                Name = "SettingsPanel",
                Title = "OPTIONS",
                Size = UDim2.new(0, D.Metrics.Panel.SettingsWidth + 40, 0, D.Metrics.Panel.SettingsHeight + 60),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Parent = panelGui,
        })
        settingsPanel = shell.Root

        -- volume slider (SoundController master group)
        local initialVolume = 0.8
        if Services.SoundController ~= nil and Services.SoundController.GetMasterVolume ~= nil then
                local ok, value = pcall(function()
                        return Services.SoundController.GetMasterVolume()
                end)
                if ok and type(value) == "number" then
                        initialVolume = math.clamp(value, 0, 1)
                end
        end
        buildSliderRow(settingsPanel, UDim2.new(0, D.Space.L, 0, D.Metrics.Panel.Header + 10), D.Metrics.Panel.SettingsWidth, initialVolume, function(fraction)
                if Services.SoundController ~= nil then
                        Services.SoundController.SetMasterVolume(fraction)
                end
        end)

        -- ambience toggle
        buildToggleRow(settingsPanel, UDim2.new(0, D.Space.L, 0, D.Metrics.Panel.Header + 70), "AMBIANCE SONORE", true, function(on)
                if Services.SoundController ~= nil then
                        Services.SoundController.SetAmbience(on)
                end
        end)

        -- reduced motion toggle (accessibility)
        buildToggleRow(settingsPanel, UDim2.new(0, D.Space.L, 0, D.Metrics.Panel.Header + 116), "ANIMATIONS REDUITES", false, function(on)
                DesignTokens.SetReducedMotion(on)
                Motion.RefreshPresets()
        end)

        local hint = label({
                Name = "Hint",
                AnchorPoint = Vector2.new(0, 1),
                Position = UDim2.new(0, D.Space.L, 1, -D.Space.M),
                Size = UDim2.new(1, -2 * D.Space.L, 0, 30),
                BackgroundTransparency = 1,
                Text = "WAVE HUNT - v1.1 interface - Preferences locales au device",
                TextColor3 = D.Color.TextFaint,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 3,
                Parent = settingsPanel,
        })
        UIComponents.ApplyFont(hint, "Micro")

        shell.Close.MouseButton1Click:Connect(function()
                closeActivePanel()
        end)

        panels["Settings"] = {
                Root = settingsPanel,
                OnOpen = function() end,
                OnClose = function() end,
        }
end

--------------------------------------------------------------------
-- Shooting: raycast on click (handler overridable by InputController)
--------------------------------------------------------------------

local shootHandler: (() -> ())? = nil

-- Public: close any open shop-family panel (called by QuestUI/CodexUI when
-- they open, so two backdrops never stack).
function UIController.ClosePanels()
        if activePanelKey ~= nil then
                togglePanel(activePanelKey)
        end
end

-- InputController replaces the default mouse-aim shoot with the full
-- pipeline (center-screen ray, cooldown gate, mobile button, tracers).
function UIController.SetShootHandler(fn: (() -> ())?)
        shootHandler = fn
end

local function onShoot()
        local camera = workspace.CurrentCamera
        if camera == nil then
                return
        end
        local mouse = player:GetMouse()
        local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        local character = player.Character
        local exclude: { Instance } = { character or camera }
        -- FilterDescendantsInstances (classic, writable): Exclude is READ-ONLY
        params.FilterDescendantsInstances = exclude
        local result = workspace:Raycast(ray.Origin, ray.Direction * 1000, params)
        if result == nil then
                return
        end
        local instance = result.Instance
        local model = instance:FindFirstAncestorOfClass("Model")
        if model == nil then
                return
        end
        local kind = model:GetAttribute("Kind")
        if kind == "Animal" or kind == "Mystery" then
                local id = model:GetAttribute("AnimalId")
                if id ~= nil then
                        local distance = (result.Position - camera.CFrame.Position).Magnitude
                        Services.RemoteService.Event(Config.Remotes.RE_Fire):FireServer({
                                TargetKind = kind,
                                TargetId = id,
                                Distance = distance,
                        })
                        playSound("Fire")
                end
        elseif model.Name == "TrainingDummy" then
                Services.RemoteService.Event(Config.Remotes.RE_Fire):FireServer({
                        TargetKind = "Dummy",
                        TargetId = 0,
                        Distance = 0,
                })
                playSound("Fire")
        end
end

--------------------------------------------------------------------
-- Refresh + stats application
--------------------------------------------------------------------

local lastStats: { [string]: any } = nil
local lastRanch: { [string]: any } = nil
local lastCash: number? = nil
local lastCashSoundAt = 0

local function applyStats(stats: { [string]: any })
        if stats == nil or type(stats.Cash) ~= "number" then
                return
        end
        dismissBootSplash()
        lastStats = stats
        -- cash cue: only on increase, throttled to one per 2 s
        if lastCash ~= nil and stats.Cash > lastCash then
                local now = os.clock()
                if now - lastCashSoundAt >= 2 then
                        lastCashSoundAt = now
                        playSound("Cash")
                end
        end
        lastCash = stats.Cash

        cashTicker.Set(stats.Cash)
        incomeLabel.Text = "+" .. Util.Short(stats.Income or 0) .. " $/s"
        local rebirths = stats.Rebirths or 0
        if type(rebirths) ~= "number" then
                rebirths = 0
        end
        rangeLabel.Text = "Portee " .. Util.Short(stats.Range or 0) .. "   |   Rebirths " .. tostring(rebirths)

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
        if nextZone ~= nil then
                nextZoneLabel.Text = "Zone suivante : " .. tostring(nextZone.Name) .. " (" .. Util.Short(nextZone.RangeRequired) .. ")"
        else
                nextZoneLabel.Text = "Toutes les zones debloquees"
        end
        local maxRange = Config.Zones[Config.Game.ZoneCount].RangeRequired
        Motion.Fill(rangeFill, math.clamp((stats.Range or 0) / maxRange, 0.02, 1), "RangeFill")

        setCarried(stats.Carried == true, stats.CarriedName)

        local wave = stats.Wave
        if type(wave) == "table" then
                local phase = wave.Phase
                if type(phase) ~= "string" then
                        phase = "Idle"
                end
                updateWavePill(phase, tostring(wave.Type or ""), wave.Countdown)
        end
end

refreshRanch = function(_ignored)
        local rf = Services.RemoteService.Function(Config.Remotes.RF_GetRanchState)
        local invokeOk, ranchState = pcall(function()
                return rf:InvokeServer()
        end)
        if invokeOk and type(ranchState) == "table" then
                lastRanch = ranchState
                refreshWeaponBar(ranchState)
                if activePanelKey == "Ranch" then
                        renderRanchPanel(lastStats or {}, ranchState)
                end
                if activePanelKey == "Shop" then
                        renderShopTab(lastStats or {}, ranchState)
                end
        end
end

refreshAll = function()
        refreshRanch(nil)
end

--------------------------------------------------------------------
-- Zone fog lerp (client atmosphere, throttled to 4 Hz)
--------------------------------------------------------------------

local fogAccum = 0

local function zoneFogLoop()
        RunService.Heartbeat:Connect(function(dt: number)
                fogAccum += dt
                if fogAccum < 0.25 then
                        return
                end
                fogAccum = 0
                local character = player.Character
                local root = character and character:FindFirstChild("HumanoidRootPart")
                if root == nil then
                        return
                end
                local z = (root :: BasePart).Position.Z
                local zoneIndex = math.clamp(math.floor(z / Config.Game.ZoneLength) + 1, 1, Config.Game.ZoneCount)
                local zone = Config.Zones[zoneIndex]
                Lighting.FogColor = Lighting.FogColor:Lerp(zone.Fog, 0.04)
        end)
end

--------------------------------------------------------------------
-- Init
--------------------------------------------------------------------

function UIController.Init(services: { [string]: any })
        if hudGui ~= nil then
                return
        end
        Services = services

        hudGui = mk("ScreenGui", {
                Name = "WaveHuntHUD",
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                DisplayOrder = D.Layer.HUD,
                Parent = player:WaitForChild("PlayerGui"),
        }) :: ScreenGui
        panelGui = mk("ScreenGui", {
                Name = "WaveHuntPanels",
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                DisplayOrder = D.Layer.Panel,
                Parent = player:WaitForChild("PlayerGui"),
        }) :: ScreenGui
        alertGui = mk("ScreenGui", {
                Name = "WaveHuntAlerts",
                ResetOnSpawn = false,
                IgnoreGuiInset = true,
                DisplayOrder = D.Layer.Alerts,
                Parent = player:WaitForChild("PlayerGui"),
        }) :: ScreenGui
        Responsive.Apply(hudGui)
        Responsive.Apply(panelGui)
        Responsive.Apply(alertGui)

        buildBackdrop()
        buildBootSplash()
        buildStatusCluster()
        buildWaveStack()
        buildVignette()
        buildWeaponBar()
        buildRebirthBar()
        buildCarriedBanner()
        buildAlerts()
        buildShopPanel()
        buildRanchPanel()
        buildSettingsPanel()

        rebirthButton.MouseButton1Click:Connect(onRebirthClicked)

        -- dock entries (keyboard hints match the InputBegan handlers below)
        Dock.Register({
                Key = "Shop",
                Label = "BOUTIQUE",
                Hotkey = "F",
                Order = 1,
                Accent = D.Color.Accent,
                OnToggle = function()
                        togglePanel("Shop")
                end,
        })
        Dock.Register({
                Key = "Ranch",
                Label = "RANCH",
                Hotkey = "R",
                Order = 2,
                Accent = D.Color.Success,
                OnToggle = function()
                        togglePanel("Ranch")
                end,
        })
        Dock.Register({
                Key = "Settings",
                Label = "OPTIONS",
                Hotkey = "O",
                Order = 5,
                Accent = D.Color.Info,
                OnToggle = function()
                        togglePanel("Settings")
                end,
        })

        -- toggles
        UserInputService.InputBegan:Connect(function(input, processed)
                if processed then
                        return
                end
                if input.KeyCode == Enum.KeyCode.F then
                        togglePanel("Shop")
                elseif input.KeyCode == Enum.KeyCode.R then
                        togglePanel("Ranch")
                elseif input.KeyCode == Enum.KeyCode.O then
                        togglePanel("Settings")
                elseif input.KeyCode == Enum.KeyCode.Escape then
                        closeActivePanel()
                elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
                        local handler = shootHandler
                        if handler ~= nil then
                                handler()
                        else
                                onShoot()
                        end
                end
        end)

        -- events
        Services.RemoteService.Event(Config.Remotes.RE_StatsUpdated).OnClientEvent:Connect(function(payload)
                if type(payload) == "table" then
                        applyStats(payload)
                end
        end)
        Services.RemoteService.Event(Config.Remotes.RE_WaveUpdate).OnClientEvent:Connect(function(payload)
                if type(payload) ~= "table" then
                        return
                end
                local phase = payload.Phase
                if type(phase) ~= "string" then
                        phase = "Idle"
                end
                updateWavePill(phase, tostring(payload.Type or ""), payload.Countdown)
                -- danger vignette tracks the sweep phase
                if phase == "Sweep" then
                        setVignette(1)
                else
                        setVignette(0)
                end
        end)
        Services.RemoteService.Event(Config.Remotes.RE_CaptureResult).OnClientEvent:Connect(function(payload)
                if type(payload) == "table" then
                        showCapture(payload)
                end
        end)
        Services.RemoteService.Event(Config.Remotes.RE_RanchUpdated).OnClientEvent:Connect(function(_payload)
                refreshAll()
        end)
        Services.RemoteService.Event(Config.Remotes.RE_EventBanner).OnClientEvent:Connect(onEventBanner)
        Services.RemoteService.Event(Config.Remotes.RE_ShotResult).OnClientEvent:Connect(function(payload)
                if type(payload) ~= "table" then
                        return
                end
                local alpha = payload.Alpha
                if type(alpha) == "table" and type(alpha.HP) == "number" then
                        local maxHp = alpha.Max
                        if type(maxHp) ~= "number" or maxHp <= 0 then
                                maxHp = math.max(alpha.HP, lastAlphaMax)
                        end
                        showAlphaBar(lastAlphaSpecies or "ALPHA", alpha.HP, maxHp)
                end
        end)

        zoneFogLoop()

        -- initial pull (poll until server ready)
        task.spawn(function()
                for _ = 1, 30 do
                        local rf = Services.RemoteService.Function(Config.Remotes.RF_GetStats)
                        local invokeOk, stats = pcall(function()
                                return rf:InvokeServer()
                        end)
                        if invokeOk and type(stats) == "table" and stats.Cash ~= nil then
                                applyStats(stats)
                                break
                        end
                        task.wait(0.5)
                end
                refreshAll()
        end)
end

return UIController


