-- breath: a slow breathing pacer for winding down. A circle grows for 4 s (in), holds, shrinks for 6 s (out).
-- One frame a second suits e-paper; args.minutes stops it (default 3) and dims the light at the end.
local ui = require("ui")
local R = {}
local CYCLE = {{"breathe in", 4, 1}, {"hold", 2, 0}, {"breathe out", 6, -1}, {"rest", 1, 0}}
function R.enter(card, ctx) local st = ctx.state; st.t = 0; st.running = false end
function R.tick(card, ctx)
  local st = ctx.state
  if not st.running then return nil end
  st.t = st.t + 1
  if st.t >= ((card.args and card.args.minutes) or 3) * 60 then
    st.running = false; st.done = true
    if card.args and card.args.dim then local l = sys.light(); sys.light(math.max(0, l - 20)) end
    ctx.redraw("full") return nil
  end
  ctx.redraw("fast")
  return 1000
end
local function phase(t)
  local total = 0; for _, c in ipairs(CYCLE) do total = total + c[2] end
  local p = t % total
  for _, c in ipairs(CYCLE) do if p < c[2] then return c, p end p = p - c[2] end
end
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.state
  local cx, cy = b.x + b.w // 2, b.y + b.h // 2 - 30
  if st.done then
    gfx.text("Goodnight.", b.x, cy - 20, {font = ctx.style.title, align = "center", width = b.w}) return
  end
  if not st.running then
    gfx.circle(cx, cy, 120, 0, false, 2)
    gfx.text("Tap to begin. Follow the circle: in as it grows, out as it shrinks.", b.x + 30, cy + 160, {font = ctx.style.body, align = "center", width = b.w - 60})
    ui.target(b.x, b.y, b.w, b.h, "start")
    return
  end
  local c, p = phase(st.t)
  local f = 0
  if c[3] == 1 then f = (p + 1) / c[2] elseif c[3] == -1 then f = 1 - (p + 1) / c[2] elseif c[1] == "hold" then f = 1 end
  local r = 40 + math.floor(130 * f)
  gfx.circle(cx, cy, 175, 170, false, 1)
  gfx.circle(cx, cy, r, 0, false, 4)
  gfx.text(c[1], b.x, cy + 200, {font = ctx.style.italic, align = "center", width = b.w})
  local left = ((card.args and card.args.minutes) or 3) * 60 - st.t
  gfx.text(string.format("%d:%02d", left // 60, left % 60), b.x, b.y + b.h - 30, {font = "small", align = "center", width = b.w})
end
function R.event(card, ctx, e)
  if e.type == "tap" and ui.hit(e.x, e.y) == "start" then ctx.state.running = true; ctx.schedule(0); ctx.redraw("partial") return true end
end
return R
