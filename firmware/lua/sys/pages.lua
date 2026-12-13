-- pages: a page-image book, as the phone app renders a PDF: books/<name>.pages/ holding book.json
-- {"title": ..., "pages": N, "source": "name.pdf"} and p0001.ib .. pNNNN.ib (1-bit, 480x800).
-- Next/Prev or a tap on the right/left of the page turns; long-press or a tap at the top opens the menu.
local ui, app, decks = require("ui"), require("app"), require("decks")
local M = {}

function M.new(path)
  local name = path:match("([^/]+)%.pages$") or path
  local s = { name = "pages", refresh = "auto" }
  function s:enter(resumed)
    if resumed then return end
    self.meta = decks.readJson(path .. "/book.json") or {}
    self.n = tonumber(self.meta.pages) or 0
    if self.n == 0 then   -- no manifest: count the pages
      for _, e in ipairs(fs.list(path)) do if e.name:match("^p%d+%.ib$") then self.n = self.n + 1 end end
    end
    self.st = decks.readJson("state/books/" .. name .. ".pages.json") or {}
    self.pg = ui.clamp(self.st.pg or 1, 1, math.max(1, self.n))
    self.turns = 0
    app.redraw("full")
  end
  function s:save()
    self.st.pg, self.st.title = self.pg, self.meta.title or name
    self.st.pct, self.st.opened = self.n > 0 and self.pg / self.n or 0, sys.time()
    decks.writeJson("state/books/" .. name .. ".pages.json", self.st)
  end
  function s:turn(d)
    local p = ui.clamp(self.pg + d, 1, math.max(1, self.n))
    if p == self.pg then return end
    self.pg = p; self.turns = self.turns + 1
    -- page images ghost more than text: a full refresh every 6 turns
    app.redraw(self.turns % 6 == 0 and "full" or "partial")
    if self.turns % 5 == 0 then self:save() end
  end
  function s:draw()
    gfx.clear()
    if self.n == 0 then
      gfx.text("This page book is empty.\n\nSend the PDF again from the phone app.", 40, 300, {font = "body", width = ui.W - 80, align = "center"})
      return
    end
    local f = string.format("%s/p%04d.ib", path, self.pg)
    local ok, err = pcall(gfx.image, f, 0, 0, {w = ui.W, h = ui.H, fit = "contain"})
    if not ok then
      log.warn("pages: " .. tostring(err))
      gfx.text("Page " .. self.pg .. " is missing.", 40, 360, {font = "body", width = ui.W - 80, align = "center"})
    end
  end
  function s:menu()
    local items = {
      {label = string.format("Page %d of %d", self.pg, self.n), act = function() end, keep = true},
      {label = "First page", act = function() self.pg = 1; app.redraw("full") end},
      {label = "Back 10 pages", act = function() self:turn(-10) end},
      {label = "Forward 10 pages", act = function() self:turn(10) end},
      {label = "Last page", act = function() self.pg = self.n; app.redraw("full") end},
      {label = "Close the book", act = function() app.pop() end},
    }
    app.push(require("menu").new(self.meta.title or name, items))
  end
  function s:event(e)
    if e.type == "button" and e.name == "next" then self:turn(1) return true end
    if e.type == "button" and e.name == "prev" then self:turn(-1) return true end
    if e.type == "swipe" and (e.name == "left" or e.name == "right") then self:turn(e.name == "left" and 1 or -1) return true end
    if e.type == "longpress" or (e.type == "tap" and e.y < 90) then self:menu() return true end
    if e.type == "tap" then self:turn(e.x < ui.W / 3 and -1 or 1) return true end
  end
  function s:leave() self:save() end
  return s
end
return M
