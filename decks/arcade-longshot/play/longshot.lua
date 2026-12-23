-- Long Shot: a slingshot and a little tower of blocks and pots. Drag back from the stone and let go; the flight
-- appears as one multiple exposure, then the tower comes down over a few frames. Unlimited shots.
local K = dofile("decks/arcade/play/core.lua")
local P = dofile("decks/arcade/play/phys.lua")
local ui = require("ui")
local GROUND = 700
local SX, SY = 86, 590           -- the stone's rest position in the fork
local MAXPULL = 150

local function rebuild(c, seed)
  local w = P.world{gravity = 1400, iters = 10}
  c.w = w
  w:poly{x = 240, y = GROUND + 40, box = {1400, 80}, static = true, friction = 0.9, tag = "ground"}
  local r = K.rng(seed)
  c.pots, c.bells = 0, 0
  local function block(x, y, bw, bh, tag) return w:poly{x = x, y = y, box = {bw, bh}, density = 1, friction = 0.7, asleep = true, tag = tag or "block"} end
  local function pot(x, y) c.pots = c.pots + 1; return w:circle{x = x, y = y, r = 13, density = 0.6, friction = 0.5, asleep = true, tag = "pot"} end
  local kind = r(4)
  local x0 = 300 + r(0, 50)
  if kind == 1 then
    -- storeys of two posts and a plank, a pot on every plank
    local y = GROUND
    local wdt = 110 - r(0, 20)
    for s = 1, 2 + r(0, 2) do
      block(x0 - wdt / 2 + 8, y - 30, 16, 60); block(x0 + wdt / 2 - 8, y - 30, 16, 60)
      block(x0, y - 70, wdt + 10, 20)
      pot(x0 + r(-20, 20), y - 93)
      y = y - 80; wdt = wdt - 14
    end
  elseif kind == 2 then
    -- a pyramid of cubes
    local n = 4 + r(0, 1)
    for row = 0, n - 1 do
      for k = 0, n - 1 - row do block(x0 - (n - 1 - row) * 20 + k * 40, GROUND - 20 - row * 40, 38, 38) end
    end
    pot(x0, GROUND - n * 40 - 13); pot(x0 - (n - 1) * 20 - 30, GROUND - 13)
  elseif kind == 3 then
    -- a wall of bricks with pots along the top
    local rows = 5 + r(0, 2)
    for row = 0, rows - 1 do
      local off = (row % 2) * 15
      for k = 0, 3 do block(x0 - 60 + k * 30 + off, GROUND - 10 - row * 20, 29, 19) end
    end
    for k = 0, 2 do pot(x0 - 45 + k * 40, GROUND - rows * 20 - 13) end
  else
    -- a thin tower and a gallows of bells beside it
    local y = GROUND
    for s = 1, 4 do
      block(x0 - 20, y - 25, 14, 50); block(x0 + 20, y - 25, 14, 50); block(x0, y - 58, 70, 16)
      y = y - 66
    end
    pot(x0, y - 13)
    local gx = x0 + 100
    w:poly{x = gx, y = GROUND - 140, box = {10, 280}, static = true, tag = "post"}
    w:poly{x = gx - 50, y = GROUND - 275, box = {110, 10}, static = true, tag = "post"}
    for k = 0, 1 do
      local bx = gx - 80 + k * 50
      local bell = w:poly{x = bx, y = GROUND - 225, verts = {-12, -18, 12, -18, 18, 18, -18, 18}, density = 2, asleep = true, tag = "bell"}
      w:pin(bell, nil, bx, GROUND - 268)
      c.bells = c.bells + 1
    end
  end
  c.broken, c.rung = 0, {}
  c.shards = {}
  c.wind = (r(0, 6) - 3) * 60          -- px/s² sideways on the stone
  w.onContact = function(a, b, speed, x, y)
    for _, bd in ipairs({a, b}) do
      if bd.tag == "pot" and speed > 260 then bd.breaking = true end
      if bd.tag == "bell" and not c.rung[bd] then c.rung[bd] = true end
      if bd.tag == "bell" then c.ringAt = {x = bd.x, y = bd.y} end
    end
    if (a.tag == "stone" or b.tag == "stone") and not c.hit then c.hit = {x = x, y = y} end
  end
end

