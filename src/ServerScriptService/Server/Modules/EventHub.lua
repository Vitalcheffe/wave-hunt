--!strict
-- WAVE HUNT — EventHub: tiny synchronous server-side pub/sub for gameplay stats.
-- Producers call EventHub.Fire("stat", player, {Key, Value, Delta, Meta?}).
-- Consumers (QuestService, achievements, tutorial) subscribe with EventHub.On.
-- Listeners run inline and are pcall-isolated: one bad listener never blocks
-- the producer path (shot -> kill -> catch must stay cheap and safe).

local EventHub = {}

export type Listener = (player: Player, payload: { [string]: any }) -> ()

local listeners: { [string]: { Listener } } = {}

-- Subscribe to an event. fn(player, payload). Returns the fn for cleanup.
function EventHub.On(event: string, fn: Listener): Listener
        local list = listeners[event]
        if not list then
                list = {}
                listeners[event] = list
        end
        table.insert(list, fn)
        return fn
end

-- Fire an event to every listener, in subscription order, pcall-isolated.
function EventHub.Fire(event: string, player: Player, payload: { [string]: any })
        local list = listeners[event]
        if not list then
                return
        end
        for _, fn in ipairs(list) do
                local ok, err = pcall(fn, player, payload)
                if not ok then
                        warn("[EventHub] listener error on '" .. event .. "': " .. tostring(err))
                end
        end
end

return EventHub
