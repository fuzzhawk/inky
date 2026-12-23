-- core: what every Arcade game shares. Loaded once with K = dofile("decks/arcade/play/core.lua") and kept in
-- _ARCADE. Games are script cards drawing the whole screen (chrome = false); they keep small state in ctx.state
-- (saved by the deck viewer) and big state (grids, canvases' sources) in their own files under state/arcade/.
if _ARCADE then return _ARCADE end
local ui = require("ui")
local K = {}
_ARCADE = K
K.W, K.H = gfx.W or 480, gfx.H or 800
K.BAR = 44                      -- height of the slim top bar
K.DIR = "decks/arcade/play/"

-- ---------------------------------------------------------------- top bar
-- "‹ Title" on the left (back to the game's own how-to card), small glyph buttons on the right.
-- icons: { {id=, glyph=, on=bool}, ... } drawn right to left. Returns the y where the play area starts.
function K.bar(title, icons)
  local W = K.W
  gfx.fill(0, 0, W, K.BAR, 255)
  gfx.text("\u{2039} " .. title, 12, 9, {font = "fell_sc", width = W // 2, lines = 1})
  ui.target(0, 0, W // 2, K.BAR, "k_back")
  local x = W - 8
  for _, ic in ipairs(icons or {}) do
    local w = ic.w or 46
    x = x - w
    if ic.on then gfx.fill(x + 2, 4, w - 4, K.BAR - 8, 0) end
    gfx.rrect(x + 2, 4, w - 4, K.BAR - 8, 6, 0, false, 1)
    if ic.draw then ic.draw(x + w // 2, K.BAR // 2, ic.on and 255 or 0)
    else gfx.text(ic.glyph or "?", x, 10, {font = ic.font or "symbols", align = "center", width = w, color = ic.on and 255 or 0}) end
    ui.target(x, 0, w, K.BAR, ic.id, ic.data)
  end
  gfx.line(0, K.BAR - 1, W, K.BAR - 1, 0)
  return K.BAR
end

-- ---------------------------------------------------------------- gestures
-- K.gesture(g, e) folds raw events into one finished gesture: returns a table when a touch ends:
--   {kind="tap", x, y} | {kind="long", x, y} | {kind="drag", x0, y0, x1, y1, vx, vy, path = {x1,y1,x2,y2,...}}
-- and keeps g.live = {x0,y0,x,y,path} while a drag is in progress (for live previews).
function K.gesture(g, e, step)
  step = step or 6
  if e.type == "dragstart" then
    g.live = {x0 = e.x, y0 = e.y, x = e.x, y = e.y, path = {e.x, e.y}}
  elseif e.type == "drag" and g.live then
    local L = g.live
    L.x, L.y = e.x, e.y
    local n = #L.path
    local dx, dy = e.x - L.path[n - 1], e.y - L.path[n]
    if dx * dx + dy * dy >= step * step and n < 1200 then L.path[n + 1] = e.x; L.path[n + 2] = e.y end
  elseif e.type == "dragend" and g.live then
    local L = g.live; g.live = nil
    local n = #L.path
    if L.path[n - 1] ~= e.x or L.path[n] ~= e.y then L.path[n + 1] = e.x; L.path[n + 2] = e.y end
    return {kind = "drag", x0 = L.x0, y0 = L.y0, x1 = e.x, y1 = e.y, vx = e.vx or 0, vy = e.vy or 0, path = L.path}
  elseif e.type == "tap" then return {kind = "tap", x = e.x, y = e.y}
  elseif e.type == "longpress" then return {kind = "long", x = e.x, y = e.y}
  end
end
function K.pathLength(p)
  local len = 0
  for i = 3, #p, 2 do local dx, dy = p[i] - p[i - 2], p[i + 1] - p[i - 1]; len = len + math.sqrt(dx * dx + dy * dy) end
  return len
end
-- resample a path to points every `gap` px, at most `maxLen` px long
function K.resample(p, gap, maxLen)
  local out, carry, total = {p[1], p[2]}, 0, 0
  for i = 3, #p, 2 do
    local ax, ay, bx, by = p[i - 2], p[i - 1], p[i], p[i + 1]
    local dx, dy = bx - ax, by - ay
    local seg = math.sqrt(dx * dx + dy * dy)
    local t = gap - carry
    while t <= seg do
      if maxLen and total + t > maxLen then return out end
      out[#out + 1] = ax + dx * t / seg; out[#out + 1] = ay + dy * t / seg
      t = t + gap
    end
    total = total + seg
    carry = seg - (t - gap)
    if maxLen and total >= maxLen then break end
  end
  return out
end
function K.drawPath(p, color, width, dashed)
  for i = 3, #p, 2 do
    if not dashed or (i // 2) % 2 == 0 then gfx.line(math.floor(p[i - 2]), math.floor(p[i - 1]), math.floor(p[i]), math.floor(p[i + 1]), color or 0, width or 1) end
  end
end

-- ---------------------------------------------------------------- maths
function K.clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end
function K.dist(ax, ay, bx, by) local dx, dy = bx - ax, by - ay; return math.sqrt(dx * dx + dy * dy) end
function K.lerp(a, b, t) return a + (b - a) * t end
-- deterministic generator: r() in [0,1), r(n) in 1..n, r(a,b) in a..b
function K.rng(seed)
  local s = math.floor(seed or 1) % 2147483647; if s <= 0 then s = s + 2147483646 end
  return function(a, b)
    s = (s * 16807) % 2147483647
    local f = (s - 1) / 2147483646
    if a and b then return a + math.floor(f * (b - a + 1)) elseif a then return 1 + math.floor(f * a) end
    return f
  end
end
-- segment AB against segment CD: true and the hit point
function K.segHit(ax, ay, bx, by, cx, cy, dx, dy)
  local rx, ry, sx, sy = bx - ax, by - ay, dx - cx, dy - cy
  local den = rx * sy - ry * sx
  if den == 0 then return false end
  local t = ((cx - ax) * sy - (cy - ay) * sx) / den
  local u = ((cx - ax) * ry - (cy - ay) * rx) / den
  if t >= 0 and t <= 1 and u >= 0 and u <= 1 then return true, ax + rx * t, ay + ry * t, t end
  return false
end
-- distance from point P to segment AB, and the closest point
function K.segDist(px, py, ax, ay, bx, by)
  local dx, dy = bx - ax, by - ay
  local l2 = dx * dx + dy * dy
  local t = l2 > 0 and K.clamp(((px - ax) * dx + (py - ay) * dy) / l2, 0, 1) or 0
  local cx, cy = ax + dx * t, ay + dy * t
  return K.dist(px, py, cx, cy), cx, cy, t
end
-- simple value noise in [0,1] for maps and scenery
function K.noise(seed)
  local r = K.rng(seed); local perm = {}
  for i = 0, 255 do perm[i] = r() end
  local function h(x, y) return perm[(x * 57 + y * 131 + (x * y) % 251) % 256] end
  local function sm(t) return t * t * (3 - 2 * t) end
  return function(x, y)
    local xi, yi = math.floor(x), math.floor(y)
    local xf, yf = sm(x - xi), sm(y - yi)
    local a, b, c, d = h(xi, yi), h(xi + 1, yi), h(xi, yi + 1), h(xi + 1, yi + 1)
    return a + (b - a) * xf + (c - a) * yf + (a - b - c + d) * xf * yf
  end
end
function K.fbm(noise, x, y, oct)
  local v, amp, f, tot = 0, 1, 1, 0
  for _ = 1, oct or 3 do v = v + noise(x * f, y * f) * amp; tot = tot + amp; amp = amp * 0.5; f = f * 2 end
  return v / tot
end

-- ---------------------------------------------------------------- drawing helpers
-- NOTE gfx.pattern's level is ink density 0 (none) .. 16 (solid black); styles "hatch" | "cross" | "dots" | bayer
-- dithered tone by grey: 0 (black) .. 255 (white)
function K.tone(x, y, w, h, grey, style) gfx.pattern(math.floor(x), math.floor(y), math.floor(w), math.floor(h), K.ink(grey), style) end
function K.ink(grey) return math.max(0, math.min(16, math.floor((255 - grey) / 16 + 0.5))) end
-- dithered disc / radial glow made of rings (bayer levels), centre light
function K.glow(cx, cy, r, inner, outer)
  local rings = 6
  for i = rings, 1, -1 do
    local rr = math.floor(r * i / rings)
    local lvl = math.floor(K.lerp(inner or 255, outer or 120, (i - 1) / (rings - 1)))
    -- approximate a dithered disc with stacked horizontal pattern bands
    for yy = -rr, rr, 4 do
      local hw = math.floor(math.sqrt(rr * rr - yy * yy))
      gfx.fill(cx - hw, cy + yy, hw * 2, 4, 255); gfx.pattern(cx - hw, cy + yy, hw * 2, 4, K.ink(lvl))
    end
  end
end
-- fill a polygon {x1,y1,...} with a pattern of ink density `level` (0..16) (scanlines; the pattern is anchored to the screen, so pieces line up)
function K.polyFill(xy, level, style)
  local n = #xy // 2
  local miny, maxy = math.huge, -math.huge
  for i = 1, n do local y = xy[2 * i]; if y < miny then miny = y end; if y > maxy then maxy = y end end
  miny, maxy = math.max(0, math.floor(miny)), math.min(K.H - 1, math.ceil(maxy))
  for y = miny, maxy, 2 do
    local yc = y + 0.5
    local xs = {}
    for i = 1, n do
      local x1, y1 = xy[2 * i - 1], xy[2 * i]
      local j = i % n + 1
      local x2, y2 = xy[2 * j - 1], xy[2 * j]
      if (y1 <= yc and y2 > yc) or (y2 <= yc and y1 > yc) then xs[#xs + 1] = x1 + (yc - y1) * (x2 - x1) / (y2 - y1) end
    end
    table.sort(xs)
    for k = 1, #xs - 1, 2 do
      local a, b = math.floor(xs[k] + 0.5), math.floor(xs[k + 1] + 0.5)
      if b > a then gfx.pattern(a, y, b - a, 2, level or 8, style) end
    end
  end
end
-- a starburst for impacts
function K.burst(cx, cy, r, n, color)
  n = n or 10
  for i = 0, n - 1 do
    local a = i * 2 * math.pi / n
    local rr = (i % 2 == 0) and r or r * 0.55
    gfx.line(math.floor(cx + math.cos(a) * r * 0.25), math.floor(cy + math.sin(a) * r * 0.25),
             math.floor(cx + math.cos(a) * rr), math.floor(cy + math.sin(a) * rr), color or 0, 2)
  end
end
-- stipple dust: n dots around a point
function K.dust(cx, cy, r, n, seed)
  local rnd = K.rng(seed or (cx * 7 + cy * 13))
  for _ = 1, n or 30 do
    local a, d = rnd() * 6.2832, rnd() * r
    gfx.fill(math.floor(cx + math.cos(a) * d), math.floor(cy + math.sin(a) * d * 0.6), 2, 2, 0)
  end
end
-- a brush stroke: a thick line that tapers, with splatter
function K.brush(x0, y0, x1, y1, w, seed)
  local rnd = K.rng(seed or 7)
  local n = math.max(2, math.floor(K.dist(x0, y0, x1, y1) / 4))
  for i = 0, n do
    local t = i / n
    local r = math.max(1, math.floor(w * math.sin(math.pi * (0.15 + 0.7 * t))))
    gfx.circle(math.floor(K.lerp(x0, x1, t)), math.floor(K.lerp(y0, y1, t)), r, 0, true)
  end
  for _ = 1, 14 do
    local t = rnd()
    local px, py = K.lerp(x0, x1, t) + (rnd() - 0.5) * w * 5, K.lerp(y0, y1, t) + (rnd() - 0.5) * w * 5
    gfx.circle(math.floor(px), math.floor(py), 1 + rnd(2), 0, true)
  end
end
-- an image from the arcade's art folder (1-bit .ib baked by tools/arcade_art.py)
function K.art(name, x, y, opts)
  local ok, w, h = pcall(gfx.image, K.DIR .. "art/" .. name .. ".ib", math.floor(x), math.floor(y), opts)
  return ok, w, h
end
-- Crystal Sprite characters (tools/arcade_sprites.py): strips of 40x40 frames, feet at (20, 37).
-- K.sprite(name, anim, dir, frame, x, y, scale): draws frame (0-based, wraps) with its feet at x, y.
-- Strips are baked facing E (and S, N for walkers); W is mirrored here. Returns false if there's no strip.
local sprites = {}
local function loadStrip(name, anim, dir, scale)
  local key = name .. "|" .. anim .. "|" .. dir .. "|" .. scale
  local hit = sprites[key]
  if hit ~= nil then return hit end
  local mirror = false
  local path = K.DIR .. "art/" .. name .. "_" .. anim .. "_" .. dir .. ".ib"
  if not fs.exists(path) then
    local alt = ({W = "E", SW = "E", NW = "E", SE = "E", NE = "E"})[dir]
    if dir == "W" or dir == "SW" or dir == "NW" then mirror = true end
    path = alt and (K.DIR .. "art/" .. name .. "_" .. anim .. "_" .. alt .. ".ib") or path
    if not fs.exists(path) then sprites[key] = false; return false end
  end
  local w, h = gfx.imageinfo(path)
  if not w then sprites[key] = false; return false end
  local small = gfx.canvas(w, h, 255)
  gfx.target(small); gfx.image(path, 0, 0)
  if mirror then
    local n = w // 40
    for f = 0, n - 1 do
      local x0 = f * 40
      for y = 0, h - 1 do
        for x = 0, 19 do
          local a, b = gfx.get(x0 + x, y), gfx.get(x0 + 39 - x, y)
          if a ~= b then gfx.pixel(x0 + x, y, b); gfx.pixel(x0 + 39 - x, y, a) end
        end
      end
    end
  end
  gfx.target()
  local strip = small
  if scale ~= 1 then
    strip = gfx.canvas(w * scale, h * scale, 255)
    gfx.target(strip); gfx.blit(small, 0, 0, {w = w * scale, h = h * scale}); gfx.target()
    small = nil
  end
  hit = {c = strip, n = w // 40, s = scale}
  sprites[key] = hit
  return hit
end
function K.sprite(name, anim, dir, frame, x, y, scale)
  scale = scale or 2
  local st = loadStrip(name, anim, dir or "E", scale)
  if not st then return false end
  local f = math.floor(frame or 0) % st.n
  local fw = 40 * scale
  gfx.blit(st.c, math.floor(x - 20 * scale), math.floor(y - 37 * scale), {sx = f * fw, sy = 0, sw = fw, sh = fw, key = 255})
  return true, st.n
end
function K.frames(name, anim, dir)
  local st = loadStrip(name, anim, dir or "E", 1)
  return st and st.n or 0
end
function K.dropSprites() sprites = {}; collectgarbage() end

-- big centred message with a white box under it
function K.banner(text, y, font)
  local w = select(1, gfx.measure(text, {font = font or "fell_title"})) + 40
  local x = (K.W - w) // 2
  gfx.fill(x, y - 6, w, 56, 255); gfx.rect(x, y - 6, w, 56, 0, 2)
  gfx.text(text, 0, y, {font = font or "fell_title", align = "center", width = K.W})
end

-- ---------------------------------------------------------------- saving big state
-- state/arcade/<name>: raw strings (grids packed with K.pack), so the deck's JSON state stays small
function K.saveBlob(name, s) fs.mkdir("state/arcade"); return fs.write("state/arcade/" .. name, s) end
function K.loadBlob(name) return fs.read("state/arcade/" .. name) end
function K.saveJson(name, v) fs.mkdir("state/arcade"); return fs.write("state/arcade/" .. name .. ".json", json.encode(v)) end
function K.loadJson(name) local s = fs.read("state/arcade/" .. name .. ".json"); if not s then return nil end local ok, v = pcall(json.decode, s); return ok and v or nil end
-- small integers (0..255) <-> string, in chunks so huge grids don't overflow the C stack
function K.pack(t, n)
  local parts, ch = {}, string.char
  for i = 1, n, 4000 do
    local j = math.min(n, i + 3999)
    local seg = {}
    for k = i, j do seg[#seg + 1] = t[k] or 0 end
    parts[#parts + 1] = ch(table.unpack(seg))
  end
  return table.concat(parts)
end
function K.unpack(s, n)
  local t, by = {}, string.byte
  if not s then return nil end
  for i = 1, math.min(n, #s), 4000 do
    local seg = {by(s, i, math.min(n, i + 3999))}
    for k = 1, #seg do t[i + k - 1] = seg[k] end
  end
  for i = #s + 1, n do t[i] = 0 end
  return t
end

-- ---------------------------------------------------------------- the sleep screen
-- A game can leave a picture on the sleep screen: K.setSleep("orbit", data) makes sys/sleep.lua call
-- play/orbit.lua's sleepDraw(data) when inky goes to sleep. K.setSleep(nil) gives the screen back.
function K.setSleep(game, data)
  if game then K.saveJson("sleep", {game = game, data = data or {}}) else fs.remove("state/arcade/sleep.json") end
  K._sleep = game or false
end
function K.sleepIs(game)
  if K._sleep == nil then local s = K.loadJson("sleep"); K._sleep = s and s.game or false end
  return K._sleep == game
end

-- ---------------------------------------------------------------- trinkets shared between games
-- Night Train and Cave Diver find things; Pocket Creature can be given them. {kind=, name=, from=}
function K.trinkets() return K.loadJson("trinkets") or {} end
function K.addTrinket(t) local l = K.trinkets(); l[#l + 1] = t; while #l > 40 do table.remove(l, 1) end; K.saveJson("trinkets", l) end
function K.takeTrinket(i) local l = K.trinkets(); local t = table.remove(l, i); K.saveJson("trinkets", l); return t end

-- a trinket is {k = kind, from = game}; drawn centred at x, y about 28*s px across
function K.drawTrinket(t, x, y, s)
  s = s or 1
  local k = type(t) == "table" and t.k or t
  local function P(xy) local o = {} for i = 1, #xy, 2 do o[i] = math.floor(x + xy[i] * s); o[i + 1] = math.floor(y + xy[i + 1] * s) end return o end
  local function R(v) return math.max(1, math.floor(v * s)) end
  local X, Y = function(v) return math.floor(x + v * s) end, function(v) return math.floor(y + v * s) end
  if k == "pinecone" then
    gfx.ellipse(x, y, R(8), R(13), 0, true)
    for j = -9, 9, 5 do gfx.line(X(-8), Y(j), X(8), Y(j + 3), 255, 1) end
    gfx.line(x, Y(-13), x, Y(-17), 0, 2)
  elseif k == "feather" then
    gfx.poly(P({0, -14, 6, -4, 3, 12, -3, 12, -6, -4}), 0, false, 1); gfx.line(x, Y(-14), x, Y(16), 0, 1)
    for j = -10, 8, 4 do gfx.line(x, Y(j), X(5), Y(j - 3), 0, 1); gfx.line(x, Y(j), X(-5), Y(j - 3), 0, 1) end
  elseif k == "ticket" then
    gfx.rect(X(-13), Y(-8), R(26), R(16), 0, 2); gfx.line(X(5), Y(-8), X(5), Y(8), 0, 1)
    for j = -4, 4, 4 do gfx.line(X(-10), Y(j), X(2), Y(j), 0, 1) end
  elseif k == "stone" then gfx.poly(P({-12, 4, -8, -8, 6, -10, 13, 0, 8, 9, -6, 10}), 0, true); gfx.line(X(-6), Y(-4), X(4), Y(-6), 255, 1)
  elseif k == "lantern" then
    gfx.rect(X(-7), Y(-8), R(14), R(18), 0, 2); gfx.fill(X(-3), Y(-3), R(6), R(8), 0); gfx.line(X(-5), Y(-10), X(5), Y(-10), 0, 2)
    gfx.circle(x, Y(-13), R(4), 0, false, 1)
  elseif k == "bell" then gfx.poly(P({-10, 8, -7, -6, 0, -11, 7, -6, 10, 8}), 0, true); gfx.circle(x, Y(11), R(3), 0, true)
  elseif k == "mitten" then gfx.poly(P({-8, 12, -9, -4, -4, -12, 6, -10, 8, 0, 12, -4, 13, 2, 8, 12}), 0, true); gfx.line(X(-8), Y(8), X(8), Y(8), 255, 2)
  elseif k == "fish" then gfx.ellipse(X(-2), y, R(10), R(6), 0, true); gfx.poly(P({7, 0, 14, -6, 14, 6}), 0, true); gfx.fill(X(-8), Y(-2), 2, 2, 255)
  elseif k == "crystal" then gfx.poly(P({0, -14, 7, -4, 4, 12, -4, 12, -7, -4}), 0, true); gfx.line(x, Y(-14), x, Y(12), 255, 1); gfx.line(X(-7), Y(-4), X(7), Y(-4), 255, 1)
  elseif k == "fossil" then
    gfx.circle(x, y, R(12), 0, false, 2)
    for a = 0, 20 do local t1 = a / 20 * 9.4; local r1 = 1 + a * 0.5; gfx.fill(math.floor(x + math.cos(t1) * r1 * s), math.floor(y + math.sin(t1) * r1 * s), 2, 2, 0) end
  elseif k == "geode" then gfx.circle(x, y, R(12), 0, true); gfx.circle(x, y, R(7), 255, true); for a = 0, 5 do local t1 = a / 6 * 6.28; gfx.line(x, y, math.floor(x + math.cos(t1) * 7 * s), math.floor(y + math.sin(t1) * 7 * s), 0, 1) end
  elseif k == "acorn" then gfx.ellipse(x, Y(3), R(7), R(9), 0, true); gfx.ellipse(x, Y(-5), R(9), R(5), 0, false, 2); gfx.line(x, Y(-10), X(2), Y(-14), 0, 2)
  elseif k == "key" then gfx.circle(X(-7), y, R(5), 0, false, 2); gfx.line(X(-2), y, X(12), y, 0, 2); gfx.line(X(9), y, X(9), Y(5), 0, 2)
  elseif k == "shell" then for a = -3, 3 do gfx.line(x, Y(10), X(a * 4), Y(-8 + math.abs(a)), 0, 1) end; gfx.poly(P({-12, -6, 0, -12, 12, -6, 0, 10}), 0, false, 2)
  elseif k == "button" then gfx.circle(x, y, R(9), 0, false, 2); for a = -1, 1, 2 do for b = -1, 1, 2 do gfx.fill(X(a * 3) - 1, Y(b * 3) - 1, 2, 2, 0) end end
  else gfx.circle(x, y, R(8), 0, false, 2); gfx.fill(x - 1, y - 1, 3, 3, 0) end
end

-- ---------------------------------------------------------------- the common card plumbing
-- A game module calls K.game{...} with its handlers and gets back a script-card renderer:
--   name, enter(st, ctx), draw(st, ctx), input(st, ctx, g) for finished gestures (g from K.gesture),
--   raw(st, ctx, e) for raw events first (return true if taken), tick(st, ctx, now) -> ms, icons(st) -> list,
--   onIcon(st, ctx, id, data), leave(st, ctx), sleepDraw (optional: draws the sleep screen, see sys/sleep.lua)
-- Taps on the bar's title go back to the game's how-to card; Next/Prev keep moving between cards.
function K.game(def)
  local R = {chrome = false}
  local function S(ctx)
    local c = ctx.cache
    if not c.k then c.k = {g = {}} end
    return ctx.state, c
  end
  function R.enter(card, ctx)
    local st, c = S(ctx)
    c.k.entered = true
    if def.enter then def.enter(st, ctx, c) end
  end
  function R.leave(card, ctx)
    local st, c = S(ctx)
    if def.leave then def.leave(st, ctx, c) end
  end
  function R.draw(card, ctx)
    local st, c = S(ctx)
    gfx.clear()
    def.draw(st, ctx, c)
    K.bar(def.title or card.title or "Arcade", def.icons and def.icons(st, c) or nil)
  end
  function R.event(card, ctx, e)
    local st, c = S(ctx)
    if def.raw and def.raw(st, ctx, c, e) then return true end
    if e.type == "tap" then
      local id, data = ui.hit(e.x, e.y)
      if id == "k_back" then ctx.prev() return true end
      if id and def.onIcon and def.onIcon(st, ctx, c, id, data) then return true end
    end
    if e.type == "button" or e.type == "repeat" or e.type == "buttonup" or e.type == "power" then
      return def.button and def.button(st, ctx, c, e) or false
    end
    if e.type == "swipe" and def.swipe == false then return false end
    if e.type == "swipe" then return true end     -- swipes belong to the game, not to page turning
    local g = K.gesture(c.k.g, e, def.pathStep)
    if c.k.g.live and def.live then def.live(st, ctx, c, c.k.g.live) end
    if g and g.kind ~= "drag" and g.y < K.BAR then return true end   -- stray taps on the bar
    if g and def.input then def.input(st, ctx, c, g) end
    return true
  end
  function R.tick(card, ctx, now)
    local st, c = S(ctx)
    if def.tick then return def.tick(st, ctx, c, now) end
  end
  R.sleepDraw = def.sleepDraw
  R.def = def
  return R
end

return K
