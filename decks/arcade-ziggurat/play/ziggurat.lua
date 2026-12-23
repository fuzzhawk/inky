-- Ziggurat: Inanna goes down through seven gates. At each gate the keeper takes one of her seven ornaments (drag
-- one onto him). In the room beyond each gate something waits that only one ornament can wake, and what it gives
-- decides how the descent ends. The next room is carved on each gate's lintel. Nothing is wrong, only different;
-- and there is always the way back up.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local ORN = {"crown", "beads", "strands", "pectoral", "ring", "rod", "robe"}
local FEAT = {
  well = {needs = "beads", gives = "water"}, jar = {needs = "ring", gives = "food"}, clay = {needs = "rod", gives = "clay"},
  lion = {needs = "pectoral", gives = "seal"}, marsh = {needs = "robe", gives = "reed"}, galla = {needs = "crown", gives = "oath"},
  sister = {needs = "strands", gives = "sister"},
}
local FEATS = {"well", "jar", "clay", "lion", "marsh", "galla", "sister"}
local ENDINGS = {"unbound", "rising", "mourners", "pact", "sister", "flute", "hook"}
local TOP, FLOOR = K.BAR + 70, 560
local KEEPX = 400
local TRAY = 660

local function wedge(x, y, s, r)
  -- a cuneiform-ish mark
  local k = r(4)
  if k == 1 then gfx.poly({x, y, x + 6 * s, y, x + 3 * s, y + 4 * s}, 0, true); gfx.line(x + 3 * s, y + 3 * s, x + 3 * s, y + 10 * s, 0, 1)
  elseif k == 2 then gfx.poly({x, y, x, y + 6 * s, x + 4 * s, y + 3 * s}, 0, true); gfx.line(x + 3 * s, y + 3 * s, x + 11 * s, y + 3 * s, 0, 1)
  elseif k == 3 then gfx.poly({x, y, x + 5 * s, y + 1 * s, x + 2 * s, y + 5 * s}, 0, true); gfx.line(x + 3 * s, y + 3 * s, x + 9 * s, y + 9 * s, 0, 1)
  else gfx.poly({x, y + 2 * s, x + 5 * s, y, x + 5 * s, y + 5 * s}, 0, true) end
end

local function wedges(x, y, w, seed)
  local r = K.rng(seed)
  local cx = x
  while cx < x + w - 12 do wedge(cx, y + r(0, 4), 1, r); cx = cx + r(10, 16) end
end

local function orn(name, x, y, s, col)
  s = s or 1; col = col or 0
  local X, Y = function(v) return math.floor(x + v * s) end, function(v) return math.floor(y + v * s) end
  if name == "crown" then gfx.poly({X(-16), Y(10), X(-16), Y(-6), X(-8), Y(2), X(0), Y(-12), X(8), Y(2), X(16), Y(-6), X(16), Y(10)}, col, true)
  elseif name == "beads" then for k = 0, 6 do local a = math.pi * (0.1 + k / 7.5); gfx.circle(X(math.cos(a) * 14), Y(-6 + math.sin(a) * 14), math.floor(3 * s), col, true) end
  elseif name == "strands" then for j = 0, 1 do for k = 0, 8 do local a = math.pi * (0.05 + k / 9); gfx.circle(X(math.cos(a) * (10 + j * 6)), Y(-8 + math.sin(a) * (10 + j * 6)), math.max(1, math.floor(2 * s)), col, true) end end
  elseif name == "pectoral" then gfx.poly({X(-14), Y(-8), X(14), Y(-8), X(8), Y(10), X(-8), Y(10)}, col, true); gfx.circle(X(0), Y(0), math.floor(4 * s), 255, true)
  elseif name == "ring" then gfx.circle(X(0), Y(0), math.floor(11 * s), col, false, math.max(2, math.floor(4 * s)))
  elseif name == "rod" then gfx.line(X(-14), Y(12), X(14), Y(-12), col, math.max(2, math.floor(3 * s))); gfx.circle(X(-14), Y(-4), math.floor(6 * s), col, false, 1); gfx.line(X(-14), Y(2), X(-6), Y(6), col, 1)
  elseif name == "robe" then gfx.poly({X(-6), Y(-14), X(6), Y(-14), X(16), Y(14), X(-16), Y(14)}, col, true); for k = -12, 12, 6 do gfx.line(X(k), Y(14), X(k * 0.4), Y(-8), 255, 1) end end
end

