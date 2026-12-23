-- Marble Plumber: build a marble run from ramps, bumpers, bells, buckets and seesaws. Drag parts from the tray,
-- drag them around (back to the tray to throw away), tap one to turn it. Tap the funnel to drop a marble: its
-- whole route comes back as one ink line, dotted where it rang a bell or bounced, replayed in a few frames.
-- Puzzles ask you to ring every bell; the sandbox has endless parts.
local K = dofile("decks/arcade/play/core.lua")
local P = dofile("decks/arcade/play/phys.lua")
local ui = require("ui")
local TRAY_Y = 712
local FX, FY = 70, K.BAR + 40          -- funnel
local GRID = 10
local TYPES = {"ramp", "short", "bumper", "bell", "bucket", "seesaw"}

-- puzzles: fixed bells (and sometimes fixed walls) plus a parts allowance
local PUZZLES = {
  {bells = {{300, 300}}, parts = {ramp = 2, bumper = 1}},
  {bells = {{120, 420}, {360, 560}}, parts = {ramp = 3, short = 1}},
  {bells = {{400, 200}, {80, 520}}, parts = {ramp = 2, short = 2, bumper = 1}},
  {bells = {{240, 300}, {240, 600}}, parts = {ramp = 3, bumper = 2}},
  {bells = {{420, 640}, {60, 640}, {240, 420}}, parts = {ramp = 4, short = 2, seesaw = 1}},
  {bells = {{100, 250}, {380, 330}, {100, 470}, {380, 560}}, parts = {ramp = 5, short = 2}},
  {bells = {{240, 220}, {420, 480}, {60, 480}}, parts = {ramp = 3, bumper = 3, seesaw = 1}},
  {bells = {{430, 160}, {50, 330}, {430, 500}, {240, 660}}, parts = {ramp = 4, short = 3, bumper = 2}},
}

local function shape(p)
  local a = (p.r or 0) * math.pi / 12
  if p.t == "ramp" then return "box", 130, 10, a
  elseif p.t == "short" then return "box", 70, 10, a
  elseif p.t == "bumper" then return "circle", 16
  elseif p.t == "bell" then return "circle", 15
  elseif p.t == "seesaw" then return "box", 120, 8, a
  elseif p.t == "bucket" then return "bucket", 56, 40, a end
end

