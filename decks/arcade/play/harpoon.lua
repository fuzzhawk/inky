-- Harpoon: creatures drift past in layers, each a set distance per second along a path you can see.
-- Tap to throw: the harpoon flies at a steady speed, so lead your shot. A hooked catch reels in by itself
-- (tap to reel faster). Swipe down to go deeper, up to go shallower. ¶ opens the catch journal.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local OX, OY = 240, K.BAR + 70
local SPEED = 380
local ZONES = {
  {name = "sunlit", ink = 6, kinds = {"sardines", "mackerel", "turtle"}},
  {name = "twilight", ink = 10, kinds = {"tuna", "ray", "jelly"}},
  {name = "midnight", ink = 15, kinds = {"angler", "squid", "gulper"}},
  {name = "abyss", ink = 16, kinds = {"leviathan", "angler", "gulper"}},
}
local SPEC = {
  sardines = {w = 16, v = 70, hp = 1}, mackerel = {w = 30, v = 90, hp = 1}, turtle = {w = 44, v = 35, hp = 1},
  tuna = {w = 54, v = 80, hp = 1}, ray = {w = 60, v = 45, hp = 1}, jelly = {w = 26, v = 15, hp = 1},
  angler = {w = 40, v = 30, hp = 1}, squid = {w = 90, v = 40, hp = 2}, gulper = {w = 80, v = 50, hp = 1},
  leviathan = {w = 220, v = 25, hp = 3},
}
local ORDER = {"sardines", "mackerel", "turtle", "tuna", "ray", "jelly", "angler", "squid", "gulper", "leviathan"}

