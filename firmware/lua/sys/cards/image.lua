-- image: a picture with an optional caption. bleed = true fills the screen (no header/footer);
-- gray = true shows it with the 4-level gray refresh.
local ui = require("ui")
local R = {}
function R.chromeFor(card) return not card.bleed end
function R.refresh(card) return card.gray and "gray" or nil end
function R.draw(card, ctx)
  local b = ctx.box
  local capH = 0
  if card.caption then _, capH = gfx.measure(card.caption, {font = ctx.style.caption, width = b.w - 20}); capH = capH + 20 end
  if card.title then gfx.text(card.title, b.x, b.y, {font = ctx.style.heading, width = b.w, lines = 2}); local _, th = gfx.measure(card.title, {font = ctx.style.heading, width = b.w, lines = 2}); b = {x = b.x, y = b.y + th + 12, w = b.w, h = b.h - th - 12} end
  local ih = b.h - capH
  local w, h, x, y = b.w, 0, b.x, b.y
  -- the picture may be missing (a download failed when the deck was built): show the caption alone
  if card.image then
    w, h, x, y = gfx.image(ctx.path(card.image), b.x, b.y, {w = b.w, h = ih, fit = card.fit or (card.bleed and "cover" or "contain")})
    if card.frame ~= false and not card.bleed then gfx.rect(x - 1, y - 1, w + 2, h + 2, 0, 1) end
  end
  if card.caption then
    local cy = card.bleed and (ui.H - capH - 10) or (y + h + 12)
    if card.bleed then gfx.fill(0, cy - 10, ui.W, capH + 20, 255) end
    gfx.text(card.caption, b.x + 10, cy, {font = ctx.style.caption, width = b.w - 20, align = "center"})
  end
end
return R
