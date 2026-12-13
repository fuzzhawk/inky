-- reveal: a question or riddle; tap to reveal the answer (and tap again to hide it)
local ui = require("ui")
local R = {}
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.style
  local y = b.y + 20
  if card.title then local _, h = gfx.text(card.title, b.x, y, {font = st.heading, width = b.w}); y = y + h + 16 end
  local _, qh = gfx.text(card.question or card.body or "", b.x, y, {font = st.body, width = b.w}); y = y + qh + 30
  local boxY, boxH = y, b.y + b.h - y - 10
  if ctx.state.shown then
    gfx.rect(b.x, boxY, b.w, boxH, 0, 2)
    gfx.text(card.answer or "", b.x + 16, boxY + 16, {font = st.body, width = b.w - 32, lines = math.max(1, (boxH - 32) // ui.lineh(st.body))})
  else
    gfx.pattern(b.x, boxY, b.w, boxH, 3, "dots")
    gfx.rrect(b.x + b.w // 2 - 120, boxY + boxH // 2 - 30, 240, 60, 12, 255, true)
    gfx.rrect(b.x + b.w // 2 - 120, boxY + boxH // 2 - 30, 240, 60, 12, 0, false, 2)
    gfx.text(card.prompt or "tap to reveal", b.x, boxY + boxH // 2 - 12, {font = st.italic, align = "center", width = b.w})
  end
  ui.target(b.x, boxY, b.w, boxH, "reveal")
end
function R.event(card, ctx, e)
  if e.type == "tap" and require("ui").hit(e.x, e.y) == "reveal" then ctx.state.shown = not ctx.state.shown; ctx.redraw("partial") return true end
end
return R
