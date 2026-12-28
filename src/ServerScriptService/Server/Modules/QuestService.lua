--!strict
-- WAVE HUNT — QuestService: daily quests, achievements, daily streak, tutorial.
--
-- The single server-side consumer of the EventHub gameplay bus. Producers
-- (WeaponService, CaptureService, WaveService, RanchService, RebirthService...)
-- fire "stat" / "ranch" events; this module turns them into:
--   - daily quests: DailyCount entries picked deterministically per UTC day
--     (same quests for every player, mulberry32 PRNG seeded by day index,
--     the global math.random state is never touched),
--   - achievements: live progress derived from profile.Stats (+ profile.Rebirths),
--   - daily streak: computed on join from the UTC day index,
--   - tutorial: 6-step state machine driven by real gameplay events.
--
-- Client contract: RE_QuestUpdated pushes (throttled 0.5s per player) and
-- RE_TutorialStep pushes, RF_ClaimReward handler (Quest / Achievement / Daily).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))
local EventHub = require(script.Parent:WaitForChild("EventHub"))

local QuestService = {}

local Services: { [string]: any } = {}

--------------------------------------------------------------------
-- Constants
--------------------------------------------------------------------

local QUEST_PUSH_INTERVAL = 0.5     -- max one RE_QuestUpdated push / 0.5s / player
local PROFILE_WAIT_TIMEOUT = 20     -- seconds to wait for DataManager to load a profile
local DAY_WATCHDOG_INTERVAL = 20    -- midnight rollover check cadence
local TUTORIAL_STEPS_COUNT = #Config.Tutorial.Steps

-- Max-type stat keys (same set as DataManager): progress tracks the VALUE,
-- additive keys track the DELTA. Never mix them or quests double-count.
local MAX_TYPE_KEYS: { [string]: boolean } = {
        BestLuck = true,
        RangeReached = true,
        SpeciesSeen = true,
}

-- Tutorial steps driven by a stat key (step 3 = ranch claim event, step 6 = auto).
local TUTORIAL_STEP_STAT: { [number]: string } = {
        [1] = "Kills",
        [2] = "Grabs",
        [4] = "Delivers",
        [5] = "WaveSurvived",
}

--------------------------------------------------------------------
-- Per-player internal state (keyed by UserId, cleaned on PlayerRemoving)
--------------------------------------------------------------------

local poolById: { [string]: any } = {}
local achievementById: { [string]: any } = {}

local lastPushStamp: { [number]: number } = {}
local pushDirty: { [number]: boolean } = {}
local pushScheduled: { [number]: boolean } = {}

-- Achievements already known complete this session: avoids redundant pushes.
local achievementCompleteSeen: { [number]: { [string]: boolean } } = {}

-- Token incremented per tutorial timer start: stale timers abort themselves.
local tutorialTimerSeq: { [number]: number } = {}

local questRemote: any = nil
local tutorialRemote: any = nil

--------------------------------------------------------------------
-- Deterministic PRNG (mulberry32) — daily quest draw only.
-- Bit-exact 32-bit arithmetic: same seed -> same sequence on every server.
--------------------------------------------------------------------

local function mul32(a: number, b: number): number
        local al = bit32.band(a, 65535)
        local ah = bit32.rshift(a, 16)
        local bl = bit32.band(b, 65535)
        local bh = bit32.rshift(b, 16)
        local mid = bit32.band(ah * bl + al * bh, 65535)
        local low = al * bl
        return (mid * 65536 + low) % 4294967296
end

local function mulberry32(seed: number): () -> number
        local state: number = math.floor(seed) % 4294967296
        return function(): number
                state = (state + 1831565813) % 4294967296
                local t = bit32.bxor(state, bit32.rshift(state, 15))
                t = mul32(t, bit32.bor(1, state))
                local mixed = mul32(bit32.bxor(t, bit32.rshift(t, 7)), bit32.bor(61, t))
                t = bit32.bxor((t + mixed) % 4294967296, t)
                return bit32.bxor(t, bit32.rshift(t, 14)) / 4294967296
        end
end

--------------------------------------------------------------------
-- UTC day helpers
--------------------------------------------------------------------

local function todayIndex(): number
        return math.floor(os.time() / 86400)
end

local function isoDateForDay(dayIndex: number): string
        local stamp = os.date("!%Y-%m-%d", dayIndex * 86400)
        if type(stamp) == "string" then
                return stamp
        end
        return "1970-01-01"
end

