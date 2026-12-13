-- codebreaker: find a hidden combination of planetary signs. After each try, ● = right sign in the right
-- place, ○ = right sign in the wrong place. (args.len 3..5 default 4, args.signs 4..7 default 6, args.tries default 8)
local ui = require("ui")
local R = {}
local SIGNS = {"\u{2609}", "\u{263D}", "\u{263F}", "\u{2640}", "\u{2642}", "\u{2643}", "\u{2644}"}   -- ☉ ☽ ☿ ♀ ♂ ♃ ♄
local NAMES = {"Sun", "Moon", "Mercury", "Venus", "Mars", "Jupiter", "Saturn"}
local function cfg(card)
  local a = card.args or {}
  local len = math.max(3, math.min(5, tonumber(a.len) or 4))
  local ns = math.max(4, math.min(7, tonumber(a.signs) or 6))
  return len, ns, tonumber(a.tries) or 8
end
local function newGame(st, card)
  local len, ns = cfg(card)
  st.secret = {}; for i = 1, len do st.secret[i] = math.random(ns) end
  st.rows = {}; st.cur = {}; st.done = nil
end
local function score(secret, guess)
  local exact, near, cs, cg = 0, 0, {}, {}
  for i = 1, #secret do
    if guess[i] == secret[i] then exact = exact + 1 else cs[secret[i]] = (cs[secret[i]] or 0) + 1; cg[guess[i]] = (cg[guess[i]] or 0) + 1 end
  end
  for k, v in pairs(cg) do near = near + math.min(v, cs[k] or 0) end
  return exact, near
end
function R.enter(card, ctx) if not ctx.state.secret then newGame(ctx.state, card) end end
local ROWH = 44
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.state
  local len, ns, tries = cfg(card)
  gfx.text(card.title or "The Lock", b.x, b.y, {font = ctx.style.heading, align = "center", width = b.w})
  local cw = 44; local gx = b.x + 40; local y = b.y + 50
  for r = 1, tries do
    local row = st.rows[r]
    gfx.text(tostring(r), b.x, y + 10, {font = "small", width = 30})
    for i = 1, len do
      local x = gx + (i - 1) * cw
      gfx.rect(x, y, cw - 6, ROWH - 6, 0, 1)
      local s = row and row.g[i] or (r == #st.rows + 1 and st.cur[i])
      if s then gfx.text(SIGNS[s], x, y + 4, {font = "symbols", align = "center", width = cw - 6}) end
    end
    if row then
      local px = gx + len * cw + 14
      for k = 1, row.e do gfx.circle(px + (k - 1) * 18, y + ROWH // 2 - 3, 6, 0, true) end
      for k = 1, row.n do gfx.circle(px + (row.e + k - 1) * 18, y + ROWH // 2 - 3, 6, 0, false, 2) end
    end
    y = y + ROWH
  end
  y = y + 6
  if st.done then
    local msg = st.done == "won" and ("Opened in " .. #st.rows .. (#st.rows == 1 and " try." or " tries.")) or "The lock holds. It was:"
    gfx.text(msg, b.x, y, {font = ctx.style.body, width = b.w})
    if st.done == "lost" then
      for i = 1, len do gfx.text(SIGNS[st.secret[i]], b.x + 230 + (i - 1) * 36, y - 6, {font = "symbols", width = 36, align = "center"}) end
    end
    ui.button(b.x + b.w // 2 - 90, y + 44, 180, 48, "new lock", "new")
    return
  end
  local bw = (b.w - (ns - 1) * 6) // ns
  for i = 1, ns do
    local x = b.x + (i - 1) * (bw + 6)
    gfx.rrect(x, y, bw, 52, 8, 0, false, 2)
    gfx.text(SIGNS[i], x, y + 8, {font = "symbols", align = "center", width = bw})
    ui.target(x, y, bw, 52, "s" .. i)
  end
  y = y + 62
  ui.button(b.x, y, 140, 46, "erase", "back")
  ui.button(b.x + b.w - 140, y, 140, 46, #st.cur == len and "try" or (len - #st.cur) .. " more", "try")
end
function R.event(card, ctx, e)
  if e.type ~= "tap" then return end
  local st = ctx.state; local len, _, tries = cfg(card)
  local id = ui.hit(e.x, e.y)
  if not id then return end
  if id == "new" then newGame(st, card); ctx.redraw("partial") return true end
  if st.done then return end
  local s = id:match("^s(%d)$")
  if s and #st.cur < len then st.cur[#st.cur + 1] = tonumber(s); ctx.redraw("fast") return true end
  if id == "back" and #st.cur > 0 then st.cur[#st.cur] = nil; ctx.redraw("fast") return true end
  if id == "try" and #st.cur == len then
    local ex, nr = score(st.secret, st.cur)
    st.rows[#st.rows + 1] = {g = st.cur, e = ex, n = nr}; st.cur = {}
    if ex == len then st.done = "won"; log.info("lock opened in " .. #st.rows)
    elseif #st.rows >= tries then st.done = "lost" end
    ctx.redraw(st.done and "partial" or "fast")
    return true
  end
end
R._score, R._names = score, NAMES
return R
