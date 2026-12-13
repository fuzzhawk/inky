-- sync: inky downloads new and updated decks from the deck feed itself (no phone needed, just Wi-Fi with internet).
-- One file per step, so the screen and the watchdog stay happy. A deck's deck.json is written last, so a deck
-- only appears once all its pictures have arrived; an interrupted sync leaves nothing half-shown.
local ui, app, decks = require("ui"), require("app"), require("decks")
local M = {}
M.DEFAULT_FEED = "https://fuzzhawk.github.io/inky/decks/index.json"

local function feedUrl() return sys.get("feed_url", M.DEFAULT_FEED) end
local function base(url) return (url:gsub("[^/]*$", "")) end
local function localBuild(id)
  local d = decks.readJson("decks/" .. id .. "/deck.json")
  return d and d.build
end

function M.new()
  local s = { name = "sync", refresh = "partial", phase = "start", lines = {}, done = 0, total = 0, bytes = 0 }
  local function say(m, level)
    s.lines[#s.lines + 1] = m; if #s.lines > 12 then table.remove(s.lines, 1) end
    if level == "error" then log.error(m) else log.info(m) end
  end

  function s:enter(resumed)
    if resumed then return end
    app.schedule(self, 0)
  end

  -- one unit of work per tick
  function s:tick()
    if self.phase == "start" then
      local st = net.status()
      if not st.on or st.ap then
        self.phase = "failed"; say("inky needs your home Wi-Fi (with internet) for this. Set it up from the phone app first.", "error")
        app.redraw("partial") return nil
      end
      local url = feedUrl(); say("reading the feed " .. url)
      local body, code = net.get(url .. "?t=" .. sys.time(), 256 * 1024)
      if not body or code ~= 200 then
        self.phase = "failed"; say("couldn't load the feed (" .. tostring(code) .. ")", "error") app.redraw("partial") return nil
      end
      local ok, feed = pcall(json.decode, body)
      if not ok or type(feed) ~= "table" or type(feed.decks) ~= "table" then
        self.phase = "failed"; say("the feed isn't valid: " .. tostring(feed), "error") app.redraw("partial") return nil
      end
      self.base = base(url); self.queue = {}
      for _, d in ipairs(feed.decks) do
        if type(d.id) == "string" and d.id:match("^[%w_%-]+$") and d.build ~= localBuild(d.id) then
          local files = {}
          for _, f in ipairs(d.files or {}) do if f.path ~= "deck.json" then files[#files + 1] = f end end
          files[#files + 1] = {path = "deck.json"}
          self.queue[#self.queue + 1] = {deck = d, files = files, i = 0}
          self.total = self.total + #files
        end
      end
      if #self.queue == 0 then self.phase = "done"; say("all decks are up to date") app.redraw("partial") return nil end
      local names = {}; for _, q in ipairs(self.queue) do names[#names + 1] = q.deck.title or q.deck.id end
      say(#self.queue .. " deck(s) to download: " .. table.concat(names, ", "))
      self.phase = "files"; app.redraw("partial")
      return 50
    elseif self.phase == "files" then
      local q = self.queue[1]
      if not q then
        self.phase = "done"; say("finished: " .. self.done .. " files, " .. (self.bytes // 1024) .. " KB")
        decks.list(true); app.redraw("partial") return nil
      end
      local id = q.deck.id
      if q.i == 0 then fs.remove("decks/" .. id, true); say((q.deck.title or id) .. "…") end
      q.i = q.i + 1
      local f = q.files[q.i]
      local url = self.base .. id .. "/" .. f.path
      local body, code
      for try = 1, 3 do
        body, code = net.get(url, 4 * 1024 * 1024)
        if body and code == 200 then break end
        log.warn("sync: " .. url .. " -> " .. tostring(code) .. " (try " .. try .. "/3)")
      end
      if not body or code ~= 200 then
        self.phase = "failed"; say("download failed: " .. id .. "/" .. f.path .. " (" .. tostring(code) .. ")", "error")
        app.redraw("partial") return nil
      end
      if not fs.write("decks/" .. id .. "/" .. f.path, body) then
        self.phase = "failed"; say("couldn't save " .. id .. "/" .. f.path .. " on the SD card", "error")
        app.redraw("partial") return nil
      end
      self.done = self.done + 1; self.bytes = self.bytes + #body
      if q.i >= #q.files then table.remove(self.queue, 1); say((q.deck.title or id) .. " \u{2713}") end
      -- redraw every few files: each refresh costs about half a second
      if self.done % 4 == 0 or q.i >= #q.files then app.redraw("fast") end
      return 20
    end
  end

  function s:draw()
    gfx.clear()
    gfx.text("Download decks", 0, 24, {font = "fell_title", align = "center", width = ui.W})
    local y = 110
    if self.total > 0 then
      local w = ui.W - 80
      gfx.rect(40, y, w, 18, 0, 2)
      gfx.fill(42, y + 2, math.floor((w - 4) * self.done / self.total), 14, 0)
      gfx.text(self.done .. " / " .. self.total .. " files", 40, y + 26, {font = "small"})
      y = y + 70
    end
    -- newest lines that fit above the button
    local hs, room, first = {}, ui.H - 140 - y, #self.lines + 1
    for i = #self.lines, 1, -1 do
      local _, h = gfx.measure(self.lines[i], {font = "body", width = ui.W - 80, lines = 3})
      if room - h - 8 < 0 then break end
      room = room - h - 8; hs[i] = h; first = i
    end
    for i = first, #self.lines do
      gfx.text(self.lines[i], 40, y, {font = "body", width = ui.W - 80, lines = 3}); y = y + hs[i] + 8
    end
    if self.phase == "done" or self.phase == "failed" then
      ui.button(40, ui.H - 120, ui.W - 80, 56, self.phase == "done" and "Done" or "Back", "back")
    else
      gfx.text("Downloading from " .. base(feedUrl()), 40, ui.H - 90, {font = "small", width = ui.W - 80})
    end
  end
  function s:event(e)
    if e.type == "tap" and ui.hit(e.x, e.y) == "back" then app.pop() return true end
    if e.type == "button" and e.name == "home" and self.phase ~= "done" and self.phase ~= "failed" then return true end   -- finish first
  end
  return s
end
return M
