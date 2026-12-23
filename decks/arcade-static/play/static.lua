-- Face in the Static: cellular automata turn over one generation a second. When you see a face, draw a loop round
-- it to keep it. Tap to reseed, swipe sideways to change the rule. ▦ is the gallery; ☉ turns on a detector that
-- flickers a frame round anything face-like.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local CELL = 4
local TOP = K.BAR + 40
local GW, GH = K.W // CELL, (K.H - TOP) // CELL
local RULES = {
  {name = "Life", b = "3", s = "23", d = 0.32},
  {name = "HighLife", b = "36", s = "23", d = 0.32},
  {name = "Day & Night", b = "3678", s = "34678", d = 0.5},
  {name = "Anneal", b = "4678", s = "35678", d = 0.5},
  {name = "Maze", b = "3", s = "12345", d = 0.08},
  {name = "Coral", b = "3", s = "45678", d = 0.15},
  {name = "Diamoeba", b = "35678", s = "5678", d = 0.48},
  {name = "Seeds", b = "2", s = "", d = 0.04},
  {name = "Gnarl", b = "1", s = "1", d = 0.002},
}

local function ruleTables(r)
  local B, S = {}, {}
  for i = 0, 8 do B[i] = r.b:find(tostring(i), 1, true) and 1 or 0; S[i] = r.s:find(tostring(i), 1, true) and 1 or 0 end
  return B, S
end

local function reseed(st, c)
  local rule = RULES[st.rule]
  local r = K.rng(sys.millis() + st.rule * 31)
  c.g = {}
  for i = 1, GW * GH do c.g[i] = 0 end
  if rule.d < 0.01 then
    for k = 1, 6 do c.g[r(GW * GH)] = 1 end
  else
    -- a soup in the middle, so faces have room to form
    local x0, y0, x1, y1 = GW // 6, GH // 6, GW - GW // 6, GH - GH // 6
    for y = y0, y1 do for x = x0, x1 do if r() < rule.d then c.g[y * GW + x + 1] = 1 end end end
  end
  c.B, c.S = ruleTables(rule)
  c.gen = 0
end

local function stepCA(c)
  local g, B, S = c.g, c.B, c.S
  local n = {}
  local W, H = GW, GH
  for y = 0, H - 1 do
    local up = ((y - 1) % H) * W
    local mid = y * W
    local dn = ((y + 1) % H) * W
    for x = 0, W - 1 do
      local l, r = (x - 1) % W, (x + 1) % W
      local s = g[up + l + 1] + g[up + x + 1] + g[up + r + 1] + g[mid + l + 1] + g[mid + r + 1] + g[dn + l + 1] + g[dn + x + 1] + g[dn + r + 1]
      local i = mid + x + 1
      if g[i] == 1 then n[i] = S[s] else n[i] = B[s] end
    end
  end
  c.g = n
  c.gen = c.gen + 1
end

local function drawCells(g, x0, y0, w, h, cell, ox, oy)
  -- runs of live cells become one fill
  for y = 0, h - 1 do
    local row = (y0 + y) * GW
    local run = -1
    for x = 0, w do
      local v = x < w and g[row + x0 + x + 1] or 0
      if v == 1 and run < 0 then run = x
      elseif v ~= 1 and run >= 0 then gfx.fill(ox + run * cell, oy + y * cell, (x - run) * cell, cell, 0); run = -1 end
    end
  end
end

