-- menu: a paged list of choices. items = { {label=, act=function, keep=bool}, ... }
local ui, app = require("ui"), require("app")
local M = {}
function M.new(title, items, opts)
  opts = opts or {}
  local s = { name = "menu", page = 1, refresh = "partial" }
  local per = 11
  function s:draw()
    gfx.clear()
    gfx.text(title or "", 30, 26, {font = "fell_sc", width = ui.W - 60, lines = 1})
    gfx.line(30, 66, ui.W - 30, 66, 0, 2)
    local pages = math.max(1, math.ceil(#items / per)); self.page = ui.clamp(self.page, 1, pages)
    local y = 84
    for i = (self.page - 1) * per + 1, math.min(#items, self.page * per) do
      gfx.text(items[i].label, 40, y + 12, {font = items[i].font or "ui", width = ui.W - 80, lines = 1})
      gfx.line(40, y + 54, ui.W - 40, y + 54, 170)
      ui.target(30, y, ui.W - 60, 56, "item", i)
      y = y + 60
    end
    if pages > 1 then ui.dots(pages, self.page, ui.W // 2, ui.H - 34) end
  end
  function s:event(e)
    if e.type == "tap" then
      local id, i = ui.hit(e.x, e.y)
      if id == "item" then
        local it = items[i]
        if not it.keep then app.pop() end
        if it.act then it.act() end
        app.redraw("partial")
        return true
      end
    elseif (e.type == "button" and (e.name == "next" or e.name == "prev")) or e.type == "swipe" then
      self.page = self.page + ((e.name == "next" or e.name == "left") and 1 or -1); app.redraw() return true
    end
  end
  return s
end
return M
