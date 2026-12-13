-- comic: a page of panels. layout = "1" "2" "2h" "3" "3r" "3v" "4" "5" "6" (or rows = {{1,1},{2,1}} with
-- relative widths, heights = {1,2}). Each panel: image or art, bg, caption, say (balloons), sfx.
-- Balloon: {text=, at="tl|tc|tr|ml|mc|mr|bl|bc|br", kind="speech|thought|shout|whisper|box", tail="left|right|none"}
local ui, art = require("ui"), require("art")
local R = {}
local LAYOUTS = {
  ["1"] = {{1}}, ["2"] = {{1}, {1}}, ["2h"] = {{1, 1}}, ["3"] = {{1}, {1, 1}}, ["3r"] = {{1, 1}, {1}},
  ["3v"] = {{1}, {1}, {1}}, ["4"] = {{1, 1}, {1, 1}}, ["2x2"] = {{1, 1}, {1, 1}}, ["5"] = {{1}, {1, 1}, {1, 1}},
  ["6"] = {{1, 1}, {1, 1}, {1, 1}}, ["3l"] = {{2, 1}, {1}}, ["4l"] = {{1}, {1, 2}, {1}},
}
local GUTTER = 12

local function rects(card, box)
  local n = #(card.panels or {})
  local rows = card.rows or LAYOUTS[tostring(card.layout or "")] or LAYOUTS[tostring(math.min(math.max(n, 1), 6))]
  local hw = card.heights or {}
  local tot = 0
  for i = 1, #rows do tot = tot + (hw[i] or 1) end
  local out, y = {}, box.y
  local avail = box.h - GUTTER * (#rows - 1)
  for i, row in ipairs(rows) do
    local rh = math.floor(avail * (hw[i] or 1) / tot)
    local wt = 0
    for _, w in ipairs(row) do wt = wt + w end
    local x, aw = box.x, box.w - GUTTER * (#row - 1)
    for j, w in ipairs(row) do
      local pw = (j == #row) and (box.x + box.w - x) or math.floor(aw * w / wt)
      out[#out + 1] = {x = x, y = y, w = pw, h = rh}
      x = x + pw + GUTTER
    end
    y = y + rh + GUTTER
  end
  return out
end

local BG = {black = 0, dark = 85, light = 170, white = 255}
local function background(p, r, seed)
  local bg = p.bg or "white"
  if BG[bg] then gfx.fill(r.x, r.y, r.w, r.h, BG[bg])
  elseif bg == "night" then gfx.fill(r.x, r.y, r.w, r.h, 0); art.stars(r.x, r.y, r.w, r.h, {color = 255, seed = seed})
  elseif bg == "hatch" then gfx.pattern(r.x, r.y, r.w, r.h, p.density or 4, "hatch")
  elseif bg == "cross" then gfx.pattern(r.x, r.y, r.w, r.h, p.density or 5, "cross")
  elseif bg == "dots" then gfx.pattern(r.x, r.y, r.w, r.h, p.density or 3, "dots")
  elseif bg == "fog" then gfx.pattern(r.x, r.y, r.w, r.h, p.density or 2, "bayer")
  elseif bg == "dusk" then
    for i = 0, 7 do gfx.pattern(r.x, r.y + i * r.h // 8, r.w, r.h // 8 + 1, 14 - i * 2, "bayer") end
  end
  return bg == "black" or bg == "night"
end

local function anchor(at, r, w, h)
  local m = 10
  local col = at:sub(2, 2); local row = at:sub(1, 1)
  local x = col == "l" and r.x + m or col == "r" and r.x + r.w - w - m or r.x + (r.w - w) // 2
  local y = row == "t" and r.y + m or row == "b" and r.y + r.h - h - m or r.y + (r.h - h) // 2
  return x, y
end

local function balloon(b, r, font, inverse)
  if type(b) == "string" then b = {text = b} end
  local kind = b.kind or "speech"
  -- at least ~170 px wide (or the whole panel) so narrow panels don't wrap one word per line
  local maxw = math.max(math.floor(r.w * (b.width or 0.62)), math.min(r.w - 12, 170))
  local tw, th = gfx.measure(b.text or "", {font = font, width = maxw - 28, align = "center"})
  if th > r.h - 16 and font ~= "small" then   -- too tall for the panel: drop to the small face
    font = "small"; tw, th = gfx.measure(b.text or "", {font = font, width = maxw - 28, align = "center"})
  end
  local w, h = math.min(maxw, tw + 28), th + 20
  local at = b.at or "tl"
  local x, y = anchor(at, r, w, h)
  local fg, paper = 0, 255
  if kind == "box" then        -- narration in a balloon slot
    gfx.fill(x, y, w, h, paper); gfx.rect(x, y, w, h, fg, 2)
  elseif kind == "thought" then
    gfx.rrect(x, y, w, h, math.min(h // 2, 28), paper, true); gfx.rrect(x, y, w, h, math.min(h // 2, 28), fg, false, 2)
    local tx = (b.tail == "right" or at:sub(2, 2) == "r") and x + w - 30 or x + 30
    local dir = at:sub(1, 1) == "b" and -1 or 1
    local ty = dir == 1 and y + h or y
    gfx.circle(tx, ty + dir * 12, 7, paper, true); gfx.circle(tx, ty + dir * 12, 7, fg, false, 2)
    gfx.circle(tx + 8, ty + dir * 26, 4, paper, true); gfx.circle(tx + 8, ty + dir * 26, 4, fg, false, 2)
  else
    local rad = kind == "shout" and 4 or 16
    gfx.rrect(x, y, w, h, rad, paper, true)
    if b.tail ~= "none" then
      local right = b.tail == "right" or (b.tail == nil and at:sub(2, 2) == "r")
      local down = at:sub(1, 1) ~= "b"
      local bx = right and x + w - 40 or x + 26
      local by = down and y + h - 2 or y + 2
      local tipx = right and bx + 26 or bx - 8
      local tipy = down and by + 26 or by - 26
      gfx.poly({bx, by, bx + 18, by, tipx, tipy}, paper, true)
      gfx.line(bx, by, tipx, tipy, fg, 2); gfx.line(bx + 18, by, tipx, tipy, fg, 2)
    end
    gfx.rrect(x, y, w, h, rad, fg, false, kind == "shout" and 4 or 2)
    if b.tail ~= "none" then   -- reopen the outline where the tail joins
      local right = b.tail == "right" or (b.tail == nil and at:sub(2, 2) == "r")
      local down = at:sub(1, 1) ~= "b"
      local bx = right and x + w - 40 or x + 26
      gfx.fill(bx + 2, down and y + h - 3 or y, 15, 4, paper)
    end
    if kind == "whisper" then gfx.rrect(x + 3, y + 3, w - 6, h - 6, rad, 170, false, 1) end
  end
  -- wrap at the measured width (not the narrower balloon) so the lines break exactly as measured
  gfx.text(b.text or "", x + (w - (maxw - 28)) // 2, y + 10, {font = font, width = maxw - 28, align = "center", color = fg})
end

local function caption(text, r, font, at)
  local maxw = r.w - 16
  local tw, th = gfx.measure(text, {font = font, width = maxw - 20})
  if th > r.h * 0.6 and font ~= "small" then   -- a long caption in a small panel: use the small face
    font = "small"; tw, th = gfx.measure(text, {font = font, width = maxw - 20})
  end
  local w, h = math.min(maxw, tw + 24), th + 16
  local x, y = r.x + 4, (at == "bottom") and (r.y + r.h - h - 4) or (r.y + 4)
  gfx.fill(x, y, w, h, 255); gfx.rect(x, y, w, h, 0, 2)
  gfx.text(text, x + 12, y + 8, {font = font, width = maxw - 20})
end

function R.draw(card, ctx)
  local b, st = ctx.box, ctx.style
  if card.title then
    local _, th = gfx.text(card.title, b.x, b.y, {font = st.heading, align = "center", width = b.w, lines = 1})
    b = {x = b.x, y = b.y + th + 10, w = b.w, h = b.h - th - 10}
  end
  local letter = card.lettering or st.letter or "ui"
  local cap = card.caption_font or st.caption
  for i, r in ipairs(rects(card, b)) do
    local p = (card.panels or {})[i]
    if p then
      gfx.clip(r.x, r.y, r.w, r.h)
      local dark = background(p, r, (ctx.card.id or "") .. i)
      if p.image then gfx.image(ctx.path(p.image), r.x, r.y, {w = r.w, h = r.h, fit = p.fit or "cover"}) end
      if p.art then
        local a = type(p.art) == "table" and p.art or {kind = p.art}
        local m = a.margin or 14
        local ax, ay, aw, ah = r.x + m, r.y + m, r.w - 2 * m, r.h - 2 * m
        if a.at == "left" then aw = aw // 2 elseif a.at == "right" then ax = ax + aw // 2; aw = aw // 2
        elseif a.at == "bottom" then ay = ay + ah // 3; ah = ah * 2 // 3 end
        art.draw(a.kind, ax, ay, aw, ah, {seed = a.seed or ((ctx.card.id or "") .. i), color = a.color or (dark and 255 or 0),
          phase = a.phase, facing = a.facing, lantern = a.lantern, lightning = a.lightning, open = a.open})
      end
      if p.sfx then
        -- a halo in the opposite colour keeps the sound readable over art and dithered backgrounds
        local o = {font = p.sfx_font or "term_lg", align = "center", width = r.w, color = dark and 0 or 255}
        local sy = r.y + r.h // 2 - 20
        for _, d in ipairs({{-2, 0}, {2, 0}, {0, -2}, {0, 2}, {-2, -2}, {2, 2}, {-2, 2}, {2, -2}}) do
          gfx.text(p.sfx, r.x + d[1], sy + d[2], o)
        end
        o.color = dark and 255 or 0
        gfx.text(p.sfx, r.x, sy, o)
      end
      if p.caption then caption(p.caption, r, cap, p.caption_at) end
      local says = p.say
      if type(says) == "string" or (type(says) == "table" and says.text) then says = {says} end
      for _, s in ipairs(says or {}) do balloon(s, r, letter, dark) end
      gfx.clip()
      if p.border ~= false then gfx.rect(r.x, r.y, r.w, r.h, 0, type(p.border) == "number" and p.border or 3) end
    end
  end
end
function R.refresh(card)
  for _, p in ipairs(card.panels or {}) do if p.gray then return "gray" end end
  return card.gray and "gray" or nil
end
return R
