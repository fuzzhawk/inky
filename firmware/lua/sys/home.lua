-- home: the title page. A daily sigil and moon, an epigraph, the Library and the Decks.
local ui, app, art, decks = require("ui"), require("app"), require("art"), require("decks")
local M = {}

local function epigraph(day)
  local list = decks.readJson("sys/data/epigraphs.json")
  if type(list) ~= "table" or #list == 0 then return nil end
  return list[(day % #list) + 1]
end

function M.new()
  local s = { name = "home", refresh = "auto", focus = 1, deckPage = 1 }

  function s:enter(resumed)
    self.decks = decks.list(true)
    self.books = require("library").recent(2)
    -- unread counts are worked out in draw, only for the decks on the page shown (each reads a progress file)
    if resumed then app.redraw("full") end
  end

  function s:draw()
    gfx.clear()
    local W = ui.W
    local now = sys.time(); local d = sys.date()
    local day = math.floor(now / 86400)
    -- masthead: date, moon, sigil of the day
    local dateStr = d.valid and sys.date("%A \u{00B7} %e %B") or "inky"
    gfx.text(dateStr, 24, 18, {font = "fell_i"})
    ui.statusline(22, nil, ui.clock() .. "  " .. ui.battery())
    local ph = art.moonPhase(now)
    art.moon(W - 92, 52, 64, 64, {phase = ph})
    gfx.text(art.moonName(ph), W - 60, 120, {font = "small", align = "center", width = 0})
    art.sigil(16, 48, 96, 96, {seed = "day" .. day, ring = true})
    gfx.text("inky", 0, 62, {font = "fraktur_title", align = "center", width = W})
    local ep = epigraph(day)
    local y = 150
    if ep then
      local _, h = gfx.text(ep.text, 50, y, {font = "fell_i", width = W - 100, align = "center", lines = 4})
      y = y + h + 2
      if ep.by then gfx.text("\u{2014} " .. ep.by, 50, y, {font = "small", width = W - 100, align = "right"}); y = y + 22 end
    end
    y = math.max(y + 8, 236)

    self.items = {}
    local function item(id, data, x, yy, w, h)
      self.items[#self.items + 1] = {id = id, data = data, x = x, y = yy, w = w, h = h}
      ui.target(x, yy, w, h, id, data)
      if #self.items == self.focus then gfx.poly({x - 14, yy + h // 2 - 7, x - 4, yy + h // 2, x - 14, yy + h // 2 + 7}, 0, true) end
    end

    -- Library
    ui.divider(y + 12, "\u{2766}", 24, W - 48)
    gfx.fill(W // 2 - 70, y, 140, 26, 255)
    gfx.text("LIBRARY", 0, y + 1, {font = "fell_sc", align = "center", width = W})
    y = y + 40
    if #self.books == 0 then
      gfx.text("No books yet. Send EPUB, TXT or PDF files from the phone app.", 34, y, {font = "body_i", width = W - 68}); y = y + 54
    else
      for _, b in ipairs(self.books) do
        gfx.text(ui.shorten(b.title, 60), 34, y, {font = "body", width = W - 110, lines = 1})
        if b.pct then
          gfx.rect(W - 84, y + 8, 60, 10, 0, 1); gfx.fill(W - 84, y + 8, math.floor(60 * b.pct), 10, 0)
        end
        item("book", b, 30, y - 4, W - 60, 34); y = y + 36
      end
    end
    gfx.text("all books \u{203A}", W - 24, y, {font = "body_i", align = "right", width = 0})
    item("library", nil, W - 160, y - 4, 136, 30); y = y + 40

    -- Decks
    ui.divider(y + 12, "\u{2726}", 24, W - 48)
    gfx.fill(W // 2 - 60, y, 120, 26, 255)
    gfx.text("DECKS", 0, y + 1, {font = "fell_sc", align = "center", width = W})
    y = y + 44
    local rowH = 74
    local fit = math.max(1, (ui.H - 70 - y) // rowH)
    local list = self.decks
    local pages = math.max(1, math.ceil(#list / fit))
    self.deckPage = ui.clamp(self.deckPage, 1, pages)
    if #list == 0 then gfx.text("No decks found. Sync from the phone app.", 34, y, {font = "body_i", width = W - 68}) end
    for i = (self.deckPage - 1) * fit + 1, math.min(#list, self.deckPage * fit) do
      local dk = list[i]
      if dk.unseen == nil then dk.unseen = decks.unseen(dk) end
      local st = ui.style(dk.style)
      gfx.text(dk.mark or st.mark, 34, y + 6, {font = "symbols"})
      gfx.text(dk.title, 76, y, {font = st.heading, width = W - 150, lines = 1})
      local sub = (dk.subtitle and (dk.subtitle .. " \u{00B7} ") or "") .. (dk.week and (dk.week .. " \u{00B7} ") or "") .. dk.groups .. " groups"
      if dk.unseen and dk.unseen > 0 then sub = sub .. " \u{00B7} " .. dk.unseen .. " unread" end
      gfx.text(sub, 76, y + 36, {font = "small", width = W - 150, lines = 1})
      if dk.unseen and dk.unseen > 0 then gfx.circle(W - 40, y + 24, 6, 0, true) end
      item("deck", dk, 30, y - 4, W - 60, rowH - 8)
      y = y + rowH
    end
    if pages > 1 then
      ui.dots(pages, self.deckPage, W // 2, ui.H - 76)
      ui.target(0, ui.H - 96, W // 2, 40, "deckprev"); ui.target(W // 2, ui.H - 96, W // 2, 40, "decknext")
    end

    -- footer
    gfx.line(24, ui.H - 52, W - 24, ui.H - 52, 0)
    local fx = {{"\u{2699} settings", "settings"}, {"\u{260D} phone", "phone"}, {"\u{2630} log", "log"}}
    for i, f in ipairs(fx) do
      local x = 24 + (i - 1) * (W - 48) // 3
      gfx.text(f[1], x, ui.H - 40, {font = "ui", width = (W - 48) // 3, align = "center"})
      item(f[2], nil, x, ui.H - 46, (W - 48) // 3, 40)
    end
    self.focus = ui.clamp(self.focus, 1, #self.items)
  end

  function s:open(id, data)
    if id == "deck" then app.push(require("deckview").new(data))
    elseif id == "book" then require("library").open(data.path)
    elseif id == "library" then app.push(require("library").new())
    elseif id == "settings" then app.push(require("settings").new())
    elseif id == "phone" then app.push(require("phone").new())
    elseif id == "log" then app.push(require("logview").new())
    elseif id == "deckprev" then self.deckPage = self.deckPage - 1; app.redraw()
    elseif id == "decknext" then self.deckPage = self.deckPage + 1; app.redraw() end
  end

  function s:event(e)
    if e.type == "tap" then
      local id, data = ui.hit(e.x, e.y)
      if id then self:open(id, data) return true end
    elseif e.type == "button" or e.type == "repeat" then
      if e.name == "next" then self.focus = self.focus % #self.items + 1; app.redraw("fast") return true
      elseif e.name == "prev" then self.focus = (self.focus - 2) % #self.items + 1; app.redraw("fast") return true
      elseif e.name == "home" and e.type == "button" then local it = self.items[self.focus]; if it then self:open(it.id, it.data) end return true end
    elseif e.type == "swipe" and (e.name == "left" or e.name == "right") then
      self.deckPage = self.deckPage + (e.name == "left" and 1 or -1); app.redraw() return true
    end
  end
  return s
end
return M
