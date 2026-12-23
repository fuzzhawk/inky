// The Lua API: gfx, screen, image, font, fs, json, log, sys, net, book. Documented in docs/LUA_API.md.
#include "vm.h"
#include "version.h"
#include "runtime.h"
#include "canvas.h"
#include "font.h"
#include "image.h"
#include "vfs.h"
#include "log.h"
#include "settings.h"
#include "book.h"
#include "httpd.h"
#include "update.h"
#include "sha256.h"
#include "zip.h"
#include <thread>
#include <mutex>
#include <memory>
#include <map>
#include "../hal/hal.h"
#include <string.h>
#include <stdlib.h>
#include <algorithm>
#include <math.h>
#include <time.h>
#include <set>
extern "C" {
#include "lua.h"
#include "lauxlib.h"
}


namespace {
// ---------------------------------------------------------------- helpers
const char* CANVAS_MT = "inky.canvas";
const char* BOOK_MT = "inky.book";
Canvas* g_target = nullptr;            // nullptr = the screen
size_t g_canvasBytes = 0; const size_t CANVAS_CAP = 3u << 20;
int g_sinceFull = 0;

Canvas& T() { return g_target ? *g_target : rt::screen(); }
int I(lua_State* L, int i) { return (int)luaL_checknumber(L, i); }
int OI(lua_State* L, int i, int d) { return lua_isnoneornil(L, i) ? d : (int)luaL_checknumber(L, i); }
uint8_t COL(lua_State* L, int i, int d = 0) {
  if (lua_isnoneornil(L, i)) return (uint8_t)d;
  if (lua_type(L, i) == LUA_TSTRING) {
    std::string s = lua_tostring(L, i);
    if (s == "black") return 0; if (s == "dark") return 85; if (s == "light") return 170; if (s == "white") return 255;
    return (uint8_t)luaL_error(L, "unknown colour '%s' (use 0..255 or black/dark/light/white)", s.c_str());
  }
  int v = (int)luaL_checknumber(L, i); return (uint8_t)(v < 0 ? 0 : v > 255 ? 255 : v);
}
bool OB(lua_State* L, int i, bool d) { return lua_isnoneornil(L, i) ? d : lua_toboolean(L, i); }
std::string tagOf(lua_State* L) {
  lua_Debug ar; std::string tag = "lua";
  if (lua_getstack(L, 1, &ar) && lua_getinfo(L, "S", &ar) && ar.short_src[0]) { tag = ar.short_src; size_t s = tag.rfind('/'); if (s != std::string::npos) tag = tag.substr(s + 1); }
  return tag;
}
std::set<std::string> g_missingFonts;
const Font* fontArg(lua_State* L, const std::string& name) {
  if (name.empty()) return &fonts::ui();
  const Font* f = fonts::get(name);
  if (!f) { if (g_missingFonts.insert(name).second) logx::write(logx::Warn, tagOf(L).c_str(), "font '%s' not found, using ui", name.c_str()); return &fonts::ui(); }
  return f;
}
// read a TextStyle from an options table at index i (or a font name string)
TextStyle styleArg(lua_State* L, int i) {
  TextStyle st; st.font = &fonts::ui();
  if (lua_type(L, i) == LUA_TSTRING) { st.font = fontArg(L, lua_tostring(L, i)); return st; }
  if (!lua_istable(L, i)) return st;
  lua_getfield(L, i, "font"); if (lua_isstring(L, -1)) st.font = fontArg(L, lua_tostring(L, -1)); lua_pop(L, 1);
  lua_getfield(L, i, "color"); if (!lua_isnil(L, -1)) st.color = COL(L, -1); lua_pop(L, 1);
  lua_getfield(L, i, "align");
  if (lua_type(L, -1) == LUA_TSTRING) { std::string a = lua_tostring(L, -1); st.align = a == "center" ? 1 : a == "right" ? 2 : 0; }
  lua_pop(L, 1);
  lua_getfield(L, i, "width"); st.width = lua_isnumber(L, -1) ? (int)lua_tonumber(L, -1) : 0; lua_pop(L, 1);
  lua_getfield(L, i, "gap"); st.lineGap = lua_isnumber(L, -1) ? (int)lua_tonumber(L, -1) : 0; lua_pop(L, 1);
  lua_getfield(L, i, "lines"); st.maxLines = lua_isnumber(L, -1) ? (int)lua_tonumber(L, -1) : 0; lua_pop(L, 1);
  lua_getfield(L, i, "bold"); st.bold = lua_toboolean(L, -1); lua_pop(L, 1);
  lua_getfield(L, i, "underline"); st.underline = lua_toboolean(L, -1); lua_pop(L, 1);
  return st;
}
int optField(lua_State* L, int t, const char* k, int d) {
  if (!lua_istable(L, t)) return d;
  lua_getfield(L, t, k); int v = lua_isnumber(L, -1) ? (int)lua_tonumber(L, -1) : d; lua_pop(L, 1); return v;
}
bool optBool(lua_State* L, int t, const char* k, bool d) {
  if (!lua_istable(L, t)) return d;
  lua_getfield(L, t, k); bool v = lua_isnil(L, -1) ? d : lua_toboolean(L, -1); lua_pop(L, 1); return v;
}
std::string optStr(lua_State* L, int t, const char* k, const char* d) {
  if (!lua_istable(L, t)) return d;
  lua_getfield(L, t, k); std::string v = lua_isstring(L, -1) ? lua_tostring(L, -1) : d; lua_pop(L, 1); return v;
}
std::string pathArg(lua_State* L, int i) {
  std::string p = luaL_checkstring(L, i);
  if (!vfs::valid(p)) luaL_error(L, "invalid path '%s' (relative to the inky folder, no '..')", p.c_str());
  return p;
}

// ---------------------------------------------------------------- canvas objects
struct CanvasUd { Canvas* c; };
Canvas* checkCanvas(lua_State* L, int i) {
  CanvasUd* u = (CanvasUd*)luaL_checkudata(L, i, CANVAS_MT);
  if (!u->c) luaL_error(L, "canvas was freed"); return u->c;
}
int canvas_gc(lua_State* L) {
  CanvasUd* u = (CanvasUd*)luaL_checkudata(L, 1, CANVAS_MT);
  if (u->c) { if (g_target == u->c) g_target = nullptr; g_canvasBytes -= u->c->bytes(); delete u->c; u->c = nullptr; }
  return 0;
}
int canvas_size(lua_State* L) { Canvas* c = checkCanvas(L, 1); lua_pushinteger(L, c->width()); lua_pushinteger(L, c->height()); return 2; }
int canvas_tostring(lua_State* L) { CanvasUd* u = (CanvasUd*)luaL_checkudata(L, 1, CANVAS_MT); lua_pushfstring(L, "canvas(%dx%d)", u->c ? u->c->width() : 0, u->c ? u->c->height() : 0); return 1; }

// ---------------------------------------------------------------- gfx
int g_size(lua_State* L) { lua_pushinteger(L, T().width()); lua_pushinteger(L, T().height()); return 2; }
int g_clear(lua_State* L) { T().clear(COL(L, 1, 255)); return 0; }
int g_fill(lua_State* L) { T().fill(I(L, 1), I(L, 2), I(L, 3), I(L, 4), COL(L, 5)); return 0; }
int g_rect(lua_State* L) { T().rect(I(L, 1), I(L, 2), I(L, 3), I(L, 4), COL(L, 5), OI(L, 6, 1)); return 0; }
int g_rrect(lua_State* L) { T().roundRect(I(L, 1), I(L, 2), I(L, 3), I(L, 4), I(L, 5), COL(L, 6), OB(L, 7, false), OI(L, 8, 1)); return 0; }
int g_line(lua_State* L) { T().line(I(L, 1), I(L, 2), I(L, 3), I(L, 4), COL(L, 5), OI(L, 6, 1)); return 0; }
int g_circle(lua_State* L) { T().circle(I(L, 1), I(L, 2), I(L, 3), COL(L, 4), OB(L, 5, false), OI(L, 6, 1)); return 0; }
int g_ellipse(lua_State* L) { T().ellipse(I(L, 1), I(L, 2), I(L, 3), I(L, 4), COL(L, 5), OB(L, 6, false)); return 0; }
int g_poly(lua_State* L) {
  luaL_checktype(L, 1, LUA_TTABLE); std::vector<int> xy; lua_Integer n = luaL_len(L, 1);
  if (n < 4 || n % 2) return luaL_error(L, "gfx.poly needs {x1,y1,x2,y2,...}");
  for (lua_Integer i = 1; i <= n; i++) { lua_geti(L, 1, i); xy.push_back((int)lua_tonumber(L, -1)); lua_pop(L, 1); }
  T().polygon(xy, COL(L, 2), OB(L, 3, false), OI(L, 4, 1)); return 0;
}
int g_pixel(lua_State* L) { T().pixel(I(L, 1), I(L, 2), COL(L, 3)); return 0; }
int g_get(lua_State* L) { lua_pushinteger(L, T().get(I(L, 1), I(L, 2))); return 1; }
int g_pattern(lua_State* L) {
  int style = 0;
  if (lua_type(L, 6) == LUA_TSTRING) { std::string s = lua_tostring(L, 6); style = s == "hatch" ? 1 : s == "cross" ? 2 : s == "dots" ? 3 : 0; }
  T().pattern(I(L, 1), I(L, 2), I(L, 3), I(L, 4), I(L, 5), style); return 0;
}
int g_invert(lua_State* L) { T().invert(I(L, 1), I(L, 2), I(L, 3), I(L, 4)); return 0; }
int g_dither(lua_State* L) { T().dither(OI(L, 1, 0), OI(L, 2, 0), OI(L, 3, T().width()), OI(L, 4, T().height())); return 0; }
int g_clip(lua_State* L) { if (lua_isnoneornil(L, 1)) T().noClip(); else T().clip(I(L, 1), I(L, 2), I(L, 3), I(L, 4)); return 0; }
int g_text(lua_State* L) {
  size_t n; const char* s = luaL_checklstring(L, 1, &n); TextStyle st = styleArg(L, 4);
  auto r = T().text(std::string(s, n), I(L, 2), I(L, 3), st); lua_pushinteger(L, r.first); lua_pushinteger(L, r.second); return 2;
}
int g_measure(lua_State* L) {
  size_t n; const char* s = luaL_checklstring(L, 1, &n); TextStyle st = styleArg(L, 2);
  auto r = Canvas::measureBox(std::string(s, n), st); lua_pushinteger(L, r.first); lua_pushinteger(L, r.second); return 2;
}
int g_wrap(lua_State* L) {
  size_t n; const char* s = luaL_checklstring(L, 1, &n); const Font* f = fontArg(L, luaL_optstring(L, 2, "")); int w = I(L, 3);
  auto lines = Canvas::wrap(std::string(s, n), *f, w); lua_createtable(L, (int)lines.size(), 0);
  for (size_t i = 0; i < lines.size(); i++) { lua_pushlstring(L, lines[i].data(), lines[i].size()); lua_rawseti(L, -2, (lua_Integer)i + 1); }
  return 1;
}
int g_font(lua_State* L) {   // gfx.font(name) -> lineHeight, ascent, descent (nil if missing)
  std::string name = luaL_optstring(L, 1, ""); const Font* f = name.empty() ? &fonts::ui() : fonts::get(name);
  if (!f) { lua_pushnil(L); return 1; }
  lua_pushinteger(L, f->lineH); lua_pushinteger(L, f->ascent); lua_pushinteger(L, f->descent); return 3;
}
// gfx.image(path, x, y [, {w=, h=, fit="contain"|"cover"|"stretch", invert=, key=, align=}]) -> w, h drawn
int g_image(lua_State* L) {
  std::string path = pathArg(L, 1); int x = I(L, 2), y = I(L, 3); std::string err;
  uint32_t t0 = hal::cpuMs(); auto im = images::load(path, &err); vm::nativeTime(hal::cpuMs() - t0);
  if (!im) return luaL_error(L, "%s", err.c_str());
  int bw = optField(L, 4, "w", 0), bh = optField(L, 4, "h", 0);
  std::string fit = optStr(L, 4, "fit", "contain");
  int dw = im->w, dh = im->h, ox = 0, oy = 0;
  if (bw || bh) {
    if (!bw) bw = im->w * bh / im->h; if (!bh) bh = im->h * bw / im->w;
    if (fit == "stretch") { dw = bw; dh = bh; }
    else {
      double sx = (double)bw / im->w, sy = (double)bh / im->h, s = fit == "cover" ? std::max(sx, sy) : std::min(sx, sy);
      dw = std::max(1, (int)(im->w * s + 0.5)); dh = std::max(1, (int)(im->h * s + 0.5)); ox = (bw - dw) / 2; oy = (bh - dh) / 2;
    }
  }
  Canvas& c = T();
  if (fit == "cover" && (bw || bh)) { c.clip(x, y, bw, bh); }
  c.drawPacked(im->data, im->bpp, im->w, im->h, x + ox, y + oy, dw, dh, optBool(L, 4, "invert", false), optField(L, 4, "key", -1));
  if (fit == "cover" && (bw || bh)) c.noClip();
  lua_pushinteger(L, dw); lua_pushinteger(L, dh); lua_pushinteger(L, x + ox); lua_pushinteger(L, y + oy); return 4;
}
int g_imageinfo(lua_State* L) {
  std::string path = pathArg(L, 1), err; auto im = images::load(path, &err);
  if (!im) { lua_pushnil(L); lua_pushstring(L, err.c_str()); return 2; }
  lua_pushinteger(L, im->w); lua_pushinteger(L, im->h); lua_pushinteger(L, im->bpp); return 3;
}
int g_save(lua_State* L) {   // gfx.save(path [, bpp 1|2|8 [, x, y, w, h]]) -> ok: the target (screen or canvas) as an .ib image
  std::string p = pathArg(L, 1); int bpp = OI(L, 2, 1); Canvas& c = T();
  if (bpp != 1 && bpp != 2 && bpp != 8) return luaL_error(L, "gfx.save: bpp must be 1, 2 or 8");
  int x0 = OI(L, 3, 0), y0 = OI(L, 4, 0), w = OI(L, 5, c.width() - x0), h = OI(L, 6, c.height() - y0);
  x0 = std::max(0, x0); y0 = std::max(0, y0); w = std::min(w, c.width() - x0); h = std::min(h, c.height() - y0);
  if (w <= 0 || h <= 0) return luaL_error(L, "gfx.save: empty area");
  int row = (w * bpp + 7) / 8; std::string o = "IMG1"; o.resize(12 + (size_t)row * h, '\0');
  o[4] = (char)(w & 255); o[5] = (char)(w >> 8); o[6] = (char)(h & 255); o[7] = (char)(h >> 8); o[8] = (char)bpp;
  uint8_t* out = (uint8_t*)&o[12]; const uint8_t* src = c.data();
  for (int y = 0; y < h; y++) {
    uint8_t* r = out + (size_t)y * row; const uint8_t* s = src + (size_t)(y0 + y) * c.width() + x0;
    for (int x = 0; x < w; x++) {
      uint8_t v = s[x];
      if (bpp == 8) r[x] = v;
      else if (bpp == 2) r[x >> 2] |= (uint8_t)((v >> 6) << (6 - 2 * (x & 3)));
      else if (v < 128) r[x >> 3] |= (uint8_t)(0x80 >> (x & 7));
    }
  }
  uint32_t t0 = hal::cpuMs(); bool ok = vfs::write(p, o); vm::nativeTime(hal::cpuMs() - t0);
  lua_pushboolean(L, ok); return 1;
}
int g_canvas(lua_State* L) {
  int w = I(L, 1), h = I(L, 2);
  if (w <= 0 || h <= 0 || w > 2048 || h > 2048) return luaL_error(L, "canvas size %dx%d out of range", w, h);
  if (g_canvasBytes + (size_t)w * h > CANVAS_CAP) { lua_gc(L, LUA_GCCOLLECT, 0); if (g_canvasBytes + (size_t)w * h > CANVAS_CAP) return luaL_error(L, "too much canvas memory (%u KB in use, limit %u KB); free unused canvases", (unsigned)(g_canvasBytes / 1024), (unsigned)(CANVAS_CAP / 1024)); }
  CanvasUd* u = (CanvasUd*)lua_newuserdatauv(L, sizeof(CanvasUd), 0); u->c = nullptr;
  luaL_setmetatable(L, CANVAS_MT);
  Canvas* c = new Canvas(); if (!c->resize(w, h)) { delete c; return luaL_error(L, "out of memory for a %dx%d canvas", w, h); }
  u->c = c; g_canvasBytes += c->bytes();
  if (lua_isinteger(L, 3) || lua_isstring(L, 3)) c->clear(COL(L, 3, 255));
  return 1;
}
int g_settarget(lua_State* L) { g_target = lua_isnoneornil(L, 1) ? nullptr : checkCanvas(L, 1); return 0; }
// gfx.blit(canvas, x, y [, {w=, h=, key=, sx=, sy=, sw=, sh=}])
int g_blit(lua_State* L) {
  Canvas* src = checkCanvas(L, 1); int x = I(L, 2), y = I(L, 3);
  int w = optField(L, 4, "w", 0), h = optField(L, 4, "h", 0), key = optField(L, 4, "key", -1);
  if (src == &T()) return luaL_error(L, "cannot blit a canvas onto itself");
  if (w || h) T().blitScaled(*src, x, y, w ? w : src->width(), h ? h : src->height(), key);
  else T().blit(*src, x, y, optField(L, 4, "sx", 0), optField(L, 4, "sy", 0), optField(L, 4, "sw", -1), optField(L, 4, "sh", -1), key);
  return 0;
}

// ---------------------------------------------------------------- screen
int s_show(lua_State* L) {
  std::string m = luaL_optstring(L, 1, "auto"); Refresh r;
  int fullEvery = settings::getInt("full_every", 12);
  if (m == "full") r = Refresh::Full;
  else if (m == "partial") r = Refresh::Partial;
  else if (m == "fast") r = Refresh::Fast;
  else if (m == "gray") r = Refresh::Gray;
  else if (m == "auto") r = (fullEvery > 0 && g_sinceFull >= fullEvery) ? Refresh::Full : Refresh::Partial;
  else return luaL_error(L, "screen.show: unknown mode '%s' (auto, full, partial, fast, gray)", m.c_str());
  if (g_target) return luaL_error(L, "screen.show while drawing to a canvas: call gfx.target() first");
  rt::show(r);
  if (r == Refresh::Full || r == Refresh::Gray) g_sinceFull = 0; else g_sinceFull++;
  lua_pushinteger(L, rt::lastPushMs()); return 1;
}
int s_stats(lua_State* L) {
  lua_createtable(L, 0, 6);
  lua_pushinteger(L, rt::lastPushMs()); lua_setfield(L, -2, "last_ms");
  const char* n[] = {"full", "partial", "fast", "gray"};
  for (int i = 0; i < 4; i++) { lua_pushinteger(L, rt::pushes((Refresh)i)); lua_setfield(L, -2, n[i]); }
  lua_pushinteger(L, g_sinceFull); lua_setfield(L, -2, "since_full");
  lua_pushboolean(L, hal::grayCapable() && settings::getInt("gray", 1) != 0); lua_setfield(L, -2, "gray_ok");
  return 1;
}

// ---------------------------------------------------------------- fs
int f_read(lua_State* L) {
  std::string p = pathArg(L, 1), d;
  uint32_t t0 = hal::cpuMs(); bool ok = vfs::read(p, d, (size_t)luaL_optinteger(L, 2, 4 << 20)); vm::nativeTime(hal::cpuMs() - t0);
  if (!ok) { lua_pushnil(L); lua_pushfstring(L, "cannot read %s", p.c_str()); return 2; }
  lua_pushlstring(L, d.data(), d.size()); return 1;
}
int f_write(lua_State* L) {
  std::string p = pathArg(L, 1); size_t n; const char* d = luaL_checklstring(L, 2, &n);
  uint32_t t0 = hal::cpuMs(); bool ok = vfs::write(p, std::string(d, n)); vm::nativeTime(hal::cpuMs() - t0);
  if (!ok) logx::write(logx::Warn, tagOf(L).c_str(), "could not write %s", p.c_str());
  lua_pushboolean(L, ok); return 1;
}
int f_append(lua_State* L) { std::string p = pathArg(L, 1); size_t n; const char* d = luaL_checklstring(L, 2, &n); lua_pushboolean(L, vfs::append(p, std::string(d, n))); return 1; }
int f_list(lua_State* L) {
  std::string p = lua_isnoneornil(L, 1) ? "" : pathArg(L, 1); auto v = vfs::list(p);
  lua_createtable(L, (int)v.size(), 0);
  for (size_t i = 0; i < v.size(); i++) {
    lua_createtable(L, 0, 4);
    lua_pushstring(L, v[i].name.c_str()); lua_setfield(L, -2, "name");
    lua_pushboolean(L, v[i].dir); lua_setfield(L, -2, "dir");
    lua_pushinteger(L, v[i].size); lua_setfield(L, -2, "size");
    lua_pushboolean(L, v[i].factory); lua_setfield(L, -2, "factory");
    lua_pushinteger(L, v[i].layer); lua_setfield(L, -2, "layer");
    lua_rawseti(L, -2, (lua_Integer)i + 1);
  }
  return 1;
}
int f_sha256(lua_State* L) {   // fs.sha256(path) -> hex digest, or nil
  std::string p = pathArg(L, 1), at = vfs::locate(p); uint32_t t0 = hal::cpuMs(); std::string h;
  if (!at.empty()) h = sha256File(at); else { std::string d; if (vfs::read(p, d)) { Sha256 s; s.update(d.data(), d.size()); h = s.hex(); } }
  vm::nativeTime(hal::cpuMs() - t0);
  if (h.empty()) lua_pushnil(L); else lua_pushstring(L, h.c_str()); return 1;
}
int f_unzip(lua_State* L) {    // fs.unzip(zip, dir) -> files written, or nil, error
  std::string z = pathArg(L, 1), d = pathArg(L, 2), at = vfs::locate(z);
  Zip zip; if (at.empty() || !zip.open(at)) { lua_pushnil(L); lua_pushstring(L, "cannot open the zip"); return 2; }
  uint32_t t0 = hal::cpuMs(); int n = 0;
  for (auto& e : zip.entries()) {
    if (e.name.empty() || e.name.back() == '/') continue;
    std::string rel = d.empty() ? e.name : d + "/" + e.name, data;
    if (!vfs::valid(rel)) continue;
    if (!zip.read(e.name, data) || !vfs::write(rel, data)) { vm::nativeTime(hal::cpuMs() - t0); lua_pushnil(L); lua_pushfstring(L, "cannot unpack %s", e.name.c_str()); return 2; }
    n++; hal::feedWatchdog();
  }
  vm::nativeTime(hal::cpuMs() - t0); lua_pushinteger(L, n); return 1;
}
int f_exists(lua_State* L) { lua_pushboolean(L, vfs::exists(pathArg(L, 1))); return 1; }
int f_isdir(lua_State* L) { lua_pushboolean(L, vfs::isDir(pathArg(L, 1))); return 1; }
int f_size(lua_State* L) { std::string p = pathArg(L, 1); uint32_t t0 = hal::cpuMs(); long s = vfs::size(p); vm::nativeTime(hal::cpuMs() - t0); if (s < 0) lua_pushnil(L); else lua_pushinteger(L, s); return 1; }
int f_remove(lua_State* L) {   // fs.remove(path [, tree]): tree = true removes a folder and everything in it
  std::string p = pathArg(L, 1); if (p.empty()) return luaL_error(L, "fs.remove: refusing to remove the inky folder");
  uint32_t t0 = hal::cpuMs(); bool ok = lua_toboolean(L, 2) ? vfs::removeTree(p) : vfs::remove(p); vm::nativeTime(hal::cpuMs() - t0);
  lua_pushboolean(L, ok); return 1;
}
int f_mkdir(lua_State* L) { lua_pushboolean(L, vfs::mkdirs(pathArg(L, 1))); return 1; }
int f_rename(lua_State* L) { lua_pushboolean(L, vfs::rename(pathArg(L, 1), pathArg(L, 2))); return 1; }
int f_onsd(lua_State* L) { lua_pushboolean(L, vfs::onSd(pathArg(L, 1))); return 1; }

// ---------------------------------------------------------------- json
struct JP { const char* p; const char* e; lua_State* L; int depth; };
void jws(JP& j) { while (j.p < j.e && (*j.p == ' ' || *j.p == '\t' || *j.p == '\n' || *j.p == '\r')) j.p++; }
const char* g_jstart = nullptr;
[[noreturn]] void jfail(JP& j, const char* what) { luaL_error(j.L, "json: %s at byte %d", what, (int)(j.p - g_jstart)); abort(); }
void jval(JP& j);
void jstr(JP& j) {
  j.p++; std::string s;
  while (j.p < j.e && *j.p != '"') {
    char c = *j.p++;
    if (c != '\\') { s += c; continue; }
    if (j.p >= j.e) break;
    char x = *j.p++;
    switch (x) {
      case 'n': s += '\n'; break; case 't': s += '\t'; break; case 'r': s += '\r'; break; case 'b': s += '\b'; break; case 'f': s += '\f'; break;
      case 'u': {
        auto hex4 = [&](uint32_t& v) { if (j.e - j.p < 4) return false; v = 0; for (int i = 0; i < 4; i++) { char h = *j.p++; v <<= 4;
            if (h >= '0' && h <= '9') v |= h - '0'; else if (h >= 'a' && h <= 'f') v |= h - 'a' + 10; else if (h >= 'A' && h <= 'F') v |= h - 'A' + 10; else return false; } return true; };
        uint32_t cp; if (!hex4(cp)) jfail(j, "bad \\u escape");
        if (cp >= 0xD800 && cp < 0xDC00 && j.e - j.p >= 6 && j.p[0] == '\\' && j.p[1] == 'u') { j.p += 2; uint32_t lo; if (hex4(lo) && lo >= 0xDC00 && lo < 0xE000) cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00); }
        utf8Append(s, cp); break;
      }
      default: s += x;
    }
  }
  if (j.p >= j.e) jfail(j, "unterminated string");
  j.p++; lua_pushlstring(j.L, s.data(), s.size());
}
void jval(JP& j) {
  jws(j); if (j.p >= j.e) jfail(j, "unexpected end");
  if (++j.depth > 100) jfail(j, "nested too deeply");
  luaL_checkstack(j.L, 4, "json");
  char c = *j.p;
  if (c == '{') {
    j.p++; lua_newtable(j.L); jws(j);
    if (j.p < j.e && *j.p == '}') { j.p++; j.depth--; return; }
    for (;;) {
      jws(j); if (j.p >= j.e || *j.p != '"') jfail(j, "expected a key");
      jstr(j); jws(j); if (j.p >= j.e || *j.p != ':') jfail(j, "expected ':'"); j.p++;
      jval(j); lua_rawset(j.L, -3); jws(j);
      if (j.p < j.e && *j.p == ',') { j.p++; continue; }
      if (j.p < j.e && *j.p == '}') { j.p++; break; }
      jfail(j, "expected ',' or '}'");
    }
  } else if (c == '[') {
    j.p++; lua_newtable(j.L); jws(j); lua_Integer i = 1;
    if (j.p < j.e && *j.p == ']') { j.p++; j.depth--; return; }
    for (;;) {
      jval(j); lua_rawseti(j.L, -2, i++); jws(j);
      if (j.p < j.e && *j.p == ',') { j.p++; continue; }
      if (j.p < j.e && *j.p == ']') { j.p++; break; }
      jfail(j, "expected ',' or ']'");
    }
  } else if (c == '"') jstr(j);
  else if (j.e - j.p >= 4 && !strncmp(j.p, "true", 4)) { j.p += 4; lua_pushboolean(j.L, 1); }
  else if (j.e - j.p >= 5 && !strncmp(j.p, "false", 5)) { j.p += 5; lua_pushboolean(j.L, 0); }
  else if (j.e - j.p >= 4 && !strncmp(j.p, "null", 4)) { j.p += 4; lua_pushnil(j.L); }
  else if (c == '-' || (c >= '0' && c <= '9')) {
    const char* s = j.p; bool fl = false;
    if (*j.p == '-') j.p++;
    while (j.p < j.e && ((*j.p >= '0' && *j.p <= '9') || *j.p == '.' || *j.p == 'e' || *j.p == 'E' || *j.p == '+' || *j.p == '-')) { if (*j.p == '.' || *j.p == 'e' || *j.p == 'E') fl = true; j.p++; }
    std::string num(s, j.p - s);
    if (!fl && num.size() < 18) lua_pushinteger(j.L, strtoll(num.c_str(), nullptr, 10)); else lua_pushnumber(j.L, strtod(num.c_str(), nullptr));
  } else jfail(j, "unexpected character");
  j.depth--;
}
int j_decode(lua_State* L) {
  size_t n; const char* s = luaL_checklstring(L, 1, &n); JP j{s, s + n, L, 0}; g_jstart = s;
  jval(j); jws(j); if (j.p != j.e) jfail(j, "trailing characters");
  return 1;
}
void jenc(lua_State* L, int i, std::string& o, int depth, bool pretty) {
  if (depth > 64) luaL_error(L, "json.encode: nested too deeply (cycle?)");
  i = lua_absindex(L, i);
  auto nl = [&](int d) { if (pretty) { o += '\n'; o.append(d * 2, ' '); } };
  switch (lua_type(L, i)) {
    case LUA_TNIL: o += "null"; break;
    case LUA_TBOOLEAN: o += lua_toboolean(L, i) ? "true" : "false"; break;
    case LUA_TNUMBER:
      if (lua_isinteger(L, i)) o += std::to_string((long long)lua_tointeger(L, i));
      else { double d = lua_tonumber(L, i); if (!isfinite(d)) { o += "null"; break; } char b[32]; snprintf(b, sizeof b, "%.14g", d); o += b; }
      break;
    case LUA_TSTRING: { size_t n; const char* s = lua_tolstring(L, i, &n); o += '"'; o += jsonEsc(std::string(s, n)); o += '"'; break; }
    case LUA_TTABLE: {
      lua_Integer n = (lua_Integer)lua_rawlen(L, i); bool arr = n > 0;
      if (!arr) { lua_pushnil(L); if (lua_next(L, i) == 0) { o += "[]"; break; } lua_pop(L, 2); }   // empty table -> []
      if (arr) {
        o += '[';
        for (lua_Integer k = 1; k <= n; k++) { if (k > 1) o += ','; nl(depth + 1); lua_rawgeti(L, i, k); jenc(L, -1, o, depth + 1, pretty); lua_pop(L, 1); }
        nl(depth); o += ']';
      } else {
        o += '{'; bool first = true; lua_pushnil(L);
        while (lua_next(L, i)) {
          if (!first) o += ','; first = false; nl(depth + 1);
          lua_pushvalue(L, -2); size_t kn; const char* k = luaL_tolstring(L, -1, &kn); o += '"'; o += jsonEsc(std::string(k, kn)); o += pretty ? "\": " : "\":"; lua_pop(L, 2);
          jenc(L, -1, o, depth + 1, pretty); lua_pop(L, 1);
        }
        nl(depth); o += '}';
      }
      break;
    }
    default: luaL_error(L, "json.encode: cannot encode a %s", luaL_typename(L, i));
  }
}
int j_encode(lua_State* L) { std::string o; jenc(L, 1, o, 0, lua_toboolean(L, 2)); lua_pushlstring(L, o.data(), o.size()); return 1; }