local function breakPots(c)
  local w = c.w
  for i = #w.bodies, 1, -1 do
    local b = w.bodies[i]
    if b.tag == "pot" and (b.breaking or b.y > GROUND - 10) then
      local rnd = K.rng(math.floor(b.x * 13 + b.y))
      for k = 1, 5 do c.shards[#c.shards + 1] = {x = b.x + rnd(-20, 20), y = math.min(GROUND - 4, b.y + rnd(-6, 14)), a = rnd() * 6} end
      c.broken = c.broken + 1
      w:remove(b)
    end
  end
end

local function stepFor(c, secs)
  local t = 0
  while t < secs do
    if c.stone and not c.stone.gone then c.stone.vx = c.stone.vx + c.wind / 60 end
    c.w:step(1 / 60); t = t + 1 / 60
    breakPots(c)
    if c.stone and not c.hit then
      local s = c.stone
      c.arc[#c.arc + 1] = s.x; c.arc[#c.arc + 1] = s.y
      if s.y > GROUND - s.r - 1 or s.x > K.W + 40 or s.x < -40 then c.hit = c.hit or {x = s.x, y = s.y, miss = true} end
    end
  end
end

local function drawPot(b)
  local x, y = math.floor(b.x), math.floor(b.y)
  gfx.circle(x, y, 13, 255, true); gfx.circle(x, y, 13, 0, false, 2)
  gfx.fill(x - 5, y - 18, 10, 6, 255); gfx.rect(x - 5, y - 18, 10, 6, 0, 2)
  gfx.pattern(x - 11, y - 2, 22, 5, 10)
end

local function drawBell(b)
  local v = P.verts(b)
  local xy = {}
  for i = 1, #v do xy[i] = v[i] end
  gfx.poly(xy, 0, true)
  gfx.circle(math.floor(b.x + math.sin(b.a) * -20), math.floor(b.y + math.cos(b.a) * 20), 4, 0, true)
end

local function drawScene(c, st)
  -- distant hills and the wind flag
  for x = 0, K.W, 8 do
    local h = 40 + math.floor(30 * math.sin(x / 70) + 18 * math.sin(x / 23 + 2))
    gfx.pattern(x, GROUND - h, 8, h, 2)
  end
  gfx.fill(0, GROUND, K.W, K.H - GROUND, 255)
  gfx.line(0, GROUND, K.W, GROUND, 0, 2)
  for x = 6, K.W, 17 do gfx.line(x, GROUND + 6 + (x * 7) % 9, x + 4, GROUND + 2 + (x * 5) % 7, 0, 1) end
  local fx, fy = K.W - 60, 90
  gfx.line(fx, fy, fx, fy + 70, 0, 2)
  local wl = math.floor(c.wind / 6)
  if wl ~= 0 then
    gfx.poly({fx, fy, fx + wl, fy + 8, fx, fy + 16}, 0, true)
  else gfx.line(fx, fy, fx + 3, fy + 22, 0, 2) end
  -- the slingshot
  gfx.line(SX, GROUND, SX, SY + 40, 0, 6)
  gfx.line(SX, SY + 40, SX - 22, SY - 8, 0, 5); gfx.line(SX, SY + 40, SX + 22, SY - 8, 0, 5)
  -- the previous flight, faint
  if st.prev then
    for i = 1, #st.prev - 1, 8 do gfx.fill(math.floor(st.prev[i]), math.floor(st.prev[i + 1]), 2, 2, 0) end
  end
  -- shards
  for _, s in ipairs(c.shards) do
    local dx, dy = math.cos(s.a) * 5, math.sin(s.a) * 3
    gfx.poly({s.x - dx, s.y - dy, s.x + dx, s.y + dy, s.x + 2, s.y - 4}, 0, true)
  end
  -- bodies
  for _, b in ipairs(c.w.bodies) do
    if b.tag == "block" then P.draw(b, "hatch", 1, 0, 0, K)
    elseif b.tag == "post" then P.draw(b, "solid")
    elseif b.tag == "pot" then drawPot(b)
    elseif b.tag == "bell" then drawBell(b)
    end
  end
  -- the bells' ropes
  for _, j in ipairs(c.w.joints) do
    if j.a and j.a.tag == "bell" then gfx.line(math.floor(j.bx), math.floor(j.by), math.floor(j.a.x), math.floor(j.a.y), 0, 2) end
  end
end

local function stoneShape(st, x, y, r)
  if st.bouncy then gfx.circle(math.floor(x), math.floor(y), r, 255, true); gfx.circle(math.floor(x), math.floor(y), r, 0, false, 2); gfx.line(math.floor(x - r), math.floor(y), math.floor(x + r), math.floor(y), 0, 1)
  else gfx.circle(math.floor(x), math.floor(y), r, 0, true) end
end

return K.game{
  title = "Long Shot",
  enter = function(st, ctx, c)
    st.seed = st.seed or 1
    if not c.w then rebuild(c, st.seed) end
  end,
  icons = function(st, c)
    return {
      {id = "next", glyph = "\u{2726}"},
      {id = "reset", glyph = "\u{21BA}"},
      {id = "bouncy", glyph = st.bouncy and "\u{25CB}" or "\u{25CF}", on = st.bouncy},
    }
  end,
  onIcon = function(st, ctx, c, id)
    if c.phase then return true end
    if id == "reset" then rebuild(c, st.seed); c.arc = nil; ctx.redraw("partial") return true end
    if id == "next" then st.seed = st.seed + 1; st.prev = nil; rebuild(c, st.seed); c.arc = nil; ctx.redraw("full") return true end
    if id == "bouncy" then st.bouncy = not st.bouncy; ctx.redraw("fast") return true end
  end,
  draw = function(st, ctx, c)
    drawScene(c, st)
    -- the flight as a chain of stones getting smaller with distance
    if c.arc and #c.arc >= 2 then
      local n = #c.arc // 2
      for i = 1, n, 3 do
        local t = (i - 1) / math.max(1, n - 1)
        stoneShape(st, c.arc[2 * i - 1], c.arc[2 * i], math.max(3, math.floor(9 - 5 * t)))
      end
      if c.hit and not c.hit.miss and c.phase == 1 then K.burst(c.hit.x, c.hit.y, 34, 12) end
    end
    if c.stone and c.phase and c.phase > 1 and not c.stone.gone then stoneShape(st, c.stone.x, c.stone.y, 9) end
    if c.ringAt and c.phase then
      for k = 1, 3 do gfx.circle(math.floor(c.ringAt.x), math.floor(c.ringAt.y), 22 + k * 9, 0, false, 1) end
    end
    -- the stone in the fork, or pulled back
    if not c.phase then
      local L = c.k.g.live
      local px, py = SX, SY
      if L and c.aiming then
        local dx, dy = L.x - SX, L.y - SY
        local d = math.sqrt(dx * dx + dy * dy)
        if d > MAXPULL then dx, dy = dx * MAXPULL / d, dy * MAXPULL / d end
        px, py = SX + dx, SY + dy
      end
      gfx.line(SX - 22, SY - 8, math.floor(px), math.floor(py), 0, 2); gfx.line(SX + 22, SY - 8, math.floor(px), math.floor(py), 0, 2)
      stoneShape(st, px, py, 9)
    end
    -- tally: pots as little glyphs
    local x = 14
    for k = 1, c.pots do
      local done = k <= c.broken
      gfx.circle(x + 8, K.BAR + 22, 7, 0, done, 2); x = x + 22
    end
    for k = 1, c.bells do
      local rung = 0; for _ in pairs(c.rung) do rung = rung + 1 end
      gfx.poly({x + 4, K.BAR + 14, x + 12, K.BAR + 14, x + 15, K.BAR + 30, x + 1, K.BAR + 30}, 0, k <= rung, 2); x = x + 22
    end
    if c.cleared and not c.phase then K.banner("\u{2726}", 300, "fell_title") end
  end,
  raw = function(st, ctx, c, e)
    if c.phase then return e.type ~= "button" end
    if e.type == "dragstart" then c.aiming = K.dist(e.x, e.y, SX, SY) < 90 end
    return false
  end,
  live = function(st, ctx, c, L)
    if not c.aiming then return end
    local now = sys.millis()
    if not c.lastLive or now - c.lastLive > 250 then c.lastLive = now; ctx.redraw("fast") end
  end,
  input = function(st, ctx, c, g)
    if c.phase then return end
    if g.kind == "drag" and c.aiming then
      c.aiming = false
      local dx, dy = g.x1 - SX, g.y1 - SY
      local d = math.sqrt(dx * dx + dy * dy)
      if d < 20 then ctx.redraw("fast") return end
      if d > MAXPULL then dx, dy = dx * MAXPULL / d, dy * MAXPULL / d; d = MAXPULL end
      local power = 7.2
      if c.cleared then st.seed = st.seed + 1; rebuild(c, st.seed); c.cleared = false end
      st.prev = c.arc
      c.arc = {}
      c.hit, c.ringAt = nil, nil
      c.stone = c.w:circle{x = SX, y = SY, r = 9, density = 4, bounce = st.bouncy and 0.75 or 0.1, friction = 0.5,
        vx = -dx * power, vy = -dy * power, tag = "stone"}
      -- fly until it hits something, then a little more
      sys.budget(sys.millis() + 3000)
      local t = 0
      while not c.hit and t < 4 do stepFor(c, 1 / 30); t = t + 1 / 30 end
      stepFor(c, 0.12)
      c.phase = 1
      ctx.redraw("partial")
      ctx.schedule(900)
    elseif g.kind == "tap" then
      -- a tap on the tower rebuilds it
      if g.x > 220 and g.y > 200 and g.y < GROUND then rebuild(c, st.seed); c.arc = nil; ctx.redraw("partial") end
    end
  end,
  tick = function(st, ctx, c)
    if not c.phase then return nil end
    sys.budget(sys.millis() + 3000)
    c.phase = c.phase + 1
    if c.phase == 2 then stepFor(c, 0.5); ctx.redraw("fast") return 800 end
    if c.phase == 3 then stepFor(c, 0.7); ctx.redraw("fast") return 800 end
    -- settle (at most a few seconds more)
    local t = 0
    while t < 3 and not c.w:settled() do stepFor(c, 0.25); t = t + 0.25 end
    if c.stone then c.w:remove(c.stone); c.stone = nil end
    local rung = 0; for _ in pairs(c.rung) do rung = rung + 1 end
    if c.broken >= c.pots and rung >= c.bells then c.cleared = true; st.cleared = (st.cleared or 0) + 1; ctx.save() end
    c.phase = nil
    ctx.redraw("partial")
    return nil
  end,
}
