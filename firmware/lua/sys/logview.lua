-- logview: the system log (newest first). Tap the top bar to change the minimum level.
local ui, app = require("ui"), require("app")
local M = {}
local LEVELS = {"all", "info", "warnings", "errors"}
function M.new()
  local s = { name = "log", refresh = "partial", page = 1, level = 1 }
  function s:enter() self.lines = log.lines(0, self.level - 1, 400) end
  function s:draw()
    gfx.clear()
    gfx.fill(0, 0, ui.W, 52, 0)
    gfx.text("Log \u{00B7} " .. LEVELS[self.level], 20, 14, {font = "ui_bold", color = 255})
    gfx.text("tap here to filter", ui.W - 20, 18, {font = "small", color = 255, align = "right", width = 0})
    ui.target(0, 0, ui.W, 52, "level")
    local per = 34; local n = #self.lines
    local pages = math.max(1, math.ceil(n / per)); self.page = ui.clamp(self.page, 1, pages)
    local y = 62
    local last = n - (self.page - 1) * per
    for i = last, math.max(1, last - per + 1), -1 do
      local l = self.lines[i]
      local mark = (l.level == "E" or l.level == "F") and "\u{2717} " or l.level == "W" and "! " or ""
      gfx.text(mark .. string.format("%d.%03d %s: %s", l.ms // 1000, l.ms % 1000, l.tag, l.msg), 10, y, {font = "small", width = ui.W - 20, lines = 1})
      y = y + 21
    end
    gfx.text(string.format("page %d of %d \u{00B7} Next: older \u{00B7} Prev: newer", self.page, pages), 0, ui.H - 26, {font = "small", align = "center", width = ui.W})
  end
  function s:event(e)
    if e.type == "tap" and ui.hit(e.x, e.y) == "level" then
      self.level = self.level % #LEVELS + 1; self.page = 1; self:enter(); app.redraw() return true
    elseif e.type == "tap" then
      local l = self.lines[#self.lines - (self.page - 1) * 34 - (e.y - 62) // 21]
      if l then app.toast(l.text, 10000) end
      return true
    elseif (e.type == "button" or e.type == "repeat") and (e.name == "next" or e.name == "prev") then
      self.page = self.page + (e.name == "next" and 1 or -1); app.redraw() return true
    end
  end
  return s
end
return M
