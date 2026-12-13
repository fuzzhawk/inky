#pragma once
// Runtime bitmap fonts (.ifnt, made by tools/mkfont.py). Loaded from the virtual file system: an SD copy
// overrides the factory copy built into the firmware.
#include <stdint.h>
#include <string>

struct Glyph { uint32_t cp, off; uint8_t w, h; int8_t dx, dy; uint8_t adv; };
struct Font {
  std::string name;
  const uint8_t* bits = nullptr; Glyph* glyphs = nullptr; uint16_t count = 0;
  uint8_t ascent = 0, descent = 0, lineH = 0;
  void* owned = nullptr;              // file buffer when loaded from SD
  const Glyph* find(uint32_t cp) const {
    int lo = 0, hi = count - 1;
    while (lo <= hi) { int m = (lo + hi) / 2; if (glyphs[m].cp == cp) return &glyphs[m];
      if (glyphs[m].cp < cp) lo = m + 1; else hi = m - 1; }
    return nullptr;
  }
};
namespace fonts {
// name: "ui", "body", ... (sys/fonts/<name>.ifnt) or a path ending in .ifnt. Cached; never freed.
const Font* get(const std::string& nameOrPath);
const Font& ui();                     // always available (factory)
const Font* parse(const uint8_t* data, size_t n, const std::string& name, void* owned);
}
uint32_t utf8Next(const char*& p);
void utf8Append(std::string& s, uint32_t cp);
