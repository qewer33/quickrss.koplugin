-- Test harness: stub KOReader modules before loading plugin code.

local root = os.getenv("QUICKRSS_ROOT")
if not root or root == "" then
    local src = debug.getinfo(1, "S").source
    if src:sub(1, 1) == "@" then src = src:sub(2) end
    root = src:match("^(.*)/tests/") or "."
end
if root:sub(-1) ~= "/" then root = root .. "/" end
_G.QUICKRSS_ROOT = root

package.path = root .. "tests/stubs/?.lua;"
    .. root .. "tests/?.lua;"
    .. root .. "quickrss.koplugin/?.lua;"
    .. root .. "quickrss.koplugin/modules/?.lua;"
    .. package.path

package.preload["logger"] = function()
    return dofile(root .. "tests/stubs/logger.lua")
end
package.preload["json"] = function()
    return dofile(root .. "tests/stubs/json.lua")
end
package.preload["datastorage"] = function()
    return dofile(root .. "tests/stubs/datastorage.lua")
end
package.preload["libs/libkoreader-lfs"] = function()
    return dofile(root .. "tests/stubs/libkoreader-lfs.lua")
end
package.preload["luasettings"] = function()
    return dofile(root .. "tests/stubs/luasettings.lua")
end

package.preload["modules/data/cache"] = function()
    return {
        loadArticles = function() return {} end,
        saveArticles = function() end,
        cleanOrphanedImages = function() end,
    }
end

package.preload["modules/data/config"] = function()
    return {
        getMinifluxSettings = function()
            return {
                backend_mode = "miniflux",
                server_url = "https://miniflux.example.com",
                api_key = "test-key",
                max_unread = 100,
                auto_mark_read_on_open = true,
            }
        end,
        BACKEND_MINIFLUX = "miniflux",
    }
end

local counters = { passed = 0, failed = 0 }

function assert_eq(a, b, msg)
    if a ~= b then
        error((msg or "assert_eq") .. ": got " .. tostring(a) .. " expected " .. tostring(b))
    end
end

function assert_true(v, msg)
    if not v then error(msg or "assert_true failed") end
end

function assert_nil(v, msg)
    if v ~= nil then error(msg or ("expected nil got " .. tostring(v))) end
end

function test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        counters.passed = counters.passed + 1
        print("  OK  " .. name)
    else
        counters.failed = counters.failed + 1
        print(" FAIL " .. name .. ": " .. tostring(err))
    end
end

function test_summary()
    print(string.format("\n%d passed, %d failed", counters.passed, counters.failed))
    if counters.failed > 0 then os.exit(1) end
end

-- Single global harness for all test modules loaded via dofile
_G.test = test
_G.assert_eq = assert_eq
_G.assert_true = assert_true
_G.assert_nil = assert_nil
_G.test_summary = test_summary
_G.QUICKRSS_ROOT = root