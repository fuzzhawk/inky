-- ui: shared drawing helpers, tap targets and the house styles. Immediate mode: screens redraw everything and
-- register tap targets while drawing; ui.hit(x, y) finds the target under a tap.
local ui = {}
local W, H = gfx.W, gfx.H
ui.W, ui.H = W, H

---------------------------------------------------------------- tap targets
local targets = {}
function ui.reset() targets = {} end
function ui.target(x, y, w, h, id, data)
  targets[#targets + 1] = {x = x, y = y, w = w, h = h, id = id, data = data}
end
-- centre of the last target registered with this id (and data, if given): for tests and scripted taps
function ui.find(id, data)
  for i = #targets, 1, -1 do
    local t = targets[i]
    if t.id == id and (data == nil or t.data == data) then return t.x + t.w // 2, t.y + t.h // 2 end
  end
end
function ui.hit(x, y)
  for i = #targets, 1, -1 do
    local t = targets[i]
    if x >= t.x - 6 and x < t.x + t.w + 6 and y >= t.y - 6 and y < t.y + t.h + 6 then return t.id, t.data, t end
  end
end
function ui.targets() return targets end

---------------------------------------------------------------- styles
-- A style is a set of fonts plus a frame. Decks pick one with `style:`; cards can override fonts.
ui.styles = {
  manuscript = { title = "fell_title", heading = "fell_sc", body = "fell", italic = "fell_i", small = "small", caption = "fell_i",
                 frame = "ornate", mark = "\u{2766}" },
  gothic     = { title = "fraktur_title", heading = "fraktur", body = "body", italic = "body_i", small = "small", caption = "body_i",
                 frame = "double", mark = "\u{2720}" },
  terminal   = { title = "term_lg", heading = "term_lg", body = "term", italic = "term", small = "mono", caption = "term",
                 frame = "terminal", mark = "\u{25A0}" },
  cabinet    = { title = "type_lg", heading = "type_lg", body = "type", italic = "type", small = "small", caption = "type",
                 frame = "label", mark = "\u{2042}" },
  inscription= { title = "cinzel_title", heading = "cinzel", body = "body", italic = "body_i", small = "small", caption = "body_i",
                 frame = "rule", mark = "\u{2726}" },
  classic    = { title = "garamond_title", heading = "body_b", body = "body", italic = "body_i", small = "small", caption = "body_i",
                 frame = "rule", mark = "\u{2767}" },
  plain      = { title = "title", heading = "ui_bold", body = "ui", italic = "ui", small = "small", caption = "small",
                 frame = "none", mark = "\u{2022}" },
}
ui.styles.default = ui.styles.classic
function ui.style(name, overrides)
  local base = ui.styles[name or "classic"] or ui.styles.classic
  if not overrides then return base end
  local s = {}
  for k, v in pairs(base) do s[k] = v end
  for k, v in pairs(overrides) do s[k] = v end
  return s
end

---------------------------------------------------------------- primitives
function ui.text(s, x, y, opts) return gfx.text(s or "", x, y, opts) end
function ui.center(s, y, font, color, x, w)
  return gfx.text(s or "", x or 0, y, {font = font, color = color, align = "center", width = w or W})
end
function ui.lineh(font) return (gfx.font(font)) or 20 end

-- a decorative divider: ─── ❦ ───
function ui.divider(y, mark, x, w, color)
  x, w, color = x or 60, w or (W - 120), color or 0
  local cx = x + w // 2
  if mark then
    local mw = gfx.measure(mark, {font = "symbols"})
    gfx.line(x, y, cx - mw // 2 - 10, y, color)
    gfx.line(cx + mw // 2 + 10, y, x + w, y, color)
    gfx.text(mark, cx - mw // 2, y - 17, {font = "symbols", color = color})
  else
    gfx.line(x, y, x + w, y, color)
  end
end

-- page frames for the styles
function ui.frame(kind, x, y, w, h)
  x, y, w, h = x or 0, y or 0, w or W, h or H
  if kind == "ornate" then
    gfx.rect(x + 10, y + 10, w - 20, h - 20, 0, 3)
    gfx.rect(x + 18, y + 18, w - 36, h - 36, 0, 1)
    for _, c in ipairs({{x + 14, y + 14}, {x + w - 15, y + 14}, {x + 14, y + h - 15}, {x + w - 15, y + h - 15}}) do
      gfx.fill(c[1] - 7, c[2] - 7, 14, 14, 255); gfx.circle(c[1], c[2], 6, 0, true); gfx.circle(c[1], c[2], 3, 255, true)
    end
  elseif kind == "double" then
    gfx.rect(x + 8, y + 8, w - 16, h - 16, 0, 2); gfx.rect(x + 14, y + 14, w - 28, h - 28, 0, 1)
  elseif kind == "label" then
    gfx.rrect(x + 10, y + 10, w - 20, h - 20, 14, 0, false, 2)
  elseif kind == "terminal" then
    gfx.rect(x + 6, y + 6, w - 12, h - 12, 0, 1)
  elseif kind == "rule" then
    gfx.line(x + 30, y + 14, x + w - 30, y + 14, 0); gfx.line(x + 30, y + h - 15, x + w - 30, y + h - 15, 0)
  end
end

-- the page furniture shared by the deck viewer and the shell: title strip and footer
function ui.statusline(y, left, right, font)
  font = font or "small"
  if left then gfx.text(left, 24, y, {font = font, lines = 1, width = W - 150}) end
  if right then gfx.text(right, W - 24, y, {font = font, align = "right", width = 0}) end
end
function ui.clock()
  local d = sys.date()
  if not d.valid then return "" end
  return string.format("%d:%02d", d.hour, d.min)
end
function ui.battery()
  local pct, chg = sys.battery()
  return (chg and "\u{26A1}" or "") .. pct .. "%"
end

-- a framed button; registers a tap target
function ui.button(x, y, w, h, label, id, opts)
  opts = opts or {}
  local sel, font = opts.selected, opts.font or "ui"
  gfx.rrect(x, y, w, h, opts.radius or 10, 0, sel, 2)
  local lh = ui.lineh(font)
  gfx.text(label, x, y + (h - lh) // 2, {font = font, color = sel and 255 or 0, align = "center", width = w, lines = 1})
  ui.target(x, y, w, h, id, opts.data)
end

-- dots that show position inside a group: ● ○ ○
function ui.dots(n, i, cx, y, r)
  r = r or 4
  if n <= 1 then return end
  local gap = r * 4
  if n > 14 then
    gfx.text(i .. " / " .. n, cx, y - 8, {font = "small", align = "center", width = 0})
    return
  end
  local x0 = cx - (n - 1) * gap // 2
  for k = 1, n do gfx.circle(x0 + (k - 1) * gap, y, r, 0, k == i) end
end

---------------------------------------------------------------- text flow
-- Lay out blocks into pages. blocks: { {kind="h"|"p"|"q"|"verse"|"rule"|"attr"|"gap", text=}, ... }
-- returns pages, each a list of draw ops {font=, text=, x=, y=, align=, width=, kind=}
function ui.flow(blocks, style, box)
  local pages, ops, y = {}, {}, box.y
  local bottom = box.y + box.h
  local function newpage() pages[#pages + 1] = ops; ops = {}; y = box.y end
  local function place(lines, font, x, width, align, gapAfter, kind)
    local lh = ui.lineh(font)
    for _, line in ipairs(lines) do
      if y + lh > bottom and #ops > 0 then newpage() end
      ops[#ops + 1] = {font = font, text = line, x = x, y = y, width = width, align = align, kind = kind}
      y = y + lh
    end
    y = y + (gapAfter or 0)
  end
  for _, b in ipairs(blocks) do
    local k, t = b.kind or "p", b.text or ""
    if k == "rule" then
      if y + 30 > bottom then newpage() end
      ops[#ops + 1] = {kind = "rule", y = y + 12}; y = y + 30
    elseif k == "gap" then
      y = y + (b.size or 14)
    elseif k == "page" then
      if #ops > 0 then newpage() end
    elseif k == "h" then
      local f = style.heading
      local lines = gfx.wrap(t, f, box.w)
      if y + ui.lineh(f) * (#lines + 2) > bottom and #ops > 0 then newpage() end   -- keep a heading with its text
      place(lines, f, box.x, box.w, b.align or "left", 8, "h")
    elseif k == "q" then
      local f = style.italic
      place(gfx.wrap(t, f, box.w - 40), f, box.x + 30, box.w - 40, "left", 12, "q")
    elseif k == "verse" then
      local f = b.font or style.body
      for line in (t .. "\n"):gmatch("(.-)\n") do
        if line == "" then y = y + ui.lineh(f) // 2
        else
          local wrapped = gfx.wrap(line, f, box.w - 30)
          for i, wl in ipairs(wrapped) do place({wl}, f, box.x + (i > 1 and 30 or 0), box.w, "left", 0, "verse") end
        end
      end
      y = y + 10
    elseif k == "attr" then
      local f = style.italic
      place(gfx.wrap("\u{2014} " .. t, f, box.w - 60), f, box.x, box.w, "right", 10, "attr")
    else
      local f = b.font or style.body
      place(gfx.wrap(t, f, box.w), f, box.x, box.w, b.align or "left", 10, "p")
    end
  end
  if #ops > 0 or #pages == 0 then pages[#pages + 1] = ops end
  return pages
end
function ui.drawFlow(ops, style)
  for _, o in ipairs(ops) do
    if o.kind == "rule" then ui.divider(o.y, style.mark)
    elseif o.align == "center" or o.align == "right" then
      gfx.text(o.text, o.x, o.y, {font = o.font, align = o.align, width = o.width})
    else gfx.text(o.text, o.x, o.y, {font = o.font}) end
  end
end
-- text with paragraphs ("\n\n") to blocks
function ui.paragraphs(text, kind)
  local blocks = {}
  for para in ((text or "") .. "\n\n"):gmatch("(.-)\n%s*\n") do
    para = para:gsub("^%s+", ""):gsub("%s+$", "")
    if para ~= "" then
      if para:sub(1, 2) == "> " then blocks[#blocks + 1] = {kind = "q", text = para:sub(3):gsub("\n> ?", " ")}
      elseif para == "---" or para == "***" then blocks[#blocks + 1] = {kind = "rule"}
      elseif para:sub(1, 2) == "# " then blocks[#blocks + 1] = {kind = "h", text = para:sub(3)}
      else blocks[#blocks + 1] = {kind = kind or "p", text = kind == "verse" and para or para:gsub("\n", " ")} end
    end
  end
  return blocks
end

---------------------------------------------------------------- small utils
function ui.clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end
function ui.shorten(s, n) s = s or "" if #s <= n then return s end return s:sub(1, n - 1) .. "\u{2026}" end
function ui.hash(s)       -- stable small hash for procedural art
  local h = 2166136261
  for i = 1, #s do h = ((h ~ s:byte(i)) * 16777619) & 0xffffffff end
  return h
end
function ui.rng(seed)     -- deterministic generator: r() -> [0,1), r(n) -> 1..n
  local x = (seed or 1) & 0x7fffffff
  if x == 0 then x = 1 end
  return function(n)
    x = (x * 1103515245 + 12345) & 0x7fffffff
    local f = x / 0x80000000
    if n then return math.floor(f * n) + 1 end
    return f
  end
end
function ui.deepcopy(t)
  if type(t) ~= "table" then return t end
  local r = {}
  for k, v in pairs(t) do r[k] = ui.deepcopy(v) end
  return r
end
return ui
