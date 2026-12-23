-- Rooftop Courier: a parcel across the rooftops. The next three obstacles are in view; tap three moves in order
-- (jump a gap, slide under a pipe or a low drone, wall-run a wall, vault a barrier, or just run) and press Go.
-- The run plays out in one storyboard panel. A wrong move only stops you short, safe; the parcel always arrives.
-- Drones bob: low on one turn, high the next.
local K = dofile("decks/arcade/play/core.lua")
local ui = require("ui")
local MOVES = {"jump", "slide", "wall", "vault", "run"}
local NEED = {gap = "jump", pipe = "slide", wall = "wall", barrier = "vault"}
local ROOF = 560
local XS = {150, 280, 410}      -- where the three obstacles in view stand
local PER_BLOCK = 9

local function block(n)
  local r = K.rng(n * 6007 + 1)
  local obs = {}
  local kinds = {"gap", "pipe", "wall", "barrier", "drone"}
  for i = 1, PER_BLOCK do obs[i] = {k = kinds[r(#kinds)], h = r(0, 2) * 30, sign = r(4)} end
  return obs
end

local function need(o, turn)
  if o.k == "drone" then return ((turn + o.sign) % 2 == 0) and "slide" or "run" end
  return NEED[o.k]
end

local SIGNS = {"HOTEL", "NOODLE", "24H", "LIVE", "KARAOKE", "PAWN", "BAR", "OPEN"}

local function skyline(n)
  local r = K.rng(n * 17)
  for x = -10, K.W, 46 do
    local h = r(120, 300)
    gfx.pattern(x, ROOF - h, 42, h, 3); gfx.rect(x, ROOF - h, 42, h, 0, 1)
    for wy = ROOF - h + 12, ROOF - 20, 22 do for wx = x + 6, x + 34, 12 do if r() < 0.4 then gfx.fill(wx, wy, 6, 8, 255) end end end
    if r() < 0.3 then gfx.line(x + 21, ROOF - h, x + 21, ROOF - h - 30, 0, 1) end
  end
  -- neon: inverted boxes
  for k = 1, 3 do
    local s = SIGNS[r(#SIGNS)]
    local x, y = r(10, 360), r(K.BAR + 60, 300)
    local w = select(1, gfx.measure(s, {font = "ui_bold"})) + 16
    gfx.fill(x, y, w, 30, 0)
    gfx.text(s, x, y + 4, {font = "ui_bold", color = 255, align = "center", width = w})
    gfx.rect(x - 3, y - 3, w + 6, 36, 0, 1)
  end
end

local function obstacle(o, x, turn)
  if o.k == "gap" then
    gfx.fill(x - 30, ROOF, 60, K.H - ROOF - 120, 255)
    gfx.line(x - 30, ROOF, x - 30, K.H - 120, 0, 2); gfx.line(x + 30, ROOF, x + 30, K.H - 120, 0, 2)
  elseif o.k == "pipe" then
    gfx.fill(x - 40, ROOF - 70, 80, 14, 0); gfx.line(x - 34, ROOF - 56, x - 34, ROOF, 0, 3); gfx.line(x + 34, ROOF - 56, x + 34, ROOF, 0, 3)
  elseif o.k == "wall" then
    gfx.fill(x - 14, ROOF - 140, 28, 140, 0)
    gfx.fill(x + 14, ROOF, 50, K.H - ROOF - 120, 255); gfx.line(x + 64, ROOF, x + 64, K.H - 120, 0, 2)
  elseif o.k == "barrier" then
    gfx.rect(x - 26, ROOF - 34, 52, 34, 0, 2); for k = -20, 20, 10 do gfx.line(x + k, ROOF - 34, x + k + 8, ROOF, 0, 1) end
  elseif o.k == "drone" then
    local low = ((turn + o.sign) % 2 == 0)
    local y = low and ROOF - 64 or ROOF - 150
    gfx.fill(x - 16, y - 4, 32, 10, 0); gfx.line(x - 26, y - 8, x - 8, y - 8, 0, 2); gfx.line(x + 8, y - 8, x + 26, y - 8, 0, 2)
    gfx.circle(x, y + 10, 4, 255, true); gfx.circle(x, y + 10, 4, 0, false, 1)
    -- its next position, faint
    local ny = low and ROOF - 150 or ROOF - 64
    for k = -14, 14, 6 do gfx.fill(x + k, ny, 2, 2, 0) end
  end
end

local function moveIcon(m, cx, cy, col)
  col = col or 0
  if m == "jump" then gfx.line(cx - 16, cy + 10, cx, cy - 12, col, 3); gfx.line(cx, cy - 12, cx + 16, cy + 10, col, 3)
  elseif m == "slide" then gfx.line(cx - 18, cy + 8, cx + 18, cy + 8, col, 3); gfx.fill(cx - 18, cy - 10, 36, 5, col)
  elseif m == "wall" then gfx.fill(cx - 3, cy - 16, 6, 32, col); gfx.line(cx - 16, cy + 12, cx - 6, cy - 12, col, 3)
  elseif m == "vault" then gfx.rect(cx - 10, cy, 20, 12, col, 2); gfx.line(cx - 18, cy + 4, cx, cy - 14, col, 2); gfx.line(cx, cy - 14, cx + 18, cy + 4, col, 2)
  else gfx.line(cx - 18, cy, cx + 14, cy, col, 3); gfx.poly({cx + 18, cy, cx + 8, cy - 8, cx + 8, cy + 8}, col, true) end
end

-- poses along the run: {x, y, anim, frame}
local function storyboard(st, upto, failAt)
  local poses = {}
  local x = 40
  poses[#poses + 1] = {40, ROOF, "run", 0}
  for i = 1, upto do
    local o = st.obs[st.i + i - 1]
    local ox = XS[i]
    poses[#poses + 1] = {ox - 60, ROOF, "run", i * 2}
    if failAt == i then poses[#poses + 1] = {ox - 40, ROOF, "flinch", 1}; break end
    local m = st.plan[i]
    if m == "jump" then poses[#poses + 1] = {ox - 20, ROOF - 50, "jump", 2}; poses[#poses + 1] = {ox + 20, ROOF - 50, "jump", 3}; poses[#poses + 1] = {ox + 50, ROOF, "land", 1}
    elseif m == "slide" then poses[#poses + 1] = {ox - 10, ROOF, "kneel", 0}; poses[#poses + 1] = {ox + 30, ROOF, "kneel", 1}
    elseif m == "wall" then poses[#poses + 1] = {ox - 26, ROOF - 70, "jump", 2}; poses[#poses + 1] = {ox + 16, ROOF - 140, "jump", 3}; poses[#poses + 1] = {ox + 70, ROOF, "land", 1}
    elseif m == "vault" then poses[#poses + 1] = {ox, ROOF - 46, "jump", 1}; poses[#poses + 1] = {ox + 34, ROOF, "land", 1}
    else poses[#poses + 1] = {ox, ROOF, "run", 3}; poses[#poses + 1] = {ox + 30, ROOF, "run", 5} end
  end
  return poses
end

return K.game{
  title = "Rooftop Courier",
  enter = function(st, ctx, c)
    st.n = st.n or 1; st.i = st.i or 1; st.turn = st.turn or 0; st.delivered = st.delivered or 0
    st.obs = st.obs or block(st.n)
    c.plan = c.plan or {}
    st.plan = c.plan
  end,
  draw = function(st, ctx, c)
    local v = c.board and c.view or {i = st.i, turn = st.turn, obs = st.obs, n = st.n}
    skyline(v.n + v.i)
    -- the roofline
    gfx.fill(0, ROOF, K.W, K.H - ROOF - 120, 0)
    for x = 0, K.W, 30 do gfx.line(x, ROOF + 8, x, K.H - 120, 255, 1) end
    local left = #v.obs - v.i + 1
    for k = 1, math.min(3, left) do obstacle(v.obs[v.i + k - 1], XS[k], v.turn) end
    if left < 3 then
      -- the delivery door at the end of the block
      local dx = XS[left + 1] or K.W - 40
      gfx.fill(dx - 20, ROOF - 70, 40, 70, 255); gfx.rect(dx - 20, ROOF - 70, 40, 70, 0, 3); gfx.circle(dx + 10, ROOF - 34, 3, 0, true)
    end
    -- the courier: one pose, or the storyboard
    if c.board then
      for i, p in ipairs(c.board) do
        local last = i == #c.board
        if not last then
          -- speed lines behind each exposure
          for k = 0, 2 do gfx.line(math.floor(p[1]) - 50, math.floor(p[2]) - 20 - k * 12, math.floor(p[1]) - 22, math.floor(p[2]) - 20 - k * 12, 0, 1) end
        end
        K.sprite("courier", p[3], "E", p[4], p[1], p[2], 2)
      end
    else K.sprite("courier", "idle", "E", 0, 40, ROOF, 2) end
    -- parcel progress
    local pw = K.W - 120
    gfx.rect(60, K.BAR + 14, pw, 10, 0, 1); gfx.fill(60, K.BAR + 14, math.floor(pw * (st.i - 1) / PER_BLOCK), 10, 0)
    gfx.rect(K.W - 52, K.BAR + 8, 22, 20, 0, 2); gfx.line(K.W - 52, K.BAR + 18, K.W - 30, K.BAR + 18, 0, 1)
    gfx.text(tostring(st.delivered), 12, K.BAR + 6, {font = "fell_sc"})
    -- the plan slots and the move buttons
    local by = K.H - 116
    gfx.fill(0, by, K.W, 116, 255); gfx.line(0, by, K.W, by, 0, 2)
    for i = 1, 3 do
      local x = 10 + (i - 1) * 74
      gfx.rect(x, by + 8, 66, 44, 0, 2)
      if c.plan[i] then moveIcon(c.plan[i], x + 33, by + 30) end
    end
    ui.button(240, by + 8, 110, 44, "Go", "go", {selected = #c.plan == 3, font = "ui_bold"})
    ui.button(360, by + 8, 110, 44, "\u{2190}", "back", {font = "symbols"})
    for i, m in ipairs(MOVES) do
      local x = 8 + (i - 1) * 94
      gfx.rrect(x, by + 60, 86, 50, 8, 0, false, 2)
      moveIcon(m, x + 43, by + 85)
      ui.target(x, by + 58, 86, 54, "move", m)
    end
    if c.arrived then K.banner("\u{2713}", 240, "fell_title") end
  end,
  onIcon = function(st, ctx, c, id, data)
    if c.board then c.board = nil end
    if c.arrived then c.arrived = nil end
    if id == "move" then
      if #c.plan < 3 then c.plan[#c.plan + 1] = data end
      ctx.redraw("fast") return true
    end
    if id == "back" then c.plan[#c.plan] = nil; ctx.redraw("fast") return true end
    if id == "go" and #c.plan > 0 then
      local n = math.min(#c.plan, #st.obs - st.i + 1)
      local failAt
      for k = 1, n do
        if need(st.obs[st.i + k - 1], st.turn) ~= c.plan[k] then failAt = k; break end
      end
      c.board = storyboard(st, failAt or n, failAt)
      c.view = {i = st.i, turn = st.turn, obs = st.obs, n = st.n}
      st.i = st.i + (failAt and failAt - 1 or n)
      st.turn = st.turn + 1
      if st.i > #st.obs then
        st.delivered = st.delivered + 1; st.n = st.n + 1; st.i = 1; st.obs = block(st.n); c.arrived = true
      end
      c.plan = {}; st.plan = c.plan
      ctx.save(); ctx.redraw("partial")
      return true
    end
  end,
  input = function(st, ctx, c, g) if c.board then c.board = nil; ctx.redraw("fast") end end,
}
