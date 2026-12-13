-- cards: loads card renderers. A renderer is a table (sys/cards/<type>.lua, or a script card's module):
--   r.layout(card, ctx) -> pages        how many pages the card needs (default 1)
--   r.draw(card, ctx, page)              draw into ctx.box (or the whole screen when r.chrome is false)
--   r.event(card, ctx, e) -> true        input (taps, and buttons/swipes if it wants them)
--   r.tick(card, ctx, now) -> ms         timed work: animations, game clocks; return ms until the next tick
--   r.enter(card, ctx) / r.leave(card, ctx)
--   r.refresh(card, ctx) -> mode         refresh used when the card appears ("auto", "full", "gray", ...)
--   r.chrome                             false: the card draws the whole screen (no header/footer)
local cards = {}
local cache = {}

local function fallback(msg)
  return {
    draw = function(card, ctx)
      local b = ctx.box
      gfx.fill(b.x, b.y, b.w, b.h, 255)   -- clear whatever the card drew before it failed
      gfx.rect(b.x, b.y, b.w, b.h, 0, 2)
      gfx.text("This card could not be shown", b.x + 20, b.y + 20, {font = "ui_bold", width = b.w - 40})
      gfx.text(msg, b.x + 20, b.y + 60, {font = "mono", width = b.w - 40, lines = 20})
    end,
  }
end
cards.fallback = fallback

function cards.get(t)
  t = t or "text"
  if cache[t] then return cache[t] end
  if not t:match("^[%w_]+$") then return fallback("bad card type '" .. t .. "'") end
  local path = "sys/cards/" .. t .. ".lua"
  if not fs.exists(path) then
    log.warn("unknown card type '" .. t .. "'")
    cache[t] = fallback("Unknown card type \"" .. t .. "\". Card types are listed in docs/DECK_FORMAT.md.")
    return cache[t]
  end
  local ok, r = pcall(dofile, path)
  if not ok or type(r) ~= "table" then
    log.error("card type " .. t .. ": " .. tostring(r))
    r = fallback(tostring(r))
  end
  cache[t] = r
  return r
end

-- script modules for type = "script": src relative to the deck folder, else sys/play/
local scripts = {}
function cards.script(src, dir)
  local cands = {}
  if src:match("^sys/") then cands = {src} else cands = {dir .. "/" .. src, "sys/play/" .. src, "sys/play/" .. src .. ".lua"} end
  for _, p in ipairs(cands) do
    if fs.exists(p) and not fs.isdir(p) then
      if scripts[p] then return scripts[p] end
      local ok, r = pcall(dofile, p)
      if not ok then return nil, tostring(r) end
      if type(r) ~= "table" then return nil, p .. " did not return a card table" end
      scripts[p] = r
      return r
    end
  end
  return nil, "script not found: " .. src
end
function cards.flush() cache = {}; scripts = {} end
return cards
