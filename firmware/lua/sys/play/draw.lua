-- draw: shuffle the card's item: lines and deal one, face down, then turned over. Tap the card to turn it,
-- tap again to draw another. card.prompt shows above; card.label names what is drawn ("a paradigm", "a rite");
-- card.back picks the art on the card's back.
-- An item may carry a heading: "Heading | text".
local ui, art = require("ui"), require("art")
local R = {}
local function items(card) return card.items or {"(no items)"} end
local function split(s)
  s = tostring(s)
  local h, t = s:match("^(.-)%s*|%s*(.+)$")
  if h then return h, t end
  return nil, s
end
function R.enter(card, ctx)
  local st = ctx.state
  st.order = st.order or {}
  if #st.order == 0 then
    local n = #items(card); for i = 1, n do st.order[i] = i end
    for i = n, 2, -1 do local j = math.random(i); st.order[i], st.order[j] = st.order[j], st.order[i] end
  end
  st.face = st.face or "down"
end
function R.refresh(card, ctx) return "full" end
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.state
  local y = b.y
  if card.title then local _, h = gfx.text(card.title, b.x, y, {font = ctx.style.heading, align = "center", width = b.w}); y = y + h + 8 end
  if card.prompt then local _, h = gfx.text(card.prompt, b.x + 10, y, {font = ctx.style.italic, align = "center", width = b.w - 20}); y = y + h + 14 end
  local cw, ch = math.min(b.w - 60, 340), math.min(b.y + b.h - y - 70, 460)
  local cx = b.x + (b.w - cw) // 2
  gfx.rrect(cx, y, cw, ch, 14, 0, false, 3)
  gfx.rrect(cx + 8, y + 8, cw - 16, ch - 16, 10, 0, false, 1)
  if st.face == "down" then
    art.draw(card.back or "sigil", cx + 40, y + (ch - (cw - 80)) // 2, cw - 80, cw - 80, {seed = (card.title or "") .. (st.n or 0)})
  else
    local h, t = split(items(card)[st.order[1]])
    local ty = y + 30
    if h then local _, hh = gfx.text(h, cx + 24, ty, {font = ctx.style.heading, align = "center", width = cw - 48}); ty = ty + hh + 10
      ui.divider(ty + 4, ctx.style.mark, cx + 60, cw - 120); ty = ty + 28 end
    gfx.text(t, cx + 24, ty, {font = ctx.style.body, align = "center", width = cw - 48, lines = (y + ch - ty - 20) // ui.lineh(ctx.style.body)})
  end
  ui.target(cx, y, cw, ch, "card")
  local ly = y + ch + 16
  local label = card.label or (card.args and card.args.label) or "a card"
  gfx.text(st.face == "down" and ("Tap to turn over " .. label .. ".") or ("Tap to draw again \u{2022} " .. (#st.order - 1) .. " left in the deck"), b.x, ly, {font = "small", align = "center", width = b.w})
end
function R.event(card, ctx, e)
  if e.type ~= "tap" or ui.hit(e.x, e.y) ~= "card" then return end
  local st = ctx.state
  if st.face == "down" then st.face = "up"
  else
    table.remove(st.order, 1)
    if #st.order == 0 then st.order = nil; R.enter(card, ctx) end
    st.face = "down"; st.n = (st.n or 0) + 1
  end
  ctx.redraw("partial")
  return true
end
return R
