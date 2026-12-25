local lfs = {}

function lfs.mkdir(path)
    os.execute('mkdir -p "' .. path:gsub('"', "") .. '"')
    return true
end

function lfs.attributes(path, attr)
    if attr == "mode" then
        local f = io.open(path, "rb")
        if f then f:close(); return "file" end
        local ok = io.open(path .. "/.", "r")
        if ok then ok:close(); return "directory" end
        return nil
    end
    return nil
end

function lfs.dir(path)
    local t = {}
    local p = io.popen('ls -1 "' .. path:gsub('"', "") .. '" 2>/dev/null')
    if p then
        for line in p:lines() do table.insert(t, line) end
        p:close()
    end
    local i = 0
    return function()
        i = i + 1
        return t[i]
    end
end

return lfs