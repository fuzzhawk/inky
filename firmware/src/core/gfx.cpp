#include "gfx.h"
#include "../hal/hal.h"
#include <string.h>
#include <stdlib.h>
#include <math.h>

Canvas::~Canvas() { hal::bigFree(buf_); }
void Canvas::resize(int w, int h) {
  if (w == w_ && h == h_ && buf_) return;
  hal::bigFree(buf_);
  w_ = w; h_ = h; stride_ = (w + 7) / 8;
  buf_ = (uint8_t*)hal::bigAlloc((size_t)stride_ * h);
  clear();
}
void Canvas::clear(Color c) { if (buf_) memset(buf_, c == BLACK ? 0xFF : 0x00, bytes()); }

void Canvas::setPixel(int x, int y, Color c) {
  if ((unsigned)x >= (unsigned)w_ || (unsigned)y >= (unsigned)h_) return;
  uint8_t& b = buf_[y * stride_ + (x >> 3)]; uint8_t m = 0x80 >> (x & 7);
  if (c == BLACK) b |= m; else if (c == WHITE) b &= ~m; else b ^= m;
}
bool Canvas::getPixel(int x, int y) const {
  if ((unsigned)x >= (unsigned)w_ || (unsigned)y >= (unsigned)h_) return false;
  return buf_[y * stride_ + (x >> 3)] & (0x80 >> (x & 7));
}
void Canvas::fillRect(int x, int y, int w, int h, Color c) {
  if (x < 0) { w += x; x = 0; } if (y < 0) { h += y; y = 0; }
  if (x + w > w_) w = w_ - x; if (y + h > h_) h = h_ - y;
  if (w <= 0 || h <= 0) return;
  int x1 = x + w;  // exclusive
  int b0 = x >> 3, b1 = (x1 - 1) >> 3;
  uint8_t m0 = 0xFF >> (x & 7), m1 = 0xFF << (7 - ((x1 - 1) & 7));
  for (int yy = y; yy < y + h; yy++) {
    uint8_t* row = buf_ + yy * stride_;
    auto ap = [&](int bi, uint8_t m) { if (c == BLACK) row[bi] |= m; else if (c == WHITE) row[bi] &= ~m; else row[bi] ^= m; };
    if (b0 == b1) { ap(b0, m0 & m1); continue; }
    ap(b0, m0);
    for (int bi = b0 + 1; bi < b1; bi++) ap(bi, 0xFF);
    ap(b1, m1);
  }
}
void Canvas::strokeRect(int x, int y, int w, int h, Color c, int t) {
  fillRect(x, y, w, t, c); fillRect(x, y + h - t, w, t, c);
  fillRect(x, y + t, t, h - 2 * t, c); fillRect(x + w - t, y + t, t, h - 2 * t, c);
}
void Canvas::roundRect(int x, int y, int w, int h, int r, Color c, bool fill) {
  if (fill) {
    fillRect(x, y + r, w, h - 2 * r, c);
    for (int i = 0; i < r; i++) {
      int dy = r - i; int dx = r - (int)(sqrtf((float)(r * r - dy * dy)) + 0.5f);
      fillRect(x + dx, y + i, w - 2 * dx, 1, c); fillRect(x + dx, y + h - 1 - i, w - 2 * dx, 1, c);
    }
    return;
  }
  hline(x + r, y, w - 2 * r, c); hline(x + r, y + h - 1, w - 2 * r, c);
  vline(x, y + r, h - 2 * r, c); vline(x + w - 1, y + r, h - 2 * r, c);
  for (int i = 0; i <= r; i++) {
    int dy = r - i; int dx = r - (int)(sqrtf((float)(r * r - dy * dy)) + 0.5f);
    int ndx = i < r ? r - (int)(sqrtf((float)(r * r - (dy - 1) * (dy - 1))) + 0.5f) : dx;
    for (int xx = ndx; xx <= dx; xx++) {
      setPixel(x + xx, y + i, c); setPixel(x + w - 1 - xx, y + i, c);
      setPixel(x + xx, y + h - 1 - i, c); setPixel(x + w - 1 - xx, y + h - 1 - i, c);
    }
  }
}
void Canvas::line(int x0, int y0, int x1, int y1, Color c, int t) {
  int dx = abs(x1 - x0), sx = x0 < x1 ? 1 : -1, dy = -abs(y1 - y0), sy = y0 < y1 ? 1 : -1, err = dx + dy;
  for (;;) {
    if (t <= 1) setPixel(x0, y0, c); else fillRect(x0 - t / 2, y0 - t / 2, t, t, c);
    if (x0 == x1 && y0 == y1) break;
    int e2 = 2 * err; if (e2 >= dy) { err += dy; x0 += sx; } if (e2 <= dx) { err += dx; y0 += sy; }
  }
}
void Canvas::circle(int cx, int cy, int r, Color c, bool fill) {
  int x = r, y = 0, err = 1 - r;
  while (x >= y) {
    if (fill) { hline(cx - x, cy + y, 2 * x + 1, c); if (y) hline(cx - x, cy - y, 2 * x + 1, c);
      if (x != y) { hline(cx - y, cy + x, 2 * y + 1, c); hline(cx - y, cy - x, 2 * y + 1, c); } }
    else { setPixel(cx + x, cy + y, c); setPixel(cx - x, cy + y, c); setPixel(cx + x, cy - y, c); setPixel(cx - x, cy - y, c);
      setPixel(cx + y, cy + x, c); setPixel(cx - y, cy + x, c); setPixel(cx + y, cy - x, c); setPixel(cx - y, cy - x, c); }
    y++; if (err < 0) err += 2 * y + 1; else { x--; err += 2 * (y - x) + 1; }
  }
}
static const uint8_t BAYER4[4][4] = {{0, 8, 2, 10}, {12, 4, 14, 6}, {3, 11, 1, 9}, {15, 7, 13, 5}};
void Canvas::fillGray(int x, int y, int w, int h, int level) {
  for (int yy = y; yy < y + h; yy++) for (int xx = x; xx < x + w; xx++)
    setPixel(xx, yy, BAYER4[yy & 3][xx & 3] < level ? BLACK : WHITE);
}
void Canvas::drawBitmap(int x, int y, const uint8_t* bits, int bw, int bh, int srcStride, Color c, bool opaque) {
  if (srcStride < 0) srcStride = (bw + 7) / 8;
  for (int j = 0; j < bh; j++) {
    int yy = y + j; if ((unsigned)yy >= (unsigned)h_) continue;
    const uint8_t* row = bits + j * srcStride;
    for (int i = 0; i < bw; i++) {
      bool on = row[i >> 3] & (0x80 >> (i & 7));
      if (on) setPixel(x + i, yy, c); else if (opaque) setPixel(x + i, yy, c == BLACK ? WHITE : BLACK);
    }
  }
}
void Canvas::blitRows(const Canvas& src, int srcY, int dstY, int h) {
  for (int j = 0; j < h; j++) {
    int sy = srcY + j, dy = dstY + j;
    if ((unsigned)dy >= (unsigned)h_) continue;
    uint8_t* d = buf_ + dy * stride_;
    if ((unsigned)sy >= (unsigned)src.h_) { memset(d, 0, stride_); continue; }
    memcpy(d, src.buf_ + sy * src.stride_, stride_ < src.stride_ ? stride_ : src.stride_);
  }
}
void Canvas::blit(const Canvas& src, int dx, int dy) {
  if ((dx & 7) == 0) {
    for (int j = 0; j < src.h_; j++) {
      int yy = dy + j; if ((unsigned)yy >= (unsigned)h_) continue;
      int bx = dx >> 3, n = src.stride_;
      int s0 = bx < 0 ? -bx : 0; if (bx + n > stride_) n = stride_ - bx;
      if (n - s0 > 0) memcpy(buf_ + yy * stride_ + bx + s0, src.buf_ + j * src.stride_ + s0, n - s0);
    }
  } else drawBitmap(dx, dy, src.buf_, src.w_, src.h_, src.stride_, BLACK, true);
}

