-- Sandglass: a falling-sand box. Drag to draw the chosen material; the world settles a few steps each second.
-- Sand piles, water spreads, salt dissolves in water, seeds sprout where water reaches them and plants climb.
-- Flip turns the world upside down (hourglass); undo takes back the last stroke. Gardens keep growing while away.
local K = dofile("decks/arcade/play/core.lua")
local CELL = 4
local EMPTY, SAND, WATER, STONE, SEED, SALT, PLANT = 0, 1, 2, 3, 4, 5, 6
local TRAY = 74
local GW = K.W // CELL
local GH = (K.H - K.BAR - TRAY) // CELL
local N = GW * GH
local MATS = {
  {id = SAND, name = "sand"}, {id = WATER, name = "water"}, {id = STONE, name = "stone"},
  {id = SEED, name = "seed"}, {id = SALT, name = "salt"}, {id = EMPTY, name = "erase"},
}
local TOP = K.BAR

local function idx(x, y) return y * GW + x + 1 end

local function newWorld(c)
  local g = {}
  for i = 1, N do g[i] = EMPTY end
  -- a starting scene: a stone bowl, some sand above it
  for x = 20, GW - 21 do g[idx(x, GH - 6)] = STONE end
  for y = GH - 30, GH - 6 do g[idx(20, y)] = STONE; g[idx(GW - 21, y)] = STONE end
  for y = 8, 22 do for x = GW // 2 - 10, GW // 2 + 10 do if (x + y) % 3 ~= 0 then g[idx(x, y)] = SAND end end end
  c.g = g
end

local function save(c, st)
  K.saveBlob("sandglass.bin", K.pack(c.g, N)); st.saved = sys.time()
end

-- one simulation step; returns how many cells moved
local function step(c, rnd)
  local g = c.g
  local moved = 0
  c.flipdir = not c.flipdir
  for y = GH - 1, 0, -1 do
    local row = y * GW
    local x0, x1, dx = 0, GW - 1, 1
    if c.flipdir then x0, x1, dx = GW - 1, 0, -1 end
    for x = x0, x1, dx do
      local i = row + x + 1
      local v = g[i]
      if v == SAND or v == SEED or v == SALT then
        if y < GH - 1 then
          local b = i + GW
          local bv = g[b]
          if bv == EMPTY or bv == WATER then
            -- fall up to three cells at once through empty space
            local t, k = b, 1
            while k < 3 and y + k < GH - 1 and g[t + GW] == EMPTY and bv == EMPTY do t = t + GW; k = k + 1 end
            g[i], g[t] = g[t], v; moved = moved + 1
          else
            local s = (rnd() < 0.5) and -1 or 1
            local done = false
            for _ = 1, 2 do
              local nx = x + s
              if nx >= 0 and nx < GW then
                local d = b + s
                local dv = g[d]
                if (dv == EMPTY or dv == WATER) and g[i + s] ~= STONE then g[i], g[d] = dv, v; moved = moved + 1; done = true; break end
              end
              s = -s
            end
            if not done and v == SEED then
              -- a seed resting next to water sprouts
              local wet = (x > 0 and g[i - 1] == WATER) or (x < GW - 1 and g[i + 1] == WATER) or (y > 0 and g[i - GW] == WATER) or g[b] == WATER
              if wet then g[i] = PLANT; moved = moved + 1 end
            end
          end
        end
        if v == SALT and g[i] == SALT then
          if (x > 0 and g[i - 1] == WATER) or (x < GW - 1 and g[i + 1] == WATER) or (y < GH - 1 and g[i + GW] == WATER) then
            if rnd() < 0.2 then g[i] = EMPTY; moved = moved + 1 end
          end
        end
      elseif v == WATER then
        if y < GH - 1 and g[i + GW] == EMPTY then
          local t, k = i + GW, 1
          while k < 3 and y + k < GH - 1 and g[t + GW] == EMPTY do t = t + GW; k = k + 1 end
          g[i], g[t] = EMPTY, WATER; moved = moved + 1
        else
          local s = (rnd() < 0.5) and -1 or 1
          local went = false
          if y < GH - 1 then
            for _ = 1, 2 do
              local nx = x + s
              if nx >= 0 and nx < GW and g[i + GW + s] == EMPTY then g[i], g[i + GW + s] = EMPTY, WATER; moved = moved + 1; went = true; break end
              s = -s
            end
          end
          if not went then
            for _ = 1, 2 do
              local nx = x + s
              if nx >= 0 and nx < GW and g[i + s] == EMPTY then
                local nx2 = nx + s
                if nx2 >= 0 and nx2 < GW and g[i + 2 * s] == EMPTY and rnd() < 0.5 then g[i], g[i + 2 * s] = EMPTY, WATER
                else g[i], g[i + s] = EMPTY, WATER end
                moved = moved + 1; break
              end
              s = -s
            end
          end
        end
      elseif v == PLANT then
        -- a plant drinks a neighbouring drop and grows a cell up (or aside)
        if rnd() < 0.25 then
          local w
          if x > 0 and g[i - 1] == WATER then w = i - 1 elseif x < GW - 1 and g[i + 1] == WATER then w = i + 1
          elseif y < GH - 1 and g[i + GW] == WATER then w = i + GW elseif y > 0 and g[i - GW] == WATER then w = i - GW end
          if w and y > 0 then
            local up = i - GW + ((rnd() < 0.3) and ((rnd() < 0.5) and -1 or 1) or 0)
            if up > 0 and g[up] == EMPTY then g[up] = PLANT; g[w] = EMPTY; moved = moved + 1 end
          end
        end
      end
    end
  end
  return moved
