-- QuickRSS: Miniflux backend configuration popup

local Blitbuffer      = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Config          = require("modules/data/config")
local Icons           = require("modules/ui/icons")
local Device          = require("device")
local FrameContainer  = require("ui/widget/container/framecontainer")
local Geom            = require("ui/geometry")
local InfoMessage     = require("ui/widget/infomessage")
local InputContainer  = require("ui/widget/container/inputcontainer")
local InputDialog     = require("ui/widget/inputdialog")
local MinifluxClient  = require("modules/data/miniflux_client")
local NetworkMgr      = require("ui/network/manager")
local Size            = require("ui/size")
local SpinWidget      = require("ui/widget/spinwidget")
local SR              = require("modules/ui/settings_row")
local TextWidget      = require("ui/widget/textwidget")
local TitleBar        = require("ui/widget/titlebar")
local UIManager       = require("ui/uimanager")
local VerticalGroup   = require("ui/widget/verticalgroup")
local _               = require("gettext")

local Screen = Device.screen
local PAD        = SR.PAD
local ROW_H      = SR.ROW_H
local VALUE_FACE = SR.VALUE_FACE

local MinifluxSettingsUI = InputContainer:extend{
    name     = "quickrss_miniflux_settings",
    on_close = nil,
}

function MinifluxSettingsUI:init()
    local screen_w = Screen:getWidth()
    local screen_h = Screen:getHeight()

    self.key_events = {
        Close = { { "Back" }, doc = "close Miniflux settings" },
    }

    self.s = Config.getMinifluxSettings()

    local popup_w = math.floor(screen_w * 0.9)
    local inner_w = popup_w - PAD * 2

    local title_bar = TitleBar:new{
        width            = popup_w,
        title            = Icons.FEEDS .. "  " .. _("Miniflux"),
        with_bottom_line = true,
        close_callback   = function() self:onClose() end,
        show_parent      = self,
    }
    local title_bar_h = title_bar:getSize().h

    local function makeRow(label, val_widget, on_tap)
        return SR.makeRow(inner_w, label, val_widget, on_tap)
    end

    self.mode_val = TextWidget:new{
        text = self.s.backend_mode == Config.BACKEND_MINIFLUX
            and _("Miniflux") or _("Standalone"),
        face = VALUE_FACE,
    }
    local row_mode = makeRow(_("Backend mode"), self.mode_val,
        function() self:_toggleBackend() end)

    self.url_val = TextWidget:new{
        text = (self.s.server_url ~= "" and self.s.server_url) or _("(not set)"),
        face = VALUE_FACE,
    }
    local row_url = makeRow(_("Server URL"), self.url_val,
        function() self:_editServerUrl() end)

    self.key_val = TextWidget:new{
        text = MinifluxClient.maskApiKey(self.s.api_key),
        face = VALUE_FACE,
    }
    local row_key = makeRow(_("API key"), self.key_val,
        function() self:_editApiKey() end)

    self.max_val = TextWidget:new{
        text = tostring(self.s.max_unread),
        face = VALUE_FACE,
    }
    local row_max = makeRow(_("Max unread to sync"), self.max_val,
        function() self:_openMaxSpin() end)

    self.auto_val = TextWidget:new{
        text = self.s.auto_mark_read_on_open and _("On") or _("Off"),
        face = VALUE_FACE,
    }
    local row_auto = makeRow(_("Auto mark read on open"), self.auto_val,
        function() self:_toggleAutoMark() end)

    self.test_val = TextWidget:new{
        text = _("Test connection"),
        face = VALUE_FACE,
    }
    local row_test = makeRow(_("Miniflux status"), self.test_val,
        function() self:_testConnection() end)

    self.rows_group = VerticalGroup:new{
        align = "left",
        CenterContainer:new{ dimen = Geom:new{ w = popup_w, h = ROW_H }, row_mode },
        CenterContainer:new{ dimen = Geom:new{ w = popup_w, h = ROW_H }, row_url },
        CenterContainer:new{ dimen = Geom:new{ w = popup_w, h = ROW_H }, row_key },
        CenterContainer:new{ dimen = Geom:new{ w = popup_w, h = ROW_H }, row_max },
        CenterContainer:new{ dimen = Geom:new{ w = popup_w, h = ROW_H }, row_auto },
        CenterContainer:new{ dimen = Geom:new{ w = popup_w, h = ROW_H }, row_test },
    }

    local rows_content_h = ROW_H * 6
    local popup_h        = title_bar_h + rows_content_h + 2 * Size.border.window

    local popup = FrameContainer:new{
        width      = popup_w,
        height     = popup_h,
        padding    = 0,
        margin     = 0,
        bordersize = Size.border.window,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new{
            align = "left",
            title_bar,
            self.rows_group,
        },
    }

    self[1] = CenterContainer:new{
        dimen = Geom:new{ w = screen_w, h = screen_h },
        popup,
    }

    UIManager:setDirty(self, function()
        return "ui", self.dimen
    end)
