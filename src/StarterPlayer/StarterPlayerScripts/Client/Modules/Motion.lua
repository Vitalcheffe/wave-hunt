--!strict
-- WAVE HUNT — Motion: the one animation framework for the whole client.
--
-- RULES:
--   * No module calls TweenService directly. Every visual transition goes
--     through Motion.*, so durations/easings stay tokenized and cleanup is
--     centralized.
--   * Every API is interruption-safe: animating the same target again
--     cancels the previous tween first (tag-guarded), no leaks, no fights.
--   * Reduced motion (DesignTokens.ReducedMotion) shortens durations to
--     near-zero instead of removing feedback entirely.
--
-- API:
--   Motion.Play(target, props, preset?, tag?)   -- tokenized tween (returns Tween)
--   Motion.Wait(target, props, preset?, tag?)   -- play + yield until done
--   Motion.Preset(name)                         -- resolve TweenInfo by name
--   Motion.Counter(label, from, to, format, tag?) -- animated number ticker
--   Motion.Fill(fillFrame, fraction, tag?)      -- progress fill transition
--   Motion.Stagger(items, stepFn, stagger?)      -- staggered list reveal
--   Motion.Press(button)                         -- press feedback wiring
--   Motion.Pulse(frame)                          -- one restrained opacity pulse
--   Motion.Shake(frame, intensityPx)             -- restrained shake
--   Motion.Cycle(instance, propsA, propsB, seconds, tag?) -- loop, returns stop()
--   Motion.EnterPanel(panel) / Motion.ExitPanel(panel, onDone)
--   Motion.Stop(target, tag?)                    -- cancel tracks on target

local TweenService = game:GetService("TweenService")

local Modules = script.Parent
local DesignTokens = require(Modules:WaitForChild("DesignTokens"))
local Responsive = require(Modules:WaitForChild("Responsive"))

local Motion = {}

local M = DesignTokens.Motion

-- adjusted duration under reduced motion: keep a whisper of movement
local function d(seconds: number): number
        if DesignTokens.ReducedMotion then
                return math.min(seconds, 0.05)
        end
        return seconds
end

--------------------------------------------------------------------
-- Track bookkeeping: one active tween per (instance, tag). Weak-keyed so
-- destroyed instances drop out of the registry automatically.
--------------------------------------------------------------------

local tracks: { [Instance]: { [string]: any } } = {}
setmetatable(tracks, { __mode = "k" })

local function stopTokenEntry(token: any): boolean
        local entry = token :: { Stop: () -> ()? }
        return type(entry.Stop) == "function"
end

local function cancelTrack(instance: Instance, tag: string)
        local perInstance = tracks[instance]
        if perInstance == nil then
                return
        end
        local existing = perInstance[tag]
        if existing ~= nil then
                if stopTokenEntry(existing) then
                        (existing :: { Stop: () -> () }).Stop()
                else
                        (existing :: Tween):Cancel()
                end
                perInstance[tag] = nil
        end
end

local function keepTrack(instance: Instance, tag: string, track: any)
        local perInstance = tracks[instance]
        if perInstance == nil then
                tracks[instance] = { [tag] = track }
        else
                perInstance[tag] = track
        end
        if typeof(track) == "Instance" or typeof(track) == "Tween" then
                -- a real Tween cleans its own slot on completion
                local tween = track :: Tween
                tween.Completed:Connect(function()
                        local slots = tracks[instance]
                        if slots ~= nil and slots[tag] == tween then
                                slots[tag] = nil
                        end
                end)
        end
end

function Motion.Stop(target: Instance, tag: string?)
        local perInstance = tracks[target]
        if perInstance == nil then
                return
        end
        if tag ~= nil then
                cancelTrack(target, tag)
        else
                for key in pairs(perInstance) do
                        cancelTrack(target, key)
                end
        end
end

--------------------------------------------------------------------
-- Presets (the ONLY tween shapes in the game)
--------------------------------------------------------------------

export type Preset = "Enter" | "Exit" | "Pop" | "Fade" | "Smooth" | "Quick" | "Hero" | "Tick"

