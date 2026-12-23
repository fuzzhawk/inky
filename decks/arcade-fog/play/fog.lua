-- Fog Walker: a new island every night, drawn as an engraved map as you uncover it. Tap where to walk; the fog
-- lifts around your path and coastlines, forests, hills and landmarks are inked in. No dying, only finding.
-- ⊕/⊖ zooms between the walker's view and the whole island.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local WW, WH = 960, 1440         -- the island in world pixels
local C = 12                     -- terrain cell
local GW, GH = WW // C, WH // C
local F = 24                     -- fog cell
local FW, FH = WW // F, WH // F
local TOP = K.BAR + 36
local REVEAL = 90

local MARKS = {"lighthouse", "wreck", "stones", "ruin", "well", "cairn", "hut", "tree", "cave"}

local function island(day)
  local n1, n2 = K.noise(day * 7 + 1), K.noise(day * 13 + 5)
  local h, wood = {}, {}
  for gy = 0, GH - 1 do
    for gx = 0, GW - 1 do
      local nx, ny = gx / GW - 0.5, gy / GH - 0.5
      local d = math.sqrt(nx * nx * 1.6 + ny * ny * 0.9) * 2
      local v = K.fbm(n1, gx / 14, gy / 14, 4) * 1.15 - d * 0.85 + 0.25
      h[gy * GW + gx + 1] = v
      wood[gy * GW + gx + 1] = K.fbm(n2, gx / 9, gy / 9, 2)
    end
  end
  local I = {h = h, wood = wood, marks = {}}
  local function land(gx, gy) local v = h[gy * GW + gx + 1]; return v and v > 0.45 end
  I.land = function(x, y)
    local gx, gy = math.floor(x / C), math.floor(y / C)
    if gx < 0 or gy < 0 or gx >= GW or gy >= GH then return false end
    return land(gx, gy)
  end
  -- landmarks: coastal ones on the shore, others inland
  local r = K.rng(day * 31 + 7)
  for _, m in ipairs(MARKS) do
    for _ = 1, 400 do
      local gx, gy = r(2, GW - 3), r(2, GH - 3)
      local coast = land(gx, gy) and (not land(gx + 1, gy) or not land(gx - 1, gy) or not land(gx, gy + 1) or not land(gx, gy - 1))
      local ok
      if m == "lighthouse" then ok = coast
      elseif m == "wreck" then ok = not land(gx, gy) and (land(gx + 1, gy) or land(gx - 1, gy) or land(gx, gy + 1))
      else ok = land(gx, gy) and not coast and h[gy * GW + gx + 1] > 0.5 end
      if ok then
        local far = true
        for _, o in ipairs(I.marks) do if K.dist(o.x, o.y, gx * C, gy * C) < 140 then far = false end end
        if far then I.marks[#I.marks + 1] = {k = m, x = gx * C + C // 2, y = gy * C + C // 2}; break end
      end
    end
  end
  -- a start on a beach
  for _ = 1, 2000 do
    local gx, gy = r(4, GW - 5), r(GH // 2, GH - 5)
    if land(gx, gy) and not land(gx, gy + 2) then I.sx, I.sy = gx * C + 6, gy * C + 6; break end
  end
  I.sx, I.sy = I.sx or WW // 2, I.sy or WH // 2
  return I
end

local function markGlyph(m, x, y, s)
  s = s or 1
  local k = m.k
  if k == "lighthouse" then gfx.poly({x - 5 * s, y + 10 * s, x - 3 * s, y - 12 * s, x + 3 * s, y - 12 * s, x + 5 * s, y + 10 * s}, 0, true); gfx.fill(x - 2 * s, y - 8 * s, 4 * s, 3 * s, 255)
    for a = -1, 1, 2 do gfx.line(x, y - 11 * s, x + a * 16 * s, y - 16 * s, 0, 1) end
  elseif k == "wreck" then gfx.poly({x - 12 * s, y, x + 12 * s, y - 4 * s, x + 8 * s, y + 5 * s, x - 9 * s, y + 6 * s}, 0, true); gfx.line(x, y - 2 * s, x + 4 * s, y - 16 * s, 0, 2)
  elseif k == "stones" then for i = -2, 2 do gfx.fill(x + i * 5 * s - 2, y - 8 * s + math.abs(i) * 2, 4 * s, 10 * s - math.abs(i) * 2, 0) end
  elseif k == "ruin" then gfx.rect(x - 10 * s, y - 8 * s, 20 * s, 14 * s, 0, 2); gfx.fill(x - 3 * s, y - 2 * s, 6 * s, 8 * s, 255); gfx.line(x - 10 * s, y - 8 * s, x - 4 * s, y - 13 * s, 0, 2)
  elseif k == "well" then gfx.circle(x, y, 7 * s, 0, false, 2); gfx.line(x - 8 * s, y - 10 * s, x + 8 * s, y - 10 * s, 0, 2)
  elseif k == "cairn" then gfx.circle(x, y + 4 * s, 6 * s, 0, true); gfx.circle(x, y - 4 * s, 4 * s, 0, true); gfx.circle(x, y - 10 * s, 2 * s, 0, true)
  elseif k == "hut" then gfx.poly({x - 10 * s, y - 2 * s, x, y - 12 * s, x + 10 * s, y - 2 * s}, 0, true); gfx.rect(x - 7 * s, y - 2 * s, 14 * s, 10 * s, 0, 2)
  elseif k == "tree" then gfx.circle(x, y - 6 * s, 9 * s, 0, true); gfx.fill(x - 2 * s, y, 4 * s, 9 * s, 0); gfx.circle(x - 3 * s, y - 8 * s, 3 * s, 255, true)
  elseif k == "cave" then gfx.ellipse(x, y, 10 * s, 7 * s, 0, true); gfx.ellipse(x, y + 2 * s, 6 * s, 4 * s, 255, true) end
end

-- draw the map: world (wx0, wy0) at screen (0, TOP), s screen px per world px
local function drawMap(I, fog, wx0, wy0, s)
  local h, wood = I.h, I.wood
  local cs = C * s
  local gx0, gy0 = math.max(0, math.floor(wx0 / C)), math.max(0, math.floor(wy0 / C))
  local gx1, gy1 = math.min(GW - 1, math.floor((wx0 + K.W / s) / C)), math.min(GH - 1, math.floor((wy0 + (K.H - TOP) / s) / C))
  for gy = gy0, gy1 do
    local sy = math.floor(TOP + (gy * C - wy0) * s)
    for gx = gx0, gx1 do
      local i = gy * GW + gx + 1
      local v = h[i]
      local sx = math.floor((gx * C - wx0) * s)
      if v <= 0.45 then
        -- sea: wave lines, closer together near the shore
        local near = (h[i - 1] or 0) > 0.45 or (h[i + 1] or 0) > 0.45 or (h[i - GW] or 0) > 0.45 or (h[i + GW] or 0) > 0.45
        if near then gfx.line(sx, sy + cs // 3, sx + cs, sy + cs // 3, 0, 1); gfx.line(sx, sy + 2 * cs // 3, sx + cs, sy + 2 * cs // 3, 0, 1)
        elseif (gx + gy * 3) % 4 == 0 then gfx.line(sx + 1, sy + cs // 2, sx + cs - 2, sy + cs // 2 - 1, 0, 1) end
      else
        if v > 0.78 then
          gfx.poly({sx, sy + cs, sx + cs // 2, sy - cs // 2, sx + cs, sy + cs}, 0, true)
          gfx.line(sx + cs // 2, sy - cs // 2, sx + cs // 2 + 2, sy + cs, 255, 1)
        elseif v > 0.62 then gfx.pattern(sx, sy, cs, cs, 5, "hatch")
        elseif wood[i] > 0.56 then
          gfx.circle(sx + cs // 2, sy + cs // 2 - 1, math.max(2, cs // 3), 0, false, 1); gfx.fill(sx + cs // 2, sy + cs // 2 + cs // 4, 1, math.max(1, cs // 4), 0)
        elseif (gx * 7 + gy * 11) % 9 == 0 then gfx.fill(sx + cs // 2, sy + cs // 2, 1, 1, 0) end
        -- coast: ink where land meets sea
        if (h[i + 1] or 0) <= 0.45 then gfx.line(sx + cs, sy, sx + cs, sy + cs, 0, 2) end
        if (h[i - 1] or 0) <= 0.45 then gfx.line(sx, sy, sx, sy + cs, 0, 2) end
        if (h[i + GW] or 0) <= 0.45 then gfx.line(sx, sy + cs, sx + cs, sy + cs, 0, 2) end
        if (h[i - GW] or 0) <= 0.45 then gfx.line(sx, sy, sx + cs, sy, 0, 2) end
      end
    end
  end
  for _, m in ipairs(I.marks) do
    local sx, sy = math.floor((m.x - wx0) * s), math.floor(TOP + (m.y - wy0) * s)
    if sx > -20 and sx < K.W + 20 and sy > TOP - 20 and sy < K.H + 20 then markGlyph(m, sx, sy, s >= 1 and 1.4 or 0.8) end
  end
  -- fog over what hasn't been seen
  local fs = F * s
  local fx0, fy0 = math.max(0, math.floor(wx0 / F)), math.max(0, math.floor(wy0 / F))
  local fx1, fy1 = math.min(FW - 1, math.floor((wx0 + K.W / s) / F)), math.min(FH - 1, math.floor((wy0 + (K.H - TOP) / s) / F))
  for fy = fy0, fy1 do
    local sy = math.floor(TOP + (fy * F - wy0) * s)
    for fx = fx0, fx1 do
      local i = fy * FW + fx + 1
      if fog[i] ~= 1 then
        local sx = math.floor((fx * F - wx0) * s)
        local edge = fog[i - 1] == 1 or fog[i + 1] == 1 or fog[i - FW] == 1 or fog[i + FW] == 1
        gfx.fill(sx, sy, math.ceil(fs), math.ceil(fs), 255)
        gfx.pattern(sx, sy, math.ceil(fs), math.ceil(fs), edge and 5 or 10)
      end
    end
  end
end

local function reveal(fog, x, y, r)
  local n = 0
  for fy = math.max(0, math.floor((y - r) / F)), math.min(FH - 1, math.floor((y + r) / F)) do
    for fx = math.max(0, math.floor((x - r) / F)), math.min(FW - 1, math.floor((x + r) / F)) do
      local i = fy * FW + fx + 1
      if fog[i] ~= 1 and K.dist(x, y, fx * F + F / 2, fy * F + F / 2) < r then fog[i] = 1; n = n + 1 end
    end
  end
  return n
end

local function view(st)
  if st.zoom == "far" then
    local s = math.min(K.W / WW, (K.H - TOP) / WH)
    return 0, 0, s
  end
  local wx0 = K.clamp(st.x - K.W / 2, 0, WW - K.W)
  local wy0 = K.clamp(st.y - (K.H - TOP) / 2, 0, WH - (K.H - TOP))
  return wx0, wy0, 1
end

local function load(st, c)
  local day = math.floor(sys.time() / 86400)
  sys.budget(sys.millis() + 6000)
  c.I = island(day)
  if st.day ~= day then
    st.day = day; st.x, st.y = c.I.sx, c.I.sy; st.found = {}; st.done = nil
    c.fog = {}
    for i = 1, FW * FH do c.fog[i] = 0 end
    reveal(c.fog, st.x, st.y, REVEAL)
  else
    c.fog = K.unpack(K.loadBlob("fog.bin"), FW * FH) or {}
    for i = 1, FW * FH do c.fog[i] = c.fog[i] or 0 end
  end
end

return K.game{
  title = "Fog Walker",
  enter = function(st, ctx, c)
    st.zoom = st.zoom or "near"; st.islands = st.islands or 0
    if not c.I then load(st, c) end
  end,
  leave = function(st, ctx, c) if c.fog then K.saveBlob("fog.bin", K.pack(c.fog, FW * FH)) end end,
  icons = function(st, c) return {{id = "zoom", glyph = st.zoom == "far" and "+" or "-", font = "ui_bold"}} end,
  onIcon = function(st, ctx, c, id)
    if id == "zoom" then st.zoom = (st.zoom == "far") and "near" or "far"; ctx.redraw("full") return true end
  end,
  draw = function(st, ctx, c)
    local wx0, wy0, s = view(st)
    gfx.clip(0, TOP, K.W, K.H - TOP)
    drawMap(c.I, c.fog, wx0, wy0, s)
    -- the walk just taken, and the walker
    if c.trail then
      for i = 1, #c.trail, 2 do gfx.fill(math.floor((c.trail[i] - wx0) * s), math.floor(TOP + (c.trail[i + 1] - wy0) * s), 2, 2, 0) end
    end
    local px, py = math.floor((st.x - wx0) * s), math.floor(TOP + (st.y - wy0) * s)
    if s >= 1 then
      if not K.sprite("hero", "idle", c.face or "S", 0, px, py, 1) then gfx.circle(px, py - 8, 6, 0, true) end
    else gfx.circle(px, py, 5, 0, true); gfx.circle(px, py, 9, 0, false, 1) end
    gfx.clip()
    -- the legend: landmarks found
    gfx.fill(0, K.BAR, K.W, TOP - K.BAR, 255); gfx.line(0, TOP - 1, K.W, TOP - 1, 0, 1)
    for i, m in ipairs(c.I.marks) do
      local x = 22 + (i - 1) * 34
      if st.found[m.k] then markGlyph(m, x, K.BAR + 20, 0.8) else gfx.circle(x, K.BAR + 18, 3, 0, false, 1) end
    end
    if c.news then K.banner(c.news, 300, "fell_sc") end
  end,
  input = function(st, ctx, c, g)
    c.news = nil
    if g.kind ~= "tap" or g.y < TOP then return end
    local wx0, wy0, s = view(st)
    local tx, ty = wx0 + g.x / s, wy0 + (g.y - TOP) / s
    -- walk in small steps until the target or the water's edge
    local dx, dy = tx - st.x, ty - st.y
    local l = math.sqrt(dx * dx + dy * dy)
    if l < 4 then return end
    local n = math.floor(l / 4)
    c.trail = {}
    local land = c.I.land
    for k = 1, n do
      local nx, ny = st.x + dx / l * 4, st.y + dy / l * 4
      if not land(nx, ny) then break end
      st.x, st.y = nx, ny
      if k % 3 == 0 then c.trail[#c.trail + 1] = st.x; c.trail[#c.trail + 1] = st.y; reveal(c.fog, st.x, st.y, REVEAL) end
    end
    reveal(c.fog, st.x, st.y, REVEAL)
    c.face = math.abs(dx) > math.abs(dy) and (dx < 0 and "W" or "E") or (dy < 0 and "N" or "S")
    -- landmarks within sight
    for _, m in ipairs(c.I.marks) do
      if not st.found[m.k] and K.dist(m.x, m.y, st.x, st.y) < 70 then st.found[m.k] = true; c.news = m.k end
    end
    local nf = 0; for _ in pairs(st.found) do nf = nf + 1 end
    if nf == #c.I.marks and not st.done then st.done = true; st.islands = st.islands + 1; c.news = "\u{2726}" end
    ctx.save()
    ctx.redraw("partial")
  end,
}