// ---------------------------------------------------------------- log
int logAt(lua_State* L, logx::Level lv) {
  int n = lua_gettop(L); std::string s;
  for (int i = 1; i <= n; i++) { size_t l; const char* p = luaL_tolstring(L, i, &l); if (i > 1) s += " "; s.append(p, l); lua_pop(L, 1); }
  logx::line(lv, tagOf(L).c_str(), s); return 0;
}
int l_debug(lua_State* L) { return logAt(L, logx::Debug); }
int l_info(lua_State* L) { return logAt(L, logx::Info); }
int l_warn(lua_State* L) { return logAt(L, logx::Warn); }
int l_error(lua_State* L) { return logAt(L, logx::Error); }
int l_crumb(lua_State* L) { logx::crumb(luaL_checkstring(L, 1)); return 0; }
// log.lines([since_seq [, min_level 0..4 [, max]]]) -> { {seq=, ms=, level="I", tag=, msg=, text=}, ... }
int l_lines(lua_State* L) {
  auto v = logx::since((uint32_t)luaL_optinteger(L, 1, 0), (int)luaL_optinteger(L, 2, 0), (size_t)luaL_optinteger(L, 3, 200));
  lua_createtable(L, (int)v.size(), 0);
  for (size_t i = 0; i < v.size(); i++) {
    lua_createtable(L, 0, 6);
    lua_pushinteger(L, v[i].seq); lua_setfield(L, -2, "seq");
    lua_pushinteger(L, v[i].ms); lua_setfield(L, -2, "ms");
    lua_pushstring(L, logx::levelName(v[i].level)); lua_setfield(L, -2, "level");
    lua_pushinteger(L, v[i].level); lua_setfield(L, -2, "lv");
    lua_pushstring(L, v[i].tag.c_str()); lua_setfield(L, -2, "tag");
    lua_pushstring(L, v[i].msg.c_str()); lua_setfield(L, -2, "msg");
    std::string t = logx::format(v[i]); lua_pushstring(L, t.c_str()); lua_setfield(L, -2, "text");
    lua_rawseti(L, -2, (lua_Integer)i + 1);
  }
  return 1;
}
int l_counts(lua_State* L) {
  lua_createtable(L, 0, 5); const char* n[] = {"debug", "info", "warn", "error", "fatal"};
  for (int i = 0; i < 5; i++) { lua_pushinteger(L, logx::count((logx::Level)i)); lua_setfield(L, -2, n[i]); }
  lua_pushinteger(L, logx::lastSeq()); lua_setfield(L, -2, "last"); return 1;
}
int l_crash(lua_State* L) { std::string c = logx::crashText(); if (c.empty()) lua_pushnil(L); else lua_pushstring(L, c.c_str()); return 1; }

