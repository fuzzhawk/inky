-- Cave Diver: dig down a tile at a time. Crystals buy better picks at the hut on the surface; fossils and geodes go
-- to the trinket shelf. Gas pockets (bubbles) and loose rock (cracks) are marked: touching them only sends you back
-- to the last ledge you stood on, with everything you carry. Your tunnels stay. Tap a neighbouring tile (or swipe)
-- to dig, tap anywhere in your tunnels to walk there, and tap the rope to go up.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local T = 48
local COLS = 10
local TOP = K.BAR + 40
local ROWS = (K.H - TOP) // T + 1
local AIR, DIRT, STONE, HARD, CRYSTAL, GAS, LOOSE, FOSSIL, WATER, GEODE, OBSID = 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10
local HARDNESS = {[DIRT] = 1, [STONE] = 2, [HARD] = 3, [CRYSTAL] = 1, [GAS] = 1, [LOOSE] = 1, [FOSSIL] = 2, [GEODE] = 3, [OBSID] = 4}
local PICKS = {0, 6, 18, 45}     -- crystals for pick 2, 3, 4

local function h3(a, b, c)
  local n = (a * 73856093 + b * 19349663 + c * 83492791) % 2147483647
  n = (n * 1103515245 + 12345) % 2147483648
  return n / 2147483648
end

local function gen(seed, x, y)
  if y <= 0 then return AIR end
  local r, r2 = h3(seed, x, y), h3(seed + 1, x, y)
  local band = y < 16 and 1 or y < 36 and 2 or y < 62 and 3 or 4
  -- the underground lake
  if y >= 44 and y <= 48 and x >= 2 and x <= 8 and h3(seed, 0, 99) < 0.95 then
    if y == 44 then return STONE end
    return WATER
  end
  if band == 1 then
    if r < 0.05 then return CRYSTAL elseif r < 0.08 then return LOOSE elseif r < 0.16 and y > 6 then return STONE end
    return DIRT
  elseif band == 2 then
    if r < 0.05 then return CRYSTAL elseif r < 0.08 then return FOSSIL elseif r < 0.12 then return LOOSE elseif r < 0.15 then return GAS elseif r2 < 0.5 then return STONE end
    return DIRT
  elseif band == 3 then
    if r < 0.07 then return CRYSTAL elseif r < 0.09 then return GEODE elseif r < 0.15 then return GAS elseif r < 0.2 then return LOOSE elseif r2 < 0.45 then return HARD end
    return STONE
  else
    if r < 0.16 then return CRYSTAL elseif r < 0.19 then return GEODE elseif r < 0.23 then return GAS elseif r2 < 0.3 then return OBSID elseif r2 < 0.7 then return HARD end
    return STONE
  end
end

local function key(x, y) return y * COLS + x end

local function tileAt(st, c, x, y)
  if x < 0 or x >= COLS then return OBSID end
  if y < 0 then return AIR end
  local k = key(x, y)
  if c.dug[k] then return AIR end
  if c.over[k] then return c.over[k] end
  return gen(st.seed, x, y)
end

local function open(t) return t == AIR or t == WATER end

