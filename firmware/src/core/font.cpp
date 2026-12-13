#include "font.h"
#include "vfs.h"
#include "log.h"
#include "../hal/hal.h"
#include <string.h>
#include <map>
#include <mutex>

namespace fonts {
static std::map<std::string, const Font*> g_cache;
static std::recursive_mutex g_mu;

const Font* parse(const uint8_t* d, size_t n, const std::string& name, void* owned) {
  if (n < 12 || memcmp(d, "IFN1", 4) != 0) return nullptr;
  uint16_t count = d[8] | d[9] << 8; size_t gt = 12, bits = gt + (size_t)count * 16;
  if (bits > n) return nullptr;
  Font* f = new Font(); f->name = name; f->ascent = d[4]; f->descent = d[5]; f->lineH = d[6]; f->count = count;
  f->glyphs = (Glyph*)hal::bigAlloc(sizeof(Glyph) * (count ? count : 1));
  for (uint16_t i = 0; i < count; i++) {
    const uint8_t* g = d + gt + i * 16; Glyph& o = f->glyphs[i];
    o.cp = g[0] | g[1] << 8 | g[2] << 16 | (uint32_t)g[3] << 24; o.off = g[4] | g[5] << 8 | g[6] << 16 | (uint32_t)g[7] << 24;
    o.w = g[8]; o.h = g[9]; o.dx = (int8_t)g[10]; o.dy = (int8_t)g[11]; o.adv = g[12];
  }
  f->bits = d + bits; f->owned = owned; return f;
}
const Font* get(const std::string& key) {
  std::lock_guard<std::recursive_mutex> l(g_mu);
  auto it = g_cache.find(key); if (it != g_cache.end()) return it->second;
  std::string path = key.size() > 5 && key.compare(key.size() - 5, 5, ".ifnt") == 0 ? key : "sys/fonts/" + key + ".ifnt";
  const Font* f = nullptr;
  if (vfs::onSd(path)) {
    std::string data;
    if (vfs::read(path, data, 2u << 20)) {
      uint8_t* buf = (uint8_t*)hal::bigAlloc(data.size()); memcpy(buf, data.data(), data.size());
      f = parse(buf, data.size(), key, buf); if (!f) hal::bigFree(buf);
    }
  }
  if (!f) { size_t n; const uint8_t* p = vfs::factoryFile(path, &n); if (p) f = parse(p, n, key, nullptr); }
  if (!f) { LOGW("font", "font not found: %s", key.c_str()); return nullptr; }
  g_cache[key] = f; return f;
}
const Font& ui() {
  static const Font* f = nullptr;
  if (!f) { size_t n; const uint8_t* p = vfs::factoryFile("sys/fonts/ui.ifnt", &n); f = p ? parse(p, n, "ui", nullptr) : nullptr; }
  static Font empty; return f ? *f : empty;
}
}
