-- automaton: an elementary cellular automaton (rule 30, 90, 110, ...) drawn a few rows per second until the
-- card is full; tap to try the next rule. An animation test that only ever adds ink.
local ui = require("ui")
local R = {}
local RULES = {30, 90, 110, 150, 73, 45, 105, 18}
local CS = 4
function R.enter(card, ctx)
  local st = ctx.state
  st.rule = st.rule or (card.args and card.args.rule) or 30
  if not st.rows then R.reset(ctx) end
end
function R.reset(ctx)
  local st, b = ctx.state, ctx.box
  local cols = b.w // CS
  local row = {}; for i = 1, cols do row[i] = false end
  row[cols // 2] = true
  st.rows = {row}; st.cols = cols
end
function R.tick(card, ctx)
  local st, b = ctx.state, ctx.box
  local maxRows = (b.h - 60) // CS
  if #st.rows >= maxRows then return nil end
  for _ = 1, 6 do
    if #st.rows >= maxRows then break end
    local prev, nxt = st.rows[#st.rows], {}
    for i = 1, st.cols do
      local l, c, r = prev[(i - 2) % st.cols + 1] and 4 or 0, prev[i] and 2 or 0, prev[i % st.cols + 1] and 1 or 0
      nxt[i] = (st.rule >> (l + c + r)) & 1 == 1
    end
    st.rows[#st.rows + 1] = nxt
  end
  ctx.redraw("fast")
  return 700
end
function R.draw(card, ctx)
  local st, b = ctx.state, ctx.box
  gfx.text("Rule " .. st.rule, b.x, b.y, {font = ctx.style.heading})
  gfx.text("tap for the next rule", b.x + b.w, b.y + 8, {font = "small", align = "right", width = 0})
  for y, row in ipairs(st.rows) do
    for x = 1, st.cols do if row[x] then gfx.fill(b.x + (x - 1) * CS, b.y + 50 + (y - 1) * CS, CS, CS, 0) end end
  end
  ui.target(b.x, b.y, b.w, b.h, "next")
end
function R.event(card, ctx, e)
  if e.type == "tap" and ui.hit(e.x, e.y) == "next" and e.x > ctx.box.x + 60 and e.x < ctx.box.x + ctx.box.w - 60 then
    local st = ctx.state; local k = 1
    for i, r in ipairs(RULES) do if r == st.rule then k = i end end
    st.rule = RULES[k % #RULES + 1]; R.reset(ctx); ctx.schedule(0); ctx.redraw("partial")
    return true
  end
end
return R
