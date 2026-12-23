-- One Room Deep: a dungeon of 7x7 rooms, one screen each, each with one trick: a block to push, a lever, a
-- monster to lure, a key, ice, spikes that rise and fall. Tap a square to walk there (or next to you to step and
-- push), swipe to step, tap yourself to wait a turn. ↺ resets the room, » skips it, ▦ shows the map.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local T = 64
local OX, OY = (K.W - 7 * T) // 2, K.BAR + 120

-- # wall . floor @ start E exit B block P plate L lever W water b bridge(closed) K key D locked exit
-- I ice S spikes up on odd turns s spikes up on even turns M monster G gate closed g gate open
local HAND = {
  {"#######", "#@....#", "#..B..#", "#.....E", "#..P..#", "#.....#", "#######"},
  {"#######", "#@.W..#", "#..W..#", "#L.b..E", "#..W..#", "#..W..#", "#######"},
  {"#######", "#@....#", "#..B..#", "#.....#", "#WWWWW#", "#.....E", "#######"},
  {"#######", "#@....#", "#.###.#", "#.#K#.#", "#..B..#", "#.....D", "#######"},
  {"#######", "#@IIII#", "#IIIII#", "#IIIIIE", "#IIII##", "#IIIII#", "#######"},
  {"#######", "#@....#", "#####.#", "#.SsS.#", "#.#####", "#.....E", "#######"},
  {"#######", "#@....#", "#.###.#", "#.#P#.E", "#.#.#.#", "#..M..#", "#######"},
  {"#######", "#@.#.L#", "#..G..#", "#..#g##", "#..#..E", "#L.#..#", "#######"},
  {"#######", "#@....#", "#.B.B.#", "#.....E", "#.P.P.#", "#.....#", "#######"},
  {"#######", "#@.S..#", "#..s..#", "#.MSB.#", "#..s..#", "#..SP.E", "#######"},
  {"#######", "#@..W.#", "#...WK#", "#L..b.#", "#...W.#", "#...W.D", "#######"},
}

local WALK = {["."] = true, ["@"] = true, P = true, L = true, K = true, I = true, S = true, s = true, g = true, E = true, D = true, B = false}

-- procedural rooms: blocks start on plates, then the player pulls them backwards; whatever's left is solvable
local function generate(n)
  local r = K.rng(n * 9001 + 77)
  for _ = 1, 50 do
    local g = {}
    for y = 1, 7 do g[y] = {} for x = 1, 7 do g[y][x] = (x == 1 or x == 7 or y == 1 or y == 7) and "#" or "." end end
    for _ = 1, r(1, 4) do g[r(2, 6)][r(2, 6)] = "#" end
    local nb = (n % 3 == 0) and 2 or 1
    local boxes, plates = {}, {}
    for i = 1, nb do
      for _ = 1, 20 do
        local x, y = r(3, 5), r(3, 5)
        if g[y][x] == "." then g[y][x] = "P"; plates[i] = {x, y}; boxes[i] = {x, y}; break end
      end
    end
    local px, py
    for _ = 1, 30 do local x, y = r(2, 6), r(2, 6); if g[y][x] == "." then px, py = x, y; break end end
    if px and #boxes == nb then
      local function boxAt(x, y) for i, b in ipairs(boxes) do if b[1] == x and b[2] == y then return i end end end
      local function free(x, y) return g[y][x] ~= "#" and not boxAt(x, y) end
      local DIRS = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}}
      local moved = 0
      for _ = 1, 120 do
        local d = DIRS[r(4)]
        local nx, ny = px + d[1], py + d[2]
        if free(nx, ny) then
          local bi = boxAt(px - d[1], py - d[2])
          if bi and r() < 0.7 then boxes[bi] = {px, py}; moved = moved + 1 end
          px, py = nx, ny
        end
      end
      local onPlate = 0
      for _, b in ipairs(boxes) do for _, p in ipairs(plates) do if b[1] == p[1] and b[2] == p[2] then onPlate = onPlate + 1 end end end
      if moved >= 3 * nb and onPlate == 0 then
        for _, b in ipairs(boxes) do g[b[2]][b[1]] = (g[b[2]][b[1]] == "P") and "P" or "B" end
        for _, b in ipairs(boxes) do if g[b[2]][b[1]] == "." then g[b[2]][b[1]] = "B" end end
        g[py][px] = "@"
        local ey = r(2, 6); g[ey][7] = "E"
        if g[ey][6] == "#" then g[ey][6] = "." end
        local rows = {}
        for y = 1, 7 do rows[y] = table.concat(g[y]) end
        return rows
      end
    end
  end
  return HAND[1]
