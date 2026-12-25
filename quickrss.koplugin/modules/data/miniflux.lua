-- QuickRSS: Miniflux backend integration (sync + local read state)

local Cache          = require("modules/data/cache")
local Config         = require("modules/data/config")
local MinifluxClient = require("modules/data/miniflux_client")
local Queue          = require("modules/data/miniflux_queue")
local logger         = require("logger")

local Miniflux = {}

function Miniflux.isEnabled()
    local s = Config.getMinifluxSettings()
    return s.backend_mode == "miniflux"
end

-- Merge freshly synced unread articles with saved articles from the previous cache.
function Miniflux.reconcileArticles(fetched, previous)
    local by_id = {}
    for _, art in ipairs(fetched or {}) do
        if art.miniflux_id then
            by_id[tostring(art.miniflux_id)] = art
        end
    end

    local merged = {}
    for _, art in ipairs(fetched or {}) do
        table.insert(merged, art)
    end

    for _, art in ipairs(previous or {}) do
        if art.saved then
            if art.miniflux_id and by_id[tostring(art.miniflux_id)] then
                -- already in unread fetch; ensure saved flag on synced copy
                by_id[tostring(art.miniflux_id)].saved = true
            else
                table.insert(merged, art)
            end
        end
    end
    return merged
end

-- Remove articles that were marked read locally (pending or applied) and prune list.
function Miniflux.removeReadArticles(articles)
    local kept = {}
    for _, art in ipairs(articles or {}) do
        if art.saved or not art.read then
            table.insert(kept, art)
        end
    end
    return kept
end

-- Sync: flush queue first, then pull unread entries. Returns articles, errors[].
function Miniflux.sync(settings, on_status)
    settings = settings or Config.getMinifluxSettings()
    local server = settings.server_url
    local api_key = settings.api_key
    local max_unread = settings.max_unread

    if on_status then on_status("Flushing pending changes…") end
    local ok_flush, flush_err = MinifluxClient.flushQueue(server, api_key)
    if ok_flush == false then
        logger.info("QuickRSS: queue flush deferred:", flush_err)
    end

    if on_status then on_status("Fetching unread from Miniflux…") end
    local fetched, fetch_err = MinifluxClient.fetchUnreadEntries(
        server, api_key, max_unread)
    if not fetched then
        return nil, { fetch_err or "Fetch failed" }
    end

    local previous = Cache.loadArticles(999999)
    local merged = Miniflux.reconcileArticles(fetched, previous)

    -- Carry image paths from previous sync for same entry id or link
    local prev_by_id, prev_by_link = {}, {}
    for _, art in ipairs(previous) do
        if art.miniflux_id then
            prev_by_id[tostring(art.miniflux_id)] = art
        end
        if art.link and art.link ~= "" then
            prev_by_link[art.link] = art
        end
    end
    for _, art in ipairs(merged) do
        local cached = art.miniflux_id and prev_by_id[tostring(art.miniflux_id)]
            or prev_by_link[art.link]
        if cached then
            if cached.image_path then art.image_path = cached.image_path end
            if cached.saved then art.saved = true end
            if cached.content and not art.content:find("<[Ii][Mm][Gg]")
                and cached.content:find("<[Ii][Mm][Gg]") then
                -- prefer localized content from cache
                art.content = cached.content
            end
        end
    end

    merged = Miniflux.removeReadArticles(merged)
    return merged, {}
end

-- Apply read/unread from the UI; persists queue and optionally removes from list.
function Miniflux.applyReadState(article, articles, want_read, opts)
    opts = opts or {}
    if not Miniflux.isEnabled() or not article or not article.miniflux_id then
        if article then article.read = want_read end
        if articles then Cache.saveArticles(articles) end
        return
    end

    local settings = Config.getMinifluxSettings()
    article.read = want_read
    Queue.enqueue(article.miniflux_id, want_read and "read" or "unread")

    local ok = MinifluxClient.flushQueue(settings.server_url, settings.api_key)
    if not ok then
        logger.dbg("QuickRSS: read state queued for next sync")
    end

    if want_read and not article.saved then
        Miniflux.removeArticleFromList(article, articles)
    elseif articles then
        Cache.saveArticles(articles)
    end

    if opts.prune_assets and articles then
        Cache.cleanOrphanedImages(articles)
    end
end

function Miniflux.removeArticleFromList(article, articles)
    if not articles then return end
    for i = #articles, 1, -1 do
        if articles[i] == article
        or (article.miniflux_id and articles[i].miniflux_id == article.miniflux_id) then
            if articles[i].image_path then
                pcall(os.remove, articles[i].image_path)
            end
            if not articles[i].saved then
                table.remove(articles, i)
            else
                articles[i].read = true
            end
            break
        end
    end
    Cache.saveArticles(articles)
    Cache.cleanOrphanedImages(articles)
end

function Miniflux.markReadOnOpen(article, articles)
    local settings = Config.getMinifluxSettings()
    if not settings.auto_mark_read_on_open then return end
    if article.read then return end
    Miniflux.applyReadState(article, articles, true, { prune_assets = true })
end

return Miniflux