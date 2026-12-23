-- Moss: draw a few lines and things grow from them: lichen, vines, mushrooms, frost. Growth carries on while inky is
-- put down, so you come back to an overgrown drawing. Seasons change how it looks. ☾ puts it on the sleep screen.
-- Growth is a seeded simulation replayed from your strokes, so the drawing can be rebuilt exactly anywhere.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local TOP = K.BAR
local TRAY = K.H - 84
local SPECIES = {"lichen", "vine", "mushroom", "frost"}
local MAXGEN = 700
local MAXAGENTS = 260

local function season()
  local days = sys.time() / 86400
  local m = math.floor((days % 365.2425) / 30.44)
  if m == 11 or m <= 1 then return "winter" elseif m <= 4 then return "spring" elseif m <= 7 then return "summer" end
  return "autumn"
end

local function spawn(S, stroke)
  local p = stroke.pts
  local gap = (stroke.sp == "mushroom") and 18 or (stroke.sp == "lichen") and 10 or 7
  for i = 1, #p, gap * 2 do
    if #S.agents >= MAXAGENTS then break end
    local x, y = p[i], p[i + 1]
    local a = (S.r() < 0.5 and -1 or 1) * math.pi / 2 + (S.r() - 0.5)
    if stroke.sp == "vine" then S.agents[#S.agents + 1] = {sp = "vine", x = x, y = y, a = a, life = 20 + S.r(30), curl = (S.r() - 0.5) * 0.5, w = 2}
    elseif stroke.sp == "mushroom" then
      if S.r() < 0.7 then S.agents[#S.agents + 1] = {sp = "mushroom", x = x, y = y, a = -math.pi / 2 + (S.r() - 0.5) * 0.5, life = 4 + S.r(12), cap = 8 + S.r(14)} end
    elseif stroke.sp == "frost" then S.agents[#S.agents + 1] = {sp = "frost", x = x, y = y, a = a, life = 6 + S.r(6), len = 10, depth = 0}
    else S.agents[#S.agents + 1] = {sp = "lichen", x = x, y = y, r = 2, life = 25 + S.r(40)} end
  end
end

-- one generation: every agent grows a little and draws as it goes
local function step(S, seas)
  local nextA = {}
  local r = S.r
  for _, a in ipairs(S.agents) do
    a.life = a.life - 1
    if a.sp == "vine" then
      a.a = a.a + a.curl + (r() - 0.5) * 0.4
      local l = 5
      local nx, ny = a.x + math.cos(a.a) * l, a.y + math.sin(a.a) * l
      if ny > TOP + 4 and ny < TRAY - 4 and nx > 2 and nx < K.W - 2 then
        gfx.line(math.floor(a.x), math.floor(a.y), math.floor(nx), math.floor(ny), 0, a.w)
        a.x, a.y = nx, ny
        if r() < 0.18 then
          local la = a.a + (r() < 0.5 and 1.2 or -1.2)
          local lx, ly = a.x + math.cos(la) * 6, a.y + math.sin(la) * 6
          if seas == "autumn" then gfx.ellipse(math.floor(lx), math.floor(ly), 4, 3, 0, false, 1); if r() < 0.3 then gfx.fill(math.floor(lx), math.floor(ly + 20 + r(40)), 2, 2, 0) end
          elseif seas == "winter" then gfx.fill(math.floor(lx), math.floor(ly), 2, 2, 0)
          else gfx.ellipse(math.floor(lx), math.floor(ly), 4, 3, 0, true); if seas == "spring" and r() < 0.15 then gfx.circle(math.floor(lx), math.floor(ly), 5, 0, false, 1) end end
        end
        if r() < 0.07 and #S.agents + #nextA < MAXAGENTS then
          nextA[#nextA + 1] = {sp = "vine", x = a.x, y = a.y, a = a.a + (r() < 0.5 and 0.9 or -0.9), life = math.floor(a.life * 0.6), curl = -a.curl, w = 1}
        end
      else a.life = 0 end
      if a.w == 2 and a.life < 10 then a.w = 1 end
    elseif a.sp == "mushroom" then
      local nx, ny = a.x + math.cos(a.a) * 3, a.y + math.sin(a.a) * 3
      if ny > TOP + 30 then gfx.line(math.floor(a.x), math.floor(a.y), math.floor(nx), math.floor(ny), 0, 2); a.x, a.y = nx, ny end
      if a.life <= 0 then
        local cx, cy, w = math.floor(a.x), math.floor(a.y), a.cap
        local xy = {}
        for k = 0, 10 do local t = math.pi + k / 10 * math.pi; xy[#xy + 1] = cx + math.cos(t) * w; xy[#xy + 1] = cy + math.sin(t) * w * 0.6 end
        if seas == "summer" or seas == "autumn" then gfx.poly(xy, 0, true); for k = 1, 3 do gfx.circle(cx - w // 2 + r(w), cy - r(math.max(1, w // 2)), 1 + r(2), 255, true) end
        else gfx.poly(xy, 255, true); gfx.poly(xy, 0, false, 1); for k = -w + 3, w - 3, 3 do gfx.line(cx + k, cy, cx + k // 2, cy - w // 3, 0, 1) end end
        gfx.line(cx - w, cy, cx + w, cy, 0, 1)
      end
    elseif a.sp == "frost" then
      local l = a.len
      local nx, ny = a.x + math.cos(a.a) * l, a.y + math.sin(a.a) * l
      if ny > TOP + 2 and ny < TRAY - 2 then gfx.line(math.floor(a.x), math.floor(a.y), math.floor(nx), math.floor(ny), 0, 1) end
      -- side needles off every segment, like fern frost on glass
      for _, s in ipairs({-1, 1}) do
        local ba = a.a + s * 1.05
        local bl = l * 0.5
        gfx.line(math.floor(nx), math.floor(ny), math.floor(nx + math.cos(ba) * bl), math.floor(ny + math.sin(ba) * bl), 0, 1)
      end
      a.x, a.y = nx, ny
      a.len = math.max(3, a.len * 0.92)
      if a.depth < 2 and r() < 0.25 and #S.agents + #nextA < MAXAGENTS then
        nextA[#nextA + 1] = {sp = "frost", x = a.x, y = a.y, a = a.a + (r() < 0.5 and 1.05 or -1.05), life = math.floor(a.life * 0.7), len = a.len * 0.8, depth = a.depth + 1}
      end
    else
      -- lichen: crusty rings of dots spreading from a point
      a.r = a.r + 0.8
      for k = 1, 4 do
        local t = r() * 6.283
        local d = a.r * (0.7 + r() * 0.4)
        local px, py = math.floor(a.x + math.cos(t) * d), math.floor(a.y + math.sin(t) * d)
        if py > TOP + 2 and py < TRAY - 2 then
          if seas == "winter" then gfx.circle(px, py, 2, 0, false, 1) else gfx.fill(px, py, 2, 2, 0) end
        end
      end
      if r() < 0.1 then gfx.circle(math.floor(a.x + (r() - 0.5) * a.r), math.floor(a.y + (r() - 0.5) * a.r), 2 + r(2), 0, false, 1) end
    end
    if a.life > 0 then nextA[#nextA + 1] = a end
  end
  S.agents = nextA
  S.gen = S.gen + 1
end

-- rebuild the drawing to generation g on the current target
local function replay(data, upto, seas)
  local S = {agents = {}, gen = 0, r = K.rng(data.seed or 1)}
  local strokes = data.strokes or {}
  local si = 1
  upto = math.min(upto, MAXGEN)
  while S.gen < upto do
    while strokes[si] and strokes[si].g0 <= S.gen do spawn(S, strokes[si]); si = si + 1 end
    step(S, seas)
    if #S.agents == 0 and not strokes[si] then break end
    if not strokes[si] and #S.agents == 0 then break end
  end
  while strokes[si] and strokes[si].g0 <= S.gen do spawn(S, strokes[si]); si = si + 1 end
  return S, si
end

local function strokesOnTop(data)
  for _, s in ipairs(data.strokes or {}) do
    local p = s.pts
    for i = 3, #p, 2 do gfx.line(p[i - 2], p[i - 1], p[i], p[i + 1], 0, 3) end
  end
end

local function speciesIcon(sp, cx, cy)
  if sp == "lichen" then for k = 0, 7 do local t = k / 8 * 6.28; gfx.fill(cx + math.floor(math.cos(t) * 12), cy + math.floor(math.sin(t) * 12), 3, 3, 0) end; gfx.circle(cx, cy, 5, 0, false, 1)
  elseif sp == "vine" then local px, py = cx - 16, cy + 10; for k = 1, 8 do local nx, ny = cx - 16 + k * 4, cy + 10 - k * 2 + math.floor(math.sin(k) * 5); gfx.line(px, py, nx, ny, 0, 2); px, py = nx, ny end; gfx.ellipse(cx + 4, cy - 6, 4, 3, 0, true)
  elseif sp == "mushroom" then gfx.line(cx, cy + 14, cx, cy - 2, 0, 3); gfx.poly({cx - 14, cy - 2, cx - 8, cy - 12, cx + 8, cy - 12, cx + 14, cy - 2}, 0, true)
  else gfx.line(cx - 14, cy + 12, cx + 12, cy - 12, 0, 1); for k = 0, 3 do local x, y = cx - 10 + k * 7, cy + 8 - k * 7; gfx.line(x, y, x - 6, y - 6, 0, 1); gfx.line(x, y, x + 6, y + 2, 0, 1) end end
end

local function build(st, c)
  sys.budget(sys.millis() + 8000)
  c.cv = c.cv or gfx.canvas(K.W, K.H, 255)
  gfx.target(c.cv); gfx.clear()
  c.S, c.si = replay(st, st.gen, season())
  st.gen = c.S.gen
  gfx.target()
end

return K.game{
  title = "Moss",
  enter = function(st, ctx, c)
    st.seed = st.seed or (sys.time() % 100000); st.strokes = st.strokes or {}; st.gen = st.gen or 0; st.sp = st.sp or "vine"
    -- growth while it was put down
    local now = sys.time()
    if st.left and #st.strokes > 0 then st.gen = math.min(MAXGEN, st.gen + math.floor((now - st.left) / 3600 * 25)) end
    st.left = now
    if not c.cv then build(st, c) end
    if not c.running then c.running = true; ctx.schedule(1000) end
  end,
  leave = function(st, ctx, c) st.left = sys.time(); ctx.save() end,
  icons = function(st, c) return {{id = "sleep", glyph = "\u{263E}", on = K.sleepIs("moss")}, {id = "clear", glyph = "\u{2717}"}} end,
  onIcon = function(st, ctx, c, id, data)
    if id == "sp" then st.sp = data; ctx.save(); ctx.redraw("fast") return true end
    if id == "clear" then
      if c.sure then st.strokes = {}; st.gen = 0; st.seed = sys.time() % 100000; c.sure = nil; build(st, c); ctx.save(); ctx.redraw("full")
      else c.sure = true; ctx.redraw("fast") end
      return true
    end
    if id == "sleep" then
      if K.sleepIs("moss") then K.setSleep(nil) else K.setSleep("moss", {seed = st.seed, strokes = st.strokes, gen = st.gen}) end
      ctx.redraw("fast") return true
    end
  end,
  draw = function(st, ctx, c)
    gfx.blit(c.cv, 0, 0)
    strokesOnTop(st)
    if c.trace and #c.trace >= 4 then K.drawPath(c.trace, 0, 3) end
    gfx.fill(0, TRAY, K.W, K.H - TRAY, 255); gfx.line(0, TRAY, K.W, TRAY, 0, 2)
    for i, sp in ipairs(SPECIES) do
      local x = 20 + (i - 1) * 90
      gfx.rrect(x, TRAY + 10, 80, 64, 10, 0, false, st.sp == sp and 4 or 1)
      speciesIcon(sp, x + 40, TRAY + 42)
      ui.target(x, TRAY + 6, 80, 72, "sp", sp)
    end
    local seas = season()
    gfx.text(({winter = "\u{2603}", spring = "\u{2740}", summer = "\u{2609}", autumn = "\u{2767}"})[seas] or "", K.W - 70, TRAY + 22, {font = "symbols"})
    if c.sure then K.banner("\u{2717} ?", 360, "symbols") end
  end,
  live = function(st, ctx, c, L)
    if L.y0 and L.y0 >= TRAY then return end
    c.trace = L.path
    c.liveN = (c.liveN or 0) + 1
    if c.liveN % 3 == 0 then ctx.redraw("fast") end
  end,
  input = function(st, ctx, c, g)
    c.sure = nil
    c.trace = nil
    if g.kind ~= "drag" or g.y0 >= TRAY then ctx.redraw("fast") return end
    local p = K.resample(g.path, 4, 2000)
    if #p < 4 or #st.strokes >= 40 then return end
    local pts = {}
    for i = 1, #p do pts[i] = math.floor(p[i]) end
    -- the stroke starts growing from the current generation
    st.strokes[#st.strokes + 1] = {sp = st.sp, pts = pts, g0 = c.S.gen}
    gfx.target(c.cv); spawn(c.S, st.strokes[#st.strokes]); gfx.target()
    c.si = #st.strokes + 1
    ctx.save()
    if not c.running then c.running = true; ctx.schedule(1000) end
    ctx.redraw("fast")
  end,
  tick = function(st, ctx, c)
    if #c.S.agents == 0 or st.gen >= MAXGEN then c.running = false; ctx.redraw("partial") return nil end
    gfx.target(c.cv); step(c.S, season()); if #c.S.agents > 0 then step(c.S, season()) end; gfx.target()
    st.gen = c.S.gen
    c.ticks = (c.ticks or 0) + 1
    if c.ticks % 10 == 0 then ctx.save() end
    ctx.redraw((c.ticks % 15 == 0) and "partial" or "fast")
    return 1000
  end,
  sleepDraw = function(data)
    gfx.target(); gfx.clear()
    replay(data, data.gen or 0, season())
    strokesOnTop(data)
  end,
}
