-- sleep: the picture left on the screen while inky sleeps (e-paper keeps it without power)
local ui, art = require("ui"), require("art")
local M = {}
-- an Arcade game can claim the sleep screen (decks/arcade/play/core.lua K.setSleep). Each game is its own deck,
-- decks/arcade-<game>/; older builds kept them all in decks/arcade/play/.
local function arcade()
  local s = fs.read("state/arcade/sleep.json")
  if not s then return false end
  local ok, v = pcall(json.decode, s)
  if not ok or type(v) ~= "table" or type(v.game) ~= "string" or not v.game:match("^[%w_]+$") then return false end
  local path = "decks/arcade-" .. v.game .. "/play/" .. v.game .. ".lua"
  if not fs.exists(path) then path = "decks/arcade/play/" .. v.game .. ".lua" end
  if not fs.exists(path) then return false end
  local ok2, R = pcall(dofile, path)
  if not ok2 or type(R) ~= "table" or type(R.sleepDraw) ~= "function" then log.warn("sleep art: " .. tostring(R)); return false end
  if sys.budget then sys.budget(sys.millis() + 6000) end
  local ok3, err = pcall(R.sleepDraw, v.data or {})
  if not ok3 then log.warn("sleep art: " .. tostring(err)); gfx.target(); return false end
  return true
end

function M.draw()
  if arcade() then screen.show("full") return end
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