end

local function roomRows(n) if n <= #HAND then return HAND[n] end return generate(n) end

local function load(c, n)
  local rows = roomRows(n)
  local R = {tiles = {}, blocks = {}, monsters = {}, n = n, turn = 0, key = false, keyNeeded = false}
  for y = 1, 7 do
    R.tiles[y] = {}
    for x = 1, 7 do
      local ch = rows[y]:sub(x, x)
      if ch == "@" then R.px, R.py = x, y; ch = "." end
      if ch == "B" then R.blocks[#R.blocks + 1] = {x, y}; ch = "." end
      if ch == "M" then R.monsters[#R.monsters + 1] = {x, y}; ch = "." end
      if ch == "D" then R.keyNeeded = true end
      R.tiles[y][x] = ch
    end
  end
  c.R = R
  c.history = {}
end

local function blockAt(R, x, y) for i, b in ipairs(R.blocks) do if b[1] == x and b[2] == y then return i end end end
local function monsterAt(R, x, y) for i, m in ipairs(R.monsters) do if m[1] == x and m[2] == y then return i end end end

local function spikesUp(ch, turn) return (ch == "S" and turn % 2 == 1) or (ch == "s" and turn % 2 == 0) end

local function platesDone(R)
  for y = 1, 7 do for x = 1, 7 do
    if R.tiles[y][x] == "P" and not blockAt(R, x, y) and not monsterAt(R, x, y) then return false end
  end end
  return true
end
local function exitOpen(R)
  if R.keyNeeded and not R.key then return false end
  return platesDone(R)
end

local function passable(R, x, y, forBlock)
  if x < 1 or y < 1 or x > 7 or y > 7 then return false end
  local ch = R.tiles[y][x]
  if ch == "#" or ch == "G" or ch == "b" then return false end
  if ch == "W" then return forBlock end          -- a block sinks into water and makes a floor
  if ch == "E" or ch == "D" then return not forBlock and exitOpen(R) end
  if (ch == "S" or ch == "s") and spikesUp(ch, R.turn + 1) then return false end
  if forBlock and (ch == "K" or ch == "L") then return false end
  return true
end

local function toggleGates(R)
  for y = 1, 7 do for x = 1, 7 do
    local ch = R.tiles[y][x]
    if ch == "G" then R.tiles[y][x] = "g" elseif ch == "g" then R.tiles[y][x] = "G" elseif ch == "b" then R.tiles[y][x] = "=" elseif ch == "=" then R.tiles[y][x] = "b" end
  end end
end

local function save(c) c.history[#c.history + 1] = json.encode({px = c.R.px, py = c.R.py, blocks = c.R.blocks, monsters = c.R.monsters, tiles = c.R.tiles, turn = c.R.turn, key = c.R.key}) end

-- one step in a direction; returns "moved" | "blocked" | "exit"
local function step(c, dx, dy)
  local R = c.R
  local nx, ny = R.px + dx, R.py + dy
  if dx == 0 and dy == 0 then R.turn = R.turn + 1
  else
    local bi = blockAt(R, nx, ny)
    if bi then
      local bx, by = nx + dx, ny + dy
      if not passable(R, bx, by, true) or blockAt(R, bx, by) or monsterAt(R, bx, by) then return "blocked" end
      if R.tiles[by][bx] == "W" then R.tiles[by][bx] = "."; table.remove(R.blocks, bi)
      else R.blocks[bi] = {bx, by} end
    elseif monsterAt(R, nx, ny) or not passable(R, nx, ny, false) then return "blocked" end
    R.px, R.py = nx, ny
    R.turn = R.turn + 1
    local ch = R.tiles[ny][nx]
    if ch == "L" then toggleGates(R); c.flip = true end
    if ch == "K" then R.key = true; R.tiles[ny][nx] = "." end
    if ch == "E" or ch == "D" then return "exit" end
    -- ice: keep sliding
    while R.tiles[R.py][R.px] == "I" do
      local sx, sy = R.px + dx, R.py + dy
      if blockAt(R, sx, sy) or monsterAt(R, sx, sy) or not passable(R, sx, sy, false) then break end
      R.px, R.py = sx, sy
      if R.tiles[sy][sx] == "E" then return "exit" end
    end
  end
  -- monsters lumber one square toward you (they won't step onto spikes, water or plates they're leaving)
  for i, m in ipairs(R.monsters) do
    local best, bd = nil, math.abs(m[1] - R.px) + math.abs(m[2] - R.py)
    for _, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
      local mx, my = m[1] + d[1], m[2] + d[2]
      local dist = math.abs(mx - R.px) + math.abs(my - R.py)
      if dist < bd and passable(R, mx, my, true) and R.tiles[my][mx] ~= "W" and not blockAt(R, mx, my) and not monsterAt(R, mx, my) and not (mx == R.px and my == R.py) then best, bd = {mx, my}, dist end
    end
    if best then R.monsters[i] = best end
  end
  return "moved"
end

-- shortest walk to a square (no pushing on the way)
local function route(R, tx, ty)
  local prev, q, seen = {}, {{R.px, R.py}}, {[R.py * 8 + R.px] = true}
  while #q > 0 do
    local cur = table.remove(q, 1)
    if cur[1] == tx and cur[2] == ty then
      local path = {}
      local k = ty * 8 + tx
      while prev[k] do path[#path + 1] = prev[k].d; k = prev[k].from end
      local out = {}
      for i = #path, 1, -1 do out[#out + 1] = path[i] end
      return out
    end
    for _, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
      local x, y = cur[1] + d[1], cur[2] + d[2]
      local k = y * 8 + x
      if not seen[k] and x >= 1 and y >= 1 and x <= 7 and y <= 7 then
        local ch = R.tiles[y][x]
        if ch ~= "#" and ch ~= "G" and ch ~= "W" and ch ~= "b" and not blockAt(R, x, y) and not monsterAt(R, x, y) and ((ch ~= "E" and ch ~= "D") or exitOpen(R)) then
          seen[k] = true; prev[k] = {from = cur[2] * 8 + cur[1], d = d}; q[#q + 1] = {x, y}
        end
      end
    end
  end
end

local function tile(R, x, y)
  local ch = R.tiles[y][x]
  local sx, sy = OX + (x - 1) * T, OY + (y - 1) * T
  if ch == "#" then
    gfx.fill(sx, sy, T, T, 0)
    for k = 0, 3 do gfx.line(sx, sy + k * 16 + 15, sx + T, sy + k * 16 + 15, 255, 1); local off = (k % 2) * 16; gfx.line(sx + off + 8, sy + k * 16, sx + off + 8, sy + k * 16 + 15, 255, 1); gfx.line(sx + off + 40, sy + k * 16, sx + off + 40, sy + k * 16 + 15, 255, 1) end
    return
  end
  gfx.fill(sx + T // 2, sy + T // 2, 1, 1, 0)
  if ch == "W" or ch == "b" then for k = 0, 4 do gfx.line(sx + 6 + (k % 2) * 8, sy + 8 + k * 12, sx + 30 + (k % 2) * 8, sy + 8 + k * 12, 0, 1); gfx.line(sx + 34, sy + 12 + k * 12, sx + 56, sy + 12 + k * 12, 0, 1) end
  elseif ch == "=" then for k = 0, 3 do gfx.fill(sx + 4, sy + 4 + k * 15, T - 8, 10, 0) end
  elseif ch == "P" then gfx.rect(sx + 10, sy + 10, T - 20, T - 20, 0, 2); gfx.rect(sx + 18, sy + 18, T - 36, T - 36, 0, 1)
  elseif ch == "L" then gfx.fill(sx + 16, sy + 40, 32, 10, 0); gfx.line(sx + 32, sy + 42, sx + 32 + (R.lever and 16 or -16), sy + 14, 0, 4); gfx.circle(sx + 32 + (R.lever and 16 or -16), sy + 14, 5, 0, true)
  elseif ch == "K" then gfx.circle(sx + 22, sy + 32, 9, 0, false, 3); gfx.line(sx + 30, sy + 32, sx + 50, sy + 32, 0, 3); gfx.line(sx + 46, sy + 32, sx + 46, sy + 40, 0, 3)
  elseif ch == "I" then gfx.line(sx + 10, sy + 50, sx + 26, sy + 34, 0, 1); gfx.line(sx + 30, sy + 26, sx + 46, sy + 10, 0, 1); gfx.line(sx + 38, sy + 52, sx + 54, sy + 36, 0, 1)
  elseif ch == "S" or ch == "s" then
    local up = spikesUp(ch, R.turn)
    for k = 0, 2 do
      local x0 = sx + 8 + k * 17
      if up then gfx.poly({x0, sy + 52, x0 + 8, sy + 14, x0 + 16, sy + 52}, 0, true) else gfx.fill(x0 + 6, sy + 44, 4, 4, 0) end
    end
  elseif ch == "G" then for k = 0, 4 do gfx.fill(sx + 6 + k * 12, sy, 4, T, 0) end; gfx.fill(sx, sy + 10, T, 4, 0); gfx.fill(sx, sy + 50, T, 4, 0)
  elseif ch == "g" then gfx.rect(sx + 2, sy + 2, T - 4, T - 4, 0, 1)
  elseif ch == "E" or ch == "D" then
    local open = exitOpen(R)
    gfx.fill(sx, sy, T, T, 255)
    gfx.rrect(sx + 10, sy + 6, T - 20, T - 6, 20, 0, not open, 3)
    if ch == "D" and not R.key then gfx.circle(sx + T // 2, sy + 30, 5, 255, true); gfx.fill(sx + T // 2 - 2, sy + 30, 4, 12, 255) end
    if open then gfx.poly({sx + 24, sy + 24, sx + 40, sy + 34, sx + 24, sy + 44}, 0, true) end
  end
end

local function drawRoom(R, face)
  for y = 1, 7 do for x = 1, 7 do tile(R, x, y) end end
  for _, b in ipairs(R.blocks) do
    local sx, sy = OX + (b[1] - 1) * T, OY + (b[2] - 1) * T
    gfx.fill(sx + 4, sy + 4, T - 8, T - 8, 255); gfx.pattern(sx + 4, sy + 4, T - 8, T - 8, 6, "cross"); gfx.rect(sx + 4, sy + 4, T - 8, T - 8, 0, 3)
  end
  for _, m in ipairs(R.monsters) do
    local cx, cy = OX + (m[1] - 1) * T + T // 2, OY + (m[2] - 1) * T + T // 2
    gfx.ellipse(cx, cy + 6, 24, 20, 0, true); gfx.poly({cx - 20, cy - 4, cx - 14, cy - 24, cx - 6, cy - 8}, 0, true); gfx.poly({cx + 20, cy - 4, cx + 14, cy - 24, cx + 6, cy - 8}, 0, true)
    gfx.circle(cx - 8, cy + 2, 5, 255, true); gfx.circle(cx + 8, cy + 2, 5, 255, true); gfx.fill(cx - 9, cy + 1, 3, 3, 0); gfx.fill(cx + 7, cy + 1, 3, 3, 0)
    for k = -12, 12, 6 do gfx.poly({cx + k - 3, cy + 16, cx + k, cy + 22, cx + k + 3, cy + 16}, 255, true) end
  end
  local px, py = OX + (R.px - 1) * T + T // 2, OY + R.py * T - 6
  if not K.sprite("hero", "idle", face or "S", 0, px, py, 2) then gfx.circle(px, py - 20, 14, 0, true) end
end

local function drawMap(st)
  gfx.text("\u{25A1}", 0, K.BAR + 20, {font = "symbols", align = "center", width = K.W})
  local n = math.max(st.room, st.best or 1) + 1
  local cols = 6
  for i = 1, math.min(n, 36) do
    local cx, cy = 50 + ((i - 1) % cols) * 76, K.BAR + 100 + ((i - 1) // cols) * 90
    local done = st.cleared and st.cleared[tostring(i)]
    gfx.rect(cx - 30, cy - 30, 60, 60, 0, i == st.room and 3 or 1)
    if done then gfx.pattern(cx - 28, cy - 28, 56, 56, 4) end
    gfx.text(tostring(i), cx - 30, cy - 12, {font = done and "ui_bold" or "ui", align = "center", width = 60})
    if i > 1 then gfx.line(cx - 46, cy, cx - 30, cy, 0, 1) end
    if i <= n then ui.target(cx - 30, cy - 30, 60, 60, "room", i) end
  end
end

return K.game{
  title = "One Room Deep",
  enter = function(st, ctx, c)
    st.room = st.room or 1; st.cleared = st.cleared or {}
    if not c.R then load(c, st.room) end
  end,
  icons = function(st, c)
    return {{id = "map", glyph = "\u{25A1}", on = c.map, font = "symbols"}, {id = "skip", glyph = "\u{00BB}", font = "ui_bold"}, {id = "reset", glyph = "\u{21BA}"}}
  end,
  onIcon = function(st, ctx, c, id, data)
    if id == "reset" then load(c, st.room); c.map = false; ctx.redraw("partial") return true end
    if id == "skip" then st.room = st.room + 1; st.best = math.max(st.best or 1, st.room); load(c, st.room); c.map = false; ctx.save(); ctx.redraw("full") return true end
    if id == "map" then c.map = not c.map; ctx.redraw("partial") return true end
    if id == "room" then st.room = data; load(c, st.room); c.map = false; ctx.save(); ctx.redraw("full") return true end
  end,
  draw = function(st, ctx, c)
    if c.map then drawMap(st) return end
    gfx.text(tostring(st.room), 0, K.BAR + 30, {font = "fell_title", align = "center", width = K.W})
    if st.cleared[tostring(st.room)] then gfx.text("\u{2713}", K.W // 2 + 40, K.BAR + 34, {font = "symbols"}) end
    drawRoom(c.R, c.face)
    if c.R.key then K.drawTrinket("key", 30, K.BAR + 48, 1.2) end
    gfx.text(tostring(c.R.turn), K.W - 112, K.BAR + 34, {font = "small", align = "right", width = 100})
    if c.won then K.banner("\u{2726}", OY + 3 * T, "fell_title") end
  end,
  input = function(st, ctx, c, g)
    if c.map then return end
    if c.won then c.won = nil; st.room = st.room + 1; st.best = math.max(st.best or 1, st.room); load(c, st.room); ctx.save(); ctx.redraw("full") return end
    local R = c.R
    local moves = {}
    if g.kind == "drag" then
      local dx, dy = g.x1 - g.x0, g.y1 - g.y0
      if math.abs(dx) > math.abs(dy) then moves = {{dx > 0 and 1 or -1, 0}} else moves = {{0, dy > 0 and 1 or -1}} end
    elseif g.kind == "tap" then
      local tx, ty = (g.x - OX) // T + 1, (g.y - OY) // T + 1
      if tx < 1 or ty < 1 or tx > 7 or ty > 7 then return end
      local dx, dy = tx - R.px, ty - R.py
      if dx == 0 and dy == 0 then moves = {{0, 0}}
      elseif math.abs(dx) + math.abs(dy) == 1 then moves = {{dx, dy}}
      else moves = route(R, tx, ty) or {} end
    end
    if #moves == 0 then return end
    save(c)
    for _, d in ipairs(moves) do
      if d[1] ~= 0 or d[2] ~= 0 then c.face = d[1] > 0 and "E" or d[1] < 0 and "W" or d[2] < 0 and "N" or "S" end
      local res = step(c, d[1], d[2])
      if res == "exit" then
        st.cleared[tostring(st.room)] = true; c.won = true; break
      end
      if res == "blocked" then break end
    end
    ctx.save()
    ctx.redraw("fast")
  end,
}