local PRESETS: { [string]: TweenInfo } = {
        Enter = TweenInfo.new(d(M.Duration.Base), M.Ease.Smooth, M.Ease.SmoothDir),
        Exit = TweenInfo.new(d(M.Duration.Quick), M.Ease.Exit, M.Ease.ExitDir),
        Pop = TweenInfo.new(d(M.Duration.Base), M.Ease.Spring, M.Ease.SpringDir),
        Fade = TweenInfo.new(d(M.Duration.Fast), M.Ease.Out, M.Ease.OutDir),
        Smooth = TweenInfo.new(d(M.Duration.Slow), M.Ease.Smooth, M.Ease.SmoothDir),
        Quick = TweenInfo.new(d(M.Duration.Quick), M.Ease.Out, M.Ease.OutDir),
        Hero = TweenInfo.new(d(M.Duration.Hero), M.Ease.Smooth, M.Ease.SmoothDir),
        Tick = TweenInfo.new(d(M.Duration.Instant), M.Ease.Out, M.Ease.OutDir),
}

-- durations can change at runtime (reduced motion toggle) -> rebuild lazily
function Motion.Preset(name: string): TweenInfo
        local info = PRESETS[name]
        if info == nil then
                return PRESETS.Enter
        end
        return info
end

function Motion.RefreshPresets()
        PRESETS.Enter = TweenInfo.new(d(M.Duration.Base), M.Ease.Smooth, M.Ease.SmoothDir)
        PRESETS.Exit = TweenInfo.new(d(M.Duration.Quick), M.Ease.Exit, M.Ease.ExitDir)
        PRESETS.Pop = TweenInfo.new(d(M.Duration.Base), M.Ease.Spring, M.Ease.SpringDir)
        PRESETS.Fade = TweenInfo.new(d(M.Duration.Fast), M.Ease.Out, M.Ease.OutDir)
        PRESETS.Smooth = TweenInfo.new(d(M.Duration.Slow), M.Ease.Smooth, M.Ease.SmoothDir)
        PRESETS.Quick = TweenInfo.new(d(M.Duration.Quick), M.Ease.Out, M.Ease.OutDir)
        PRESETS.Hero = TweenInfo.new(d(M.Duration.Hero), M.Ease.Smooth, M.Ease.SmoothDir)
        PRESETS.Tick = TweenInfo.new(d(M.Duration.Instant), M.Ease.Out, M.Ease.OutDir)
end

--------------------------------------------------------------------
-- Core play
--------------------------------------------------------------------

-- Motion.Play(frame, { Position = ..., BackgroundTransparency = ... }, "Pop", "tag")
function Motion.Play(target: Instance, props: { [string]: any }, preset: string?, tag: string?): Tween
        local key = tag or (preset or "Enter")
        cancelTrack(target, key)
        local tween = TweenService:Create(target, Motion.Preset(preset or "Enter"), props)
        keepTrack(target, key, tween)
        tween:Play()
        return tween
end

-- Custom-duration tween for world-FX layers (dice squash/rebound, nappe
-- volume fades, FOV pulses) whose timings are physical rather than token
-- presets. Still the single gateway: tracked, tagged, cancellation-safe,
-- reduced-motion aware. styles: "Linear" (default) | "QuadOut" | "QuadIn" | "BackOut".
function Motion.PlayFor(target: Instance, props: { [string]: any }, seconds: number, style: string?, tag: string?): Tween
        local key = tag or "PlayFor"
        cancelTrack(target, key)
        local easingStyle = Enum.EasingStyle.Linear
        local easingDirection = Enum.EasingDirection.Out
        if style == "QuadOut" then
                easingStyle = Enum.EasingStyle.Quad
        elseif style == "QuadIn" then
                easingStyle = Enum.EasingStyle.Quad
                easingDirection = Enum.EasingDirection.In
        elseif style == "BackOut" then
                easingStyle = Enum.EasingStyle.Back
        end
        local info = TweenInfo.new(d(seconds), easingStyle, easingDirection)
        local tween = TweenService:Create(target, info, props)
        keepTrack(target, key, tween)
        tween:Play()
        return tween
