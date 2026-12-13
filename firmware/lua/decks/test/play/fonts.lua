-- fonts: a specimen of every built-in font
local R = {}
local LIST = {"ui", "ui_bold", "small", "title", "mono", "body", "body_i", "body_b", "body_lg", "garamond_title", "fell", "fell_i", "fell_sc",
  "fell_title", "fraktur", "fraktur_title", "type", "type_lg", "term", "term_lg", "cinzel", "cinzel_title"}
function R.layout(card, ctx)
  local pages, y, cur = {}, 0, {}
  for _, f in ipairs(LIST) do
    local h = (gfx.font(f) or 20) + 18
    if y + h > ctx.box.h and #cur > 0 then pages[#pages + 1] = cur; cur = {}; y = 0 end
    cur[#cur + 1] = f; y = y + h
  end
  pages[#pages + 1] = cur
  ctx.cache.pages = pages
  return #pages
end
function R.draw(card, ctx, page)
  if not ctx.cache.pages then R.layout(card, ctx) end
  local b, y = ctx.box, ctx.box.y
  for _, f in ipairs(ctx.cache.pages[page] or {}) do
    gfx.text(f, b.x + b.w, y, {font = "small", align = "right", width = 0})
    gfx.text("Quoth the Raven \u{2014} 1845", b.x, y, {font = f, width = b.w - 110, lines = 1})
    y = y + (gfx.font(f) or 20) + 18
  end
end
return R