-- a crude face detector: two eye blobs over a mouth, with space between
local function detect(c)
  local g = c.g
  local function count(x, y, w, h)
    local n = 0
    for yy = y, y + h - 1 do for xx = x, x + w - 1 do n = n + (g[(yy % GH) * GW + (xx % GW) + 1] or 0) end end
    return n
  end
  local best, bs = nil, 0
  local r = K.rng(c.gen * 7 + 1)
  for _ = 1, 160 do
    local x, y = r(0, GW - 14), r(0, GH - 14)
    local e1, e2 = count(x + 2, y + 2, 3, 3), count(x + 8, y + 2, 3, 3)
    local gap = count(x + 5, y + 2, 3, 3)
    local mouth = count(x + 3, y + 8, 7, 2)
    local cheeks = count(x + 2, y + 5, 9, 3)
    local frame = count(x, y, 14, 1) + count(x, y + 12, 14, 1)
    if e1 >= 3 and e2 >= 3 and gap <= 1 and mouth >= 4 and cheeks <= 4 then
      local s = e1 + e2 + mouth - gap * 3 - cheeks - frame
      if s > bs then best, bs = {x, y}, s end
    end
  end
  return best
end

local function pointIn(poly, x, y)
  local inside = false
  local n = #poly // 2
  local j = n
  for i = 1, n do
    local xi, yi, xj, yj = poly[i * 2 - 1], poly[i * 2], poly[j * 2 - 1], poly[j * 2]
    if ((yi > y) ~= (yj > y)) and (x < (xj - xi) * (y - yi) / (yj - yi) + xi) then inside = not inside end
    j = i
  end
  return inside
end

