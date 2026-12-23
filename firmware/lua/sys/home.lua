-- home: the first screen. Its look is a skin, chosen with the "skin" setting (Settings > Home style):
--   cyber   (home_cyber.lua)    a cyberdeck console: status bars, panels, every game one tap away
--   classic (home_classic.lua)  the manuscript title page: sigil, moon, epigraph
-- A new skin is a file sys/home_<name>.lua returning {new = function() ... end}, like these two.
local skin = tostring(sys.get("skin", "cyber")):match("^[%w_]+$") or "cyber"
local ok, m = pcall(require, "home_" .. skin)
if ok and type(m) == "table" and type(m.new) == "function" then return m end
log.warn("home skin '" .. skin .. "' could not load (" .. tostring(m) .. "); using classic")
return require("home_classic")
