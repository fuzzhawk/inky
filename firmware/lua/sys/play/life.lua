-- life: Conway's Game of Life at the panel's pace (one generation a second). Tap cells to toggle them,
-- tap the bar to play/pause or reseed. A test of repeated fast refreshes.
local ui = require("ui")
local R = {}
local CW = 12
local function dims(ctx) local b = ctx.box; return (b.w - 4) // CW, (b.h - 70) // CW end
local function seed(st, cols, rows)
  st.g = {}; st.gen = 0
  for i = 1, cols * rows do st.g[i] = math.random(100) < 28 end
end
function R.enter(card, ctx)
  local st = ctx.state; local cols, rows = dims(ctx)
  if not st.g or #st.g ~= cols * rows then seed(st, cols, rows) end
  st.playing = st.playing ~= false
end
local function stepLife(st, cols, rows)
  local g, n = st.g, {}
  for y = 0, rows - 1 do
    for x = 0, cols - 1 do
      local c = 0
      for dy = -1, 1 do for dx = -1, 1 do
        if dx ~= 0 or dy ~= 0 then
          local xx, yy = (x + dx) % cols, (y + dy) % rows
          if g[yy * cols + xx + 1] then c = c + 1 end
        end
      end end
      local alive = g[y * cols + x + 1]
      n[y * cols + x + 1] = (c == 3) or (alive and c == 2)
    end
  end
  st.g = n; st.gen = st.gen + 1
end
function R.tick(card, ctx)
  local st = ctx.state
  if not st.playing then return nil end
  local cols, rows = dims(ctx)
  stepLife(st, cols, rows); ctx.redraw("fast")
  return card.interval or 1000
end
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.state; local cols, rows = dims(ctx)
  local ox = b.x + (b.w - cols * CW) // 2
  local alive = 0
  for y = 0, rows - 1 do for x = 0, cols - 1 do
    if st.g[y * cols + x + 1] then gfx.fill(ox + x * CW + 1, b.y + y * CW + 1, CW - 2, CW - 2, 0); alive = alive + 1 end
  end end
  gfx.rect(ox - 2, b.y - 2, cols * CW + 4, rows * CW + 4, 0, 1)
  local y = b.y + rows * CW + 12
  ui.button(b.x, y, 140, 48, st.playing and "pause" or "play", "play")
  ui.button(b.x + 150, y, 140, 48, "reseed", "seed")
  gfx.text("gen " .. st.gen .. "\n" .. alive .. " alive", b.x + b.w, y, {font = "small", align = "right", width = 0})
  ui.target(ox, b.y, cols * CW, rows * CW, "cell")
end
function R.event(card, ctx, e)
  if e.type ~= "tap" then return end
  local st = ctx.state; local id = ui.hit(e.x, e.y); local cols, rows = dims(ctx)
  if id == "play" then st.playing = not st.playing; ctx.schedule(0); ctx.redraw("partial") return true
  elseif id == "seed" then seed(st, cols, rows); ctx.redraw("partial") return true
  elseif id == "cell" then
    local b = ctx.box; local ox = b.x + (b.w - cols * CW) // 2
    local x, y = (e.x - ox) // CW, (e.y - b.y) // CW
    if x >= 0 and x < cols and y >= 0 and y < rows then local i = y * cols + x + 1; st.g[i] = not st.g[i]; ctx.redraw("fast") end
    return true
  end
end
return R
