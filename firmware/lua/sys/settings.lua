-- settings: light, sleep, refresh, system. Values live in settings.json on the SD card (sys.get / sys.set).
local ui, app = require("ui"), require("app")
local M = {}

local rows = {
  {key = "light", label = "Front light", kind = "num", min = 0, max = 100, step = 5, def = 0, apply = function(v) sys.light(v) end},
  {key = "warmth", label = "Warmth", kind = "num", min = 0, max = 100, step = 10, def = 70, apply = function(v) sys.light(sys.get("light", 0), v) end},
  {key = "sleep_min", label = "Sleep after (minutes)", kind = "num", min = 0, max = 120, step = 5, def = 20},
  {key = "full_every", label = "Full refresh every (pages)", kind = "num", min = 0, max = 50, step = 2, def = 12},
  {key = "gray", label = "Gray images (experimental)", kind = "bool", def = true},
}
local actions = {
  {"Phone link (Wi-Fi)", function() app.push(require("phone").new()) end},
  {"Software update", function() app.push(require("update").new()) end},
  {function() return "Home style: " .. (sys.get("skin", "cyber") == "classic" and "classic" or "cyberdeck") end,
   function() sys.set("skin", sys.get("skin", "cyber") == "classic" and "cyber" or "classic"); sys.reload() end},
  {"Log", function() app.push(require("logview").new()) end},
  {"About this device", function() app.push(M.about()) end},
  {"Reload scripts", function() sys.reload() end},
  {"Safe mode", function() sys.safemode("chosen in Settings") end},
  {"Restart", function() sys.restart() end},
}

function M.new()
  local s = { name = "settings", refresh = "partial" }
  function s:draw()
    gfx.clear()
    gfx.text("Settings", 0, 22, {font = "fell_title", align = "center", width = ui.W})
    local y = 92
    for i, r in ipairs(rows) do
      local v = sys.get(r.key, r.def)
      gfx.text(r.label, 30, y + 12, {font = "ui", width = 260, lines = 1})
      if r.kind == "bool" then
        ui.button(ui.W - 150, y, 120, 46, v and "on" or "off", "toggle", {data = i, selected = v})
      else
        ui.button(ui.W - 210, y, 50, 46, "\u{2013}", "dec", {data = i})
        gfx.text(tostring(v), ui.W - 160, y + 12, {font = "ui_bold", align = "center", width = 70})
        ui.button(ui.W - 80, y, 50, 46, "+", "inc", {data = i})
      end
      y = y + 60
    end
    y = y + 14; gfx.line(30, y, ui.W - 30, y, 0); y = y + 18
    for i, a in ipairs(actions) do
      local col, row = (i - 1) % 2, (i - 1) // 2
      local label = type(a[1]) == "function" and a[1]() or a[1]
      ui.button(30 + col * (ui.W - 60) // 2 + (col == 1 and 6 or 0), y + row * 62, (ui.W - 60) // 2 - 6, 52, label, "act", {data = i, font = "small"})
    end
    local used, peak, limit = sys.mem()
    gfx.text(string.format("inky %s \u{00B7} build %s \u{00B7} scripts %d/%d KB", sys.version(), select(2, sys.version()), used // 1024, limit // 1024),
             30, ui.H - 34, {font = "small", width = ui.W - 60, lines = 1})
  end
  function s:event(e)
    if e.type ~= "tap" then return end
    local id, i = ui.hit(e.x, e.y)
    if id == "inc" or id == "dec" then
      local r = rows[i]; local v = sys.get(r.key, r.def)
      v = ui.clamp(v + (id == "inc" and r.step or -r.step), r.min, r.max)
      if r.key == "light" or r.key == "warmth" then if r.apply then r.apply(v) end else sys.set(r.key, v) end
      app.redraw("fast") return true
    elseif id == "toggle" then local r = rows[i]; sys.set(r.key, not sys.get(r.key, r.def)); app.redraw("partial") return true
    elseif id == "act" then actions[i][2]() return true end
  end
  return s
end

function M.about()
  local s = { name = "about", refresh = "partial" }
  function s:draw()
    gfx.clear()
    gfx.text("About", 0, 22, {font = "fell_title", align = "center", width = ui.W})
    local st, used, peak, limit = sys.stats(), sys.mem()
    local scr, counts = screen.stats(), log.counts()
    local pct, chg = sys.battery()
    local lines = {
      "inky " .. table.concat({sys.version()}, " \u{00B7} build "),
      (function() local u = sys.update(); return "system " .. u.system.version .. " r" .. u.system.seq .. (u.system.source == "package" and (" (package " .. u.system.id .. ")") or " (built in)") .. " \u{00B7} API " .. u.api end)(),
      "battery " .. pct .. "%" .. (chg and " (charging)" or ""),
      "up " .. st.uptime .. " s \u{00B7} boot #" .. st.boots .. " \u{00B7} last reset: " .. st.reset,
      string.format("scripts %d KB (peak %d, cap %d)", used // 1024, peak // 1024, limit // 1024),
      string.format("heap %d KB \u{00B7} PSRAM %d KB free", st.heap // 1024, st.psram // 1024),
      string.format("image cache %d KB \u{00B7} canvases %d KB", st.image_cache // 1024, st.canvas_bytes // 1024),
      string.format("refreshes: %d full, %d partial, %d fast, %d gray (last %d ms)", scr.full, scr.partial, scr.fast, scr.gray, scr.last_ms),
      string.format("log: %d errors, %d warnings, %d script errors", counts.error + counts.fatal, counts.warn, st.script_errors),
      "SD card " .. (st.sd and "mounted" or "MISSING") .. (st.factory_only and " \u{00B7} factory scripts only" or ""),
    }
    local y = 96
    for _, l in ipairs(lines) do local _, h = gfx.text(l, 30, y, {font = "ui", width = ui.W - 60}); y = y + h + 10 end
    local crash = log.crash()
    if crash then y = y + 10; gfx.text("Last crash:\n" .. crash, 30, y, {font = "small", width = ui.W - 60, lines = 10}) end
  end
  return s
end
return M