uint32_t utf8Next(const char*& p) {
  uint8_t c = (uint8_t)*p; if (!c) return 0; p++;
  if (c < 0x80) return c;
  int n = c >= 0xF0 ? 3 : c >= 0xE0 ? 2 : c >= 0xC0 ? 1 : 0;
  uint32_t cp = c & (0x3F >> n);
  for (int i = 0; i < n; i++) { if ((*p & 0xC0) != 0x80) return 0xFFFD; cp = (cp << 6) | (*p++ & 0x3F); }
  return cp;
}
void utf8Append(std::string& s, uint32_t cp) {
  if (cp < 0x80) s += (char)cp;
  else if (cp < 0x800) { s += (char)(0xC0 | (cp >> 6)); s += (char)(0x80 | (cp & 0x3F)); }
  else if (cp < 0x10000) { s += (char)(0xE0 | (cp >> 12)); s += (char)(0x80 | ((cp >> 6) & 0x3F)); s += (char)(0x80 | (cp & 0x3F)); }
  else { s += (char)(0xF0 | (cp >> 18)); s += (char)(0x80 | ((cp >> 12) & 0x3F)); s += (char)(0x80 | ((cp >> 6) & 0x3F)); s += (char)(0x80 | (cp & 0x3F)); }
}
static const Glyph* glyphFor(const Font& f, uint32_t cp) {
  const Glyph* g = f.find(cp);
  if (!g) g = f.find(cp == 0x2032 ? '\'' : '?');
  return g;
}
int Canvas::fillText(const char* s, int x, int y, const Font& f, Color c) {
  int x0 = x;
  while (*s) {
    uint32_t cp = utf8Next(s); if (!cp) break;
    const Glyph* g = glyphFor(f, cp); if (!g) continue;
    if (g->w) drawBitmap(x + g->dx, y + g->dy, f.bits + g->off, g->w, g->h, -1, c);
    x += g->adv;
  }
  return x - x0;
}
void Canvas::textCentered(const char* s, int cx, int y, const Font& f, Color c) { fillText(s, cx - measureText(s, f) / 2, y, f, c); }
int Canvas::measureText(const char* s, const Font& f, int len) {
  int w = 0; const char* end = len < 0 ? nullptr : s + len;
  while (*s && (!end || s < end)) { uint32_t cp = utf8Next(s); const Glyph* g = glyphFor(f, cp); if (g) w += g->adv; }
  return w;
}
std::vector<std::string> Canvas::wrap(const std::string& text, const Font& f, int maxW, int maxLines) {
  std::vector<std::string> lines; std::string cur; int curW = 0;
  int spaceW = measureText(" ", f);
  size_t i = 0, n = text.size();
  auto flush = [&]() { lines.push_back(cur); cur.clear(); curW = 0; };
  while (i < n) {
    if (text[i] == '\n') { flush(); i++; continue; }
    if (text[i] == ' ') { i++; continue; }
    size_t j = i; while (j < n && text[j] != ' ' && text[j] != '\n') j++;
    std::string word = text.substr(i, j - i); int ww = measureText(word.c_str(), f);
    if (!cur.empty() && curW + spaceW + ww > maxW) flush();
    while (ww > maxW && word.size() > 1) {         // hard-break very long words
      size_t k = word.size() - 1; while (k > 1 && measureText(word.c_str(), f, k) > maxW - curW) k--;
      while (k > 1 && ((uint8_t)word[k] & 0xC0) == 0x80) k--;
      cur += word.substr(0, k); flush(); word = word.substr(k); ww = measureText(word.c_str(), f);
    }
    if (!cur.empty()) { cur += ' '; curW += spaceW; }
    cur += word; curW += ww; i = j;
    if (maxLines && (int)lines.size() >= maxLines) break;
  }
  if (!cur.empty()) flush();
  if (maxLines && (int)lines.size() > maxLines) {
    lines.resize(maxLines);
    std::string& l = lines.back();
    while (!l.empty() && measureText((l + "\xE2\x80\xA6").c_str(), f) > maxW) { l.pop_back(); while (!l.empty() && ((uint8_t)l.back() & 0xC0) == 0x80) l.pop_back(); if (!l.empty() && ((uint8_t)l.back() & 0xC0) == 0xC0) l.pop_back(); }
    l += "\xE2\x80\xA6";
  }
  return lines;
}
int Canvas::textBox(const std::string& text, int x, int y, int w, const Font& f, int maxLines, Color c, int gap) {
  auto lines = wrap(text, f, w, maxLines); int lh = f.lineH + gap;
  for (size_t i = 0; i < lines.size(); i++) fillText(lines[i], x, y + f.ascent + (int)i * lh, f, c);
  return (int)lines.size() * lh;
}
