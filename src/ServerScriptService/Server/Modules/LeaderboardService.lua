--!strict
-- WAVE HUNT — LeaderboardService: TOP CASH + TOP RANGE boards at the plaza.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))

local LeaderboardService = {}

local Services: { [string]: any } = {}

local cashStore: OrderedDataStore? = nil
local rangeStore: OrderedDataStore? = nil

local ROWS = 10

local function buildBoard(title: string, position: Vector3, accent: Color3)
        local world = Services.MapService.GetWorld()
        local base = Util.Make("Part", {
                Name = "BoardBase" .. title,
                Size = Vector3.new(16, 1, 4),
                Color = Config.Theme.Stone,
                Material = Enum.Material.Concrete,
                Position = position,
                Anchored = true,
                Parent = world.Folder,
        })
        local monolith = Util.Make("Part", {
                Name = "Monolith" .. title,
                Size = Vector3.new(14, 2.5, 1.4),
                Color = Config.Theme.PrimaryDark,
                Material = Enum.Material.Slate,
                Position = position + Vector3.new(0, 2.2, 0),
                Anchored = true,
                Parent = world.Folder,
        })
        local goldTrim = Util.Make("Part", {
                Name = "Trim" .. title,
                Size = Vector3.new(14.4, 0.6, 1.8),
                Color = accent,
                Material = Enum.Material.Metal,
                Position = position + Vector3.new(0, 3.6, 0),
                Anchored = true,
                Parent = world.Folder,
        })
        local surface = Util.Make("SurfaceGui", {
                Face = Enum.NormalId.Front,
                CanvasSize = Vector2.new(640, 160),
                Parent = monolith,
        })
        local panel = Util.Make("Frame", {
                Name = "Panel",
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundColor3 = Config.Theme.Background,
                BackgroundTransparency = 0.1,
                Parent = surface,
        })
        Util.Make("TextLabel", {
                Name = "Title",
                Size = UDim2.new(1, 0, 0.22, 0),
                BackgroundTransparency = 1,
                Text = title,
                TextColor3 = accent,
                TextScaled = true,
                Font = Enum.Font.GothamBlack,
                Parent = panel,
        })
        local rowsFolder = Util.Make("Frame", {
                Name = "Rows",
                Size = UDim2.new(1, -12, 0.78, 0),
                Position = UDim2.new(0, 6, 0.22, 0),
                BackgroundTransparency = 1,
                Parent = panel,
        })
        local rows = {}
        for i = 1, ROWS do
                local rowTransparency = 1
                if i % 2 == 0 then
                        rowTransparency = 0.55
                end
                local row = Util.Make("TextLabel", {
                        Name = "Row" .. i,
                        Size = UDim2.new(1, 0, 1 / ROWS, -2),
                        Position = UDim2.new(0, 0, (i - 1) / ROWS, 0),
                        BackgroundTransparency = rowTransparency,
                        BackgroundColor3 = Color3.fromRGB(45, 48, 52),
                        Text = "",
                        TextColor3 = Config.Theme.PanelText,
                        TextScaled = true,
                        Font = Enum.Font.Gotham,
                        TextXAlignment = Enum.TextXAlignment.Left,
                        Parent = rowsFolder,
                })
                rows[i] = row
        end
        return rows
end

local cashRows: { TextLabel } = {}
local rangeRows: { TextLabel } = {}

-- pcall-wrapped, nil-safe OrderedDataStore write (keys are tostring(UserId))
local function writeStore(store: OrderedDataStore?, key: string, value: number)
        if not store then
                return
        end
        pcall(function()
                store:SetAsync(key, value)
        end)
end

local function updateBoard(store: OrderedDataStore?, rows: { TextLabel }, fmt)
        local ok, pages = pcall(function()
                if not store then
                        return nil
                end
                return store:GetSortedAsync(false, ROWS, 1, math.huge)
        end)
        if not ok then
                return
        end
        local top = {}
        if pages then
                top = pages:GetCurrentPage()
        end
        for i = 1, ROWS do
                local entry = top[i]
                local row = rows[i]
                if entry then
                        local userId = tonumber(entry.key)
                        local name = "?"
                        if userId then
                                local nameOk, fetched = pcall(function()
                                        return Players:GetNameFromUserIdAsync(userId)
                                end)
                                if nameOk then
                                        name = fetched
                                end
                        end
                        row.Text = string.format("%d. %s  -  %s", i, name, fmt(entry.value))
                else
                        row.Text = string.format("%d. ---", i)
                end
        end
end

function LeaderboardService.Init(services: { [string]: any })
        Services = services
        pcall(function()
                cashStore = DataStoreService:GetOrderedDataStore("WaveHuntCash_v1")
                rangeStore = DataStoreService:GetOrderedDataStore("WaveHuntRange_v1")
        end)
        local plazaLength = Config.Game.PlazaLength
        cashRows = buildBoard("TOP CASH", Vector3.new(-24, 0.5, -plazaLength + 6), Config.Theme.Accent)
        rangeRows = buildBoard("TOP RANGE", Vector3.new(24, 0.5, -plazaLength + 6), Config.Theme.AccentDark)
end

function LeaderboardService.Start()
        Players.PlayerRemoving:Connect(function(player)
                -- final board write for the leaving player (profile may be nulled any
                -- moment by DataManager's own handler, so snapshot the values first)
                local profile = Services.DataManager.GetProfile(player)
                if not profile then
                        return
                end
                local userId = tostring(player.UserId)
                local cash = math.floor(profile.Cash)
                local range = math.floor(profile.Range)
                task.spawn(function()
                        writeStore(cashStore, userId, cash)
                        writeStore(rangeStore, userId, range)
                end)
        end)
        task.spawn(function()
                while true do
                        task.wait(60)
                        -- write current players
                        for _, player in ipairs(Players:GetPlayers()) do
                                local profile = Services.DataManager.GetProfile(player)
                                if profile then
                                        writeStore(cashStore, tostring(player.UserId), math.floor(profile.Cash))
                                        writeStore(rangeStore, tostring(player.UserId), math.floor(profile.Range))
                                end
                        end
                        updateBoard(cashStore, cashRows, Util.Short)
                        updateBoard(rangeStore, rangeRows, Util.Short)
                end
        end)
end

return LeaderboardService
