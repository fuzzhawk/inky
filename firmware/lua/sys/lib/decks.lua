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

-- quick index for the home page: id, title, style, counts (reads each deck.json once per boot, then caches)
local index
function decks.list(refresh)
  if index and not refresh then return index end
  index = {}
  for _, e in ipairs(fs.list("decks")) do
    if e.dir then
      local path = "decks/" .. e.name .. "/deck.json"
      local d, err = readJson(path)
      if d then
        local groups, cards, sids = 0, 0, {}
        for si, st in ipairs(d.stacks or {}) do groups = groups + 1; cards = cards + #(st.cards or {}); sids[#sids + 1] = st.id or ("s" .. si) end
        index[#index + 1] = { id = e.name, dir = "decks/" .. e.name, title = d.title or e.name, subtitle = d.subtitle,
          style = d.style or "classic", mark = d.mark, order = d.order or 50, groups = groups, cards = cards, sids = sids,
          week = d.week, factory = e.factory, description = d.description }
      elseif fs.exists(path) then
        log.warn("deck " .. e.name .. " skipped: " .. tostring(err))
      end
    end
  end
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
