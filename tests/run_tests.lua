#!/usr/bin/env lua

local src = debug.getinfo(1, "S").source
if src:sub(1, 1) == "@" then src = src:sub(2) end
local root = src:match("^(.*)/tests/") or "."

dofile(root .. "/tests/bootstrap.lua")

print("QuickRSS Miniflux unit tests\n")

dofile(root .. "/tests/test_miniflux_client.lua")
dofile(root .. "/tests/test_miniflux_queue.lua")
dofile(root .. "/tests/test_miniflux_sync.lua")

test_summary()