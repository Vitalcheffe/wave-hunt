--!strict
-- WAVE HUNT — DesignTokens: single source of truth for every visual decision
-- on the client. Nothing else in the client may hardcode a color, a duration,
-- a radius or a text size. All panels/components are built from these tokens.
--
-- Identity (kept from the game's original direction, tightened):
--   charcoal glass surfaces, deep hunt green, brass gold accents, bright world.
-- Surfaces are dark panels over a bright low-poly world; text stays high-
-- contrast; one accent (brass) drives attention, rarity colors drive hierarchy.
--
-- Layers (DisplayOrder):
--   0 world-FX (crosshair) | 1 HUD | 2 panels+backdrop | 3 notifications |
--   4 critical alerts (alpha/wave/boot) | 5 boot splash

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local DesignTokens = {}

--------------------------------------------------------------------
-- Color
--------------------------------------------------------------------

local T = Config.Theme

-- Core palette (aliases around Config.Theme so the whole game stays in sync
-- with the server-side shared theme, plus client-only surface refinements)
DesignTokens.Color = {
        -- brand
        Primary = T.Primary,           -- deep hunt green
        PrimaryDark = T.PrimaryDark,
        PrimaryDeep = Color3.fromRGB(22, 56, 40),
        Accent = T.Accent,             -- brass gold
        AccentDark = T.AccentDark,
        AccentGlow = Color3.fromRGB(255, 224, 130),

        -- surfaces (charcoal glass hierarchy)
        Surface0 = Color3.fromRGB(18, 20, 22),   -- backdrop scrim
        Surface1 = Color3.fromRGB(28, 31, 34),    -- panel
        Surface2 = Color3.fromRGB(45, 48, 52),   -- card / control well
        Surface3 = Color3.fromRGB(62, 66, 70),   -- raised control
        Surface4 = Color3.fromRGB(84, 88, 93),   -- highest

        -- text
        Text = T.PanelText,
        TextMuted = T.MutedText,
        TextFaint = Color3.fromRGB(110, 116, 122),
        TextOnAccent = T.Background,

        -- semantic
        Success = T.Success,
        Danger = T.Danger,
        DangerDeep = Color3.fromRGB(150, 46, 34),
        Warning = Color3.fromRGB(255, 170, 40),
        Info = Color3.fromRGB(90, 150, 220),

        -- materials + rarity (visual identity of the collection game)
        Gold = T.MaterialGold,
        Silver = T.MaterialSilver,
        Ruby = T.MaterialRuby,
        Prism = T.MaterialPrism,

        -- event identity
        Wave = T.WaveWall,
        WaveFoam = T.WaveFoam,
        WaveWarning = T.WaveWarning,
        GoldenHour = Color3.fromRGB(255, 200, 60),
        Alpha = Color3.fromRGB(205, 49, 45),      -- crimson boss identity

        -- compat bridge (legacy names used by older client modules)
        Background = T.Background,
        PanelText = T.PanelText,
        MutedText = T.MutedText,
}

-- Rarity chain (Common -> Legendaire) used for codex cards, capture banners
DesignTokens.Rarity = {
        Common = Color3.fromRGB(178, 184, 190),
        Rare = Color3.fromRGB(80, 150, 255),
        Epique = Color3.fromRGB(180, 90, 220),
        Legendaire = Color3.fromRGB(255, 170, 40),
}
DesignTokens.RarityOrder = { "Common", "Rare", "Epique", "Legendaire" }

-- World-FX identity (crosshair, tracers, impact puffs): warm whites and
-- greys that read against the bright natural world, NOT against panels.
DesignTokens.FX = {
        Crosshair = Color3.fromRGB(255, 240, 220),   -- dot, lines, circle rest state
        CrosshairShadow = Color3.fromRGB(26, 28, 30), -- dark rim behind the reticle so
        -- it stays readable over bright terrain/sky (contrast contract)
        Tracer = Color3.fromRGB(255, 240, 220),       -- beam from the muzzle
        Hit = Color3.fromRGB(255, 240, 220),          -- hitmarker flash (non-alpha)
        Deny = Color3.fromRGB(201, 74, 56),           -- refused-shot hitmarker
        Puff = Color3.fromRGB(170, 168, 160),         -- impact puff particles
        DiceIvory = Color3.fromRGB(242, 237, 228),    -- 3D die body
        DiceInk = Color3.fromRGB(30, 27, 24),        -- die pips
        LuckBright = Color3.fromRGB(245, 247, 250),  -- LUCK tier < 10
        LuckHot = Color3.fromRGB(255, 140, 40),      -- LUCK tier 25-99
        LuckMyth = Color3.fromRGB(255, 62, 48),     -- LUCK tier >= 100
}

--------------------------------------------------------------------
-- Typography (Gotham family; sizes are MAX caps via TextScaled+
-- UITextSizeConstraint, so text never blows past the hierarchy on huge
-- viewports and never shrinks below the floor on phones)
--------------------------------------------------------------------

DesignTokens.Font = {
        Display = Enum.Font.GothamBlack,   -- hero numbers, panel titles, wordmark
        Title = Enum.Font.GothamBlack,     -- section headers
        Head = Enum.Font.GothamBold,       -- card titles, buttons, tabs
        Body = Enum.Font.Gotham,           -- descriptions, secondary lines
        Mono = Enum.Font.RobotoMono,      -- countdowns, values, codes
}

DesignTokens.Text = {
        Display = 40,   -- cash hero
        Title = 24,     -- panel title
        Head = 18,      -- card title / button
        Subhead = 15,   -- secondary line
        Body = 13,      -- body copy
        Caption = 11,   -- captions, chips
        Micro = 9,      -- dense HUD micro text
}

--------------------------------------------------------------------
-- Space / radius / stroke
--------------------------------------------------------------------

DesignTokens.Space = {
        XXS = 2,
        XS = 4,
        S = 8,
        M = 12,
        L = 16,
        XL = 24,
        XXL = 32,
}

-- Corner radius scale (px)
DesignTokens.Radius = {
        S = 4,    -- chips, dots
        M = 8,    -- buttons, cards
        L = 12,   -- panels
        XL = 18,  -- hero panels, capture banner
        Pill = 999,
}

DesignTokens.Stroke = {
        Hairline = 1,
        Standard = 1.5,
        Bold = 2.5,
        -- stroke color/transparency pairs by surface level
        Color = DesignTokens.Color.AccentDark,
        PanelTransparency = 0.35,
        CardTransparency = 0.45,
        ControlTransparency = 0.4,
}

DesignTokens.Shadow = {
        -- Roblox has no box-shadow; depth is expressed through surface levels +
        -- stroke transparency. Kept here so the intent is documented and tokens
        -- stay greppable.
        Depth0 = 0, -- flat card
        Depth1 = 1, -- raised control
        Depth2 = 2, -- panel above card
}

--------------------------------------------------------------------
-- Motion (durations in seconds + easing pairs). NOTHING may invent a
-- duration; every tween in the client references these.
--------------------------------------------------------------------

DesignTokens.Motion = {
        Duration = {
                Instant = 0.08,   -- press feedback, hover ticks
                Fast = 0.16,      -- chip flashes, count ticks
                Quick = 0.24,     -- toast slide, fill settle
                Base = 0.34,      -- panel enter/exit, card swaps
                Slow = 0.5,       -- hero reveals, banners
                Hero = 0.7,       -- capture celebration, boss banner
        },

        Ease = {
                Out = Enum.EasingStyle.Quad,        -- default arrival
                OutDir = Enum.EasingDirection.Out,
                Spring = Enum.EasingStyle.Back,      -- lively arrival (sparing)
                SpringDir = Enum.EasingDirection.Out,
                Smooth = Enum.EasingStyle.Quint,    -- premium panel motion
                SmoothDir = Enum.EasingDirection.Out,
                Exit = Enum.EasingStyle.Quad,
                ExitDir = Enum.EasingDirection.In,
        },

        -- spring-like overshoot amplitude for Back easing (kept subtle: this is a
        -- hunting game, not a toy)
        SpringBack = 1.2,

        -- stagger between items in a list reveal (seconds)
        Stagger = 0.035,
}

--------------------------------------------------------------------
-- Component metrics (px; consumed by UIComponents + responsive)
--------------------------------------------------------------------

-- Average glyph width per text role (px per char at the role's base size).
-- Used ONLY for auto-width chips/buttons where TextBounds is unavailable
-- (mock-safe); estimation is deliberately generous so text never clips.
DesignTokens.Text.CharWidth = {
        Display = 0.62,
        Title = 0.62,
        Head = 0.62,
        Subhead = 0.60,
        Body = 0.58,
        Caption = 0.56,
        Micro = 0.54,
}

-- Estimate the rendered pixel width of a string at a text role.
function DesignTokens.TextWidth(text: string, role: string): number
        local size = (DesignTokens.Text :: { [string]: any })[role] or 13
        local cw = (DesignTokens.Text.CharWidth :: { [string]: number })[role] or 0.58
        return #tostring(text) * size * cw
end

DesignTokens.Metrics = {
        HUD = {
                TopRightPanelWidth = 264,
                TopRightPanelHeight = 148,
                StatusWidth = 272,
                StatusHeight = 118,
        },
        Panel = {
                ShopWidth = 590,
                ShopHeight = 500,
                RanchWidth = 400,
                RanchHeight = 440,
                CodexWidth = 660,
                CodexHeight = 520,
                QuestWidth = 560,
                QuestHeight = 500,
                SettingsWidth = 430,
                SettingsHeight = 380,
                Header = 48,
                TabBar = 40,
                Footer = 46,
        },
        Card = {
                ShopHeight = 66,
                RanchHeight = 58,
                CodexHeight = 112,
                CodexWidth = 196,
                IconSlot = 44,
        },
        Button = {
                Standard = 112,
                Small = 84,
                TouchMin = 44,   -- minimum comfortable touch target (mobile)
        },
        Toast = {
                Width = 440,
                Height = 38,
                MaxVisible = 3,
        },
        Dock = {
                ButtonWidth = 168,
                ButtonHeight = 40,
                Gap = 6,
                ButtonHeightTouch = 46,
        },
        Weapon = {
                SlotWidth = 68,
                SlotHeight = 60,
                SlotWidthTouch = 74,
                SlotHeightTouch = 66,
        },
}

--------------------------------------------------------------------
-- Interaction states (one shared definition of "what a state looks like")
--------------------------------------------------------------------

DesignTokens.State = {
        -- background color multipliers per state are handled in code; these are
        -- the transparency ramps for idle/hover/pressed/disabled.
        HoverDelta = 0.0,   -- hover raises surface one level instead (see components)
        PressTransparency = -0.06, -- pressed = slightly darker (negative = darker via color math)
        DisabledTransparency = 0.55,
        FocusStrokeColor = Color3.fromRGB(255, 224, 130),
}

--------------------------------------------------------------------
-- Layers
--------------------------------------------------------------------

DesignTokens.Layer = {
        WorldFX = 0,
        HUD = 1,
        Panel = 2,
        Notifications = 3,
        Alerts = 4,
        Boot = 5,
        -- dice luck flash (DiceFXController): above every permanent layer,
        -- below the aiming elements so it never covers the crosshair
        DiceFlash = 10,
        -- aiming elements stay on top of everything (the player is always
        -- mid-shot): CrosshairFX reticle, hitmarkers and verdict tags
        Crosshair = 20,
}

--------------------------------------------------------------------
-- Accessibility: reduced motion switch (settings panel binds here)
--------------------------------------------------------------------

DesignTokens.ReducedMotion = false

-- Soft inverse for hover states: lighten a surface color without a second
-- palette entry (kept next to State so hover math lives with state tokens).
DesignTokens.State.HoverLift = 0.08

local function reduceMotion(enabled: boolean)
        DesignTokens.ReducedMotion = enabled
end
DesignTokens.SetReducedMotion = reduceMotion

return DesignTokens
