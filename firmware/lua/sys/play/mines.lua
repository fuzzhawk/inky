-- mines: Minesweeper. Tap to dig, long-press to plant a flag. (args.mines, default 18)
local ui = require("ui")
local R = {}
local C = 42
local function dims(ctx) return ctx.box.w // C, (ctx.box.h - 70) // C end
local function newGame(card, ctx)
  local st = ctx.state; local cols, rows = dims(ctx)
  st.cols, st.rows, st.mine, st.open, st.flag = cols, rows, {}, {}, {}
  st.mines = (card.args and card.args.mines) or 18; st.over = nil; st.started = false
end
local function idx(st, x, y) return y * st.cols + x + 1 end
local function around(st, x, y, f)
  for dy = -1, 1 do for dx = -1, 1 do
    local xx, yy = x + dx, y + dy
    if (dx ~= 0 or dy ~= 0) and xx >= 0 and yy >= 0 and xx < st.cols and yy < st.rows then f(xx, yy) end
  end end
end
local function count(st, x, y) local n = 0; around(st, x, y, function(a, b) if st.mine[idx(st, a, b)] then n = n + 1 end end) return n end
local function plant(st, sx, sy)
  local placed = 0
  while placed < st.mines do
    local x, y = math.random(st.cols) - 1, math.random(st.rows) - 1
    if not st.mine[idx(st, x, y)] and (math.abs(x - sx) > 1 or math.abs(y - sy) > 1) then st.mine[idx(st, x, y)] = true; placed = placed + 1 end
  end
  st.started = true
end
local function dig(st, x, y)
  local stack = {{x, y}}
  while #stack > 0 do
    local p = table.remove(stack); local i = idx(st, p[1], p[2])
    if not st.open[i] and not st.flag[i] then
      st.open[i] = true
      if count(st, p[1], p[2]) == 0 and not st.mine[i] then around(st, p[1], p[2], function(a, b) stack[#stack + 1] = {a, b} end) end
    end
  end
end
function R.enter(card, ctx) if not ctx.state.cols then newGame(card, ctx) end end
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.state
  local ox = b.x + (b.w - st.cols * C) // 2
  for y = 0, st.rows - 1 do for x = 0, st.cols - 1 do
    local i = idx(st, x, y); local px, py = ox + x * C, b.y + y * C
    if st.open[i] then
      gfx.rect(px, py, C, C, 170, 1)
      if st.mine[i] then gfx.circle(px + C // 2, py + C // 2, C // 4, 0, true)
      else local n = count(st, x, y); if n > 0 then gfx.text(tostring(n), px, py + 8, {font = "ui_bold", align = "center", width = C}) end end
    else
      gfx.fill(px + 2, py + 2, C - 4, C - 4, 85)
      if st.flag[i] then gfx.poly({px + 14, py + 8, px + 32, py + 15, px + 14, py + 22}, 255, true); gfx.line(px + 14, py + 8, px + 14, py + 34, 255, 2) end
      if st.over == "lost" and st.mine[i] then gfx.circle(px + C // 2, py + C // 2, C // 4, 255, true) end
    end
  end end
  ui.target(ox, b.y, st.cols * C, st.rows * C, "grid")
  local yy = b.y + st.rows * C + 14
  local flags = 0; for _ in pairs(st.flag) do flags = flags + 1 end
  local msg = st.over == "won" and "Cleared." or st.over == "lost" and "Boom." or (st.mines - flags) .. " mines left"
  gfx.text(msg, b.x, yy + 12, {font = ctx.style.body})
  ui.button(b.x + b.w - 160, yy, 160, 48, "new game", "new")
end
function R.event(card, ctx, e)
  local st = ctx.state
  if e.type == "tap" and ui.hit(e.x, e.y) == "new" then newGame(card, ctx); ctx.redraw("partial") return true end
  if (e.type == "tap" or e.type == "longpress") and ui.hit(e.x, e.y) == "grid" and not st.over then
    local ox = ctx.box.x + (ctx.box.w - st.cols * C) // 2
    local x, y = (e.x - ox) // C, (e.y - ctx.box.y) // C
    local i = idx(st, x, y)
    if e.type == "longpress" then if not st.open[i] then st.flag[i] = (not st.flag[i]) or nil end
    else
      if not st.started then plant(st, x, y) end
      if st.mine[i] and not st.flag[i] then st.over = "lost"; st.open[i] = true else dig(st, x, y) end
      local closed = 0; for k = 1, st.cols * st.rows do if not st.open[k] then closed = closed + 1 end end
      if not st.over and closed == st.mines then st.over = "won" end
    end
    ctx.redraw(st.over and "partial" or "fast")
    return true
  end
end
return R
