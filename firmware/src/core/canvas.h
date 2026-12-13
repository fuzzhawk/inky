#pragma once
// 8-bit grayscale canvas: 0 = black, 255 = white. The screen canvas is SCREEN_W x SCREEN_H; scripts can make
// off-screen canvases too. On a 1-bit refresh pure black/white is exact and gray is dithered; a Gray refresh
// quantises to the panel's 4 levels.
#include <stdint.h>
#include <string>
#include <vector>
#include "font.h"

namespace ink { constexpr uint8_t BLACK = 0, DARK = 85, LIGHT = 170, WHITE = 255; }

struct TextStyle {
  const Font* font = nullptr; uint8_t color = 0; int align = 0;   // 0 left, 1 center, 2 right
  int width = 0;            // wrap width (0 = no wrap)
  int lineGap = 0;          // extra pixels between lines
  int maxLines = 0;         // 0 = unlimited; overflow ends with an ellipsis
  int bold = 0;             // fake bold: draw twice, 1 px apart
  int underline = 0;
};

class Canvas {
public:
  Canvas() {}
  Canvas(int w, int h) { resize(w, h); }
  ~Canvas();
  Canvas(const Canvas&) = delete; Canvas& operator=(const Canvas&) = delete;
  bool resize(int w, int h);
  int width() const { return w_; } int height() const { return h_; }
  uint8_t* data() { return buf_; } const uint8_t* data() const { return buf_; }
  size_t bytes() const { return (size_t)w_ * h_; }

  void clip(int x, int y, int w, int h); void noClip();
  void clear(uint8_t c = ink::WHITE);
  void pixel(int x, int y, uint8_t c) { if (x >= cx0_ && y >= cy0_ && x < cx1_ && y < cy1_) buf_[y * w_ + x] = c; }
  uint8_t get(int x, int y) const { return (x >= 0 && y >= 0 && x < w_ && y < h_) ? buf_[y * w_ + x] : 255; }
  void fill(int x, int y, int w, int h, uint8_t c);
  void rect(int x, int y, int w, int h, uint8_t c, int t = 1);
  void roundRect(int x, int y, int w, int h, int r, uint8_t c, bool filled, int t = 1);
  void line(int x0, int y0, int x1, int y1, uint8_t c, int t = 1);
  void circle(int cx, int cy, int r, uint8_t c, bool filled, int t = 1);
  void ellipse(int cx, int cy, int rx, int ry, uint8_t c, bool filled);
  void polygon(const std::vector<int>& xy, uint8_t c, bool filled, int t = 1);
  // ordered-dither pattern fill: level 0 (white) .. 16 (black); mono-exact (no gray pixels)
  void pattern(int x, int y, int w, int h, int level, int style = 0);   // style 0 bayer, 1 hatch, 2 crosshatch, 3 dots
  void invert(int x, int y, int w, int h);
  void dither(int x, int y, int w, int h);   // Floyd-Steinberg to pure black/white in place
  // blit a canvas (or a region of it); key: skip source pixels of this value (-1 = opaque)
  void blit(const Canvas& src, int dx, int dy, int sx = 0, int sy = 0, int sw = -1, int sh = -1, int key = -1);
  void blitScaled(const Canvas& src, int dx, int dy, int dw, int dh, int key = -1);
  // packed image: bpp 1 (1 = black) or 2 (0 = black .. 3 = white) or 8, rows padded to bytes
  void drawPacked(const uint8_t* bits, int bpp, int w, int h, int dx, int dy, int dw, int dh, bool invert, int key);

  // text
  int glyphs(const char* utf8, int x, int baseline, const Font& f, uint8_t c, int len = -1);   // one line, returns advance
  static int measure(const char* utf8, const Font& f, int len = -1);
  static std::vector<std::string> wrap(const std::string& text, const Font& f, int maxW);
  // draws (top-left at x,y), returns {width, height} used
  std::pair<int, int> text(const std::string& s, int x, int y, const TextStyle& st);
  static std::pair<int, int> measureBox(const std::string& s, const TextStyle& st);
private:
  int w_ = 0, h_ = 0; uint8_t* buf_ = nullptr;
  int cx0_ = 0, cy0_ = 0, cx1_ = 0, cy1_ = 0;
  void hspan(int x0, int x1, int y, uint8_t c);
};
