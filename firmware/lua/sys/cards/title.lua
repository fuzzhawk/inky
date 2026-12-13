-- title: an opening card for a group. kicker (small caps line), title, subtitle, and art or an image.
local ui, art = require("ui"), require("art")
local R = {}
function R.refresh(card) return card.gray and "gray" or "full" end
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.style
  local y = b.y + 20
  if card.kicker then gfx.text(card.kicker:upper(), b.x, y, {font = "small", align = "center", width = b.w}); y = y + 34 end
  local ah = math.floor(b.h * 0.42)
  if card.image then
    gfx.image(ctx.path(card.image), b.x + 20, y, {w = b.w - 40, h = ah, fit = card.fit or "contain"})
  else
    local a = type(card.art) == "table" and card.art or {kind = card.art or "sigil"}
    local o = {}
    for k, v in pairs(a) do if k ~= "kind" then o[k] = v end end
    o.seed = o.seed or card.seed or card.title or ctx.card.id
    o.phase = o.phase or card.phase
    art.draw(a.kind or "sigil", b.x + (b.w - ah) // 2, y, ah, ah, o)
  end
  y = y + ah + 26
  local _, th = gfx.text(card.title or "", b.x, y, {font = card.font or st.title, align = "center", width = b.w})
  y = y + th + 12
  ui.divider(y + 8, st.mark, b.x + 60, b.w - 120); y = y + 36
  if card.subtitle then local _, sh = gfx.text(card.subtitle, b.x + 20, y, {font = st.italic, align = "center", width = b.w - 40}); y = y + sh + 12 end
  if card.body then gfx.text(card.body, b.x + 20, y, {font = st.body, align = "center", width = b.w - 40, lines = math.max(1, (b.y + b.h - y) // ui.lineh(st.body))}) end
end
return R
