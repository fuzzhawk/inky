-- choice: text, then options that jump elsewhere in the deck: options = { {label=, go="groupid" | "groupid:3" | "+1" | "end"} }
local ui = require("ui")
local R = {}
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.style
  local y = b.y + 10
  if card.title then local _, h = gfx.text(card.title, b.x, y, {font = st.heading, width = b.w}); y = y + h + 14 end
  local opts = card.options or {}
  local room = b.y + b.h - #opts * 70 - y - 10
  local _, h = gfx.text(card.body or "", b.x, y, {font = st.body, width = b.w, lines = math.max(1, room // ui.lineh(st.body))})
  y = b.y + b.h - #opts * 70
  for i, o in ipairs(opts) do ui.button(b.x + 10, y, b.w - 20, 58, o.label or ("Option " .. i), "opt", {data = i, font = st.body}); y = y + 70 end
end
function R.event(card, ctx, e)
  if e.type ~= "tap" then return end
  local id, i = ui.hit(e.x, e.y)
  if id == "opt" then
    local o = card.options[i]
    ctx.state.chose = i
    ctx.jump(o.go or "+1")
    return true
  end
end
return R
