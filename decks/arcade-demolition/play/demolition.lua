-- Demolition Postcard: bring a building down with exactly three charges. Tap blocks to place or lift charges,
-- then the plunger. The collapse comes back as a five-panel comic strip, rated by how neat the rubble is and
-- whether the neighbours were spared. Tap the strip to try again.
local K = dofile("decks/arcade/play/core.lua")
local P = dofile("decks/arcade/play/phys.lua")
local ui = require("ui")
local GROUND = 690
local KINDS = {"tower", "chimney", "bridge", "lighthouse"}
local HOUSE_L, HOUSE_R = 70, 410    -- the neighbours' walls: rubble past these lines hurts the score

local function build(c, kind)
  local w = P.world{gravity = 1300, iters = 8}
  c.w = w; c.kind = kind
  w:poly{x = 240, y = GROUND + 40, box = {1400, 80}, static = true, friction = 0.9, tag = "ground"}
  local function blk(x, y, bw, bh, tag) local b = w:poly{x = x, y = y, box = {bw, bh}, friction = 0.8, asleep = true, tag = tag or "block"}; return b end
  if kind == "tower" then
    local y = GROUND
    for f = 1, 7 do
      blk(190, y - 25, 14, 50); blk(240, y - 25, 14, 50); blk(290, y - 25, 14, 50)
      blk(240, y - 57, 126, 14, "slab")
      y = y - 64
    end
    blk(240, y - 12, 40, 24, "slab")
  elseif kind == "chimney" then
    local y, wd = GROUND, 70
    for f = 1, 14 do
      blk(240 + ((f % 2 == 0) and 1 or -1), y - 15, wd, 30, "brick")
      y = y - 30; wd = math.max(40, wd - 2)
    end
  elseif kind == "bridge" then
    for _, px in ipairs({150, 330}) do
      local y = GROUND
      for f = 1, 5 do blk(px, y - 20, 30, 40, "brick"); y = y - 40 end
    end
    for k = 0, 5 do blk(90 + k * 60, GROUND - 207, 60, 14, "slab") end
    for k = 0, 4 do blk(120 + k * 60, GROUND - 230, 16, 32) end
    for k = 0, 2 do blk(150 + k * 90, GROUND - 254, 92, 14, "slab") end
  else -- lighthouse
    local y, wd = GROUND, 90
    for f = 1, 10 do
      blk(240, y - 18, wd, 36, (f % 2 == 0) and "band" or "brick")
      y = y - 36; wd = wd - 5
    end
    blk(240, y - 6, 74, 12, "slab"); blk(222, y - 34, 10, 44); blk(258, y - 34, 10, 44)
    blk(240, y - 62, 60, 12, "slab"); blk(240, y - 80, 30, 24, "lamp")
  end
  c.top = GROUND
  for _, b in ipairs(w.bodies) do P.update(b); if b.tag ~= "ground" then c.top = math.min(c.top, b.miny) end end
end

local function drawWorld(c, s, ox, oy, charges, mode, list)
  for _, r in ipairs(list or c.w.bodies) do
    local b = list and r[1] or r
    if b.tag ~= "ground" and not b.gone then
      local style = ({slab = "solid", brick = 6, band = 12, lamp = "outline"})[b.tag] or 4
      P.draw(b, style, s, ox, oy, K)
      if charges and charges[b] then
        local cx, cy = math.floor(ox + b.x * s), math.floor(oy + b.y * s)
        if mode == "boom" then K.burst(cx, cy, math.floor(40 * s + 10), 14)
        else gfx.fill(cx - 7, cy - 5, 14, 10, 0); gfx.line(cx + 7, cy - 5, cx + 12, cy - 12, 0, 2); gfx.circle(cx + 13, cy - 13, 2, 0, true) end
      end
    end
  end
end

