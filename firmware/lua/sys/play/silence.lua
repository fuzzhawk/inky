-- silence: a performance of John Cage's 4'33" in the timings of the 1952 premiere (33", 2'40", 1'20").
-- Tap to begin; the screen changes only at the movement boundaries and once every 30 s, so the panel stays quiet too.
-- args.movements = "33,160,80" (seconds) to use other timings.
local ui = require("ui")
local R = {}
local NAMES = {"I", "II", "III"}
local function moves(card)
  local t = {}
  for n in tostring((card.args and card.args.movements) or "33,160,80"):gmatch("%d+") do t[#t + 1] = tonumber(n) end
  return t
end
local function fmt(s) return string.format("%d\u{2032}%02d\u{2033}", s // 60, s % 60) end
function R.enter(card, ctx) local st = ctx.state; if st.phase == "playing" then ctx.schedule(0) end end
function R.leave(card, ctx) local st = ctx.state; if st.phase == "playing" then st.phase = "ready"; st.t = 0; st.start = nil end end
function R.refresh() return "full" end
function R.tick(card, ctx, now)
  local st = ctx.state
  if st.phase ~= "playing" then return nil end
  local m = moves(card)
  -- count real time, not ticks: a slow refresh delays the next tick, and the piece must not run long
  now = now or sys.millis()
  st.start = st.start or now
  local was = st.t or 0
  st.t = (now - st.start) // 1000
  if st.t == was and st.t > 0 then return 1000 - (now - st.start) % 1000 end
  local acc, cur = 0, nil
  for i, d in ipairs(m) do acc = acc + d; if st.t < acc then cur = i break end end
  if not cur then st.phase = "done"; log.info("silence: the piece was performed"); ctx.redraw("full") return nil end
  if cur ~= st.cur then st.cur = cur; ctx.redraw("full")     -- the pianist closes and opens the lid
  elseif st.t // 30 ~= was // 30 then ctx.redraw("fast") end
  return 1000 - (now - st.start) % 1000
end
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.state
  local m = moves(card); local total = 0; for _, d in ipairs(m) do total = total + d end
  gfx.text(card.title or "4\u{2032}33\u{2033}", b.x, b.y, {font = ctx.style.title, align = "center", width = b.w})
  local y = b.y + 70
  for i, d in ipairs(m) do
    local on = st.phase == "playing" and st.cur == i
    gfx.rect(b.x + 40, y, b.w - 80, 70, 0, on and 3 or 1)
    gfx.text(NAMES[i] or tostring(i), b.x + 56, y + 18, {font = ctx.style.heading, width = 60})
    gfx.text("TACET", b.x, y + 20, {font = ctx.style.heading, align = "center", width = b.w})
    gfx.text(fmt(d), b.x + b.w - 56, y + 24, {font = "small", align = "right", width = 0})
    y = y + 86
  end
  y = y + 10
  if st.phase == "playing" then
    local left = total - (st.t or 0)
    gfx.text("Listen.  About " .. fmt(left - left % 30 + (left % 30 > 0 and 30 or 0)) .. " remain.", b.x, y, {font = ctx.style.body, align = "center", width = b.w})
    ui.button(b.x + b.w // 2 - 70, y + 50, 140, 46, "stop", "stop")
  elseif st.phase == "done" then
    gfx.text("End of the piece. What did you hear?", b.x, y, {font = ctx.style.body, align = "center", width = b.w})
    ui.button(b.x + b.w // 2 - 90, y + 50, 180, 46, "again", "go")
  else
    local _, th = gfx.text(card.prompt or "Sit still. Tap begin, and listen to the room.", b.x + 20, y, {font = ctx.style.body, align = "center", width = b.w - 40})
    ui.button(b.x + b.w // 2 - 90, y + (th or 30) + 16, 180, 46, "begin", "go")
  end
end
function R.event(card, ctx, e)
  if e.type ~= "tap" then return end
  local st, id = ctx.state, ui.hit(e.x, e.y)
  if id == "go" then st.phase = "playing"; st.t = 0; st.cur = 1; st.start = nil; ctx.schedule(0); ctx.redraw("full") return true end
  if id == "stop" then st.phase = "ready"; st.t = 0; st.start = nil; ctx.redraw("partial") return true end
end
return R
