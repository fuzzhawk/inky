-- decks: find decks on the SD card / in the factory files, load them, remember reading progress.
-- A deck is a folder decks/<id>/ with deck.json (written by tools/deckc.py; format in docs/DECK_FORMAT.md).
local decks = {}

local function readJson(path)
  local s, err = fs.read(path)
  if not s then return nil, err end
  local ok, v = pcall(json.decode, s)
  if not ok then return nil, path .. ": " .. tostring(v) end
  return v
end
decks.readJson = readJson
function decks.writeJson(path, v) return fs.write(path, json.encode(v)) end

-- quick index for the home page: id, title, style, counts.
-- Decoding every deck.json is far too slow with many decks (some are ~200 KB), so each deck is summarised from
-- its small meta.json (written by deckc), or else from deck.json once, remembered in state/deckindex.json by the
-- size of its deck.json (sync and the phone replace a deck's files whenever its build changes).
local INDEX_FILE = "state/deckindex.json"
local index, known
local function summarise(d)
  local groups, cards, sids = 0, 0, {}
  for si, st in ipairs(d.stacks or {}) do groups = groups + 1; cards = cards + #(st.cards or {}); sids[#sids + 1] = st.id or ("s" .. si) end
  return { title = d.title, subtitle = d.subtitle, style = d.style, mark = d.mark, order = d.order, week = d.week,
    description = d.description, build = d.build, groups = groups, cards = cards, sids = sids }
end
function decks.list(refresh)
  if index and not refresh then return index end
  if not known then known = readJson(INDEX_FILE); if type(known) ~= "table" then known = {} end end
  local t0, dirty, seen, parsed = sys.millis(), false, {}, 0
  index = {}
  for _, e in ipairs(fs.list("decks")) do
    if e.dir then
      local dir = "decks/" .. e.name
      local size = fs.size(dir .. "/deck.json")   -- no deck.json yet: a half-copied deck, not shown
      if size then
        seen[e.name] = true
        local k = known[e.name]
        local m = k and k.size == size and k.meta
        if not m then
          local meta = fs.size(dir .. "/meta.json") and readJson(dir .. "/meta.json")
          if type(meta) == "table" and type(meta.sids) == "table" then m = meta
          else
            sys.budget(sys.millis() - t0 + 5000)   -- a big deck.json, once: allow it the time
            local d, err = readJson(dir .. "/deck.json")
            if d then m = summarise(d); parsed = parsed + 1; d = nil; collectgarbage()
            else log.warn("deck " .. e.name .. " skipped: " .. tostring(err)) end
          end
          if m then known[e.name] = { size = size, meta = m }; dirty = true end
        end
        if m then
          index[#index + 1] = { id = e.name, dir = dir, title = m.title or e.name, subtitle = m.subtitle,
            style = m.style or "classic", mark = m.mark, order = m.order or 50, groups = m.groups or 0, cards = m.cards or 0,
            sids = m.sids or {}, week = m.week, factory = e.factory, description = m.description }
        end
      end
    end
  end
  for id in pairs(known) do if not seen[id] then known[id] = nil; dirty = true end end
  if dirty then decks.writeJson(INDEX_FILE, known) end
  if parsed > 0 then log.info("decks: indexed " .. parsed .. " deck(s) from deck.json in " .. (sys.millis() - t0) .. " ms") end
  table.sort(index, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.title < b.title end)
  return index
end

function decks.load(info)
  local d, err = readJson(info.dir .. "/deck.json")
  if not d then return nil, err end
  d.id, d.dir = info.id, info.dir
  d.stacks = d.stacks or {}
  for si, st in ipairs(d.stacks) do
    st.cards = st.cards or {}
    st.id = st.id or ("s" .. si)
    for ci, c in ipairs(st.cards) do c.id = c.id or (st.id .. "." .. ci) end
  end
  return d
end

-- progress: state/decks/<id>.json = { s = stack, c = card, p = page, seen = { [stackId] = highest card seen } }
function decks.progress(id)
  local p = readJson("state/decks/" .. id .. ".json")
  if type(p) ~= "table" then p = {} end
  p.s, p.c, p.p, p.seen = p.s or 1, p.c or 1, p.p or 1, p.seen or {}
  return p
end
function decks.saveProgress(id, p) decks.writeJson("state/decks/" .. id .. ".json", p) end
function decks.unseen(info)
  local p = decks.progress(info.id)
  local n = 0
  for _, sid in ipairs(info.sids or {}) do if not p.seen[sid] then n = n + 1 end end
  return n
end
return decks