local function buildWorld(c, st)
  local w = P.world{gravity = 900, iters = 8, impact = 60}
  c.w = w
  -- walls
  w:poly{x = -20, y = 400, box = {40, 900}, static = true}
  w:poly{x = K.W + 20, y = 400, box = {40, 900}, static = true}
  w:poly{x = 0, y = 0, keepOrigin = true, verts = {FX - 44, FY - 16, FX - 38, FY - 16, FX - 11, FY + 24, FX - 17, FY + 24}, static = true, friction = 0.1}
  w:poly{x = 0, y = 0, keepOrigin = true, verts = {FX + 38, FY - 16, FX + 44, FY - 16, FX + 17, FY + 24, FX + 11, FY + 24}, static = true, friction = 0.1}
  for i, p in ipairs(c.parts) do
    local kind, a1, a2, ang = shape(p)
    local b
    if kind == "circle" then
      b = w:circle{x = p.x, y = p.y, r = a1, static = true, bounce = p.t == "bumper" and 1.15 or 0.3, friction = 0.2}
    elseif kind == "bucket" then
      local c_, s_ = math.cos(ang), math.sin(ang)
      local function piece(lx, ly, bw, bh)
        w:poly{x = p.x + lx * c_ - ly * s_, y = p.y + lx * s_ + ly * c_, angle = ang, box = {bw, bh}, static = true, friction = 0.9, bounce = 0, tag = "bucket", data = i}
      end
      piece(0, 18, a1, 6); piece(-a1 / 2, 0, 6, a2); piece(a1 / 2, 0, 6, a2)
      b = w:poly{x = p.x, y = p.y + 6, box = {a1 - 14, 20}, static = true, tag = "inbucket", data = i}
      b.sensor = true
    elseif p.t == "seesaw" then
      b = w:poly{x = p.x, y = p.y, angle = ang, box = {a1, a2}, density = 0.6, friction = 0.5}
      w:pin(b, nil, p.x, p.y)
    else
      b = w:poly{x = p.x, y = p.y, angle = ang, box = {a1, a2}, static = true, friction = 0.25, bounce = 0.1}
    end
    b.part = i; b.tag = b.tag or p.t
  end
  -- sensors don't push: drop them from collisions by giving them no extent in the broadphase
  for _, b in ipairs(w.bodies) do if b.sensor then b.nocollide = "sensor" end end
  c.marble = w:circle{x = FX, y = FY - 10, r = 9, density = 3, bounce = 0.35, friction = 0.4, tag = "marble"}
  c.marble.nocollide = nil
  w.onContact = function(a, b, speed, x, y)
    local o = (a == c.marble) and b or a
    if o.tag == "bell" then c.events[#c.events + 1] = {x = o.x, y = o.y, k = "bell", t = #c.path}; c.rung[o.part] = true
    elseif o.tag == "bumper" then c.events[#c.events + 1] = {x = x, y = y, k = "bump", t = #c.path}
    elseif o.tag == "seesaw" then c.events[#c.events + 1] = {x = x, y = y, k = "flip", t = #c.path} end
  end
end

local function run(c, st)
  buildWorld(c, st)
  c.path, c.events, c.rung, c.caught = {}, {}, {}, nil
  local w, m = c.w, c.marble
  -- sensors: take them out of the contact pass entirely
  local sensors = {}
  for i = #w.bodies, 1, -1 do if w.bodies[i].sensor then sensors[#sensors + 1] = w.bodies[i]; table.remove(w.bodies, i) end end
  local still = 0
  for step = 1, 60 * 14 do
    w:step(1 / 60)
    if step % 2 == 0 then c.path[#c.path + 1] = m.x; c.path[#c.path + 1] = m.y end
    for _, s in ipairs(sensors) do
      if m.x > s.x - 22 and m.x < s.x + 22 and m.y > s.y - 18 and m.y < s.y + 18 and not c.caught then
        c.caught = s.data; c.events[#c.events + 1] = {x = m.x, y = m.y, k = "catch", t = #c.path}
      end
    end
    local sp = math.abs(m.vx) + math.abs(m.vy)
    if sp < 8 then still = still + 1 else still = 0 end
    if still > 40 or m.y > TRAY_Y + 40 or m.asleep then break end
  end
end

local function partAt(c, x, y)
  for i = #c.parts, 1, -1 do
    local p = c.parts[i]
    local kind, a1, a2, ang = shape(p)
    local r = kind == "circle" and a1 + 8 or math.max(a1, a2) / 2 + 6
    if K.dist(x, y, p.x, p.y) < r then
      if kind ~= "box" then return i end
      local c_, s_ = math.cos(-ang), math.sin(-ang)
      local lx, ly = (x - p.x) * c_ - (y - p.y) * s_, (x - p.x) * s_ + (y - p.y) * c_
      if math.abs(lx) < a1 / 2 + 6 and math.abs(ly) < 16 then return i end
    end
  end
end

local function drawPart(p, fixed, rung)
  local kind, a1, a2, ang = shape(p)
  local x, y = math.floor(p.x), math.floor(p.y)
  if p.t == "bumper" then gfx.circle(x, y, a1, 0, true); gfx.circle(x, y, a1 - 5, 255, false, 2); gfx.circle(x, y, 3, 255, true)
  elseif p.t == "bell" then
    gfx.poly({x - 8, y - 14, x + 8, y - 14, x + 15, y + 12, x - 15, y + 12}, 0, rung or false, 2)
    gfx.circle(x, y + 15, 4, 0, true); gfx.line(x, y - 14, x, y - 22, 0, 2)
    if fixed then gfx.fill(x - 10, y - 25, 20, 4, 0) end
    if rung then for k = 1, 2 do gfx.circle(x, y, 20 + k * 7, 0, false, 1) end end
  elseif p.t == "bucket" then
    local c_, s_ = math.cos(ang), math.sin(ang)
    local function pt(lx, ly) return math.floor(x + lx * c_ - ly * s_), math.floor(y + lx * s_ + ly * c_) end
    local ax, ay = pt(-a1 / 2, -a2 / 2); local bx, by = pt(-a1 / 2, 20); local cx, cy = pt(a1 / 2, 20); local dx, dy = pt(a1 / 2, -a2 / 2)
    gfx.line(ax, ay, bx, by, 0, 5); gfx.line(bx, by, cx, cy, 0, 5); gfx.line(cx, cy, dx, dy, 0, 5)
  else
    local c_, s_ = math.cos(ang), math.sin(ang)
    local hw, hh = a1 / 2, a2 / 2
    local xy = {}
    for _, v in ipairs({{-hw, -hh}, {hw, -hh}, {hw, hh}, {-hw, hh}}) do xy[#xy + 1] = x + v[1] * c_ - v[2] * s_; xy[#xy + 1] = y + v[1] * s_ + v[2] * c_ end
    gfx.poly(xy, 255, true); K.polyFill(xy, 7, "hatch"); gfx.poly(xy, 0, false, 2)
    if p.t == "seesaw" then gfx.poly({x, y, x - 12, y + 24, x + 12, y + 24}, 0, true) end
  end
end

local function setup(c, st)
  c.parts = {}
  c.fixed = {}
  if st.mode == "puzzle" then
    local pz = PUZZLES[st.level]
    for _, b in ipairs(pz.bells) do c.parts[#c.parts + 1] = {t = "bell", x = b[1], y = b[2], fixed = true} end
    c.allow = {}
    for k, v in pairs(pz.parts) do c.allow[k] = v end
  else c.allow = nil end
  for _, p in ipairs((st.mode == "puzzle" and st.boards[st.level]) or (st.mode ~= "puzzle" and st.sandbox) or {}) do
    c.parts[#c.parts + 1] = {t = p.t, x = p.x, y = p.y, r = p.r}
  end
  c.path, c.events, c.rung, c.frame = nil, nil, {}, nil
end

local function saveBoard(c, st)
  local list = {}
  for _, p in ipairs(c.parts) do if not p.fixed then list[#list + 1] = {t = p.t, x = p.x, y = p.y, r = p.r} end end
  if st.mode == "puzzle" then st.boards[st.level] = list else st.sandbox = list end
end

local function left(c, t)
  if not c.allow then return 99 end
  local used = 0
  for _, p in ipairs(c.parts) do if p.t == t and not p.fixed then used = used + 1 end end
  return (c.allow[t] or 0) - used
end

local function trayTypes(c)
  if not c.allow then return TYPES end
  local list = {}
  for _, t in ipairs(TYPES) do if c.allow[t] then list[#list + 1] = t end end
  return list
end

return K.game{
  title = "Marble Plumber",
  enter = function(st, ctx, c)
    st.mode = st.mode or "puzzle"; st.level = st.level or 1; st.boards = st.boards or {}
    if not c.parts then setup(c, st) end
  end,
  leave = function(st, ctx, c) saveBoard(c, st); ctx.save() end,
  icons = function(st, c)
    return {
      {id = "mode", glyph = st.mode == "puzzle" and tostring(st.level) or "\u{221E}", font = st.mode == "puzzle" and "ui_bold" or "symbols"},
      {id = "clear", glyph = "\u{2717}"},
    }
  end,
  onIcon = function(st, ctx, c, id, data)
    if c.frame then return true end
    if id == "mode" then
      saveBoard(c, st)
      if st.mode == "puzzle" then st.mode = "sandbox" else st.mode = "puzzle" end
      setup(c, st); ctx.redraw("full") return true
    end
    if id == "clear" then
      for i = #c.parts, 1, -1 do if not c.parts[i].fixed then table.remove(c.parts, i) end end
      c.path = nil; saveBoard(c, st); ctx.redraw("partial") return true
    end
    if id == "funnel" then
      saveBoard(c, st)
      sys.budget(sys.millis() + 3800)
      run(c, st)
      c.frame = 1; ctx.redraw("fast"); ctx.schedule(700)
      return true
    end
  end,
  draw = function(st, ctx, c)
    -- funnel
    gfx.poly({FX - 40, FY - 16, FX + 40, FY - 16, FX + 12, FY + 24, FX - 12, FY + 24}, 0, false, 3)
    gfx.circle(FX, FY - 26, 9, 0, true)
    ui.target(FX - 50, FY - 40, 100, 80, "funnel")
    -- parts
    for i, p in ipairs(c.parts) do if i ~= c.dragging then drawPart(p, p.fixed, c.rung and c.rung[i]) end end
    -- the route
    if c.path and #c.path >= 4 then
      local n = #c.path // 2
      local upto = c.frame and math.max(2, math.floor(n * c.frame / 4)) or n
      local pts = {}
      for i = 1, upto * 2 do pts[i] = c.path[i] end
      K.drawPath(pts, 0, 2)
      for _, e in ipairs(c.events) do
        if e.t <= upto * 2 then
          if e.k == "bell" then K.burst(e.x, e.y, 26, 10)
          elseif e.k == "catch" then gfx.circle(math.floor(e.x), math.floor(e.y), 12, 0, false, 2); gfx.circle(math.floor(e.x), math.floor(e.y), 4, 0, true)
          else gfx.circle(math.floor(e.x), math.floor(e.y), 5, 0, true) end
        end
      end
      local mx, my = pts[#pts - 1], pts[#pts]
      gfx.circle(math.floor(mx), math.floor(my), 9, 0, true); gfx.circle(math.floor(mx) - 3, math.floor(my) - 3, 2, 255, true)
    end
    -- the dragged part
    local L = c.k.g.live
    if L and c.dragging then
      local p = c.dragging == "new" and c.newPart or c.parts[c.dragging]
      local save = {p.x, p.y}
      p.x, p.y = L.x + (c.dx or 0), L.y + (c.dy or 0)
      drawPart(p)
      p.x, p.y = save[1], save[2]
    end
    -- the tray
    gfx.fill(0, TRAY_Y, K.W, K.H - TRAY_Y, 255)
    gfx.line(0, TRAY_Y, K.W, TRAY_Y, 0, 2)
    local types = trayTypes(c)
    local tw = K.W // #types
    for i, t in ipairs(types) do
      local cx, cy = (i - 1) * tw + tw // 2, TRAY_Y + 44
      local n = left(c, t)
      if n > 0 then
        if t == "ramp" then gfx.line(cx - 30, cy - 10, cx + 30, cy + 10, 0, 6)
        elseif t == "short" then gfx.line(cx - 16, cy - 6, cx + 16, cy + 6, 0, 6)
        elseif t == "seesaw" then gfx.line(cx - 28, cy, cx + 28, cy, 0, 5); gfx.poly({cx, cy, cx - 9, cy + 16, cx + 9, cy + 16}, 0, true)
        else drawPart({t = t, x = cx, y = cy, r = 0}) end
      else gfx.circle(cx, cy, 3, 0, true) end
      if c.allow then gfx.text(tostring(math.max(0, n)), cx + tw // 2 - 26, TRAY_Y + 6, {font = "small", align = "right", width = 20}) end
      if i > 1 then gfx.line((i - 1) * tw, TRAY_Y + 10, (i - 1) * tw, K.H - 10, 0, 1) end
    end
    -- puzzle state
    if st.mode == "puzzle" then
      local nb, rung = 0, 0
      for i, p in ipairs(c.parts) do if p.t == "bell" and p.fixed then nb = nb + 1; if c.rung and c.rung[i] then rung = rung + 1 end end end
      for k = 1, nb do
        local x = K.W - 20 - (nb - k) * 22
        gfx.poly({x - 5, K.BAR + 10, x + 5, K.BAR + 10, x + 8, K.BAR + 26, x - 8, K.BAR + 26}, 0, k <= rung, 2)
      end
      if c.solved and not c.frame then K.banner("\u{2726}", 330, "fell_title") end
    end
  end,
  raw = function(st, ctx, c, e)
    if c.frame then return e.type ~= "button" end
    if e.type == "dragstart" then
      c.dragging, c.newPart = nil, nil
      if e.y > TRAY_Y then
        local types = trayTypes(c)
        local t = types[math.min(#types, e.x // (K.W // #types) + 1)]
        if t and left(c, t) > 0 then c.dragging = "new"; c.newPart = {t = t, x = e.x, y = e.y, r = (t == "ramp" or t == "short") and 2 or 0}; c.dx, c.dy = 0, -30 end
      else
        local i = partAt(c, e.x, e.y)
        if i and not c.parts[i].fixed then c.dragging = i; c.dx, c.dy = c.parts[i].x - e.x, c.parts[i].y - e.y end
      end
    end
    return false
  end,
  live = function(st, ctx, c, L)
    if not c.dragging then return end
    local now = sys.millis()
    if not c.lastLive or now - c.lastLive > 300 then c.lastLive = now; ctx.redraw("fast") end
  end,
  input = function(st, ctx, c, g)
    if c.frame then return end
    if c.solved then c.solved = nil; setup(c, st); ctx.redraw("full") return end
    if g.kind == "drag" and c.dragging then
      local x = math.floor((g.x1 + (c.dx or 0)) / GRID + 0.5) * GRID
      local y = math.floor((g.y1 + (c.dy or 0)) / GRID + 0.5) * GRID
      if c.dragging == "new" then
        if g.y1 < TRAY_Y - 10 then c.newPart.x, c.newPart.y = x, y; c.parts[#c.parts + 1] = c.newPart end
      else
        if g.y1 > TRAY_Y then table.remove(c.parts, c.dragging) else c.parts[c.dragging].x, c.parts[c.dragging].y = x, y end
      end
      c.dragging = nil; c.path = nil
      saveBoard(c, st); ctx.redraw("fast")
    elseif g.kind == "tap" then
      local i = partAt(c, g.x, g.y)
      if i and not c.parts[i].fixed then
        local p = c.parts[i]
        p.r = ((p.r or 0) + 1) % 24
        c.path = nil; saveBoard(c, st); ctx.redraw("fast")
      end
    end
  end,
  tick = function(st, ctx, c)
    if not c.frame then return nil end
    c.frame = c.frame + 1
    if c.frame <= 4 then ctx.redraw("fast") return 700 end
    c.frame = nil
    if st.mode == "puzzle" then
      local all = true
      for i, p in ipairs(c.parts) do if p.t == "bell" and p.fixed and not c.rung[i] then all = false end end
      if all then
        c.solved = true; st.solved = st.solved or {}; st.solved[st.level] = true
        saveBoard(c, st)
        st.level = st.level % #PUZZLES + 1; ctx.save()
        ctx.redraw("partial")
        -- the next puzzle comes up on the next tap of the level number
        return nil
      end
    end
    ctx.redraw("partial")
    return nil
  end,
}
