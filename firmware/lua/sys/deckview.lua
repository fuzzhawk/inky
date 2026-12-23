-- deckview: reads a deck one card at a time. Next/Prev (or swipes, or taps on the outer edges) move through
-- pages, cards and groups; taps elsewhere go to the card. Long-press or tap the header for the contents.
local ui, app, decks, cards = require("ui"), require("app"), require("decks"), require("cards")
local M = {}

function M.new(info)
  local s = { name = "deck " .. info.id, info = info, refresh = "auto", cstate = {}, ccache = {} }

  function s:enter(resumed)
    if resumed then app.redraw("full") return end
    local d, err = decks.load(info)
    if not d then error("could not load deck " .. info.id .. ": " .. tostring(err)) end
    if #d.stacks == 0 then error("deck " .. info.id .. " has no groups") end
    self.deck = d
    self.style = ui.style(d.style, d.fonts)
    local p = decks.progress(info.id); self.prog = p
    self.si = ui.clamp(p.s, 1, #d.stacks)
    self.ci = ui.clamp(p.c, 1, math.max(1, #d.stacks[self.si].cards))
    self.pg = p.p or 1
    self.saved = decks.readJson("state/cards/" .. info.id .. ".json") or {}
    decks.touch(info.id)
    self:enterCard(true)
    app.redraw("full")
  end

  function s:stack() return self.deck.stacks[self.si] end
  function s:card() return self:stack().cards[self.ci] or {type = "text", body = "(empty group)"} end
  function s:renderer(c) return cards.get((c or self:card()).type) end

  function s:ctx()
    local c = self:card()
    local st = self.cstate[c.id]
    if not st then st = self.saved[c.id] or {}; self.cstate[c.id] = st end
    local stk = self:stack()
    local sname = c.style or (stk and stk.style)        -- a card's style, else its group's, else the deck's
    local style = sname and ui.style(sname, c.fonts) or (c.fonts and ui.style(self.deck.style, c.fonts)) or self.style
    local r = self:renderer(c)
    local chrome = r.chrome ~= false and c.chrome ~= false
    if r.chromeFor then chrome = chrome and r.chromeFor(c, {dir = self.deck.dir}) ~= false end
    local cache = self.ccache[c.id]; if not cache then cache = {}; self.ccache[c.id] = cache end
    local ctx = {
      cache = cache,
      deck = self.deck, stack = self:stack(), card = c, style = style, dir = self.deck.dir, state = st,
      chrome = chrome,
      box = chrome and {x = 34, y = 76, w = ui.W - 68, h = ui.H - 76 - 74} or {x = 0, y = 0, w = ui.W, h = ui.H},
      page = self.pg, pages = self.pages or 1,
      path = function(rel) if not rel then return nil end if rel:match("^sys/") or rel:match("^decks/") then return rel end return self.deck.dir .. "/" .. rel end,
      redraw = function(mode) app.redraw(mode) end,
      schedule = function(ms) app.schedule(s, ms) end,
      next = function() s:move(1) end, prev = function() s:move(-1) end,
      jump = function(target) s:jump(target) end,
      save = function() s.saved[c.id] = st; decks.writeJson("state/cards/" .. info.id .. ".json", s.saved) end,
    }
    return ctx
  end

  function s:enterCard(first)
    self.atEnd = false
    local c, r = self:card(), self:renderer()
    local ctx = self:ctx()
    if r.enter then r.enter(c, ctx) end
    self.pages = math.max(1, (r.layout and r.layout(c, ctx)) or 1)
    self.pg = ui.clamp(self.pg or 1, 1, self.pages)
    local mode = (r.refresh and r.refresh(c, ctx)) or c.refresh or (c.gray and "gray") or "auto"
    if first then mode = c.gray and "gray" or "full" end
    app.redraw(mode)
    app.schedule(self, 0)
    local sid = self:stack().id
    self.prog.seen[sid] = math.max(self.prog.seen[sid] or 0, self.ci)
    self.prog.s, self.prog.c, self.prog.p = self.si, self.ci, self.pg
    decks.saveProgress(info.id, self.prog)
    log.crumb("deck " .. info.id .. " card " .. c.id)
  end
  function s:leaveCard()
    local c, r = self:card(), self:renderer()
    if r.leave then r.leave(c, self:ctx()) end
  end

  function s:move(d)
    local deck = self.deck
    if self.atEnd then
      if d < 0 then self.atEnd = false; app.redraw("auto") end
      return
    end
    if d > 0 then
      if self.pg < self.pages then self.pg = self.pg + 1; app.redraw((self:renderer().refresh and self:renderer().refresh(self:card(), self:ctx())) or "auto"); self.prog.p = self.pg; return end
      self:leaveCard()
      if self.ci < #self:stack().cards then self.ci = self.ci + 1; self.pg = 1; self:enterCard()
      elseif self.si < #deck.stacks then self.si = self.si + 1; self.ci = 1; self.pg = 1; self:enterCard(); app.redraw(self:card().gray and "gray" or "full")
      else self.atEnd = true; app.redraw("full") end
    else
      if self.pg > 1 then self.pg = self.pg - 1; app.redraw("auto"); return end
      if self.ci == 1 and self.si == 1 then app.toast("This is the first card.") return end
      self:leaveCard()
      if self.ci > 1 then self.ci = self.ci - 1 else self.si = self.si - 1; self.ci = math.max(1, #self:stack().cards) end
      self.pg = 999; self:enterCard()
    end
  end
  -- target: "stackid", "stackid:3", "+1"/"-1" (cards), "next-group", "end"
  function s:jump(target)
    if type(target) ~= "string" then return end
    if target == "+1" then return self:move(1) elseif target == "-1" then return self:move(-1) end
    self:leaveCard()
    if target == "next-group" then
      if self.si < #self.deck.stacks then self.si = self.si + 1; self.ci = 1 else self.atEnd = true; app.redraw("full") return end
    elseif target == "end" then self.atEnd = true; app.redraw("full") return
    else
      local sid, cn = target:match("^([^:]+):?(%d*)$")
      local found
      for i, st in ipairs(self.deck.stacks) do if st.id == sid then found = i end end
      if not found then app.toast("No group called " .. tostring(sid)) return end
      self.si = found; self.ci = ui.clamp(tonumber(cn) or 1, 1, math.max(1, #self:stack().cards))
    end
    self.pg = 1; self:enterCard(); app.redraw("full")
  end

  function s:contents()
    local items = {}
    for i, st in ipairs(self.deck.stacks) do
      local seen = self.prog.seen[st.id]
      items[#items + 1] = {label = (i == self.si and "\u{25B6} " or (seen and "   " or "\u{2022} ")) .. (st.title or st.id) .. "  (" .. #st.cards .. ")",
        act = function() self:leaveCard(); self.si = i; self.ci = 1; self.pg = 1; self:enterCard(); app.redraw("full") end}
    end
    items[#items + 1] = {label = "Start the deck again", act = function() self:leaveCard(); self.si, self.ci, self.pg = 1, 1, 1; self:enterCard(); app.redraw("full") end}
    app.push(require("menu").new(self.deck.title, items))
  end

  function s:drawChrome(ctx)
    local st, d = self.style, self.deck
    ui.frame(st.frame)
    local stk = self:stack()
    local left = (d.mark or st.mark) .. "  " .. (stk.title or d.title)
    gfx.text(left, 34, 30, {font = st.small or "small", width = ui.W - 170, lines = 1})
    gfx.text(self.si .. " / " .. #d.stacks, ui.W - 34, 30, {font = "small", align = "right", width = 0})
    gfx.line(34, 58, ui.W - 34, 58, 0)
    ui.target(0, 0, ui.W, 66, "contents")
    gfx.line(34, ui.H - 60, ui.W - 34, ui.H - 60, 0)
    ui.dots(#stk.cards, self.ci, ui.W // 2, ui.H - 38)
    if self.pages > 1 then gfx.text(self.pg .. "/" .. self.pages, ui.W - 34, ui.H - 48, {font = "small", align = "right", width = 0}) end
    if stk.source and self.ci == #stk.cards and self.pg == self.pages then
      local dots = #stk.cards > 14 and 40 or (#stk.cards - 1) * 8 + 8   -- half the width of the dot row
      gfx.text(stk.source, 34, ui.H - 48, {font = "small", width = ui.W // 2 - 34 - dots - 14, lines = 1})
    end
  end

  function s:drawEnd()
    local st = self.style
    ui.frame(st.frame)
    gfx.text(st.mark, 0, 230, {font = "symbols_lg", align = "center", width = ui.W})
    gfx.text(self.deck.title, 40, 330, {font = st.title, align = "center", width = ui.W - 80})
    gfx.text(self.deck.colophon or "Here the deck ends.", 50, 420, {font = st.italic, align = "center", width = ui.W - 100})
    ui.button(60, 540, ui.W - 120, 56, "Contents", "contents")
    ui.button(60, 610, ui.W - 120, 56, "Back to the first card", "restart")
    ui.button(60, 680, ui.W - 120, 56, "Home", "home")
  end

  function s:draw()
    gfx.clear()
    if self.atEnd then return self:drawEnd() end
    local c, r = self:card(), self:renderer()
    local ctx = self:ctx(); ctx.page, ctx.pages = self.pg, self.pages
    if ctx.chrome then self:drawChrome(ctx) end
    if r.draw then
      local ok, err = pcall(r.draw, c, ctx, self.pg)
      if not ok then
        log.error("card " .. c.id .. " (" .. tostring(c.type) .. ") failed to draw: " .. tostring(err))
        gfx.target(); gfx.clip()
        cards.fallback(tostring(err)).draw(c, ctx)
      end
    end
  end

  function s:event(e)
    local c, r = self:card(), self:renderer()
    if e.type == "tap" then
      local id = ui.hit(e.x, e.y)
      if id == "contents" then self:contents() return true
      elseif id == "restart" then self.si, self.ci, self.pg = 1, 1, 1; self:enterCard(); app.redraw("full") return true
      elseif id == "home" then app.home() return true end
    end
    if not self.atEnd and r.event then
      local ok, handled = pcall(r.event, c, self:ctx(), e)
      if not ok then log.error("card " .. c.id .. " event failed: " .. tostring(handled)); app.toast("This card had an error (see the log).")
      elseif handled then return true end
    end
    if e.type == "button" or e.type == "repeat" then
      if e.name == "next" then self:move(1) return true elseif e.name == "prev" then self:move(-1) return true end
    elseif e.type == "swipe" and (e.name == "left" or e.name == "right") then self:move(e.name == "left" and 1 or -1) return true
    elseif e.type == "tap" then
      if e.x > ui.W * 0.8 then self:move(1) return true elseif e.x < ui.W * 0.2 then self:move(-1) return true end
    elseif e.type == "longpress" then self:contents() return true end
  end

  function s:tick(now)
    if self.atEnd then return nil end
    local c, r = self:card(), self:renderer()
    if r.tick then
      local ok, ms = pcall(r.tick, c, self:ctx(), now)
      if not ok then log.error("card " .. c.id .. " tick failed: " .. tostring(ms)); return nil end
      return ms
    end
  end
  function s:leave()
    if self.deck then self:leaveCard(); decks.saveProgress(info.id, self.prog) end
  end
  return s
end
return M