end

-- growth only, for time spent away: plants drink what water is left and climb
local function grow(c, steps, rnd)
  for _ = 1, steps do if step(c, rnd) == 0 then break end end
end

local function paint(c, st, path)
  local g = c.g
  local m = st.mat or SAND
  local r = (m == STONE or m == EMPTY) and 2 or 3
  local pts = K.resample(path, 3)
  for p = 1, #pts, 2 do
    local cx, cy = math.floor(pts[p] / CELL), math.floor((pts[p + 1] - TOP) / CELL)
    for yy = cy - r, cy + r do for xx = cx - r, cx + r do
      if xx >= 0 and xx < GW and yy >= 0 and yy < GH and (xx - cx) ^ 2 + (yy - cy) ^ 2 <= r * r then
        local i = idx(xx, yy)
        if m == EMPTY or m == STONE then g[i] = m
        elseif g[i] == EMPTY and (m ~= SEED or (xx + yy) % 3 == 0) and (m == WATER or (xx * 7 + yy * 3) % 2 == 0) then g[i] = m end
      end
    end end
  end
end

local function drawWorld(c)
  local g = c.g
  for y = 0, GH - 1 do
    local row = y * GW
    local py = TOP + y * CELL
    local x = 0
    while x < GW do
      local v = g[row + x + 1]
      if v == EMPTY then x = x + 1
      else
        local x2 = x
        while x2 + 1 < GW and g[row + x2 + 2] == v do x2 = x2 + 1 end
        local px, w = x * CELL, (x2 - x + 1) * CELL
        if v == STONE then gfx.fill(px, py, w, CELL, 0)
        elseif v == SAND then gfx.pattern(px, py, w, CELL, 12, "dots")
        elseif v == WATER then gfx.fill(px, py + 1, w, 1, 0); gfx.fill(px, py + 3, w, 1, 0)   -- horizontal ripples
        elseif v == SALT then gfx.pattern(px, py, w, CELL, 7, "cross")
        elseif v == SEED then for k = x, x2 do gfx.fill(k * CELL + 1, py + 1, 2, 2, 0) end
        elseif v == PLANT then gfx.pattern(px, py, w, CELL, 12, "hatch")
        end
        x = x2 + 1
      end
    end
  end
end

