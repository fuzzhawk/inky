-- art: procedural motifs for cards and comic panels, drawn with gfx into a box.
-- art.draw(kind, x, y, w, h, opts)   opts.seed (number or string), opts.color, opts.bg
-- kinds: sigil moon stars waves eye tower ship tiles roll tape numbers(grid) door spiral radio mountains sun figure grid wheel candle tree hand key
local ui = require("ui")
local art = {}
local sin, cos, pi, floor = math.sin, math.cos, math.pi, math.floor

local function seedOf(s) if type(s) == "string" then return ui.hash(s) end return s or 7 end

function art.sigil(x, y, w, h, o)
  local r = ui.rng(seedOf(o.seed))
  local cx, cy, R = x + w // 2, y + h // 2, math.min(w, h) // 2 - 10
  local c = o.color or 0
  if o.ring ~= false then gfx.circle(cx, cy, R, c, false, 2); gfx.circle(cx, cy, R - 8, c, false, 1) end
  local n = 5 + r(4)
  local pts = {}
  for i = 1, n do
    local a = r() * 2 * pi; local d = (0.25 + r() * 0.6) * (R - 14)
    pts[i] = {cx + floor(cos(a) * d), cy + floor(sin(a) * d)}
  end
  for i = 1, n - 1 do gfx.line(pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2], c, 3) end
  gfx.circle(pts[1][1], pts[1][2], 7, c, false, 3)                                   -- start: circle
  local a, b = pts[n], pts[n - 1]                                                   -- end: crossbar
  local dx, dy = a[1] - b[1], a[2] - b[2]; local L = math.max(1, math.sqrt(dx * dx + dy * dy))
  gfx.line(a[1] - floor(dy / L * 12), a[2] + floor(dx / L * 12), a[1] + floor(dy / L * 12), a[2] - floor(dx / L * 12), c, 3)
  for i = 2, n - 1, 2 do gfx.circle(pts[i][1], pts[i][2], 3, c, true) end
end

-- moon: phase 0 new .. 0.5 full .. 1 new (waxing lit on the right)
function art.moon(x, y, w, h, o)
  local cx, cy, R = x + w // 2, y + h // 2, math.min(w, h) // 2 - 4
  local ph = o.phase or 0.5
  local c, bg = o.color or 0, o.bg or 255
  gfx.circle(cx, cy, R, c, true)
  -- lit part: for each row, light the span between the terminator and the limb
  local k = cos(ph * 2 * pi)           -- 1 new, -1 full
  for dy = -R, R do
    local half = math.sqrt(R * R - dy * dy)
    local term = half * k
    local x0, x1
    if ph < 0.5 then x0, x1 = floor(term), floor(half) else x0, x1 = -floor(half), floor(-term) end
    if x1 > x0 then gfx.fill(cx + x0, cy + dy, x1 - x0, 1, bg) end
  end
  gfx.circle(cx, cy, R, c, false, 2)
end
function art.moonPhase(t)               -- 0..1 from a unix time (synodic month from a known new moon)
  local days = (t - 947182440) / 86400
  local p = (days % 29.530588853) / 29.530588853
  return p
end
function art.moonName(p)
  local names = {"new moon", "waxing crescent", "first quarter", "waxing gibbous", "full moon", "waning gibbous", "last quarter", "waning crescent"}
  return names[floor(p * 8 + 0.5) % 8 + 1]
end

