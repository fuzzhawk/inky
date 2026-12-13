-- sleep: the picture left on the screen while inky sleeps (e-paper keeps it without power)
local ui, art = require("ui"), require("art")
local M = {}
function M.draw()
  gfx.clear()
  local now = sys.time(); local day = math.floor(now / 86400)
  ui.frame("ornate")
  art.sigil(ui.W // 2 - 150, 150, 300, 300, {seed = "sleep" .. day})
  local ph = art.moonPhase(now)
  art.moon(ui.W // 2 - 30, 500, 60, 60, {phase = ph})
  gfx.text("inky is asleep", 0, 600, {font = "fell_title", align = "center", width = ui.W})
  gfx.text("press the power button to wake", 0, 660, {font = "fell_i", align = "center", width = ui.W})
  screen.show("full")
end
return M
