-- Plague Lantern: the plague doctor walks a path you draw; weapons fire by themselves as the turn plays out,
-- the horde shuffles closer, bones and oil are picked up along the way. Clear a wave, pick an upgrade (pictures).
-- The lantern's light is your sight: fuel burns down each turn and oil from the dead tops it up.
-- Falling only restarts the wave; upgrades stay.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local TOP = K.BAR + 30
local SUB = 8           -- px of path per substep

local UPGRADES = {
  {id = "boots", hint = "farther walks"},
  {id = "lamp", hint = "wider light"},
  {id = "ember", hint = "faster embers"},
  {id = "censer", hint = "smoke that burns"},
  {id = "blades", hint = "circling scalpels"},
  {id = "potion", hint = "one more heart"},
  {id = "magnet", hint = "bones come to you"},
}

local function defaults(st)
  st.u = st.u or {stamina = 220, light = 120, ember = 7, censer = 0, blades = 0, maxhp = 5, magnet = 40}
  st.wave = st.wave or 1
  st.bones = st.bones or 0
end

local function spawn(st)
  local r = K.rng(st.wave * 911 + 17)
  st.foes = {}
  local n = 5 + st.wave * 2
  for i = 1, n do
    local kind = (r() < 0.55) and "rat" or "ghoul"
    if st.wave >= 4 and r() < 0.12 then kind = "wraith" end
    local side = r(4)
    local x, y
    if side == 1 then x, y = r(0, K.W), TOP + 10 elseif side == 2 then x, y = r(0, K.W), K.H - 10
    elseif side == 3 then x, y = 10, r(TOP, K.H) else x, y = K.W - 10, r(TOP, K.H) end
    local hp = ({rat = 1, ghoul = 2, wraith = 3})[kind]
    st.foes[i] = {kind = kind, x = x, y = y, hp = hp, id = i}
  end
  st.me = {x = 240, y = 430, hp = st.u.maxhp}
  st.fuel = 100
  st.drops = {}
end

local SPEED = {rat = 5.5, ghoul = 3.4, wraith = 4.2, giant = 2.6}
local SIZE = {rat = 9, ghoul = 14, wraith = 13, giant = 24}

local function lightR(st) return math.floor(math.max(60, st.u.light * (0.55 + 0.45 * st.fuel / 100))) end

