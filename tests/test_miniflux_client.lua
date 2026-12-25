local Client = require("modules/data/miniflux_client")

test("normalizeServerUrl strips slashes and adds scheme", function()
    assert_eq(Client.normalizeServerUrl("https://feed.example.com///"), "https://feed.example.com")
    assert_eq(Client.normalizeServerUrl("miniflux.local"), "https://miniflux.local")
end)

test("buildApiUrl encodes query params", function()
    local url = Client.buildApiUrl("https://mf.example.com", "/v1/entries", {
        status = "unread",
        limit = 50,
        offset = 0,
    })
    assert_true(url:find("https://mf%.example%.com/v1/entries%?"), url)
    assert_true(url:find("status=unread"), url)
    assert_true(url:find("limit=50"), url)
end)

test("authHeaders uses X-Auth-Token only", function()
    local h = Client.authHeaders("secret-token")
    assert_eq(h["X-Auth-Token"], "secret-token")
    assert_nil(h["Authorization"])
end)

test("mapEntry preserves feed title and builds snippet", function()
    local art = Client.mapEntry({
        id = 42,
        title = "Hello &#38; World",
        url = "https://a.example/post",
        published_at = "2026-01-02T12:00:00Z",
        content = "<p>First paragraph.</p><p>Second.</p>",
        feed = { title = "Tech Blog" },
    })
    assert_eq(art.miniflux_id, 42)
    assert_eq(art.source, "Tech Blog")
    assert_eq(art.link, "https://a.example/post")
    assert_true(art.snippet:find("First paragraph"), art.snippet)
    assert_eq(art.read, false)
end)

test("extractThumbnailUrl prefers image enclosure", function()
    local url = Client.extractThumbnailUrl({
        content = '<img src="https://x.example/a.jpg">',
        enclosures = {
            { url = "https://x.example/thumb.png", mime_type = "image/png" },
        },
    })
    assert_eq(url, "https://x.example/thumb.png")
end)

test("fetchUnreadEntries paginates until cap", function()
    local calls = {}
    Client.http_request = function(method, url, headers, body)
        table.insert(calls, { method, url })
        if url:find("/v1/entries") then
            local offset = tonumber(url:match("offset=(%d+)")) or 0
            if offset == 0 then
                local entries = {}
                for i = 1, 100 do
                    entries[i] = {
                        id = i,
                        title = "E" .. i,
                        url = "https://e/" .. i,
                        published_at = "2026-01-01T00:00:00Z",
                        content = "<p>x</p>",
                        feed = { title = "F" },
                    }
                end
                return 200, require("json").encode({ total = 150, entries = entries })
            else
                local entries = {
                    { id = 101, title = "E101", url = "https://e/101",
                      published_at = "2026-01-01T00:00:00Z",
                      content = "<p>x</p>", feed = { title = "F" } },
                }
                return 200, require("json").encode({ total = 150, entries = entries })
            end
        end
        return 404, "", "not found"
    end

    local articles, err = Client.fetchUnreadEntries("https://mf.example.com", "key", 101)
    assert_nil(err)
    assert_eq(#articles, 101)
    assert_eq(#calls, 2)
    Client.http_request = nil
end)

test("request surfaces HTTP errors", function()
    Client.http_request = function()
        return 401, '{"error":true}', nil
    end
    local code, _, err = Client.request("GET", "https://mf.example.com", "bad", "/v1/me")
    assert_eq(code, 401)
    assert_true(err:find("401"), err)
    Client.http_request = nil
end)

return true