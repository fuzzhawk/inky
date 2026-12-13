-- app: the screen stack and main loop. A screen is a table:
--   screen:enter()            pushed or returned to
--   screen:draw()             draw the whole screen with gfx (tap targets via ui.target)
--   screen:event(e) -> true   handle one input event (return true if handled)
--   screen:tick(now) -> ms    timed work (animations, games); return ms until the next tick, or nil
--   screen:leave()            popped
--   screen.refresh            preferred refresh for redraws ("auto" if unset)
-- Errors inside a screen are caught: the screen is replaced by an error page and the shell keeps running.
local ui = require("ui")
local app = { stack = {}, dirtyMode = nil, toastMsg = nil, toastUntil = 0, ticks = {} }

local function top() return app.stack[#app.stack] end
app.top = top

local function guard(scr, what, fn, ...)
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
  local msg = tostring(a)
  log.error((scr and scr.name or "screen") .. " " .. what .. " failed: " .. msg)
  if scr and not scr.isErrorPage then app.replaceWithError(scr, what, msg) end
end

function app.redraw(mode)
  -- keep the strongest requested refresh: full > gray > partial > auto > fast
  local rank = {fast = 1, auto = 2, partial = 3, gray = 4, full = 5}
  if not app.dirtyMode or (rank[mode or "auto"] or 2) > (rank[app.dirtyMode] or 2) then app.dirtyMode = mode or "auto" end
end
function app.push(scr)
  if not scr then return end
  local cur = top(); if cur and cur.pause then guard(cur, "pause", cur.pause, cur) end
  app.stack[#app.stack + 1] = scr
  if scr.enter then guard(scr, "enter", scr.enter, scr) end
  app.ticks[scr] = 0
  app.redraw(scr.enterRefresh or "auto")
end
function app.pop()
  if #app.stack <= 1 then return end
  local scr = table.remove(app.stack)
  if scr.leave then guard(scr, "leave", scr.leave, scr) end
  app.ticks[scr] = nil
  local cur = top(); if cur and cur.enter then guard(cur, "resume", cur.enter, cur, true) end
  app.redraw("auto")
end
function app.home()
  while #app.stack > 1 do app.pop() end
  app.redraw("full")
end
function app.replace(scr)
  local old = table.remove(app.stack)
  if old and old.leave then guard(old, "leave", old.leave, old) end
  app.push(scr)
end
function app.schedule(scr, ms) app.ticks[scr or top()] = sys.millis() + (ms or 0) end
function app.toast(msg, ms)
  app.toastMsg = msg; app.toastUntil = sys.millis() + (ms or 4000); app.redraw("partial")
end

-- error page: shown in place of a screen that failed
function app.replaceWithError(scr, what, msg)
  local page = {
    name = "error", isErrorPage = true, refresh = "partial",
    draw = function()
      gfx.clear()
      gfx.fill(0, 0, ui.W, 70, 0)
      gfx.text("Something went wrong", 24, 22, {font = "ui_bold", color = 255})
      local y = 96
      y = y + select(2, gfx.text((scr.name or "This screen") .. " failed while " .. what .. ".", 24, y, {font = "ui", width = ui.W - 48})) + 16
      y = y + select(2, gfx.text(msg, 24, y, {font = "mono", width = ui.W - 48, lines = 14})) + 20
      gfx.text("It has been written to the log (Settings \u{203A} Log). The rest of inky still works.", 24, y, {font = "small", width = ui.W - 48})
      ui.button(24, ui.H - 160, ui.W - 48, 56, "Back", "back")
      ui.button(24, ui.H - 92, ui.W - 48, 56, "Home", "home")
    end,
    event = function(self, e)
      if e.type == "tap" then
        local id = ui.hit(e.x, e.y)
        if id == "back" then app.pop() return true elseif id == "home" then app.home() return true end
      end
    end,
  }
  for i = #app.stack, 1, -1 do if app.stack[i] == scr then app.stack[i] = page; break end end
  app.ticks[scr] = nil; app.ticks[page] = 0
  app.redraw("partial")
end

-- global keys, after the screen had its chance
local function globalEvent(e)
  if e.type == "power" then sys.sleep() return true end
  if e.type == "button" and e.name == "home" then
    if #app.stack > 1 then app.pop() else app.redraw("full") end
    return true
  end
  if e.type == "wake" then app.redraw("full") return true end
end

local function render()
  local scr = top(); if not scr then return end
  local mode = app.dirtyMode; app.dirtyMode = nil
  ui.reset(); gfx.target(); gfx.clip()
  guard(scr, "drawing", scr.draw, scr)
  if app.dirtyMode then mode = app.dirtyMode; app.dirtyMode = nil; ui.reset(); gfx.clear(); guard(top(), "drawing", top().draw, top()) end
  if app.toastMsg then
    if sys.millis() < app.toastUntil then
      local _, th = gfx.measure(app.toastMsg, {font = "ui", width = ui.W - 80})
      local y = ui.H - th - 60
      gfx.rrect(20, y - 14, ui.W - 40, th + 28, 12, 0, true)
      gfx.text(app.toastMsg, 40, y, {font = "ui", color = 255, width = ui.W - 80})
    else app.toastMsg = nil end
  end
  if mode == "auto" or mode == nil then mode = scr.refresh or "auto" end
  screen.show(mode)
end

function app.step(events, now)
  for _, e in ipairs(events) do
    local scr = top()
    local handled = scr and scr.event and guard(scr, "handling " .. e.type, scr.event, scr, e)
    if not handled then globalEvent(e) end
  end
  -- timed work for the top screen
  local scr = top()
  local wake
  if scr and scr.tick then
    local due = app.ticks[scr] or 0
    if now >= due then
      local ms = guard(scr, "tick", scr.tick, scr, now)
      app.ticks[top()] = ms and (sys.millis() + ms) or math.huge
    end
    local nd = app.ticks[top()]
    if nd and nd ~= math.huge then wake = math.max(0, nd - sys.millis()) end
  end
  if app.toastMsg then
    local left = app.toastUntil - sys.millis()
    if left <= 0 then app.redraw("partial") else wake = math.min(wake or left, left) end
  end
  if app.dirtyMode then render() end
  if app.dirtyMode then wake = 0 end
  return wake
end
return app
