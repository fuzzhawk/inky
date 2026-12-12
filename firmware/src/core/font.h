#pragma once
#include <stdint.h>
struct Glyph { uint16_t cp; uint32_t off; uint8_t w, h; int8_t dx, dy; uint8_t adv; };
struct Font {
  const uint8_t* bits; const Glyph* glyphs; uint16_t count;
  uint8_t ascent, descent, lineH;
  const Glyph* find(uint32_t cp) const {
    int lo = 0, hi = count - 1;               // glyphs are sorted by codepoint
    while (lo <= hi) { int m = (lo + hi) / 2; if (glyphs[m].cp == cp) return &glyphs[m];
      if (glyphs[m].cp < cp) lo = m + 1; else hi = m - 1; }
    return nullptr;
  }
};
extern const Font font_ui, font_ui_bold, font_body, font_title, font_small, font_body_lg;