local function find(name, x, y)
  if name == "water" then gfx.poly({x - 8, y - 12, x + 8, y - 12, x + 10, y + 8, x - 10, y + 8}, 0, false, 2); for k = 0, 2 do gfx.line(x - 6, y - 2 + k * 4, x + 6, y - 2 + k * 4, 0, 1) end
  elseif name == "food" then gfx.ellipse(x, y, 12, 7, 0, true); gfx.line(x - 6, y - 3, x - 2, y + 3, 255, 1); gfx.line(x + 2, y - 3, x + 6, y + 3, 255, 1)
  elseif name == "clay" then for k = -1, 1, 2 do gfx.circle(x + k * 7, y - 8, 3, 0, true); gfx.poly({x + k * 7 - 4, y - 4, x + k * 7 + 4, y - 4, x + k * 7 + 5, y + 10, x + k * 7 - 5, y + 10}, 0, true) end
  elseif name == "seal" then gfx.rect(x - 6, y - 12, 12, 24, 0, 2); for k = -8, 8, 4 do gfx.line(x - 4, y + k, x + 4, y + k, 0, 1) end
  elseif name == "reed" then for k = -4, 4, 4 do gfx.line(x + k, y + 12, x + k * 2, y - 12, 0, 2) end
  elseif name == "oath" then gfx.circle(x, y, 10, 0, false, 2); gfx.line(x - 7, y - 7, x + 7, y + 7, 0, 2); gfx.line(x + 7, y - 7, x - 7, y + 7, 0, 2)
  elseif name == "sister" then gfx.circle(x, y - 10, 4, 0, true); gfx.poly({x - 6, y - 5, x + 6, y - 5, x + 8, y + 12, x - 8, y + 12}, 0, true) end
end

-- figures in profile, as on a seal
local function figure(kind, x, y, on)
  if kind == "keeper" then
    gfx.circle(x, y - 118, 12, 0, true); gfx.poly({x - 12, y - 122, x + 4, y - 140, x + 14, y - 122}, 0, true)
    gfx.poly({x - 16, y - 104, x + 14, y - 104, x + 22, y, x - 22, y}, 0, true)
    for k = -18, 18, 6 do gfx.line(x + k, y - 4, x + k * 0.7, y - 60, 255, 1) end
    gfx.line(x - 26, y - 150, x - 26, y, 0, 4); gfx.circle(x - 26, y - 154, 6, 0, false, 2)
  elseif kind == "well" then
    gfx.ellipse(x, y - 20, 46, 16, 0, false, 3); gfx.fill(x - 46, y - 20, 92, 22, 255); gfx.rect(x - 46, y - 20, 92, 22, 0, 2)
    for k = -40, 40, 16 do gfx.line(x + k, y - 20, x + k, y + 2, 0, 1) end
    gfx.ellipse(x, y - 20, 38, 10, on and 255 or 0, true)
    if on then for k = 0, 2 do gfx.ellipse(x, y - 20, 10 + k * 10, 3 + k * 2, 0, false, 1) end end
  elseif kind == "jar" then
    gfx.poly({x - 14, y - 110, x + 14, y - 110, x + 34, y - 70, x + 26, y, x - 26, y, x - 34, y - 70}, 0, true)
    for k = 0, 3 do gfx.line(x - 28, y - 80 + k * 18, x + 28, y - 80 + k * 18, 255, 1) end
    if on then gfx.ellipse(x, y - 116, 16, 6, 255, true); gfx.ellipse(x, y - 116, 16, 6, 0, false, 2); find("food", x + 50, y - 8) else gfx.fill(x - 18, y - 122, 36, 12, 0) end
  elseif kind == "clay" then
    gfx.ellipse(x, y - 6, 60, 14, 0, true); gfx.pattern(x - 50, y - 12, 100, 10, 8, "dots")
    if on then find("clay", x - 20, y - 26); find("clay", x + 24, y - 26) else for k = -40, 40, 20 do gfx.circle(x + k, y - 18, 6, 0, true) end end
  elseif kind == "lion" then
    local h = on and 0 or 30
    gfx.ellipse(x, y - 30 - h * 0.5, 50, 22, 0, true)
    gfx.circle(x + 46, y - 50 - h, 24, 0, true)
    for a = 0, 11 do local t = a / 12 * 6.283; gfx.line(math.floor(x + 46 + math.cos(t) * 24), math.floor(y - 50 - h + math.sin(t) * 24), math.floor(x + 46 + math.cos(t) * 34), math.floor(y - 50 - h + math.sin(t) * 34), 0, 2) end
    gfx.circle(x + 54, y - 54 - h, 3, 255, true)
    if not on then for k = -1, 1, 2 do gfx.line(x + k * 30, y - 20, x + k * 34, y, 0, 6) end else gfx.line(x - 40, y - 10, x + 40, y - 10, 0, 6) end
    gfx.line(x - 50, y - 36 - h * 0.5, x - 76, y - 60 - h * 0.5, 0, 3); gfx.circle(x - 78, y - 62 - h * 0.5, 5, 0, true)
    if on then find("seal", x + 46, y - 10) end
  elseif kind == "marsh" then
    for k = -50, 50, 10 do
      local lean = on and 0 or 20
      gfx.line(x + k, y, x + k + lean, y - 90 - (k * 7 % 30), 0, 2)
      gfx.ellipse(x + k + lean, y - 94 - (k * 7 % 30), 3, 8, 0, true)
    end
    if not on then for k = 0, 3 do gfx.line(x - 90, y - 100 + k * 18, x - 40, y - 104 + k * 18, 0, 1) end end
  elseif kind == "galla" then
    local d = on and 50 or 0
    gfx.circle(x, y - 150 + d, 12, 0, true)
    gfx.poly({x - 10, y - 140 + d, x + 10, y - 140 + d, x + 16, y, x - 16, y}, 0, true)
    gfx.poly({x - 8, y - 130 + d, x - 70, y - 170 + d * 1.4, x - 40, y - 80 + d}, 0, true)
    gfx.poly({x + 8, y - 130 + d, x + 70, y - 170 + d * 1.4, x + 40, y - 80 + d}, 0, true)
    for k = 0, 4 do gfx.line(x - 60 + k * 6, y - 160 + d + k * 12, x - 30, y - 100 + d, 255, 1); gfx.line(x + 60 - k * 6, y - 160 + d + k * 12, x + 30, y - 100 + d, 255, 1) end
    gfx.circle(x + 4, y - 152 + d, 3, 255, true)
  elseif kind == "sister" then
    if on then
      gfx.circle(x, y - 120, 11, 0, true); gfx.poly({x - 14, y - 108, x + 14, y - 108, x + 22, y, x - 22, y}, 0, true)
      gfx.line(x - 14, y - 90, x - 40, y - 70, 0, 4)
    else
      gfx.circle(x + 10, y - 60, 11, 0, true); gfx.poly({x - 20, y - 50, x + 14, y - 50, x + 30, y, x - 30, y}, 0, true)
      for k = 0, 2 do gfx.fill(x + 16, y - 52 + k * 8, 2, 4, 0) end
    end
  end
