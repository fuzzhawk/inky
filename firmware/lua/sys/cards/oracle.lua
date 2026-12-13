-- oracle: tap to cast. kind = "iching" (lines appear one per second), "tarot" (one card or three), "geomancy",
-- "sigil" (from card.intent), "coin", "dice". The cast is kept for the session; long-press the card to cast again.
local ui, art = require("ui"), require("art")
local O = dofile("sys/data/oracles.lua")
local R = {}

local function coins() local s = 0; for _ = 1, 3 do s = s + (math.random(2) == 1 and 3 or 2) end return s end  -- 6,7,8,9

local function drawHex(lines, x, y, w, changing)
  local lh = 22
  for i = 1, 6 do
    local v = lines[i]
    if v then
      local yy = y + (6 - i) * (lh + 12)
      local yang = (v == 7 or v == 9)
      if yang then gfx.fill(x, yy, w, lh, 0) else gfx.fill(x, yy, w * 2 // 5, lh, 0); gfx.fill(x + w - w * 2 // 5, yy, w * 2 // 5, lh, 0) end
      if changing and (v == 6 or v == 9) then gfx.circle(x + w + 22, yy + lh // 2, 7, 0, false, 2) end
    end
  end
end

local function tarotCard(i, x, y, w, h, reversed)
  local t = O.tarot[i]
  gfx.rrect(x, y, w, h, 12, 0, false, 3); gfx.rect(x + 8, y + 8, w - 16, h - 16, 0, 1)
  gfx.text(O.roman[i], x, y + 16, {font = "cinzel", align = "center", width = w})
  art.draw(t[4], x + 20, y + 52, w - 40, h - 130, {seed = t[1], phase = 0.3})
  if reversed then gfx.invert(x + 20, y + 52, w - 40, h - 130) end
  gfx.text(t[1], x + 6, y + h - 66, {font = w > 200 and "cinzel" or "small", align = "center", width = w - 12, lines = 2})
end

local function geoFigure(rows, x, y, size)
  for i, n in ipairs(rows) do
    local yy = y + (i - 1) * size * 2
    if n == 1 then gfx.circle(x, yy, size // 2, 0, true)
    else gfx.circle(x - size, yy, size // 2, 0, true); gfx.circle(x + size, yy, size // 2, 0, true) end
  end
end

local function sigilFrom(intent)
  -- the classic method: drop vowels and repeated letters, keep the rest in order
  local seen, out = {}, {}
  for ch in intent:upper():gmatch("%a") do
    if not ch:match("[AEIOU]") and not seen[ch] then seen[ch] = true; out[#out + 1] = ch end
  end
  return table.concat(out)
end
local function drawSigil(letters, cx, cy, R)
  -- letters placed on a 26-point wheel; the sigil is the path through them
  local pts = {}
  for ch in letters:gmatch(".") do
    local k = ch:byte() - 65; local a = k / 26 * 2 * math.pi - math.pi / 2
    local rr = R * (0.45 + 0.5 * ((k * 7) % 5) / 4)
    pts[#pts + 1] = {cx + math.floor(math.cos(a) * rr), cy + math.floor(math.sin(a) * rr)}
  end
  gfx.circle(cx, cy, R + 14, 0, false, 2)
  if #pts == 0 then return end
  for i = 1, #pts - 1 do gfx.line(pts[i][1], pts[i][2], pts[i + 1][1], pts[i + 1][2], 0, 4) end
  gfx.circle(pts[1][1], pts[1][2], 9, 0, false, 3)
  local p = pts[#pts]; gfx.line(p[1] - 12, p[2] - 12, p[1] + 12, p[2] + 12, 0, 3)
end

function R.enter(card, ctx)
  ctx.state.cast = ctx.state.cast or nil
end
local function cast(card, ctx)
  local k, st = card.kind or "iching", ctx.state
  st.time = sys.time()
  if k == "iching" then st.lines = {}; st.casting = true; ctx.schedule(300)
  elseif k == "tarot" then
    local n = card.spread == 3 and 3 or 1; local pool = {}
    for i = 1, 22 do pool[i] = i end
    st.cards = {}
    for i = 1, n do local j = math.random(#pool); st.cards[i] = {pool[j], math.random(4) == 1}; table.remove(pool, j) end
  elseif k == "geomancy" then st.fig = math.random(16)
  elseif k == "coin" then st.coin = math.random(2)
  elseif k == "dice" then st.dice = {math.random(6), math.random(6)}
  elseif k == "sigil" then st.sigil = sigilFrom(card.intent or "I will sleep deeply") end
  st.cast = true
  ctx.redraw("partial")
end

function R.tick(card, ctx)
  local st = ctx.state
  if st.casting then
    st.lines[#st.lines + 1] = coins()
    if #st.lines >= 6 then st.casting = false; ctx.redraw("partial") return nil end
    ctx.redraw("fast")
    return 1000
  end
end

function R.draw(card, ctx)
  local b, sty, st = ctx.box, ctx.style, ctx.state
  local k = card.kind or "iching"
  local y = b.y
  local _, th = gfx.text(card.title or ({iching = "I Ching", tarot = "Tarot", geomancy = "Geomancy", sigil = "Sigil", coin = "Coin", dice = "Dice"})[k] or "Oracle",
                         b.x, y, {font = sty.heading, align = "center", width = b.w})
  y = y + th + 6
  if card.prompt then local _, ph = gfx.text(card.prompt, b.x + 20, y, {font = sty.italic, align = "center", width = b.w - 40}); y = y + ph + 10 end
  ui.divider(y + 6, sty.mark, b.x + 40, b.w - 80); y = y + 30
  if not st.cast then
    local cy = y + (b.y + b.h - y) // 2
    gfx.circle(b.x + b.w // 2, cy - 40, 70, 0, false, 2); gfx.circle(b.x + b.w // 2, cy - 40, 58, 0, false, 1)
    gfx.text(sty.mark, b.x, cy - 62, {font = "symbols_lg", align = "center", width = b.w})
    gfx.text(card.ask or "Hold the question in mind, then tap.", b.x + 20, cy + 60, {font = sty.body, align = "center", width = b.w - 40})
    ui.target(b.x, y, b.w, b.y + b.h - y, "cast")
    return
  end
  if k == "iching" then
    drawHex(st.lines, b.x + b.w // 2 - 90, y + 10, 180, true)
    local yy = y + 6 * 34 + 30
    if #st.lines == 6 then
      local prim = {}; local rel = {}; local moving = false
      for i, v in ipairs(st.lines) do prim[i] = (v == 7 or v == 9) and 1 or 0; rel[i] = (v == 6 and 1) or (v == 9 and 0) or prim[i]; if v == 6 or v == 9 then moving = true end end
      local n, name, img = O.iching.hexagram(prim)
      local _, h1 = gfx.text(n .. ". " .. name, b.x, yy, {font = sty.heading, align = "center", width = b.w}); yy = yy + h1 + 4
      local _, h2 = gfx.text(img, b.x, yy, {font = sty.italic, align = "center", width = b.w}); yy = yy + h2 + 14
      if moving then
        local n2, name2 = O.iching.hexagram(rel)
        gfx.text("Moving lines (circled) turn it into", b.x, yy, {font = "small", align = "center", width = b.w}); yy = yy + 24
        gfx.text(n2 .. ". " .. name2, b.x, yy, {font = sty.body, align = "center", width = b.w})
      else gfx.text("No moving lines.", b.x, yy, {font = "small", align = "center", width = b.w}) end
    else
      gfx.text("casting line " .. (#st.lines + 1) .. " of 6\u{2026}", b.x, yy, {font = sty.italic, align = "center", width = b.w})
    end
  elseif k == "tarot" then
    local n = #st.cards
    if n == 1 then
      local c = st.cards[1]; local w, h = 260, 400
      tarotCard(c[1], b.x + (b.w - w) // 2, y + 6, w, h, c[2])
      local t = O.tarot[c[1]]
      gfx.text((c[2] and "reversed: " .. t[3]) or t[2], b.x + 10, y + h + 22, {font = sty.italic, align = "center", width = b.w - 20})
    else
      local w = (b.w - 24) // 3; local h = math.floor(w * 1.6)
      for i, c in ipairs(st.cards) do
        local x = b.x + (i - 1) * (w + 12)
        tarotCard(c[1], x, y + 6, w, h, c[2])
        gfx.text(({"past", "present", "future"})[i], x, y + h + 14, {font = "small", align = "center", width = w})
        local t = O.tarot[c[1]]
        gfx.text(c[2] and t[3] or t[2], x, y + h + 38, {font = "small", align = "center", width = w, lines = 4})
      end
    end
  elseif k == "geomancy" then
    local f = O.geomancy[st.fig]
    geoFigure(f[3], b.x + b.w // 2, y + 40, 22)
    gfx.text(f[1], b.x, y + 220, {font = sty.heading, align = "center", width = b.w})
    gfx.text(f[2], b.x + 20, y + 270, {font = sty.italic, align = "center", width = b.w - 40})
  elseif k == "sigil" then
    -- fit the wheel, the intent and the kept letters above the footer line
    local avail = (b.y + b.h - 30) - y
    local R = math.max(60, math.min(150, (avail - 120) // 2))
    local cy = y + 10 + R
    drawSigil(st.sigil, b.x + b.w // 2, cy, R)
    local _, th = gfx.text("\u{201C}" .. (card.intent or "") .. "\u{201D}", b.x + 20, cy + R + 16, {font = sty.italic, align = "center", width = b.w - 40, lines = 2})
    gfx.text("letters kept: " .. st.sigil, b.x, cy + R + 22 + (th or 30), {font = "small", align = "center", width = b.w})
  elseif k == "coin" then
    gfx.circle(b.x + b.w // 2, y + 150, 110, 0, st.coin == 1, 4)
    gfx.text(st.coin == 1 and "SUN" or "MOON", b.x, y + 136, {font = "cinzel", align = "center", width = b.w, color = st.coin == 1 and 255 or 0})
  elseif k == "dice" then
    for i, v in ipairs(st.dice) do
      local x = b.x + b.w // 2 - 150 + (i - 1) * 170
      gfx.rrect(x, y + 60, 130, 130, 18, 0, false, 4)
      gfx.text(string.char(0xE2, 0x9A, 0x80 + v - 1), x, y + 75, {font = "symbols_lg", align = "center", width = 130})
    end
  end
  gfx.text("long-press to cast again", b.x, b.y + b.h - 22, {font = "small", align = "center", width = b.w})
end

function R.event(card, ctx, e)
  if e.type == "tap" and not ctx.state.cast and ui.hit(e.x, e.y) == "cast" then cast(card, ctx) return true end
  if e.type == "longpress" then ctx.state.cast = nil; ctx.state.casting = false; ctx.redraw("partial") return true end
end
return R
