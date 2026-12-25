local M = {}

local function dump(val, depth)
    depth = depth or 0
    local t = type(val)
    if t == "string" then return string.format("%q", val) end
    if t == "number" or t == "boolean" then return tostring(val) end
    if t == "nil" then return "nil" end
    if t ~= "table" then return "nil" end
  local indent = string.rep("    ", depth)
    local next_indent = string.rep("    ", depth + 1)
    local parts = { "{\n" }
    local array_len = #val
    if array_len > 0 then
        for i = 1, array_len do
            table.insert(parts, next_indent)
            table.insert(parts, dump(val[i], depth + 1))
            table.insert(parts, ",\n")
        end
    end
    for k, v in pairs(val) do
        if not (type(k) == "number" and k >= 1 and k <= array_len) then
            table.insert(parts, next_indent)
            if type(k) == "string" and k:match("^[%a_][%w_]*$") then
                table.insert(parts, k)
            else
                table.insert(parts, "[" .. dump(k, 0) .. "]")
            end
            table.insert(parts, " = ")
            table.insert(parts, dump(v, depth + 1))
            table.insert(parts, ",\n")
        end
    end
    table.insert(parts, indent .. "}")
    return table.concat(parts)
end

M.dump = dump
return M