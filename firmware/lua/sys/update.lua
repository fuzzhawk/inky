-- update: Software update. Shows what's installed and checks for updates on home Wi-Fi (the update manifest
-- published with every build), then downloads and installs them:
--   * firmware, when its native code changed (the firmware carries the matching system, so nothing else is needed)
--   * otherwise just the system package (scripts, fonts, web console): no firmware flash
-- Everything installed runs on trial and goes back by itself if it fails. The web console and the phone app can
-- install the same files over inky's own Wi-Fi. Format: docs/UPDATES.md.
local ui, app = require("ui"), require("app")
local M = {}
M.DEFAULT_URL = "https://fuzzhawk.github.io/inky/update/manifest.json"

local function base(url) return (url:gsub("[^/]*$", "")) end
local function rev(sysinfo) return string.format("%s r%d", sysinfo.version or "?", sysinfo.seq or 0) end

-- what an update manifest offers this device: "firmware", "system" or nil, and the file entry
function M.plan(st, man)
  if type(man) ~= "table" or type(man.seq) ~= "number" then return nil, nil, "the manifest isn't valid" end
  local fw = st.firmware
  local f = type(man.firmware) == "table" and man.firmware[fw.variant]
  if f and man.native and man.native ~= "" and man.native ~= fw.native and man.seq > (fw.seq or 0) then return "firmware", f end
  if (man.api or 0) > st.api then return nil, nil, "the new system needs newer firmware, but none is published for " .. fw.variant end
  if type(man.system) == "table" and man.seq > (st.system.seq or 0) then return "system", man.system end
  return nil, nil, "inky is up to date (" .. rev(st.system) .. ")"
end

