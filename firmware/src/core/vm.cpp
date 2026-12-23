#include "vm.h"
#include <stdlib.h>
#include "log.h"
#include "vfs.h"
#include "settings.h"
#include "../hal/hal.h"
#include <string.h>
#include <deque>
#include <algorithm>
extern "C" {
#include "lua.h"
#include "lualib.h"
#include "lauxlib.h"
}

void apiRegister(lua_State* L);   // api.cpp

namespace vm {
namespace {
lua_State* g_L = nullptr;
size_t g_used = 0, g_peak = 0, g_limit = 4u << 20;
uint32_t g_stepStart = 0, g_budget = 4000, g_native = 0, g_errors = 0;
bool g_inStep = false, g_faulted = false, g_capture = false;
std::string g_lastError, g_captured;
std::deque<uint32_t> g_errTimes;
const uint32_t DEFAULT_BUDGET = 4000;

void* alloc(void* ud, void* ptr, size_t osize, size_t nsize) {
  (void)ud; size_t old = ptr ? osize : 0;
  if (nsize == 0) { hal::bigFree(ptr); g_used -= old; return nullptr; }
  if (nsize > old && g_used - old + nsize > g_limit) return nullptr;     // Lua raises "not enough memory"
  void* p = hal::bigRealloc(ptr, nsize); if (!p) return nullptr;
  g_used = g_used - old + nsize; if (g_used > g_peak) g_peak = g_used;
  return p;
}
void hook(lua_State* L, lua_Debug*) {
  hal::feedWatchdog();
  if (!g_inStep) return;
  uint32_t tot = hal::cpuMs() - g_stepStart, el = tot > g_native ? tot - g_native : 0;
  if (el > g_budget) { g_budget = 1u << 30; luaL_error(L, "watchdog: script ran %d ms without returning (limit %d ms). Split long work over several steps or call sys.budget(ms).", (int)el, (int)DEFAULT_BUDGET); }
}
int traceback(lua_State* L) {
  const char* m = lua_tostring(L, 1);
  if (!m) { if (luaL_callmeta(L, 1, "__tostring") && lua_type(L, -1) == LUA_TSTRING) return 1; m = lua_pushfstring(L, "(error object is a %s value)", luaL_typename(L, 1)); }
  luaL_traceback(L, L, m, 1); return 1;
}
std::string tagOf(const std::string& err) {   // "sys/home.lua:12: ..." -> "home.lua"
  size_t c = err.find(':'); if (c == std::string::npos || c > 80) return "lua";
  std::string f = err.substr(0, c); size_t s = f.rfind('/'); return s == std::string::npos ? f : f.substr(s + 1);
}
void recordError(const std::string& where, const std::string& err) {
  g_errors++; g_lastError = where + ": " + err;
  std::string first = err.substr(0, err.find('\n')), rest = err.find('\n') == std::string::npos ? "" : err.substr(err.find('\n') + 1);
  logx::write(logx::Error, "lua", "%s failed in %s: %s", where.c_str(), tagOf(first).c_str(), first.c_str());
  if (!rest.empty()) logx::line(logx::Debug, "lua", rest);
  uint32_t now = hal::millis(); g_errTimes.push_back(now);
  while (!g_errTimes.empty() && now - g_errTimes.front() > 15000) g_errTimes.pop_front();
  if (g_errTimes.size() >= 5 && !g_faulted) { g_faulted = true; LOGF("lua", "5 script errors in 15 s: switching to safe mode"); }
  // let the shell show it (protected; a broken error handler is just logged)
  if (g_L && lua_getglobal(g_L, "inky_error") == LUA_TFUNCTION) {
    lua_pushstring(g_L, (where + ": " + first).c_str());
    if (lua_pcall(g_L, 1, 0, 0) != LUA_OK) { LOGW("lua", "inky_error handler failed: %s", lua_tostring(g_L, -1)); lua_pop(g_L, 1); }
  } else if (g_L) lua_pop(g_L, 1);
}
// run function at top with nargs, protected; returns ok
bool pcallTop(int nargs, int nres, const char* where) {
  int base = lua_gettop(g_L) - nargs; lua_pushcfunction(g_L, traceback); lua_insert(g_L, base);
  bool outer = !g_inStep; if (outer) { g_inStep = true; g_stepStart = hal::cpuMs(); g_native = 0; g_budget = DEFAULT_BUDGET; }
  int r = lua_pcall(g_L, nargs, nres, base);
  if (outer) g_inStep = false;
  lua_remove(g_L, base);
  if (r != LUA_OK) { std::string e = lua_tostring(g_L, -1) ? lua_tostring(g_L, -1) : "?"; lua_pop(g_L, 1); recordError(where, e); return false; }
  return true;
}
int l_print(lua_State* L) {
  int n = lua_gettop(L); std::string s;
  for (int i = 1; i <= n; i++) { size_t l; const char* p = luaL_tolstring(L, i, &l); if (i > 1) s += "\t"; s.append(p, l); lua_pop(L, 1); }
  if (g_capture) g_captured += s + "\n";
  lua_Debug ar; std::string tag = "print";
  if (lua_getstack(L, 1, &ar) && lua_getinfo(L, "S", &ar) && ar.short_src[0]) { tag = ar.short_src; size_t sl = tag.rfind('/'); if (sl != std::string::npos) tag = tag.substr(sl + 1); }
  logx::line(logx::Info, tag.c_str(), s); return 0;
}
// load(chunk [, name [, mode [, env]]]) restricted to text
int l_load(lua_State* L) {
  size_t n; const char* s = luaL_checklstring(L, 1, &n); const char* name = luaL_optstring(L, 2, "=(load)");
  int env = !lua_isnone(L, 4) ? 4 : 0;
  if (luaL_loadbufferx(L, s, n, name, "t") != LUA_OK) { lua_pushnil(L); lua_insert(L, -2); return 2; }
  if (env) { lua_pushvalue(L, env); if (!lua_setupvalue(L, -2, 1)) lua_pop(L, 1); }
  return 1;
}
int loadFile(lua_State* L, const std::string& path) {
  std::string src; if (!vfs::read(path, src, 2u << 20)) return luaL_error(L, "cannot read %s", path.c_str());
  if (luaL_loadbufferx(L, src.data(), src.size(), ("@" + path).c_str(), "t") != LUA_OK) return lua_error(L);
  return 1;
}
// require("ui") -> sys/lib/ui.lua ; require("decks.x.y") -> decks/x/y.lua ; require("sys/home") -> sys/home.lua
int l_require(lua_State* L) {
  std::string name = luaL_checkstring(L, 1);
  lua_getfield(L, LUA_REGISTRYINDEX, "_INKY_LOADED"); lua_getfield(L, -1, name.c_str());
  if (!lua_isnil(L, -1)) return 1;
  lua_pop(L, 1);
  std::string p = name; for (char& c : p) if (c == '.') c = '/';
  if (p.size() > 4 && p.compare(p.size() - 4, 4, "/lua") == 0) p = p.substr(0, p.size() - 4) + ".lua";
  std::vector<std::string> cands = {p + ".lua", "sys/lib/" + p + ".lua", "sys/" + p + ".lua", p};
  std::string found; for (auto& c : cands) if (vfs::exists(c) && !vfs::isDir(c)) { found = c; break; }
  if (found.empty()) return luaL_error(L, "module '%s' not found (looked for %s.lua in /, sys/lib/, sys/)", name.c_str(), p.c_str());
  logx::crumb(("require " + found).c_str());
  loadFile(L, found); lua_pushstring(L, name.c_str()); lua_call(L, 1, 1);
  if (lua_isnil(L, -1)) { lua_pop(L, 1); lua_pushboolean(L, 1); }
  lua_pushvalue(L, -1); lua_setfield(L, -3, name.c_str());
  return 1;
}
// dofile(path [, env]) -> results of the chunk
int l_dofile(lua_State* L) {
  std::string path = luaL_checkstring(L, 1); bool env = !lua_isnoneornil(L, 2);
  int top = lua_gettop(L); loadFile(L, path);
  if (env) { lua_pushvalue(L, 2); if (!lua_setupvalue(L, -2, 1)) lua_pop(L, 1); }
  lua_call(L, 0, LUA_MULTRET); return lua_gettop(L) - top;
}
}

lua_State* L() { return g_L; }
bool running() { return g_L != nullptr; }
bool busy() { return g_inStep; }
bool faulted() { return g_faulted; }
std::string lastError() { return g_lastError; }
uint32_t errorCount() { return g_errors; }
size_t memUsed() { return g_used; } size_t memPeak() { return g_peak; } size_t memLimit() { return g_limit; }
void budget(uint32_t ms) { if (g_inStep) g_budget = std::max<uint32_t>(ms, 100); }
void nativeTime(uint32_t ms) { if (g_inStep) g_native += ms; }

void stop() {
  if (!g_L) return;
  LOGI("lua", "stopping script runtime (%u KB in use, peak %u KB)", (unsigned)(g_used / 1024), (unsigned)(g_peak / 1024));
  lua_close(g_L); g_L = nullptr; g_used = 0;
}
bool start(std::string* err) {
  stop(); g_faulted = false; g_errTimes.clear(); g_peak = 0;
  g_limit = (size_t)settings::getInt("lua_mem_kb", 4096) * 1024;
  g_L = lua_newstate(alloc, nullptr);
  if (!g_L) { if (err) *err = "cannot create Lua state"; return false; }
  static const luaL_Reg libs[] = {{LUA_GNAME, luaopen_base}, {LUA_COLIBNAME, luaopen_coroutine}, {LUA_TABLIBNAME, luaopen_table},
                                  {LUA_STRLIBNAME, luaopen_string}, {LUA_MATHLIBNAME, luaopen_math}, {LUA_UTF8LIBNAME, luaopen_utf8}, {nullptr, nullptr}};
  for (const luaL_Reg* l = libs; l->func; l++) { luaL_requiref(g_L, l->name, l->func, 1); lua_pop(g_L, 1); }
  lua_pushnil(g_L); lua_setglobal(g_L, "loadfile");
  lua_register(g_L, "print", l_print); lua_register(g_L, "load", l_load); lua_register(g_L, "require", l_require); lua_register(g_L, "dofile", l_dofile);
  lua_newtable(g_L); lua_setfield(g_L, LUA_REGISTRYINDEX, "_INKY_LOADED");
  lua_sethook(g_L, hook, LUA_MASKCOUNT, 2000);
  apiRegister(g_L);
  LOGI("lua", "%s, memory cap %u KB%s", LUA_RELEASE, (unsigned)(g_limit / 1024), vfs::factoryOnlyMode() ? ", factory scripts only" : "");
  logx::crumb("lua: boot.lua");
  lua_pushcfunction(g_L, l_dofile); lua_pushstring(g_L, "sys/boot.lua");
  if (!pcallTop(1, 0, "boot")) { if (err) *err = g_lastError; stop(); return false; }
  if (lua_getglobal(g_L, "inky_step") != LUA_TFUNCTION) { lua_pop(g_L, 1); if (err) *err = "sys/boot.lua did not define inky_step(events)"; LOGE("lua", "%s", err->c_str()); stop(); return false; }
  lua_pop(g_L, 1);
  return true;
}
int step(const std::vector<UiEvent>& evs) {
  if (!g_L) return -1;
  lua_getglobal(g_L, "inky_step");
  lua_createtable(g_L, (int)evs.size(), 0);
  for (size_t i = 0; i < evs.size(); i++) {
    const UiEvent& e = evs[i]; lua_createtable(g_L, 0, 8);
    lua_pushstring(g_L, e.type.c_str()); lua_setfield(g_L, -2, "type");
    lua_pushinteger(g_L, e.x); lua_setfield(g_L, -2, "x"); lua_pushinteger(g_L, e.y); lua_setfield(g_L, -2, "y");
    if (e.dx || e.dy) { lua_pushinteger(g_L, e.dx); lua_setfield(g_L, -2, "dx"); lua_pushinteger(g_L, e.dy); lua_setfield(g_L, -2, "dy"); }
    if (e.vx || e.vy) { lua_pushnumber(g_L, e.vx); lua_setfield(g_L, -2, "vx"); lua_pushnumber(g_L, e.vy); lua_setfield(g_L, -2, "vy"); }
    if (!e.name.empty()) { lua_pushstring(g_L, e.name.c_str()); lua_setfield(g_L, -2, "name"); }
    lua_rawseti(g_L, -2, (lua_Integer)i + 1);
  }
  lua_pushinteger(g_L, hal::millis());
  if (!pcallTop(2, 1, "step")) return 1000;
  int wake = lua_isnumber(g_L, -1) ? (int)lua_tointeger(g_L, -1) : -1; lua_pop(g_L, 1);
  if (lua_gc(g_L, LUA_GCCOUNT, 0) > 0 && g_used > g_limit * 3 / 4) lua_gc(g_L, LUA_GCCOLLECT, 0);
  return wake;
}
bool sleepHook() {
  if (!g_L) return false;
  if (lua_getglobal(g_L, "inky_sleep") != LUA_TFUNCTION) { lua_pop(g_L, 1); return false; }
  return pcallTop(0, 0, "sleep screen");
}
bool http(const std::string& method, const std::string& path, const std::string& query, const std::string& body, HttpOut& out) {
  if (!g_L) { out.status = 503; out.body = "the script runtime is not running (safe mode?)"; return true; }
  if (lua_getglobal(g_L, "inky_http") != LUA_TFUNCTION) { lua_pop(g_L, 1); return false; }
  int top = lua_gettop(g_L) - 1;
  lua_createtable(g_L, 0, 5);
  lua_pushstring(g_L, method.c_str()); lua_setfield(g_L, -2, "method");
  lua_pushstring(g_L, path.c_str()); lua_setfield(g_L, -2, "path");
  lua_pushstring(g_L, query.c_str()); lua_setfield(g_L, -2, "query");
  lua_pushlstring(g_L, body.data(), body.size()); lua_setfield(g_L, -2, "body");
  lua_newtable(g_L);   // params: the query string decoded
  size_t i = 0;
  while (i < query.size()) {
    size_t a = query.find('&', i); if (a == std::string::npos) a = query.size();
    std::string kv = query.substr(i, a - i), k = kv, v; size_t eq = kv.find('=');
    if (eq != std::string::npos) { k = kv.substr(0, eq); v = kv.substr(eq + 1); }
    auto dec = [](const std::string& s) { std::string o; for (size_t j = 0; j < s.size(); j++) {
      if (s[j] == '+') o += ' '; else if (s[j] == '%' && j + 2 < s.size()) { o += (char)strtol(s.substr(j + 1, 2).c_str(), nullptr, 16); j += 2; } else o += s[j]; } return o; };
    if (!k.empty() && k != "token") { lua_pushstring(g_L, dec(v).c_str()); lua_setfield(g_L, -2, dec(k).c_str()); }
    i = a + 1;
  }
  lua_setfield(g_L, -2, "params");
  if (!pcallTop(1, 3, "web route")) { out.status = 500; out.body = g_lastError; lua_settop(g_L, top); return true; }
  if (lua_istable(g_L, top + 1)) {
    lua_getglobal(g_L, "json"); lua_getfield(g_L, -1, "encode"); lua_pushvalue(g_L, top + 1);
    if (lua_pcall(g_L, 1, 1, 0) == LUA_OK) { lua_replace(g_L, top + 1); out.type = "application/json"; } else lua_pop(g_L, 1);
    lua_pop(g_L, 1);
  }
  if (lua_isnil(g_L, top + 1)) { out.status = 404; out.body = "no route for " + path; }
  else { size_t l; const char* p = luaL_tolstring(g_L, top + 1, &l); out.body.assign(p, l); lua_pop(g_L, 1); }
  if (lua_isinteger(g_L, top + 2)) out.status = (int)lua_tointeger(g_L, top + 2);
  if (lua_isstring(g_L, top + 3)) out.type = lua_tostring(g_L, top + 3);
  lua_settop(g_L, top); return true;
}
std::string eval(const std::string& code) {
  if (!g_L) return "error: script runtime is not running (safe mode?)";
  g_capture = true; g_captured.clear();
  std::string ret = "return " + code;
  if (luaL_loadbufferx(g_L, ret.data(), ret.size(), "=console", "t") != LUA_OK) {
    lua_pop(g_L, 1);
    if (luaL_loadbufferx(g_L, code.data(), code.size(), "=console", "t") != LUA_OK) { std::string e = lua_tostring(g_L, -1); lua_pop(g_L, 1); g_capture = false; return "error: " + e; }
  }
  int top = lua_gettop(g_L) - 1;
  bool ok = pcallTop(0, LUA_MULTRET, "console");
  std::string out = g_captured; g_capture = false;
  if (!ok) return out + "error: " + g_lastError;
  int n = lua_gettop(g_L) - top;
  for (int i = 1; i <= n; i++) {
    bool done = false;
    if (lua_istable(g_L, top + i)) {   // tables print as pretty JSON (falls back to table: 0x... for cycles/functions)
      lua_getglobal(g_L, "json");
      if (lua_istable(g_L, -1)) {
        lua_getfield(g_L, -1, "encode"); lua_pushvalue(g_L, top + i); lua_pushboolean(g_L, 1);
        if (lua_pcall(g_L, 2, 1, 0) == LUA_OK && lua_isstring(g_L, -1)) { size_t l; const char* p = lua_tolstring(g_L, -1, &l); out.append(p, l); done = true; }
        lua_pop(g_L, 1);
      }
      lua_pop(g_L, 1);
    }
    if (!done) { size_t l; const char* p = luaL_tolstring(g_L, top + i, &l); out.append(p, l); lua_pop(g_L, 1); }
    out += i < n ? "\t" : "\n";
  }
  lua_settop(g_L, top);
  return out;
}
}