end

-- play and yield until done; returns true if it completed (false = cancelled)
function Motion.Wait(target: Instance, props: { [string]: any }, preset: string?, tag: string?): boolean
        local tween = Motion.Play(target, props, preset, tag)
        tween.Completed:Wait()
        return tween.PlaybackState == Enum.PlaybackState.Completed
end

--------------------------------------------------------------------
-- Animated number counter (cash, capture values, offline income)
--------------------------------------------------------------------

-- Motion.Counter(label, 0, 1500, function(n) return Util.Short(n) .. " $" end)
function Motion.Counter(label: TextLabel, fromValue: number, toValue: number, format: (number) -> string, tag: string?)
        local key = tag or "Counter"
        cancelTrack(label, key)
        local duration = d(M.Duration.Quick)
        local startAt = os.clock()
        local stepping = true
        local stopToken = {
                Stop = function()
                        stepping = false
                end,
        }
        keepTrack(label, key, stopToken)
        task.spawn(function()
                while stepping do
                        local t = math.min((os.clock() - startAt) / duration, 1)
                        local eased = 1 - ((1 - t) ^ 3) -- cubic out
                        local value = fromValue + (toValue - fromValue) * eased
                        label.Text = format(value)
                        if t >= 1 then
                                stepping = false
                                if label.Parent ~= nil then
                                        label.Text = format(toValue)
                                end
                        end
                        task.wait(0.03)
                end
        end)
        return stopToken
end

--------------------------------------------------------------------
-- Progress fill
--------------------------------------------------------------------

-- Motion.Fill(fillFrame, 0.42) -> tweens the fill to 42%
function Motion.Fill(fill: Frame, fraction: number, tag: string?)
        local clamped = math.clamp(fraction, 0, 1)
        Motion.Play(fill, {
                Size = UDim2.new(clamped, 0, 1, 0),
        }, "Quick", tag or "Fill")
end

--------------------------------------------------------------------
-- Stagger (list reveals)
--------------------------------------------------------------------

-- Motion.Stagger(cards, function(card, i) Motion.Play(card, {...}, "Pop") end)
function Motion.Stagger(items: { Instance }, stepFn: (Instance, number) -> (), staggerOverride: number?)
        local stagger = staggerOverride or M.Stagger
        for index, item in ipairs(items) do
                task.delay((index - 1) * stagger, function()
                        if item.Parent ~= nil then
                                stepFn(item, index)
                        end
                end)
        end
        return d(M.Duration.Base) + #items * stagger
end

--------------------------------------------------------------------
-- Press feedback (buttons): scale down while held, restore on release.
-- Size is captured at event time so responsive reflow never restores a
-- stale size.
--------------------------------------------------------------------

local function scaledUDim2(size: UDim2, factor: number): UDim2
        return UDim2.new(
                size.X.Scale * factor,
                size.X.Offset * factor,
                size.Y.Scale * factor,
                size.Y.Offset * factor
        )
end

function Motion.Press(button: TextButton, scaleFactor: number?)
        local factor = scaleFactor or 0.97
        -- darken veil (created once)
        local overlay = button:FindFirstChild("MotionPress")
        if overlay == nil then
                overlay = Instance.new("Frame")
                overlay.Name = "MotionPress"
                overlay.Size = UDim2.new(1, 0, 1, 0)
                overlay.BackgroundTransparency = 1
                overlay.BackgroundColor3 = Color3.new(0, 0, 0)
                overlay.ZIndex = 5
                overlay.BorderSizePixel = 0
                overlay.Parent = button
        end
        local veil = overlay :: Frame
        local wired = button:GetAttribute("MotionPressWired")
        if wired == true then
                return
        end
        button:SetAttribute("MotionPressWired", true)
        button.MouseButton1Down:Connect(function()
                Motion.Play(button, { Size = scaledUDim2(button.Size, factor) }, nil, "Press")
                Motion.Play(veil, { BackgroundTransparency = 0.55 }, "Tick", "PressVeil")
        end)
        local function release()
                Motion.Play(button, { Size = button.Size }, "Tick", "PressRelease")
                Motion.Play(veil, { BackgroundTransparency = 1 }, "Fade", "PressVeilRelease")
        end
        button.MouseButton1Up:Connect(release)
        button.MouseButton1Click:Connect(release)
        button.SelectionLost:Connect(release)
