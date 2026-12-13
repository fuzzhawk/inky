-- script: a card driven by a Lua module (games, animations, experiments). card.src names the module, which
-- returns a renderer table (see sys/lib/cards.lua); card.args is passed through as card.args.
local cards = require("cards")
local R = {}
local function mod(card, ctx)
  local m, err = cards.script(card.src or "?", ctx.dir)
  if not m then return cards.fallback(err) end
  return m
end
local function call(name, card, ctx, ...)
  local m = mod(card, ctx); local f = m[name]
  if f then return f(card, ctx, ...) end
end
R.chrome = true
function R.layout(card, ctx) return call("layout", card, ctx) or 1 end
function R.draw(card, ctx, page) return call("draw", card, ctx, page) end
function R.event(card, ctx, e) return call("event", card, ctx, e) end
function R.tick(card, ctx, now) return call("tick", card, ctx, now) end
function R.enter(card, ctx) return call("enter", card, ctx) end
function R.leave(card, ctx) return call("leave", card, ctx) end
function R.refresh(card, ctx) local m = mod(card, ctx); if type(m.refresh) == "function" then return m.refresh(card, ctx) end return m.refresh end
function R.chromeFor(card, ctx) local m = mod(card, ctx); return m.chrome ~= false end
return R
