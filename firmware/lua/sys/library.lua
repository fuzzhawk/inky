-- library: long-form reading. Books live in books/ on the SD card: EPUB, TXT, HTML, FB2, Markdown, PDF with a text
-- layer, and page-image books (<name>.pages/ folders the phone app renders from any PDF; read by pages.lua).
local ui, app, decks = require("ui"), require("app"), require("decks")
local M = {}
local EXT = {epub = true, txt = true, html = true, htm = true, fb2 = true, pdf = true, md = true, pages = true}

function M.books()
  local out = {}
  for _, e in ipairs(fs.list("books")) do
    local ext = e.name:match("%.([%w]+)$")
    if ext and EXT[ext:lower()] and (e.dir == (ext:lower() == "pages")) then
      local st = decks.readJson("state/books/" .. e.name .. ".json") or {}
      if not st.title and e.dir then st.title = (decks.readJson("books/" .. e.name .. "/book.json") or {}).title end
      out[#out + 1] = {path = "books/" .. e.name, name = e.name, title = st.title or e.name:gsub("%.[%w]+$", ""):gsub("[_-]", " "),
                       pct = st.pct, opened = st.opened or 0, size = e.size}
    end
  end
  table.sort(out, function(a, b) if a.opened ~= b.opened then return a.opened > b.opened end return a.title < b.title end)
  return out
end
function M.open(path)
  if path:match("%.pages$") then app.push(require("pages").new(path)) else app.push(require("reader").new(path)) end
end
function M.recent(n)
  local all, out = M.books(), {}
  for i = 1, math.min(n, #all) do out[i] = all[i] end
  return out
end

function M.new()
  local s = { name = "library", refresh = "auto", page = 1 }
  function s:enter() self.list = M.books() end
  function s:draw()
    gfx.clear()
    gfx.text("Library", 0, 24, {font = "fell_title", align = "center", width = ui.W})
    ui.divider(84, "\u{2766}")
    local per, y = 9, 110
    local pages = math.max(1, math.ceil(#self.list / per)); self.page = ui.clamp(self.page, 1, pages)
    if #self.list == 0 then
      gfx.text("The shelves are empty.\n\nOpen the inky app on your phone, choose Library, and send EPUB, TXT or PDF files. They are stored in the books folder on the SD card.",
               40, y + 20, {font = "body", width = ui.W - 80})
    end
    for i = (self.page - 1) * per + 1, math.min(#self.list, self.page * per) do
      local b = self.list[i]
      gfx.text(b.title, 40, y, {font = "body", width = ui.W - 140, lines = 2})
      local ext = (b.name:match("%.([%w]+)$") or ""):upper()
      gfx.text(ext .. (b.pct and string.format(" \u{00B7} %d%%", math.floor(b.pct * 100)) or " \u{00B7} new"), ui.W - 40, y + 4, {font = "small", align = "right", width = 0})
      ui.target(30, y - 6, ui.W - 60, 64, "open", b)
      y = y + 70
    end
    if pages > 1 then ui.dots(pages, self.page, ui.W // 2, ui.H - 40) end
  end
  function s:event(e)
    if e.type == "tap" then
      local id, b = ui.hit(e.x, e.y)
      if id == "open" then M.open(b.path) return true end
    elseif e.type == "button" and (e.name == "next" or e.name == "prev") or e.type == "swipe" then
      local d = (e.name == "next" or e.name == "left") and 1 or -1
      self.page = self.page + d; app.redraw() return true
    end
  end
  return s
end
return M
