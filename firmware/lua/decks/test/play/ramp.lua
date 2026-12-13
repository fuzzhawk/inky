-- ramp: a drawn grayscale chart, shown with the gray refresh (args.mode = "partial" to compare with dithering)
local R = {}
function R.refresh(card) return (card.args and card.args.mode) or "gray" end
function R.draw(card, ctx)
  local b = ctx.box
  gfx.text((card.args and card.args.mode == "partial") and "Dithered (1-bit)" or "Gray refresh (4 levels)", b.x, b.y, {font = ctx.style.heading})
  local y = b.y + 50
  for i = 0, b.w - 1 do gfx.line(b.x + i, y, b.x + i, y + 80, math.floor(i * 255 / (b.w - 1))) end
  y = y + 100
  for i = 0, 3 do gfx.fill(b.x + i * b.w // 4, y, b.w // 4, 80, i * 85) end
  y = y + 100
  for r = 140, 10, -10 do gfx.circle(b.x + b.w // 2, y + 150, r, 255 - r * 255 // 140, true) end
  gfx.text("Top: a smooth ramp. Middle: the four panel levels. The X4 Pro's grays are uneven (dark gray is close to black); images converted with tools/inkimg.py --gray account for that.",
           b.x, y + 320, {font = "small", width = b.w})
end
return R