end

local function register(y0, h, seed)
  -- the bands of a cylinder seal: rope border, stippled field
  gfx.line(0, y0, K.W, y0, 0, 3); gfx.line(0, y0 + h, K.W, y0 + h, 0, 3)
  for x = 0, K.W, 12 do gfx.line(x, y0 + 3, x + 8, y0 + 10, 0, 1); gfx.line(x, y0 + h - 10, x + 8, y0 + h - 3, 0, 1) end
end

local function newRun(st)
  local r = K.rng(sys.time() + (st.runs or 0) * 101)
  local order = {}
  for i, f in ipairs(FEATS) do order[i] = f end
  for i = #order, 2, -1 do local j = r(i); order[i], order[j] = order[j], order[i] end
  st.rooms = order; st.gate = 0; st.held = {}; st.found = {}; st.woke = {}; st.phase = "down"; st.x = 60; st.ending = nil; st.up = nil
  for i, o in ipairs(ORN) do st.held[i] = o end
  st.seed = r(99999)
end

local function ending(st)
  local f = st.found
  if f.oath then return "unbound" end
  if f.water and f.food then return "rising" end
  if f.clay then return "mourners" end
  if f.seal then return "pact" end
  if f.sister then return "sister" end
  if f.reed then return "flute" end
  return "hook"
end

