-- Keystone: stack odd rocks into cairns, arches and bridges. Drag a rock from the tray and let go; the pile
-- settles and either holds or slumps (a slump shows the old outlines dotted). Tap a tray rock to turn it.
-- The pile only grows. Modes: free build, reach the nest, bridge the gap.
local K = dofile("decks/arcade/play/core.lua")
local P = dofile("decks/arcade/play/phys.lua")
local ui = require("ui")
local GROUND = 690
local TRAY_Y = 700
local MODES = {"free", "nest", "bridge"}

local function hull(pts)
  table.sort(pts, function(a, b) return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2]) end)
  local function cross(o, a, b) return (a[1] - o[1]) * (b[2] - o[2]) - (a[2] - o[2]) * (b[1] - o[1]) end
  local lo, up = {}, {}
  for _, p in ipairs(pts) do
    while #lo >= 2 and cross(lo[#lo - 1], lo[#lo], p) <= 0 do lo[#lo] = nil end
    lo[#lo + 1] = p
  end
  for i = #pts, 1, -1 do
    local p = pts[i]
    while #up >= 2 and cross(up[#up - 1], up[#up], p) <= 0 do up[#up] = nil end
    up[#up + 1] = p
  end
  lo[#lo] = nil; up[#up] = nil
  local out = {}
  for _, p in ipairs(lo) do out[#out + 1] = p[1]; out[#out + 1] = p[2] end
  for _, p in ipairs(up) do out[#out + 1] = p[1]; out[#out + 1] = p[2] end
  return out
end

local function newRock(seed)
  local r = K.rng(seed)
  local n = 5 + r(0, 4)
  local rx, ry = 26 + r(0, 30), 18 + r(0, 22)
  if r() < 0.3 then rx, ry = rx + 20, math.max(12, ry - 8) end      -- flat slabs make good lintels
  local pts = {}
  for i = 1, n do
    local a = (i - 1) / n * 6.2832 + (r() - 0.5) * 0.6
    local k = 0.75 + r() * 0.3
    pts[#pts + 1] = {math.floor(math.cos(a) * rx * k), math.floor(math.sin(a) * ry * k)}
  end
  return hull(pts)
end

local function rotated(v, a)
  local c, s = math.cos(a), math.sin(a)
  local out = {}
  for i = 1, #v, 2 do out[i] = v[i] * c - v[i + 1] * s; out[i + 1] = v[i] * s + v[i + 1] * c end
  return out
end

local function scenery(mode, w)
  local parts = {}
  if mode == "bridge" then
    w:poly{x = 60, y = GROUND - 110, box = {120, 220}, static = true, friction = 0.9, tag = "cliff"}
    w:poly{x = 420, y = GROUND - 110, box = {120, 220}, static = true, friction = 0.9, tag = "cliff"}
    w:poly{x = 240, y = GROUND + 40, box = {1400, 80}, static = true, friction = 0.9, tag = "water"}
  else
    w:poly{x = 240, y = GROUND + 40, box = {1400, 80}, static = true, friction = 0.9, tag = "ground"}
  end
end

local function build(c, st)
  local w = P.world{gravity = 1200, iters = 12}
  c.w = w
  scenery(st.mode, w)
  c.rocks = {}
  for _, rk in ipairs(st.piles[st.mode] or {}) do
    local b = w:poly{x = rk.x, y = rk.y, angle = rk.a, verts = newRock(rk.seed), friction = 0.9, density = 1, asleep = true, tag = "rock"}
    b.seed = rk.seed
    c.rocks[#c.rocks + 1] = b
  end
end

local function savePile(c, st)
  local pile = {}
  for _, b in ipairs(c.rocks) do
    if not b.gone then pile[#pile + 1] = {seed = b.seed, x = math.floor(b.x * 10) / 10, y = math.floor(b.y * 10) / 10, a = math.floor(b.a * 1000) / 1000} end
  end
  st.piles[st.mode] = pile
end

local function goal(c, st)
  if st.mode == "nest" then
    local top = math.huge
    for _, b in ipairs(c.rocks) do if not b.gone and b.asleep then top = math.min(top, b.miny or b.y) end end
    return top <= st.nestY + 12, top
  elseif st.mode == "bridge" then
    -- a chain of touching rocks from the left cliff to the right cliff
    local adj = {}
    for _, ct in ipairs(c.w.contacts or {}) do
      adj[ct.a] = adj[ct.a] or {}; adj[ct.b] = adj[ct.b] or {}
      adj[ct.a][#adj[ct.a] + 1] = ct.b; adj[ct.b][#adj[ct.b] + 1] = ct.a
    end
    local seen, q = {}, {}
    for _, b in ipairs(c.w.bodies) do if b.tag == "cliff" and b.x < 240 then q[1] = b; seen[b] = true end end
    while #q > 0 do
      local b = table.remove(q)
      for _, n in ipairs(adj[b] or {}) do
        if not seen[n] and n.tag ~= "water" and n.tag ~= "ground" then
          if n.tag == "cliff" and n.x > 240 then return true end
          if n.tag == "rock" then seen[n] = true; q[#q + 1] = n end
        end
      end
    end
    return false
  end
  return false
end

local function drawRock(xy, style)
  gfx.poly(xy, 255, true)
  if style ~= "ghost" then K.polyFill(xy, 5, "cross") end
  if style == "ghost" then
    for i = 1, #xy, 2 do
      local j = (i + 2 > #xy) and 1 or i + 2
      local x1, y1, x2, y2 = xy[i], xy[i + 1], xy[j], xy[j + 1]
      local n = math.max(1, math.floor(K.dist(x1, y1, x2, y2) / 6))
      for k = 0, n - 1, 2 do
        gfx.line(math.floor(K.lerp(x1, x2, k / n)), math.floor(K.lerp(y1, y2, k / n)), math.floor(K.lerp(x1, x2, (k + 1) / n)), math.floor(K.lerp(y1, y2, (k + 1) / n)), 0, 1)
      end
    end
  else gfx.poly(xy, 0, false, 2) end
end

local function trayRock(st, i)
  local t = st.tray[i]
  return rotated(newRock(t.seed), t.a)
end

local function nextSeed(st) st.seq = (st.seq or 100) + 1; return st.seq * 7919 + 13 end

return K.game{
  title = "Keystone",
  enter = function(st, ctx, c)
    st.mode = st.mode or "free"
    st.piles = st.piles or {}
    st.nestY = st.nestY or 330
    if not st.tray then st.tray = {}; for i = 1, 3 do st.tray[i] = {seed = nextSeed(st), a = 0} end end
    if not c.w then build(c, st) end
  end,
  leave = function(st, ctx, c) if c.w then savePile(c, st); ctx.save() end end,
  icons = function(st, c)
    local glyph = ({free = "\u{25B3}", nest = "\u{2618}", bridge = "\u{2248}"})[st.mode]
    return {{id = "mode", glyph = glyph, font = "symbols"}, {id = "clear", glyph = "\u{2717}"}}
  end,
  onIcon = function(st, ctx, c, id, data)
    if c.settling then return true end
    if id == "mode" then
      savePile(c, st)
      local i = 1; for k, m in ipairs(MODES) do if m == st.mode then i = k end end
      st.mode = MODES[i % #MODES + 1]; build(c, st); c.ghosts, c.won = nil, nil
      ctx.save(); ctx.redraw("full") return true
    end
    if id == "clear" then st.piles[st.mode] = {}; build(c, st); c.ghosts, c.won = nil, nil; ctx.save(); ctx.redraw("full") return true end
    if id == "tray" then st.tray[data].a = st.tray[data].a + math.pi / 6; ctx.redraw("fast") return true end
  end,
  draw = function(st, ctx, c)
    -- sky details per mode
    if st.mode == "nest" then
      local ny = st.nestY
      gfx.line(K.W, ny - 30, 300, ny + 6, 0, 5); gfx.line(360, ny - 6, 330, ny - 40, 0, 3)
      gfx.ellipse(300, ny + 8, 34, 12, 0, true); gfx.ellipse(300, ny + 2, 26, 7, 255, true)
      for k = 0, 2 do gfx.ellipse(288 + k * 12, ny, 5, 4, 0, false) end
      gfx.line(0, ny + 12, 250, ny + 12, 0, 1)
      for x = 0, 250, 12 do gfx.line(x, ny + 12, x + 6, ny + 12, 255, 1) end
    end
    -- ground or water and cliffs
    for _, b in ipairs(c.w.bodies) do
      if b.tag == "cliff" then P.draw(b, 12, 1, 0, 0, K)
      elseif b.tag == "water" then
        for y = GROUND + 6, TRAY_Y - 4, 6 do for x = 120 + (y % 12), 360, 24 do gfx.line(x, y, x + 12, y, 0, 1) end end
      elseif b.tag == "ground" then gfx.line(0, GROUND, K.W, GROUND, 0, 2); gfx.pattern(0, GROUND + 2, K.W, TRAY_Y - GROUND - 4, 3, "dots") end
    end
    -- ghosts of the pile before a slump
    for _, g in ipairs(c.ghosts or {}) do drawRock(g, "ghost") end
    for _, b in ipairs(c.rocks) do if not b.gone then drawRock(P.verts(b)) end end
    -- the rock being dragged
    local L = c.k.g.live
    if L and c.held then
      local v = trayRock(st, c.held)
      for i = 1, #v, 2 do v[i] = v[i] + L.x; v[i + 1] = v[i + 1] + L.y - 40 end
      drawRock(v)
    end
    -- tray
    gfx.fill(0, TRAY_Y, K.W, K.H - TRAY_Y, 255)
    gfx.line(0, TRAY_Y, K.W, TRAY_Y, 0, 2)
    for i = 1, 3 do
      local cx = 80 + (i - 1) * 160
      if c.held ~= i then
        local v = trayRock(st, i)
        for k = 1, #v, 2 do v[k] = v[k] + cx; v[k + 1] = v[k + 1] + TRAY_Y + 50 end
        drawRock(v)
      end
      ui.target(cx - 75, TRAY_Y, 150, K.H - TRAY_Y, "tray", i)
    end
    -- tally and goal state
    local n = 0; for _, b in ipairs(c.rocks) do if not b.gone then n = n + 1 end end
    gfx.text(tostring(n), 12, K.BAR + 8, {font = "fell_sc"})
    if c.won then K.banner(st.mode == "nest" and "\u{2618}" or "\u{2726}", 150, "fell_title") end
  end,
  raw = function(st, ctx, c, e)
    if c.settling then return e.type ~= "button" end
    if e.type == "dragstart" then
      c.held = nil
      if e.y > TRAY_Y then c.held = math.max(1, math.min(3, e.x // 160 + 1)) end
    end
    return false
  end,
  live = function(st, ctx, c, L)
    if not c.held then return end
    local now = sys.millis()
    if not c.lastLive or now - c.lastLive > 300 then c.lastLive = now; ctx.redraw("fast") end
  end,
  input = function(st, ctx, c, g)
    if g.kind ~= "drag" or not c.held then return end
    local i = c.held; c.held = nil
    local x, y = g.x1, g.y1 - 40
    if y > TRAY_Y - 20 then ctx.redraw("fast") return end
    local t = st.tray[i]
    local b = c.w:poly{x = x, y = y, angle = t.a, verts = newRock(t.seed), friction = 0.9, density = 1, tag = "rock"}
    b.seed = t.seed
    -- lift it clear of anything it overlaps
    for _ = 1, 40 do
      P.update(b)
      local hit = false
      for _, o in ipairs(c.w.bodies) do
        if o ~= b and o.minx and b.minx <= o.maxx and o.minx <= b.maxx and b.miny <= o.maxy and o.miny <= b.maxy then hit = true; break end
      end
      if not hit then break end
      b.y = b.y - 6
    end
    c.rocks[#c.rocks + 1] = b
    st.tray[i] = {seed = nextSeed(st), a = 0}
    c.before = {}
    for _, r in ipairs(c.rocks) do if r ~= b then local v = P.verts(r); c.before[r] = {x = r.x, y = r.y, xy = {table.unpack(v)}} end end
    for _, r in ipairs(c.rocks) do P.wake(r) end
    c.ghosts, c.won = nil, nil
    c.settling = 0
    ctx.redraw("fast")
    ctx.schedule(200)
  end,
  tick = function(st, ctx, c)
    if not c.settling then return nil end
    sys.budget(sys.millis() + 3500)
    local done = c.w:run(1.2)
    c.settling = c.settling + 1
    if not done and c.settling < 5 then ctx.redraw("fast") return 300 end
    for _, r in ipairs(c.rocks) do r.asleep = true; r.vx, r.vy, r.w = 0, 0, 0 end
    -- did anything slump?
    local moved = {}
    for r, bf in pairs(c.before) do if not r.gone and K.dist(r.x, r.y, bf.x, bf.y) > 12 then moved[#moved + 1] = bf.xy end end
    c.ghosts = #moved > 0 and moved or nil
    c.settling = nil
    for i = #c.rocks, 1, -1 do if c.rocks[i].gone then c.w:remove(c.rocks[i]); table.remove(c.rocks, i) end end
    P.update(c.rocks[#c.rocks] or c.w.bodies[1])
    for _, r in ipairs(c.rocks) do P.update(r) end
    c.w:step(1 / 120)             -- refresh the contact list for the goal check
    for _, r in ipairs(c.rocks) do r.asleep = true; r.vx, r.vy, r.w = 0, 0, 0 end
    if st.mode ~= "free" and goal(c, st) then
      c.won = true; st.wins = (st.wins or 0) + 1
      if st.mode == "nest" then st.nestY = math.max(150, st.nestY - 60) end
    end
    savePile(c, st); ctx.save()
    ctx.redraw(c.ghosts and "partial" or "fast")
    return nil
  end,
}
