-- text: title, optional image, body (paragraphs; "> " quote, "# " heading, "---" rule), source. Pages itself.
local ui = require("ui")
local R = {}
local function imgH(card, ctx) if not card.image then return 0 end return card.image_h or math.floor(ctx.box.h * 0.38) end
function R.layout(card, ctx)
  local blocks = {}
  if card.kicker then blocks[#blocks + 1] = {kind = "p", text = card.kicker:upper(), font = "small"} end
  local ih = imgH(card, ctx)
  if ih > 0 then blocks[#blocks + 1] = {kind = "gap", size = ih + 14} end
  if card.title then blocks[#blocks + 1] = {kind = "h", text = card.title} end
  for _, b in ipairs(ui.paragraphs(card.body or card.text)) do blocks[#blocks + 1] = b end
  if card.by then blocks[#blocks + 1] = {kind = "attr", text = card.by} end
  if card.source then blocks[#blocks + 1] = {kind = "gap", size = 6}; blocks[#blocks + 1] = {kind = "p", text = "Source: " .. card.source, font = "small"} end
  ctx.cache.pages = ui.flow(blocks, ctx.style, ctx.box)
  return #ctx.cache.pages
end
function R.draw(card, ctx, page)
  if not ctx.cache.pages then R.layout(card, ctx) end
  local ops = ctx.cache.pages[page] or {}
  if page == 1 and card.image then
    local b = ctx.box; local ih = imgH(card, ctx)
    local y0 = b.y + (card.kicker and ui.lineh("small") + 10 or 0)
    gfx.image(ctx.path(card.image), b.x, y0, {w = b.w, h = ih, fit = card.fit or "contain"})
  end
  ui.drawFlow(ops, ctx.style)
end
function R.refresh(card) return card.gray and "gray" or nil end
return R