function M.new()
  local s = { name = "update", refresh = "partial", phase = "idle", lines = {} }
  local function say(m, level) s.lines[#s.lines + 1] = m; if #s.lines > 6 then table.remove(s.lines, 1) end; if level == "error" then log.warn(m) else log.info(m) end end
  function s:enter(resumed) self.st = sys.update() end
  function s:draw()
    gfx.clear()
    gfx.text("Software update", 0, 22, {font = "fell_title", align = "center", width = ui.W})
    local st = self.st; local fw, sy = st.firmware, st.system
    local y = 96
    local function line(label, value, note)
      gfx.text(label, 30, y, {font = "small"}); local _, h = gfx.text(value, 30, y + 18, {font = "ui_bold", width = ui.W - 60}); y = y + 24 + h
      if note and note ~= "" then local _, h2 = gfx.text(note, 30, y, {font = "small", width = ui.W - 60}); y = y + h2 + 4 end
      y = y + 12
    end
    line("Firmware", string.format("%s r%d \u{00B7} %s \u{00B7} %s", fw.version, fw.seq, fw.build, fw.variant),
         (fw.trial_boots >= 0 and "on trial: confirmed after a healthy minute. " or "") .. (fw.note or ""))
    line("System", rev(sy) .. " \u{00B7} " .. (sy.source == "package" and ("installed package " .. sy.id) or "built into the firmware"),
         (st.trial and "on trial: confirmed after a healthy minute. " or "") .. (st.overrides > 0 and (st.overrides .. " single-file override(s) in sys/ or web/ change it. ") or "") .. (st.note or ""))
    gfx.line(30, y, ui.W - 30, y, 0); y = y + 16
    for _, l in ipairs(self.lines) do local _, h = gfx.text(l, 30, y, {font = "small", width = ui.W - 60}); y = y + h + 4 end
    if self.phase == "fetch" and self.total then
      local w = ui.W - 60; gfx.rect(30, y + 6, w, 16, 0); gfx.fill(30, y + 6, math.floor(w * math.min(1, self.got / math.max(1, self.total))), 16, 0)
    end
    local by = ui.H - 70
    local function btn(label, id) by = by - 62; ui.button(30, by, ui.W - 60, 52, label, id, {font = "small"}) end
    if self.phase ~= "fetch" then
      if st.overrides > 0 then btn("Move the overrides aside", "clear") end
      if sy.source == "package" or st.active ~= "" then btn(st.previous ~= "" and "Go back to the previous system" or "Go back to the firmware's system", "back") end
      if self.offer then btn("Install " .. self.kind .. " r" .. self.man.seq, "install") end
      btn("Check for updates", "check")
    end
  end
  function s:event(e)
    if e.type ~= "tap" or self.phase == "fetch" then return end
    local id = ui.hit(e.x, e.y)
    if id == "check" then self:check() return true end
    if id == "install" then self:install() return true end
    if id == "back" then local _, m = sys.rollback(self.st.previous ~= "" and "system" or "factory"); say(m) return true end
    if id == "clear" then
      local to = "backup/overrides-" .. sys.time()
      for _, d in ipairs({"sys", "web"}) do if fs.onsd(d) and fs.isdir(d) then fs.mkdir(to); fs.rename(d, to .. "/" .. d) end end
      say("overrides moved to " .. to); sys.reload() return true
    end
  end
  function s:check()
    self.offer = nil
    local nst = net.status()
    if not nst.on then gfx.clear(); gfx.text("Starting Wi-Fi\u{2026}", 0, 380, {font = "fell", align = "center", width = ui.W}); screen.show("partial"); sys.budget(30000); net.serve(true); nst = net.status(); self.wifi = true end
    if nst.ap then say("Checking needs your home Wi-Fi with internet (set it in Phone link). Or install from the web console or the phone app.", "error") app.redraw("partial") return end
    local url = sys.get("update_url", M.DEFAULT_URL); say("reading " .. url)
    sys.budget(30000)
    local body, code = net.get(url .. "?t=" .. sys.time(), 64 * 1024)
    if not body or code ~= 200 then say("couldn't read the update manifest (" .. tostring(code) .. ")", "error") app.redraw("partial") return end
    local ok, man = pcall(json.decode, body)
    if not ok then say("the update manifest isn't valid JSON", "error") app.redraw("partial") return end
    local kind, file, why = M.plan(self.st, man)
    if not kind then say(why) app.redraw("partial") return end
    self.offer, self.kind, self.man, self.file, self.base = true, kind, man, file, base(url)
    say(string.format("%s r%d is available (%s%s): %d KB", kind, man.seq, man.date or "", man.notes and (", " .. man.notes) or "", (file.size or 0) // 1024))
    app.redraw("partial")
  end
  function s:install()
    local dest = self.kind == "firmware" and "update/firmware.bin" or "update/system.zip"
    self.dest = dest; self.got, self.total = 0, self.file.size
    self.job = net.fetch(self.base .. self.file.file, dest, self.file.sha256)
    self.phase = "fetch"; say("downloading " .. self.file.file); app.schedule(self, 500); app.redraw("partial")
  end
  function s:tick()
    if self.phase ~= "fetch" then return nil end
    local j = net.job(self.job)
    if not j then self.phase = "idle" return nil end
    self.got = j.got; if j.total and j.total > 0 then self.total = j.total end
    if j.state == "running" then app.redraw("fast") return 700 end
    self.phase = "idle"
    if j.state == "error" then say("download failed: " .. tostring(j.error), "error") app.redraw("partial") return nil end
    say("downloaded; installing\u{2026}"); app.redraw("partial")
    if self.kind == "firmware" then
      local ok, err = sys.flash(self.dest, self.file.sha256)   -- restarts by itself when ok
      fs.remove(self.dest)
      if not ok then say("firmware refused: " .. tostring(err), "error") end
    else
      local ok, msg = sys.install(self.dest)
      fs.remove(self.dest)
      if ok then say("installed " .. msg .. "; starting it") sys.reload() else say("system refused: " .. tostring(msg), "error") end
    end
    self.st = sys.update(); app.redraw("partial") return nil
  end
  function s:leave() if self.wifi then net.serve(false) end end
  return s
end
return M
