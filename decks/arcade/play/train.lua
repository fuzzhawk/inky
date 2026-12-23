-- Night Train: a slow northern journey seen from a compartment window. The scenery rolls past a panel a second,
-- telegraph poles keeping time: spruce forest, frozen lakes, open tundra, and the aurora at night. At each stop the
-- door lights up: step off, look around, take one thing home for the shelf above the window. The train always waits.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local WX, WY, WW, WH = 24, K.BAR + 64, K.W - 48, 400
local HORIZON = WY + 250
local PANEL = 120

local SCENES = {
  {k = "platform", things = {{"bench", 120, 640}, {"lantern", 330, 520, "lantern"}, {"kiosk", 250, 600, "ticket"}}},
  {k = "lake", things = {{"hole", 260, 660, "fish"}, {"hut", 100, 560}, {"stone", 380, 700, "stone"}}},
  {k = "forest", things = {{"spruce", 120, 600}, {"cone", 230, 700, "pinecone"}, {"deer", 360, 620}}},
  {k = "village", things = {{"house", 140, 560}, {"fence", 300, 650, "mitten"}, {"cat", 400, 690}}},
  {k = "camp", things = {{"tent", 160, 600}, {"reindeer", 330, 640, "bell"}, {"fire", 220, 700}}},
  {k = "cliff", things = {{"cairn", 120, 640}, {"birds", 300, 470, "feather"}, {"bench", 360, 690}}},
}

local function hash(n) n = (n * 1103515245 + 12345) % 2147483648; return n / 2147483648 end

local function biome(st, world)
  -- which country the train is in at a given world x
  local v = math.floor(world / 2400 + st.route * 3) % 5
  return ({"forest", "lake", "forest", "tundra", "lake"})[v + 1]
end

local function night(st) local p = (st.pos % 300) / 300; return p > 0.55, p end

local function spruce(x, base, h, col)
  for k = 0, 3 do
    local w = h * (0.45 - k * 0.09)
    local y = base - k * h * 0.22
    gfx.poly({math.floor(x - w), math.floor(y), math.floor(x), math.floor(y - h * 0.36), math.floor(x + w), math.floor(y)}, col, true)
  end
  gfx.fill(math.floor(x) - 1, math.floor(base), 3, math.floor(h * 0.08) + 2, col)
end

