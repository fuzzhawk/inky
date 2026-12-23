-- Orbit Garden: place planets, flick moons, and watch their paths build up lap by lap into an engraved rosette.
-- Tap empty sky for a planet (hold for a big one), tap a planet to take it away, drag to flick a moon from
-- where you start. ☾ puts the drawing on the sleep screen. ◎ switches to puzzles: send the moon through the ring.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local G = 4e6
local DT = 1 / 120
local TOP = K.BAR
local PAD = {x = 60, y = 700}

local function accel(planets, x, y)
  local ax, ay = 0, 0
  for _, p in ipairs(planets) do
    local dx, dy = p.x - x, p.y - y
    local d2 = dx * dx + dy * dy + 60
    local d = math.sqrt(d2)
    local f = G * p.m / d2 * (1 + 24 / d)      -- a touch stronger close in, so orbits precess into rosettes
    ax = ax + f * dx / d; ay = ay + f * dy / d
  end
  return ax, ay
end

local function hitPlanet(planets, x, y)
  for _, p in ipairs(planets) do if (p.x - x) ^ 2 + (p.y - y) ^ 2 < p.r * p.r then return p end end
end

-- advance a moon n steps (velocity Verlet), calling seg(x0, y0, x1, y1) for each step
local function advance(planets, m, n, seg)
  for _ = 1, n do
    if m.done then return end
    local ax, ay = m.ax or 0, m.ay or 0
    if not m.ax then ax, ay = accel(planets, m.x, m.y) end
    local x0, y0 = m.x, m.y
    m.x = m.x + m.vx * DT + 0.5 * ax * DT * DT
    m.y = m.y + m.vy * DT + 0.5 * ay * DT * DT
    local nax, nay = accel(planets, m.x, m.y)
    m.vx = m.vx + 0.5 * (ax + nax) * DT; m.vy = m.vy + 0.5 * (ay + nay) * DT
    m.ax, m.ay = nax, nay
    m.steps = (m.steps or 0) + 1
    if seg then seg(x0, y0, m.x, m.y, m) end
    if hitPlanet(planets, m.x, m.y) then m.done = "crash"; m.cx, m.cy = m.x, m.y
    elseif m.x < -1200 or m.x > K.W + 1200 or m.y < -1200 or m.y > K.H + 1200 then m.done = "away" end
  end
end

local function drawPlanet(p, white)
  local x, y, r = math.floor(p.x), math.floor(p.y), p.r
  gfx.circle(x, y, r, 255, true)
  -- engraved shadow: arcs on the lower right
  for k = 2, r - 2, 3 do
    local a0 = -0.3
    local px, py
    for t = 0, 10 do
      local a = a0 + t * 0.19
      local qx, qy = x + math.cos(a) * k, y + math.sin(a) * k
      if px then gfx.line(math.floor(px), math.floor(py), math.floor(qx), math.floor(qy), 0, 1) end
      px, py = qx, qy
    end
  end
  gfx.circle(x, y, r, 0, false, 2)
  if p.m >= 3 then gfx.ellipse(x, y, r + 14, 5, 0, false); gfx.fill(x - r + 2, y - 2, 2 * r - 4, 2, 255) end
end

local function segOn(c)
  return function(x0, y0, x1, y1, m)
    if y0 > TOP and y1 > TOP and x0 > -2 and x0 < K.W + 2 and x1 > -2 and x1 < K.W + 2 and y0 < K.H and y1 < K.H then
      gfx.target(c.art)
      gfx.line(math.floor(x0), math.floor(y0) - TOP, math.floor(x1), math.floor(y1) - TOP, 0, 1)
      gfx.target()
    end
  end
end

local function newArt(c) c.art = gfx.canvas(K.W, K.H - TOP, 255) end

