-- WAVE HUNT — headless Roblox environment mock (tools/harness/roblox_mock.luau)
-- Pure-Luau simulation of the Roblox API subset used by the server code:
-- DataModel tree, Signals, simulated task scheduler (task.spawn/wait/delay),
-- RunService.Heartbeat pumping, in-memory DataStores, Players, Marketplace,
-- TweenService (instant application), and the datatypes (Color3, Vector3,
-- CFrame position-only, Enum, UDim2, sequences).
--
-- The game modules themselves run UNMODIFIED; only this file is fake.
-- Limitations (accepted for logic testing): CFrame rotation is identity,
-- workspace:Raycast always returns nil (line-of-sight passes), visuals are
-- plain tables, physics does not exist (positions change only via code).

local Mock = {}

-- the CLI sandbox has no `warn` global; game code (SecurityService.flag)
-- uses it on every intervention
Mock.warn = function(...)
        local parts = {}
        for i = 1, select("#", ...) do
                parts[i] = tostring(select(i, ...))
        end
        print("[warn] " .. table.concat(parts, " "))
end

----------------------------------------------------------------------
-- simulated clock
----------------------------------------------------------------------

local simTime = 0.0

Mock.simTime = function()
        return simTime
end

----------------------------------------------------------------------
-- errors observed inside signals (harness asserts none happened)
----------------------------------------------------------------------

local runtimeErrors: { string } = {}
Mock.runtimeErrors = runtimeErrors

-- client-bound remote traffic captured by the harness (declared early:
-- methods.FireClient below closes over these as upvalues)
local clientLog: { string } = {}
local lastClientPayloads: { [string]: any } = {}

local function noteError(where: string, err: any)
        table.insert(runtimeErrors, tostring(where) .. ": " .. tostring(err))
end

----------------------------------------------------------------------
-- Signal
----------------------------------------------------------------------

local Signal = {}
Signal.__index = Signal

function Signal.new(name: string): any
        return setmetatable({ _name = name, _handlers = {} }, Signal)
end

function Signal:Connect(fn: any): any
        local conn = { _connected = true, _fn = fn }
        table.insert(self._handlers, conn)
        local handlers = self._handlers
        local function disconnect()
                conn._connected = false
        end
        return setmetatable(conn, { __index = { Disconnect = disconnect } })
end

function Signal:Once(fn: any): any
        local signal = self
        local conn = self:Connect(function(...: any)
                conn.Disconnect()
                fn(...)
        end)
        return conn
end

-- yielding Wait: parks the running coroutine, resumed on next Fire.
-- The waiter entry removes itself when woken: one Wait() = exactly one
-- resume per Fire (otherwise Heartbeat waiters pile up unboundedly).
function Signal:Wait(): ...any
        local co = coroutine.running()
        local entry = { _connected = true, _waiter = co }
        table.insert(self._handlers, entry)
        local args = coroutine.yield()
        local handlers = self._handlers
        for i, h in ipairs(handlers) do
                if h == entry then
                        table.remove(handlers, i)
                        break
                end
        end
        -- Fire may resume with single non-table args (Heartbeat fires with dt)
        if type(args) == "table" then
                return table.unpack(args)
        end
        return args
end

function Signal:Fire(...: any)
        local args = { ... }
        local snapshot = {}
        for i = 1, #self._handlers do
                snapshot[i] = self._handlers[i]
        end
        for _, h in ipairs(snapshot) do
                if not h._connected then
                        continue
                end
                if h._waiter then
                        local ok, err2 = coroutine.resume(h._waiter, table.unpack(args))
                        if not ok then
                                noteError("signal-waiter " .. self._name, err2)
                        end
                else
                        -- handler runs as its own coroutine: an error or a task.wait
                        -- inside it never breaks the firing loop
                        local co = coroutine.create(h._fn)
                        local ok, err = coroutine.resume(co, table.unpack(args))
                        if not ok then
                                noteError("signal " .. self._name, err)
                                coroutine.close(co)
                        end
                end
        end
end

Mock.Signal = Signal

----------------------------------------------------------------------
-- scheduler: task.* + Heartbeat pumping
----------------------------------------------------------------------

local waiters: { { co: thread, wakeAt: number } } = {}
local delayed: { { at: number, fn: any, args: { any } } } = {}

local taskApi = {}

function taskApi.spawn(fn: any, ...: any)
        local args = { ... }
        local co = coroutine.create(function()
                return fn(table.unpack(args))
        end)
        local ok, err = coroutine.resume(co)
        if not ok then
                noteError("task.spawn", err)
                coroutine.close(co)
        end
        return co