local function matIcon(m, cx, cy, col)
  if m == SAND then for k = 0, 5 do gfx.fill(cx - 9 + (k % 3) * 8, cy - 6 + (k // 3) * 8, 3, 3, col) end
  elseif m == WATER then for k = 0, 2 do gfx.line(cx - 12, cy - 6 + k * 6, cx + 12, cy - 6 + k * 6, col, 2) end
  elseif m == STONE then gfx.fill(cx - 11, cy - 9, 22, 18, col)
  elseif m == SEED then gfx.ellipse(cx, cy, 5, 8, col, true); gfx.line(cx, cy - 8, cx + 5, cy - 13, col, 2)
  elseif m == SALT then for k = 0, 3 do gfx.rect(cx - 10 + (k % 2) * 12, cy - 9 + (k // 2) * 10, 7, 7, col, 1) end
  else gfx.line(cx - 9, cy - 9, cx + 9, cy + 9, col, 3); gfx.line(cx + 9, cy - 9, cx - 9, cy + 9, col, 3) end
end

return K.game{
  title = "Sandglass",
  enter = function(st, ctx, c)
    if not c.g then
      c.g = K.unpack(K.loadBlob("sandglass.bin"), N)
      if not c.g then newWorld(c) end
      c.rnd = K.rng(sys.time())
      -- time away: a few growth steps per hour, at most 60
      if st.saved then
        local hours = (sys.time() - st.saved) / 3600
        if hours > 0.2 then grow(c, math.min(60, math.floor(hours * 8)), c.rnd) end
      end
    end
    st.mat = st.mat or SAND
    c.running = true
    ctx.schedule(0)
  end,
  leave = function(st, ctx, c) if c.g then save(c, st) end end,
  icons = function(st, c)
    return {
      {id = "undo", glyph = "\u{21BA}"},
      {id = "flip", glyph = "\u{29D7}", draw = function(x, y, col)
        gfx.poly({x - 9, y - 12, x + 9, y - 12, x - 9, y + 12, x + 9, y + 12}, col, false)
      end},
      {id = "clear", glyph = "\u{2717}"},
    }
  end,
  draw = function(st, ctx, c)
    drawWorld(c)
    -- material tray
    local ty = K.H - TRAY
    gfx.line(0, ty, K.W, ty, 0)
    local w = K.W // #MATS
    for i, m in ipairs(MATS) do
      local x = (i - 1) * w
      local on = m.id == st.mat
      if on then gfx.fill(x + 4, ty + 6, w - 8, TRAY - 12, 0) else gfx.rect(x + 4, ty + 6, w - 8, TRAY - 12, 0, 1) end
      matIcon(m.id, x + w // 2, ty + TRAY // 2, on and 255 or 0)
      require("ui").target(x, ty, w, TRAY, "mat", m.id)
    end
  end,
  onIcon = function(st, ctx, c, id, data)
    if id == "mat" then st.mat = data; ctx.redraw("fast") return true end
    if id == "undo" then
      if c.undo then c.g = K.unpack(c.undo, N); c.undo = nil; c.running = true; ctx.schedule(0); ctx.redraw("partial") end
      return true
    end
    if id == "flip" then
      c.undo = K.pack(c.g, N)
      local g, f = c.g, {}
      for y = 0, GH - 1 do for x = 0, GW - 1 do f[idx(x, GH - 1 - y)] = g[idx(x, y)] end end
      c.g = f; c.running = true; ctx.schedule(0); ctx.redraw("partial") return true
    end
    if id == "clear" then
      c.undo = K.pack(c.g, N)
      for i = 1, N do c.g[i] = EMPTY end
      ctx.redraw("full") return true
    end
  end,
  input = function(st, ctx, c, g)
    if g.kind == "drag" or g.kind == "tap" then
      local path = g.kind == "drag" and g.path or {g.x, g.y, g.x + 1, g.y}
      if (path[2] or 0) >= K.H - TRAY then return end
      c.undo = K.pack(c.g, N)
      paint(c, st, path)
      c.running = true; ctx.schedule(0); ctx.redraw("fast")
    end
  end,
  tick = function(st, ctx, c)
    if not c.running then return nil end
    local moved = 0
    for _ = 1, 4 do moved = moved + step(c, c.rnd) end
    ctx.redraw("fast")
    c.since = (c.since or 0) + 1
    if c.since % 30 == 0 then save(c, st) end
    if moved == 0 then c.running = false; save(c, st); return nil end
    return 1000
  end,
}
