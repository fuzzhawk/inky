-- Ink Ronin: enemies stand frozen until you move. Swipe a slash line and the ronin dashes along it, cutting what it
-- crosses; then every enemy takes one step. Tap to step without cutting, hold to block. You always see what each
-- enemy means to do: an arrow (step), a hatched circle (a strike there), a dashed line (an arrow in flight),
-- a cross (a ninja about to appear). ↺ takes back your last move.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local MINX, MAXX, MINY, MAXY = 40, 440, 340, 730
local DASH = 300
local SC = 3

local FOES = {
  ninja  = {hp = 1, step = 85, reach = 70},
  archer = {hp = 1, step = 60, reach = 0},
  shield = {hp = 2, step = 60, reach = 70},
  oni    = {hp = 3, step = 50, reach = 95},
}

local function clampField(x, y) return K.clamp(x, MINX, MAXX), K.clamp(y, MINY, MAXY) end

local function spawn(st)
  local r = K.rng(st.wave * 7717 + 3)
  local n = math.min(6, 2 + st.wave // 2)
  local pool = {"ninja"}
  if st.wave >= 2 then pool[#pool + 1] = "archer" end
  if st.wave >= 3 then pool[#pool + 1] = "shield" end
  st.foes = {}
  if st.wave % 5 == 0 then st.foes[1] = {kind = "oni", hp = 3}; n = n - 1 end
  for _ = 1, n do st.foes[#st.foes + 1] = {kind = pool[r(#pool)]} end
  for i, f in ipairs(st.foes) do
    f.hp = f.hp or FOES[f.kind].hp
    for _ = 1, 30 do
      f.x, f.y = r(MINX, MAXX), r(MINY, MAXY)
      if K.dist(f.x, f.y, st.ronin.x, st.ronin.y) > 220 then break end
    end
    f.id = i
  end
  st.stains = {}
end

local function plan(st, f, turn)
  local R = st.ronin
  local d = K.dist(f.x, f.y, R.x, R.y)
  local spec = FOES[f.kind]
  f.plan = nil
  if f.kind == "archer" then
    if f.aim then f.plan = {k = "shoot", x0 = f.x, y0 = f.y - 50, x1 = f.aim[1], y1 = f.aim[2]}
    elseif d < 160 then
      local dx, dy = (f.x - R.x) / math.max(d, 1), (f.y - R.y) / math.max(d, 1)
      local tx, ty = clampField(f.x + dx * spec.step, f.y + dy * spec.step)
      f.plan = {k = "move", x = tx, y = ty}
    else f.plan = {k = "aim"} end
    return
  end
  if f.kind == "ninja" and (turn + f.id) % 4 == 0 and d > 120 then
    -- vanish, and appear behind the ronin
    local a = math.atan(f.y - R.y, f.x - R.x) + math.pi
    local tx, ty = clampField(R.x + math.cos(a) * 90, R.y + math.sin(a) * 60)
    f.plan = {k = "vanish", x = tx, y = ty}
    return
  end
  if d <= spec.reach + 20 then
    f.plan = {k = "strike", x = (f.x + R.x) / 2, y = (f.y + R.y) / 2, r = spec.reach * 0.8}
  else
    local s = math.min(spec.step, d - spec.reach * 0.6)
    local tx, ty = clampField(f.x + (R.x - f.x) / d * s, f.y + (R.y - f.y) / d * s)
    f.plan = {k = "move", x = tx, y = ty}
  end
end

local function planAll(st)
  st.turn = (st.turn or 0) + 1
  for _, f in ipairs(st.foes) do plan(st, f, st.turn) end
end

local function snapshot(st)
  return json.encode({ronin = st.ronin, foes = st.foes, stains = st.stains, turn = st.turn})
end

-- the foes act on their plans; returns true if the ronin was hit
local function foesAct(st, blocking)
  local R = st.ronin
  local hit = false
  for _, f in ipairs(st.foes) do
    local p = f.plan
    if p then
      if p.k == "move" then f.x, f.y = p.x, p.y
      elseif p.k == "vanish" then f.x, f.y = p.x, p.y; f.appeared = true
      elseif p.k == "strike" then
        f.struck = true
        if K.dist(R.x, R.y, p.x, p.y) < p.r + 18 and not blocking then hit = true end
      elseif p.k == "aim" then f.aim = {R.x + (R.x - f.x) * 1.0, R.y - 40 + (R.y - f.y) * 1.0}
      elseif p.k == "shoot" then
        f.aim = nil; f.loosed = true
        local d = K.segDist(R.x, R.y - 40, p.x0, p.y0, p.x0 + (p.x1 - p.x0) * 1.6, p.y0 + (p.y1 - p.y0) * 1.6)
        if d < 26 and not blocking then hit = true end
      end
    end
  end
  if hit then R.hp = R.hp - 1 end
  return hit
end

local function cutLine(st, x0, y0, x1, y1)
  local cut = {}
  for _, f in ipairs(st.foes) do
    local d = K.segDist(f.x, f.y - 50, x0, y0 - 50, x1, y1 - 50)
    if d < 42 then
      if f.kind == "shield" and f.hp == 2 then
        -- from the front the shield takes the blow; from behind it doesn't save him
        local facing = (st.ronin.x < f.x) and -1 or 1
        local dashDir = (x1 - x0)
        if dashDir * facing < 0 then f.hp = 1; f.broke = true else f.hp = 0 end
      else f.hp = f.hp - 1 end
      if f.hp <= 0 then cut[#cut + 1] = f end
    end
  end
  return cut
end

local function background()
  -- mountains as washes
  local pts = {0, 300}
  for x = 0, K.W, 20 do pts[#pts + 1] = x; pts[#pts + 1] = 230 - math.floor(46 * math.abs(math.sin(x / 95)) + 20 * math.sin(x / 31)) end
  pts[#pts + 1] = K.W; pts[#pts + 1] = 300
  K.polyFill(pts, 3)
  gfx.circle(360, K.BAR + 110, 50, 255, true); gfx.circle(360, K.BAR + 110, 50, 0, false, 2)
  gfx.line(0, 300, K.W, 300, 0, 1)
  -- grass strokes
  local r = K.rng(42)
  for _ = 1, 26 do
    local x, y = r(0, K.W), r(320, 760)
    gfx.line(x, y, x - 4 + r(0, 8), y - 8 - r(0, 6), 0, 1)
  end
  -- bamboo at the edges
  for _, bx in ipairs({10, 24}) do
    gfx.line(bx, K.BAR, bx, 330, 0, 3)
    for y = K.BAR + 40, 320, 48 do gfx.line(bx - 3, y, bx + 3, y, 255, 1) end
  end
end

local function drawPlan(f)
  local p = f.plan
  if not p then return end
  if p.k == "move" then
    local dx, dy = p.x - f.x, p.y - f.y
    local l = math.sqrt(dx * dx + dy * dy)
    if l > 4 then
      for t = 0, 1, 0.16 do gfx.fill(math.floor(f.x + dx * t) - 1, math.floor(f.y + dy * t) - 1, 3, 3, 0) end
      local ux, uy = dx / l, dy / l
      gfx.poly({p.x, p.y, math.floor(p.x - ux * 12 - uy * 7), math.floor(p.y - uy * 12 + ux * 7), math.floor(p.x - ux * 12 + uy * 7), math.floor(p.y - uy * 12 - ux * 7)}, 0, true)
    end
  elseif p.k == "strike" then
    local r = math.floor(p.r)
    for yy = -r, r, 3 do
      local hw = math.floor(math.sqrt(r * r - yy * yy) * 1.0)
      gfx.pattern(math.floor(p.x) - hw, math.floor(p.y) + math.floor(yy * 0.55), hw * 2, 2, 5, "hatch")
    end
    gfx.ellipse(math.floor(p.x), math.floor(p.y), r, math.floor(r * 0.55), 0, false)
    gfx.text("!", math.floor(f.x) - 20, math.floor(f.y) - 150, {font = "fell_title", align = "center", width = 40})
  elseif p.k == "aim" then
    gfx.text("\u{2234}", math.floor(f.x) - 20, math.floor(f.y) - 146, {font = "symbols", align = "center", width = 40})
  elseif p.k == "shoot" then
    local x0, y0, x1, y1 = p.x0, p.y0, p.x1, p.y1
    local dx, dy = x1 - x0, y1 - y0
    for t = 0, 1.6, 0.06 do
      local t2 = t + 0.03
      gfx.line(math.floor(x0 + dx * t), math.floor(y0 + dy * t), math.floor(x0 + dx * t2), math.floor(y0 + dy * t2), 0, 2)
    end
  elseif p.k == "vanish" then
    local x, y = math.floor(p.x), math.floor(p.y)
    gfx.line(x - 12, y - 12, x + 12, y + 12, 0, 3); gfx.line(x + 12, y - 12, x - 12, y + 12, 0, 3)
    for k = 0, 5 do local a = k * 1.05; gfx.circle(math.floor(f.x + math.cos(a) * 26), math.floor(f.y - 40 + math.sin(a) * 26), 5, 0, false, 1) end
  end
end

local function shadow(x, y, w) gfx.pattern(math.floor(x - w), math.floor(y - 4), w * 2, 8, 8) end

local function drawFigure(name, anim, dir, frame, x, y)
  shadow(x, y, 30)
  if not K.sprite(name, anim, dir, frame, x, y, SC) then
    gfx.ellipse(math.floor(x), math.floor(y - 40), 16, 36, 0, true)
  end
end

return K.game{
  title = "Ink Ronin",
  enter = function(st, ctx, c)
    if not st.ronin then
      st.ronin = {x = 240, y = 560, hp = 3}
      st.wave, st.kills = 1, st.kills or 0
      spawn(st); planAll(st)
    end
  end,
  icons = function(st, c) return {{id = "undo", glyph = "\u{21BA}"}} end,
  onIcon = function(st, ctx, c, id)
    if id == "undo" and c.undo and not c.phase then
      local s = json.decode(c.undo)
      st.ronin, st.foes, st.stains, st.turn = s.ronin, s.foes, s.stains, s.turn
      c.undo, c.slash, c.cut, c.hit, c.down = nil, nil, nil, nil, nil
      ctx.redraw("partial")
      return true
    end
  end,
  draw = function(st, ctx, c)
    background()
    for _, s in ipairs(st.stains or {}) do K.dust(s[1], s[2], 18, 16, s[3]); gfx.circle(s[1], s[2], 4, 0, true) end
    if c.slash then
      local s = c.slash
      K.brush(s[1], s[2] - 55, s[3], s[4] - 55, 10, s[1] + s[4])
    end
    -- plans under the figures
    if not c.phase then for _, f in ipairs(st.foes) do drawPlan(f) end end
    -- figures, back to front
    local list = {}
    for _, f in ipairs(st.foes) do list[#list + 1] = {y = f.y, f = f} end
    for _, f in ipairs(c.cut or {}) do list[#list + 1] = {y = f.y, f = f, dead = true} end
    list[#list + 1] = {y = st.ronin.y, ronin = true}
    table.sort(list, function(a, b) return a.y < b.y end)
    local R = st.ronin
    for _, e in ipairs(list) do
      if e.ronin then
        local anim, fr = "idle", 0
        if c.down then anim, fr = "knockdown", 5
        elseif c.phase == 1 and c.slash then anim, fr = "attack", 3
        elseif c.hit then anim, fr = "flinch", 1
        elseif c.blocking then anim, fr = "kneel", 0
        elseif c.cleared then anim, fr = "cheer", 1
        elseif R.hp == 1 then anim, fr = "kneel", 1 end
        drawFigure("ronin", anim, c.face or "E", fr, R.x, R.y)
        if c.blocking then gfx.circle(math.floor(R.x), math.floor(R.y - 55), 62, 0, false, 2) end
      else
        local f = e.f
        local dir = (R.x < f.x) and "W" or "E"
        local anim, fr = "idle", (st.turn or 0) + f.id
        if e.dead then anim, fr = "knockdown", 3
        elseif f.plan and f.plan.k == "strike" then anim, fr = "attack", 0
        elseif f.plan and f.plan.k == "shoot" then anim, fr = "shoot", 1
        elseif f.plan and f.plan.k == "vanish" then anim, fr = f.kind == "ninja" and "cast" or "idle", 1 end
        if f.kind == "archer" and anim == "attack" then anim = "shoot" end
        drawFigure(f.kind, anim, dir, fr, f.x, f.y)
        if f.kind == "shield" and f.hp == 2 then
          local sx = math.floor(f.x + (dir == "W" and -22 or 22))
          gfx.rrect(sx - 9, math.floor(f.y) - 86, 18, 50, 6, 255, true); gfx.rrect(sx - 9, math.floor(f.y) - 86, 18, 50, 6, 0, false, 3)
        end
        if f.kind == "oni" then for k = 1, f.hp do gfx.circle(math.floor(f.x) - 16 + (k - 1) * 16, math.floor(f.y) - 134, 5, 0, true) end end
        if e.dead then K.brush(f.x - 30, f.y - 70, f.x + 30, f.y - 10, 3, f.id * 31) end
      end
    end
    -- ink drops for health, wave and tally
    for k = 1, 3 do
      local x, y = 18 + (k - 1) * 26, K.BAR + 22
      gfx.circle(x, y + 4, 8, 0, k <= R.hp, 2)
      gfx.poly({x - 7, y + 1, x + 7, y + 1, x, y - 12}, 0, k <= R.hp)
    end
    gfx.text(tostring(st.wave), K.W - 112, K.BAR + 8, {font = "fell_sc", align = "right", width = 100})
    gfx.text(tostring(st.kills), K.W - 112, K.BAR + 40, {font = "small", align = "right", width = 100})
    if c.down then K.banner("\u{2620}", 200) end
    if c.cleared then K.banner(tostring(st.wave), 200) end
  end,
  raw = function(st, ctx, c, e)
    if c.phase then return e.type ~= "button" end
    return false
  end,
  input = function(st, ctx, c, g)
    if c.phase then return end
    if c.down then
      -- the brush dried: the same wave again, at full strength
      st.ronin = {x = 240, y = 560, hp = 3}; spawn(st); planAll(st)
      c.down, c.undo = nil, nil; ctx.redraw("full") return
    end
    if c.cleared then c.cleared = nil; ctx.redraw("partial") return end
    local R = st.ronin
    c.undo = snapshot(st)
    c.slash, c.cut, c.hit, c.blocking = nil, nil, nil, nil
    if g.kind == "drag" and K.dist(g.x0, g.y0, g.x1, g.y1) > 30 then
      local dx, dy = g.x1 - g.x0, g.y1 - g.y0
      local l = math.sqrt(dx * dx + dy * dy)
      if l > DASH then dx, dy = dx * DASH / l, dy * DASH / l end
      local x1, y1 = clampField(R.x + dx, R.y + dy * 0.8)
      c.slash = {R.x, R.y, x1, y1}
      c.face = (x1 < R.x) and "W" or "E"
      c.cut = cutLine(st, R.x, R.y, x1, y1)
      for i = #st.foes, 1, -1 do
        local f = st.foes[i]
        if f.hp <= 0 then table.remove(st.foes, i); st.kills = st.kills + 1; st.stains[#st.stains + 1] = {math.floor(f.x), math.floor(f.y), f.id * 13} end
      end
      R.x, R.y = x1, y1
    elseif g.kind == "tap" then
      local dx, dy = g.x - R.x, g.y - R.y
      local l = math.max(1, math.sqrt(dx * dx + dy * dy))
      local s = math.min(90, l)
      R.x, R.y = clampField(R.x + dx / l * s, R.y + dy / l * s)
      c.face = (dx < 0) and "W" or "E"
    elseif g.kind == "long" then
      c.blocking = true
    else return end
    c.phase = 1
    ctx.redraw("fast")
    ctx.schedule(850)
  end,
  tick = function(st, ctx, c)
    if c.phase ~= 1 then return nil end
    c.phase = nil
    c.hit = foesAct(st, c.blocking)
    c.cut, c.slash = nil, nil
    if #st.foes == 0 then
      st.wave = st.wave + 1
      st.ronin.hp = math.min(3, st.ronin.hp + 1)
      spawn(st); c.cleared = true; c.undo = nil
    end
    if st.ronin.hp <= 0 then c.down = true; c.undo = nil end
    planAll(st)
    ctx.save()
    ctx.redraw(c.cleared and "full" or "fast")
    return nil
  end,
}