local function spawnOne(st, c, r, fresh)
  local z = ZONES[st.zone]
  local kind = z.kinds[r(#z.kinds)]
  if kind == "leviathan" then
    for _, f in ipairs(c.fish) do if f.kind == "leviathan" then kind = "gulper" end end
  end
  local sp = SPEC[kind]
  local dir = (r() < 0.5) and 1 or -1
  local x = fresh and r(40, K.W - 40) or (dir > 0 and -sp.w or K.W + sp.w)
  return {kind = kind, x = x, y = r(OY + 120, K.H - 60), dir = dir, v = sp.v * (0.8 + r() * 0.4), ph = r() * 6, hp = sp.hp, id = r(99999)}
end

local function pos(f, t)
  -- where f will be t seconds from now
  return f.x + f.dir * f.v * t, f.y + math.sin(f.ph + t * 1.3) * 10
end

local function silhouette(kind, x, y, dir, ink, abyss)
  local col, fillCol = 0, 0
  local function body(xy)
    if abyss then gfx.poly(xy, 0, true); gfx.poly(xy, 255, false, 1)
    else gfx.poly(xy, 255, true); K.polyFill(xy, ink); gfx.poly(xy, 0, false, 1) end
  end
  local function fish(len, h)
    local xy = {}
    for k = 0, 10 do local t = k / 10 * 6.2832; xy[#xy + 1] = x + math.cos(t) * len / 2; xy[#xy + 1] = y + math.sin(t) * h / 2 end
    body(xy)
    local tx = x - dir * len / 2
    body({tx, y, tx - dir * len / 4, y - h / 2, tx - dir * len / 4, y + h / 2})
    local ex = x + dir * len / 3
    gfx.fill(math.floor(ex) - 1, math.floor(y - h / 6) - 1, 3, 3, abyss and 255 or 255)
  end
  if kind == "sardines" then for k = 0, 4 do local ox, oy = (k % 3) * 14 - 14, (k // 3) * 10 - 5 + (k % 2) * 4; x, y = x + ox, y + oy; fish(16, 6); x, y = x - ox, y - oy end
  elseif kind == "mackerel" then fish(30, 9)
  elseif kind == "tuna" then fish(54, 20)
  elseif kind == "turtle" then
    body({x - 22, y, x - 12, y - 14, x + 12, y - 14, x + 22, y, x + 12, y + 12, x - 12, y + 12})
    gfx.circle(math.floor(x + dir * 28), math.floor(y - 2), 7, 0, abyss == nil, 1)
    for _, s in ipairs({-1, 1}) do gfx.line(math.floor(x + 6 * dir), math.floor(y + s * 8), math.floor(x + 20 * dir), math.floor(y + s * 20), 0, 4) end
  elseif kind == "ray" then
    body({x + dir * 30, y, x, y - 26, x - dir * 26, y, x, y + 26})
    gfx.line(math.floor(x - dir * 26), math.floor(y), math.floor(x - dir * 70), math.floor(y + 6), abyss and 255 or 0, 1)
  elseif kind == "jelly" then
    local xy = {}
    for k = 0, 8 do local t = math.pi + k / 8 * math.pi; xy[#xy + 1] = x + math.cos(t) * 16; xy[#xy + 1] = y + math.sin(t) * 14 end
    body(xy)
    for k = -12, 12, 6 do local px, py = x + k, y; for s = 1, 4 do local nx, ny = px + math.sin(s + k) * 3, py + 8; gfx.line(math.floor(px), math.floor(py), math.floor(nx), math.floor(ny), abyss and 255 or 0, 1); px, py = nx, ny end end
  elseif kind == "angler" then
    fish(40, 26)
    local lx, ly = x + dir * 28, y - 26
    gfx.line(math.floor(x + dir * 10), math.floor(y - 12), math.floor(lx), math.floor(ly), abyss and 255 or 0, 1)
    gfx.circle(math.floor(lx), math.floor(ly), 8, 255, true); gfx.circle(math.floor(lx), math.floor(ly), 3, abyss and 255 or 0, true)
    for k = 0, 3 do gfx.line(math.floor(x + dir * 18), math.floor(y + 2 + k * 2), math.floor(x + dir * 22), math.floor(y + 6 + k * 2), 255, 1) end
  elseif kind == "squid" then
    body({x + dir * 45, y, x + dir * 20, y - 14, x - dir * 10, y - 10, x - dir * 10, y + 10, x + dir * 20, y + 14})
    for k = -3, 3 do
      local px, py = x - dir * 10, y + k * 3
      for s = 1, 6 do local nx, ny = px - dir * 9, py + math.sin(s * 0.9 + k) * 5 + k; gfx.line(math.floor(px), math.floor(py), math.floor(nx), math.floor(ny), abyss and 255 or 0, 2); px, py = nx, ny end
    end
  elseif kind == "gulper" then
    body({x + dir * 30, y - 18, x + dir * 40, y + 10, x + dir * 10, y + 6, x - dir * 40, y + 2, x - dir * 40, y - 2, x + dir * 10, y - 6})
    gfx.fill(math.floor(x + dir * 30), math.floor(y - 10), 3, 3, 255)
  elseif kind == "leviathan" then
    local xy = {}
    for k = 0, 20 do local t = k / 20; xy[#xy + 1] = x - dir * 110 + dir * 220 * t; xy[#xy + 1] = y - 30 * math.sin(t * math.pi) - 10 end
    for k = 20, 0, -1 do local t = k / 20; xy[#xy + 1] = x - dir * 110 + dir * 220 * t; xy[#xy + 1] = y + 20 * math.sin(t * math.pi) + 6 end
    body(xy)
    for k = 0, 4 do local ex = x + dir * (80 - k * 12); gfx.circle(math.floor(ex), math.floor(y - 14), (k == 0) and 6 or 3, 255, true) end
    for k = 0, 5 do
      local px, py = x - dir * (60 - k * 20), y + 14
      for s = 1, 6 do local nx, ny = px + math.sin(s + k) * 8, py + 14; gfx.line(math.floor(px), math.floor(py), math.floor(nx), math.floor(ny), 255, 3); px, py = nx, ny end
    end
  end
end

local function background(st)
  local z = ZONES[st.zone]
  local abyss = st.zone == 4
  if abyss then gfx.fill(0, OY, K.W, K.H - OY, 0)
  else
    -- depth bands get darker downward
    for i = 0, 5 do gfx.pattern(0, OY + 20 + i * 110, K.W, 110, math.min(14, (st.zone - 1) * 4 + i)) end
    if st.zone <= 2 then
      -- light rays from above: white wedges cut out of the dither
      for k = 0, 3 do
        local x0 = 60 + k * 120
        local xy = {x0, OY + 10, x0 + 30, OY + 10, x0 + 110, K.H, x0 + 50, K.H}
        gfx.poly(xy, 255, true); K.polyFill(xy, math.max(0, (st.zone - 1) * 3 + 1))
      end
    end
  end
  -- the surface and the boat
  gfx.fill(0, K.BAR, K.W, OY - K.BAR + 18, 255)
  for x = 0, K.W, 24 do gfx.line(x, OY + 14, x + 12, OY + 10, 0, 2); gfx.line(x + 12, OY + 10, x + 24, OY + 14, 0, 2) end
  gfx.poly({OX - 60, OY - 4, OX + 60, OY - 4, OX + 44, OY + 14, OX - 44, OY + 14}, 0, true)
  gfx.line(OX - 10, OY - 4, OX - 10, OY - 48, 0, 3); gfx.circle(OX - 10, OY - 56, 7, 0, true)
  gfx.line(OX - 10, OY - 40, OX + 8, OY - 30, 0, 3)
  if st.zone > 1 then
    gfx.text(string.rep("\u{2193}", st.zone - 1), OX + 70, OY - 40, {font = "symbols"})
  end
end

local function journal(st)
  gfx.text("\u{00B6}", 0, K.BAR + 10, {font = "fell_title", align = "center", width = K.W})
  for i, kind in ipairs(ORDER) do
    local col, row = (i - 1) % 2, (i - 1) // 2
    local x, y = 30 + col * 220, K.BAR + 90 + row * 130
    gfx.rect(x, y, 200, 116, 0, 1)
    local n = st.caught[kind] or 0
    if n > 0 then
      local s = kind == "leviathan" and 0.5 or 1
      silhouette(kind == "leviathan" and "gulper" or kind, x + 100, y + 50, 1, 10)
      if kind == "leviathan" then gfx.text("\u{2620}", x + 160, y + 10, {font = "symbols"}) end
      gfx.text(kind .. " \u{00D7}" .. n, x, y + 88, {font = "small", align = "center", width = 200})
    else gfx.text("?", x, y + 36, {font = "fell_title", align = "center", width = 200}) end
  end
end

return K.game{
  title = "Harpoon",
  enter = function(st, ctx, c)
    st.zone = st.zone or 1; st.caught = st.caught or {}
    if not c.fish then
      c.rnd = K.rng(sys.time())
      c.fish = {}
      for i = 1, 5 do c.fish[i] = spawnOne(st, c, c.rnd, true) end
      c.running = true; ctx.schedule(1000)
    end
  end,
  icons = function(st, c) return {{id = "journal", glyph = "\u{00B6}", on = c.journal, font = "symbols"}} end,
  onIcon = function(st, ctx, c, id)
    if id == "journal" then
      c.journal = not c.journal; c.idle = 0
      if not c.journal and not c.running then c.running = true; ctx.schedule(1000) end
      ctx.redraw("partial") return true
    end
  end,
  draw = function(st, ctx, c)
    if c.journal then journal(st) return end
    background(st)
    local abyss = st.zone == 4
    local ink = ZONES[st.zone].ink
    for _, f in ipairs(c.fish) do
      -- where it will be over the next three seconds
      for t = 0.5, 3, 0.5 do local px, py = pos(f, t); gfx.fill(math.floor(px) - 1, math.floor(py) - 1, 3, 3, abyss and 255 or 0) end
      silhouette(f.kind, f.x, f.y, f.dir, ink, abyss)
    end
    -- the line and harpoon
    local h = c.h
    if h then
      gfx.line(OX + 8, OY - 30, math.floor(h.x), math.floor(h.y), abyss and 255 or 0, 1)
      local dx, dy = h.dx, h.dy
      gfx.line(math.floor(h.x - dx * 26), math.floor(h.y - dy * 26), math.floor(h.x), math.floor(h.y), abyss and 255 or 0, 3)
      gfx.poly({math.floor(h.x + dx * 8), math.floor(h.y + dy * 8), math.floor(h.x - dy * 6), math.floor(h.y + dx * 6), math.floor(h.x + dy * 6), math.floor(h.y - dx * 6)}, abyss and 255 or 0, true)
      if h.hooked then K.burst(h.x, h.y, 22, 8, abyss and 255 or 0) end
    end
    local total = 0; for _, n in pairs(st.caught) do total = total + n end
    gfx.text(tostring(total), 12, K.BAR + 8, {font = "fell_sc"})
    if c.landed then K.banner(c.landed, 200, "fell_sc"); end
  end,
  input = function(st, ctx, c, g)
    if c.journal then return end
    if g.kind == "drag" and math.abs(g.y1 - g.y0) > 60 then
      local nz = K.clamp(st.zone + ((g.y1 > g.y0) and 1 or -1), 1, #ZONES)
      if nz ~= st.zone then
        st.zone = nz; c.fish = {}; c.h = nil
        for i = 1, 5 do c.fish[i] = spawnOne(st, c, c.rnd, true) end
        ctx.save(); ctx.redraw("full")
      end
      return
    end
    if g.kind ~= "tap" then return end
    c.landed = nil; c.idle = 0
    if c.h and c.h.hooked then c.h.reel = (c.h.reel or 0) + 1; ctx.redraw("fast") return end
    if c.h then return end
    local dx, dy = g.x - OX, g.y - OY
    local l = math.max(1, math.sqrt(dx * dx + dy * dy))
    c.h = {x = OX, y = OY, dx = dx / l, dy = dy / l, out = true, dist = 0}
    if not c.running then c.running = true; ctx.schedule(0) end
  end,
  tick = function(st, ctx, c)
    if c.journal then c.running = false return nil end
    -- the sea rests when nobody's fishing, to spare the battery
    c.idle = (c.idle or 0) + 1
    if c.idle > 45 and not c.h then c.running = false; ctx.redraw("partial") return nil end
    local h = c.h
    -- one second of the sea, in small steps, so the harpoon can meet what it leads
    local steps = 10
    for s = 1, steps do
      local dt = 1 / steps
      for _, f in ipairs(c.fish) do
        if not (h and h.hooked == f) then f.x = f.x + f.dir * f.v * dt; f.ph = f.ph + 1.3 * dt end
      end
      if h and h.out and not h.hooked then
        h.x = h.x + h.dx * SPEED * dt; h.y = h.y + h.dy * SPEED * dt; h.dist = h.dist + SPEED * dt
        for _, f in ipairs(c.fish) do
          local fx, fy = pos(f, 0)
          if math.abs(h.x - fx) < SPEC[f.kind].w / 2 + 6 and math.abs(h.y - fy) < 18 then
            f.hp = f.hp - 1
            if f.hp <= 0 then h.hooked = f else h.out = false end
            break
          end
        end
        if h.dist > 720 or h.y > K.H or h.x < 0 or h.x > K.W then h.out = false end
      end
    end
    if h and (h.hooked or not h.out) then
      -- reel in: a third of the way each second, faster with taps; big catches fight
      local pull = (h.hooked and SPEC[h.hooked.kind].w > 80) and 0.22 or 0.38
      pull = math.min(1, pull + (h.reel or 0) * 0.15); h.reel = 0
      h.x = h.x + (OX - h.x) * pull; h.y = h.y + (OY - h.y) * pull
      if h.hooked then h.hooked.x, h.hooked.y = h.x, h.y + 10 end
      if K.dist(h.x, h.y, OX, OY) < 40 then
        if h.hooked then
          local k = h.hooked.kind
          st.caught[k] = (st.caught[k] or 0) + 1
          c.landed = k
          for i, f in ipairs(c.fish) do if f == h.hooked then table.remove(c.fish, i) end end
          ctx.save()
        end
        c.h = nil
      end
    end
    -- drifters leave; new ones come in
    for i = #c.fish, 1, -1 do local f = c.fish[i]; if (f.dir > 0 and f.x > K.W + 120) or (f.dir < 0 and f.x < -120) then table.remove(c.fish, i) end end
    while #c.fish < 5 do c.fish[#c.fish + 1] = spawnOne(st, c, c.rnd, false) end
    c.ticks = (c.ticks or 0) + 1
    ctx.redraw((c.ticks % 15 == 0) and "partial" or "fast")
    return 1000
  end,
}