--------------------------------------------------------------------
-- Daily quests (deterministic draw, per-day entries)
--------------------------------------------------------------------

-- Partial Fisher-Yates over pool indices, seeded by the UTC day index.
local function pickDailyQuestIds(dayIndex: number): { string }
        local rng = mulberry32(dayIndex)
        local indices: { number } = {}
        for i = 1, #Config.Quests.Pool do
                indices[i] = i
        end
        local count = math.max(0, math.min(Config.Quests.DailyCount, #indices))
        for i = 1, count do
                local span = #indices - i + 1
                local j = i + math.floor(rng() * span)
                if j > #indices then
                        j = #indices
                end
                local tmp = indices[i]
                indices[i] = indices[j]
                indices[j] = tmp
        end
        local ids: { string } = {}
        for i = 1, count do
                local def = Config.Quests.Pool[indices[i]]
                if def then
                        table.insert(ids, def.Id)
                end
        end
        return ids
end

-- Rebuilds profile.Quests.Entries when the UTC day changed (or never built).
-- Returns true when a reset happened (callers treat that as a client-visible change).
local function refreshDailyQuests(profile: { [string]: any }): boolean
        local dayIndex = todayIndex()
        local iso = isoDateForDay(dayIndex)
        if profile.Quests.Date == iso and type(profile.Quests.Entries) == "table" then
                local expected = math.max(0, math.min(Config.Quests.DailyCount, #Config.Quests.Pool))
                if #(profile.Quests.Entries :: { any }) == expected then
                        return false
                end
        end
        local ids = pickDailyQuestIds(dayIndex)
        local entries: { [number]: any } = {}
        for _, id in ipairs(ids) do
                table.insert(entries, { Id = id, Progress = 0, Claimed = false })
        end
        profile.Quests.Date = iso
        profile.Quests.Entries = entries
        return true
end

--------------------------------------------------------------------
-- Achievements (live progress, lifetime scope)
--------------------------------------------------------------------

-- Type "Rebirths" reads profile.Rebirths, every other type reads profile.Stats.
local function lifetimeProgress(profile: { [string]: any }, statType: string): number
        if statType == "Rebirths" then
                local rebirths = profile.Rebirths
                if type(rebirths) == "number" then
                        return math.max(0, math.floor(rebirths))
                end
                return 0
        end
        local stats = profile.Stats
        local value = stats[statType]
        if type(value) == "number" then
                return math.max(0, math.floor(value))
        end
        return 0
end

--------------------------------------------------------------------
-- Rewards (grants + human-readable FR text for notifications)
--------------------------------------------------------------------

local function rewardText(reward: any): string
        local parts: { string } = {}
        if type(reward) == "table" then
                local cash = reward.Cash
                if type(cash) == "number" and cash > 0 then
                        table.insert(parts, "+" .. Util.Short(cash) .. " $")
                end
                local potionMinutes = reward.LuckPotion
                if type(potionMinutes) == "number" and potionMinutes > 0 then
                        table.insert(parts, "Potion Chance " .. tostring(math.floor(potionMinutes)) .. " min")
                end
                local tutorialMinutes = reward.LuckPotionMinutes
                if type(tutorialMinutes) == "number" and tutorialMinutes > 0 then
                        table.insert(parts, "Potion Chance " .. tostring(math.floor(tutorialMinutes)) .. " min")
                end
        end
        return table.concat(parts, " + ")
end

-- Cash -> leaderstats-backed AddCash; potion minutes -> profile.LuckPotionUntil
-- (os.clock() base, same clock MonetizationService uses).
local function grantReward(player: Player, profile: { [string]: any }, reward: any)
        if type(reward) ~= "table" then
                return
        end
        local cash = reward.Cash
        if type(cash) == "number" and cash > 0 then
                Services.DataManager.AddCash(player, cash)
        end
        local minutes = reward.LuckPotion
        if type(minutes) ~= "number" or minutes <= 0 then
                minutes = reward.LuckPotionMinutes
        end
        if type(minutes) == "number" and minutes > 0 then
                profile.LuckPotionUntil = os.clock() + minutes * 60
        end
end

--------------------------------------------------------------------
-- RE_QuestUpdated payload + throttled push (stamp + dirty-buffer flush)
--------------------------------------------------------------------

local function buildQuestPayload(profile: { [string]: any }): { [string]: any }
        refreshDailyQuests(profile)
        local questList: { [number]: any } = {}
        for _, entry in ipairs(profile.Quests.Entries) do
                local def = poolById[entry.Id]
                if def then
                        table.insert(questList, {
                                Id = entry.Id,
                                Desc = def.Desc,
                                Type = def.Type,
                                Goal = def.Goal,
                                Progress = math.min(entry.Progress, def.Goal),
                                Complete = entry.Progress >= def.Goal,
                                Claimed = entry.Claimed == true,
                                Reward = def.Reward,
                        })
                end
        end
        local achievementList: { [number]: any } = {}
        for _, def in ipairs(Config.Quests.Achievements) do
                local claimed = false
                local ach = profile.Achievements[def.Id]
                if ach and ach.Claimed == true then
                        claimed = true
                end
                local raw = lifetimeProgress(profile, def.Type)
                table.insert(achievementList, {
                        Id = def.Id,
                        Name = def.Name,
                        Type = def.Type,
                        Goal = def.Goal,
                        Progress = math.min(raw, def.Goal),
                        Complete = raw >= def.Goal,
                        Claimed = claimed,
                        Reward = def.Reward,
                })
        end
        local streak = profile.Streak
        local streakCount = streak.Count
        if type(streakCount) ~= "number" then
                streakCount = 0
        end
        local capped = math.min(streakCount + 1, Config.Retention.StreakCap)
        if capped < 1 then
                capped = 1
        end
        local nextReward = Config.Retention.StreakBase * (Config.Retention.StreakGrowth ^ (capped - 1))
        return {
                Date = isoDateForDay(todayIndex()),
                Quests = questList,
                Achievements = achievementList,
                Streak = {
                        Count = streakCount,
                        ClaimedToday = streak.ClaimedToday == true,
                        NextReward = nextReward,
                },
        }
end

local function pushQuestPayload(player: Player)
        local profile = Services.DataManager.GetProfile(player)
        if not profile or not questRemote then
                return
        end
        local payload = buildQuestPayload(profile)
        pcall(function()
                questRemote:FireClient(player, payload)
        end)
end

-- At most one RE_QuestUpdated per 0.5s per player: immediate push when the
-- window is free, otherwise mark dirty and schedule one flush at window end.
local function requestQuestPush(player: Player)
        local uid = player.UserId
        local now = os.clock()
        local last = lastPushStamp[uid] or 0
        if now - last >= QUEST_PUSH_INTERVAL then
                lastPushStamp[uid] = now
                pushDirty[uid] = nil
                pushQuestPayload(player)
                return
        end
        pushDirty[uid] = true
        if pushScheduled[uid] then
                return
        end
        pushScheduled[uid] = true
        local waitDuration = QUEST_PUSH_INTERVAL - (now - last) + 0.01
        task.delay(waitDuration, function()
                pushScheduled[uid] = nil
                if not pushDirty[uid] then
                        return
                end
                pushDirty[uid] = nil
                local player2 = Players:GetPlayerByUserId(uid)
                if player2 then
                        lastPushStamp[uid] = os.clock()
                        pushQuestPayload(player2)
                end
        end)
end

--------------------------------------------------------------------
-- Tutorial: RE_TutorialStep pushes, timer, completion
--------------------------------------------------------------------

local function sendTutorialStep(player: Player, index: number, done: boolean)
        local payload: { [string]: any } = { Index = index, StepId = "", Title = "", Desc = "", Done = done }
        if not done then
                local def = Config.Tutorial.Steps[index]
                if def then
                        payload.StepId = def.Id
                        payload.Title = def.Title
                        payload.Desc = def.Desc
                end
        end
        if not tutorialRemote then
                return
        end
        pcall(function()
                tutorialRemote:FireClient(player, payload)
        end)
end

local function startTutorialTimer(player: Player)
        local uid = player.UserId
        local seq = (tutorialTimerSeq[uid] or 0) + 1
        tutorialTimerSeq[uid] = seq
        task.delay(Config.Tutorial.FinalStepSeconds, function()
                if tutorialTimerSeq[uid] ~= seq then
                        return
                end
                local profile = Services.DataManager.GetProfile(player)
                if not profile or profile.Tutorial.Done then
                        return
                end
                QuestService.CompleteTutorial(player, profile)
        end)
end

function QuestService.CompleteTutorial(player: Player, profile: { [string]: any })
        if profile.Tutorial.Done then
                return
        end
        profile.Tutorial.Done = true
        profile.Tutorial.Step = 0
        grantReward(player, profile, Config.Tutorial.Reward)
        local text = rewardText(Config.Tutorial.Reward)
        local message = "Tutoriel termine !"
        if text ~= "" then
                message = message .. " " .. text
        end
        Services.RemoteService.Notify(player, message, "success")
        sendTutorialStep(player, 0, true)
end

-- Shared reward application (used by BestiaryService milestones): same
-- semantics as quest/achievement/streak rewards (Cash + LuckPotion).
function QuestService.GrantReward(player: Player, reward: any)
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        grantReward(player, profile, reward)
        requestQuestPush(player)
end

-- Sends a step, then settles pre-satisfied states: the auto-reclaim in
-- Main.server.lua can fire the ranch claim BEFORE the player reaches step 3,
-- so a player who already owns a ranch skips it immediately.
local function enterTutorialStep(player: Player, profile: { [string]: any }, step: number)
        if profile.Tutorial.Done then
                return
        end
        if step > TUTORIAL_STEPS_COUNT then
                QuestService.CompleteTutorial(player, profile)
                return
        end
        profile.Tutorial.Step = step
        sendTutorialStep(player, step, false)
        if step == TUTORIAL_STEPS_COUNT then
                startTutorialTimer(player)
                return
        end
        if step == 3 and Services.MapService.GetRanchFor(player) ~= nil then
                enterTutorialStep(player, profile, step + 1)
        end
end

local function advanceTutorial(player: Player, profile: { [string]: any })
        enterTutorialStep(player, profile, profile.Tutorial.Step + 1)
end

--------------------------------------------------------------------
-- Join pipeline: quests refresh, streak, tutorial fast-forward, initial push
--------------------------------------------------------------------

local function updateStreakOnJoin(profile: { [string]: any }): boolean
        local dayIndex = todayIndex()
        local streak = profile.Streak
        if streak.LastDay == dayIndex then
                return false
        end
        if streak.LastDay == dayIndex - 1 then
                streak.Count += 1
        else
                streak.Count = 1
        end
        streak.LastDay = dayIndex
        streak.ClaimedToday = false
        return true
end

-- Stats can prove the first steps are already done (returning player, or a
-- profile saved mid-tutorial): fast-forward to the first unrealized step.
-- The persisted step is never regressed. All realized -> tutorial done.
local function tutorialStepSatisfied(profile: { [string]: any }, player: Player, index: number): boolean
        local stats = profile.Stats
        if index == 1 then
                return type(stats.Kills) == "number" and stats.Kills >= 1
        elseif index == 2 then
                return type(stats.Grabs) == "number" and stats.Grabs >= 1
        elseif index == 3 then
                return Services.MapService.GetRanchFor(player) ~= nil
        elseif index == 4 then
                return type(stats.Delivers) == "number" and stats.Delivers >= 1
        elseif index == 5 then
                return type(stats.WaveSurvived) == "number" and stats.WaveSurvived >= 1
        end
        return false
end

local function handleTutorialOnJoin(player: Player, profile: { [string]: any })
        local tutorial = profile.Tutorial
        if tutorial.Done then
                return
        end
        local persisted = tutorial.Step
        if type(persisted) == "number" and persisted >= TUTORIAL_STEPS_COUNT then
                -- was already waiting on the final auto step: resume it, the
                -- completion (and its reward) still has to happen
                enterTutorialStep(player, profile, TUTORIAL_STEPS_COUNT)
                return
        end
        local firstUnsatisfied = 0
        for index = 1, TUTORIAL_STEPS_COUNT - 1 do
                if not tutorialStepSatisfied(profile, player, index) then
                        firstUnsatisfied = index
                        break
                end
        end
        if firstUnsatisfied == 0 then
                tutorial.Done = true
                tutorial.Step = 0
                sendTutorialStep(player, 0, true)
                return
        end
        local target = firstUnsatisfied
        if type(persisted) == "number" and persisted > target then
                target = math.floor(persisted)
        end
        enterTutorialStep(player, profile, target)
end

local function initAchievementSeenCache(profile: { [string]: any }): { [string]: boolean }
        local seen: { [string]: boolean } = {}
        for _, def in ipairs(Config.Quests.Achievements) do
                if lifetimeProgress(profile, def.Type) >= def.Goal then
                        seen[def.Id] = true
                end
        end
        return seen
end

local function handleJoin(player: Player, profile: { [string]: any })
        refreshDailyQuests(profile)
        updateStreakOnJoin(profile)
        achievementCompleteSeen[player.UserId] = initAchievementSeenCache(profile)
        handleTutorialOnJoin(player, profile)
        requestQuestPush(player)
end

-- DataManager.Load runs from Main's own PlayerAdded handler, which may fire
-- after ours: poll briefly until the profile exists, then run join logic.
local function scheduleJoin(player: Player)
        task.spawn(function()
                local deadline = os.clock() + PROFILE_WAIT_TIMEOUT
                while os.clock() < deadline do
                        local profile = Services.DataManager.GetProfile(player)
                        if profile then
                                handleJoin(player, profile)
                                return
                        end
                        if not player.Parent then
                                return
                        end
                        task.wait(0.25)
                end
        end)
end

--------------------------------------------------------------------
-- EventHub listeners
--------------------------------------------------------------------

local function onStatTutorial(player: Player, profile: { [string]: any }, key: string)
        local tutorial = profile.Tutorial
        if tutorial.Done then
                return
        end
        local step = tutorial.Step
        if type(step) ~= "number" then
                return
        end
        step = math.floor(step)
        local expected = TUTORIAL_STEP_STAT[step]
        if expected and expected == key then
                advanceTutorial(player, profile)
        end
end

local function onStatEvent(player: Player, payload: { [string]: any })
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        local key = payload.Key
        if type(key) ~= "string" then
                return
        end
        local changed = false
        if refreshDailyQuests(profile) then
                changed = true
        end
        -- Daily quest entries: max-type keys track payload.Value, additive keys
        -- accumulate payload.Delta (the hub only fires when values increase).
        for _, entry in ipairs(profile.Quests.Entries) do
                local def = poolById[entry.Id]
                if def and def.Type == key and not entry.Claimed then
                        local before = entry.Progress
                        if MAX_TYPE_KEYS[def.Type] then
                                local value = payload.Value
                                if type(value) == "number" then
                                        entry.Progress = math.min(def.Goal, math.max(entry.Progress, value))
                                end
                        else
                                local delta = payload.Delta
                                if type(delta) == "number" and delta > 0 then
                                        entry.Progress = math.min(def.Goal, entry.Progress + delta)
                                end
                        end
                        if entry.Progress ~= before then
                                changed = true
                        end
                end
        end
        -- Achievements are live-derived: only a first completion is "news".
        local seen = achievementCompleteSeen[player.UserId]
        if not seen then
                seen = {}
                achievementCompleteSeen[player.UserId] = seen
        end
        for _, def in ipairs(Config.Quests.Achievements) do
                if def.Type == key and not seen[def.Id] then
                        if lifetimeProgress(profile, def.Type) >= def.Goal then
                                seen[def.Id] = true
                                changed = true
                        end
                end
        end
        onStatTutorial(player, profile, key)
        if changed then
                requestQuestPush(player)
        end
end

local function onRanchEvent(player: Player, payload: { [string]: any })
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return
        end
        local tutorial = profile.Tutorial
        if tutorial.Done then
                return
        end
        if payload.Event == "Claimed" and tutorial.Step == 3 then
                advanceTutorial(player, profile)
        end
end

--------------------------------------------------------------------
-- RF_ClaimReward: Quest / Achievement / Daily
--------------------------------------------------------------------

local function claimQuest(player: Player, profile: { [string]: any }, id: any): { [string]: any }
        if type(id) ~= "string" then
                return { Ok = false, Err = "UNKNOWN" }
        end
        refreshDailyQuests(profile)
        local def = poolById[id]
        if not def then
                return { Ok = false, Err = "UNKNOWN" }
        end
        local entry: any = nil
        for _, candidate in ipairs(profile.Quests.Entries) do
                if candidate.Id == id then
                        entry = candidate
                        break
                end
        end
        if not entry then
                return { Ok = false, Err = "UNKNOWN" }
        end
        if entry.Claimed then
                return { Ok = false, Err = "ALREADY" }
        end
        if entry.Progress < def.Goal then
                return { Ok = false, Err = "NOT_COMPLETE" }
        end
        entry.Claimed = true
        grantReward(player, profile, def.Reward)
        Services.RemoteService.Notify(player, "Quete terminee : " .. def.Desc .. " (" .. rewardText(def.Reward) .. ")", "success")
        requestQuestPush(player)
        return { Ok = true, Reward = def.Reward }
end

local function claimAchievement(player: Player, profile: { [string]: any }, id: any): { [string]: any }
        if type(id) ~= "string" then
                return { Ok = false, Err = "UNKNOWN" }
        end
        local def = achievementById[id]
        if not def then
                return { Ok = false, Err = "UNKNOWN" }
        end
        local ach = profile.Achievements[id]
        if ach and ach.Claimed then
                return { Ok = false, Err = "ALREADY" }
        end
        if lifetimeProgress(profile, def.Type) < def.Goal then
                return { Ok = false, Err = "NOT_COMPLETE" }
        end
        profile.Achievements[id] = { Claimed = true }
        local seen = achievementCompleteSeen[player.UserId]
        if seen then
                seen[id] = true
        end
        grantReward(player, profile, def.Reward)
        Services.RemoteService.Notify(player, "Succes debloque : " .. def.Name .. " (" .. rewardText(def.Reward) .. ")", "success")
        requestQuestPush(player)
        return { Ok = true, Reward = def.Reward }
end

local function claimDaily(player: Player, profile: { [string]: any }): { [string]: any }
        local streak = profile.Streak
        if streak.ClaimedToday then
                return { Ok = false, Err = "ALREADY" }
        end
        streak.ClaimedToday = true
        local count = streak.Count
        if type(count) ~= "number" or count < 1 then
                count = 1
        end
        local capped = math.min(count, Config.Retention.StreakCap)
        local cash = math.floor(Config.Retention.StreakBase * (Config.Retention.StreakGrowth ^ (capped - 1)))
        local reward: { [string]: any } = { Cash = cash }
        if count >= Config.Retention.StreakPotionAt then
                reward.LuckPotion = Config.Retention.StreakPotionMinutes
        end
        grantReward(player, profile, reward)
        Services.RemoteService.Notify(player, "Bonus quotidien (jour " .. tostring(capped) .. "/" .. tostring(Config.Retention.StreakCap) .. ") : " .. rewardText(reward), "success")
        requestQuestPush(player)
        return { Ok = true, Reward = reward }
end

local function onClaimReward(player: Player, kind: any, id: any): { [string]: any }
        local profile = Services.DataManager.GetProfile(player)
        if not profile then
                return { Ok = false, Err = "NO_PROFILE" }
        end
        if kind == "Quest" then
                return claimQuest(player, profile, id)
        elseif kind == "Achievement" then
                return claimAchievement(player, profile, id)
        elseif kind == "Daily" then
                return claimDaily(player, profile)
        end
        return { Ok = false, Err = "UNKNOWN" }
end

--------------------------------------------------------------------
-- Cleanup / day rollover watchdog
--------------------------------------------------------------------

local function onPlayerRemoving(player: Player)
        local uid = player.UserId
        lastPushStamp[uid] = nil
        pushDirty[uid] = nil
        pushScheduled[uid] = nil
        achievementCompleteSeen[uid] = nil
        tutorialTimerSeq[uid] = nil -- invalidates any pending tutorial timer
end

-- Mid-session midnight: quests reset lazily on the next stat event, claim or
-- push. This loop makes the rollover visible to clients within ~20s.
local function runDayWatchdog()
        while true do
                task.wait(DAY_WATCHDOG_INTERVAL)
                for _, player in ipairs(Players:GetPlayers()) do
                        local profile = Services.DataManager.GetProfile(player)
                        if profile and refreshDailyQuests(profile) then
                                requestQuestPush(player)
                        end
                end
        end
end

--------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------

function QuestService.Init(services: { [string]: any })
        Services = services
        for _, def in ipairs(Config.Quests.Pool) do
                poolById[def.Id] = def
        end
        for _, def in ipairs(Config.Quests.Achievements) do
                achievementById[def.Id] = def
        end
        questRemote = Services.RemoteService.Get(Config.Remotes.RE_QuestUpdated)
        tutorialRemote = Services.RemoteService.Get(Config.Remotes.RE_TutorialStep)
        local claimRemote: any = Services.RemoteService.Function(Config.Remotes.RF_ClaimReward)
        if claimRemote then
                claimRemote.OnServerInvoke = onClaimReward
        end
        EventHub.On("stat", onStatEvent)
        EventHub.On("ranch", onRanchEvent)
        Players.PlayerAdded:Connect(function(player: Player)
                scheduleJoin(player)
        end)
        Players.PlayerRemoving:Connect(onPlayerRemoving)
end

function QuestService.Start()
        for _, player in ipairs(Players:GetPlayers()) do
                scheduleJoin(player)
        end
        task.spawn(runDayWatchdog)
end

return QuestService
