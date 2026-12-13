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
  local pages = ui.flow(blocks, ctx.style, ctx.box)
  -- don't leave the source credit alone on a final page: tuck it under the last stanza if it nearly fits
  local last, prev = pages[#pages], pages[#pages - 1]
  if prev and #prev > 0 and #last > 0 and #last <= 2 then
    local only = true
    for _, op in ipairs(last) do if op.font ~= "small" then only = false end end
    local bottom = 0
    for _, op in ipairs(prev) do if op.y and op.y > bottom then bottom = op.y; end end
    local base = bottom + ui.lineh(ctx.style.body) + 2
    local need = (last[#last].y - last[1].y) + ui.lineh("small")
    if only and base + need <= ctx.box.y + ctx.box.h + 20 then
      local y0 = last[1].y
      for _, op in ipairs(last) do op.y = base + (op.y - y0); prev[#prev + 1] = op end
      pages[#pages] = nil
    end
  end
  ctx.cache.pages = pages
  return #pages
end
function R.draw(card, ctx, page)
  if not ctx.cache.pages then R.layout(card, ctx) end
  ui.drawFlow(ctx.cache.pages[page] or {}, ctx.style)
end
return R
