--!strict
--[[
        WAVE HUNT — Util.lua
        Number formatting + instance helpers shared by server and client.
]]

local Util = {}

--------------------------------------------------------------------
-- Numbers
--------------------------------------------------------------------

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

-- Short number: 1234 -> "1,234"; 1500000 -> "1.5M"
function Util.Short(n: number): string
        if n < 1000 then
                return tostring(math.floor(n + 0.5))
        end
        local negative = n < 0
        n = math.abs(n)
        local tier = math.floor(math.log10(n) / 3)
        tier = math.min(tier, #SUFFIXES - 1)
        local scaled = n / (1000 ^ tier)
        local text: string
        if scaled >= 100 then
                text = string.format("%.0f", scaled)
        elseif scaled >= 10 then
                text = string.format("%.1f", scaled)
        else
                text = string.format("%.2f", scaled)
        end
        -- strip trailing zeros ONLY after a decimal point (100000 must NOT become 1K)
        if string.find(text, ".", 1, true) then
                text = string.gsub(text, "0+$", "")
                text = string.gsub(text, "%.$", "")
        end
        local prefix = ""
        if negative then
                prefix = "-"
        end
        return prefix .. text .. SUFFIXES[tier + 1]
end

-- 1234 -> "1,234" with separators (full display)
function Util.Comma(n: number): string
        local negative = n < 0
        n = math.floor(math.abs(n) + 0.5)
        local text = tostring(n)
        local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
        formatted = (formatted:gsub("^,", ""))
        local prefix = ""
        if negative then
                prefix = "-"
        end
        return prefix .. formatted
end

-- Chance (0..1) -> "1 in 2,000"
function Util.OneIn(p: number): string
        if p <= 0 then
                return "impossible"
        elseif p >= 1 then
                return "guaranteed"
        end
        return "1 in " .. Util.Comma(1 / p)
end

function Util.Clamp(v: number, minV: number, maxV: number): number
        return math.max(minV, math.min(maxV, v))
end

function Util.Lerp(a: number, b: number, t: number): number
        return a + (b - a) * t
end

-- chance_i(luck) = 1 - (1 - p)^luck (repeated-trial gacha formula)
function Util.LuckChance(p: number, luck: number): number
        if luck <= 1 then
                return p
        end
        return 1 - (1 - p) ^ luck
end

--------------------------------------------------------------------
-- Instances (the ONLY construction path in the game)
--------------------------------------------------------------------

export type MakeProps = {
        [any]: any,
}

-- Util.Make("Part", { Size = Vector3.new(1,1,1), Anchored = true, Parent = workspace })
function Util.Make(className: string, props: MakeProps?): Instance
        local inst = Instance.new(className)
        if props then
                for key: any, value: any in pairs(props) do
                        if key ~= "Parent" then
                                (inst :: any)[key] = value
                        end
                end
        end
        local parent = props and props.Parent
        if parent then
                inst.Parent = parent :: Instance
        end
        return inst
end

-- Weighted pick: entries with .Weight fields, or weights array + items array
function Util.WeightedPick(weights: { number }): number
        local total = 0
        for _, w in ipairs(weights) do
                total += w
        end
        local roll = math.random() * total
        local acc = 0
        for i, w in ipairs(weights) do
                acc += w
                if roll <= acc then
                        return i
                end
        end
        return #weights
end

function Util.RarityIndex(rarity: string): number
        if rarity == "Legendaire" then
                return 4
        elseif rarity == "Epique" then
                return 3
        elseif rarity == "Rare" then
                return 2
        end
        return 1
end

function Util.RarityColor(rarity: string): Color3
        if rarity == "Legendaire" then
                return Color3.fromRGB(255, 170, 40)
        elseif rarity == "Epique" then
                return Color3.fromRGB(180, 90, 220)
        elseif rarity == "Rare" then
                return Color3.fromRGB(80, 150, 255)
        end
        return Color3.fromRGB(190, 195, 200)
end

return Util