local function panorama(st)
  local isNight, phase = night(st)
  local scroll = st.pos * PANEL
  gfx.clip(WX, WY, WW, WH)
  -- sky
  if isNight then
    gfx.fill(WX, WY, WW, HORIZON - WY, 0)
    for i = 1, 40 do
      local sx = WX + math.floor(hash(i * 7 + st.route) * WW)
      local sy = WY + math.floor(hash(i * 13) * (HORIZON - WY - 60))
      gfx.fill(sx, sy, 1 + i % 2, 1 + i % 2, 255)
    end
    -- aurora: dithered curtains that ripple a little each panel
    local n = K.noise(st.route + 3)
    for x = WX, WX + WW, 3 do
      local wx = (x + scroll * 0.05) / 90
      local top = WY + 40 + math.floor(n(wx, st.pos * 0.08) * 70)
      local len = 40 + math.floor(n(wx * 2, 3 + st.pos * 0.05) * 120)
      for k = 0, 5 do
        local lvl = 4 + k * 2
        local y0 = top + math.floor(len * k / 6)
        gfx.pattern(x, y0, 3, math.max(1, math.floor(len / 6)), 16 - lvl)
      end
    end
  else
    gfx.fill(WX, WY, WW, HORIZON - WY, 255)
    if phase > 0.45 then gfx.pattern(WX, WY, WW, HORIZON - WY, math.floor((phase - 0.45) * 60), "dots") end
    for i = 0, 3 do
      local cx = WX + math.floor(((i * 170 - scroll * 0.1) % (WW + 160)) - 80)
      local cy = WY + 40 + i * 25
      gfx.ellipse(cx, cy, 40, 9, 0, false, 1); gfx.line(cx - 30, cy + 9, cx + 34, cy + 9, 0, 1)
    end
  end
  local ink = isNight and 255 or 0
  local back = isNight and 0 or 255
  -- far hills
  local n = K.noise(st.route + 11)
  local pts = {WX, HORIZON + 10}
  for x = WX, WX + WW, 8 do pts[#pts + 1] = x; pts[#pts + 1] = HORIZON - math.floor(n((x + scroll * 0.15) / 160, 1) * 70) end
  pts[#pts + 1] = WX + WW; pts[#pts + 1] = HORIZON + 10
  gfx.poly(pts, back, true); K.polyFill(pts, isNight and 12 or 4); gfx.poly(pts, ink, false, 1)
  -- the ground
  gfx.fill(WX, HORIZON, WW, WY + WH - HORIZON, back)
  -- middle distance: trees or ice, depending on the country
  local off = scroll * 0.55
  local t0 = math.floor((off - 40) / 46)
  for t = t0, t0 + math.ceil(WW / 46) + 2 do
    local world = t * 46
    local x = WX + world - off
    local b = biome(st, world / 0.55)
    if b == "forest" then spruce(x + hash(t) * 20, HORIZON + 30 + hash(t + 5) * 20, 60 + hash(t + 9) * 50, ink)
    elseif b == "lake" then
      gfx.line(math.floor(x), HORIZON + 24 + math.floor(hash(t) * 50), math.floor(x + 30), HORIZON + 24 + math.floor(hash(t) * 50), ink, 1)
      if hash(t + 2) < 0.2 then spruce(x, HORIZON + 14, 22, ink) end
    else
      if hash(t + 3) < 0.3 then gfx.ellipse(math.floor(x), HORIZON + 50, 10, 5, ink, true) end
      gfx.fill(math.floor(x), HORIZON + 40 + math.floor(hash(t) * 40), 2, 2, ink)
    end
  end
  -- the near embankment and the poles that keep time
  gfx.fill(WX, WY + WH - 60, WW, 60, back); gfx.pattern(WX, WY + WH - 60, WW, 60, isNight and 13 or 5, "dots")
  local pOff = scroll % 160
  for k = -1, 4 do
    local x = WX + k * 160 - pOff + 40
    gfx.fill(x, WY + 30, 5, WH - 60, ink); gfx.fill(x - 16, WY + 40, 37, 4, ink); gfx.fill(x - 12, WY + 56, 29, 3, ink)
    -- wires sag to the next pole
    for _, wy in ipairs({42, 58}) do
      local px, py = x, WY + wy
      for s = 1, 8 do local nx = x + s * 20; local ny = WY + wy + math.floor(math.sin(s / 8 * math.pi) * 16); gfx.line(px, py, nx, ny, ink, 1); px, py = nx, ny end
    end
  end
  gfx.clip()
end

local function station(st)
  -- through the window, when stopped: a platform and its sign
  local isNight = night(st)
  gfx.clip(WX, WY, WW, WH)
  gfx.fill(WX, WY + WH - 110, WW, 110, 255); gfx.pattern(WX, WY + WH - 110, WW, 110, 3, "hatch")
  gfx.line(WX, WY + WH - 110, WX + WW, WY + WH - 110, 0, 3)
  gfx.fill(WX + 150, WY + WH - 230, 6, 120, 0)
  gfx.fill(WX + 90, WY + WH - 270, 130, 46, 255); gfx.rect(WX + 90, WY + WH - 270, 130, 46, 0, 3)
  local sign = "stone"
  for _, t in ipairs(SCENES[st.scene].things) do if t[4] then sign = t[4] end end
  K.drawTrinket(sign, WX + 155, WY + WH - 247, 1)
  gfx.line(WX + 300, WY + WH - 110, WX + 300, WY + WH - 260, 0, 3); gfx.circle(WX + 300, WY + WH - 268, 10, isNight and 255 or 0, true); gfx.circle(WX + 300, WY + WH - 268, 10, 0, false, 2)
  gfx.clip()
end

local function interior(st, c)
  -- the shelf above the window, with what's been brought aboard
  gfx.fill(0, K.BAR, K.W, WY - K.BAR, 255)
  gfx.line(10, WY - 12, K.W - 10, WY - 12, 0, 3)
  for x = 20, K.W - 20, 40 do gfx.line(x, WY - 12, x + 10, WY - 4, 0, 1) end
  local tr = K.trinkets()
  local n = #tr
  for i = math.max(1, n - 12), n do
    K.drawTrinket(tr[i], 30 + (i - math.max(1, n - 12)) * 36, WY - 30, 0.9)
  end
  -- the window frame
  gfx.rrect(WX - 10, WY - 6, WW + 20, WH + 12, 22, 0, false, 8)
  gfx.rrect(WX - 2, WY, WW + 4, WH, 14, 0, false, 2)
  -- the table, a cup, the seat
  local ty = WY + WH + 30
  gfx.fill(40, ty, K.W - 80, 14, 0); gfx.fill(K.W // 2 - 6, ty + 14, 12, 120, 0)
  gfx.rrect(130, ty - 34, 34, 34, 6, 0, false, 3); gfx.circle(168, ty - 18, 8, 0, false, 2)
  for k = 0, 2 do local sx = 140 + k * 8; local sy = ty - 44; local shift = (math.floor(st.pos) + k) % 2 * 3; gfx.line(sx + shift, sy, sx - shift, sy - 14, 0, 1); gfx.line(sx - shift, sy - 14, sx + shift, sy - 26, 0, 1) end
  gfx.rect(300, ty - 26, 50, 26, 0, 2); gfx.line(304, ty - 18, 346, ty - 18, 0, 1)
  gfx.pattern(0, K.H - 110, K.W, 110, 4, "cross")
  -- the door: lit when the train is stopped
  local dx, dy = K.W - 110, K.H - 100
  gfx.rrect(dx, dy, 90, 90, 12, 255, true)
  gfx.rrect(dx, dy, 90, 90, 12, 0, st.stopped, 3)
  gfx.rect(dx + 26, dy + 14, 38, 60, st.stopped and 255 or 0, 2); gfx.circle(dx + 56, dy + 46, 3, st.stopped and 255 or 0, true)
  if st.stopped then ui.target(dx, dy, 90, 90, "door") end
  -- distance travelled, as a row of sleepers
  local k = math.floor(st.pos / 10)
  gfx.text(tostring(st.stops or 0), 20, K.H - 60, {font = "fell_sc"})
end

local function thing(name, x, y, taken)
  if name == "bench" then gfx.fill(x - 50, y - 30, 100, 8, 0); gfx.fill(x - 50, y - 50, 100, 6, 0); gfx.fill(x - 44, y - 30, 6, 30, 0); gfx.fill(x + 38, y - 30, 6, 30, 0)
  elseif name == "lantern" then gfx.line(x, y, x, y + 200, 0, 4); if not taken then K.drawTrinket("lantern", x, y - 12, 2) end
  elseif name == "kiosk" then gfx.rect(x - 40, y - 90, 80, 90, 0, 3); gfx.poly({x - 50, y - 90, x, y - 120, x + 50, y - 90}, 0, true); gfx.fill(x - 28, y - 70, 56, 26, 0); if not taken then K.drawTrinket("ticket", x, y - 20, 1.2) end
  elseif name == "hole" then gfx.ellipse(x, y, 40, 14, 0, true); gfx.ellipse(x, y, 30, 9, 255, false, 1); gfx.line(x + 30, y - 80, x, y, 0, 1); gfx.line(x + 30, y - 80, x + 46, y - 4, 0, 3); if not taken then K.drawTrinket("fish", x + 60, y + 30, 1.4) end
  elseif name == "hut" then gfx.rect(x - 50, y - 70, 100, 70, 0, 3); gfx.poly({x - 60, y - 70, x, y - 110, x + 60, y - 70}, 0, true); gfx.fill(x - 12, y - 40, 24, 40, 0)
  elseif name == "stone" then if not taken then K.drawTrinket("stone", x, y, 1.6) end
  elseif name == "spruce" then spruce(x, y, 260, 0)
  elseif name == "cone" then if not taken then K.drawTrinket("pinecone", x, y, 1.4) end
  elseif name == "deer" then gfx.ellipse(x, y - 50, 40, 18, 0, true); gfx.circle(x + 44, y - 80, 10, 0, true); gfx.line(x + 40, y - 66, x + 30, y - 50, 0, 6)
    for k = -1, 1, 2 do gfx.line(x + k * 26, y - 40, x + k * 28, y, 0, 4) end
    gfx.line(x + 46, y - 90, x + 36, y - 120, 0, 2); gfx.line(x + 40, y - 106, x + 26, y - 112, 0, 2); gfx.line(x + 50, y - 90, x + 62, y - 118, 0, 2)
  elseif name == "house" then gfx.rect(x - 70, y - 100, 140, 100, 0, 3); gfx.poly({x - 80, y - 100, x, y - 160, x + 80, y - 100}, 0, true); gfx.fill(x - 40, y - 70, 26, 26, 0); gfx.fill(x + 16, y - 60, 30, 60, 0); gfx.fill(x + 30, y - 160, 14, 40, 0)
  elseif name == "fence" then for k = -60, 60, 20 do gfx.fill(x + k, y - 60, 6, 60, 0) end; gfx.fill(x - 64, y - 44, 134, 5, 0); if not taken then K.drawTrinket("mitten", x + 10, y - 72, 1.4) end
  elseif name == "cat" then gfx.ellipse(x, y - 16, 22, 14, 0, true); gfx.circle(x - 22, y - 30, 10, 0, true); gfx.poly({x - 30, y - 36, x - 28, y - 48, x - 22, y - 38}, 0, true); gfx.poly({x - 16, y - 38, x - 14, y - 48, x - 10, y - 36}, 0, true); gfx.line(x + 20, y - 16, x + 34, y - 40, 0, 4)
  elseif name == "tent" then gfx.poly({x - 70, y, x, y - 150, x + 70, y}, 0, true); gfx.poly({x - 14, y, x, y - 50, x + 14, y}, 255, true); for k = -1, 1, 2 do gfx.line(x, y - 150, x + k * 20, y - 180, 0, 3) end
  elseif name == "reindeer" then
    gfx.ellipse(x, y - 50, 46, 22, 0, true); gfx.circle(x + 50, y - 76, 12, 0, true)
    for k = -1, 1, 2 do gfx.line(x + k * 28, y - 36, x + k * 30, y, 0, 5) end
    for k = -1, 1, 2 do gfx.line(x + 50, y - 86, x + 50 + k * 22, y - 124, 0, 3); gfx.line(x + 50 + k * 11, y - 105, x + 50 + k * 26, y - 104, 0, 2) end
    if not taken then gfx.line(x + 40, y - 66, x + 40, y - 50, 0, 1); K.drawTrinket("bell", x + 40, y - 40, 0.9) end
  elseif name == "fire" then for k = -2, 2 do gfx.line(x + k * 10, y, x - k * 10, y - 14, 0, 4) end; gfx.poly({x - 14, y - 12, x, y - 54, x + 14, y - 12}, 0, false, 2); gfx.poly({x - 6, y - 14, x, y - 34, x + 6, y - 14}, 0, true)
  elseif name == "cairn" then for k = 0, 4 do gfx.ellipse(x + (k % 2) * 6, y - 14 - k * 22, 30 - k * 5, 12, 0, true) end
  elseif name == "birds" then for k = 0, 5 do local bx, by = x - 60 + k * 26, y + (k % 3) * 16; gfx.line(bx - 10, by - 6, bx, by, 0, 2); gfx.line(bx, by, bx + 10, by - 6, 0, 2) end; if not taken then K.drawTrinket("feather", x + 40, y + 170, 1.4) end
  end
end

local function scene(st, c)
  local sc = SCENES[st.scene]
  local isNight = night(st)
  gfx.fill(0, K.BAR, K.W, 380, isNight and 0 or 255)
  if isNight then for i = 1, 30 do gfx.fill(math.floor(hash(i * 3) * K.W), K.BAR + math.floor(hash(i * 5) * 300), 2, 2, 255) end end
  gfx.fill(0, K.BAR + 380, K.W, K.H - K.BAR - 380, 255)
  gfx.line(0, K.BAR + 380, K.W, K.BAR + 380, 0, 2)
  if sc.k == "lake" then for k = 0, 8 do gfx.line(20 + k * 50, 520 + k % 3 * 40, 60 + k * 50, 530 + k % 3 * 40, 0, 1) end end
  for k = 0, 20 do gfx.fill(math.floor(hash(k + 40) * K.W), 450 + math.floor(hash(k + 70) * 300), 3, 1, 0) end
  for i, t in ipairs(sc.things) do
    thing(t[1], t[2], t[3], st.taken and t[4] ~= nil)
    if t[4] and not st.taken then ui.target(t[2] - 50, t[3] - 80, 100, 120, "take", i) end
  end
  -- the carriage door, to get back on
  gfx.fill(0, K.BAR + 120, 54, 360, 0); gfx.rect(8, K.BAR + 200, 38, 120, 255, 2); gfx.fill(14, K.BAR + 140, 26, 40, 255)
  ui.target(0, K.BAR + 120, 60, 360, "board")
  if st.taken then K.drawTrinket(st.taken, K.W - 60, K.BAR + 30, 1.2) end
end

return K.game{
  title = "Night Train",
  enter = function(st, ctx, c)
    st.pos = st.pos or 0; st.route = st.route or (sys.time() % 97); st.stops = st.stops or 0
    st.next = st.next or (st.pos + 20)
    if not st.stopped and not st.off and not c.running then c.running = true; ctx.schedule(1000) end
  end,
  icons = function(st, c) return {} end,
  onIcon = function(st, ctx, c, id, data)
    if id == "door" then st.off = true; st.taken = nil; ctx.save(); ctx.redraw("full") return true end
    if id == "board" then
      st.off = false; st.stopped = false; st.stops = st.stops + 1
      st.next = st.pos + 25 + math.floor(hash(st.stops + st.route) * 25)
      ctx.save(); ctx.redraw("full")
      if not c.running then c.running = true; ctx.schedule(1000) end
      return true
    end
    if id == "take" then
      local t = SCENES[st.scene].things[data]
      st.taken = t[4]; K.addTrinket({k = t[4], from = "train"})
      ctx.save(); ctx.redraw("partial") return true
    end
  end,
  draw = function(st, ctx, c)
    if st.off then scene(st, c) return end
    if st.stopped then panorama(st); station(st) else panorama(st) end
    interior(st, c)
  end,
  tick = function(st, ctx, c)
    if st.stopped or st.off then c.running = false return nil end
    st.pos = st.pos + 1
    if st.pos >= st.next then
      st.stopped = true
      st.scene = 1 + math.floor(hash(st.stops * 7 + st.route) * #SCENES) % #SCENES
      c.running = false; ctx.save(); ctx.redraw("partial")
      return nil
    end
    c.ticks = (c.ticks or 0) + 1
    if c.ticks % 20 == 0 then ctx.save() end
    ctx.redraw((c.ticks % 12 == 0) and "partial" or "fast")
    return 1000
  end,
}
