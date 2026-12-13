-- poem: title, author, text with its line breaks kept (blank line = new stanza). Pages by stanza.
local ui = require("ui")
local R = {}
function R.layout(card, ctx)
  local blocks = {}
  if card.title then blocks[#blocks + 1] = {kind = "h", text = card.title, align = card.center and "center" or "left"} end
  if card.author then blocks[#blocks + 1] = {kind = "p", text = card.author, font = ctx.style.italic}; blocks[#blocks + 1] = {kind = "gap", size = 10} end
  for st in ((card.text or card.body or "") .. "\n\n"):gmatch("(.-)\n%s*\n") do
    st = st:gsub("^\n+", "")
    if st ~= "" then blocks[#blocks + 1] = {kind = "verse", text = st} end
  end
  if card.source then blocks[#blocks + 1] = {kind = "p", text = card.source, font = "small"} end
  ctx.cache.pages = ui.flow(blocks, ctx.style, ctx.box)
  return #ctx.cache.pages
end
function R.draw(card, ctx, page)
  if not ctx.cache.pages then R.layout(card, ctx) end
  ui.drawFlow(ctx.cache.pages[page] or {}, ctx.style)
end
return R