// ---------------------------------------------------------------- sys
int y_millis(lua_State* L) { lua_pushinteger(L, hal::millis()); return 1; }
int y_time(lua_State* L) { lua_pushinteger(L, (lua_Integer)time(nullptr)); return 1; }
int y_date(lua_State* L) {   // sys.date([fmt [, t]]) -> table, or strftime string
  time_t t = lua_isnoneornil(L, 2) ? time(nullptr) : (time_t)luaL_checkinteger(L, 2); struct tm tm; localtime_r(&t, &tm);
  if (lua_isstring(L, 1)) { char b[128]; size_t n = strftime(b, sizeof b, lua_tostring(L, 1), &tm); lua_pushlstring(L, b, n); return 1; }
  lua_createtable(L, 0, 8);
  lua_pushinteger(L, tm.tm_year + 1900); lua_setfield(L, -2, "year"); lua_pushinteger(L, tm.tm_mon + 1); lua_setfield(L, -2, "month");
  lua_pushinteger(L, tm.tm_mday); lua_setfield(L, -2, "day"); lua_pushinteger(L, tm.tm_hour); lua_setfield(L, -2, "hour");
  lua_pushinteger(L, tm.tm_min); lua_setfield(L, -2, "min"); lua_pushinteger(L, tm.tm_sec); lua_setfield(L, -2, "sec");
  lua_pushinteger(L, tm.tm_wday + 1); lua_setfield(L, -2, "wday"); lua_pushinteger(L, tm.tm_yday + 1); lua_setfield(L, -2, "yday");
  lua_pushboolean(L, t > 1700000000); lua_setfield(L, -2, "valid");
  return 1;
}
int y_battery(lua_State* L) { lua_pushinteger(L, hal::batteryPercent()); lua_pushboolean(L, hal::charging()); return 2; }
int y_light(lua_State* L) {   // sys.light([level 0..100 [, warmth 0..100]]) -> level, warmth
  if (!lua_isnoneornil(L, 1)) {
    int lv = std::max(0, std::min(100, I(L, 1))), wm = lua_isnoneornil(L, 2) ? settings::getInt("warmth", 70) : std::max(0, std::min(100, I(L, 2)));
    hal::frontlight(lv, wm); settings::set("light", std::to_string(lv)); settings::set("warmth", std::to_string(wm));
  }
  lua_pushinteger(L, settings::getInt("light", 0)); lua_pushinteger(L, settings::getInt("warmth", 70)); return 2;
}
int y_sleep(lua_State* L) { (void)L; rt::requestSleep(); return 0; }
int y_reload(lua_State* L) { logx::write(logx::Info, tagOf(L).c_str(), "script reload requested"); rt::requestReload(); return 0; }
int y_restart(lua_State* L) { logx::write(logx::Warn, tagOf(L).c_str(), "restart requested by script"); logx::flush(); hal::restart(); return 0; }
int y_safemode(lua_State* L) { std::string r = luaL_optstring(L, 1, "requested by a script"); rt::enterSafeMode(r); return luaL_error(L, "entering safe mode"); }
int y_mem(lua_State* L) { lua_pushinteger(L, vm::memUsed()); lua_pushinteger(L, vm::memPeak()); lua_pushinteger(L, vm::memLimit()); return 3; }
int y_budget(lua_State* L) { vm::budget((uint32_t)luaL_checkinteger(L, 1)); return 0; }
int y_version(lua_State* L) { lua_pushstring(L, INKY_VERSION); lua_pushstring(L, INKY_BUILD[0] ? INKY_BUILD : "local"); return 2; }
int y_get(lua_State* L) {
  std::string k = luaL_checkstring(L, 1); if (k == "api_token" || k == "wifi_pass") return luaL_error(L, "setting '%s' is private", k.c_str());
  auto all = settings::all(); auto it = all.find(k);
  if (it == all.end()) { lua_pushvalue(L, 2); return 1; }
  if (lua_isnumber(L, 2)) { char* e; double d = strtod(it->second.c_str(), &e);
    if (*e == 0 && !it->second.empty()) { if (d == (double)(lua_Integer)d) lua_pushinteger(L, (lua_Integer)d); else lua_pushnumber(L, d); return 1; } }
  if (lua_isboolean(L, 2)) { lua_pushboolean(L, it->second == "1" || it->second == "true"); return 1; }
  lua_pushstring(L, it->second.c_str()); return 1;
}
int y_set(lua_State* L) {
  std::string k = luaL_checkstring(L, 1); if (k == "api_token") return luaL_error(L, "setting '%s' is private", k.c_str());
  if (lua_isnoneornil(L, 2)) settings::remove(k);
  else if (lua_isboolean(L, 2)) settings::set(k, lua_toboolean(L, 2) ? "1" : "0");
  else settings::set(k, luaL_tolstring(L, 2, nullptr));
  return 0;
}
int y_idle(lua_State* L) { lua_pushinteger(L, rt::idleMs()); return 1; }
int y_stats(lua_State* L) {
  lua_createtable(L, 0, 10);
  lua_pushinteger(L, hal::millis() / 1000); lua_setfield(L, -2, "uptime");
  lua_pushinteger(L, hal::freeHeap()); lua_setfield(L, -2, "heap");
  lua_pushinteger(L, hal::freePsram()); lua_setfield(L, -2, "psram");
  lua_pushinteger(L, vm::errorCount()); lua_setfield(L, -2, "script_errors");
  lua_pushinteger(L, images::cachedBytes()); lua_setfield(L, -2, "image_cache");
  lua_pushinteger(L, g_canvasBytes); lua_setfield(L, -2, "canvas_bytes");
  lua_pushboolean(L, hal::sdMounted()); lua_setfield(L, -2, "sd");
  lua_pushboolean(L, vfs::factoryOnlyMode()); lua_setfield(L, -2, "factory_only");
  lua_pushstring(L, hal::resetReason()); lua_setfield(L, -2, "reset");
  lua_pushinteger(L, hal::persist().bootCount); lua_setfield(L, -2, "boots");
  return 1;
}
int y_api(lua_State* L) { lua_pushinteger(L, INKY_API); lua_pushstring(L, INKY_VARIANT); return 2; }
int pushJson(lua_State* L, const std::string& text) {
  lua_getglobal(L, "json"); lua_getfield(L, -1, "decode"); lua_remove(L, -2); lua_pushlstring(L, text.data(), text.size()); lua_call(L, 1, 1); return 1;
}
int y_update(lua_State* L) { return pushJson(L, upd::statusJson()); }   // sys.update() -> the update status (as GET /api/update)
int y_install(lua_State* L) {   // sys.install(zipPath [, keepOverrides]) -> ok, message. Reload (sys.reload) to start it.
  std::string p = pathArg(L, 1), at = vfs::locate(p), msg;
  if (at.empty()) { lua_pushboolean(L, 0); lua_pushstring(L, "no such file on the SD card"); return 2; }
  uint32_t t0 = hal::cpuMs(); bool ok = upd::install(at, OB(L, 2, false), &msg); vm::nativeTime(hal::cpuMs() - t0);
  lua_pushboolean(L, ok); lua_pushstring(L, msg.c_str()); return 2;
}
int y_flash(lua_State* L) {     // sys.flash(binPath [, sha256]) -> ok, error. On success inky restarts into it shortly.
  std::string p = pathArg(L, 1), at = vfs::locate(p), err;
  if (at.empty()) { lua_pushboolean(L, 0); lua_pushstring(L, "no such file on the SD card"); return 2; }
  uint32_t t0 = hal::cpuMs(); bool ok = upd::flashFile(at, luaL_optstring(L, 2, ""), false, &err); vm::nativeTime(hal::cpuMs() - t0);
  if (ok) rt::restartSoon("New firmware installed. It runs on trial: if it doesn't work, inky goes back to the old one by itself.");
  lua_pushboolean(L, ok); if (ok) lua_pushnil(L); else lua_pushstring(L, err.c_str()); return 2;
}
int y_rollback(lua_State* L) {  // sys.rollback("system" | "factory" | "firmware") -> ok, message
  std::string w = luaL_optstring(L, 1, "system"), msg;
  if (w == "firmware") { bool ok = hal::otaRollback(&msg); if (ok) rt::restartSoon("Going back to the previous firmware."); lua_pushboolean(L, ok); lua_pushstring(L, ok ? "restarting" : msg.c_str()); return 2; }
  if (w == "factory") { upd::useFactory(); msg = "using the firmware's own system"; } else upd::rollback(&msg);
  rt::requestReload(); lua_pushboolean(L, 1); lua_pushstring(L, msg.c_str()); return 2;
}
int y_fault(lua_State* L) { return luaL_error(L, "%s", luaL_optstring(L, 1, "deliberate fault (sys.fault)")); }

