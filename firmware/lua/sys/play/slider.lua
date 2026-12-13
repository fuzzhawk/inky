-- slider: the fifteen puzzle (args.size 3 or 4). Tap a tile next to the gap to slide it.
local ui = require("ui")
local R = {}
local function N(card) return (card.args and card.args.size) or 4 end
local function shuffle(st, n)
  st.t = {}; for i = 1, n * n - 1 do st.t[i] = i end; st.t[n * n] = 0
  local gap = n * n
  for _ = 1, 200 do
    local gx, gy = (gap - 1) % n, (gap - 1) // n; local opts = {}
    if gx > 0 then opts[#opts + 1] = gap - 1 end; if gx < n - 1 then opts[#opts + 1] = gap + 1 end
    if gy > 0 then opts[#opts + 1] = gap - n end; if gy < n - 1 then opts[#opts + 1] = gap + n end
    local o = opts[math.random(#opts)]; st.t[gap], st.t[o] = st.t[o], 0; gap = o
  end
  st.moves = 0
end
function R.enter(card, ctx) if not ctx.state.t then shuffle(ctx.state, N(card)) end end
local function geom(ctx, n) local b = ctx.box; local size = math.min(b.w, b.h - 140); local c = size // n; return b.x + (b.w - c * n) // 2, b.y + 50, c end
function R.draw(card, ctx)
  local st, n = ctx.state, N(card); local ox, oy, c = geom(ctx, n)
  gfx.text(card.title or "Fifteen", ctx.box.x, ctx.box.y, {font = ctx.style.heading, align = "center", width = ctx.box.w})
  local solved = true
  for i = 1, n * n do
    local v = st.t[i]; local x, y = (i - 1) % n, (i - 1) // n
    if v ~= 0 then
      gfx.rrect(ox + x * c + 3, oy + y * c + 3, c - 6, c - 6, 8, 0, false, 3)
      gfx.text(tostring(v), ox + x * c, oy + y * c + c // 2 - 18, {font = "cinzel_title", align = "center", width = c})
    end
    if v ~= (i == n * n and 0 or i) then solved = false end
  end
  ui.target(ox, oy, c * n, c * n, "grid")
  gfx.text(solved and "Solved." or (st.moves .. " moves"), ctx.box.x, oy + c * n + 20, {font = ctx.style.body, align = "center", width = ctx.box.w})
  ui.button(ctx.box.x + ctx.box.w // 2 - 80, oy + c * n + 60, 160, 48, "shuffle", "new")
end
function R.event(card, ctx, e)
  if e.type ~= "tap" then return end
  local st, n = ctx.state, N(card); local id = ui.hit(e.x, e.y)
  if id == "new" then shuffle(st, n); ctx.redraw("partial") return true end
  if id ~= "grid" then return end
  local ox, oy, c = geom(ctx, n)
  local x, y = (e.x - ox) // c, (e.y - oy) // c; local i = y * n + x + 1
  for _, d in ipairs({-1, 1, -n, n}) do
    local j = i + d
    if j >= 1 and j <= n * n and st.t[j] == 0 and (math.abs(d) == n or (j - 1) // n == y) then
      st.t[j], st.t[i] = st.t[i], 0; st.moves = st.moves + 1; ctx.redraw("fast") return true
    end
  end
  return true
end
return R