end

--------------------------------------------------------------------
-- Attention pulse (carried banner, claimable badges, boss bar)
--------------------------------------------------------------------

function Motion.Pulse(frame: GuiObject, delta: number?)
        local base = frame.BackgroundTransparency
        local target = math.min(base + (delta or 0.3), 1)
        Motion.Play(frame, { BackgroundTransparency = target }, "Tick", "PulseUp")
        task.delay(d(M.Duration.Instant), function()
                if frame.Parent ~= nil then
                        Motion.Play(frame, { BackgroundTransparency = base }, "Fade", "PulseDown")
                end
        end)
end

--------------------------------------------------------------------
-- Shake (restrained, auto-restores; used for denial + big luck)
--------------------------------------------------------------------

function Motion.Shake(frame: GuiObject, intensityPixels: number?)
        local amp = intensityPixels or 4
        local base = frame.Position
        task.spawn(function()
                local offsets = { 1, -1, 0.5, -0.5, 0 }
                for _, mult in ipairs(offsets) do
                        if frame.Parent == nil then
                                return
                        end
                        Motion.Play(frame, {
                                Position = base + UDim2.new(0, amp * mult, 0, amp * mult * 0.6),
                        }, "Tick", "Shake")
                        task.wait(0.045)
                end
                if frame.Parent ~= nil then
                        Motion.Play(frame, { Position = base }, "Fade", "Shake")
                end
        end)
end

--------------------------------------------------------------------
-- Looping cycle (breathing highlights) — returns stop()
--------------------------------------------------------------------

function Motion.Cycle(instance: Instance, propsA: { [string]: any }, propsB: { [string]: any }, seconds: number, tag: string?): () -> ()
        local key = tag or "Cycle"
        cancelTrack(instance, key .. "A")
        cancelTrack(instance, key .. "B")
        local running = true
        local stopToken = { Stop = function() running = false end }
        keepTrack(instance, key .. "A", stopToken)
        task.spawn(function()
                local flip = false
                while running and instance.Parent ~= nil do
                        Motion.Play(instance, flip and propsB or propsA, "Smooth", key .. "A")
                        task.wait(d(seconds))
                        flip = not flip
                end
        end)
        return function()
                running = false
                cancelTrack(instance, key .. "A")
                cancelTrack(instance, key .. "B")
        end
end

--------------------------------------------------------------------
-- Panel enter/exit (the canonical open/close shape)
--
-- The panel's UIScale is ALSO the responsive scaler (mounted panels), so
-- every literal here is relative to Responsive.Scale(): the pop reads the
-- same at every viewport instead of flashing to desktop size on phones.
--------------------------------------------------------------------

function Motion.EnterPanel(panel: Frame)
        panel.Visible = true
        local scale = panel:FindFirstChildOfClass("UIScale")
        if scale ~= nil then
                local s = Responsive.Scale()
                local uiScale = scale :: UIScale
                uiScale.Scale = s * 0.94
                Motion.Play(scale :: Instance, { Scale = s }, "Pop", "PanelScale")
        end
end

function Motion.ExitPanel(panel: Frame, onDone: () -> ())
        local scale = panel:FindFirstChildOfClass("UIScale")
        if scale ~= nil then
                local s = Responsive.Scale()
                Motion.Play(scale :: Instance, { Scale = s * 0.97 }, "Exit", "PanelScaleExit")
        end
        task.delay(d(M.Duration.Quick), function()
                panel.Visible = false
                if scale ~= nil then
                        local uiScale = scale :: UIScale
                        uiScale.Scale = Responsive.Scale()
                end
                if onDone ~= nil then
                        onDone()
                end
        end)
end

return Motion
