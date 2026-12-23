-- phys: a small 2-D rigid-body engine for the Arcade (circles and convex polygons, impulses with friction,
-- pin joints, sleeping). Units are screen pixels and seconds; y points down. Shared by Long Shot, Keystone,
-- Marble Plumber and Demolition Postcard.
--   local P = dofile("decks/arcade/play/phys.lua")
--   local w = P.world{gravity = 1400}
--   local b = w:poly{x=, y=, verts={...} or box={w,h}, static=, density=, friction=, bounce=, angle=}
--   local c = w:circle{x=, y=, r=, ...}
--   w:pin(bodyA, bodyB or nil, x, y)        a revolute joint at world point x, y (nil B = the world)
--   w:step(dt)  -- fires w.onContact(a, b, speed, x, y) for impacts faster than w.impact (default 120 px/s)
--   w:settled() -> true when every dynamic body sleeps
if _ARCADE_PHYS then return _ARCADE_PHYS end
local P = {}
_ARCADE_PHYS = P
local sqrt, abs, cos, sin, max, min, huge = math.sqrt, math.abs, math.cos, math.sin, math.max, math.min, math.huge

local World = {}
World.__index = World

function P.world(o)
  o = o or {}
  return setmetatable({bodies = {}, joints = {}, gravity = o.gravity or 1400, iters = o.iters or 10,
    impact = o.impact or 120, slop = 0.6, baum = 0.25, time = 0}, World)
end

local function polyMass(v, density)
  -- area, centroid and inertia about the centroid of a polygon given as {x1,y1,...}
  local n = #v // 2
  local area, cx, cy, I = 0, 0, 0, 0
  for i = 1, n do
    local x1, y1 = v[2 * i - 1], v[2 * i]
    local j = i % n + 1
    local x2, y2 = v[2 * j - 1], v[2 * j]
    local cr = x1 * y2 - x2 * y1
    area = area + cr
    cx = cx + (x1 + x2) * cr; cy = cy + (y1 + y2) * cr
  end
  area = area * 0.5
  if abs(area) < 1e-6 then return 0, 0, 0, 0 end
  cx = cx / (6 * area); cy = cy / (6 * area)
  for i = 1, n do
    local x1, y1 = v[2 * i - 1] - cx, v[2 * i] - cy
    local j = i % n + 1
    local x2, y2 = v[2 * j - 1] - cx, v[2 * j] - cy
    local cr = abs(x1 * y2 - x2 * y1)
    I = I + cr * (x1 * x1 + x1 * x2 + x2 * x2 + y1 * y1 + y1 * y2 + y2 * y2)
  end
  I = I / 12 * density
  return abs(area), cx, cy, I
end

