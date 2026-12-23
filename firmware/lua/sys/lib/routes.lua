-- routes: web pages and JSON endpoints written in Lua. inky's web server hands every request for /x/... to
-- inky_http(req) (boot.lua), which comes here. req = {method, path, query, body, params}. A handler returns
-- body [, status [, content type]]; a table body is sent as JSON. Register more from any script:
--   require("routes").add("GET", "/x/hello/(%w+)", function(req, name) return "hello " .. name end)
-- Patterns are Lua patterns matched against the whole path. Requests need the pairing token, like /api/.
local M = {list = {}}

function M.add(method, pattern, fn)
  for i, r in ipairs(M.list) do   -- re-adding a route (a reloaded script) replaces it
    if r.method == method and r.pattern == pattern then M.list[i].fn = fn return end
  end
  M.list[#M.list + 1] = {method = method, pattern = pattern, fn = fn}
end
function M.remove(method, pattern)
  for i, r in ipairs(M.list) do if r.method == method and r.pattern == pattern then table.remove(M.list, i) return true end end
end
function M.handle(req)
  for _, r in ipairs(M.list) do
    if r.method == "*" or r.method == req.method then
      local caps = {req.path:match("^" .. r.pattern .. "$")}
      if caps[1] ~= nil then
        if caps[1] == req.path and #caps == 1 then caps = {} end
        return r.fn(req, table.unpack(caps))
      end
    end
  end
  return nil
end

-- built-in routes, used by the web console
M.add("GET", "/x/routes", function()
  local t = {}; for _, r in ipairs(M.list) do t[#t + 1] = r.method .. " " .. r.pattern end; return t
end)
M.add("GET", "/x/shell", function()
  local app = require("app"); local names = {}
  for i, s in ipairs(app.stack) do names[i] = s.name or "?" end
  local v, b = sys.version()
  return {stack = names, version = v, build = b, api = sys.api(), mem = {sys.mem()}, idle_ms = sys.idle()}
end)
M.add("GET", "/x/decks", function()
  local out = {}
  for _, d in ipairs(require("decks").list(true)) do
    out[#out + 1] = {id = d.id, title = d.title, cards = d.cards, groups = d.groups, shelf = d.shelf, factory = d.factory}
  end
  return out
end)
M.add("POST", "/x/toast", function(req) require("app").toast(req.params.text or req.body, 5000) return {ok = true} end)
M.add("POST", "/x/home", function() require("app").home() return {ok = true} end)
M.add("POST", "/x/open", function(req)   -- open a deck: /x/open?deck=ID
  local id, info = req.params.deck
  for _, d in ipairs(require("decks").list()) do if d.id == id then info = d end end
  if not info then return {error = "no such deck"}, 404 end
  local app = require("app"); app.home(); app.push(require("deckview").new(info)) return {ok = true}
end)
return M