// ---------------------------------------------------------------- net
int n_status(lua_State* L) {
  lua_createtable(L, 0, 5);
  lua_pushboolean(L, rt::serverRunning()); lua_setfield(L, -2, "on");
  lua_pushstring(L, rt::serverAddress().c_str()); lua_setfield(L, -2, "ip");
  lua_pushstring(L, rt::pairingCode().c_str()); lua_setfield(L, -2, "code");
  lua_pushboolean(L, rt::apMode()); lua_setfield(L, -2, "ap");
  lua_pushstring(L, settings::get("wifi_ssid").c_str()); lua_setfield(L, -2, "ssid");
  lua_pushboolean(L, !settings::get("api_token").empty()); lua_setfield(L, -2, "paired");
  return 1;
}
int n_serve(lua_State* L) {
  bool on = lua_isnoneornil(L, 1) ? true : lua_toboolean(L, 1);
  uint32_t t0 = hal::cpuMs(); bool ok = true;
  if (on) ok = rt::serverStart(); else rt::serverStop();
  vm::nativeTime(hal::cpuMs() - t0); lua_pushboolean(L, ok); return 1;
}
int n_wifi(lua_State* L) { settings::set("wifi_ssid", luaL_checkstring(L, 1)); settings::set("wifi_pass", luaL_optstring(L, 2, "")); return 0; }
int n_get(lua_State* L) {   // net.get(url [, maxBytes]) -> body, status  (blocking; the device must be online)
  std::string url = luaL_checkstring(L, 1), out; size_t mx = (size_t)luaL_optinteger(L, 2, 512 * 1024);
  uint32_t t0 = hal::cpuMs(); int st = hal::httpGet(url, out, mx); vm::nativeTime(hal::cpuMs() - t0);
  if (st <= 0) { lua_pushnil(L); lua_pushinteger(L, st); return 2; }
  lua_pushlstring(L, out.data(), out.size()); lua_pushinteger(L, st); return 2;
}

