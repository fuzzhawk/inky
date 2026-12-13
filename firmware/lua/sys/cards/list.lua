-- list: a title and items (numbered = true for 1. 2. 3.), with an optional intro. Pages itself.
local ui = require("ui")
local R = {}
function R.layout(card, ctx)
  local blocks = {}
  if card.title then blocks[#blocks + 1] = {kind = "h", text = card.title} end
  if card.intro then blocks[#blocks + 1] = {kind = "p", text = card.intro, font = ctx.style.italic} end
  for i, it in ipairs(card.items or {}) do
    local mark = card.numbered and (i .. ". ") or (ctx.style.mark .. "  ")
    blocks[#blocks + 1] = {kind = "p", text = mark .. tostring(it)}
  end
  ctx.cache.pages = ui.flow(blocks, ctx.style, ctx.box)
  return #ctx.cache.pages
end
function R.draw(card, ctx, page)
  if not ctx.cache.pages then R.layout(card, ctx) end
  ui.drawFlow(ctx.cache.pages[page] or {}, ctx.style)
end
return R
