#pragma once
// 1-bit canvas. Bit set = black ink. Row-major, MSB first, stride = (w+7)/8.
// Method names loosely follow Canvas2D so ported games read familiarly.
#include <stdint.h>
#include <string>
#include <vector>
#include "font.h"

enum Color : uint8_t { WHITE = 0, BLACK = 1, INVERT = 2 };

class Canvas {
public:
  Canvas() {}
  Canvas(int w, int h) { resize(w, h); }
  ~Canvas();
  Canvas(const Canvas&) = delete; Canvas& operator=(const Canvas&) = delete;
  void resize(int w, int h);
  int width() const { return w_; } int height() const { return h_; } int stride() const { return stride_; }
  uint8_t* data() { return buf_; } const uint8_t* data() const { return buf_; }
  size_t bytes() const { return (size_t)stride_ * h_; }

  void clear(Color c = WHITE);
  void setPixel(int x, int y, Color c);
  bool getPixel(int x, int y) const;
  void fillRect(int x, int y, int w, int h, Color c = BLACK);
  void strokeRect(int x, int y, int w, int h, Color c = BLACK, int t = 1);
  void roundRect(int x, int y, int w, int h, int r, Color c = BLACK, bool fill = false);
  void hline(int x, int y, int w, Color c = BLACK) { fillRect(x, y, w, 1, c); }
  void vline(int x, int y, int h, Color c = BLACK) { fillRect(x, y, 1, h, c); }
  void line(int x0, int y0, int x1, int y1, Color c = BLACK, int t = 1);
  void circle(int cx, int cy, int r, Color c = BLACK, bool fill = false);
  // gray 0 (white) .. 16 (black) via 4x4 Bayer ordered dither
  void fillGray(int x, int y, int w, int h, int level);
  // 1-bit bitmap, MSB first, src stride = (bw+7)/8
  void drawBitmap(int x, int y, const uint8_t* bits, int bw, int bh, int srcStride = -1, Color c = BLACK, bool opaque = false);
  // copy rows [srcY, srcY+h) of src to dst row dstY (same width canvases); fast memcpy path
  void blitRows(const Canvas& src, int srcY, int dstY, int h);
  void blit(const Canvas& src, int dx, int dy);

  int fillText(const char* utf8, int x, int baselineY, const Font& f, Color c = BLACK); // returns advance
  int fillText(const std::string& s, int x, int y, const Font& f, Color c = BLACK) { return fillText(s.c_str(), x, y, f, c); }
  void textCentered(const char* s, int cx, int baselineY, const Font& f, Color c = BLACK);
  static int measureText(const char* utf8, const Font& f, int len = -1);
  // word-wrap into lines; returns line strings
  static std::vector<std::string> wrap(const std::string& text, const Font& f, int maxW, int maxLines = 0);
  // convenience: draw wrapped paragraph, return height used
  int textBox(const std::string& text, int x, int y, int w, const Font& f, int maxLines = 0, Color c = BLACK, int lineGap = 0);
private:
  int w_ = 0, h_ = 0, stride_ = 0; uint8_t* buf_ = nullptr;
};

uint32_t utf8Next(const char*& p);   // decode one codepoint, advance p
void utf8Append(std::string& s, uint32_t cp);