// net.fetch(url, path [, sha256]) -> job id: downloads in the background into path (SD card). net.job(id) ->
// {state = "running"|"done"|"error", got, total, code, error, sha256}. A finished job is forgotten after it is read.
struct Fetch { std::mutex mu; std::string state = "running", error, sha; long got = 0, total = -1; int code = 0; };
std::map<int, std::shared_ptr<Fetch>> g_fetches; int g_fetchSeq = 0;
int n_fetch(lua_State* L) {
  std::string url = luaL_checkstring(L, 1), p = pathArg(L, 2), want = luaL_optstring(L, 3, "");
  if (!hal::sdMounted()) return luaL_error(L, "net.fetch: no SD card");
  int running = 0; for (auto& kv : g_fetches) { std::lock_guard<std::mutex> l(kv.second->mu); if (kv.second->state == "running") running++; }
  if (running >= 2) return luaL_error(L, "net.fetch: two downloads are already running");
  auto f = std::make_shared<Fetch>(); int id = ++g_fetchSeq; g_fetches[id] = f;
  std::string a = vfs::abs(p); vfsMkdirs(a.substr(0, a.rfind('/')));
  hal::prepareThread(16 * 1024, 0);
  std::thread([f, url, a, want] {
    int code = hal::httpDownload(url, a, [f](long got, long total) { std::lock_guard<std::mutex> l(f->mu); f->got = got; f->total = total; return true; });
    std::string err, sha;
    if (code == 200) { long n = 0; sha = sha256File(a, &n); if (!want.empty() && sha != want) { err = "checksum mismatch: the download is damaged"; remove(a.c_str()); } }
    else err = code > 0 ? "the server answered " + std::to_string(code) : "network error (" + std::to_string(code) + ")";
    std::lock_guard<std::mutex> l(f->mu); f->code = code; f->sha = sha; f->error = err; f->state = err.empty() ? "done" : "error";
  }).detach();
  lua_pushinteger(L, id); return 1;
}
int n_job(lua_State* L) {
  int id = (int)luaL_checkinteger(L, 1); auto it = g_fetches.find(id);
  if (it == g_fetches.end()) { lua_pushnil(L); return 1; }
  auto f = it->second; std::lock_guard<std::mutex> l(f->mu);
  lua_createtable(L, 0, 6);
  lua_pushstring(L, f->state.c_str()); lua_setfield(L, -2, "state"); lua_pushinteger(L, f->got); lua_setfield(L, -2, "got");
  lua_pushinteger(L, f->total); lua_setfield(L, -2, "total"); lua_pushinteger(L, f->code); lua_setfield(L, -2, "code");
  if (!f->error.empty()) { lua_pushstring(L, f->error.c_str()); lua_setfield(L, -2, "error"); }
  if (!f->sha.empty()) { lua_pushstring(L, f->sha.c_str()); lua_setfield(L, -2, "sha256"); }
  if (f->state != "running") g_fetches.erase(it);
  return 1;
}