end

function taskApi.wait(seconds: number?): (number, number)
        local t = seconds or 0.03
        local co = coroutine.running()
        local startedAt = simTime
        table.insert(waiters, { co = co, wakeAt = simTime + t })
        coroutine.yield()
        local elapsed = simTime - startedAt
        return elapsed, simTime
end

function taskApi.delay(seconds: number, fn: any, ...: any)
        table.insert(delayed, { at = simTime + seconds, fn = fn, args = { ... } })
end

function taskApi.defer(fn: any, ...: any)
        -- harness approximation: run next-heartbeat semantics via short delay
        table.insert(delayed, { at = simTime + 0.001, fn = fn, args = { ... } })
end

Mock.task = taskApi

local Heartbeat = Signal.new("Heartbeat")

-- advances simulated time by dt seconds in fixed steps, pumps the game loop
function Mock.run(seconds: number, step: number?)
        local dt = step or 1 / 30
        local remaining = seconds
        while remaining > 0 do
                local tick = math.min(dt, remaining)
                remaining -= tick
                simTime += tick

                -- 1) delayed callbacks due
                local due = {}
                local kept = {}
                for _, entry in ipairs(delayed) do
                        if entry.at <= simTime then
                                table.insert(due, entry)
                        else
                                table.insert(kept, entry)
                        end
                end
                delayed = kept
                for _, entry in ipairs(due) do
                        taskApi.spawn(entry.fn, table.unpack(entry.args))
                end

                -- 2) Heartbeat (movement, waves, security stepping)
                Heartbeat:Fire(tick)

                -- 3) wake parked waiters (may yield again -> stays parked)
                local still = {}
                for _, w in ipairs(waiters) do
                        if w.wakeAt <= simTime then
                                local ok, err = coroutine.resume(w.co)
                                if not ok then
                                        noteError("waiter-resume", err)
                                        coroutine.close(w.co)
                                end
                        else
                                table.insert(still, w)
                        end
                end
                waiters = still
        end
end

Mock.Heartbeat = Heartbeat

----------------------------------------------------------------------
-- datatypes
----------------------------------------------------------------------

local Color3mt = {}
Color3mt.__index = Color3mt

local function color3(r: number, g: number, b: number): any
        return setmetatable({ r = r, g = g, b = b }, Color3mt)
end

function Color3mt:Lerp(other: any, alpha: number)
        return color3(
                self.r + (other.r - self.r) * alpha,
                self.g + (other.g - self.g) * alpha,
                self.b + (other.b - self.b) * alpha
        )
end
Color3mt.__tostring = function(c)
        return string.format("%.3f,%.3f,%.3f", c.r, c.g, c.b)
end

local Color3Api = {}
function Color3Api.new(r: number?, g: number?, b: number?)
        return color3(r or 0, g or 0, b or 0)
end
function Color3Api.fromRGB(r: number, g: number, b: number)
        return color3(r / 255, g / 255, b / 255)
end
function Color3Api.fromHSV(h: number, s: number, v: number)
        local c = v * s
        local x = c * (1 - math.abs((h * 6) % 2 - 1))
        local m = v - c
        local r, g, b
        local sector = math.floor(h * 6) % 6
        if sector == 0 then
                r, g, b = c, x, 0
        elseif sector == 1 then
                r, g, b = x, c, 0
        elseif sector == 2 then
                r, g, b = 0, c, x
        elseif sector == 3 then
                r, g, b = 0, x, c
        elseif sector == 4 then
                r, g, b = x, 0, c
        else
                r, g, b = c, 0, x
        end
        return color3(r + m, g + m, b + m)
end

Mock.Color3 = Color3Api

-- Vector3 ---------------------------------------------------------------

local Vector3mt = {}
-- forward declaration: Vector3mt.__index below closes over Vector3Api, which
-- is only assigned after the metatable — without this, .Unit on any vector
-- throws "attempt to index nil with 'new'" and kills the game coroutine
local Vector3Api = {}
Vector3mt.__index = function(v: any, key: string)
        if key == "Magnitude" then
                return math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
        elseif key == "Unit" then
                local m = math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
                if m == 0 then
                        return Vector3Api.new(0, 0, 0)
                end
                return Vector3Api.new(v.X / m, v.Y / m, v.Z / m)
        end
        return Vector3mt[key]
end

local function vec(x: number, y: number, z: number): any
        return setmetatable({ X = x, Y = y, Z = z }, Vector3mt)
end