local function newBody(w, o)
  local b = {x = o.x or 0, y = o.y or 0, a = o.angle or 0, vx = o.vx or 0, vy = o.vy or 0, w = o.w or 0,
    friction = o.friction or 0.6, bounce = o.bounce or 0.05, static = o.static or false, tag = o.tag,
    sleep = 0, asleep = o.asleep or false, id = #w.bodies + 1, data = o.data}
  w.bodies[#w.bodies + 1] = b
  return b
end

function World:poly(o)
  local v = o.verts
  if o.box then local hw, hh = o.box[1] / 2, o.box[2] / 2; v = {-hw, -hh, hw, -hh, hw, hh, -hw, hh} end
  v = {table.unpack(v)}
  -- outward normal of edge i is (dy, -dx): that needs positive signed area
  local s = 0
  local n = #v // 2
  for i = 1, n do local j = i % n + 1; s = s + v[2 * i - 1] * v[2 * j] - v[2 * j - 1] * v[2 * i] end
  if s < 0 then local r = {}; for i = n, 1, -1 do r[#r + 1] = v[2 * i - 1]; r[#r + 1] = v[2 * i] end; v = r end
  local density = o.density or 1
  local area, cx, cy, I = polyMass(v, density)
  for i = 1, n do v[2 * i - 1] = v[2 * i - 1] - cx; v[2 * i] = v[2 * i] - cy end
  local b = newBody(self, o)
  if o.keepOrigin then b.x, b.y = b.x + cx, b.y + cy end
  b.kind = "poly"; b.v = v; b.n = n
  local r = 0
  for i = 1, n do r = max(r, sqrt(v[2 * i - 1] ^ 2 + v[2 * i] ^ 2)) end
  b.r = r
  -- edge normals in body space
  b.nx, b.ny = {}, {}
  for i = 1, n do
    local j = i % n + 1
    local dx, dy = v[2 * j - 1] - v[2 * i - 1], v[2 * j] - v[2 * i]
    local l = sqrt(dx * dx + dy * dy)
    b.nx[i], b.ny[i] = dy / l, -dx / l
  end
  local m = area * density / 400       -- keep masses near 1 for a 20x20 box
  if b.static then b.im, b.ii = 0, 0 else b.im = 1 / m; b.ii = 1 / (I / 400) end
  b.mass = m
  b.wv = {}; b.wnx = {}; b.wny = {}
  return b
end

function World:circle(o)
  local b = newBody(self, o)
  b.kind = "circle"; b.r = o.r or 10
  local density = o.density or 1
  local m = math.pi * b.r * b.r * density / 400
  if b.static then b.im, b.ii = 0, 0 else b.im = 1 / m; b.ii = 1 / (0.5 * m * b.r * b.r) end
  b.mass = m
  return b
end

function World:remove(b)
  for i, x in ipairs(self.bodies) do if x == b then table.remove(self.bodies, i); break end end
  for i = #self.joints, 1, -1 do local j = self.joints[i]; if j.a == b or j.b == b then table.remove(self.joints, i) end end
  for i, x in ipairs(self.bodies) do x.id = i end
end

function World:pin(a, b, x, y)
  -- anchors in each body's space
  local function local_(bd)
    if not bd then return x, y end
    local c, s = cos(-bd.a), sin(-bd.a)
    local dx, dy = x - bd.x, y - bd.y
    return dx * c - dy * s, dx * s + dy * c
  end
  local ax, ay = local_(a); local bx, by = local_(b)
  local j = {a = a, b = b, ax = ax, ay = ay, bx = bx, by = by}
  self.joints[#self.joints + 1] = j
  return j
end

-- world-space vertices and normals for a polygon
local function update(b)
  if b.kind ~= "poly" then return end
  local c, s = cos(b.a), sin(b.a)
  local v, wv, nx, ny, wnx, wny = b.v, b.wv, b.nx, b.ny, b.wnx, b.wny
  local minx, miny, maxx, maxy = huge, huge, -huge, -huge
  for i = 1, b.n do
    local x, y = v[2 * i - 1], v[2 * i]
    local X, Y = b.x + x * c - y * s, b.y + x * s + y * c
    wv[2 * i - 1], wv[2 * i] = X, Y
    if X < minx then minx = X end; if X > maxx then maxx = X end
    if Y < miny then miny = Y end; if Y > maxy then maxy = Y end
    wnx[i], wny[i] = nx[i] * c - ny[i] * s, nx[i] * s + ny[i] * c
  end
  b.minx, b.miny, b.maxx, b.maxy = minx, miny, maxx, maxy
end
P.update = update

-- returns the polygon's world vertices as a flat list (for drawing)
function P.verts(b) update(b); return b.wv end

local function findMaxSep(A, B)
  local best, bi = -huge, 1
  local av, anx, any_ = A.wv, A.wnx, A.wny
  local bv = B.wv
  for i = 1, A.n do
    local nx, ny = anx[i], any_[i]
    local px, py = av[2 * i - 1], av[2 * i]
    local sep = huge
    for k = 1, B.n do
      local d = (bv[2 * k - 1] - px) * nx + (bv[2 * k] - py) * ny
      if d < sep then sep = d end
    end
    if sep > best then best, bi = sep, i end
  end
  return best, bi
end

local function polyPoly(A, B, out)
  local sa, ea = findMaxSep(A, B)
  if sa > 0 then return end
  local sb, eb = findMaxSep(B, A)
  if sb > 0 then return end
  local R, I, e, flip
  if sb > sa + 0.1 then R, I, e, flip = B, A, eb, true else R, I, e, flip = A, B, ea, false end
  local nx, ny = R.wnx[e], R.wny[e]
  -- incident edge: most anti-parallel normal on I
  local ie, md = 1, huge
  for i = 1, I.n do local d = I.wnx[i] * nx + I.wny[i] * ny; if d < md then md, ie = d, i end end
  local i2 = ie % I.n + 1
  local p1x, p1y, p2x, p2y = I.wv[2 * ie - 1], I.wv[2 * ie], I.wv[2 * i2 - 1], I.wv[2 * i2]
  local e2 = e % R.n + 1
  local r1x, r1y, r2x, r2y = R.wv[2 * e - 1], R.wv[2 * e], R.wv[2 * e2 - 1], R.wv[2 * e2]
  local tx, ty = r2x - r1x, r2y - r1y
  local tl = sqrt(tx * tx + ty * ty); tx, ty = tx / tl, ty / tl
  -- clip the incident segment to the reference edge's side planes
  local function clip(ax, ay, bx, by, cx, cy, off)
    local da, db = cx * ax + cy * ay - off, cx * bx + cy * by - off
    local res = {}
    if da <= 0 then res[#res + 1] = {ax, ay} end
    if db <= 0 then res[#res + 1] = {bx, by} end
    if da * db < 0 then local t = da / (da - db); res[#res + 1] = {ax + (bx - ax) * t, ay + (by - ay) * t} end
    return res
  end
  local c1 = clip(p1x, p1y, p2x, p2y, -tx, -ty, -(tx * r1x + ty * r1y))
  if #c1 < 2 then return end
  local c2 = clip(c1[1][1], c1[1][2], c1[2][1], c1[2][2], tx, ty, tx * r2x + ty * r2y)
  if #c2 < 2 then return end
  local front = nx * r1x + ny * r1y
  local pts = {}
  for k = 1, 2 do
    local sep = nx * c2[k][1] + ny * c2[k][2] - front
    if sep <= 0 then pts[#pts + 1] = {x = c2[k][1], y = c2[k][2], d = -sep} end
  end
  if #pts == 0 then return end
  if flip then nx, ny = -nx, -ny end
  out[#out + 1] = {a = A, b = B, nx = nx, ny = ny, pts = pts}
end

local function circlePoly(C, Pl, out, swap)
  -- normal from the polygon to the circle
  local cx, cy, r = C.x, C.y, C.r
  local best, bi = -huge, 1
  for i = 1, Pl.n do
    local s = (cx - Pl.wv[2 * i - 1]) * Pl.wnx[i] + (cy - Pl.wv[2 * i]) * Pl.wny[i]
    if s > r then return end
    if s > best then best, bi = s, i end
  end
  local i2 = bi % Pl.n + 1
  local v1x, v1y, v2x, v2y = Pl.wv[2 * bi - 1], Pl.wv[2 * bi], Pl.wv[2 * i2 - 1], Pl.wv[2 * i2]
  local nx, ny, d, px, py
  if best < 1e-6 then
    nx, ny = Pl.wnx[bi], Pl.wny[bi]; d = r - best
  else
    local ex, ey = v2x - v1x, v2y - v1y
    local u1 = (cx - v1x) * ex + (cy - v1y) * ey
    local u2 = (cx - v2x) * -ex + (cy - v2y) * -ey
    if u1 <= 0 then
      local dx, dy = cx - v1x, cy - v1y; local l = sqrt(dx * dx + dy * dy)
      if l > r or l == 0 then return end
      nx, ny, d = dx / l, dy / l, r - l
    elseif u2 <= 0 then
      local dx, dy = cx - v2x, cy - v2y; local l = sqrt(dx * dx + dy * dy)
      if l > r or l == 0 then return end
      nx, ny, d = dx / l, dy / l, r - l
    else
      nx, ny = Pl.wnx[bi], Pl.wny[bi]; d = r - best
    end
  end
  px, py = cx - nx * r, cy - ny * r
  if swap then out[#out + 1] = {a = C, b = Pl, nx = -nx, ny = -ny, pts = {{x = px, y = py, d = d}}}
  else out[#out + 1] = {a = Pl, b = C, nx = nx, ny = ny, pts = {{x = px, y = py, d = d}}} end
end

local function circleCircle(A, B, out)
  local dx, dy = B.x - A.x, B.y - A.y
  local rr = A.r + B.r
  local l2 = dx * dx + dy * dy
  if l2 >= rr * rr then return end
  local l = sqrt(l2)
  local nx, ny = 1, 0
  if l > 0 then nx, ny = dx / l, dy / l end
  out[#out + 1] = {a = A, b = B, nx = nx, ny = ny, pts = {{x = A.x + nx * A.r, y = A.y + ny * A.r, d = rr - l}}}
end

local function wake(b) if b.asleep then b.asleep = false; b.sleep = 0 end end
P.wake = wake

function World:step(dt)
  local bodies, g = self.bodies, self.gravity
  self.time = self.time + dt
  for _, b in ipairs(bodies) do
    if not b.static and not b.asleep then
      b.vy = b.vy + g * dt
      b.vx = b.vx * 0.9995; b.w = b.w * 0.998
    end
    update(b)
    if b.kind == "circle" then b.minx, b.miny, b.maxx, b.maxy = b.x - b.r, b.y - b.r, b.x + b.r, b.y + b.r end
  end
  -- contacts
  local cs = {}
  local n = #bodies
  for i = 1, n do
    local A = bodies[i]
    for j = i + 1, n do
      local B = bodies[j]
      if not ((A.static or A.asleep) and (B.static or B.asleep)) and not (A.nocollide and A.nocollide == B.nocollide)
        and A.minx <= B.maxx and B.minx <= A.maxx and A.miny <= B.maxy and B.miny <= A.maxy then
        if A.kind == "poly" and B.kind == "poly" then polyPoly(A, B, cs)
        elseif A.kind == "circle" and B.kind == "circle" then circleCircle(A, B, cs)
        elseif A.kind == "circle" then circlePoly(A, B, cs, true)
        else circlePoly(B, A, cs, false) end
      end
    end
  end
  -- prepare
  local inv = 1 / dt
  for _, c in ipairs(cs) do
    local A, B = c.a, c.b
    if A.asleep and not B.static then wake(A) end
    if B.asleep and not A.static then wake(B) end
    c.mu = sqrt(A.friction * B.friction)
    c.e = max(A.bounce, B.bounce)
    local nx, ny = c.nx, c.ny
    local tx, ty = -ny, nx
    for _, p in ipairs(c.pts) do
      local rax, ray, rbx, rby = p.x - A.x, p.y - A.y, p.x - B.x, p.y - B.y
      p.rax, p.ray, p.rbx, p.rby = rax, ray, rbx, rby
      local rna, rnb = rax * ny - ray * nx, rbx * ny - rby * nx
      p.mn = 1 / (A.im + B.im + A.ii * rna * rna + B.ii * rnb * rnb)
      local rta, rtb = rax * ty - ray * tx, rbx * ty - rby * tx
      p.mt = 1 / (A.im + B.im + A.ii * rta * rta + B.ii * rtb * rtb)
      local dvx = (B.vx - B.w * rby) - (A.vx - A.w * ray)
      local dvy = (B.vy + B.w * rbx) - (A.vy + A.w * rax)
      local vn = dvx * nx + dvy * ny
      p.bias = self.baum * inv * max(0, p.d - self.slop)
      p.rest = (vn < -self.impact * 0.5) and -c.e * vn or 0
      p.pn, p.pt = 0, 0
      if vn < -self.impact and self.onContact then self.onContact(A, B, -vn, p.x, p.y) end
    end
  end
  -- joints
  for _, j in ipairs(self.joints) do
    local A, B = j.a, j.b
    local function world_(bd, lx, ly)
      if not bd then return lx, ly, 0, 0 end
      local c, s = cos(bd.a), sin(bd.a)
      local rx, ry = lx * c - ly * s, lx * s + ly * c
      return bd.x + rx, bd.y + ry, rx, ry
    end
    local pax, pay, rax, ray = world_(A, j.ax, j.ay)
    local pbx, pby, rbx, rby = world_(B, j.bx, j.by)
    j.rax, j.ray, j.rbx, j.rby = rax, ray, rbx, rby
    j.ex, j.ey = (pbx - pax) * 0.2 * inv, (pby - pay) * 0.2 * inv
    if A and A.asleep then wake(A) end
    if B and B.asleep then wake(B) end
  end
  -- solve
  for _ = 1, self.iters do
    for _, j in ipairs(self.joints) do
      local A, B = j.a, j.b
      local ima, iia = A and A.im or 0, A and A.ii or 0
      local imb, iib = B and B.im or 0, B and B.ii or 0
      local rax, ray, rbx, rby = j.rax, j.ray, j.rbx, j.rby
      local avx, avy, aw = A and A.vx or 0, A and A.vy or 0, A and A.w or 0
      local bvx, bvy, bw = B and B.vx or 0, B and B.vy or 0, B and B.w or 0
      local dvx = (bvx - bw * rby) - (avx - aw * ray) + j.ex
      local dvy = (bvy + bw * rbx) - (avy + aw * rax) + j.ey
      -- 2x2 effective mass
      local k11 = ima + imb + iia * ray * ray + iib * rby * rby
      local k12 = -iia * rax * ray - iib * rbx * rby
      local k22 = ima + imb + iia * rax * rax + iib * rbx * rbx
      local det = k11 * k22 - k12 * k12
      if det ~= 0 then
        local ix = -(k22 * dvx - k12 * dvy) / det
        local iy = -(-k12 * dvx + k11 * dvy) / det
        if A then A.vx = A.vx - ix * ima; A.vy = A.vy - iy * ima; A.w = A.w - iia * (rax * iy - ray * ix) end
        if B then B.vx = B.vx + ix * imb; B.vy = B.vy + iy * imb; B.w = B.w + iib * (rbx * iy - rby * ix) end
      end
    end
    for _, c in ipairs(cs) do
      local A, B, nx, ny = c.a, c.b, c.nx, c.ny
      local tx, ty = -ny, nx
      for _, p in ipairs(c.pts) do
        local rax, ray, rbx, rby = p.rax, p.ray, p.rbx, p.rby
        local dvx = (B.vx - B.w * rby) - (A.vx - A.w * ray)
        local dvy = (B.vy + B.w * rbx) - (A.vy + A.w * rax)
        local vn = dvx * nx + dvy * ny
        local dp = p.mn * (-vn + p.bias + p.rest)
        local p0 = p.pn; p.pn = max(p0 + dp, 0); dp = p.pn - p0
        local ix, iy = dp * nx, dp * ny
        A.vx = A.vx - ix * A.im; A.vy = A.vy - iy * A.im; A.w = A.w - A.ii * (rax * iy - ray * ix)
        B.vx = B.vx + ix * B.im; B.vy = B.vy + iy * B.im; B.w = B.w + B.ii * (rbx * iy - rby * ix)
        -- friction
        dvx = (B.vx - B.w * rby) - (A.vx - A.w * ray)
        dvy = (B.vy + B.w * rbx) - (A.vy + A.w * rax)
        local vt = dvx * tx + dvy * ty
        local dt_ = -p.mt * vt
        local lim = c.mu * p.pn
        local t0 = p.pt; p.pt = max(-lim, min(lim, t0 + dt_)); dt_ = p.pt - t0
        ix, iy = dt_ * tx, dt_ * ty
        A.vx = A.vx - ix * A.im; A.vy = A.vy - iy * A.im; A.w = A.w - A.ii * (rax * iy - ray * ix)
        B.vx = B.vx + ix * B.im; B.vy = B.vy + iy * B.im; B.w = B.w + B.ii * (rbx * iy - rby * ix)
      end
    end
  end
  -- integrate and sleep
  for _, b in ipairs(bodies) do
    if not b.static and not b.asleep then
      b.x = b.x + b.vx * dt; b.y = b.y + b.vy * dt; b.a = b.a + b.w * dt
      local e = b.vx * b.vx + b.vy * b.vy + (b.w * b.r) ^ 2
      if e < 64 then
        b.sleep = b.sleep + dt
        if b.sleep > 0.4 then b.asleep = true; b.vx, b.vy, b.w = 0, 0, 0 end
      else b.sleep = 0 end
      if b.y > 3000 or b.x < -2000 or b.x > 2500 then b.asleep = true; b.gone = true end
    end
  end
  self.contacts = cs
end

function World:settled()
  for _, b in ipairs(self.bodies) do if not b.static and not b.asleep then return false end end
  return true
end

-- run up to `secs` of simulated time in steps of `dt` (default 1/60), returns true when everything sleeps
function World:run(secs, dt)
  dt = dt or 1 / 60
  local t = 0
  while t < secs do
    self:step(dt); t = t + dt
    if self:settled() then return true end
  end
  return self:settled()
end

-- draw a body with a transform: scale s, offset ox, oy. style: "solid" | "hatch" | "outline" | level number
function P.draw(b, style, s, ox, oy, K)
  s = s or 1; ox = ox or 0; oy = oy or 0
  if b.kind == "circle" then
    local cx, cy, r = math.floor(ox + b.x * s), math.floor(oy + b.y * s), math.max(1, math.floor(b.r * s))
    if style == "outline" then gfx.circle(cx, cy, r, 0, false, 2)
    elseif style == "solid" then gfx.circle(cx, cy, r, 0, true)
    else gfx.circle(cx, cy, r, 255, true); gfx.circle(cx, cy, r, 0, false, 2) end
    return
  end
  update(b)
  local xy = {}
  for i = 1, #b.wv do xy[i] = (i % 2 == 1) and (ox + b.wv[i] * s) or (oy + b.wv[i] * s) end
  if style == "solid" then gfx.poly(xy, 0, true)
  elseif style == "outline" then gfx.poly(xy, 0, false, 2)
  else
    gfx.poly(xy, 255, true)
    if K and style then K.polyFill(xy, type(style) == "number" and style or 7, type(style) == "string" and style or nil) end
    gfx.poly(xy, 0, false, 2)
  end
end

return P