function art.stars(x, y, w, h, o)
  local r = ui.rng(seedOf(o.seed)); local c = o.color or 0
  for _ = 1, (o.count or (w * h) // 900) do
    local sx, sy = x + r(w) - 1, y + r(h) - 1
    local s = r(10)
    if s > 9 then
      gfx.line(sx - 5, sy, sx + 5, sy, c); gfx.line(sx, sy - 5, sx, sy + 5, c); gfx.circle(sx, sy, 1, c, true)
    elseif s > 6 then gfx.circle(sx, sy, 1, c, true) else gfx.pixel(sx, sy, c) end
  end
end
function art.waves(x, y, w, h, o)
  local c = o.color or 0; local rows = o.rows or 7; local amp = o.amp or 6
  for i = 0, rows - 1 do
    local yy = y + floor((i + 0.5) * h / rows); local px, py
    for xx = x, x + w, 6 do
      local ny = yy + floor(sin((xx + i * 17) / 18) * amp)
      if px then gfx.line(px, py, xx, ny, c, 2) end
      px, py = xx, ny
    end
  end
end
function art.eye(x, y, w, h, o)
  local c = o.color or 0
  local cx, cy = x + w // 2, y + h // 2; local rw, rh = math.min(w, h * 2) // 2 - 6, math.min(w, h * 2) // 5
  local top, bot = {}, {}
  for i = 0, 24 do
    local t = i / 24; local xx = cx - rw + floor(t * 2 * rw); local yy = floor(sin(t * pi) * rh)
    top[#top + 1] = xx; top[#top + 1] = cy - yy; bot[#bot + 1] = xx; bot[#bot + 1] = cy + yy
  end
  local poly = {}
  for i = 1, #top, 2 do poly[#poly + 1] = top[i]; poly[#poly + 1] = top[i + 1] end
  for i = #bot - 1, 1, -2 do poly[#poly + 1] = bot[i]; poly[#poly + 1] = bot[i + 1] end
  gfx.poly(poly, c, false, 3)
  gfx.circle(cx, cy, rh - 4, c, true); gfx.circle(cx, cy, (rh - 4) // 2, 255, true); gfx.circle(cx, cy, (rh - 4) // 4, c, true)
  if o.rays ~= false then
    for i = 0, 10 do
      local a = pi + i * pi / 10
      gfx.line(cx + floor(cos(a) * (rw * 0.55)), cy + floor(sin(a) * (rh + 12)), cx + floor(cos(a) * (rw * 0.75)), cy + floor(sin(a) * (rh + 40)), c, 2)
    end
  end
end
function art.tower(x, y, w, h, o)
  local c = o.color or 0
  local bw = w // 4; local bx = x + (w - bw) // 2; local top = y + h // 6
  gfx.poly({bx, y + h, bx + bw, y + h, bx + bw - bw // 6, top, bx + bw // 6, top}, c, true)
  gfx.fill(bx - 6, top - 14, bw + 12, 14, c)
  for i = 0, 3 do gfx.fill(bx - 6 + i * (bw + 12) // 4, top - 26, (bw + 12) // 8, 12, c) end
  for i = 1, 3 do gfx.fill(x + w // 2 - 4, top + i * (y + h - top) // 4 - 10, 8, 14, 255) end
  if o.lightning then gfx.poly({x + w - 20, y, x + w // 2 + 30, top - 30, x + w // 2 + 46, top - 30, x + w // 2 + 10, top + 30}, c, true) end
  gfx.line(x, y + h - 1, x + w, y + h - 1, c, 3)
end
-- ship: a two-masted sailing ship on a swell. o.sails = false for bare masts (abandoned), o.facing = "left"
function art.ship(x, y, w, h, o)
  local c = o.color or 0
  local flip = o.facing == "left"
  local function X(fx) return flip and x + w - fx or x + fx end
  local wl = y + h * 3 // 4                                     -- waterline
  local hl, hr = w // 8, w * 7 // 8                             -- hull ends
  gfx.poly({X(hl), wl - h // 12, X(hr + w // 16), wl - h // 10, X(hr - w // 14), wl + h // 14, X(hl + w // 14), wl + h // 14}, c, true)
  gfx.line(X(hr), wl - h // 10, X(hr + w // 7), wl - h // 6, c, 2)                       -- bowsprit
  local masts = {w * 3 // 8, w * 5 // 8}
  for i, mx in ipairs(masts) do
    local top = y + h // 10 + (i == 1 and h // 20 or 0)
    gfx.line(X(mx), wl - h // 12, X(mx), top, c, 3)
    for k = 0, 2 do
      local yy = top + 6 + k * (wl - h // 8 - top) // 3
      local sw = w // 7 - k * 2 + (k == 2 and w // 40 or 0)
      gfx.line(X(mx - sw), yy, X(mx + sw), yy, c, 2)                                       -- yards
      if o.sails ~= false then
        local y2 = top + 6 + (k + 1) * (wl - h // 8 - top) // 3 - 6
        gfx.poly({X(mx - sw), yy, X(mx + sw), yy, X(mx + sw - 3), y2, X(mx - sw + 3), y2}, c, false)
        gfx.line(X(mx - sw + 3), y2, X(mx + sw - 3), y2, c, 1)
      elseif k == 1 then
        gfx.line(X(mx + sw), yy, X(mx + sw - 8), yy + h // 9, c, 1)                       -- a loose sheet
      end
    end
    gfx.line(X(mx), top, X(i == 1 and hl or hr + w // 7), i == 1 and wl - h // 10 or wl - h // 6, c, 1)   -- stays
  end
  for k = 0, 2 do                                                                          -- swell
    local yy = wl + h // 14 + 6 + k * 10
    for xx = x, x + w - 24, 24 do gfx.line(xx, yy + (k % 2) * 3, xx + 12, yy - 4 + (k % 2) * 3, c, 1); gfx.line(xx + 12, yy - 4 + (k % 2) * 3, xx + 24, yy + (k % 2) * 3, c, 1) end
  end
end
function art.door(x, y, w, h, o)
  local c = o.color or 0
  local dw, dh = w // 2, h * 3 // 4; local dx, dy = x + (w - dw) // 2, y + h - dh
  gfx.fill(dx, dy + dw // 2, dw, dh - dw // 2, c); gfx.circle(dx + dw // 2, dy + dw // 2, dw // 2, c, true)
  if o.open ~= false then
    gfx.poly({dx + dw // 2, dy + 20, dx + dw - 8, dy + dw // 2, dx + dw - 8, y + h - 4, dx + dw // 2, y + h - 4}, 255, true)
    gfx.pattern(dx + dw // 2 + 4, dy + dw // 2 + 10, dw // 2 - 14, dh - dw // 2 - 20, 4)
  end
  gfx.line(x, y + h - 1, x + w, y + h - 1, c, 2)
end
function art.spiral(x, y, w, h, o)
  local c = o.color or 0; local cx, cy = x + w // 2, y + h // 2; local R = math.min(w, h) // 2 - 6
  local px, py
  for i = 0, 360 * 4, 6 do
    local a = i * pi / 180; local r = R * i / (360 * 4)
    local nx, ny = cx + floor(cos(a) * r), cy + floor(sin(a) * r)
    if px then gfx.line(px, py, nx, ny, c, 2) end
    px, py = nx, ny
  end
end
function art.radio(x, y, w, h, o)
  local c = o.color or 0; local cx = x + w // 2; local base = y + h - 6
  gfx.line(cx, base, cx - w // 6, base, c, 3); gfx.line(cx, base, cx + w // 6, base, c, 3)
  gfx.line(cx, y + h // 4, cx - w // 7, base, c, 2); gfx.line(cx, y + h // 4, cx + w // 7, base, c, 2)
  for i = 1, 5 do local yy = y + h // 4 + i * (base - y - h // 4) // 6; local s = (w // 7) * i // 6; gfx.line(cx - s, yy, cx + s, yy, c, 1) end
  gfx.circle(cx, y + h // 4, 5, c, true)
  for i = 1, 3 do
    local R = 14 + i * 14
    for a = -50, 50, 5 do
      local r1, r2 = (a - 2) * pi / 180, (a + 2) * pi / 180
      gfx.line(cx + floor(sin(r1) * R), y + h // 4 - floor(cos(r1) * R), cx + floor(sin(r2) * R), y + h // 4 - floor(cos(r2) * R), c, 2)
    end
  end
end
function art.mountains(x, y, w, h, o)
  local r = ui.rng(seedOf(o.seed)); local c = o.color or 0
  for layer = 1, 2 do
    local pts = {x, y + h}; local px = x
    while px < x + w do
      pts[#pts + 1] = px; pts[#pts + 1] = y + h // 3 + r(h // 2) + (layer - 1) * h // 6
      px = px + 30 + r(60)
    end
    pts[#pts + 1] = x + w; pts[#pts + 1] = y + h // 2; pts[#pts + 1] = x + w; pts[#pts + 1] = y + h
    if layer == 1 then gfx.poly(pts, c, false, 2) else gfx.poly(pts, c, true) end
  end
end
function art.sun(x, y, w, h, o)
  local c = o.color or 0; local cx, cy = x + w // 2, y + h // 2; local R = math.min(w, h) // 4
  gfx.circle(cx, cy, R, c, false, 3)
  for i = 0, 23 do
    local a = i * pi / 12; local r2 = R + (i % 2 == 0 and R * 0.9 or R * 0.5)
    gfx.line(cx + floor(cos(a) * (R + 6)), cy + floor(sin(a) * (R + 6)), cx + floor(cos(a) * r2), cy + floor(sin(a) * r2), c, 2)
  end
  if o.face ~= false then
    gfx.circle(cx - R // 3, cy - R // 5, 3, c, true); gfx.circle(cx + R // 3, cy - R // 5, 3, c, true)
    gfx.line(cx - R // 3, cy + R // 3, cx + R // 3, cy + R // 3, c, 2)
  end
end
-- a cloaked figure, facing left or right
function art.figure(x, y, w, h, o)
  local c = o.color or 0; local s = math.min(w / 120, h / 260); local cx = x + w // 2; local base = y + h - 2
  local function P(px, py) return cx + floor(px * s * (o.facing == "left" and -1 or 1)), base - floor(py * s) end
  local pts = {}
  for _, p in ipairs({{-40, 0}, {-30, 120}, {-22, 170}, {-18, 200}, {-10, 228}, {6, 236}, {20, 226}, {24, 205}, {16, 190}, {24, 170}, {34, 120}, {44, 0}}) do
    local a, b = P(p[1], p[2]); pts[#pts + 1] = a; pts[#pts + 1] = b
  end
  gfx.poly(pts, c, true)
  if o.lantern then local lx, ly = P(52, 110); gfx.line(lx, ly - 30, lx, ly - 12, c, 2); gfx.rect(lx - 8, ly - 12, 16, 22, c, 2); gfx.circle(lx, ly, 3, c, true) end
end
function art.grid(x, y, w, h, o)       -- numbers-station groups
  local r = ui.rng(seedOf(o.seed)); local font = o.font or "term"
  local lh = ui.lineh(font); local yy = y + 6
  while yy + lh <= y + h do
    local line = {}
    for _ = 1, o.groups or 4 do line[#line + 1] = string.format("%05d", r(100000) - 1) end
    gfx.text(table.concat(line, "  "), x + 6, yy, {font = font, color = o.color or 0, width = w - 12, lines = 1})
    yy = yy + lh
  end
end
art.numbers = art.grid

-- tiles: a game board of rows x rows squares, some filled (o.rows, o.seed, o.fill 0..1)
function art.tiles(x, y, w, h, o)
  local c, n = o.color or 0, math.max(2, math.min(12, tonumber(o.rows) or 5))
  local r = ui.rng(seedOf(o.seed or n))
  local cs = math.min(w, h) // n; local ox, oy = x + (w - cs * n) // 2, y + (h - cs * n) // 2
  local pad = math.max(2, cs // 10)
  for j = 0, n - 1 do for i = 0, n - 1 do
    local filled = r() < (o.fill or 0.4)
    gfx.rrect(ox + i * cs + pad, oy + j * cs + pad, cs - 2 * pad, cs - 2 * pad, math.max(2, cs // 6), c, filled)
    if not filled then gfx.rrect(ox + i * cs + pad, oy + j * cs + pad, cs - 2 * pad, cs - 2 * pad, math.max(2, cs // 6), c, false, 2) end
  end end
end

-- roll: a strip of punched piano roll, holes in runs like notes (o.seed, o.rows = tracks)
function art.roll(x, y, w, h, o)
  local c = o.color or 0; local r = ui.rng(seedOf(o.seed))
  local tracks = math.max(6, math.min(40, tonumber(o.rows) or 18))
  local th = h // tracks
  gfx.rect(x + 2, y, w - 4, h, c, 2)
  for k = 0, (w - 16) // 14 do gfx.circle(x + 10 + k * 14, y + 5, 2, c, true); gfx.circle(x + 10 + k * 14, y + h - 6, 2, c, true) end
  for t = 1, tracks - 2 do
    local yy = y + t * th + th // 4
    local xx = x + 8 + r(40)
    while xx < x + w - 24 do
      local len = 6 + r(5) * 8
      if xx + len > x + w - 10 then break end
      gfx.fill(xx, yy, len, math.max(2, th // 2), c)
      xx = xx + len + 10 + r(60)
    end
  end
end

-- tape: a reel-to-reel tape machine, two reels and the tape path between them
function art.tape(x, y, w, h, o)
  local c = o.color or 0
  local R = math.min(w // 5, h // 3)
  local cy = y + R + 8
  for _, cx in ipairs({x + w // 2 - R - 14, x + w // 2 + R + 14}) do
    gfx.circle(cx, cy, R, c, false, 3); gfx.circle(cx, cy, R * 6 // 10, c, true); gfx.circle(cx, cy, R // 6, 255, true)
    for k = 0, 2 do
      local a = k * 2 * pi / 3
      gfx.circle(cx + floor(cos(a) * R * 0.8), cy + floor(sin(a) * R * 0.8), R // 8, c, false, 2)
    end
  end
  local hy = cy + R + 26
  gfx.fill(x + w // 2 - 22, hy - 8, 44, 18, c)                                     -- the heads
  gfx.line(x + w // 2 - R - 14 - R, cy, x + w // 2 - 60, hy + 6, c, 2)
  gfx.line(x + w // 2 - 60, hy + 6, x + w // 2 + 60, hy + 6, c, 2)
  gfx.line(x + w // 2 + 60, hy + 6, x + w // 2 + R + 14 + R, cy, c, 2)
  gfx.circle(x + w // 2 - 60, hy + 6, 6, c, false, 2); gfx.circle(x + w // 2 + 60, hy + 6, 6, c, false, 2)
end

function art.wheel(x, y, w, h, o)
  local c = o.color or 0; local cx, cy = x + w // 2, y + h // 2; local R = math.min(w, h) // 2 - 8
  gfx.circle(cx, cy, R, c, false, 3); gfx.circle(cx, cy, R - 16, c, false, 1); gfx.circle(cx, cy, R // 5, c, false, 2)
  for i = 0, 7 do
    local a = i * pi / 4
    gfx.line(cx + floor(cos(a) * R // 5), cy + floor(sin(a) * R // 5), cx + floor(cos(a) * (R - 16)), cy + floor(sin(a) * (R - 16)), c, 2)
  end
end
function art.candle(x, y, w, h, o)
  local c = o.color or 0; local cw = w // 6; local cx = x + w // 2
  gfx.rect(cx - cw // 2, y + h // 3, cw, h * 2 // 3 - 4, c, 2)
  gfx.line(cx, y + h // 3, cx, y + h // 3 - 10, c, 2)
  gfx.ellipse(cx, y + h // 3 - 26, cw // 3, 18, c, false)
  gfx.ellipse(cx, y + h // 3 - 22, cw // 6, 9, c, true)
  gfx.fill(cx - cw, y + h - 6, cw * 2, 4, c)
end
function art.tree(x, y, w, h, o)
  local r = ui.rng(seedOf(o.seed)); local c = o.color or 0
  local function branch(bx, by, ang, len, depth)
    if depth == 0 or len < 4 then return end
    local ex, ey = bx + floor(cos(ang) * len), by - floor(sin(ang) * len)
    gfx.line(bx, by, ex, ey, c, math.max(1, depth - 2))
    branch(ex, ey, ang + 0.3 + r() * 0.3, len * (0.62 + r() * 0.12), depth - 1)
    branch(ex, ey, ang - 0.3 - r() * 0.3, len * (0.62 + r() * 0.12), depth - 1)
  end
  branch(x + w // 2, y + h - 2, pi / 2, h / 3.2, o.depth or 8)
end
function art.key(x, y, w, h, o)
  local c = o.color or 0; local cy = y + h // 2; local R = math.min(w, h) // 6
  gfx.circle(x + R + 10, cy, R, c, false, 4); gfx.circle(x + R + 10, cy, R // 3, c, false, 2)
  gfx.fill(x + 2 * R + 10, cy - 3, w - 2 * R - 30, 7, c)
  gfx.fill(x + w - 40, cy, 8, R, c); gfx.fill(x + w - 22, cy, 8, R * 2 // 3, c)
end
function art.hand(x, y, w, h, o)       -- an open palm outline (palmistry plates)
  local c = o.color or 0; local s = math.min(w, h) / 200; local cx, cy = x + w // 2, y + h // 2
  local function P(px, py) return cx + floor(px * s), cy + floor(py * s) end
  local pts = {}
  for _, p in ipairs({{-50, 90}, {-60, 10}, {-90, -30}, {-80, -45}, {-45, -15}, {-50, -85}, {-35, -90}, {-25, -35}, {-15, -100}, {0, -100},
                      {5, -38}, {20, -95}, {35, -92}, {30, -30}, {50, -75}, {62, -70}, {50, 10}, {45, 90}}) do
    local a, b = P(p[1], p[2]); pts[#pts + 1] = a; pts[#pts + 1] = b
  end
  gfx.poly(pts, c, false, 3)
  local a1, b1 = P(-40, 0); local a2, b2 = P(40, -15); gfx.line(a1, b1, a2, b2, c, 2)
  a1, b1 = P(-35, 25); a2, b2 = P(25, 20); gfx.line(a1, b1, a2, b2, c, 2)
  a1, b1 = P(-20, 80); a2, b2 = P(-35, 10); gfx.line(a1, b1, a2, b2, c, 2)
end

function art.draw(kind, x, y, w, h, opts)
  opts = opts or {}
  local f = art[kind]
  if type(f) ~= "function" or kind == "draw" or kind == "moonPhase" or kind == "moonName" then
    gfx.rect(x, y, w, h, 0, 1); gfx.text("art: " .. tostring(kind) .. "?", x + 6, y + 6, {font = "small"})
    return false
  end
  f(x, y, w, h, opts)
  return true
end
return art
