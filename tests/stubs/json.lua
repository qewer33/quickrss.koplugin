-- Minimal JSON encode/decode for unit tests (handles objects/arrays used by Miniflux)

local json = {}

local function escape_str(s)
    return '"' .. s:gsub("\\", "\\\\"):gsub('"', '\\"')
        :gsub("\n", "\\n"):gsub("\r", "\\r") .. '"'
end

function json.encode(val)
    local t = type(val)
    if t == "nil" then return "null"
    elseif t == "boolean" then return val and "true" or "false"
    elseif t == "number" then return tostring(val)
    elseif t == "string" then return escape_str(val)
    elseif t == "table" then
        if #val > 0 or next(val) == nil then
            local parts = {}
            for i, v in ipairs(val) do
                parts[i] = json.encode(v)
            end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            local parts = {}
            for k, v in pairs(val) do
                if type(k) == "string" then
                    table.insert(parts, escape_str(k) .. ":" .. json.encode(v))
                end
            end
            table.sort(parts)
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    return "null"
end

local function skip_ws(s, i)
    while true do
        local c = s:sub(i, i)
        if c == "" or not c:match("%s") then break end
        i = i + 1
    end
    return i
end

local function decode_value(s, i)
    i = skip_ws(s, i)
    local c = s:sub(i, i)
    if c == '"' then
        local j = i + 1
        local out = {}
        while j <= #s do
            local ch = s:sub(j, j)
            if ch == '\\' then
                j = j + 1
                table.insert(out, s:sub(j, j))
            elseif ch == '"' then
                return table.concat(out), j + 1
            else
                table.insert(out, ch)
            end
            j = j + 1
        end
        return nil, i
    elseif c == '{' then
        local obj, key = {}, nil
        i = i + 1
        while true do
            i = skip_ws(s, i)
            if s:sub(i, i) == '}' then return obj, i + 1 end
            local k
            k, i = decode_value(s, i)
            i = skip_ws(s, i)
            if s:sub(i, i) ~= ':' then return nil, i end
            i = i + 1
            local v
            v, i = decode_value(s, i)
            obj[k] = v
            i = skip_ws(s, i)
            local sep = s:sub(i, i)
            if sep == '}' then return obj, i + 1 end
            if sep ~= ',' then return nil, i end
            i = i + 1
        end
    elseif c == '[' then
        local arr = {}
        i = i + 1
        while true do
            i = skip_ws(s, i)
            if s:sub(i, i) == ']' then return arr, i + 1 end
            local v
            v, i = decode_value(s, i)
            table.insert(arr, v)
            i = skip_ws(s, i)
            local sep = s:sub(i, i)
            if sep == ']' then return arr, i + 1 end
            if sep ~= ',' then return nil, i end
            i = i + 1
        end
    elseif s:sub(i, i + 3) == "true" then return true, i + 4
    elseif s:sub(i, i + 4) == "false" then return false, i + 5
    elseif s:sub(i, i + 3) == "null" then return nil, i + 4
    else
        local num = s:match("^%-?%d+%.?%d*", i)
        if num then return tonumber(num), i + #num end
    end
    return nil, i
end

function json.decode(s)
    local v, i = decode_value(s, 1)
  skip_ws(s, i)
    return v
end

return json