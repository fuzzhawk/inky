-- home_cyber: a cyberdeck console for the home screen (skin "cyber", see home.lua).
-- Status bars across the top, then numbered panels: RESUME (the deck you were in), LIBRARY, DECKS (shelves as
-- directories) and PROGRAMS (every deck on the Games shelf, one tap each). Function keys along the bottom.
-- Next/Prev move a cursor (inverted) through everything tappable; Home opens it. Swipe left for all decks.
local ui, app, art, decks = require("ui"), require("app"), require("art"), require("decks")
local M = {}

local W, H = ui.W, ui.H
local PAD = 14
local GAMES = "games"                       -- the shelf shown as PROGRAMS (by name, case ignored)

-- a box with its top-right corner cut off, the cyberdeck's one shape
local function chamfer(x, y, w, h, cut, col, filled, thick)
  gfx.poly({x, y, x + w - cut, y, x + w, y + cut, x + w, y + h, x, y + h}, col or 0, filled, thick)
end

-- panel frame with a numbered tab: [01 RESUME]---------------\
local function panel(n, label, x, y, w, h, right)
  chamfer(x, y + 9, w, h - 9, 14, 0, false, 1)
  local tag = string.format("%02d %s", n, label)
  local tw = gfx.measure(tag, {font = "mono"}) + 16
  gfx.fill(x + 10, y, tw, 19, 0)
  gfx.text(tag, x + 18, y + 1, {font = "mono", color = 255})
  if right then
    local rw = gfx.measure(right, {font = "mono"}) + 12
    gfx.fill(x + w - rw - 22, y + 2, rw, 15, 255)
    gfx.text(right, x + w - 22 - 6, y + 1, {font = "mono", align = "right", width = 0})
  end
end

