#include "image.h"
#include "vfs.h"
#include "log.h"
#include "../hal/hal.h"
#include <string.h>
#include <list>
#include <mutex>

Image::~Image() { hal::bigFree(data); }

namespace images {
namespace {
std::list<std::shared_ptr<Image>> g_lru; size_t g_bytes = 0, g_budget = 3u << 20; std::mutex g_mu;
void trim() {
  while (g_bytes > g_budget && !g_lru.empty()) { g_bytes -= g_lru.back()->bytes; g_lru.pop_back(); }
}
}
void setBudget(size_t b) { std::lock_guard<std::mutex> l(g_mu); g_budget = b; trim(); }
size_t cachedBytes() { return g_bytes; }
void clear() { std::lock_guard<std::mutex> l(g_mu); g_lru.clear(); g_bytes = 0; }

std::shared_ptr<Image> load(const std::string& path, std::string* err) {
  {
    std::lock_guard<std::mutex> l(g_mu);
    for (auto it = g_lru.begin(); it != g_lru.end(); ++it)
      if ((*it)->path == path) { auto im = *it; g_lru.erase(it); g_lru.push_front(im); return im; }
  }
  std::string d;
  if (!vfs::read(path, d, 8u << 20)) { if (err) *err = "image not found: " + path; return nullptr; }
  if (d.size() < 12 || memcmp(d.data(), "IMG1", 4) != 0) { if (err) *err = "not an inky image (.ib): " + path; return nullptr; }
  const uint8_t* p = (const uint8_t*)d.data();
  auto im = std::make_shared<Image>(); im->path = path;
  im->w = p[4] | p[5] << 8; im->h = p[6] | p[7] << 8; im->bpp = p[8];
  if (im->bpp != 1 && im->bpp != 2 && im->bpp != 8) { if (err) *err = "unsupported bit depth in " + path; return nullptr; }
  size_t stride = im->bpp == 8 ? im->w : im->bpp == 2 ? (im->w + 3) / 4 : (im->w + 7) / 8;
  size_t need = stride * im->h;
  if (!im->w || !im->h || d.size() < 12 + need) { if (err) *err = "truncated image: " + path; return nullptr; }
  im->data = (uint8_t*)hal::bigAlloc(need); if (!im->data) { if (err) *err = "out of memory loading " + path; return nullptr; }
  memcpy(im->data, p + 12, need); im->bytes = need;
  std::lock_guard<std::mutex> l(g_mu); g_lru.push_front(im); g_bytes += need; trim();
  return im;
}
}
