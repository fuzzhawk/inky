-- adventurer: roll up a wanderer the old way — 3d6 for each ability, in order, no rerolls — then a calling,
-- a thing they carry, an omen and a first rumour. Tap "roll again" for another.
local ui = require("ui")
local R = {}
local ABIL = {"Strength", "Dexterity", "Constitution", "Intelligence", "Wisdom", "Charisma"}
local CALLING = {
  "lamplighter turned thief", "defrocked astronomer", "hedge-witch's apprentice", "deserter from a border fort",
  "cartographer of places that move", "bell-ringer who heard the wrong bell", "ferryman's daughter", "grave-gardener",
  "travelling glass-grinder", "keeper of a closed lighthouse", "pilgrim who lost the road", "copyist of forbidden books",
}
local CARRY = {
  "a lantern that burns blue near water", "a key to no door yet found", "a map with one coastline missing",
  "a jar of moths, all facing north", "a bell with no clapper", "a deck of cards with a thirteenth suit",
  "a compass that points to the last person who lied to you", "a letter addressed to them, unopened, in their own hand",
  "a coin from a country that does not exist", "a candle stub that cannot be blown out", "a bone flute", "a mirror wrapped in black wool",
}
local OMEN = {
  "a crow followed them out of town", "they were born during an eclipse", "their shadow is a little late",
  "dogs will not meet their eyes", "they dream of the same staircase every night", "a stranger once called them by another name",
  "rain stops when they sing", "they have never been able to whistle", "bees trust them", "they were once declared dead, briefly",
}
local RUMOUR = {
  "A village to the east has rung its church bell at three every night this month. Nobody rings it.",
  "The river has given back a drowned man, dry, who will not say where he has been.",
  "A tower on the moor shows a light, though its stair fell in a hundred years ago.",
  "Someone is buying every mirror in the market town, and paying in old silver.",
  "The road through the forest is a mile longer than it was in spring.",
  "A child has been drawing a door, the same door, on every wall in the parish.",
  "The ferryman will not cross after dark any more, and will not say why.",
  "A library has received a book it lent out three hundred years ago.",
}
local function d6() return math.random(6) end
local function pick(t) return t[math.random(#t)] end
local function mod(s) return s <= 3 and -3 or s <= 5 and -2 or s <= 8 and -1 or s <= 12 and 0 or s <= 15 and 1 or s <= 17 and 2 or 3 end
local function roll(st)
  st.ab = {}; for i = 1, 6 do st.ab[i] = d6() + d6() + d6() end
  st.hp = math.max(1, d6() + mod(st.ab[3]))
  st.calling, st.carry, st.omen, st.rumour = pick(CALLING), pick(CARRY), pick(OMEN), pick(RUMOUR)
  st.n = (st.n or 0) + 1
end
function R.enter(card, ctx) if not ctx.state.ab then roll(ctx.state) end end
function R.refresh() return "full" end
function R.draw(card, ctx)
  local b, st = ctx.box, ctx.state
  local y = b.y
  gfx.text(card.title or "A Wanderer", b.x, y, {font = ctx.style.heading, align = "center", width = b.w}); y = y + 44
  local cw = b.w // 3
  for i = 1, 6 do
    local x = b.x + ((i - 1) % 3) * cw; local yy = y + ((i - 1) // 3) * 74
    gfx.rect(x + 6, yy, cw - 12, 66, 0, 1)
    gfx.text(ABIL[i]:sub(1, 3):upper(), x + 6, yy + 6, {font = "small", align = "center", width = cw - 12})
    local m = mod(st.ab[i])
    gfx.text(st.ab[i] .. (m ~= 0 and string.format("  (%+d)", m) or ""), x + 6, yy + 28, {font = ctx.style.heading, align = "center", width = cw - 12})
  end
  y = y + 154
  local function line(label, text)
    gfx.text(label, b.x, y, {font = "small", width = b.w})
    local _, h = gfx.text(text, b.x, y + 20, {font = ctx.style.body, width = b.w}); y = y + h + 28
  end
  line("CALLING  \u{2022}  " .. st.hp .. " HIT POINTS", st.calling:sub(1, 1):upper() .. st.calling:sub(2) .. ".")
  line("CARRIES", st.carry:sub(1, 1):upper() .. st.carry:sub(2) .. ".")
  line("OMEN", st.omen:sub(1, 1):upper() .. st.omen:sub(2) .. ".")
  line("THE FIRST RUMOUR", st.rumour)
  ui.button(b.x + b.w // 2 - 90, math.min(y, b.y + b.h - 50), 180, 46, "roll again", "roll")
end
function R.event(card, ctx, e)
  if e.type == "tap" and ui.hit(e.x, e.y) == "roll" then roll(ctx.state); ctx.redraw("partial") return true end
end
return R