end

function MinifluxSettingsUI:_save()
    Config.saveMinifluxSettings(self.s)
end

function MinifluxSettingsUI:_toggleBackend()
    if self.s.backend_mode == Config.BACKEND_MINIFLUX then
        self.s.backend_mode = Config.BACKEND_STANDALONE
    else
        self.s.backend_mode = Config.BACKEND_MINIFLUX
    end
    self:_save()
    self.mode_val:setText(self.s.backend_mode == Config.BACKEND_MINIFLUX
        and _("Miniflux") or _("Standalone"))
    self.rows_group:resetLayout()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
end

function MinifluxSettingsUI:_editServerUrl()
    local dialog
    dialog = InputDialog:new{
        title  = _("Miniflux server URL"),
        input  = self.s.server_url,
        input_hint = "https://miniflux.example.com",
        buttons = {
            {
                { text = _("Cancel"), callback = function() UIManager:close(dialog) end },
                { text = _("Save"), is_enter_default = true, callback = function()
                    local val = dialog:getInputText()
                    self.s.server_url = MinifluxClient.normalizeServerUrl(val or "")
                    self:_save()
                    self.url_val:setText(
                        self.s.server_url ~= "" and self.s.server_url or _("(not set)"))
                    self.rows_group:resetLayout()
                    UIManager:setDirty(self, function() return "ui", self.dimen end)
                    UIManager:close(dialog)
                end },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function MinifluxSettingsUI:_editApiKey()
    local dialog
    dialog = InputDialog:new{
        title  = _("Miniflux API key"),
        input  = "",
        input_hint = _("Paste API key (hidden after save)"),
        buttons = {
            {
                { text = _("Cancel"), callback = function() UIManager:close(dialog) end },
                { text = _("Save"), is_enter_default = true, callback = function()
                    local val = dialog:getInputText()
                    if val and val ~= "" then
                        self.s.api_key = val:match("^%s*(.-)%s*$")
                        self:_save()
                        self.key_val:setText(MinifluxClient.maskApiKey(self.s.api_key))
                        self.rows_group:resetLayout()
                        UIManager:setDirty(self, function() return "ui", self.dimen end)
                    end
                    UIManager:close(dialog)
                end },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

function MinifluxSettingsUI:_openMaxSpin()
    UIManager:show(SpinWidget:new{
        title_text      = _("Max unread entries"),
        info_text       = _("How many unread articles to download per sync"),
        value           = self.s.max_unread,
        value_min       = 10,
        value_max       = 500,
        value_step      = 10,
        value_hold_step = 50,
        default_value   = 100,
        callback = function(spin)
            self.s.max_unread = spin.value
            self:_save()
            self.max_val:setText(tostring(spin.value))
            self.rows_group:resetLayout()
            UIManager:setDirty(self, function() return "ui", self.dimen end)
        end,
    })
end

function MinifluxSettingsUI:_toggleAutoMark()
    self.s.auto_mark_read_on_open = not self.s.auto_mark_read_on_open
    self:_save()
    self.auto_val:setText(self.s.auto_mark_read_on_open and _("On") or _("Off"))
    self.rows_group:resetLayout()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
end

function MinifluxSettingsUI:_testConnection()
    local s = self.s
    if s.server_url == "" or s.api_key == "" then
        UIManager:show(InfoMessage:new{
            text = _("Set the server URL and API key first."),
            timeout = 3,
        })
        return
    end

    local function runTest()
        self.test_val:setText(_("Testing…"))
        self.rows_group:resetLayout()
        UIManager:setDirty(self, function() return "ui", self.dimen end)
        UIManager:forceRePaint()

        local ok, result = MinifluxClient.testConnection(s.server_url, s.api_key)
        if ok then
            UIManager:show(InfoMessage:new{
                text = _("Connected as") .. " " .. tostring(result),
                timeout = 4,
            })
            self.test_val:setText(_("OK"))
        else
            UIManager:show(InfoMessage:new{
                text = _("Connection failed") .. ":\n" .. tostring(result),
                timeout = 5,
            })
            self.test_val:setText(_("Failed"))
        end
        self.rows_group:resetLayout()
        UIManager:setDirty(self, function() return "ui", self.dimen end)
    end

    if NetworkMgr:isConnected() then
        runTest()
    else
        NetworkMgr:runWhenOnline(runTest)
    end
end

function MinifluxSettingsUI:onClose()
    UIManager:close(self)
end

function MinifluxSettingsUI:onCloseWidget()
    UIManager:setDirty(nil, function()
        return "ui", self.dimen
    end)
    if self.on_close then self.on_close() end
end

return MinifluxSettingsUI