// ---------------------------------------------------------------- book
struct BookUd { BookSource* b; };
BookSource* checkBook(lua_State* L) { BookUd* u = (BookUd*)luaL_checkudata(L, 1, BOOK_MT); if (!u->b) luaL_error(L, "book closed"); return u->b; }
int b_gc(lua_State* L) { BookUd* u = (BookUd*)luaL_checkudata(L, 1, BOOK_MT); delete u->b; u->b = nullptr; return 0; }
int b_open(lua_State* L) {
  std::string p = pathArg(L, 1);
  if (!vfs::onSd(p)) { lua_pushnil(L); lua_pushfstring(L, "book not on the SD card: %s", p.c_str()); return 2; }
  uint32_t t0 = hal::cpuMs(); auto b = openBook(vfs::abs(p)); vm::nativeTime(hal::cpuMs() - t0);
  if (!b || !b->error.empty()) { lua_pushnil(L); lua_pushstring(L, b ? b->error.c_str() : "cannot open"); return 2; }
  BookUd* u = (BookUd*)lua_newuserdatauv(L, sizeof(BookUd), 0); u->b = b.release(); luaL_setmetatable(L, BOOK_MT);
  return 1;
}
int b_title(lua_State* L) { lua_pushstring(L, checkBook(L)->title.c_str()); return 1; }
int b_chapters(lua_State* L) {
  BookSource* b = checkBook(L); lua_createtable(L, b->chapters(), 0);
  for (int i = 0; i < b->chapters(); i++) { lua_pushstring(L, b->chapterTitles[i].c_str()); lua_rawseti(L, -2, i + 1); }
  return 1;
}
int b_chapter(lua_State* L) {   // book:chapter(i) -> { {kind="p"|"h"|"rule", text=}, ... }
  BookSource* b = checkBook(L); int i = (int)luaL_checkinteger(L, 2);
  if (i < 1 || i > b->chapters()) return luaL_error(L, "chapter %d out of range (1..%d)", i, b->chapters());
  std::vector<Block> blocks; uint32_t t0 = hal::cpuMs(); b->load(i - 1, blocks); vm::nativeTime(hal::cpuMs() - t0);
  lua_createtable(L, (int)blocks.size(), 0);
  for (size_t k = 0; k < blocks.size(); k++) {
    lua_createtable(L, 0, 2);
    lua_pushstring(L, blocks[k].kind == Block::Heading ? "h" : blocks[k].kind == Block::Rule ? "rule" : "p"); lua_setfield(L, -2, "kind");
    lua_pushlstring(L, blocks[k].text.data(), blocks[k].text.size()); lua_setfield(L, -2, "text");
    lua_rawseti(L, -2, (lua_Integer)k + 1);
  }
  return 1;
}