local function capture(st, c, path)
  local minx, miny, maxx, maxy = 1e9, 1e9, -1e9, -1e9
  for i = 1, #path, 2 do
    minx = math.min(minx, path[i]); maxx = math.max(maxx, path[i]); miny = math.min(miny, path[i + 1]); maxy = math.max(maxy, path[i + 1])
  end
  local cx0, cy0 = math.max(0, (minx // CELL)), math.max(0, ((miny - TOP) // CELL))
  local cx1, cy1 = math.min(GW - 1, maxx // CELL), math.min(GH - 1, (maxy - TOP) // CELL)
  local w, h = cx1 - cx0 + 1, cy1 - cy0 + 1
  if w < 4 or h < 4 or w > 60 or h > 60 then return false end
  local bits, any = {}, false
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local px, py = (cx0 + x) * CELL + 2, TOP + (cy0 + y) * CELL + 2
      local v = (pointIn(path, px, py) and c.g[(cy0 + y) * GW + cx0 + x + 1] == 1) and "1" or "0"
      if v == "1" then any = true end
      bits[#bits + 1] = v
    end
  end
  if not any then return false end
  local faces = K.loadJson("faces") or {}
  faces[#faces + 1] = {w = w, h = h, bits = table.concat(bits), rule = RULES[st.rule].name}
  while #faces > 24 do table.remove(faces, 1) end
  K.saveJson("faces", faces)
  return true
end

local function gallery(st, c)
  local faces = K.loadJson("faces") or {}
  if #faces == 0 then gfx.text("\u{25CB}", 0, 360, {font = "symbols_lg", align = "center", width = K.W}) return end
  local cols, cw, ch = 4, 112, 132
  for i, f in ipairs(faces) do
    local col, row = (i - 1) % cols, (i - 1) // cols
    local x, y = 8 + col * (cw + 4), K.BAR + 16 + row * (ch + 4)
    gfx.rect(x, y, cw, ch, 0, 1)
    local s = math.max(1, math.min((cw - 12) // f.w, (ch - 28) // f.h))
    local ox, oy = x + (cw - f.w * s) // 2, y + 6 + (ch - 28 - f.h * s) // 2
    for yy = 0, f.h - 1 do
      local run = -1
      for xx = 0, f.w do
        local v = xx < f.w and f.bits:sub(yy * f.w + xx + 1, yy * f.w + xx + 1) or "0"
        if v == "1" and run < 0 then run = xx elseif v ~= "1" and run >= 0 then gfx.fill(ox + run * s, oy + yy * s, (xx - run) * s, s, 0); run = -1 end
      end
    end
    gfx.text(f.rule, x, y + ch - 20, {font = "small", align = "center", width = cw})
    ui.target(x, y, cw, ch, "face", i)
  end
end

return K.game{
  title = "Face in the Static",
  enter = function(st, ctx, c)
    st.rule = st.rule or 1
    if not c.g then reseed(st, c) end
    if not c.running and not c.gallery then c.running = true; ctx.schedule(1000) end
  end,
  icons = function(st, c)
    return {{id = "gallery", glyph = "\u{25A1}", on = c.gallery}, {id = "detect", glyph = "\u{2609}", on = st.detect}}
  end,
  onIcon = function(st, ctx, c, id, data)
    if id == "gallery" then
      c.gallery = not c.gallery; c.idle = 0
      if not c.gallery and not c.running then c.running = true; ctx.schedule(1000) end
      ctx.redraw("full") return true
    end
    if id == "detect" then st.detect = not st.detect; ctx.save(); ctx.redraw("fast") return true end
    if id == "face" then
      -- long-forgotten faces can be let go: tap one twice to remove it
      if c.pick == data then
        local faces = K.loadJson("faces") or {}; table.remove(faces, data); K.saveJson("faces", faces); c.pick = nil
      else c.pick = data end
      ctx.redraw("partial") return true
    end
  end,
  draw = function(st, ctx, c)
    if c.gallery then gallery(st, c)
      if c.pick then local i = c.pick - 1; gfx.rect(8 + (i % 4) * 116 - 2, K.BAR + 14 + (i // 4) * 136, 116, 136, 0, 3) end
      return
    end
    gfx.fill(0, K.BAR, K.W, TOP - K.BAR, 255)
    gfx.text(RULES[st.rule].name, 0, K.BAR + 8, {font = "fell_sc", align = "center", width = K.W})
    gfx.text("\u{2039}", 14, K.BAR + 4, {font = "fell_sc"}); gfx.text("\u{203A}", K.W - 30, K.BAR + 4, {font = "fell_sc"})
    gfx.line(0, TOP - 1, K.W, TOP - 1, 0, 1)
    drawCells(c.g, 0, 0, GW, GH, CELL, 0, TOP)
    if c.loop then K.drawPath(c.loop, 0, 3) end
    if c.kept then K.banner("\u{263A}", 380, "symbols_lg"); end
    if st.detect and c.hit and c.flick then
      local x, y = c.hit[1] * CELL, TOP + c.hit[2] * CELL
      gfx.rect(x - 4, y - 4, 14 * CELL + 8, 14 * CELL + 8, 0, 2)
      gfx.invert(x, y, 14 * CELL, 14 * CELL)
    end
  end,
  live = function(st, ctx, c, L)
    if c.gallery then return end
    c.trace = L.path
  end,
  input = function(st, ctx, c, g)
    if c.gallery then return end
    c.kept = nil; c.idle = 0
    if g.kind == "tap" then reseed(st, c); c.loop = nil
    elseif g.kind == "drag" then
      local len = K.pathLength(g.path)
      local closed = K.dist(g.x0, g.y0, g.x1, g.y1) < math.max(50, len * 0.2) and len > 120
      if closed then
        if capture(st, c, g.path) then c.kept = true end
        c.loop = g.path
      elseif math.abs(g.x1 - g.x0) > 100 then
        st.rule = (st.rule - 1 + ((g.x1 < g.x0) and 1 or -1)) % #RULES + 1
        reseed(st, c); c.loop = nil; ctx.save()
      end
    end
    if not c.running then c.running = true; ctx.schedule(1000) end
    ctx.redraw("partial")
  end,
  tick = function(st, ctx, c)
    if c.gallery then c.running = false return nil end
    c.idle = (c.idle or 0) + 1
    if c.idle > 180 then c.running = false; ctx.redraw("full") return nil end
    if c.kept and c.idle < 3 then return 1000 end
    c.kept = nil; c.loop = nil
    stepCA(c)
    if st.detect then
      c.hit = detect(c); c.flick = c.hit ~= nil and (c.gen % 2 == 0)
    end
    ctx.redraw((c.gen % 20 == 0) and "partial" or "fast")
    return 1000
  end,
}
