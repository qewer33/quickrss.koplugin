local serialize = require("serialize")

local function load_table(path)
    local f = io.open(path, "rb")
    if not f then return {} end
    local chunk = f:read("*a")
    f:close()
    local fn, err = load(chunk, nil, "t", {})
    if not fn then return {} end
    local ok, data = pcall(fn)
    if ok and type(data) == "table" then return data end
    return {}
end

local LuaSettings = {}

function LuaSettings:open(path)
    local state = { path = path, data = load_table(path) }
    local obj = {}
    function obj:readSetting(key)
        return state.data[key]
    end
    function obj:saveSetting(key, value)
        state.data[key] = value
        return obj
    end
    function obj:flush()
        local f = assert(io.open(state.path, "wb"))
        f:write("return " .. serialize.dump(state.data, 0))
        f:close()
        return obj
    end
    return obj
end

return LuaSettings