#pragma once
// Lua host. One Lua state runs the whole UI (sys/boot.lua). Protections:
//  - memory cap: the allocator refuses past `lua_mem_kb` (default 4096 KB); the script gets a catchable error
//  - watchdog: an instruction hook stops a callback that runs longer than its budget (default 4 s; scripts can
//    raise it for one step with sys.budget(ms)); time spent inside native calls like screen refreshes is not counted
//  - every entry point runs under pcall with a traceback; errors are logged with the script name and line
//  - repeated errors (5 in 15 s) or a failed boot hand over to safe mode
//  - only text chunks are loaded (no bytecode); no io/os/debug/package libraries; require() reads from the VFS
#include <string>
#include <vector>
#include <stdint.h>

struct lua_State;
struct UiEvent {
  std::string type;          // tap longpress dragstart drag dragend swipe button buttonup repeat power
  int x = 0, y = 0, dx = 0, dy = 0; float vx = 0, vy = 0; std::string name;   // name: button name / swipe direction
};

namespace vm {
bool start(std::string* err);          // new state, run sys/boot.lua
void stop();
bool running();
bool busy();                           // inside a Lua call right now (a script called into the core)
// one main-loop step: deliver events, run due work; returns ms until the script wants to run again (-1 = only on input)
int step(const std::vector<UiEvent>& events);
bool sleepHook();                      // ask the script to draw the sleep screen; false if it failed
std::string eval(const std::string& code);   // console: run a chunk, return printed output + results or the error
// a web request for /x/...: calls the script's inky_http(req) (req = {method, path, query, body, params}) and takes
// back body [, status [, content type]]. A table body is sent as JSON. False when no script handles it.
struct HttpOut { int status = 200; std::string type = "text/plain; charset=utf-8", body; };
bool http(const std::string& method, const std::string& path, const std::string& query, const std::string& body, HttpOut& out);
std::string lastError();
uint32_t errorCount();
size_t memUsed(); size_t memPeak(); size_t memLimit();
bool faulted();                        // too many errors: the runtime switches to safe mode
void budget(uint32_t ms);              // raise the watchdog budget for the current step
void nativeTime(uint32_t ms);          // a native call blocked this long: don't count it against the budget
lua_State* L();
}
