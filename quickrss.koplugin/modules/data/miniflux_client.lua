-- QuickRSS: Miniflux REST API client (v1)
-- All network I/O is isolated in request() so unit tests can inject a mock.

local logger = require("logger")
local json   = require("json")

local MinifluxClient = {}

local PAGE_LIMIT = 100  -- Miniflux API maximum per request

-- ── URL / display helpers (pure, testable) ───────────────────────────────────

function MinifluxClient.normalizeServerUrl(url)
    if type(url) ~= "string" then return "" end
    url = url:match("^%s*(.-)%s*$") or ""
    if url == "" then return "" end
    url = url:gsub("/+$", "")
    if not url:match("^https?://") then
        url = "https://" .. url
    end
    return url
end

function MinifluxClient.buildApiUrl(server_url, path, query_params)
    local base = MinifluxClient.normalizeServerUrl(server_url)
    if base == "" then return nil, "Server URL is not configured" end
    path = path or ""
    if path:sub(1, 1) ~= "/" then path = "/" .. path end
    local url = base .. path
    if query_params and next(query_params) then
        local parts = {}
        for k, v in pairs(query_params) do
            table.insert(parts, MinifluxClient.urlEncode(tostring(k))
                .. "=" .. MinifluxClient.urlEncode(tostring(v)))
        end
        table.sort(parts)
        url = url .. "?" .. table.concat(parts, "&")
    end
    return url
end

function MinifluxClient.urlEncode(s)
    return (s:gsub("([^%w%-%.%_%~])", function(c)
        return string.format("%%%02X", c:byte(1))
    end))
end

-- Avoid gettext in unit tests when _ is nil
local function _t(s)
    local g = rawget(_G, "_")
    if type(g) == "function" then return g(s) end
    return s
end