local function drawTile(t, x, y, row, glint)
  local band = row < 16 and 1 or row < 36 and 2 or row < 62 and 3 or 4
  if t == AIR then
    if row > 0 then gfx.pattern(x, y, T, T, band - 1, "dots") end
    return
  end
  if t == WATER then
    gfx.fill(x, y, T, T, 255)
    for k = 0, 3 do gfx.line(x + 4 + (k % 2) * 8, y + 8 + k * 11, x + 22 + (k % 2) * 8, y + 8 + k * 11, 0, 1) end
    return
  end
  local base = ({3, 5, 8, 11})[band]
  if t == STONE or t == FOSSIL then base = base + 3 end
  if t == HARD or t == GEODE then gfx.pattern(x, y, T, T, math.min(14, base + 5), "cross")
  elseif t == OBSID then gfx.fill(x, y, T, T, 0); gfx.line(x + 8, y + 10, x + 20, y + 4, 255, 1); gfx.line(x + 30, y + 30, x + 40, y + 22, 255, 1)
  else gfx.pattern(x, y, T, T, math.min(14, base), (t == STONE or t == FOSSIL) and "hatch" or nil) end
  if t == STONE or t == HARD then gfx.rect(x + 2, y + 2, T - 4, T - 4, 0, 1) end
  if t == CRYSTAL then
    gfx.fill(x + 10, y + 8, 28, 32, 255)
    K.drawTrinket("crystal", x + T // 2, y + T // 2, 1.1)
    if glint then gfx.line(x + 36, y + 6, x + 44, y + 6, 0, 1); gfx.line(x + 40, y + 2, x + 40, y + 10, 0, 1) end
  elseif t == GAS then
    for k = 0, 4 do local bx, by = x + 8 + (k * 13) % 32, y + 8 + (k * 17) % 30; gfx.circle(bx, by, 3 + k % 3, 255, true); gfx.circle(bx, by, 3 + k % 3, 0, false, 1) end
  elseif t == LOOSE then
    gfx.line(x + 6, y + 4, x + 20, y + 22, 255, 2); gfx.line(x + 20, y + 22, x + 14, y + 40, 255, 2); gfx.line(x + 20, y + 22, x + 40, y + 30, 255, 2)
  elseif t == FOSSIL then gfx.fill(x + 10, y + 10, 28, 28, 255); K.drawTrinket("fossil", x + T // 2, y + T // 2, 1)
  elseif t == GEODE then gfx.circle(x + T // 2, y + T // 2, 15, 255, true); K.drawTrinket("geode", x + T // 2, y + T // 2, 1) end
end

local function cam(st) return math.max(-3, st.y - 6) end

local function save(c) K.saveJson("cave", {dug = c.dugList, over = c.overList}) end

local function setDug(c, x, y) local k = key(x, y); if not c.dug[k] then c.dug[k] = true; c.dugList[#c.dugList + 1] = k end end
local function setOver(c, x, y, t) local k = key(x, y); c.over[k] = t; c.overList[#c.overList + 1] = {k, t} end

local function route(st, c, tx, ty)
  local prev, q, seen = {}, {{st.x, st.y}}, {[key(st.x, st.y)] = true}
  local head = 1
  while head <= #q do
    local cur = q[head]; head = head + 1
    if cur[1] == tx and cur[2] == ty then
      local path, k = {}, key(tx, ty)
      while prev[k] do path[#path + 1] = prev[k]; k = key(prev[k][1], prev[k][2]) end
      return #path
    end
    if head > 3000 then return nil end
    for _, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
      local x, y = cur[1] + d[1], cur[2] + d[2]
      local k = key(x, y)
      if x >= 0 and x < COLS and y >= 0 and not seen[k] and open(tileAt(st, c, x, y)) then seen[k] = true; prev[k] = cur; q[#q + 1] = {x, y} end
    end
  end
end

local function standing(st, c)
  local below = tileAt(st, c, st.x, st.y + 1)
  return st.y == 0 or not open(below)
end

local function nearLoose(st, c, x, y)
  for dx = -1, 1 do for dy = -1, 1 do if tileAt(st, c, x + dx, y + dy) == LOOSE then return true end end end
end

local function act(st, ctx, c, dx, dy)
  local nx, ny = st.x + dx, st.y + dy
  if nx < 0 or nx >= COLS or ny < 0 then return end
  local t = tileAt(st, c, nx, ny)
  c.note = nil
  if open(t) then st.x, st.y = nx, ny
  else
    local need = HARDNESS[t] or 9
    if need > st.pick then c.note = {x = nx, y = ny, need = need} return end
    -- loose rock above or here: a cave-in, back to the ledge
    if t == LOOSE or tileAt(st, c, nx, ny - 1) == LOOSE then
      setOver(c, nx, ny, DIRT)
      if tileAt(st, c, nx, ny - 1) == LOOSE then setOver(c, nx, ny - 1, DIRT) end
      st.x, st.y = st.lx, st.ly
      c.event = "collapse"; save(c); ctx.save()
      return
    end
    setDug(c, nx, ny)
    if t == GAS then st.x, st.y = st.lx, st.ly; c.event = "gas"; save(c); ctx.save() return end
    if t == CRYSTAL then st.bag = st.bag + (ny > 60 and 2 or 1) end
    if t == FOSSIL then K.addTrinket({k = "fossil", from = "cave"}); c.event = "fossil" end
    if t == GEODE then K.addTrinket({k = "geode", from = "cave"}); st.bag = st.bag + 3; c.event = "geode" end
    st.x, st.y = nx, ny
  end
  if standing(st, c) and not nearLoose(st, c, st.x, st.y) then st.lx, st.ly = st.x, st.y end
  st.deepest = math.max(st.deepest or 0, st.y)
end

return K.game{
  title = "Cave Diver",
  enter = function(st, ctx, c)
    st.seed = st.seed or (sys.time() % 100000); st.x = st.x or 4; st.y = st.y or 0
    st.pick = st.pick or 1; st.bag = st.bag or 0; st.bank = st.bank or 0; st.lx = st.lx or st.x; st.ly = st.ly or st.y
    if not c.dug then
      local s = K.loadJson("cave") or {}
      c.dug, c.over, c.dugList, c.overList = {}, {}, s.dug or {}, s.over or {}
      for _, k in ipairs(c.dugList) do c.dug[k] = true end
      for _, o in ipairs(c.overList) do c.over[o[1]] = o[2] end
    end
  end,
  leave = function(st, ctx, c) save(c) end,
  icons = function(st, c) return {{id = "rope", glyph = "\u{2191}", font = "symbols"}} end,
  onIcon = function(st, ctx, c, id, data)
    if id == "rope" then
      st.x, st.y, st.lx, st.ly = 4, 0, 4, 0
      st.bank = st.bank + st.bag; st.bag = 0
      c.event = nil; ctx.save(); ctx.redraw("partial") return true
    end
    if id == "buy" then
      local cost = PICKS[st.pick + 1]
      if cost and st.bank >= cost then st.bank = st.bank - cost; st.pick = st.pick + 1; ctx.save() end
      ctx.redraw("partial") return true
    end
  end,
  draw = function(st, ctx, c)
    local top = cam(st)
    local glint = (sys.millis() // 1000) % 2 == 0
    for r = 0, ROWS do
      local row = top + r
      local y = TOP + r * T
      if row < 0 then
        -- sky over the surface, with the hut
        gfx.fill(0, y, K.W, T, 255)
      else
        for col = 0, COLS - 1 do drawTile(tileAt(st, c, col, row), col * T, y, row, glint and (col + row) % 3 == 0) end
      end
      if row == 0 then
        gfx.line(0, y + T - 2, K.W, y + T - 2, 0, 3)
        for x = 0, K.W, 14 do gfx.line(x, y + T - 2, x + 4, y + T - 10, 0, 1) end
      end
    end
    -- the hut and the rope on the surface
    local sy = TOP + (0 - top) * T
    if sy > TOP - T then
      gfx.poly({20, sy + T - 2, 20, sy - 30, 70, sy - 64, 120, sy - 30, 120, sy + T - 2}, 0, false, 3)
      gfx.fill(56, sy, 28, T - 2, 0)
      gfx.line(4 * T + T // 2, sy - 60, 4 * T + T // 2, sy + T, 0, 2)
      gfx.fill(4 * T + 10, sy - 64, T - 20, 6, 0)
      if st.y == 0 then
        local cost = PICKS[st.pick + 1]
        local x0 = 260
        gfx.rrect(x0, sy - 76, 200, 70, 10, 255, true); gfx.rrect(x0, sy - 76, 200, 70, 10, 0, false, 2)
        K.drawTrinket("crystal", x0 + 26, sy - 41, 1); gfx.text(tostring(st.bank), x0 + 44, sy - 56, {font = "ui_bold"})
        if cost then
          gfx.line(x0 + 110, sy - 66, x0 + 110, sy - 16, 0, 1)
          gfx.text(tostring(cost), x0 + 116, sy - 56, {font = "small"})
          gfx.line(x0 + 150, sy - 30, x0 + 186, sy - 60, 0, 4); gfx.line(x0 + 174, sy - 64, x0 + 192, sy - 48, 0, 4)
          ui.target(x0 + 110, sy - 76, 90, 70, "buy")
        end
      end
    end
    -- the miner
    local px, py = st.x * T + T // 2, TOP + (st.y - top) * T + T - 4
    if not K.sprite("miner", "idle", st.face or "S", 0, px, py, 1) then gfx.circle(px, py - 20, 12, 0, true) end
    if c.note then
      local nx, ny = c.note.x * T, TOP + (c.note.y - top) * T
      gfx.rect(nx + 2, ny + 2, T - 4, T - 4, 0, 3)
      gfx.fill(nx + 10, ny + 12, 28, 24, 255)
      gfx.text(string.rep("\u{2022}", c.note.need), nx, ny + 14, {font = "small", align = "center", width = T})
    end
    -- the status strip: carried crystals, pick, depth
    gfx.fill(0, K.BAR, K.W, TOP - K.BAR, 255); gfx.line(0, TOP - 1, K.W, TOP - 1, 0, 1)
    K.drawTrinket("crystal", 20, K.BAR + 20, 0.8); gfx.text(tostring(st.bag), 34, K.BAR + 8, {font = "ui_bold"})
    gfx.text(string.rep("\u{2022}", st.pick), 110, K.BAR + 8, {font = "ui_bold"})
    gfx.text(tostring(st.y) .. " / " .. tostring(st.deepest or 0), K.W - 160, K.BAR + 10, {font = "small", align = "right", width = 150})
    if c.event == "gas" then K.banner("\u{2248}", 300, "symbols") elseif c.event == "collapse" then K.banner("\u{25B3}", 300, "symbols")
    elseif c.event == "fossil" or c.event == "geode" then K.banner("\u{2726}", 300, "fell_title") end
  end,
  input = function(st, ctx, c, g)
    c.event = nil
    if g.kind == "drag" then
      local dx, dy = g.x1 - g.x0, g.y1 - g.y0
      if math.abs(dx) > math.abs(dy) then act(st, ctx, c, dx > 0 and 1 or -1, 0) else act(st, ctx, c, 0, dy > 0 and 1 or -1) end
      st.face = math.abs(dx) > math.abs(dy) and (dx > 0 and "E" or "W") or (dy < 0 and "N" or "S")
    elseif g.kind == "tap" then
      if g.y < TOP then return end
      local top = cam(st)
      local tx, ty = math.floor(g.x / T), top + math.floor((g.y - TOP) / T)
      local dx, dy = tx - st.x, ty - st.y
      if math.abs(dx) + math.abs(dy) == 1 then act(st, ctx, c, dx, dy); st.face = dx > 0 and "E" or dx < 0 and "W" or dy < 0 and "N" or "S"
      elseif open(tileAt(st, c, tx, ty)) and ty >= 0 and route(st, c, tx, ty) then
        st.x, st.y = tx, ty
        if standing(st, c) and not nearLoose(st, c, st.x, st.y) then st.lx, st.ly = st.x, st.y end
      else return end
    else return end
    c.moves = (c.moves or 0) + 1
    if c.moves % 25 == 0 then save(c) end
    ctx.save()
    ctx.redraw((c.moves % 15 == 0) and "partial" or "fast")
  end,
}