local function simulate(st, c, path)
  local me = st.me
  local pts = K.resample(path, SUB, st.u.stamina)
  c.trail, c.shots, c.kills, c.hurt = {}, {}, {}, 0
  local cd, hitcd = 0, 0
  local R = lightR(st)
  local function damage(f, d)
    f.hp = f.hp - d
    if f.hp <= 0 and not f.dead then
      f.dead = true
      c.kills[#c.kills + 1] = {x = f.x, y = f.y}
      st.drops[#st.drops + 1] = {x = f.x, y = f.y, k = "bone"}
      if f.kind ~= "rat" and (f.id * 7 + st.wave) % 3 == 0 then st.drops[#st.drops + 1] = {x = f.x + 10, y = f.y + 6, k = "oil"} end
    end
  end
  for s = 1, #pts // 2 do
    me.x, me.y = pts[2 * s - 1], pts[2 * s]
    if s % 2 == 0 then c.trail[#c.trail + 1] = {me.x, me.y} end
    -- the horde shuffles in
    for _, f in ipairs(st.foes) do
      if not f.dead then
        local dx, dy = me.x - f.x, me.y - f.y
        local d = math.max(1, math.sqrt(dx * dx + dy * dy))
        local sp = SPEED[f.kind]
        if d > 14 then f.x = f.x + dx / d * sp; f.y = f.y + dy / d * sp end
        if d < SIZE[f.kind] + 8 and hitcd <= 0 then me.hp = me.hp - 1; c.hurt = c.hurt + 1; hitcd = 10 end
      end
    end
    hitcd = hitcd - 1
    -- ghouls that touch merge into a giant
    for i, a in ipairs(st.foes) do
      if not a.dead and a.kind == "ghoul" then
        for j = i + 1, #st.foes do
          local b = st.foes[j]
          if not b.dead and b.kind == "ghoul" and K.dist(a.x, a.y, b.x, b.y) < 12 then
            a.kind = "giant"; a.hp = a.hp + b.hp + 2; b.dead = true; c.merged = {a.x, a.y}
          end
        end
      end
    end
    -- embers: at the nearest foe in the light
    cd = cd - 1
    if cd <= 0 then
      local best, bd
      for _, f in ipairs(st.foes) do
        if not f.dead then local d = K.dist(me.x, me.y, f.x, f.y); if d < R and (not bd or d < bd) then best, bd = f, d end end
      end
      if best then c.shots[#c.shots + 1] = {me.x, me.y - 20, best.x, best.y}; damage(best, 1); cd = st.u.ember end
    end
    -- censer smoke
    if st.u.censer > 0 and s % 6 == 0 then
      for _, f in ipairs(st.foes) do if not f.dead and K.dist(me.x, me.y, f.x, f.y) < 30 + st.u.censer * 14 then damage(f, 1) end end
    end
    -- circling scalpels
    if st.u.blades > 0 and s % 3 == 0 then
      for k = 1, st.u.blades do
        local a = (s * 0.35) + k * 6.2832 / st.u.blades
        local bx, by = me.x + math.cos(a) * 52, me.y + math.sin(a) * 52
        for _, f in ipairs(st.foes) do if not f.dead and K.dist(bx, by, f.x, f.y) < SIZE[f.kind] + 8 then damage(f, 1) end end
      end
    end
    -- pick up what's near
    for i = #st.drops, 1, -1 do
      local d = st.drops[i]
      if K.dist(me.x, me.y, d.x, d.y) < st.u.magnet then
        if d.k == "bone" then st.bones = st.bones + 1 else st.fuel = math.min(100, st.fuel + 30) end
        table.remove(st.drops, i)
      end
    end
    if me.hp <= 0 then break end
  end
  for i = #st.foes, 1, -1 do if st.foes[i].dead then table.remove(st.foes, i) end end
  st.fuel = math.max(0, st.fuel - 5)
  c.face = "S"
  local n = #pts
  if n >= 4 then
    local dx, dy = pts[n - 1] - pts[n - 3], pts[n] - pts[n - 2]
    if math.abs(dx) > math.abs(dy) then c.face = dx < 0 and "W" or "E" else c.face = dy < 0 and "N" or "S" end
  end
end

local function drawFoe(f, lit)
  local x, y = math.floor(f.x), math.floor(f.y)
  if not lit then
    gfx.fill(x - 6, y - 3, 12, 6, 0); gfx.fill(x - 4, y - 2, 2, 2, 255); gfx.fill(x + 2, y - 2, 2, 2, 255)
    return
  end
  if f.kind == "rat" then
    gfx.ellipse(x, y, 10, 6, 0, true); gfx.circle(x + 9, y - 2, 4, 0, true)
    gfx.line(x - 9, y, x - 18, y + 5, 0, 1); gfx.fill(x + 10, y - 3, 1, 1, 255)
  elseif f.kind == "ghoul" or f.kind == "giant" then
    local s = f.kind == "giant" and 2 or 1
    gfx.ellipse(x, y, 11 * s, 14 * s, 0, true)
    gfx.circle(x, y - 14 * s, 7 * s, 0, true)
    gfx.line(x - 10 * s, y - 4 * s, x - 18 * s, y + 8 * s, 0, 2 * s); gfx.line(x + 10 * s, y - 4 * s, x + 18 * s, y + 8 * s, 0, 2 * s)
    gfx.fill(x - 4 * s, y - 16 * s, 2 * s, 2 * s, 255); gfx.fill(x + 2 * s, y - 16 * s, 2 * s, 2 * s, 255)
  else -- wraith: a ragged hood
    gfx.poly({x, y - 22, x + 12, y + 10, x + 6, y + 6, x, y + 12, x - 6, y + 6, x - 12, y + 10}, 0, true)
    gfx.fill(x - 4, y - 10, 3, 3, 255); gfx.fill(x + 2, y - 10, 3, 3, 255)
  end
end

local function fog(cx, cy, R)
  local inner = R * 0.78
  for y = TOP, K.H - 1, 4 do
    local dy = y + 2 - cy
    local hw = (math.abs(dy) < R) and math.floor(math.sqrt(R * R - dy * dy)) or -1
    local hi = (math.abs(dy) < inner) and math.floor(math.sqrt(inner * inner - dy * dy)) or -1
    if hw < 0 then gfx.pattern(0, y, K.W, 4, 11)
    else
      gfx.pattern(0, y, math.max(0, cx - hw), 4, 11)
      gfx.pattern(cx + hw, y, math.max(0, K.W - cx - hw), 4, 11)
      if hi < 0 then gfx.pattern(cx - hw, y, hw * 2, 4, 4)
      else
        gfx.pattern(cx - hw, y, hw - hi, 4, 4); gfx.pattern(cx + hi, y, hw - hi, 4, 4)
      end
    end
  end
end

local function upgradeIcon(id, cx, cy)
  if id == "boots" then gfx.poly({cx - 14, cy - 22, cx + 2, cy - 22, cx + 2, cy + 6, cx + 20, cy + 10, cx + 20, cy + 20, cx - 14, cy + 20}, 0, true)
  elseif id == "lamp" then gfx.rect(cx - 10, cy - 12, 20, 26, 0, 3); gfx.circle(cx, cy, 5, 0, true); gfx.line(cx - 6, cy - 20, cx + 6, cy - 20, 0, 3)
    for k = 0, 7 do local a = k * 0.785; gfx.line(math.floor(cx + math.cos(a) * 22), math.floor(cy + math.sin(a) * 22), math.floor(cx + math.cos(a) * 30), math.floor(cy + math.sin(a) * 30), 0, 2) end
  elseif id == "ember" then gfx.poly({cx, cy - 24, cx + 14, cy + 4, cx + 6, cy + 20, cx - 6, cy + 20, cx - 14, cy + 4}, 0, true); gfx.poly({cx, cy - 4, cx + 6, cy + 10, cx - 6, cy + 10}, 255, true)
  elseif id == "censer" then gfx.circle(cx, cy + 8, 12, 0, true); gfx.line(cx, cy - 4, cx, cy - 24, 0, 2)
    for k = 0, 2 do gfx.circle(cx - 14 + k * 14, cy - 18 - (k % 2) * 6, 5, 0, false, 1) end
  elseif id == "blades" then for k = 0, 2 do local a = k * 2.09; gfx.line(cx, cy, math.floor(cx + math.cos(a) * 22), math.floor(cy + math.sin(a) * 22), 0, 3) end; gfx.circle(cx, cy, 24, 0, false, 1)
  elseif id == "potion" then gfx.circle(cx, cy + 6, 14, 0, false, 3); gfx.fill(cx - 4, cy - 20, 8, 12, 0); K.tone(cx - 10, cy + 4, 20, 10, 60)
  elseif id == "magnet" then gfx.circle(cx, cy, 16, 0, false, 6); gfx.fill(cx - 22, cy, 44, 22, 255); gfx.fill(cx - 22, cy, 12, 16, 0); gfx.fill(cx + 10, cy, 12, 16, 0) end
end

local function offer(st)
  local r = K.rng(st.wave * 31 + st.bones)
  local picks, used = {}, {}
  while #picks < 3 do
    local u = UPGRADES[r(#UPGRADES)]
    if not used[u.id] then used[u.id] = true; picks[#picks + 1] = u.id end
  end
  st.offer = picks
end

local function apply(st, id)
  local u = st.u
  if id == "boots" then u.stamina = u.stamina + 60
  elseif id == "lamp" then u.light = u.light + 30
  elseif id == "ember" then u.ember = math.max(2, u.ember - 2)
  elseif id == "censer" then u.censer = u.censer + 1
  elseif id == "blades" then u.blades = u.blades + 1
  elseif id == "potion" then u.maxhp = u.maxhp + 1
  elseif id == "magnet" then u.magnet = u.magnet + 30 end
end

return K.game{
  title = "Plague Lantern",
  enter = function(st, ctx, c)
    defaults(st)
    if not st.foes then spawn(st) end
  end,
  draw = function(st, ctx, c)
    local me = st.me
    -- cobbles
    local r = K.rng(st.wave)
    for _ = 1, 90 do local x, y = r(0, K.W), r(TOP, K.H); gfx.ellipse(x, y, 7 + r(0, 6), 4 + r(0, 3), 0, false) end
    if st.offer then
      gfx.text("\u{2620}", 0, 150, {font = "symbols", align = "center", width = K.W})
      for i, id in ipairs(st.offer) do
        local x = 20 + (i - 1) * 150
        gfx.fill(x, 260, 140, 210, 255); gfx.rrect(x, 260, 140, 210, 12, 0, false, 3)
        upgradeIcon(id, x + 70, 350)
        ui.target(x, 260, 140, 210, "pick", id)
      end
      gfx.text(tostring(st.bones), 0, 520, {font = "fell_title", align = "center", width = K.W})
      return
    end
    -- the walk
    for i, p in ipairs(c.trail or {}) do
      local x, y = math.floor(p[1]), math.floor(p[2])
      gfx.fill(x - 4 + (i % 2) * 6, y, 3, 4, 0)
    end
    for _, s in ipairs(c.shots or {}) do
      local x0, y0, x1, y1 = s[1], s[2], s[3], s[4]
      for t = 0, 1, 0.1 do gfx.fill(math.floor(K.lerp(x0, x1, t)), math.floor(K.lerp(y0, y1, t)), 2, 2, 0) end
      K.burst(x1, y1, 10, 6)
    end
    for _, d in ipairs(st.drops) do
      if d.k == "bone" then gfx.line(math.floor(d.x) - 6, math.floor(d.y) - 3, math.floor(d.x) + 6, math.floor(d.y) + 3, 0, 3); gfx.circle(math.floor(d.x) - 6, math.floor(d.y) - 3, 3, 0, true); gfx.circle(math.floor(d.x) + 6, math.floor(d.y) + 3, 3, 0, true)
      else gfx.circle(math.floor(d.x), math.floor(d.y), 6, 0, false, 2); gfx.fill(math.floor(d.x) - 2, math.floor(d.y) - 10, 4, 5, 0) end
    end
    for _, k in ipairs(c.kills or {}) do
      local x, y = math.floor(k.x), math.floor(k.y)
      gfx.line(x - 8, y - 8, x + 8, y + 8, 0, 2); gfx.line(x + 8, y - 8, x - 8, y + 8, 0, 2)
    end
    local R = lightR(st)
    local cx, cy = math.floor(me.x), math.floor(me.y - 14)
    for _, f in ipairs(st.foes) do if K.dist(f.x, f.y, cx, cy) < R then drawFoe(f, true) end end
    if st.u.blades > 0 then
      for k = 1, st.u.blades do local a = k * 6.2832 / st.u.blades; local bx, by = me.x + math.cos(a) * 52, me.y + math.sin(a) * 52; gfx.line(math.floor(bx) - 5, math.floor(by), math.floor(bx) + 5, math.floor(by), 0, 3) end
    end
    if st.u.censer > 0 then gfx.circle(cx, cy + 14, 30 + st.u.censer * 14, 0, false, 1) end
    if not K.sprite("doctor", c.hurt and c.hurt > 0 and "flinch" or "idle", c.face or "S", 0, me.x, me.y, 2) then gfx.circle(cx, cy, 10, 0, true) end
    fog(cx, cy, R)
    for _, f in ipairs(st.foes) do if K.dist(f.x, f.y, cx, cy) >= R then drawFoe(f, false) end end
    -- the path being drawn
    local L = c.k.g.live
    if L then
      local p = K.resample(L.path, 6, st.u.stamina)
      K.drawPath(p, 0, 2, true)
    end
    -- hearts, fuel, bones, wave
    gfx.fill(0, K.BAR, K.W, 30, 255); gfx.line(0, TOP, K.W, TOP, 0, 1)
    for k = 1, st.u.maxhp do gfx.circle(16 + (k - 1) * 20, K.BAR + 15, 7, 0, k <= me.hp, 2) end
    local fx = 20 + st.u.maxhp * 20
    gfx.rect(fx, K.BAR + 8, 100, 14, 0, 1); gfx.pattern(fx + 1, K.BAR + 9, math.floor(st.fuel), 12, 12)
    gfx.text(st.bones .. "  \u{00B7}  " .. st.wave, K.W - 160, K.BAR + 4, {font = "small", align = "right", width = 150})
    if c.fell then K.banner("\u{2620}", 300) end
  end,
  onIcon = function(st, ctx, c, id, data)
    if id == "pick" and st.offer then
      apply(st, data); st.offer = nil; st.wave = st.wave + 1; spawn(st); c.trail, c.shots, c.kills = nil, nil, nil
      ctx.save(); ctx.redraw("full") return true
    end
  end,
  live = function(st, ctx, c, L)
    local now = sys.millis()
    if not c.lastLive or now - c.lastLive > 350 then c.lastLive = now; ctx.redraw("fast") end
  end,
  input = function(st, ctx, c, g)
    if st.offer then return end
    if c.fell then c.fell = nil; st.me.hp = st.u.maxhp; spawn(st); c.trail, c.shots, c.kills = nil, nil, nil; ctx.redraw("full") return end
    local path
    if g.kind == "drag" then
      path = {st.me.x, st.me.y}
      -- the path starts from the doctor: shift the drawn line so it begins at their feet
      local ox, oy = st.me.x - g.path[1], st.me.y - g.path[2]
      if K.dist(g.path[1], g.path[2], st.me.x, st.me.y) < 80 then ox, oy = 0, 0 end
      for i = 1, #g.path, 2 do path[#path + 1] = g.path[i] + ox; path[#path + 1] = g.path[i + 1] + oy end
    elseif g.kind == "tap" then path = {st.me.x, st.me.y, g.x, g.y}
    else return end
    for i = 1, #path, 2 do path[i] = K.clamp(path[i], 12, K.W - 12); path[i + 1] = K.clamp(path[i + 1], TOP + 20, K.H - 10) end
    sys.budget(sys.millis() + 3000)
    c.merged = nil
    simulate(st, c, path)
    if st.me.hp <= 0 then c.fell = true
    elseif #st.foes == 0 then offer(st) end
    ctx.save()
    ctx.redraw((st.offer or c.fell) and "partial" or "fast")
  end,
}
