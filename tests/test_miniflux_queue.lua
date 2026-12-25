local test_dir = "/tmp/quickrss-test-" .. tostring(os.time()) .. "-" .. tostring(math.random(10000))
os.execute('mkdir -p "' .. test_dir .. '/quickrss"')

package.preload["datastorage"] = function()
    return { getDataDir = function() return test_dir end }
end
package.loaded["modules/data/miniflux_queue"] = nil

local Queue = require("modules/data/miniflux_queue")

test("queue deduplicates by entry id (latest wins)", function()
    Queue.save({})
    Queue.enqueue(10, "read")
    Queue.enqueue(10, "unread")
    local q = Queue.load()
    assert_eq(q["10"], "unread")
end)

test("pendingIdsByStatus splits read and unread", function()
    local q = { ["1"] = "read", ["2"] = "read", ["3"] = "unread" }
    local read_ids, unread_ids = Queue.pendingIdsByStatus(q)
    table.sort(read_ids)
    assert_eq(#read_ids, 2)
    assert_eq(read_ids[1], 1)
    assert_eq(#unread_ids, 1)
    assert_eq(unread_ids[1], 3)
end)

return true