local function houses(s, ox, oy)
  -- the neighbours, left and right
  for _, hx in ipairs({0, HOUSE_R}) do
    local x, y, wd, ht = math.floor(ox + hx * s), math.floor(oy + (GROUND - 90) * s), math.floor(70 * s), math.floor(90 * s)
    gfx.fill(x, y, wd, ht, 255); gfx.rect(x, y, wd, ht, 0, 2)
    gfx.poly({x - 4, y, x + wd // 2, y - math.floor(36 * s), x + wd + 4, y}, 0, true)
    gfx.fill(x + wd // 4, y + ht // 3, math.max(3, wd // 5), math.max(3, ht // 4), 0)
    gfx.fill(x + wd // 2 + 2, y + ht // 3, math.max(3, wd // 5), math.max(3, ht // 4), 0)
  end
  gfx.line(math.floor(ox), math.floor(oy + GROUND * s), math.floor(ox + 480 * s), math.floor(oy + GROUND * s), 0, 2)
end

local function snapshot(c)
  local snap = {}
  for _, b in ipairs(c.w.bodies) do snap[#snap + 1] = {b, b.x, b.y, b.a, b.gone} end
  return snap
end
local function restore(snap) for _, r in ipairs(snap) do local b = r[1]; b.x, b.y, b.a, b.gone = r[2], r[3], r[4], r[5] end end

local function score(c)
  local minx, maxx, top, hurt = math.huge, -math.huge, GROUND, 0
  for _, b in ipairs(c.w.bodies) do
    if b.tag ~= "ground" and not b.gone then
      P.update(b)
      minx = math.min(minx, b.minx); maxx = math.max(maxx, b.maxx); top = math.min(top, b.miny)
      if b.maxx > HOUSE_R + 4 or b.minx < HOUSE_L - 4 then hurt = hurt + 1 end
    elseif b.gone then hurt = hurt + 1 end
  end
  local spread = maxx - minx
  local height = GROUND - top
  local stars = 3
  if height > (GROUND - c.top) * 0.45 then stars = stars - 1 end      -- it's still standing
  if spread > 260 then stars = stars - 1 end
  if hurt > 0 then stars = stars - 1 end
  return math.max(0, stars), spread, height, hurt
end

local PANELS = {
  {x = 6, y = 50, w = 232, h = 236}, {x = 242, y = 50, w = 232, h = 236},
  {x = 6, y = 292, w = 232, h = 236}, {x = 242, y = 292, w = 232, h = 236},
  {x = 6, y = 534, w = 232, h = 236}, {x = 242, y = 534, w = 232, h = 236},
}

return K.game{
  title = "Demolition",
  enter = function(st, ctx, c)
    st.kind = st.kind or 1
    if not c.w then build(c, KINDS[st.kind]); c.charges = {}; c.ncharges = 0 end
  end,
  icons = function(st, c)
    return {{id = "next", glyph = "\u{2726}"}}
  end,
  onIcon = function(st, ctx, c, id)
    if c.running then return true end
    if id == "next" then st.kind = st.kind % #KINDS + 1; build(c, KINDS[st.kind]); c.charges, c.ncharges, c.strip = {}, 0, nil; ctx.redraw("full") return true end
    if id == "plunger" then
      if c.ncharges == 0 then return true end
      c.running = 1; c.strip = {}
      c.strip[1] = snapshot(c)
      ctx.redraw("fast"); ctx.schedule(50)
      return true
    end
  end,
  draw = function(st, ctx, c)
    if c.strip and #c.strip >= 1 then
      -- the comic strip: zoom on the site
      local top = math.min(c.top - 30, GROUND - 300)
      local cropH = GROUND + 24 - top
      for i = 1, 6 do
        local p = PANELS[i]
        gfx.rect(p.x, p.y, p.w, p.h, 0, 3)
        local s = math.min(p.w / 400, p.h / cropH)
        local ox, oy = p.x + (p.w - 480 * s) / 2, p.y + p.h - (GROUND + 24) * s
        gfx.clip(p.x + 2, p.y + 2, p.w - 4, p.h - 4)
        if i <= 5 and c.strip[i] then
          restore(c.strip[i])
          houses(s, ox, oy)
          drawWorld(c, s, ox, oy, (i <= 2) and c.charges or nil, i == 2 and "boom" or nil, c.strip[i])
          if i == 2 then
            for b in pairs(c.charges) do
              local cx, cy = ox + b.x * s, oy + b.y * s
              for k = 0, 15 do local a = k * 0.39; gfx.line(math.floor(cx + math.cos(a) * 26), math.floor(cy + math.sin(a) * 26), math.floor(cx + math.cos(a) * 60), math.floor(cy + math.sin(a) * 60), 0, 1) end
            end
          elseif i == 3 or i == 4 then
            for _, r in ipairs(c.strip[i]) do
              local b = r[1]
              if b.tag ~= "ground" and not b.gone and (i == 3 or b.y > GROUND - 60) then K.dust(ox + b.x * s, oy + (b.y + 10) * s, 10, 4, i * 97 + b.id) end
            end
          end
        elseif i == 6 and c.result then
          gfx.clip()
          local stars, spread = c.result[1], c.result[2]
          local tx = p.x + p.w // 2
          for k = 1, 3 do
            local sx = tx - 70 + (k - 1) * 70
            gfx.text(k <= stars and "\u{2726}" or "\u{2727}", sx - 30, p.y + 40, {font = "symbols", align = "center", width = 60})
          end
          -- rubble ruler
          local rl = math.floor(math.min(200, spread * 0.5))
          gfx.line(tx - rl // 2, p.y + 140, tx + rl // 2, p.y + 140, 0, 3)
          gfx.line(tx - rl // 2, p.y + 130, tx - rl // 2, p.y + 150, 0, 2); gfx.line(tx + rl // 2, p.y + 130, tx + rl // 2, p.y + 150, 0, 2)
          if c.result[4] > 0 then gfx.text("\u{2639}", tx - 30, p.y + 168, {font = "symbols", align = "center", width = 60})
          else gfx.text("\u{263A}", tx - 30, p.y + 168, {font = "symbols", align = "center", width = 60}) end
        end
        gfx.clip()
      end
      return
    end
    -- placing charges
    houses(1, 0, 0)
    drawWorld(c, 1, 0, 0, c.charges)
    for k = 1, 3 do
      local x = 14 + (k - 1) * 26
      if k <= 3 - c.ncharges then gfx.fill(x, K.BAR + 12, 18, 12, 0) else gfx.rect(x, K.BAR + 12, 18, 12, 0, 1) end
    end
    if st.best and st.best[st.kind] then
      gfx.text(string.rep("\u{2726}", st.best[st.kind]), K.W - 120, K.BAR + 6, {font = "symbols", align = "right", width = 108})
    end
    -- the plunger
    local px, py = K.W // 2 - 40, GROUND + 18
    gfx.rrect(px, py + 30, 80, 44, 6, 0, c.ncharges > 0, 2)
    gfx.line(K.W // 2, py + 30, K.W // 2, py, 0, 4); gfx.fill(K.W // 2 - 30, py - 6, 60, 10, 0)
    ui.target(px - 20, py - 12, 120, 100, "plunger")
  end,
  input = function(st, ctx, c, g)
    if c.running then return end
    if c.strip then
      -- rebuild the same building with the same charges, so a retry is one tap away
      local ids = {}
      for b in pairs(c.charges) do ids[#ids + 1] = b.id end
      build(c, KINDS[st.kind]); c.charges = {}; c.strip, c.result = nil, nil
      for _, id in ipairs(ids) do c.charges[c.w.bodies[id]] = true end
      ctx.redraw("partial") return
    end
    if g.kind ~= "tap" then return end
    for _, b in ipairs(c.w.bodies) do
      if b.tag ~= "ground" then
        P.update(b)
        if g.x >= b.minx - 4 and g.x <= b.maxx + 4 and g.y >= b.miny - 4 and g.y <= b.maxy + 4 then
          if c.charges[b] then c.charges[b] = nil; c.ncharges = c.ncharges - 1
          elseif c.ncharges < 3 then c.charges[b] = true; c.ncharges = c.ncharges + 1 end
          ctx.redraw("fast") return
        end
      end
    end
  end,
  tick = function(st, ctx, c)
    if not c.running then return nil end
    sys.budget(sys.millis() + 3800)
    local w = c.w
    if c.running == 1 then
      -- the blast
      for b in pairs(c.charges) do
        for _, o in ipairs(w.bodies) do
          if o.tag ~= "ground" and not c.charges[o] then
            local d = K.dist(o.x, o.y, b.x, b.y)
            if d < 110 then
              local f = 520 * (1 - d / 110)
              o.vx = o.vx + (o.x - b.x) / math.max(d, 1) * f; o.vy = o.vy + (o.y - b.y) / math.max(d, 1) * f - 60
              o.w = o.w + (o.x > b.x and 3 or -3)
            end
          end
        end
      end
      c.strip[2] = snapshot(c)
      for b in pairs(c.charges) do b.gone = true; w:remove(b) end
      for _, o in ipairs(w.bodies) do P.wake(o) end
      w:run(0.35); c.strip[3] = snapshot(c)
      c.running = 2; ctx.redraw("fast") return 300
    elseif c.running == 2 then
      w:run(0.7); c.strip[4] = snapshot(c)
      c.running = 3; ctx.redraw("fast") return 300
    else
      w:run(3)
      c.strip[5] = snapshot(c)
      c.result = {score(c)}
      st.best = st.best or {}
      st.best[st.kind] = math.max(st.best[st.kind] or 0, c.result[1]); ctx.save()
      c.running = nil
      ctx.redraw("partial")
      return nil
    end
  end,
}
