-- QuickRSS: Image Cache Utilities
-- Downloads and caches remote images to disk. Provides helper functions to
-- rewrite remote <img src> URLs in HTML to local filenames, and to strip
-- publisher-injected width/height/style attributes so CSS can control layout.
--
-- Public API:
--   Images.IMAGE_DIR                    path to the image cache directory
--   Images.downloadImage(url)           → local filename (relative to IMAGE_DIR) or nil
--   Images.localizeImages(html)         → html with remote src rewritten to local filenames
--   Images.constrainImages(html)        → html with width/height/style stripped from <img>

local DataStorage = require("datastorage")
local lfs         = require("libs/libkoreader-lfs")
local logger      = require("logger")

local IMAGE_DIR = DataStorage:getDataDir() .. "/quickrss/images"
lfs.mkdir(IMAGE_DIR)  -- no-op if already exists

-- Non-cryptographic hash → stable 8-char hex filename prefix.
local function urlHash(url)
    local h = 5381
    for i = 1, #url do
        h = ((h * 33) + url:byte(i)) % 0x100000000
    end
    return string.format("%08x", h)
end

-- Extensions KOReader's ImageWidget accepts (DocumentRegistry.image_ext).
local IMAGE_EXTS = { "jpg", "png", "gif", "webp", "svg", "tif" }

-- Identify an image by its first bytes and return a KOReader-supported
-- extension, or nil when the file is not a supported image (AVIF, HTML error
-- page, ...).  The URL's own extension is unreliable (".com", ".php", none).
local function sniffExt(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local head = f:read(512) or ""
    f:close()
    if head:sub(1, 3) == "\255\216\255" then return "jpg" end
    if head:sub(1, 4) == "\137PNG" then return "png" end
    if head:sub(1, 4) == "GIF8" then return "gif" end
    if head:sub(1, 4) == "RIFF" and head:sub(9, 12) == "WEBP" then return "webp" end
    if head:sub(1, 4) == "II*\0" or head:sub(1, 4) == "MM\0*" then return "tif" end
    if head:lower():find("<svg", 1, true) then return "svg" end
    return nil
end

-- Path of an already-cached copy of this URL (any supported extension), or nil.
local function findCached(hash)
    for _i, ext in ipairs(IMAGE_EXTS) do
        local path = IMAGE_DIR .. "/" .. hash .. "." .. ext
        local f = io.open(path, "rb")
        if f then f:close(); return hash .. "." .. ext end
    end
    return nil
end

-- Decode HTML entities in a URL extracted from an src attribute.
local function decodeUrl(url)
    return url:gsub("&amp;", "&"):gsub("&lt;", "<"):gsub("&gt;", ">")
              :gsub("&quot;", '"'):gsub("&apos;", "'")
end

-- ── Download backend ────────────────────────────────────────────────────────
local function downloadImageLuaSec(url, fpath)
    local https      = require("ssl.https")
    local ltn12      = require("ltn12")
    local socketutil = require("socketutil")

    local MAX_RETRIES = 2
    local sink, ok, code, headers

    for attempt = 1, MAX_RETRIES + 1 do
        local current_url = url
        local net_err = false
        for _ = 1, 3 do
            sink = {}
            socketutil:set_timeout(
                socketutil.LARGE_BLOCK_TIMEOUT,
                socketutil.LARGE_TOTAL_TIMEOUT
            )
            ok, code, headers = https.request{
                url  = current_url,
                sink = ltn12.sink.table(sink),
            }
            socketutil:reset_timeout()

            if not ok then
                net_err = true
                break
            end
            if code == 301 or code == 302 or code == 303
            or code == 307 or code == 308 then
                local location = headers and headers["location"]
                if not location or location == "" then
                    logger.warn("QuickRSS: redirect with no Location:", url, code)
                    return false
                end
                logger.dbg("QuickRSS: image redirect", code, "→", location)
                current_url = location
            else
                break
            end
        end

        if net_err then
            if attempt <= MAX_RETRIES then
                logger.dbg("QuickRSS: image retry", attempt, "for:", url, code)
                os.execute("sleep 1")
            else
                logger.warn("QuickRSS: image download error:", url, code)
                return false
            end
        elseif code ~= 200 then
            logger.warn("QuickRSS: image download failed:", url, "HTTP", code)
            return false
        else
            break  -- success
        end
    end

    local f = io.open(fpath, "wb")
    if not f then return false end
    local write_ok, write_err = pcall(function()
        f:write(table.concat(sink))
    end)
    f:close()
    if not write_ok then
        os.remove(fpath)
        logger.warn("QuickRSS: image write failed:", fpath, write_err)
        return false
    end
    return true
end

-- ── Public download function ─────────────────────────────────────────────────
-- Download one image URL into IMAGE_DIR.  Returns the local filename (relative
-- to IMAGE_DIR) on success, or nil on failure.  Already-cached files are
-- returned immediately without a network request.
local function downloadImage(url)
    url = decodeUrl(url)

    local hash = urlHash(url)

    -- Cache hit
    local cached = findCached(hash)
    if cached then return cached end

    -- Download to a temp name, then name the file after what it really is.
    local tmp = IMAGE_DIR .. "/" .. hash .. ".part"
    if not downloadImageLuaSec(url, tmp) then
        logger.warn("QuickRSS: image download failed:", url)
        return nil
    end
    local ext = sniffExt(tmp)
    if not ext then
        os.remove(tmp)
        logger.warn("QuickRSS: skipping unsupported image type:", url)
        return nil
    end
    local fname = hash .. "." .. ext
    if not os.rename(tmp, IMAGE_DIR .. "/" .. fname) then
        os.remove(tmp)
        return nil
    end
    logger.dbg("QuickRSS: cached image", fname, "from:", url)
    return fname
end

-- Strip width/height/style attributes from <img> tags so CSS max-width can
-- take effect.  Publishers often embed explicit pixel dimensions that make
-- images overflow the viewport regardless of what the stylesheet says.
local function constrainImages(html)
    return html:gsub("(<[Ii][Mm][Gg]%s)([^>]*)(>)", function(open, attrs, close)
        attrs = attrs:gsub('%s*width%s*=%s*"[^"]*"', "")
        attrs = attrs:gsub("%s*width%s*=%s*'[^']*'", "")
        attrs = attrs:gsub('%s*height%s*=%s*"[^"]*"', "")
        attrs = attrs:gsub("%s*height%s*=%s*'[^']*'", "")
        attrs = attrs:gsub('%s*style%s*=%s*"[^"]*"', "")
        attrs = attrs:gsub("%s*style%s*=%s*'[^']*'", "")
        return open .. attrs .. close
    end)
end

-- Rewrite every remote <img src="https?://..."> in html to a local filename
-- relative to IMAGE_DIR.  Handles both double- and single-quoted src values.
local function localizeImages(html)
    -- double-quoted src
    html = html:gsub('([Ss][Rr][Cc]%s*=%s*)"(https?://[^"]+)"', function(eq, url)
        local fname = downloadImage(url)
        return eq .. '"' .. (fname or url) .. '"'
    end)
    -- single-quoted src
    html = html:gsub("([Ss][Rr][Cc]%s*=%s*)'(https?://[^']+)'", function(eq, url)
        local fname = downloadImage(url)
        return eq .. "'" .. (fname or url) .. "'"
    end)
    return html
end

return {
    IMAGE_DIR       = IMAGE_DIR,
    downloadImage   = downloadImage,
    localizeImages  = localizeImages,
    constrainImages = constrainImages,
}
