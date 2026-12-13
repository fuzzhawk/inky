-- lightsout: tap a cell to flip it and its four neighbours. Clear the board. (args.size, default 5)
local ui = require("ui")
local R = {}
local function N(card) return (card.args and card.args.size) or 5 end
local function flip(st, n, x, y)
  for _, d in ipairs({{0, 0}, {1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
    local xx, yy = x + d[1], y + d[2]
    if xx >= 0 and yy >= 0 and xx < n and yy < n then st.b[yy * n + xx + 1] = not st.b[yy * n + xx + 1] end
  end
end
local function newGame(st, n)
  st.b = {}; for i = 1, n * n do st.b[i] = false end
  for _ = 1, n * 3 do flip(st, n, math.random(n) - 1, math.random(n) - 1) end   -- always solvable: built from moves
  st.moves = 0; st.won = false
end
function R.enter(card, ctx) if not ctx.state.b then newGame(ctx.state, N(card)) end end
function R.draw(card, ctx)
  local b, st, n = ctx.box, ctx.state, N(card)
  gfx.text(card.title or "Lights Out", b.x, b.y, {font = ctx.style.heading, align = "center", width = b.w})
  local size = math.min(b.w, b.h - 150); local c = size // n; local ox = b.x + (b.w - c * n) // 2; local oy = b.y + 60
  for y = 0, n - 1 do for x = 0, n - 1 do
    local on = st.b[y * n + x + 1]
    gfx.rrect(ox + x * c + 4, oy + y * c + 4, c - 8, c - 8, 10, 0, on)
    if not on then gfx.rrect(ox + x * c + 4, oy + y * c + 4, c - 8, c - 8, 10, 0, false, 2) end
  end end
  ui.target(ox, oy, c * n, c * n, "grid")
  local yy = oy + c * n + 16
  gfx.text(st.won and ("Dark at last, in " .. st.moves .. " moves.") or (st.moves == 1 and "1 move" or st.moves .. " moves"), b.x, yy, {font = ctx.style.body, align = "center", width = b.w})
  ui.button(b.x + b.w // 2 - 90, yy + 40, 180, 48, "new board", "new")
end
function R.event(card, ctx, e)
  if e.type ~= "tap" then return end
  local b, st, n = ctx.box, ctx.state, N(card)
  local id = ui.hit(e.x, e.y)
  if id == "new" then newGame(st, n); ctx.redraw("partial") return true end
  if id == "grid" and not st.won then
    local size = math.min(b.w, b.h - 150); local c = size // n; local ox = b.x + (b.w - c * n) // 2; local oy = b.y + 60
    flip(st, n, (e.x - ox) // c, (e.y - oy) // c); st.moves = st.moves + 1
    local any = false; for _, v in ipairs(st.b) do if v then any = true end end
    st.won = not any
    ctx.redraw(st.won and "partial" or "fast")
    return true
  end
end
return R
