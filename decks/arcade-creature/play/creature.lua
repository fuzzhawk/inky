-- Pocket Creature: a small dithered beast that lives on the sleep screen. Each time inky sleeps it potters about:
-- tidies its nest, brings something home, grows a little. When you come back you see what it did. Drag a trinket
-- from the shelf (things from Night Train, Cave Diver and Grapple Weasel) onto it as a gift. It can't die and it
-- doesn't need you, but it counts your visits.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local NCX, NCY, NRX, NRY = 240, 600, 190, 56
local SHELF = K.H - 86
local FOUND = {"twig", "stone", "leaf", "feather", "button", "shell", "acorn", "key"}

local function load()
  local s = K.loadJson("creature")
  if not s then
    s = {seed = sys.time() % 1000003, born = sys.time(), sleeps = 0, visits = 0, nest = {}, spots = 2, coat = 5, pets = 0, last = 0}
  end
  return s
end
local function store(s) K.saveJson("creature", s) end

local function stage(s)
  if s.sleeps < 1 then return "egg", 0.6 elseif s.sleeps < 4 then return "hatchling", 0.55 elseif s.sleeps < 12 then return "young", 0.78 elseif s.sleeps < 60 then return "adult", 1 end
  return "elder", 1.05
end

local function genes(seed)
  local r = K.rng(seed)
  return {
    rx = r(46, 70), ry = r(40, 60), lumpy = r() * 0.25, legs = ({0, 2, 4, 6})[r(4)], eyes = r(1, 3),
    head = ({"ears", "round", "horns", "antennae", "none"})[r(5)], tail = ({"none", "curl", "spikes", "tuft"})[r(4)],
    coat = ({"dither", "spots", "stripes", "scales"})[r(4)], mouth = ({"smile", "beak", "fangs"})[r(3)], noise = r(9999),
  }
end

-- the nest: a ring of twigs with its collection around the rim
local function nestObj(o, x, y)
  if o.k == "twig" then gfx.line(x - 14, y + 4, x + 14, y - 4, 0, 2); gfx.line(x, y, x + 6, y - 8, 0, 1)
  elseif o.k == "leaf" then gfx.ellipse(x, y, 12, 6, 0, false, 1); gfx.line(x - 12, y, x + 12, y, 0, 1)
  else K.drawTrinket(o, x, y, 0.9) end
end

local function nest(s, fresh)
  gfx.ellipse(NCX, NCY, NRX, NRY, 0, false, 2)
  gfx.ellipse(NCX, NCY, NRX - 26, NRY - 14, 0, false, 1)
  local r = K.rng(s.seed + 5)
  for k = 1, 46 do
    local a = r() * 6.283
    local d = 0.8 + r() * 0.25
    local x, y = NCX + math.cos(a) * NRX * d, NCY + math.sin(a) * NRY * d
    local b = a + 1.4 + r() * 0.4
    gfx.line(math.floor(x - math.cos(b) * 12), math.floor(y - math.sin(b) * 5), math.floor(x + math.cos(b) * 12), math.floor(y + math.sin(b) * 5), 0, 1)
  end
  for i, o in ipairs(s.nest) do
    local x, y = NCX + math.cos(o.a) * NRX * 0.9, NCY + math.sin(o.a) * NRY * 0.9
    nestObj(o, math.floor(x), math.floor(y))
    if fresh and o.t and o.t > (s.last or 0) and o.from ~= "you" then gfx.text("\u{2726}", math.floor(x) + 8, math.floor(y) - 34, {font = "symbols_sm"}) end
  end
end