local function throne(st)
  register(TOP, FLOOR - TOP + 20, st.seed)
  -- Ereshkigal enthroned at the right, the descent's end on the left
  local x, y = 340, FLOOR
  gfx.fill(x - 30, y - 90, 80, 90, 0); gfx.fill(x - 30, y - 120, 16, 30, 0)
  gfx.circle(x + 16, y - 150, 14, 0, true); gfx.poly({x, y - 136, x + 34, y - 136, x + 40, y - 60, x - 6, y - 60}, 0, true)
  gfx.poly({x + 2, y - 162, x + 16, y - 186, x + 30, y - 162}, 0, true)
  local e = st.ending
  local qx = 130
  if e == "hook" then
    gfx.line(qx, TOP + 20, qx, FLOOR - 220, 0, 2); gfx.circle(qx, FLOOR - 214, 8, 0, false, 2)
    K.sprite("queen", "kneel", "E", 0, qx, FLOOR - 60, 2)
    for k = 0, 2 do gfx.text("\u{263E}", 40 + k * 30, TOP + 30, {font = "symbols"}) end
  else
    K.sprite("queen", (e == "rising" or e == "unbound") and "cast" or "idle", "E", 1, qx, FLOOR, 2)
  end
  local fx = 230
  if e == "unbound" then figure("galla", fx, FLOOR, true)
  elseif e == "rising" then find("water", fx - 16, FLOOR - 20); find("food", fx + 16, FLOOR - 16); for k = 0, 7 do local a = k / 8 * 6.283; gfx.line(qx + math.floor(math.cos(a) * 50), FLOOR - 70 + math.floor(math.sin(a) * 50), qx + math.floor(math.cos(a) * 70), FLOOR - 70 + math.floor(math.sin(a) * 70), 0, 2) end
  elseif e == "mourners" then find("clay", fx, FLOOR - 14); for k = 0, 3 do gfx.fill(x + 20, y - 160 + k * 10, 2, 5, 255) end
  elseif e == "pact" then find("seal", fx, FLOOR - 14); gfx.line(qx + 30, FLOOR - 100, x - 20, FLOOR - 100, 0, 1)
  elseif e == "sister" then figure("sister", fx, FLOOR, true)
  elseif e == "flute" then find("reed", fx, FLOOR - 14); for k = 0, 3 do gfx.circle(fx + 20 + k * 14, FLOOR - 60 - k * 12, 2 + k, 0, false, 1) end end
end

