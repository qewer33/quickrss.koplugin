-- QuickRSS: Miniflux offline status queue
-- Persists pending read/unread updates when offline or when the API fails.
-- Latest action per entry_id wins (deduplicated).
--
-- Public API:
--   Queue.load()                    → { [entry_id_string] = "read"|"unread" }
--   Queue.save(queue)
--   Queue.enqueue(entry_id, status) → queue (mutates and persists)
--   Queue.removeIds(queue, ids)     → queue
--   Queue.pendingIdsByStatus(queue) → read_ids, unread_ids (numeric id arrays)

local DataStorage = require("datastorage")
local lfs         = require("libs/libkoreader-lfs")
local LuaSettings = require("luasettings")

local BASE_DIR = DataStorage:getDataDir() .. "/quickrss"
lfs.mkdir(BASE_DIR)
local QUEUE_FILE = BASE_DIR .. "/miniflux_queue.lua"

local _settings
local function settings()
    if not _settings then
        _settings = LuaSettings:open(QUEUE_FILE)
    end
    return _settings
end

local Queue = {}

function Queue.load()
    return settings():readSetting("pending") or {}
end

function Queue.save(queue)
    if not queue or not next(queue) then
        settings():saveSetting("pending", nil):flush()
    else
        settings():saveSetting("pending", queue):flush()
    end
end

-- entry_id may be number or string; stored as string keys for stable serialization.
function Queue.enqueue(entry_id, status)
    if not entry_id or (status ~= "read" and status ~= "unread") then
        return Queue.load()
    end
    local queue = Queue.load()
    queue[tostring(entry_id)] = status
    Queue.save(queue)
    return queue
end

function Queue.removeIds(queue, id_set)
    if not queue or not id_set then return queue end
    for k in pairs(id_set) do
        queue[tostring(k)] = nil
    end
    Queue.save(queue)
    return queue
end

function Queue.pendingIdsByStatus(queue)
    queue = queue or Queue.load()
    local read_ids, unread_ids = {}, {}
    for id_str, status in pairs(queue) do
        local num = tonumber(id_str)
        if num then
            if status == "read" then
                table.insert(read_ids, num)
            else
                table.insert(unread_ids, num)
            end
        end
    end
    return read_ids, unread_ids
end

return Queue