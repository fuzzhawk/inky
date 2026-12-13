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
  function s:draw()
    gfx.clear()
    gfx.text("Phone link", 0, 24, {font = "fell_title", align = "center", width = ui.W})
    local st = net.status()
    local y = 120
    if not self.ok then
      gfx.text("Wi-Fi could not start. Check the log for details.", 40, y, {font = "body", width = ui.W - 80})
    else
      local lines
      if st.ap then
        lines = "No saved network was reachable, so inky made its own.\n\n1. On your phone, join the Wi-Fi network \"inky-setup\".\n2. Open the inky app and tap Find device.\n3. In the app, enter your home Wi-Fi so next time inky joins it directly."
      else
        lines = "Connected to " .. (st.ssid ~= "" and st.ssid or "Wi-Fi") .. ".\n\nOpen the inky app on a phone on the same network and tap Find device."
      end
      local _, h = gfx.text(lines, 40, y, {font = "body", width = ui.W - 80}); y = y + h + 40
      gfx.text("Address", 40, y, {font = "small"}); gfx.text(st.ip, 40, y + 20, {font = "term_lg"}); y = y + 80
      do
        gfx.text("Pairing code", 40, y, {font = "small"})
        gfx.text(st.code, 0, y + 24, {font = "term_lg", align = "center", width = ui.W})
        y = y + 90
      end
      gfx.text("The device stays awake while this page is open. Press Home to turn Wi-Fi off.", 40, ui.H - 90, {font = "small", width = ui.W - 80})
    end
  end
  function s:tick() return 15000 end         -- keep the page fresh-ish (address can change in setup mode)
  function s:leave() net.serve(false) end
  return s
end
return M