-- [#####-----] style bar
local function bar(x, y, w, h, frac)
  gfx.rect(x, y, w, h, 0, 1)
  local n = math.max(1, (w - 4) // 6)
  local on = math.floor(n * ui.clamp(frac or 0, 0, 1) + 0.5)
  for i = 0, n - 1 do
    local bx = x + 3 + i * 6
    if i < on then gfx.fill(bx, y + 3, 4, h - 6, 0) else gfx.pixel(bx + 1, y + h // 2, 0) end
  end
end

local function upper(s) return (tostring(s or ""):upper()) end

local function uptime(sec)
  local h, m = sec // 3600, (sec % 3600) // 60
  return h > 0 and string.format("%dh%02d", h, m) or string.format("%dm", m)
end

function M.new()
  local s = { name = "home", refresh = "auto", focus = 1, cursor = false }

  function s:enter(resumed)
    self.decks = decks.list(true)
    self.shelves = decks.shelves(self.decks)
    self.games, self.dirs = nil, {}
    for _, sh in ipairs(self.shelves) do
      if sh.name:lower() == GAMES then self.games = sh else self.dirs[#self.dirs + 1] = sh end
    end
    self.continue, self.continueAt = nil, nil
    local byId = {}; for _, d in ipairs(self.decks) do byId[d.id] = d end
    for _, id in ipairs(decks.recent()) do
      local d = byId[id]
      if d then
        local p = decks.progress(id)
        self.continue, self.continueAt = d, {ui.clamp(p.s, 1, math.max(1, #d.sids)), math.max(1, #d.sids)}
        break
      end
    end
    self.books = require("library").recent(2)
    if resumed then app.redraw("full") end
  end

  function s:draw()
    gfx.clear()
    self.items = {}
    local function item(id, data, x, y, w, h)
      self.items[#self.items + 1] = {id = id, data = data, x = x, y = y, w = w, h = h}
      ui.target(x, y, w, h, id, data)
    end
    local now, d = sys.time(), sys.date()

    -- header: black band, name, build, a barcode, the clock
    gfx.fill(0, 0, W, 58, 0)
    gfx.text("INKY", PAD, 6, {font = "term_lg", color = 255})
    local u = sys.update and sys.update() or nil
    local ver = u and ("SYS " .. u.system.version .. " R" .. u.system.seq) or ("SYS " .. sys.version())
    gfx.text("//DECK", PAD + 76, 10, {font = "term", color = 255})
    gfx.text(ver, PAD + 76, 34, {font = "mono", color = 255})
    local r = ui.rng(ui.hash("barcode" .. ver))
    local bx = 236
    while bx < 330 do local bw = r(3); gfx.fill(bx, 12, bw, 34, 255); bx = bx + bw + r(3) + 1 end
    gfx.text(ui.clock(), W - PAD, 6, {font = "term_lg", color = 255, align = "right", width = 0})

    -- status strip: battery cells, link, memory, uptime
    local y = 64
    local pct, chg = sys.battery()
    gfx.text("PWR", PAD, y, {font = "mono"})
    gfx.rect(PAD + 36, y + 2, 52, 16, 0, 1); gfx.fill(PAD + 88, y + 6, 3, 8, 0)
    for i = 0, 4 do if pct > i * 20 then gfx.fill(PAD + 39 + i * 10, y + 5, 8, 10, 0) end end
    gfx.text(pct .. "%" .. (chg and "+" or ""), PAD + 96, y, {font = "mono"})
    local ns = net.status()
    local link = ns.on and (ns.ap and "AP" or "WIFI") or "OFF"
    local used, _, limit = sys.mem()
    local st = sys.stats()
    gfx.text(string.format("NET %s  MEM %d%%  UP %s", link, used * 100 // math.max(1, limit), uptime(st.uptime)),
             W - PAD, y, {font = "mono", align = "right", width = 0})
    y = y + 24
    gfx.line(PAD, y, W - PAD, y, 0)
    for x = PAD, W - PAD, 6 do gfx.pixel(x, y + 3, 0) end
    -- date and moon
    local ph = art.moonPhase(now)
    local date = d.valid and upper(sys.date("%Y-%m-%d // %a")) or "CLOCK NOT SET"
    gfx.text(date, PAD, y + 8, {font = "term"})
    art.moon(W - PAD - 26, y + 8, 24, 24, {phase = ph})
    gfx.text("LUNA " .. upper(art.moonName(ph)), W - PAD - 34, y + 8, {font = "term", align = "right", width = 0})
    y = y + 42

    local x0, pw, n = PAD, W - 2 * PAD, 0
    -- 01 RESUME
    if self.continue then
      n = n + 1
      local c = self.continue
      panel(n, "RESUME", x0, y, pw, 76, string.format("GRP %d/%d", self.continueAt[1], self.continueAt[2]))
      local stl = ui.style(c.style)
      gfx.text(c.mark or stl.mark or "\u{2726}", x0 + 14, y + 30, {font = "symbols"})
      gfx.text(c.title, x0 + 56, y + 24, {font = "term_lg", width = pw - 120, lines = 1})
      bar(x0 + 56, y + 60, pw - 120, 10, (self.continueAt[1] - 1) / math.max(1, self.continueAt[2]))
      gfx.text("\u{25B6}", x0 + pw - 34, y + 34, {font = "ui"})
      item("deck", c, x0 + 2, y + 12, pw - 4, 62)
      y = y + 84
    end

    -- 02 LIBRARY
    n = n + 1
    local lh = #self.books == 0 and 52 or 30 + #self.books * 30
    panel(n, "LIBRARY", x0, y, pw, lh, "ALL \u{00BB}")
    item("library", nil, x0 + pw - 110, y - 2, 110, 24)
    local ly = y + 24
    if #self.books == 0 then
      gfx.text("NO BOOKS // SEND EPUB TXT PDF FROM PHONE", x0 + 14, ly, {font = "mono", width = pw - 28, lines = 1})
    else
      for _, b in ipairs(self.books) do
        gfx.text("\u{203A} " .. b.title, x0 + 14, ly, {font = "term", width = pw - 150, lines = 1})
        if b.pct then
          bar(x0 + pw - 128, ly + 6, 80, 12, b.pct)
          gfx.text(math.floor(b.pct * 100) .. "%", x0 + pw - 12, ly + 1, {font = "mono", align = "right", width = 0})
        end
        item("book", b, x0 + 4, ly - 3, pw - 8, 28)
        ly = ly + 30
      end
    end
    y = y + lh + 8

    -- 03 DECKS: one row per shelf, like a directory listing
    if #self.dirs > 0 then
      n = n + 1
      local rows = math.ceil(#self.dirs / 2)
      local dh = 28 + rows * 32
      panel(n, "DECKS", x0, y, pw, dh, #self.decks - (self.games and #self.games.decks or 0) .. " FILES")
      local cw = (pw - 28) // 2
      for i, sh in ipairs(self.dirs) do
        local cx = x0 + 14 + ((i - 1) % 2) * (cw + 0)
        local cy = y + 24 + ((i - 1) // 2) * 32
        gfx.text(sh.mark, cx, cy + 2, {font = "symbols_sm"})
        gfx.text("/" .. upper(sh.short), cx + 26, cy, {font = "term", width = cw - 70, lines = 1})
        gfx.text(tostring(#sh.decks), cx + cw - 10, cy + 3, {font = "mono", align = "right", width = 0})
        item("shelf", sh.name, cx - 4, cy - 3, cw - 2, 30)
      end
      y = y + dh + 8
    end

    -- 04 PROGRAMS: every game, as many as fit
    local footer = H - 50
    if self.games and #self.games.decks > 0 then
      n = n + 1
      local list = self.games.decks
      local cols, gap = 4, 5
      local tw = (pw - 20 - (cols - 1) * gap) // cols
      local avail = footer - 8 - (y + 26)
      local rows = math.ceil(#list / cols)
      local th = math.min(64, (avail - (rows - 1) * gap) // math.max(1, rows))
      local shown = #list
      if th < 42 then                      -- too many to fit: as many rows as fit, last tile is "MORE"
        th = 42; rows = math.max(1, (avail + gap) // (th + gap)); shown = rows * cols - 1
      end
      panel(n, "PROGRAMS", x0, y, pw, 30 + rows * (th + gap), #list .. " LOADED")
      local gy = y + 26
      local function tile(i, mark, name, id, data)
        local tx = x0 + 10 + ((i - 1) % cols) * (tw + gap)
        local ty = gy + ((i - 1) // cols) * (th + gap)
        chamfer(tx, ty, tw, th, 8, 0, false, 1)
        gfx.text(mark, tx, ty + (th - 44) // 2 + 2, {font = "symbols_sm", align = "center", width = tw})
        gfx.text(name, tx + 2, ty + th - 21, {font = "mono", align = "center", width = tw - 4, lines = 1})
        item(id, data, tx, ty, tw, th)
      end
      for i = 1, math.min(shown, #list) do
        local g = list[i]
        local short = g.short or (g.id:gsub("^arcade%-", ""))
        tile(i, g.mark or "\u{2680}", upper(short):sub(1, 9), "deck", g)
      end
      if shown < #list then tile(shown + 1, "\u{2192}", "MORE", "shelf", self.games.name) end
    end

    -- function keys
    local keys = {{"F1", "SET", "settings"}, {"F2", "LINK", "phone"}, {"F3", "LOG", "log"}}
    local kw = (W - 48) // 3
    for i, k in ipairs(keys) do
      local kx = 24 + (i - 1) * kw
      chamfer(kx + 3, H - 44, kw - 6, 36, 10, 0, true)
      gfx.text(k[1], kx + 14, H - 38, {font = "mono", color = 255})
      gfx.text(k[2], kx + 3, H - 40, {font = "term", color = 255, align = "center", width = kw - 6})
      item(k[3], nil, kx, H - 46, kw, 40)
    end

    -- the cursor, once buttons have been used
    self.focus = ui.clamp(self.focus, 1, math.max(1, #self.items))
    local f = self.items[self.focus]
    if self.cursor and f then gfx.invert(f.x, f.y, f.w, f.h) end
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
      local n = #(self.items or {})
      if n == 0 then return end
      if e.name == "next" or e.name == "prev" then
        if self.cursor then self.focus = (self.focus - 1 + (e.name == "next" and 1 or -1)) % n + 1 end
        self.cursor = true; app.redraw("fast") return true
      elseif e.name == "home" and e.type == "button" then
        local it = self.cursor and self.items[self.focus]
        if it then self:open(it.id, it.data) else self.cursor = true; app.redraw("fast") end
        return true
      end
    elseif e.type == "swipe" and e.name == "left" then
      app.push(require("browse").new()) return true
    end
  end
  return s
end
return M
