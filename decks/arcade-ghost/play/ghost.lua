-- Ghost Ink: a painting toy that leans on e-paper's ghosting. Quick refreshes leave faint traces of whatever was
-- erased; ≈ washes the page with a full refresh. Fade mode slowly erodes old strokes. Brushes: stipple, hatch,
-- pattern, ink, stamp (tap it again for another stamp), eraser; ◇ cycles symmetry. ☾ puts the painting to sleep.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local TRAY = K.H - 80
local CX, CY = K.W // 2, (K.BAR + TRAY) // 2
local BRUSHES = {"stipple", "hatch", "pattern", "ink", "stamp", "eraser"}
local STAMPS = {"\u{2726}", "\u{263E}", "\u{2767}", "\u{2618}", "\u{2609}", "\u{2234}", "\u{25CB}", "\u{2620}"}
local SYMS = {"none", "mirror", "quad", "six"}
local MAXPTS = 9000

local function symPoints(sym, x, y)
  if sym == "mirror" then return {{x, y}, {2 * CX - x, y}} end
  if sym == "quad" then return {{x, y}, {2 * CX - x, y}, {x, 2 * CY - y}, {2 * CX - x, 2 * CY - y}} end
  if sym == "six" then
    local out = {}
    local dx, dy = x - CX, y - CY
    for k = 0, 5 do local a = k * math.pi / 3; local c, s = math.cos(a), math.sin(a); out[#out + 1] = {CX + dx * c - dy * s, CY + dx * s + dy * c} end
    return out
  end
  return {{x, y}}
end

-- paint one dab of a brush at x, y (seeded so replays match)
local function dab(b, x, y, r, stamp, px, py)
  x, y = math.floor(x), math.floor(y)
  if y < K.BAR or y > TRAY then return end
  if b == "stipple" then
    for k = 1, 6 do local a = r() * 6.283; local d = r() * 14; gfx.fill(math.floor(x + math.cos(a) * d), math.floor(y + math.sin(a) * d), 2, 2, 0) end
  elseif b == "hatch" then
    for k = -1, 1 do gfx.line(x - 7 + k * 6, y + 7, x + 7 + k * 6, y - 7, 0, 1) end
  elseif b == "pattern" then gfx.pattern(x - 9, y - 9, 18, 18, 6, "dots")
  elseif b == "ink" then
    if px then gfx.line(math.floor(px), math.floor(py), x, y, 0, 5) else gfx.circle(x, y, 3, 0, true) end
  elseif b == "stamp" then gfx.text(stamp or STAMPS[1], x - 15, y - 18, {font = "symbols"})
  elseif b == "eraser" then gfx.circle(x, y, 14, 255, true) end
end

-- draw a whole stroke {b, sym, st, pts, seed}
local function paintStroke(s)
  local r = K.rng(s.seed or 1)
  local p = s.pts
  local last = {}
  for i = 1, #p, 2 do
    local pts = symPoints(s.sym, p[i], p[i + 1])
    for j, q in ipairs(pts) do
      local l = last[j]
      dab(s.b, q[1], q[2], r, s.st, l and l[1], l and l[2])
      last[j] = q
    end
  end
end

local function rebuild(st, c)
  sys.budget(sys.millis() + 8000)
  c.cv = c.cv or gfx.canvas(K.W, K.H, 255)
  gfx.target(c.cv); gfx.clear()
  for _, s in ipairs(st.strokes) do paintStroke(s) end
  gfx.target()
end

local function brushIcon(b, cx, cy, stamp)
  if b == "stipple" then local r = K.rng(5); for k = 1, 12 do gfx.fill(cx - 12 + r(24), cy - 12 + r(24), 2, 2, 0) end
  elseif b == "hatch" then for k = -2, 2 do gfx.line(cx - 10 + k * 5, cy + 10, cx + 4 + k * 5, cy - 10, 0, 1) end
  elseif b == "pattern" then gfx.pattern(cx - 12, cy - 12, 24, 24, 6, "dots"); gfx.rect(cx - 12, cy - 12, 24, 24, 0, 1)
  elseif b == "ink" then gfx.line(cx - 12, cy + 8, cx + 12, cy - 8, 0, 5)
  elseif b == "stamp" then gfx.text(stamp, cx - 15, cy - 18, {font = "symbols"})
  else gfx.rect(cx - 12, cy - 8, 24, 16, 0, 2); gfx.line(cx - 4, cy - 8, cx - 4, cy + 8, 0, 1) end
end

local function symIcon(sym, cx, cy)
  gfx.circle(cx, cy, 14, 0, false, 1)
  if sym == "mirror" then gfx.line(cx, cy - 16, cx, cy + 16, 0, 2)
  elseif sym == "quad" then gfx.line(cx, cy - 16, cx, cy + 16, 0, 2); gfx.line(cx - 16, cy, cx + 16, cy, 0, 2)
  elseif sym == "six" then for k = 0, 2 do local a = k * math.pi / 3; gfx.line(cx - math.floor(math.cos(a) * 16), cy - math.floor(math.sin(a) * 16), cx + math.floor(math.cos(a) * 16), cy + math.floor(math.sin(a) * 16), 0, 1) end
  else gfx.fill(cx - 2, cy - 2, 4, 4, 0) end
end

local function totalPts(st) local n = 0 for _, s in ipairs(st.strokes) do n = n + #s.pts end return n end

return K.game{
  title = "Ghost Ink",
  enter = function(st, ctx, c)
    st.strokes = st.strokes or {}; st.b = st.b or "stipple"; st.sym = st.sym or "none"; st.stamp = st.stamp or 1
    if not c.cv then rebuild(st, c) end
    if st.fade and not c.running then c.running = true; ctx.schedule(2000) end
  end,
  icons = function(st, c)
    return {{id = "clear", glyph = "\u{2717}"}, {id = "sleep", glyph = "\u{263E}", on = K.sleepIs("ghost")},
      {id = "fade", glyph = "\u{2234}", on = st.fade}, {id = "wash", glyph = "\u{2248}"}}
  end,
  onIcon = function(st, ctx, c, id, data)
    c.sure = (id == "clear") and not c.sure or nil
    if id == "brush" then
      if data == "stamp" and st.b == "stamp" then st.stamp = st.stamp % #STAMPS + 1 end
      st.b = data; ctx.save(); ctx.redraw("fast") return true
    end
    if id == "sym" then local i = 1; for k, v in ipairs(SYMS) do if v == st.sym then i = k end end; st.sym = SYMS[i % #SYMS + 1]; ctx.save(); ctx.redraw("fast") return true end
    if id == "wash" then ctx.redraw("full") return true end
    if id == "fade" then
      st.fade = not st.fade; ctx.save()
      if st.fade and not c.running then c.running = true; ctx.schedule(2000) end
      ctx.redraw("fast") return true
    end
    if id == "sleep" then
      if K.sleepIs("ghost") then K.setSleep(nil) else K.setSleep("ghost", {strokes = st.strokes}) end
      ctx.redraw("fast") return true
    end
    if id == "clear" then
      if not c.sure then st.strokes = {}; ctx.save(); rebuild(st, c); ctx.redraw("fast") end
      ctx.redraw("fast") return true
    end
  end,
  draw = function(st, ctx, c)
    gfx.blit(c.cv, 0, 0)
    gfx.fill(0, TRAY, K.W, K.H - TRAY, 255); gfx.line(0, TRAY, K.W, TRAY, 0, 2)
    for i, b in ipairs(BRUSHES) do
      local x = 6 + (i - 1) * 66
      gfx.rrect(x, TRAY + 8, 60, 64, 10, 0, false, st.b == b and 4 or 1)
      brushIcon(b, x + 30, TRAY + 40, STAMPS[st.stamp])
      ui.target(x, TRAY + 4, 60, 72, "brush", b)
    end
    local sx = 6 + 6 * 66
    gfx.rrect(sx, TRAY + 8, 66, 64, 10, 0, false, 2); symIcon(st.sym, sx + 33, TRAY + 40)
    ui.target(sx, TRAY + 4, 70, 72, "sym")
    if c.sure then K.banner("\u{2717} ?", 360, "symbols") end
  end,
  live = function(st, ctx, c, L)
    if L.y0 and L.y0 >= TRAY then return end
    local p = L.path
    c.cur = c.cur or {b = st.b, sym = st.sym, st = STAMPS[st.stamp], pts = {}, seed = sys.millis() % 100000, r = nil, last = {}}
    local s = c.cur
    s.r = s.r or K.rng(s.seed)
    local step = (s.b == "stamp") and 40 or (s.b == "pattern") and 12 or 4
    gfx.target(c.cv)
    local i0 = #s.pts + 1
    -- resample incoming points to an even spacing, painting as they arrive
    local lx, ly = s.lx, s.ly
    for i = (s.seen or 0) + 1, #p // 2 do
      local x, y = p[i * 2 - 1], p[i * 2]
      if not lx then lx, ly = x, y; s.pts[#s.pts + 1] = x; s.pts[#s.pts + 1] = y
      else
        local d = K.dist(lx, ly, x, y)
        while d >= step do
          lx, ly = lx + (x - lx) * step / d, ly + (y - ly) * step / d
          s.pts[#s.pts + 1] = math.floor(lx); s.pts[#s.pts + 1] = math.floor(ly)
          d = K.dist(lx, ly, x, y)
        end
      end
    end
    s.seen = #p // 2; s.lx, s.ly = lx, ly
    for i = i0, #s.pts, 2 do
      for j, q in ipairs(symPoints(s.sym, s.pts[i], s.pts[i + 1])) do
        local l = s.last[j]
        dab(s.b, q[1], q[2], s.r, s.st, l and l[1], l and l[2])
        s.last[j] = q
      end
    end
    gfx.target()
    c.liveN = (c.liveN or 0) + 1
    if c.liveN % 2 == 0 then ctx.redraw("fast") end
  end,
  input = function(st, ctx, c, g)
    c.sure = nil
    if g.kind == "tap" and g.y < TRAY and g.y > K.BAR then
      local s = {b = st.b, sym = st.sym, st = STAMPS[st.stamp], pts = {math.floor(g.x), math.floor(g.y)}, seed = sys.millis() % 100000}
      gfx.target(c.cv); paintStroke(s); gfx.target()
      st.strokes[#st.strokes + 1] = s
    elseif g.kind == "drag" and c.cur then
      local s = c.cur; c.cur = nil
      st.strokes[#st.strokes + 1] = {b = s.b, sym = s.sym, st = s.st, pts = s.pts, seed = s.seed}
    else c.cur = nil; return end
    while totalPts(st) > MAXPTS and #st.strokes > 1 do table.remove(st.strokes, 1) end
    ctx.save()
    ctx.redraw("fast")
  end,
  tick = function(st, ctx, c)
    if not st.fade then c.running = false return nil end
    -- erosion: white specks nibble at the page; quick refreshes leave the ghost of what was there
    local r = K.rng(sys.millis())
    gfx.target(c.cv)
    for k = 1, 500 do gfx.fill(r(0, K.W - 2), r(K.BAR, TRAY - 2), 2, 2, 255) end
    gfx.target()
    c.erosion = (c.erosion or 0) + 1
    if c.erosion > 400 then st.fade = false; ctx.save(); c.running = false; ctx.redraw("fast") return nil end
    ctx.redraw("fast")
    return 2000
  end,
  sleepDraw = function(data)
    gfx.target(); gfx.clear()
    for _, s in ipairs(data.strokes or {}) do paintStroke(s) end
  end,
}