void lib(lua_State* L, const char* name, const luaL_Reg* fns) { lua_newtable(L); luaL_setfuncs(L, fns, 0); lua_setglobal(L, name); }
}   // namespace

void apiRegister(lua_State* L) {
  g_target = nullptr; g_sinceFull = 0; g_missingFonts.clear();
  luaL_newmetatable(L, CANVAS_MT);
  static const luaL_Reg cm[] = {{"__gc", canvas_gc}, {"__close", canvas_gc}, {"__tostring", canvas_tostring}, {"size", canvas_size}, {"free", canvas_gc}, {nullptr, nullptr}};
  luaL_setfuncs(L, cm, 0); lua_pushvalue(L, -1); lua_setfield(L, -2, "__index"); lua_pop(L, 1);
  luaL_newmetatable(L, BOOK_MT);
  static const luaL_Reg bm[] = {{"__gc", b_gc}, {"title", b_title}, {"chapters", b_chapters}, {"chapter", b_chapter}, {"close", b_gc}, {nullptr, nullptr}};
  luaL_setfuncs(L, bm, 0); lua_pushvalue(L, -1); lua_setfield(L, -2, "__index"); lua_pop(L, 1);

  static const luaL_Reg gfx[] = {
    {"size", g_size}, {"clear", g_clear}, {"fill", g_fill}, {"rect", g_rect}, {"rrect", g_rrect}, {"line", g_line}, {"circle", g_circle},
    {"ellipse", g_ellipse}, {"poly", g_poly}, {"pixel", g_pixel}, {"get", g_get}, {"pattern", g_pattern}, {"invert", g_invert},
    {"dither", g_dither}, {"clip", g_clip}, {"text", g_text}, {"measure", g_measure}, {"wrap", g_wrap}, {"font", g_font},
    {"image", g_image}, {"imageinfo", g_imageinfo}, {"canvas", g_canvas}, {"target", g_settarget}, {"blit", g_blit}, {"save", g_save}, {nullptr, nullptr}};
  lib(L, "gfx", gfx);
  lua_getglobal(L, "gfx");
  lua_pushinteger(L, 0); lua_setfield(L, -2, "BLACK"); lua_pushinteger(L, 85); lua_setfield(L, -2, "DARK");
  lua_pushinteger(L, 170); lua_setfield(L, -2, "LIGHT"); lua_pushinteger(L, 255); lua_setfield(L, -2, "WHITE");
  lua_pushinteger(L, SCREEN_W); lua_setfield(L, -2, "W"); lua_pushinteger(L, SCREEN_H); lua_setfield(L, -2, "H");
  lua_pop(L, 1);
  static const luaL_Reg screen[] = {{"show", s_show}, {"stats", s_stats}, {nullptr, nullptr}};
  lib(L, "screen", screen);
  static const luaL_Reg fs[] = {{"read", f_read}, {"write", f_write}, {"append", f_append}, {"list", f_list}, {"exists", f_exists}, {"isdir", f_isdir},
    {"size", f_size}, {"remove", f_remove}, {"mkdir", f_mkdir}, {"rename", f_rename}, {"onsd", f_onsd}, {"sha256", f_sha256}, {"unzip", f_unzip}, {nullptr, nullptr}};
  lib(L, "fs", fs);
  static const luaL_Reg json[] = {{"decode", j_decode}, {"encode", j_encode}, {nullptr, nullptr}};
  lib(L, "json", json);
  static const luaL_Reg lg[] = {{"debug", l_debug}, {"info", l_info}, {"warn", l_warn}, {"error", l_error}, {"crumb", l_crumb},
    {"lines", l_lines}, {"counts", l_counts}, {"crash", l_crash}, {nullptr, nullptr}};
  lib(L, "log", lg);
  static const luaL_Reg sys[] = {{"millis", y_millis}, {"time", y_time}, {"date", y_date}, {"battery", y_battery}, {"light", y_light},
    {"sleep", y_sleep}, {"reload", y_reload}, {"restart", y_restart}, {"safemode", y_safemode}, {"mem", y_mem}, {"budget", y_budget},
    {"version", y_version}, {"get", y_get}, {"set", y_set}, {"idle", y_idle}, {"stats", y_stats}, {"fault", y_fault},
    {"api", y_api}, {"update", y_update}, {"install", y_install}, {"flash", y_flash}, {"rollback", y_rollback}, {nullptr, nullptr}};
  lib(L, "sys", sys);
  static const luaL_Reg net[] = {{"status", n_status}, {"serve", n_serve}, {"wifi", n_wifi}, {"get", n_get}, {"fetch", n_fetch}, {"job", n_job}, {nullptr, nullptr}};
  lib(L, "net", net);
  static const luaL_Reg book[] = {{"open", b_open}, {nullptr, nullptr}};
  lib(L, "book", book);
  // seed math.random from the clock so oracles differ between boots
  lua_getglobal(L, "math"); lua_getfield(L, -1, "randomseed"); lua_pushinteger(L, (lua_Integer)time(nullptr) ^ hal::millis()); lua_call(L, 1, 0); lua_pop(L, 1);
}
