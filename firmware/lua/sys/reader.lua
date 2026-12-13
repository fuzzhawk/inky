-- reader: paginated book reading. Position is saved per book in state/books/<file>.json.
local ui, app, decks = require("ui"), require("app"), require("decks")
local M = {}
local FONTS = { {"body", "Garamond"}, {"body_lg", "Garamond large"}, {"fell", "Fell"}, {"type", "Typewriter"}, {"ui", "Sans"} }

function M.new(path)
  local s = { name = "reader", path = path, refresh = "auto" }
  local statePath = "state/books/" .. path:gsub("^books/", "") .. ".json"

  function s:enter(resumed)
    if resumed then return end
    sys.budget(20000)                                 -- opening a large book can take a while
    local b, err = book.open(path)
    if not b then error("cannot open " .. path .. ": " .. tostring(err)) end
    self.book = b; self.titles = b:chapters()
    local st = decks.readJson(statePath) or {}
    self.ch = ui.clamp(st.ch or 1, 1, math.max(1, #self.titles)); self.pg = st.pg or 1
    self.font = st.font or sys.get("reader_font", "body")
    self:layout()
    self.pg = ui.clamp(self.pg, 1, #self.pages)
    self:save()
  end
  function s:layout()
    sys.budget(20000)
    local blocks = self.book:chapter(self.ch)
    local style = ui.style("classic", {body = self.font, heading = "body_b"})
    self.pages = ui.flow(blocks, style, {x = 36, y = 60, w = ui.W - 72, h = ui.H - 120})
    self.style = style
  end
  function s:save()
    local n = math.max(1, #self.titles)
    decks.writeJson(statePath, {ch = self.ch, pg = self.pg, font = self.font, title = self.book:title(),
      pct = ((self.ch - 1) + (self.pg - 1) / math.max(1, #self.pages)) / n, opened = sys.time()})
  end
  function s:turn(d)
    self.pg = self.pg + d
    if self.pg > #self.pages then
      if self.ch >= #self.titles then self.pg = #self.pages; app.toast("The end.") return end
      self.ch = self.ch + 1; self:layout(); self.pg = 1; app.redraw("full")
    elseif self.pg < 1 then
      if self.ch <= 1 then self.pg = 1 return end
      self.ch = self.ch - 1; self:layout(); self.pg = #self.pages; app.redraw("full")
    else app.redraw("auto") end
    self:save()
  end
  function s:draw()
    gfx.clear()
    local t = self.titles[self.ch] or ""
    gfx.text(ui.shorten(t ~= "" and t or self.book:title(), 50), 36, 20, {font = "small", width = ui.W - 150, lines = 1})
    gfx.text(self.pg .. " / " .. #self.pages, ui.W - 36, 20, {font = "small", align = "right", width = 0})
    ui.drawFlow(self.pages[self.pg] or {}, self.style)
    local n = math.max(1, #self.titles)
    local pct = ((self.ch - 1) + self.pg / math.max(1, #self.pages)) / n
    gfx.fill(36, ui.H - 30, math.floor((ui.W - 72) * pct), 3, 0); gfx.line(36, ui.H - 29, ui.W - 36, ui.H - 29, 0)
  end
  function s:menu()
    local items = {}
    for i, f in ipairs(FONTS) do items[#items + 1] = {label = "Font: " .. f[2] .. (f[1] == self.font and "  \u{2713}" or ""), act = function() self.font = f[1]; sys.set("reader_font", f[1]); self:layout(); self.pg = 1; self:save() end} end
    for i, t in ipairs(self.titles) do items[#items + 1] = {label = (i == self.ch and "\u{25B6} " or "") .. (t ~= "" and t or ("Chapter " .. i)), act = function() self.ch = i; self:layout(); self.pg = 1; self:save() end} end
    app.push(require("menu").new(self.book:title(), items))
  end
  function s:event(e)
    if e.type == "button" or e.type == "repeat" then
      if e.name == "next" then self:turn(1) return true elseif e.name == "prev" then self:turn(-1) return true end
    elseif e.type == "swipe" and (e.name == "left" or e.name == "right") then self:turn(e.name == "left" and 1 or -1) return true
    elseif e.type == "tap" then
      if e.y < 90 then self:menu() elseif e.x < ui.W // 3 then self:turn(-1) else self:turn(1) end
      return true
    elseif e.type == "longpress" then self:menu() return true end
  end
  function s:leave() if self.book then self:save() end end
  return s
end
return M
