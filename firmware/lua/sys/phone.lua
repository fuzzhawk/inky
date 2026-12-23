-- phone: turn on Wi-Fi and the phone API so the inky app can sync decks, books and scripts.
local ui, app = require("ui"), require("app")
local M = {}
function M.new()
  local s = { name = "phone", refresh = "partial", started = false }
  function s:enter(resumed)
    if resumed then return end
    gfx.clear(); gfx.text("Starting Wi-Fi\u{2026}", 0, 380, {font = "fell", align = "center", width = ui.W}); screen.show("partial")
    sys.budget(30000)
    self.ok = net.serve(true); self.started = true
  end
  local function mode() return sys.get("wifi_mode", "own") end
  function s:draw()
    gfx.clear()
    gfx.text("Phone link", 0, 24, {font = "fell_title", align = "center", width = ui.W})
    local st = net.status()
    local y = 110
    if not self.ok then
      gfx.text("Wi-Fi could not start. Check the log for details.", 40, y, {font = "body", width = ui.W - 80})
      return
    end
    local lines
    if st.ap then
      lines = (mode() == "home" and ("Couldn't join " .. (st.ssid ~= "" and st.ssid or "the home network") .. ", so inky made its own network.\n\n") or "inky's own Wi-Fi is on.\n\n")
        .. "1. On your phone, join the Wi-Fi network \"inky-setup\". If the phone warns that it has no internet, choose to stay connected.\n"
        .. "2. In the inky app, tap Find inky and pair with the code below."
    else
      lines = "Connected to " .. (st.ssid ~= "" and st.ssid or "Wi-Fi") .. ".\n\nIn the inky app, on a phone on the same network, tap Find inky."
    end
    local _, h = gfx.text(lines, 40, y, {font = "body", width = ui.W - 80}); y = y + h + 30
    gfx.text("Address", 40, y, {font = "small"}); gfx.text(st.ip, 40, y + 20, {font = "term_lg"})
    gfx.text("Pairing code", 280, y, {font = "small"}); gfx.text(st.code, 280, y + 20, {font = "term_lg"})
    gfx.text("Web console: open http://" .. st.ip .. "/ in a browser on the same network.", 40, y + 66, {font = "small", width = ui.W - 80})
    local by = ui.H - 100
    if st.ssid ~= "" then
      by = by - 66
      ui.button(40, by, ui.W - 80, 52, mode() == "home" and "Use inky's own Wi-Fi instead" or ("Use " .. ui.shorten(st.ssid, 18) .. " instead"), "mode", {font = "small"})
    end
    if not st.ap then
      by = by - 66
      ui.button(40, by, ui.W - 80, 52, "Download decks here", "sync")   -- no phone needed: inky fetches the deck feed itself
    end
    gfx.text("inky stays awake while this page is open. Press Home to turn Wi-Fi off.", 40, ui.H - 80, {font = "small", width = ui.W - 80})
  end
  function s:event(e)
    if e.type ~= "tap" then return end
    local id = ui.hit(e.x, e.y)
    if id == "sync" then app.push(require("sync").new()) return true end
    if id == "mode" then
      sys.set("wifi_mode", mode() == "home" and "own" or "home")
      gfx.clear(); gfx.text("Switching Wi-Fi\u{2026}", 0, 380, {font = "fell", align = "center", width = ui.W}); screen.show("partial")
      sys.budget(30000); net.serve(false); self.ok = net.serve(true)
      log.info("Wi-Fi mode: " .. mode())
      app.redraw("partial") return true
    end
  end
  function s:tick() return 15000 end         -- keep the page fresh-ish (address can change in setup mode)
  function s:leave() net.serve(false) end
  return s
end
return M
