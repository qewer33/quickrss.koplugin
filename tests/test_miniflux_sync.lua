local Client = require("modules/data/miniflux_client")
local Miniflux = require("modules/data/miniflux")

test("reconcile merges saved articles not in fetch", function()
    local fetched = {
        { miniflux_id = 1, link = "https://1", source = "A", read = false },
    }
    local prev = {
        { miniflux_id = 2, link = "https://2", source = "B", saved = true, read = true },
    }
    local merged = Miniflux.reconcileArticles(fetched, prev)
    assert_eq(#merged, 2)
end)

test("removeReadArticles drops read unless saved", function()
    local out = Miniflux.removeReadArticles({
        { read = true, title = "gone" },
        { read = false, title = "stay" },
        { read = true, saved = true, title = "saved" },
    })
    assert_eq(#out, 2)
end)

test("flush runs before fetch (call order)", function()
    local order = {}
    Client.http_request = function(method, url)
        if method == "PUT" and url:find("/v1/entries") then
            table.insert(order, "flush")
            return 200, "{}", nil
        end
        if method == "GET" and url:find("/v1/entries") then
            table.insert(order, "fetch")
            return 200, require("json").encode({
                entries = {
                    { id = 1, title = "A", url = "https://a", published_at = "2026-01-01T00:00:00Z",
                      content = "<p>x</p>", feed = { title = "S" } },
                },
            })
        end
        return 200, "{}", nil
    end

    local test_dir = "/tmp/quickrss-sync-" .. tostring(os.time()) .. "-" .. tostring(math.random(10000))
    os.execute('mkdir -p "' .. test_dir .. '/quickrss"')
    package.preload["datastorage"] = function()
        return { getDataDir = function() return test_dir end }
    end
    package.loaded["modules/data/miniflux_queue"] = nil
    package.loaded["modules/data/miniflux"] = nil
    local Queue = require("modules/data/miniflux_queue")
    Queue.enqueue(99, "read")

    package.preload["modules/data/cache"] = function()
        return { loadArticles = function() return {} end }
    end
    local Miniflux2 = require("modules/data/miniflux")
    local articles = Miniflux2.sync({
        server_url = "https://mf.example.com",
        api_key = "k",
        max_unread = 10,
    })
    local flush_i, fetch_i
    for i, v in ipairs(order) do
        if v == "flush" and not flush_i then flush_i = i end
        if v == "fetch" then fetch_i = i end
    end
    assert_true(flush_i and fetch_i and flush_i < fetch_i,
        "order=" .. table.concat(order, ","))
    assert_eq(#articles, 1)
    Client.http_request = nil
end)

return true