-- browse: every deck, shelf by shelf. Tabs along the top switch shelves; Next/Prev (or swipes) turn pages, and
-- carry on into the next or previous shelf at either end; tap a deck to open it. Shelves: decks.shelves().
local ui, app, decks = require("ui"), require("app"), require("decks")
local M = {}

local TOP, ROW, BOTTOM = 160, 70, 74

-- the look follows the home skin (home.lua): manuscript type, or the cyberdeck's terminal type and inverted tabs
local function look()
  if sys.get("skin", "cyber") == "classic" then
    return {cyber = false, head = "fell_sc", title = "fell_sc", info = "small", up = function(t) return t end}
  end
  return {cyber = true, head = "term_lg", title = "term_lg", info = "mono", up = function(t) return (tostring(t):upper()) end}
end

function M.new(shelfName)
  local s = { name = "browse", refresh = "auto", shelf = 1, page = 1, want = shelfName }

  function s:enter(resumed)
    local cur = self.shelves and self.shelves[self.shelf] and self.shelves[self.shelf].name
    self.shelves = decks.shelves(decks.list(true))
    local want = cur or self.want
    for i, sh in ipairs(self.shelves) do if sh.name == want then self.shelf = i end end
    self.shelf = ui.clamp(self.shelf, 1, math.max(1, #self.shelves))
    if resumed then app.redraw("full") end
  end

  local function perPage() return (ui.H - BOTTOM - TOP) // ROW end
  function s:pages()
    local sh = self.shelves[self.shelf]
    return sh and math.max(1, math.ceil(#sh.decks / perPage())) or 1
  end

  -- one line about where you are in a deck: new, how many groups are left, or read
  local function state(dk)
    if dk.unseen == nil then dk.unseen = decks.unseen(dk) end
    if dk.unseen >= #dk.sids then return "new", true end
    if dk.unseen == 0 then return "\u{2713} read", false end
    return dk.unseen .. " of " .. #dk.sids .. " groups unread", true
  end

  function s:draw()
    gfx.clear()
    local W, H = ui.W, ui.H
    local L = look()
    local sh = self.shelves[self.shelf]
    if not sh then
      gfx.text("Decks", 0, 24, {font = "fell_title", align = "center", width = W})
      gfx.text("No decks yet. Send some from the phone app, or download them in Settings.", 40, 120, {font = "body_i", width = W - 80})
      return
    end
    -- tabs
    local n = #self.shelves
    local tw = (W - 32) // n
    for i, o in ipairs(self.shelves) do
      local x = 16 + (i - 1) * tw
      local on = i == self.shelf
      if L.cyber then
        local x1, x2 = x + 2, x + tw - 2
        gfx.poly({x1, 12, x2 - 10, 12, x2, 22, x2, 76, x1, 76}, 0, on, 1)
      elseif on then gfx.fill(x + 2, 12, tw - 4, 64, 0) else gfx.rect(x + 2, 12, tw - 4, 64, 0, 1) end
      gfx.text(o.mark, x, 16, {font = "symbols", align = "center", width = tw, color = on and 255 or 0})
      gfx.text(L.up(o.short), x + 4, 50, {font = L.info == "mono" and "mono" or "small", align = "center", width = tw - 8, lines = 1, color = on and 255 or 0})
      ui.target(x, 8, tw, 72, "shelf", i)
    end
    -- shelf heading
    gfx.text(L.cyber and ("/" .. L.up(sh.name)) or sh.name, 0, L.cyber and 84 or 88, {font = L.head, align = "center", width = W})
    local line = #sh.decks .. (#sh.decks == 1 and " deck" or " decks") .. (sh.blurb and (" \u{00B7} " .. sh.blurb) or "")
    gfx.text(L.up(line), 30, 122, {font = L.info, align = "center", width = W - 60, lines = 1})
    gfx.line(24, TOP - 10, W - 24, TOP - 10, 0)
    -- decks on this page
    local per, pages = perPage(), self:pages()
    self.page = ui.clamp(self.page, 1, pages)
    local y = TOP
    for i = (self.page - 1) * per + 1, math.min(#sh.decks, self.page * per) do
      local dk = sh.decks[i]
      local st = ui.style(dk.style)
      gfx.text(dk.mark or st.mark or "\u{2726}", 26, y + 8, {font = "symbols"})
      gfx.text(dk.title, 66, L.cyber and y - 6 or y, {font = L.title, width = W - 96, lines = 1})   -- one face for every deck, so rows line up
      local label, mark = state(dk)
      local info = dk.cards .. " cards \u{00B7} " .. label
      gfx.text(L.up(info), 66, y + 34, {font = L.info, width = W - 120, lines = 1})
      if mark and label ~= "new" then gfx.circle(W - 36, y + 42, 5, 0, true) end
      if label == "new" then gfx.text(L.up("new"), W - 30, y + 34, {font = L.info, align = "right", width = 0}) end
      ui.target(16, y - 6, W - 32, ROW - 4, "deck", dk)
      y = y + ROW
    end
    -- footer: pages, and where Next goes after the last one
    gfx.line(24, H - BOTTOM + 8, W - 24, H - BOTTOM + 8, 0)
    if pages > 1 then ui.dots(pages, self.page, W // 2, H - 44) end
    local prevName = self.page == 1 and self.shelves[(self.shelf - 2) % n + 1].short or "back"
    local nextName = self.page == pages and self.shelves[self.shelf % n + 1].short or "more"
    if n > 1 or pages > 1 then
      gfx.text("\u{2039} " .. L.up(prevName), 26, H - 34, {font = L.info, width = 0})
      gfx.text(L.up(nextName) .. " \u{203A}", W - 26, H - 34, {font = L.info, align = "right", width = 0})
      ui.target(0, H - BOTTOM + 10, W // 3, BOTTOM - 10, "prev")
      ui.target(W - W // 3, H - BOTTOM + 10, W // 3, BOTTOM - 10, "next")
    end
  end

  function s:turn(d)
    if #self.shelves == 0 then return end
    local pages = self:pages()
    if d > 0 and self.page < pages then self.page = self.page + 1
    elseif d < 0 and self.page > 1 then self.page = self.page - 1
    else
      self.shelf = (self.shelf - 1 + d) % #self.shelves + 1
      self.page = d > 0 and 1 or self:pages()
    end
    app.redraw()
  end

  function s:event(e)
    if e.type == "tap" then
      local id, data = ui.hit(e.x, e.y)
      if id == "deck" then app.push(require("deckview").new(data)) return true
      elseif id == "shelf" then
        if data ~= self.shelf then self.shelf, self.page = data, 1; app.redraw() end
        return true
      elseif id == "next" then self:turn(1) return true
      elseif id == "prev" then self:turn(-1) return true end
    elseif (e.type == "button" or e.type == "repeat") and (e.name == "next" or e.name == "prev") then
      self:turn(e.name == "next" and 1 or -1) return true
    elseif e.type == "swipe" and (e.name == "left" or e.name == "right") then
      self:turn(e.name == "left" and 1 or -1) return true
    end
  end
  return s
end
return M