local function puzzle(st)
  local r = K.rng(st.pz * 104729 + 7)
  for _ = 1, 30 do
    local planets = {}
    for i = 1, r(1, 3) do planets[i] = {x = r(90, 390), y = r(200, 560), m = (r() < 0.3) and 4 or 1} ; planets[i].r = planets[i].m >= 3 and 26 or 14 end
    local m = {x = PAD.x, y = PAD.y, vx = r(40, 260), vy = -r(120, 320)}
    local pts = {}
    advance(planets, m, 1800, function(_, _, x, y, mm) if mm.steps % 30 == 0 then pts[#pts + 1] = {x, y, mm.steps} end end)
    -- a ring somewhere late on the path, on screen and clear of planets
    for i = #pts, 1, -1 do
      local p = pts[i]
      if p[3] > 400 and p[1] > 40 and p[1] < K.W - 40 and p[2] > TOP + 60 and p[2] < 660 then
        local ok = true
        for _, pl in ipairs(planets) do if K.dist(p[1], p[2], pl.x, pl.y) < pl.r + 40 then ok = false end end
        if ok and K.dist(p[1], p[2], PAD.x, PAD.y) > 140 then return planets, {x = math.floor(p[1]), y = math.floor(p[2])} end
      end
    end
  end
  return {{x = 240, y = 400, m = 1, r = 14}}, {x = 240, y = 250}
end

local function replay(c, st)
  -- rebuild the etching from the saved launches
  newArt(c)
  c.moons = {}
  local seg = segOn(c)
  for _, h in ipairs(st.history or {}) do
    local m = {x = h[1], y = h[2], vx = h[3], vy = h[4]}
    advance(st.planets, m, h[5] or 0, seg)
    m.keep = h
    c.moons[#c.moons + 1] = m
  end
end

local R = K.game{
  title = "Orbit Garden",
  enter = function(st, ctx, c)
    st.planets = st.planets or {{x = 240, y = 400, m = 4, r = 26}}
    st.history = st.history or {}
    if not c.art then
      sys.budget(sys.millis() + 5000)
      if st.puzzle then c.pp, c.ring = puzzle(st); newArt(c); c.moons = {} else replay(c, st) end
    end
  end,
  leave = function(st, ctx, c)
    for _, m in ipairs(c.moons or {}) do if m.keep then m.keep[5] = m.steps or 0 end end
    ctx.save()
  end,
  icons = function(st, c)
    return {
      {id = "puzzle", glyph = "\u{2609}", on = st.puzzle},
      {id = "sleep", glyph = "\u{263E}", on = K.sleepIs("orbit")},
      {id = "clear", glyph = "\u{2717}"},
    }
  end,
  onIcon = function(st, ctx, c, id)
    if id == "clear" then
      st.history = {}; newArt(c); c.moons = {}; ctx.save(); ctx.redraw("full") return true
    end
    if id == "sleep" then
      if K.sleepIs("orbit") then K.setSleep(nil)
      else
        for _, m in ipairs(c.moons or {}) do if m.keep then m.keep[5] = m.steps or 0 end end
        K.setSleep("orbit", {planets = st.planets, history = st.history})
      end
      ctx.redraw("fast") return true
    end
    if id == "puzzle" then
      st.puzzle = not st.puzzle; st.pz = st.pz or 1
      sys.budget(sys.millis() + 5000)
      if st.puzzle then c.pp, c.ring = puzzle(st); newArt(c); c.moons = {}; c.won = nil else replay(c, st) end
      ctx.redraw("full") return true
    end
  end,
  draw = function(st, ctx, c)
    gfx.blit(c.art, 0, TOP)
    local planets = st.puzzle and c.pp or st.planets
    for _, p in ipairs(planets) do drawPlanet(p) end
    for _, m in ipairs(c.moons) do
      if m.done == "crash" then K.burst(m.cx, m.cy, 12, 8)
      elseif not m.done and m.y > TOP then gfx.circle(math.floor(m.x), math.floor(m.y), 6, 255, true); gfx.circle(math.floor(m.x), math.floor(m.y), 6, 0, false, 2) end
    end
    if st.puzzle then
      local r = c.ring
      gfx.circle(r.x, r.y, 18, 0, false, 3); gfx.circle(r.x, r.y, 11, 0, false, 1)
      gfx.circle(PAD.x, PAD.y, 22, 0, false, 2); gfx.pattern(PAD.x - 14, PAD.y - 14, 28, 28, 6)
      gfx.text(tostring(st.pz), 12, TOP + 8, {font = "fell_sc"})
      if c.won then K.banner("\u{2726}", 150) end
    end
    local L = c.k.g.live
    if L then
      gfx.line(L.x0, L.y0, L.x, L.y, 0, 2); gfx.circle(L.x0, L.y0, 6, 0, false, 2)
      local dx, dy = L.x - L.x0, L.y - L.y0
      gfx.poly({L.x, L.y, math.floor(L.x - dx * 0.12 - dy * 0.06), math.floor(L.y - dy * 0.12 + dx * 0.06), math.floor(L.x - dx * 0.12 + dy * 0.06), math.floor(L.y - dy * 0.12 - dx * 0.06)}, 0, true)
    end
  end,
  live = function(st, ctx, c, L)
    local now = sys.millis()
    if not c.lastLive or now - c.lastLive > 300 then c.lastLive = now; ctx.redraw("fast") end
  end,
  input = function(st, ctx, c, g)
    local planets = st.puzzle and c.pp or st.planets
    if g.kind == "drag" then
      local x0, y0 = g.x0, g.y0
      if st.puzzle then
        if c.won then st.pz = st.pz + 1; c.pp, c.ring = puzzle(st); newArt(c); c.moons = {}; c.won = nil; ctx.save(); ctx.redraw("full") return end
        if K.dist(x0, y0, PAD.x, PAD.y) > 70 then return end
        x0, y0 = PAD.x, PAD.y
        -- older tries fade out: keep only the last two on the etching
        c.tries = (c.tries or 0) + 1
        if c.tries % 3 == 0 then newArt(c) end
      end
      local m = {x = x0, y = y0, vx = (g.x1 - g.x0) * 1.6, vy = (g.y1 - g.y0) * 1.6}
      if not st.puzzle then
        local h = {x0, y0, m.vx, m.vy, 0}
        st.history[#st.history + 1] = h; m.keep = h
        while #st.history > 10 do table.remove(st.history, 1) end
      end
      c.moons[#c.moons + 1] = m
      local alive = 0
      for i = #c.moons, 1, -1 do if not c.moons[i].done then alive = alive + 1 end end
      while alive > 6 do for i, mm in ipairs(c.moons) do if not mm.done then mm.done = "rest"; alive = alive - 1; break end end end
      c.laps = 0
      ctx.schedule(0)
    elseif g.kind == "tap" or g.kind == "long" then
      if st.puzzle then if c.won then st.pz = st.pz + 1; c.pp, c.ring = puzzle(st); newArt(c); c.moons = {}; c.won = nil; ctx.save(); ctx.redraw("full") end return end
      local p = hitPlanet(planets, g.x, g.y)
      if p then
        for i, q in ipairs(planets) do if q == p then table.remove(planets, i) end end
      elseif #planets < 6 and g.y > TOP + 20 then
        local big = g.kind == "long"
        planets[#planets + 1] = {x = g.x, y = g.y, m = big and 4 or 1, r = big and 26 or 14}
      end
      -- a changed sky starts a fresh etching
      st.history = {}; newArt(c); c.moons = {}
      ctx.save(); ctx.redraw("partial")
    end
  end,
  tick = function(st, ctx, c)
    local planets = st.puzzle and c.pp or st.planets
    local alive = false
    sys.budget(sys.millis() + 3000)
    local seg = segOn(c)
    for _, m in ipairs(c.moons) do
      if not m.done then
        advance(planets, m, 300, function(x0, y0, x1, y1, mm)
          seg(x0, y0, x1, y1, mm)
          if st.puzzle and not c.won and K.segDist(c.ring.x, c.ring.y, x0, y0, x1, y1) < 14 then c.won = true; st.solved = (st.solved or 0) + 1 end
        end)
        if m.keep then m.keep[5] = m.steps end
        if not m.done then alive = true end
        if (m.steps or 0) > 12000 then m.done = "rest" end
      end
    end
    c.laps = (c.laps or 0) + 1
    ctx.redraw((c.laps % 10 == 0) and "partial" or "fast")
    if alive and not c.won then return 900 end
    ctx.save()
    return nil
  end,
}

-- the sleep screen: replay the saved etching onto the screen
R.sleepDraw = function(data)
  gfx.clear()
  local planets = data.planets or {}
  for _, h in ipairs(data.history or {}) do
    local m = {x = h[1], y = h[2], vx = h[3], vy = h[4]}
    advance(planets, m, math.min(h[5] or 0, 12000), function(x0, y0, x1, y1)
      gfx.line(math.floor(x0), math.floor(y0), math.floor(x1), math.floor(y1), 0, 1)
    end)
  end
  for _, p in ipairs(planets) do drawPlanet(p) end
  gfx.text("Orbit Garden", 0, K.H - 40, {font = "fell_i", align = "center", width = K.W})
end
return R
