-- quote: a single quotation, set large and centred, with attribution
local ui = require("ui")
local R = {}
local SIZES = {body = "body_lg", fell = "fell", type = "type_lg", term = "term_lg", ui = "ui"}
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.style
  local font = card.font or (st.body == "body" and "body_lg") or SIZES[st.body] or st.italic
  local text = "\u{201C}" .. (card.text or card.body or "") .. "\u{201D}"
  local _, th = gfx.measure(text, {font = font, width = b.w - 40, align = "center"})
  local by = card.by and ("\u{2014} " .. card.by .. (card.source and (", " .. card.source) or "")) or nil
  local ah = 0
  if by then ah = select(2, gfx.measure(by, {font = st.italic, width = b.w - 60})) end
  local total = th + (by and ah + 40 or 0) + 80
  local y = b.y + math.max(0, (b.h - total) // 2)
  ui.divider(y + 10, st.mark, b.x + 40, b.w - 80)
  y = y + 50
  gfx.text(text, b.x + 20, y, {font = font, width = b.w - 40, align = "center"})
  y = y + th + 30
  if by then gfx.text(by, b.x + 30, y, {font = st.italic, width = b.w - 60, align = "right"}) end
  if card.note then gfx.text(card.note, b.x, b.y + b.h - 50, {font = "small", width = b.w, align = "center"}) end
end
return R
