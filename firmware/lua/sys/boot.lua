-- inky system shell. The native core calls inky_step(events, now) whenever there is input or the time
-- returned by the previous call has passed. Everything you see is drawn by these scripts; replace any file
-- under sys/ on the SD card to change it (the built-in copy is used when the SD has none).
package = nil
local app = require("app")
local home = require("home")

log.info("shell starting (" .. table.concat({sys.version()}, " ") .. ")")
app.push(home.new())

function inky_step(events, now) return app.step(events, now) end

-- sleep screen: drawn just before deep sleep (full refresh, stays visible while off)
function inky_sleep() require("sleep").draw() end

-- web requests for /x/... (sys/lib/routes.lua)
function inky_http(req) return require("routes").handle(req) end

-- called by the core after a script error it caught (the shell also catches screen errors itself)
function inky_error(msg) app.toast("\u{26A0} " .. msg, 6000) end
