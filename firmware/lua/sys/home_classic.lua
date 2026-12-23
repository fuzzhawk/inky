-- home_classic: the manuscript title page. A daily sigil and moon, an epigraph, the Library and the Decks. (skin "classic")
local ui, app, art, decks = require("ui"), require("app"), require("art"), require("decks")
local M = {}

local function epigraph(day)
  local list = decks.readJson("sys/data/epigraphs.json")
  if type(list) ~= "table" or #list == 0 then return nil end
  return list[(day % #list) + 1]
end

function M.new()
  local s = { name = "home", refresh = "auto", focus = 1 }

  function s:enter(resumed)
    self.decks = decks.list(true)
    self.shelves = decks.shelves(self.decks)
    self.continue, self.continueAt = nil, nil
    local byId = {}; for _, d in ipairs(self.decks) do byId[d.id] = d end
    for _, id in ipairs(decks.recent()) do
      if byId[id] then
        local d, p = byId[id], decks.progress(id)
        self.continue = d
        self.continueAt = "group " .. ui.clamp(p.s, 1, math.max(1, #d.sids)) .. " of " .. #d.sids
        break
      end
    end
    self.books = require("library").recent(2)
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

    -- Decks: the one you were reading, then a tile per shelf (the full list is in browse.lua)
    ui.divider(y + 12, "\u{2726}", 24, W - 48)
    gfx.fill(W // 2 - 60, y, 120, 26, 255)
    gfx.text("DECKS", 0, y + 1, {font = "fell_sc", align = "center", width = W})
    y = y + 44
    if #self.decks == 0 then
      gfx.text("No decks found. Sync from the phone app.", 34, y, {font = "body_i", width = W - 68}); y = y + 40
    end
    local last = self.continue
    if last then
      local st = ui.style(last.style)
      gfx.text(last.mark or st.mark or "\u{2726}", 34, y + 6, {font = "symbols"})
      gfx.text(last.title, 76, y, {font = "fell_sc", width = W - 150, lines = 1})
      gfx.text("continue \u{00B7} " .. (self.continueAt or ""), 76, y + 34, {font = "small", width = W - 150, lines = 1})
      gfx.text("\u{203A}", W - 34, y + 10, {font = "fell_title", align = "right", width = 0})
      item("deck", last, 30, y - 4, W - 60, 62)
      y = y + 70
    end
    local cols, gap = 2, 12
    local tw, th = (W - 60 - gap) // cols, 66
    for i, sh in ipairs(self.shelves) do
      local x = 30 + ((i - 1) % cols) * (tw + gap)
      if y + th > ui.H - 60 then break end
      gfx.rect(x, y, tw, th, 0, 1)
      gfx.text(sh.mark, x + 10, y + 18, {font = "symbols"})
      local name = gfx.measure(sh.name, {font = "fell_sc"}) <= tw - 52 and sh.name or sh.short
      gfx.text(name, x + 46, y + 6, {font = "fell_sc", width = tw - 52, lines = 1})
      gfx.text(#sh.decks .. (#sh.decks == 1 and " deck" or " decks"), x + 46, y + 40, {font = "small", width = tw - 52, lines = 1})
      item("shelf", sh.name, x, y, tw, th)
      if i % cols == 0 or i == #self.shelves then y = y + th + gap end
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
    elseif id == "shelf" then app.push(require("browse").new(data)) end
  end

  function s:event(e)
    if e.type == "tap" then
      local id, data = ui.hit(e.x, e.y)
      if id then self:open(id, data) return true end
    elseif e.type == "button" or e.type == "repeat" then
      if e.name == "next" then self.focus = self.focus % #self.items + 1; app.redraw("fast") return true
      elseif e.name == "prev" then self.focus = (self.focus - 2) % #self.items + 1; app.redraw("fast") return true
      elseif e.name == "home" and e.type == "button" then local it = self.items[self.focus]; if it then self:open(it.id, it.data) end return true end
    elseif e.type == "swipe" and e.name == "left" then
      app.push(require("browse").new()) return true
    end
  end
  return s
end
return M