function MinifluxClient.maskApiKey(api_key)
    if type(api_key) ~= "string" or api_key == "" then
        return _t("(not set)")
    end
    if #api_key <= 4 then
        return "****"
    end
    return string.rep("•", math.min(12, #api_key - 4)) .. api_key:sub(-4)
end

function MinifluxClient.authHeaders(api_key)
    return {
        ["X-Auth-Token"] = api_key,
        ["Accept"]       = "application/json",
    }
end

-- ── HTML / entry mapping (pure) ───────────────────────────────────────────────

local function utf8char(cp)
    if cp < 0x80 then
        return string.char(cp)
    elseif cp < 0x800 then
        return string.char(
            0xC0 + math.floor(cp / 0x40),
            0x80 + cp % 0x40)
    elseif cp < 0x10000 then
        return string.char(
            0xE0 + math.floor(cp / 0x1000),
            0x80 + math.floor(cp / 0x40) % 0x40,
            0x80 + cp % 0x40)
    elseif cp < 0x110000 then
        return string.char(
            0xF0 + math.floor(cp / 0x40000),
            0x80 + math.floor(cp / 0x1000) % 0x40,
            0x80 + math.floor(cp / 0x40) % 0x40,
            0x80 + cp % 0x40)
    end
    return ""
end

local function decodeEntities(s)
    if not s or s == "" then return s end
    s = s:gsub("&#(%d+);", function(n)
        local cp = tonumber(n)
        return cp and cp >= 32 and utf8char(cp) or ""
    end)
    s = s:gsub("&#[xX](%x+);", function(h)
        local cp = tonumber(h, 16)
        return cp and cp >= 32 and utf8char(cp) or ""
    end)
    s = s:gsub("&nbsp;",  " ")
    s = s:gsub("&lt;",    "<")
    s = s:gsub("&gt;",    ">")
    s = s:gsub("&quot;",  '"')
    s = s:gsub("&apos;",  "'")
    s = s:gsub("&amp;",   "&")
    return s
end

function MinifluxClient.htmlToText(html)
    if not html or html == "" then return "" end
    local s = html
    s = s:gsub("<[hH][1-6][^>]*>",    "\n\n")
    s = s:gsub("</[hH][1-6]>",        "\n\n")
    s = s:gsub("<[pP][^>]*>",         "\n\n")
    s = s:gsub("</[pP]>",             "\n\n")
    s = s:gsub("<[dD][iI][vV][^>]*>", "\n\n")
    s = s:gsub("<[bB][rR]%s*/?>",     "\n")
    s = s:gsub("<[lL][iI][^>]*>",     "\n\x95 ")
    s = s:gsub("<[^>]+>", "")
    s = decodeEntities(s)
    s = s:gsub("[ \t\r]+", " ")
    s = s:gsub(" *\n *",    "\n")
    s = s:gsub("\n\n\n+",   "\n\n")
    s = s:match("^%s*(.-)%s*$") or ""
    return s
end

function MinifluxClient.firstImageUrl(html)
    if not html then return nil end
    return html:match('<img[^>]+src%s*=%s*"(https?://[^"]+)"')
        or html:match("<img[^>]+src%s*=%s*'(https?://[^']+)'")
end

-- Pick thumbnail from Miniflux entry (enclosures + content), matching RSS logic.
function MinifluxClient.extractThumbnailUrl(entry)
    if type(entry) ~= "table" then return nil end
    local enclosures = entry.enclosures
    if type(enclosures) == "table" then
        for _, enc in ipairs(enclosures) do
            if type(enc) == "table" then
                local mime = enc.mime_type or enc.type or ""
                local url  = enc.url or enc.href
                if url and mime:match("^image/") then
                    return url
                end
            end
        end
        for _, enc in ipairs(enclosures) do
            if type(enc) == "table" then
                local url = enc.url or enc.href
                if url and (url:match("%.jpe?g") or url:match("%.png")
                    or url:match("%.gif") or url:match("%.webp")) then
                    return url
                end
            end
        end
    end
    if entry.enclosure_url and (entry.enclosure_type or ""):match("^image/") then
        return entry.enclosure_url
    end
    return MinifluxClient.firstImageUrl(entry.content)
end

function MinifluxClient.mapEntry(entry)
    if type(entry) ~= "table" then return nil end
    local title = entry.title or ""
    title = decodeEntities(title)
    if #title > 500 then title = title:sub(1, 499) .. "…" end

    local content = entry.content or entry.summary or ""
    local plain   = MinifluxClient.htmlToText(content)
    local feed    = entry.feed
    local source  = (type(feed) == "table" and feed.title) or "Miniflux"

    return {
        miniflux_id = entry.id,
        title       = title,
        link        = entry.url or "",
        date        = entry.published_at or entry.created_at or "",
        snippet     = plain:gsub("\n+", " "):sub(1, 300),
        full_text   = plain,
        content     = content,
        image_url   = MinifluxClient.extractThumbnailUrl(entry),
        source      = source,
        read        = false,
    }
end

function MinifluxClient.parseEntriesResponse(body)
    if not body or body == "" then
        return {}, nil
    end
    local ok, data = pcall(json.decode, body)
    if not ok or type(data) ~= "table" then
        return nil, "Invalid JSON from Miniflux"
    end
    local entries = data.entries
    if type(entries) ~= "table" then
        return {}, nil
    end
    local total = tonumber(data.total) or #entries
    return entries, nil, total
end

function MinifluxClient.parseMeResponse(body)
    if not body or body == "" then
        return nil, "Empty response"
    end
    local ok, data = pcall(json.decode, body)
    if not ok or type(data) ~= "table" then
        return nil, "Invalid JSON from Miniflux"
    end
    if not data.id and not data.username then
        return nil, "Unexpected /v1/me response"
    end
    return data, nil
end

-- ── HTTP (overridable for tests) ─────────────────────────────────────────────

MinifluxClient.http_request = nil  -- set to function(method, url, headers, body) → code, body, err

local function defaultHttpRequest(method, url, headers, body)
    local https      = require("ssl.https")
    local ltn12      = require("ltn12")
    local socketutil = require("socketutil")

    local sink = {}
    local req = {
        url     = url,
        method  = method,
        headers = headers or {},
        sink    = ltn12.sink.table(sink),
    }
    if body and body ~= "" then
        req.headers["Content-Type"] = req.headers["Content-Type"] or "application/json"
        req.headers["content-length"] = tostring(#body)
        req.source = ltn12.source.string(body)
    end

    socketutil:set_timeout(
        socketutil.LARGE_BLOCK_TIMEOUT,
        socketutil.LARGE_TOTAL_TIMEOUT
    )
    local ok, code, _, status = https.request(req)
    socketutil:reset_timeout()

    if not ok then
        return nil, nil, tostring(code)
    end
    return code, table.concat(sink), status
end

local function httpRequest(method, url, headers, body)
    local fn = MinifluxClient.http_request or defaultHttpRequest
    return fn(method, url, headers, body)
end

function MinifluxClient.request(method, server_url, api_key, path, query, body_table)
    if not api_key or api_key == "" then
        return nil, nil, "API key is not configured"
    end
    local url, err = MinifluxClient.buildApiUrl(server_url, path, query)
    if not url then return nil, nil, err end

    local headers = MinifluxClient.authHeaders(api_key)
    local body
    if body_table then
        local ok_enc, encoded = pcall(json.encode, body_table)
        if not ok_enc then
            return nil, nil, "Could not encode JSON body"
        end
        body = encoded
    end

    local code, resp_body, status_or_err = httpRequest(method, url, headers, body)
    if not code then
        logger.warn("QuickRSS Miniflux HTTP error:", status_or_err)
        return nil, nil, status_or_err or "Network error"
    end
    if code < 200 or code >= 300 then
        local msg = "HTTP " .. tostring(code)
        if code == 401 or code == 403 then
            msg = msg .. " (check API key)"
        end
        if resp_body and #resp_body > 0 and #resp_body < 200 then
            msg = msg .. ": " .. resp_body
        end
        logger.warn("QuickRSS Miniflux:", msg, url)
        return code, resp_body, msg
    end
    return code, resp_body, nil
end

function MinifluxClient.testConnection(server_url, api_key)
    local _, body, err = MinifluxClient.request("GET", server_url, api_key, "/v1/me")
    if err then return false, err end
    local me, parse_err = MinifluxClient.parseMeResponse(body)
    if not me then return false, parse_err end
    local who = me.username or me.name or ("user #" .. tostring(me.id))
    return true, who
end

function MinifluxClient.updateEntriesStatus(server_url, api_key, entry_ids, status)
    if not entry_ids or #entry_ids == 0 then return true, nil end
    local _, _, err = MinifluxClient.request(
        "PUT", server_url, api_key, "/v1/entries",
        nil,
        { entry_ids = entry_ids, status = status }
    )
    if err then return false, err end
    return true, nil
end

function MinifluxClient.flushQueue(server_url, api_key, queue)
    local Queue = require("modules/data/miniflux_queue")
    queue = queue or Queue.load()
    local read_ids, unread_ids = Queue.pendingIdsByStatus(queue)
    local flushed = {}

    if #read_ids > 0 then
        local ok, err = MinifluxClient.updateEntriesStatus(
            server_url, api_key, read_ids, "read")
        if not ok then return false, err, queue end
        for _, id in ipairs(read_ids) do flushed[id] = true end
    end
    if #unread_ids > 0 then
        local ok, err = MinifluxClient.updateEntriesStatus(
            server_url, api_key, unread_ids, "unread")
        if not ok then return false, err, queue end
        for _, id in ipairs(unread_ids) do flushed[id] = true end
    end

    queue = Queue.removeIds(queue, flushed)
    return true, nil, queue
end

function MinifluxClient.fetchUnreadEntries(server_url, api_key, max_count)
    max_count = math.max(1, tonumber(max_count) or 100)
    local all = {}
    local offset = 0

    while #all < max_count do
        local limit = math.min(PAGE_LIMIT, max_count - #all)
        local _, body, err = MinifluxClient.request(
            "GET", server_url, api_key, "/v1/entries",
            {
                status    = "unread",
                direction = "desc",
                order     = "published_at",
                limit     = limit,
                offset    = offset,
            }
        )
        if err then return nil, err end

        local entries, parse_err = MinifluxClient.parseEntriesResponse(body)
        if not entries then return nil, parse_err end
        if #entries == 0 then break end

        for _, ent in ipairs(entries) do
            table.insert(all, ent)
            if #all >= max_count then break end
        end

        if #entries < limit then break end
        offset = offset + #entries
    end

    local articles = {}
    for _, ent in ipairs(all) do
        local art = MinifluxClient.mapEntry(ent)
        if art then table.insert(articles, art) end
    end
    return articles, nil
end

return MinifluxClient