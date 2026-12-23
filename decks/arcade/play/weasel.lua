-- Grapple Weasel: the ermine swings from anchor to anchor. Tap an anchor in reach (the dotted circle) and it
-- grapples, swings, lets go and lands; the whole move appears as a ribbon of poses. Swipe up or down to let go
-- later or sooner (the little gauge). There's no falling to death: a missed swing lands on a lower ledge.
-- Acorns and feathers hang along the routes.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local REACH = 270
local GRAV = 900
local FLOOR = 760

local function screen(n)
  -- ledges {x0, x1, y}, anchors {x, y}, goodies {x, y, kind}
  local r = K.rng(n * 4421 + 9)
  local S = {n = n, ledges = {}, anchors = {}, goodies = {}, biome = ({"snow", "cave", "roof"})[(n // 3) % 3 + 1]}
  S.ledges[1] = {0, 110, 560 + r(0, 80)}           -- the start ledge
  S.ledges[#S.ledges + 1] = {0, K.W, FLOOR}         -- the floor: always a route
  local x = 160
  while x < K.W - 60 do
    local w = r(60, 120)
    S.ledges[#S.ledges + 1] = {x, math.min(K.W, x + w), r(330, 690)}
    x = x + w + r(50, 110)
  end
  S.ledges[#S.ledges + 1] = {K.W - 70, K.W, r(420, 620)}   -- the exit ledge
  for i = 1, 4 + r(0, 2) do S.anchors[i] = {50 + (i - 1) * (380 / 4) + r(-20, 20), r(140, 330)} end
  for i = 1, 3 do S.goodies[i] = {r(80, 420), r(200, 520), (r() < 0.6) and "acorn" or "feather"} end
  return S
end

local function onLedge(S, x, y)
  for _, l in ipairs(S.ledges) do if x >= l[1] - 4 and x <= l[2] + 4 and math.abs(y - l[3]) < 3 then return l end end
end

-- swing from (x, y) around anchor (ax, ay), let go at `release` (0..1), then fly until landing.
-- returns a list of samples {x, y, a, phase}
local function move(S, x, y, vx, vy, ax, ay, release)
  local L = K.dist(x, y, ax, ay)
  local th = math.atan(x - ax, y - ay)            -- angle from straight down
  local dir = (ax >= x) and 1 or -1
  -- tangential speed from current velocity plus a kick toward the swing
  local tx, ty = math.cos(th), -math.sin(th)
  local om = (vx * tx + vy * ty) / L + dir * 1.6
  local out = {}
  local dt = 1 / 120
  local limit = (0.25 + release * 0.9) * dir      -- release angle past the bottom
  for i = 1, 600 do
    local acc = -GRAV / L * math.sin(th)
    om = om + acc * dt; th = th + om * dt
    x, y = ax + math.sin(th) * L, ay + math.cos(th) * L
    if i % 6 == 0 then out[#out + 1] = {x = x, y = y, a = th + math.pi / 2 * dir, ph = "swing"} end
    if (dir > 0 and th >= limit) or (dir < 0 and th <= limit) or (om * dir < 0) then break end
  end
  vx, vy = om * L * math.cos(th), -om * L * math.sin(th)
  -- flight
  for i = 1, 800 do
    local px, py = x, y
    vy = vy + GRAV * dt
    x, y = x + vx * dt, y + vy * dt
    if x < 6 then x, vx = 6, -vx * 0.3 end
    if i % 7 == 0 then out[#out + 1] = {x = x, y = y, a = math.atan(vy, vx), ph = "fly"} end
    if vy > 0 then
      for _, l in ipairs(S.ledges) do
        if py <= l[3] and y >= l[3] and x >= l[1] and x <= l[2] then
          out[#out + 1] = {x = x, y = l[3], a = 0, ph = "land"}
          return out, x, l[3]
        end
      end
    end
    if x > K.W + 10 then
      -- off the right edge: on to the next screen
      out[#out + 1] = {x = x, y = y, a = 0, ph = "exit"}
      return out, x, y, true
    end
  end
  out[#out + 1] = {x = x, y = FLOOR, a = 0, ph = "land"}
  return out, K.clamp(x, 10, K.W - 10), FLOOR
end

-- the ermine: white coat, black tail tip, drawn around (x, y) along heading a
local function ermine(x, y, a, pose, bold)
  local c, s = math.cos(a), math.sin(a)
  local function P(lx, ly) return x + lx * c - ly * s, y + lx * s + ly * c end
  local body = {}
  local stretch = pose == "fly" and 1.25 or (pose == "swing" and 1.1 or 1)
  for k = 0, 11 do
    local t = k / 12 * 6.2832
    local bx, by = P(math.cos(t) * 20 * stretch, math.sin(t) * 7 - 8)
    body[#body + 1] = bx; body[#body + 1] = by
  end
  gfx.poly(body, 255, true); gfx.poly(body, 0, false, bold and 2 or 1)
  local hx, hy = P(22 * stretch, -12)
  gfx.circle(math.floor(hx), math.floor(hy), 7, 255, true); gfx.circle(math.floor(hx), math.floor(hy), 7, 0, false, bold and 2 or 1)
  local ex, ey = P(24 * stretch, -15); gfx.fill(math.floor(ex), math.floor(ey), 2, 2, 0)
  local ox, oy = P(18 * stretch, -19); gfx.circle(math.floor(ox), math.floor(oy), 3, 0, false, 1)
  -- tail with the black tip
  local t1x, t1y = P(-20 * stretch, -10); local t2x, t2y = P(-34 * stretch, pose == "land" and -20 or -6)
  gfx.line(math.floor(t1x), math.floor(t1y), math.floor(t2x), math.floor(t2y), 0, 2)
  gfx.circle(math.floor(t2x), math.floor(t2y), 4, 0, true)
  -- legs
  for _, lx in ipairs({-12, 12}) do
    local ax, ay = P(lx * stretch, -2)
    local bx, by = P(lx * stretch + (pose == "fly" and -6 or 0), pose == "land" and 0 or 6)
    gfx.line(math.floor(ax), math.floor(ay), math.floor(bx), math.floor(by), 0, 2)
  end
end

local function scenery(S)
  local r = K.rng(S.n)
  if S.biome == "snow" then
    for _ = 1, 6 do
      local x, h = r(0, K.W), r(120, 260)
      local base = FLOOR
      gfx.poly({x, base - h, x - 34, base, x + 34, base}, 0, false, 1)
      for k = 1, 4 do local yy = base - h + k * h // 5; gfx.line(x - k * 7, yy, x + k * 7, yy, 0, 1) end
    end
    for _ = 1, 60 do gfx.fill(r(0, K.W), r(K.BAR, FLOOR), 2, 2, 0) end
  elseif S.biome == "cave" then
    gfx.pattern(0, K.BAR, K.W, 50, 10)
    for x = 0, K.W, 30 do local h = r(20, 90); gfx.poly({x, K.BAR + 50, x + 15, K.BAR + 50 + h, x + 30, K.BAR + 50}, 0, true) end
  else
    for x = 0, K.W, 60 do local h = r(80, 260); gfx.pattern(x, FLOOR - h, 52, h, 2); gfx.rect(x, FLOOR - h, 52, h, 0, 1) end
    gfx.circle(400, K.BAR + 70, 30, 0, false, 2)
  end
end

local function goodie(g)
  local x, y = math.floor(g[1]), math.floor(g[2])
  if g[3] == "acorn" then gfx.ellipse(x, y + 4, 7, 9, 0, true); gfx.fill(x - 8, y - 6, 16, 5, 0); gfx.line(x, y - 6, x + 3, y - 11, 0, 2)
  else gfx.line(x - 10, y + 10, x + 10, y - 10, 0, 1); for k = -8, 8, 3 do gfx.line(x + k, y - k, x + k - 6, y - k - 3, 0, 1) end end
end

return K.game{
  title = "Grapple Weasel",
  enter = function(st, ctx, c)
    st.n = st.n or 1; st.release = st.release or 0.5; st.acorns = st.acorns or 0; st.feathers = st.feathers or 0
    c.S = screen(st.n)
    if st.got then for _, i in ipairs(st.got) do c.S.goodies[i] = nil end end
    if not st.x then local l = c.S.ledges[1]; st.x, st.y = 50, l[3] end
  end,
  draw = function(st, ctx, c)
    local S = c.S
    scenery(S)
    for _, l in ipairs(S.ledges) do
      if l[3] < FLOOR then
        gfx.fill(l[1], l[3], l[2] - l[1], 10, 0)
        if S.biome == "snow" then gfx.rrect(l[1] - 2, l[3] - 5, l[2] - l[1] + 4, 8, 4, 255, true); gfx.rrect(l[1] - 2, l[3] - 5, l[2] - l[1] + 4, 8, 4, 0, false, 1) end
      else gfx.line(0, FLOOR, K.W, FLOOR, 0, 3); gfx.pattern(0, FLOOR + 3, K.W, K.H - FLOOR - 3, 4) end
    end
    for _, g in pairs(S.goodies) do goodie(g) end
    -- anchors: rings, the reachable ones bold
    for i, a in ipairs(S.anchors) do
      local inreach = not c.ribbon and K.dist(a[1], a[2], st.x, st.y - 10) <= REACH
      gfx.circle(math.floor(a[1]), math.floor(a[2]), 9, 0, false, inreach and 3 or 1)
      if S.biome ~= "roof" then gfx.line(math.floor(a[1]), math.floor(a[2]) - 9, math.floor(a[1]), K.BAR, 0, 1) end
      ui.target(math.floor(a[1]) - 26, math.floor(a[2]) - 26, 52, 52, "anchor", i)
    end
    -- the ribbon of poses
    if c.ribbon then
      local A = c.anchor
      local first = c.ribbon[1]
      if A then gfx.line(math.floor(A[1]), math.floor(A[2]), math.floor(first.x), math.floor(first.y), 0, 1) end
      for i, p in ipairs(c.ribbon) do
        if i % 2 == 1 or i == #c.ribbon then ermine(p.x, p.y, p.a, p.ph, i == #c.ribbon) end
        if A and p.ph == "swing" and i % 4 == 1 then gfx.line(math.floor(A[1]), math.floor(A[2]), math.floor(p.x), math.floor(p.y), 0, 1) end
      end
    else
      ermine(st.x, st.y - 6, 0, "stand", true)
      for k = 0, 35 do
        local a = k / 36 * 6.2832
        gfx.fill(math.floor(st.x + math.cos(a) * REACH), math.floor(st.y - 10 + math.sin(a) * REACH), 2, 2, 0)
      end
    end
    -- the release gauge and the tally
    gfx.rect(K.W - 26, K.BAR + 12, 14, 90, 0, 1)
    local gy = K.BAR + 12 + math.floor((1 - st.release) * 84)
    gfx.fill(K.W - 30, gy, 22, 6, 0)
    gfx.text(st.acorns .. " \u{25CF}  " .. st.feathers .. " \u{2767}", 12, K.BAR + 8, {font = "small"})
    gfx.text(tostring(st.n), K.W - 80, K.BAR + 8, {font = "fell_sc", align = "right", width = 44})
  end,
  input = function(st, ctx, c, g)
    if g.kind == "drag" then
      local dy = g.y0 - g.y1
      if math.abs(dy) > 30 then st.release = K.clamp(st.release + dy / 300, 0, 1); ctx.save(); ctx.redraw("fast") end
    end
  end,
  onIcon = function(st, ctx, c, id, data)
    if id ~= "anchor" then return end
    local a = c.S.anchors[data]
    if c.ribbon then c.ribbon = nil end
    if K.dist(a[1], a[2], st.x, st.y - 10) > REACH then return true end
    local rib, x, y, exit = move(c.S, st.x, st.y - 10, 0, 0, a[1], a[2], st.release)
    c.ribbon, c.anchor = rib, a
    -- goodies brushed on the way
    st.got = st.got or {}
    for i, gd in pairs(c.S.goodies) do
      for _, p in ipairs(rib) do
        if K.dist(p.x, p.y, gd[1], gd[2]) < 30 then
          if gd[3] == "acorn" then st.acorns = st.acorns + 1 else st.feathers = st.feathers + 1 end
          if (st.acorns + st.feathers) % 10 == 0 then K.addTrinket({k = gd[3], from = "weasel"}) end
          c.S.goodies[i] = nil; st.got[#st.got + 1] = i; break
        end
      end
    end
    if exit then
      st.n = st.n + 1; st.got = {}
      c.next = true
    else st.x, st.y = x, y end
    ctx.save()
    ctx.redraw("fast")
    ctx.schedule(2200)
    return true
  end,
  tick = function(st, ctx, c)
    if c.next then
      c.next = nil; c.S = screen(st.n); local l = c.S.ledges[1]; st.x, st.y = 50, l[3]
      c.ribbon = nil; ctx.redraw("full")
    elseif c.ribbon then c.ribbon = nil; ctx.redraw("partial") end
    return nil
  end,
}
