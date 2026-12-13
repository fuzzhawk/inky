-- nim: rows of stones. On your turn, tap a stone to take it and every stone to its right in that row.
-- Whoever takes the last stone loses (the misère rule, as in Last Year at Marienbad, 1961).
-- args.rows = "1,3,5,7" (default), args.last = "wins" for the normal rule.
local ui = require("ui")
local R = {}
local function rows(card)
  local t = {}
  for n in tostring((card.args and card.args.rows) or "1,3,5,7"):gmatch("%d+") do t[#t + 1] = math.min(9, tonumber(n)) end
  return t
end
local function misere(card) return not (card.args and card.args.last == "wins") end
local function newGame(st, card) st.p = rows(card); st.turn = "you"; st.msg = nil; st.last = nil end
local function total(p) local s = 0; for _, v in ipairs(p) do s = s + v end return s end
-- the winning move by the nim-sum, with the misère adjustment at the end; nil if there is none
local function best(p, mis)
  local x, big = 0, 0
  for _, v in ipairs(p) do x = x ~ v; if v > 1 then big = big + 1 end end
  if mis and big <= 1 then
    -- endgame: leave an odd number of single stones
    local ones = 0; for _, v in ipairs(p) do if v == 1 then ones = ones + 1 end end
    for i, v in ipairs(p) do
      if v > 1 then return i, (ones % 2 == 1) and v or v - 1 end
    end
    for i, v in ipairs(p) do if v == 1 and ones % 2 == 0 then return i, 1 end end
    return nil
  end
  if x == 0 then return nil end
  for i, v in ipairs(p) do
    local t = v ~ x
    if t < v then return i, v - t end
  end
end
local function machine(st, card)
  local p = st.p
  local i, k = best(p, misere(card))
  if not i or math.random(100) <= ((card.args and tonumber(card.args.slip)) or 0) then   -- no winning move: take one stone at random
    local opts = {}; for j, v in ipairs(p) do if v > 0 then opts[#opts + 1] = j end end
    i = opts[math.random(#opts)]; k = 1
  end
  p[i] = p[i] - k; st.last = {i, k}
end
local function over(st, card, who)
  if total(st.p) == 0 then
    local mis = misere(card)
    local winner = (mis and (who == "you" and "me" or "you")) or who
    st.turn = "over"; st.msg = winner == "you" and "You win." or "I win."
    log.info("nim: " .. st.msg)
    return true
  end
end
function R.enter(card, ctx) if not ctx.state.p then newGame(ctx.state, card) end end
local function geom(ctx, n)
  local b = ctx.box; local rh = math.min(70, (b.h - 200) // n)
  return b.x, b.y + 60, rh, (b.w - 20) // 9
end
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.state
  gfx.text(card.title or "Nim", b.x, b.y, {font = ctx.style.heading, align = "center", width = b.w})
  local x0, y0, rh, sw = geom(ctx, #st.p)
  for r, n in ipairs(st.p) do
    local y = y0 + (r - 1) * rh
    for k = 1, n do gfx.circle(x0 + 10 + (k - 1) * sw + sw // 2, y + rh // 2, math.min(sw, rh) // 2 - 6, 0, true) end
    if st.last and st.last[1] == r then
      for k = n + 1, n + st.last[2] do gfx.circle(x0 + 10 + (k - 1) * sw + sw // 2, y + rh // 2, math.min(sw, rh) // 2 - 6, 0, false, 1) end
    end
    gfx.line(x0, y + rh - 2, x0 + b.w, y + rh - 2, 200)
  end
  ui.target(x0, y0, b.w, rh * #st.p, "rows")
  local y = y0 + rh * #st.p + 18
  local msg = st.msg or (st.turn == "me" and "My turn…" or (st.last and ("I took " .. st.last[2] .. " from row " .. st.last[1] .. ". Your turn.") or "Your turn. Tap a stone."))
  gfx.text(msg, b.x, y, {font = ctx.style.body, width = b.w})
  gfx.text(misere(card) and "Whoever takes the last stone loses." or "Whoever takes the last stone wins.", b.x, y + 34, {font = "small", width = b.w})
  ui.button(b.x + b.w // 2 - 90, y + 70, 180, 48, "new game", "new")
end
function R.event(card, ctx, e)
  if e.type ~= "tap" then return end
  local st = ctx.state; local id = ui.hit(e.x, e.y)
  if id == "new" then newGame(st, card); ctx.redraw("partial") return true end
  if id ~= "rows" or st.turn ~= "you" then return end
  local x0, y0, rh, sw = geom(ctx, #st.p)
  local r = (e.y - y0) // rh + 1; local k = (e.x - x0 - 10) // sw + 1
  if r < 1 or r > #st.p or k < 1 or k > st.p[r] then return true end
  st.last = nil
  st.p[r] = k - 1
  if not over(st, card, "you") then st.turn = "me"; ctx.schedule(1200) end
  ctx.redraw("fast")
  return true
end
function R.tick(card, ctx)
  local st = ctx.state
  if st.turn ~= "me" then return nil end
  machine(st, card)
  if not over(st, card, "me") then st.turn = "you" end
  ctx.redraw(st.turn == "over" and "partial" or "fast")
  return nil
end
R._best = best
return R
