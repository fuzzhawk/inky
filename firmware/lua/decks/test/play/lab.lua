-- lab: measure the panel. Tap a mode to run it and see how long the refresh took.
local ui = require("ui")
local R = {}
local MODES = {"full", "partial", "fast", "gray"}
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.state
  gfx.text("Refresh lab", b.x, b.y, {font = ctx.style.heading})
  gfx.text("Tap a mode. The screen redraws with it and the time is recorded. Gray falls back to partial if it is turned off in Settings.", b.x, b.y + 44, {font = "small", width = b.w})
  local y = b.y + 110
  for i, m in ipairs(MODES) do
    ui.button(b.x, y, 150, 54, m, "mode", {data = m, selected = st.last == m})
    local r = st[m]
    gfx.text(r and string.format("%d ms  (n=%d, best %d)", r.last, r.n, r.best) or "not run", b.x + 170, y + 16, {font = "ui"})
    y = y + 66
  end
  -- a pattern that shows ghosting and the gray levels
  y = y + 10
  for i = 0, 7 do gfx.fill(b.x + i * b.w // 8, y, b.w // 8, 40, i * 36) end
  gfx.pattern(b.x, y + 50, b.w // 2, 60, st.flip and 12 or 4, "cross")
  gfx.pattern(b.x + b.w // 2, y + 50, b.w // 2, 60, st.flip and 4 or 12, "dots")
  local s = screen.stats()
  gfx.text(string.format("since boot: %d full, %d partial, %d fast, %d gray", s.full, s.partial, s.fast, s.gray), b.x, y + 130, {font = "small", width = b.w})
end
function R.event(card, ctx, e)
  if e.type ~= "tap" then return end
  local id, m = ui.hit(e.x, e.y)
  if id ~= "mode" then return end
  local st = ctx.state
  st.flip = not st.flip; st.last = m
  -- draw now and time this exact refresh (the viewer would otherwise choose the mode)
  gfx.clear(); ui.reset()
  ctx.redraw(m)
  st.pending = m
  ctx.schedule(10)
  return true
end
function R.tick(card, ctx)
  local st = ctx.state
  if st.pending then
    local s = screen.stats(); local m = st.pending; st.pending = nil
    local r = st[m] or {n = 0, best = 1e9}
    r.n = r.n + 1; r.last = s.last_ms; r.best = math.min(r.best, s.last_ms); st[m] = r
    log.info("lab: " .. m .. " refresh took " .. s.last_ms .. " ms")
    ctx.redraw("partial")
  end
end
return R