local function creature(s, G, cx, cy, awake, mood)
  local st, sc = stage(s)
  if st == "egg" then
    gfx.ellipse(cx, cy - 40, 34, 44, 255, true); gfx.ellipse(cx, cy - 40, 34, 44, 0, false, 2)
    local r = K.rng(s.seed)
    for k = 1, 7 do gfx.circle(cx - 24 + r(48), cy - 70 + r(56), 2 + r(4), 0, true) end
    if s.visits > 0 then gfx.line(cx - 10, cy - 70, cx, cy - 60, 0, 1); gfx.line(cx, cy - 60, cx + 8, cy - 72, 0, 1) end
    return
  end
  local rx, ry = G.rx * sc, G.ry * sc
  local by = cy - ry - (awake and mood == "happy" and 16 or 4)
  -- tail behind
  if G.tail == "curl" then local px, py = cx + rx * 0.8, by + ry * 0.4; for k = 1, 14 do local a = k * 0.5; local nx, ny = cx + rx * 0.8 + k * 3 * sc + math.cos(a) * 8, by + ry * 0.4 - k * 2 * sc + math.sin(a) * 8; gfx.line(math.floor(px), math.floor(py), math.floor(nx), math.floor(ny), 0, 3); px, py = nx, ny end
  elseif G.tail == "spikes" then for k = 0, 3 do local x = cx + rx * 0.7 + k * 10 * sc; gfx.poly({math.floor(x), math.floor(by + ry * 0.3), math.floor(x + 8 * sc), math.floor(by - 12 * sc + k * 5), math.floor(x + 12 * sc), math.floor(by + ry * 0.4)}, 0, true) end
  elseif G.tail == "tuft" then gfx.line(math.floor(cx + rx * 0.8), math.floor(by + ry * 0.3), math.floor(cx + rx * 1.3), math.floor(by - ry * 0.2), 0, 3); gfx.circle(math.floor(cx + rx * 1.35), math.floor(by - ry * 0.25), math.floor(9 * sc), 0, true) end
  -- legs
  if G.legs > 0 then
    for k = 1, G.legs do
      local t = (k - 0.5) / G.legs
      local lx = cx - rx * 0.7 + t * rx * 1.4
      local h = awake and 18 or 6
      gfx.fill(math.floor(lx - 5 * sc), math.floor(by + ry * 0.75), math.floor(10 * sc), math.floor(h * sc + ry * 0.25), 0)
    end
  end
  -- body: a lumpy blob
  local n = K.noise(G.noise)
  local xy = {}
  for k = 0, 27 do
    local a = k / 28 * 6.283
    local w = 1 + (n(math.cos(a) * 1.5 + 3, math.sin(a) * 1.5 + 3) - 0.5) * G.lumpy * 2
    xy[#xy + 1] = cx + math.cos(a) * rx * w; xy[#xy + 1] = by + math.sin(a) * ry * w
  end
  gfx.poly(xy, 255, true)
  local coat = math.max(2, math.min(12, s.coat or 5))
  if G.coat == "dither" then K.polyFill(xy, coat)
  elseif G.coat == "stripes" then K.polyFill(xy, coat, "hatch")
  elseif G.coat == "scales" then K.polyFill(xy, coat, "cross")
  else K.polyFill(xy, math.max(1, coat - 3)) end
  gfx.poly(xy, 0, false, 2)
  local r = K.rng(s.seed + 9)
  if G.coat == "spots" or s.spots > 2 then
    for k = 1, math.min(14, s.spots) do
      local a, d = r() * 6.283, r() * 0.7
      gfx.circle(math.floor(cx + math.cos(a) * rx * d), math.floor(by + math.sin(a) * ry * d * 0.8 + ry * 0.1), math.floor((3 + r(5)) * sc), 0, true)
    end
  end
  -- face: a pale patch, eyes, mouth
  local fy = by - ry * 0.25
  gfx.ellipse(cx, math.floor(fy + 10 * sc), math.floor(rx * 0.62), math.floor(ry * 0.5), 255, true)
  if G.head == "ears" then for k = -1, 1, 2 do gfx.poly({math.floor(cx + k * rx * 0.35), math.floor(by - ry * 0.8), math.floor(cx + k * rx * 0.75), math.floor(by - ry * 1.45), math.floor(cx + k * rx * 0.8), math.floor(by - ry * 0.55)}, 0, true) end
  elseif G.head == "round" then for k = -1, 1, 2 do gfx.circle(math.floor(cx + k * rx * 0.6), math.floor(by - ry * 0.85), math.floor(13 * sc), 0, true) end
  elseif G.head == "horns" then for k = -1, 1, 2 do gfx.poly({math.floor(cx + k * rx * 0.25), math.floor(by - ry * 0.9), math.floor(cx + k * rx * 0.55), math.floor(by - ry * 1.5), math.floor(cx + k * rx * 0.45), math.floor(by - ry * 0.85)}, 0, false, 2) end
  elseif G.head == "antennae" then for k = -1, 1, 2 do local ax, ay = math.floor(cx + k * rx * 0.5), math.floor(by - ry * 1.5); gfx.line(math.floor(cx + k * rx * 0.2), math.floor(by - ry * 0.9), ax, ay, 0, 2); gfx.circle(ax, ay, math.floor(5 * sc), 0, true) end end
  local er = math.floor((G.eyes == 1 and 15 or 10) * sc * (mood == "excited" and 1.25 or 1))
  for k = 1, G.eyes do
    local ex = math.floor(cx + (k - (G.eyes + 1) / 2) * rx * 0.42)
    local ey = math.floor(fy)
    if awake and mood ~= "blink" then
      gfx.circle(ex, ey, er, 255, true); gfx.circle(ex, ey, er, 0, false, 2)
      gfx.circle(ex + math.floor(er * 0.2), ey + math.floor(er * 0.15), math.floor(er * 0.55), 0, true)
      gfx.fill(ex + math.floor(er * 0.1), ey - math.floor(er * 0.2), 3, 3, 255)
    else gfx.line(ex - er, ey, ex + er, ey + 2, 0, 2) end
  end
  local my = math.floor(fy + ry * 0.42)
  if G.mouth == "beak" then gfx.poly({cx - 8, my - 6, cx + 8, my - 6, cx, my + 6}, 0, true)
  elseif G.mouth == "fangs" then gfx.line(cx - 12, my, cx + 12, my, 0, 2); gfx.poly({cx - 8, my, cx - 4, my + 7, cx - 1, my}, 0, false, 1); gfx.poly({cx + 1, my, cx + 4, my + 7, cx + 8, my}, 0, false, 1)
  else
    if mood == "happy" or mood == "excited" then gfx.ellipse(cx, my, 10, 6, 0, true) else gfx.line(cx - 8, my, cx, my + 4, 0, 2); gfx.line(cx, my + 4, cx + 8, my, 0, 2) end
  end
  if st == "elder" then for k = -1, 1, 2 do gfx.line(cx + k * 6, my + 8, cx + k * 10, my + 24, 0, 1) end end
  if not awake then for k = 0, 2 do gfx.text("z", math.floor(cx + rx + k * 14), math.floor(by - ry - k * 18), {font = "fell_i"}) end end
end

-- what the creature does while inky sleeps
local function advance(s, now)
  if now - (s.lastSleep or 0) < 20 * 60 then return false end
  s.lastSleep = now
  s.sleeps = s.sleeps + 1
  local r = K.rng(s.seed + s.sleeps * 131)
  -- tidy the nest: everything shuffles round the rim
  for _, o in ipairs(s.nest) do o.a = r() * 6.283 end
  -- bring something home
  if r() < 0.55 and #s.nest < 18 then s.nest[#s.nest + 1] = {k = FOUND[r(#FOUND)], a = r() * 6.283, from = "found", t = now} end
  -- change a little
  if r() < 0.3 then s.coat = math.max(2, math.min(12, (s.coat or 5) + (r() < 0.5 and -1 or 1))) end
  if r() < 0.2 then s.spots = math.min(14, s.spots + 1) end
  return true
end

local function den(s, G, awake, mood, fresh)
  -- the den wall with your visits scratched into it
  gfx.fill(0, K.BAR, K.W, SHELF - K.BAR, 255)
  gfx.pattern(0, K.BAR, K.W, 380, awake and 2 or 12, awake and "dots" or nil)
  local arch = {0, K.BAR + 380}
  for k = 0, 24 do local a = math.pi + k / 24 * math.pi; arch[#arch + 1] = 240 + math.cos(a) * 240; arch[#arch + 1] = K.BAR + 380 + math.sin(a) * 300 end
  arch[#arch + 1] = K.W; arch[#arch + 1] = K.BAR + 380
  gfx.poly(arch, 0, false, 2)
  for v = 1, math.min(s.visits, 60) do
    local g, k = (v - 1) // 5, (v - 1) % 5
    local x, y = 30 + (g % 10) * 44, K.BAR + 16 + (g // 10) * 30
    if k < 4 then gfx.line(x + k * 7, y, x + k * 7, y + 22, awake and 0 or 255, 1) else gfx.line(x - 3, y + 18, x + 26, y + 4, awake and 0 or 255, 1) end
  end
  gfx.line(0, NCY + 30, K.W, NCY + 30, 0, 1)
  nest(s, fresh)
  creature(s, G, NCX, NCY + 10, awake, mood)
end

return K.game{
  title = "Pocket Creature",
  enter = function(st, ctx, c)
    c.s = load()
    local s = c.s
    local now = sys.time()
    local away = now - (s.lastVisit or now)
    c.mood = (s.visits > 0 and away > 86400) and "excited" or "calm"
    c.fresh = true
    s.last = s.lastVisit or 0
    s.visits = s.visits + 1; s.lastVisit = now
    store(s)
    -- it lives on the sleep screen unless you've given the screen to something else
    if not K.loadJson("sleep") and not st.off then K.setSleep("creature", {}) end
    c.G = genes(s.seed)
  end,
  icons = function(st, c) return {{id = "sleep", glyph = "\u{263E}", on = K.sleepIs("creature")}} end,
  onIcon = function(st, ctx, c, id, data)
    if id == "sleep" then
      if K.sleepIs("creature") then K.setSleep(nil); st.off = true else K.setSleep("creature", {}); st.off = nil end
      ctx.save(); ctx.redraw("fast") return true
    end
  end,
  draw = function(st, ctx, c)
    den(c.s, c.G, true, c.mood, c.fresh)
    -- the shelf of trinkets you could give
    gfx.fill(0, SHELF, K.W, K.H - SHELF, 255); gfx.line(0, SHELF, K.W, SHELF, 0, 3)
    local tr = K.trinkets()
    c.shelf = {}
    if #tr == 0 then gfx.text("\u{2026}", 0, SHELF + 24, {font = "fell", align = "center", width = K.W}) end
    for i = math.max(1, #tr - 9), #tr do
      local x = 30 + (i - math.max(1, #tr - 9)) * 46
      c.shelf[#c.shelf + 1] = {i = i, x = x}
      if not (c.drag and c.drag.i == i) then K.drawTrinket(tr[i], x, SHELF + 40, 1.1) end
    end
    if c.drag then K.drawTrinket(c.drag.t, c.drag.x, c.drag.y, 1.4) end
    if c.thanks then K.banner("\u{263A}", 250, "symbols_lg") end
    local stg = stage(c.s)
    gfx.text(tostring(c.s.sleeps), K.W - 80, SHELF - 30, {font = "small", align = "right", width = 70})
  end,
  live = function(st, ctx, c, L)
    if not c.drag and L.y0 and L.y0 > SHELF then
      local tr = K.trinkets()
      for _, e in ipairs(c.shelf or {}) do if math.abs(L.x0 - e.x) < 22 then c.drag = {i = e.i, t = tr[e.i]} end end
    end
    if c.drag then c.drag.x, c.drag.y = L.x, L.y; ctx.redraw("fast") end
  end,
  input = function(st, ctx, c, g)
    c.thanks = nil; c.fresh = false
    if g.kind == "drag" and c.drag then
      local d = c.drag; c.drag = nil
      if K.dist(g.x1, g.y1, NCX, NCY - 60) < 140 then
        local t = K.takeTrinket(d.i)
        if t then
          local s = c.s
          s.nest[#s.nest + 1] = {k = t.k or t, a = K.rng(sys.millis())() * 6.283, from = "you", t = sys.time()}
          while #s.nest > 18 do table.remove(s.nest, 1) end
          s.gifts = (s.gifts or 0) + 1
          store(s); c.thanks = true; c.mood = "happy"
        end
      end
      ctx.redraw("partial") return
    end
    if g.kind == "tap" and K.dist(g.x, g.y, NCX, NCY - 60) < 110 then
      c.s.pets = (c.s.pets or 0) + 1; store(c.s)
      local moods = {"happy", "blink", "calm", "excited"}
      c.mood = moods[c.s.pets % #moods + 1]
      ctx.redraw("fast")
    end
  end,
  sleepDraw = function(data)
    local s = load()
    if advance(s, sys.time()) then store(s) end
    gfx.target(); gfx.clear()
    den(s, genes(s.seed), false, "calm", false)
    gfx.fill(0, SHELF, K.W, K.H - SHELF, 0)
    gfx.text("\u{263E}", 0, SHELF + 22, {font = "symbols", align = "center", width = K.W, color = 255})
  end,
}
