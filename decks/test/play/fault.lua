-- fault: deliberately break something (tap to trigger) to check that inky survives and logs it.
-- args.kind: error | loop | memory | recursion | tickerror | image | json
local ui = require("ui")
local R = {}
local INFO = {
  error = {"Script error", "Raises an error while handling the tap. Expect: a short notice, an error line in the log, and this deck still works."},
  loop = {"Runaway loop", "Spins forever. Expect: the script watchdog stops it after about 4 seconds and logs it; the device keeps running."},
  memory = {"Memory hog", "Allocates until the script memory cap is hit. Expect: a 'not enough memory' error, logged; nothing else is affected."},
  recursion = {"Deep recursion", "Calls itself without end. Expect: a stack overflow error, logged."},
  tickerror = {"Error in an animation", "Starts a timer that fails on its first tick. Expect: the error is logged and the timer stops."},
  image = {"Missing picture", "Draws an image that does not exist. Expect: an error box in place of this card; the deck still works."},
  json = {"Corrupt data", "Parses broken JSON. Expect: a json error with the byte position."},
}
function R.draw(card, ctx)
  local b, k = ctx.box, (card.args and card.args.kind) or "error"
  local info = INFO[k] or {"Unknown fault", "?"}
  gfx.text("FAULT TEST", b.x, b.y, {font = "term_lg"})
  gfx.text(info[1], b.x, b.y + 50, {font = ctx.style.heading, width = b.w})
  gfx.text(info[2], b.x, b.y + 100, {font = ctx.style.body, width = b.w})
  if ctx.state.armed and k == "image" then gfx.image("decks/test/img/does-not-exist.ib", b.x, b.y + 300) end
  ui.button(b.x + 40, b.y + b.h - 140, b.w - 80, 64, "tap to trigger", "go")
  gfx.text("Errors so far: " .. log.counts().error, b.x, b.y + b.h - 50, {font = "small", align = "center", width = b.w})
end
function R.event(card, ctx, e)
  if e.type ~= "tap" or ui.hit(e.x, e.y) ~= "go" then return end
  local k = (card.args and card.args.kind) or "error"
  log.warn("fault test: " .. k)
  if k == "error" then error("deliberate test error")
  elseif k == "loop" then local n = 0; while true do n = n + 1 end
  elseif k == "memory" then local t = {}; for i = 1, 1e9 do t[i] = string.rep("x", 1000) .. i end
  elseif k == "recursion" then local function f(n) return f(n + 1) + 1 end; f(1)
  elseif k == "tickerror" then ctx.state.tick = true; ctx.schedule(100)
  elseif k == "image" then ctx.state.armed = true; ctx.redraw("partial")
  elseif k == "json" then json.decode('{"a": [1, 2,, 3]}') end
  return true
end
function R.tick(card, ctx)
  if ctx.state.tick then ctx.state.tick = false; error("deliberate error in a tick") end
end
return R