function Vector3mt.__add(a: any, b: any)
        return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
function Vector3mt.__sub(a: any, b: any)
        return vec(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
function Vector3mt.__mul(a: any, b: any)
        if type(a) == "number" then
                return vec(a * b.X, a * b.Y, a * b.Z)
        elseif type(b) == "number" then
                return vec(a.X * b, a.Y * b, a.Z * b)
        end
        return vec(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end
function Vector3mt.__unm(a: any)
        return vec(-a.X, -a.Y, -a.Z)
end
function Vector3mt.__div(a: any, b: any)
        return vec(a.X / b, a.Y / b, a.Z / b)
end
function Vector3mt:Dot(o: any)
        return self.X * o.X + self.Y * o.Y + self.Z * o.Z
end
function Vector3mt:Cross(o: any)
        return vec(
                self.Y * o.Z - self.Z * o.Y,
                self.Z * o.X - self.X * o.Z,
                self.X * o.Y - self.Y * o.X
        )
end
function Vector3mt:Lerp(o: any, a: number)
        return vec(
                self.X + (o.X - self.X) * a,
                self.Y + (o.Y - self.Y) * a,
                self.Z + (o.Z - self.Z) * a
        )
end
Vector3mt.__tostring = function(v)
        return string.format("%.2f, %.2f, %.2f", v.X, v.Y, v.Z)
end

function Vector3Api.new(x: number?, y: number?, z: number?)
        return vec(x or 0, y or 0, z or 0)
end
function Vector3Api.zero()
        return vec(0, 0, 0)
end
Mock.Vector3 = Vector3Api

-- CFrame (position-only; rotation = identity) ---------------------------

local CFrameMt = {}
CFrameMt.__index = function(cf: any, key: string)
        if key == "Position" then
                return cf._pos
        elseif key == "X" then
                return cf._pos.X
        elseif key == "Y" then
                return cf._pos.Y
        elseif key == "Z" then
                return cf._pos.Z
        elseif key == "RightVector" then
                return vec(1, 0, 0)
        elseif key == "UpVector" then
                return vec(0, 1, 0)
        elseif key == "LookVector" then
                return vec(0, 0, -1)
        elseif key == "Rotation" then
                return cf
        end
        return CFrameMt[key]
end

local function cframe(pos: any): any
        return setmetatable({ _pos = pos }, CFrameMt)
end

function CFrameMt.__mul(a: any, b: any)
        if type(b) == "number" then
                return a
        end
        return cframe(a._pos + b._pos)
end
-- identity-rotation mock: the inverse of a translation is its negation
function CFrameMt:Inverse(): any
        return cframe(vec(-self._pos.X, -self._pos.Y, -self._pos.Z))
end
CFrameMt.__tostring = function(cf: any)
        return string.format("CFrame(%.2f, %.2f, %.2f)", cf._pos.X, cf._pos.Y, cf._pos.Z)
end

local CFrameApi = {}
function CFrameApi.new(x: any, y: number?, z: number?)
        if type(x) == "table" and y == nil and z == nil then
                return cframe(x)
        end
        return cframe(vec(tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0))
end
function CFrameApi.lookAt(at: any, _target: any)
        return cframe(at)
end
function CFrameApi.Angles()
        return cframe(vec(0, 0, 0))
end
function CFrameApi.fromMatrix(pos: any, _vx: any, _vy: any, _vz: any)
        return cframe(pos)
end
function CFrameApi.fromEulerAnglesXYZ()
        return cframe(vec(0, 0, 0))
end
-- identity-rotation mock: an axis/angle rotation is a zero translation
-- (DiceFXController tumble math runs under the harness with this)
function CFrameApi.fromAxisAngle(_axis: any, _angle: number)
        return cframe(vec(0, 0, 0))
end
Mock.CFrame = CFrameApi

-- UDim / UDim2 ------------------------------------------------------------

local UDimApi = {}
function UDimApi.new(scale: number?, offset: number?)
        return { Scale = scale or 0, Offset = offset or 0 }
end

local UDim2Api = {}
function UDim2Api.new(xs: number?, xo: number?, ys: number?, yo: number?)
        return {
                X = { Scale = xs or 0, Offset = xo or 0 },
                Y = { Scale = ys or 0, Offset = yo or 0 },
        }
end
function UDim2Api.fromOffset(x: number, y: number)
        return UDim2Api.new(0, x, 0, y)
end
function UDim2Api.fromScale(xs: number, ys: number)
        return UDim2Api.new(xs, 0, ys, 0)
end
Mock.UDim = UDimApi
Mock.UDim2 = UDim2Api

-- Vector2 -----------------------------------------------------------------

local Vector2Api = {}
function Vector2Api.new(x: number?, y: number?)
        return { X = x or 0, Y = y or 0 }
end
Mock.Vector2 = Vector2Api

-- typeof (mock-aware) -------------------------------------------------------
-- Game code branches on typeof(v) == "Vector3" / "Instance" / "Tween" at
-- runtime (DiceFXController payload validation, Motion track cleanup). Real
-- Roblox answers with those strings for its native userdata; the mock's
-- datatypes are plain tables, so the built-in typeof would answer "table" and
-- those code paths would silently misbehave under the harness. Mock.typeof
-- answers with the Roblox-faithful string for every mock type and delegates
-- anything else to the built-in. Injected into wrapped modules by
-- tools/build_harness.py (trailing PARAMS entry) and passed by the harness
-- runners when they invoke the wrapped modules.

function Mock.typeof(v: any): string
        if type(v) == "table" then
                local mt = getmetatable(v)
                if mt == Vector3mt then
                        return "Vector3"
                elseif mt == Color3mt then
                        return "Color3"
                elseif mt == CFrameMt then
                        return "CFrame"
                elseif rawget(v, "_mockTween") == true then
                        return "Tween"
                elseif type(rawget(v, "ClassName")) == "string" and rawget(v, "_props") ~= nil then
                        return "Instance"
                end
        end
        return typeof(v)
end

-- Enum (lazy, any member name resolves to a comparable item) ---------------

local enumItems: { [string]: any } = {}
local function enumItem(enumName: string, itemName: string): any
        local key = enumName .. "." .. itemName
        local item = enumItems[key]
        if not item then
                item = { EnumType = enumName, Name = itemName, Value = 0 }
                enumItems[key] = item
        end
        return item
end

Mock.Enum = setmetatable({}, {
        __index = function(_e: any, enumName: string)
                return setmetatable({}, { __index = function(_t: any, itemName: string)
                        return enumItem(enumName, itemName)
                end })
        end,
})

-- sequences ---------------------------------------------------------------

Mock.NumberSequence = {}
function Mock.NumberSequence.new(a: any, b: any?)
        if type(a) == "table" then
                return { Keypoints = a }
        end
        return { Value0 = a, Value1 = b or a }
end
Mock.NumberSequenceKeypoint = {}
function Mock.NumberSequenceKeypoint.new(t: number, v: number)
        return { Time = t, Value = v }
end
Mock.ColorSequence = {}
function Mock.ColorSequence.new(a: any, b: any?)
        return { a = a, b = b or a }
end
Mock.ColorSequenceKeypoint = {}
function Mock.ColorSequenceKeypoint.new(t: number, c: any)
        return { Time = t, Color = c }
end
Mock.NumberRange = {}
function Mock.NumberRange.new(a: number, b: number?)
        return { Min = a, Max = b or a }
end
Mock.TweenInfo = {}
function Mock.TweenInfo.new(time: number?, _style: any?, _dir: any?, _repeatCount: number?, _reverses: boolean?, _delay: number?)
        return { Time = time or 1 }
end
-- RaycastParams (WeaponService line-of-sight check) -----------------------

Mock.RaycastParams = {}
function Mock.RaycastParams.new()
        return {
                FilterType = nil,
                FilterDescendantsInstances = {},
        }
end

Mock.Random = {}
function Mock.Random.new(_seed: number?)
        return {
                NextNumber = function(_self: any, min: number?, max: number?)
                        if min and max then
                                return min + math.random() * (max - min)
                        end
                        return math.random()
                end,
                NextInteger = function(_self: any, min: number, max: number)
                        return math.random(min, max)
                end,
        }
end

----------------------------------------------------------------------
-- DataModel mock
----------------------------------------------------------------------

local SIGNAL_NAMES: { [string]: boolean } = {
        Touched = true,
        Changed = true,
        AncestryChanged = true,
        -- auto-created on access so services can connect during boot; the harness
        -- fires them later to simulate client calls
        OnServerEvent = true,
        OnClientEvent = true,
        -- client input + render signals (client harness)
        InputBegan = true,
        InputChanged = true,
        InputEnded = true,
        RenderStepped = true,
        Died = true,
        -- GuiObject interaction signals (Motion.Press, sliders, TextBoxes)
        MouseButton1Click = true,
        MouseButton1Down = true,
        MouseButton1Up = true,
        MouseButton2Click = true,
        MouseButton2Down = true,
        MouseButton2Up = true,
        SelectionGained = true,
        SelectionLost = true,
        FocusLost = true,
        FocusEntered = true,
        FocusExited = true,
        MouseEnter = true,
        MouseLeave = true,
        DragBegin = true,
        DragEnd = true,
}

local methods: { [string]: (any) -> any } = {}

-- forward declaration: created in the services section below, but referenced
-- by methods.InvokeServer (client-style calls inject the LocalPlayer)
local PlayersService: any

local function instanceNew(className: string, name: string?): any
        local self: any
        self = setmetatable({
                ClassName = className,
                Name = name or className,
                _props = {},
                _children = {},
                _signals = {},
                _attributes = {},
        }, {
                __index = function(t: any, key: string)
                        if key == "Parent" then
                                return rawget(t, "_parent")
                        end
                        local m = methods[key]
                        if m then
                                return function(...)
                                        return m(t, select(2, ...))
                                end
                        end
                        if SIGNAL_NAMES[key] then
                                local sig = t._signals[key]
                                if not sig then
                                        sig = Signal.new(key)
                                        t._signals[key] = sig
                                end
                                return sig
                        end
                        local v = rawget(t, key)
                        if v ~= nil then
                                return v
                        end
                        return t._props[key]
                end,
                __newindex = function(t: any, key: string, value: any)
                        if key == "Parent" then
                                local old = rawget(t, "_parent")
                                if old then
                                        for i, c in ipairs(old._children) do
                                                if c == t then
                                                        table.remove(old._children, i)
                                                        break
                                                end
                                        end
                                end
                                rawset(t, "_parent", value)
                                if value then
                                        table.insert(value._children, t)
                                end
                                return
                        end
                        -- keep Position and CFrame coherent on parts
                        if key == "Position" and rawget(t, "ClassName") == "Part" then
                                rawset(t, key, value)
                                rawset(t, "CFrame", CFrameApi.new(value))
                                return
                        end
                        if key == "CFrame" and rawget(t, "ClassName") == "Part" then
                                rawset(t, key, value)
                                rawset(t, "Position", value._pos)
                                return
                        end
                        rawset(t, key, value)
                end,
        })
        -- layouts expose a default AbsoluteContentSize so UIComponents.FitCanvas
        -- can read it (real API: UIGridStyleLayout.AbsoluteContentSize)
        if className == "UIListLayout" or className == "UIGridLayout" then
                self._props.AbsoluteContentSize = Vector2Api.new(0, 0)
        end
        return self
end

function methods.FindFirstChild(t: any, name: string, recursive: boolean?): any
        for _, c in ipairs(t._children) do
                if c.Name == name then
                        return c
                end
        end
        if recursive then
                for _, c in ipairs(t._children) do
                        local found = methods.FindFirstChild(c, name, true)
                        if found then
                                return found
                        end
                end
        end
        return nil
end

function methods.WaitForChild(t: any, name: string): any
        local existing = methods.FindFirstChild(t, name)
        if existing then
                return existing
        end
        -- harness trees are built synchronously; missing child = contract break
        error("WaitForChild: '" .. tostring(name) .. "' missing on " .. tostring(rawget(t, "Name")), 2)
end

function methods.FindFirstChildOfClass(t: any, className: string): any
        for _, c in ipairs(t._children) do
                if c.ClassName == className then
                        return c
                end
        end
        return nil
end

function methods.GetChildren(t: any): { any }
        local out = {}
        for _, c in ipairs(t._children) do
                table.insert(out, c)
        end
        return out
end

function methods.GetDescendants(t: any): { any }
        local out = {}
        local function walk(inst: any)
                for _, c in ipairs(inst._children) do
                        table.insert(out, c)
                        walk(c)
                end
        end
        walk(t)
        return out
end

function methods.IsA(t: any, className: string): boolean
        local own = rawget(t, "ClassName")
        if own == className then
                return true
        end
        if className == "BasePart" and own == "Part" then
                return true
        end
        if className == "GuiObject" and (own == "TextLabel" or own == "Frame" or own == "TextBox" or own == "TextButton" or own == "ScrollingFrame" or own == "ImageLabel") then
                return true
        end
        if className == "ScreenGui" and own == "ScreenGui" then
                return true
        end
        return false
end

function methods.GetPropertyChangedSignal(t: any, propertyName: string): any
        local key = "PropertyChanged_" .. tostring(propertyName)
        local sig = t._signals[key]
        if not sig then
                sig = Signal.new(key)
                t._signals[key] = sig
        end
        return sig
end

-- client mouse shim (position only; UIController fallback ray uses X/Y)
function methods.GetMouse(_t: any)
        return { X = 640, Y = 360, Button1Down = Signal.new("Button1Down") }
end

function methods.Destroy(t: any)
        local parent = rawget(t, "_parent")
        if parent then
                for i, c in ipairs(parent._children) do
                        if c == t then
                                table.remove(parent._children, i)
                                break
                        end
                end
        end
        rawset(t, "_parent", nil)
end

function methods.GetPivot(t: any): any
        local pivot = rawget(t, "_pivot")
        if pivot then
                return pivot
        end
        local primary = rawget(t, "PrimaryPart")
        if primary then
                local pos = rawget(primary, "Position")
                if pos then
                        return CFrameApi.new(pos)
                end
        end
        return CFrameApi.new(vec(0, 0, 0))
end

function methods.PivotTo(t: any, cf: any)
        rawset(t, "_pivot", cf)
end

function methods.SetAttribute(t: any, name: string, value: any)
        t._attributes[name] = value
end

function methods.GetAttribute(t: any, name: string): any
        return t._attributes[name]
end

function methods.Play(t: any)
        t._props.Playing = true
        table.insert(Mock.soundPlays, tostring(rawget(t, "Name")))
end
function methods.Stop(t: any)
        t._props.Playing = false
end
function methods.Emit(_t: any, _count: number) end

-- RemoteEvent / RemoteFunction surface ---------------------------------
-- client-bound traffic is recorded so scenarios can assert what players saw
function methods.FireClient(t: any, player: any, payload: any)
        table.insert(clientLog, string.format("%s -> %s", tostring(rawget(t, "Name")), tostring(rawget(player, "Name"))))
        Mock.lastClientPayloads[rawget(t, "Name")] = payload
end
function methods.FireAllClients(t: any, payload: any)
        table.insert(clientLog, string.format("%s -> ALL", tostring(rawget(t, "Name"))))
        Mock.lastClientPayloads[rawget(t, "Name")] = payload
end
function methods.FireServer(t: any, ...: any)
        -- server-side scripts never call this; here for completeness
        local sig = rawget(t, "OnServerEvent")
        if sig then
                sig:Fire(...)
        end
end
-- game:BindToClose(fn): recorded, the harness runs them at shutdown
local closeHandlers: { any } = {}
function methods.BindToClose(_t: any, fn: any)
        table.insert(closeHandlers, fn)
end
Mock.runCloseHandlers = function()
        for _, fn in ipairs(closeHandlers) do
                taskApi.spawn(fn)
        end
end

function methods.InvokeServer(t: any, ...: any)
        local handler = rawget(t, "OnServerInvoke") or t._props.OnServerInvoke
        if not handler then
                error("harness InvokeServer: no OnServerInvoke on " .. tostring(rawget(t, "Name")))
        end
        local args = { ... }
        -- real Roblox always prepends the calling player to the server handler.
        -- Harness callers that already pass a Player explicitly (server-style
        -- scenario) pass through unchanged; client-style calls (no leading
        -- Player) get the LocalPlayer injected.
        local first = args[1]
        local isPlayer = type(first) == "table" and rawget(first, "ClassName") == "Player"
        if not isPlayer then
                table.insert(args, 1, PlayersService.LocalPlayer)
        end
        return handler(table.unpack(args))
end

Mock.Instance = { new = instanceNew }
Mock.soundPlays = {}
Mock.clientLog = clientLog
Mock.lastClientPayloads = lastClientPayloads

----------------------------------------------------------------------
-- services / workspace / game
----------------------------------------------------------------------

local playersList: { any } = {}

PlayersService = instanceNew("Players", "Players")
rawset(PlayersService, "PlayerAdded", Signal.new("PlayerAdded"))
rawset(PlayersService, "PlayerRemoving", Signal.new("PlayerRemoving"))
PlayersService._props.GetPlayers = function()
        local out = {}
        for _, p in ipairs(playersList) do
                table.insert(out, p)
        end
        return out
end
PlayersService._props.GetPlayerFromCharacter = function(_self: any, character: any)
        for _, p in ipairs(playersList) do
                if rawget(p, "Character") == character then
                        return p
                end
        end
        return nil
end
PlayersService._props.GetPlayerByUserId = function(_self: any, userId: number)
        for _, p in ipairs(playersList) do
                if p.UserId == userId then
                        return p
                end
        end
        return nil
end
PlayersService._props.GetNameFromUserIdAsync = function(_self: any, userId: number)
        return "Player" .. tostring(userId)
end

function Mock.addPlayer(userId: number, name: string): any
        local player = instanceNew("Player", name)
        player.UserId = userId
        player.Parent = PlayersService
        rawset(player, "CharacterAdded", Signal.new("CharacterAdded"))
        -- client-side container (client controllers parent ScreenGuis here)
        local playerGui = instanceNew("Folder", "PlayerGui")
        playerGui.Parent = player
        -- first player becomes the LocalPlayer for the client harness
        if PlayersService.LocalPlayer == nil then
                rawset(PlayersService, "LocalPlayer", player)
        end
        table.insert(playersList, player)
        PlayersService.PlayerAdded:Fire(player)
        return player
end

function Mock.removePlayer(player: any)
        for i, p in ipairs(playersList) do
                if p == player then
                        table.remove(playersList, i)
                        break
                end
        end
        PlayersService.PlayerRemoving:Fire(player)
        player.Parent = nil
end

function Mock.spawnCharacter(player: any, position: any)
        local character = instanceNew("Model", "Character_" .. player.Name)
        local root = instanceNew("Part", "HumanoidRootPart")
        root.Size = vec(2, 2, 1)
        root.Position = position
        root.Parent = character
        local humanoid = instanceNew("Humanoid", "Humanoid")
        humanoid.WalkSpeed = 16
        humanoid.Parent = character
        rawset(character, "PrimaryPart", root)
        rawset(player, "Character", character)
        player.CharacterAdded:Fire(character)
        return character
end

function Mock.rootOf(player: any): any
        local character = rawget(player, "Character")
        if not character then
                return nil
        end
        return character:FindFirstChild("HumanoidRootPart")
end

-- in-memory DataStores ------------------------------------------------------

local stores: { [string]: any } = {}
local storeData: { [string]: { [string]: any } } = {}

local function dataStoreFor(name: string): any
        local existing = stores[name]
        if existing then
                return existing
        end
        local data: { [string]: any } = {}
        storeData[name] = data
        local store = instanceNew("DataStore", name)
        store._props.SetAsync = function(_self: any, key: string, value: any)
                data[key] = value
                return true
        end
        store._props.GetAsync = function(_self: any, key: string)
                return data[key]
        end
        store._props.Set = function(_self: any, key: string, value: any)
                data[key] = value
                return true
        end
        store._props.Get = function(_self: any, key: string)
                return data[key]
        end
        store._props.GetSortedAsync = function(_self: any, _ascending: boolean, _count: number)
                local entries = {}
                for k, v in pairs(data) do
                        table.insert(entries, { key = k, value = v })
                end
                table.sort(entries, function(a, b)
                        return (a.value :: number) > (b.value :: number)
                end)
                return {
                        GetCurrentPage = function()
                                local page = {}
                                for _, e in ipairs(entries) do
                                        table.insert(page, e)
                                end
                                return page
                        end,
                }
        end
        stores[name] = store
        return store
end

Mock.storedData = function(name: string)
        return storeData[name]
end

local DataStoreService = instanceNew("DataStoreService", "DataStoreService")
DataStoreService._props.GetDataStore = function(_self: any, name: string)
        return dataStoreFor(name)
end
DataStoreService._props.GetOrderedDataStore = function(_self: any, name: string)
        return dataStoreFor(name)
end

-- other services ---------------------------------------------------------

local RunService = instanceNew("RunService", "RunService")
rawset(RunService, "Heartbeat", Heartbeat)

local TweenService = instanceNew("TweenService", "TweenService")
TweenService._props.Create = function(_self: any, part: any, _info: any, props: { any })
        return {
                -- marker consumed by Mock.typeof so Motion's tween bookkeeping
                -- sees a real "Tween" string under the harness as well
                _mockTween = true,
                Play = function()
                        for k, v in pairs(props) do
                                part[k] = v
                        end
                end,
                Cancel = function() end,
                Completed = Signal.new("Completed"),
        }
end

local MarketplaceService = instanceNew("MarketplaceService", "MarketplaceService")
MarketplaceService._props.UserOwnsGamePassAsync = function(_self: any, _userId: number, _passId: number)
        return false
end
MarketplaceService._props.PromptGamePassPurchase = function(_self: any, _player: any, _id: number)
        return
end
rawset(MarketplaceService, "PromptGamePassPurchaseFinished", Signal.new("PromptGamePassPurchaseFinished"))

local Lighting = instanceNew("Lighting", "Lighting")

-- tree: ReplicatedStorage / ServerScriptService / workspace ---------------

local ReplicatedStorage = instanceNew("ReplicatedStorage", "ReplicatedStorage")
local Shared = instanceNew("Folder", "Shared")
Shared.Parent = ReplicatedStorage
local Remotes = instanceNew("Folder", "Remotes")
Remotes.Parent = ReplicatedStorage

local ServerScriptService = instanceNew("ServerScriptService", "ServerScriptService")
local ServerFolder = instanceNew("Folder", "Server")
ServerFolder.Parent = ServerScriptService
local ModulesFolder = instanceNew("Folder", "Modules")
ModulesFolder.Parent = ServerFolder

local workspaceInstance = instanceNew("Workspace", "Workspace")
workspaceInstance._props.Raycast = function(_self: any, _origin: any, _direction: any, _params: any)
        return nil
end

local servicesByClassName: { [string]: any } = {
        Players = PlayersService,
        ReplicatedStorage = ReplicatedStorage,
        ServerScriptService = ServerScriptService,
        RunService = RunService,
        TweenService = TweenService,
        DataStoreService = DataStoreService,
        MarketplaceService = MarketplaceService,
        Lighting = Lighting,
        Workspace = workspaceInstance,
}
local gameInstance = instanceNew("DataModel", "game")
gameInstance._props.GetService = function(_self: any, className: string)
        local service = servicesByClassName[className]
        if not service then
                error("harness game:GetService: unknown service " .. tostring(className))
        end
        return service
end

Mock.game = gameInstance
Mock.workspace = workspaceInstance
Mock.ReplicatedStorage = ReplicatedStorage
Mock.Shared = Shared
Mock.Remotes = Remotes
Mock.ModulesFolder = ModulesFolder
Mock.PlayersService = PlayersService

----------------------------------------------------------------------
-- remotes: RemoteEvent/RemoteFunction instances created by
-- RemoteService.Init (via Instance.new). Their behavior comes from the
-- shared methods above (FireClient/FireAllClients/InvokeServer) plus the
-- auto-created OnServerEvent signal; nothing else to hook here.
----------------------------------------------------------------------

Mock.captureRemoteEvents = function()
        -- retained for API compatibility: hooking happens automatically now
end

-- os mock: simulated clock for game timing, real time/date for quest dates
local realOs = os
Mock.os = {
        clock = function()
                return simTime
        end,
        time = function(...)
                return realOs.time(...)
        end,
        date = function(...)
                return realOs.date(...)
        end,
}

----------------------------------------------------------------------
-- CLIENT EXTENSION: input/camera/audio services so the client harness can
-- boot the REAL client controllers (UIController, CodexUI, QuestUI, Dock,
-- Notifications, SoundController, TutorialController) inside the same mock.
----------------------------------------------------------------------

local UserInputService = instanceNew("UserInputService", "UserInputService")
UserInputService.TouchEnabled = false
UserInputService.MouseEnabled = true
UserInputService.MouseDeltaSensitivity = 1

local SoundService = instanceNew("SoundService", "SoundService")

local ContextActionService = instanceNew("ContextActionService", "ContextActionService")
ContextActionService._props.BindActionAtPriority = function(_self: any, _name: string, _fn: any, _button: boolean, _priority: number) end
ContextActionService._props.SetTitle = function(_self: any, _name: string, _title: string) end
ContextActionService._props.SetPosition = function(_self: any, _name: string, _pos: any) end
ContextActionService._props.UnbindAction = function(_self: any, _name: string) end

-- camera with a stable 1280x720 viewport; ViewportPointToRay aims -Z
local ClientCamera = instanceNew("Camera", "Camera")
ClientCamera.FieldOfView = 70
ClientCamera._props.ViewportSize = Vector2Api.new(1280, 720)
ClientCamera._props.ViewportPointToRay = function(_self: any, _x: number, _y: number)
        return {
                Origin = Vector3Api.new(0, 10, 0),
                Direction = Vector3Api.new(0, 0, -1),
        }
end
workspaceInstance._props.CurrentCamera = ClientCamera

-- atmosphere default so UIController's zone fog lerp can read FogColor
Lighting.FogColor = Color3Api.fromRGB(200, 228, 255)

-- register the client services in the DataModel (game:GetService resolves here)
servicesByClassName.UserInputService = UserInputService
servicesByClassName.SoundService = SoundService
servicesByClassName.ContextActionService = ContextActionService

Mock.UserInputService = UserInputService
Mock.SoundService = SoundService
Mock.ContextActionService = ContextActionService
Mock.ClientCamera = ClientCamera

return Mock