return K.game{
  title = "Ziggurat",
  enter = function(st, ctx, c)
    st.endings = st.endings or {}; st.runs = st.runs or 0
    if not st.rooms then newRun(st) end
  end,
  icons = function(st, c) return {{id = "restart", glyph = "\u{21BA}"}} end,
  onIcon = function(st, ctx, c, id, data)
    if id == "restart" then st.runs = st.runs + 1; newRun(st); c.say = nil; ctx.save(); ctx.redraw("full") return true end
    if id == "climb" then
      st.up = (st.up or 0) + 1
      if st.up > 7 then st.runs = st.runs + 1; newRun(st) end
      ctx.save(); ctx.redraw("partial") return true
    end
  end,
  draw = function(st, ctx, c)
    -- the seven gates as a frieze
    for i = 1, 7 do
      local x = 22 + (i - 1) * 64
      local passed = i <= st.gate
      gfx.poly({x, K.BAR + 56, x, K.BAR + 22, x + 18, K.BAR + 10, x + 36, K.BAR + 22, x + 36, K.BAR + 56}, 0, passed)
      if not passed then gfx.rect(x + 10, K.BAR + 30, 16, 26, 0, 1) end
    end
    if st.phase == "end" then
      throne(st)
      -- what she found, and the endings seen so far
      for i, e in ipairs(ENDINGS) do
        local x = 36 + (i - 1) * 62
        gfx.rect(x - 22, 610, 44, 56, 0, st.endings[e] and 3 or 1)
        if st.endings[e] then wedges(x - 18, 624, 36, i * 7) end
        if e == st.ending then gfx.fill(x - 22, 668, 44, 4, 0) end
      end
      if st.up then
        -- the climb: a gate per tap, each giving an ornament back
        for i = 1, math.min(7, st.up) do orn(ORN[i], 40 + (i - 1) * 66, 720, 1) end
        if st.up >= 7 then K.banner("\u{2609}", 300, "fell_title") end
      end
      ui.button(140, 740, 200, 48, st.up and st.up >= 7 and "\u{21BA}" or "\u{2191}", "climb", {font = "symbols"})
      return
    end
    local feat = st.rooms[st.gate + 1]
    register(TOP, FLOOR - TOP + 20, st.seed + st.gate)
    wedges(10, TOP + 16, K.W - 20, st.seed + st.gate * 3)
    gfx.pattern(0, TOP + 40, K.W, FLOOR - TOP - 40, 1, "dots")
    gfx.fill(0, FLOOR, K.W, 20, 255); gfx.line(0, FLOOR, K.W, FLOOR, 0, 2)
    -- the gate and its keeper; the lintel shows the next room
    gfx.fill(KEEPX + 34, TOP + 40, 46, FLOOR - TOP - 40, 0)
    gfx.fill(KEEPX + 44, TOP + 120, 26, FLOOR - TOP - 120, 255)
    local nxt = st.rooms[st.gate + 2]
    if nxt then gfx.fill(KEEPX - 6, TOP + 44, 86, 64, 255); gfx.rect(KEEPX - 6, TOP + 44, 86, 64, 0, 2)
      if not c.lintel or c.lintel.f ~= nxt then
        local cv = gfx.canvas(240, 240, 255); gfx.target(cv); figure(nxt, 120, 225, false); gfx.target()
        c.lintel = {f = nxt, cv = cv}
      end
      gfx.blit(c.lintel.cv, KEEPX - 2, TOP + 48, {w = 78, h = 58, key = 255})
    end
    figure("keeper", KEEPX, FLOOR)
    -- this room's waiting thing
    local fx = 220
    figure(feat, fx, FLOOR, st.woke[feat])
    -- Inanna
    K.sprite("queen", c.walk and "walk" or "idle", "E", 0, st.x, FLOOR, 2)
    -- a cartouche: what something wants
    if c.say then
      local x, y = c.say.x, c.say.y
      gfx.rrect(x - 34, y - 34, 68, 60, 14, 255, true); gfx.rrect(x - 34, y - 34, 68, 60, 14, 0, false, 2)
      orn(c.say.o, x, y - 4, 1)
      if not c.say.have then gfx.line(x - 24, y + 18, x + 24, y - 26, 0, 2) end
    end
    -- what she found
    local fxp = 24
    for _, f in ipairs(FEATS) do local g = FEAT[f].gives; if st.found[g] then find(g, fxp, 610); fxp = fxp + 36 end end
    -- her ornaments: drag one onto the keeper
    gfx.line(0, TRAY - 14, K.W, TRAY - 14, 0, 1)
    for i, o in ipairs(ORN) do
      local x = 34 + (i - 1) * 68
      local have = false
      for _, h in ipairs(st.held) do if h == o then have = true end end
      gfx.rrect(x - 30, TRAY, 60, 70, 10, 0, false, have and 2 or 1)
      if have then if not (c.drag and c.drag.o == o) then orn(o, x, TRAY + 36, 1) end
      else gfx.pattern(x - 26, TRAY + 4, 52, 62, 3, "hatch") end
    end
    if c.drag then orn(c.drag.o, c.drag.x, c.drag.y, 1.4) end
  end,
  live = function(st, ctx, c, L)
    if st.phase ~= "down" then return end
    if not c.drag and L.y0 and L.y0 > TRAY then
      local i = math.floor((L.x0 - 4) / 68) + 1
      local o = ORN[i]
      for _, h in ipairs(st.held) do if h == o then c.drag = {o = o} end end
    end
    if c.drag then c.drag.x, c.drag.y = L.x, L.y; ctx.redraw("fast") end
  end,
  input = function(st, ctx, c, g)
    if st.phase ~= "down" then return end
    c.say = nil
    if g.kind == "drag" and c.drag then
      local o = c.drag.o; c.drag = nil
      if math.abs(g.x1 - KEEPX) < 70 and g.y1 > FLOOR - 200 and g.y1 < FLOOR + 20 then
        -- given: through the gate
        for i, h in ipairs(st.held) do if h == o then table.remove(st.held, i) end end
        st.gate = st.gate + 1; st.x = 60
        if st.gate >= 7 then
          st.phase = "end"; st.ending = ending(st); st.endings[st.ending] = true
        end
        ctx.save(); ctx.redraw("full")
      else ctx.redraw("fast") end
      return
    end
    if g.kind ~= "tap" then return end
    local feat = st.rooms[st.gate + 1]
    if g.y > FLOOR - 200 and g.y < FLOOR + 20 then
      if math.abs(g.x - 220) < 80 then
        local need = FEAT[feat].needs
        local have = false
        for _, h in ipairs(st.held) do if h == need then have = true end end
        st.x = 120
        if have and not st.woke[feat] then st.woke[feat] = true; st.found[FEAT[feat].gives] = true; ctx.save()
        elseif not st.woke[feat] then c.say = {x = 220, y = FLOOR - 230, o = need, have = false} end
      elseif math.abs(g.x - KEEPX) < 50 then
        st.x = KEEPX - 80
      else st.x = K.clamp(g.x, 40, KEEPX - 60) end
      ctx.redraw("fast")
    end
  end,
}
