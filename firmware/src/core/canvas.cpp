#include "canvas.h"
#include "../hal/hal.h"
#include <string.h>
#include <stdlib.h>
#include <math.h>
#include <algorithm>

static const uint8_t BAYER4[4][4] = {{0, 8, 2, 10}, {12, 4, 14, 6}, {3, 11, 1, 9}, {15, 7, 13, 5}};

Canvas::~Canvas() { hal::bigFree(buf_); }
bool Canvas::resize(int w, int h) {
  hal::bigFree(buf_); buf_ = nullptr; w_ = h_ = 0;
  if (w <= 0 || h <= 0 || (size_t)w * h > 4u << 20) return false;
  buf_ = (uint8_t*)hal::bigAlloc((size_t)w * h); if (!buf_) return false;
  w_ = w; h_ = h; memset(buf_, 255, (size_t)w * h); noClip(); return true;
}
void Canvas::clip(int x, int y, int w, int h) {
  cx0_ = std::max(0, x); cy0_ = std::max(0, y); cx1_ = std::min(w_, x + w); cy1_ = std::min(h_, y + h);
  if (cx1_ < cx0_) cx1_ = cx0_; if (cy1_ < cy0_) cy1_ = cy0_;
}
void Canvas::noClip() { cx0_ = cy0_ = 0; cx1_ = w_; cy1_ = h_; }
void Canvas::clear(uint8_t c) { if (buf_) memset(buf_, c, bytes()); }
void Canvas::hspan(int x0, int x1, int y, uint8_t c) {
  if (y < cy0_ || y >= cy1_) return; if (x0 > x1) std::swap(x0, x1);
  x0 = std::max(x0, cx0_); x1 = std::min(x1, cx1_ - 1); if (x0 > x1) return;
  memset(buf_ + y * w_ + x0, c, x1 - x0 + 1);
}
void Canvas::fill(int x, int y, int w, int h, uint8_t c) { for (int j = 0; j < h; j++) hspan(x, x + w - 1, y + j, c); }
void Canvas::rect(int x, int y, int w, int h, uint8_t c, int t) {
  if (t * 2 >= w || t * 2 >= h) { fill(x, y, w, h, c); return; }
  fill(x, y, w, t, c); fill(x, y + h - t, w, t, c); fill(x, y + t, t, h - 2 * t, c); fill(x + w - t, y + t, t, h - 2 * t, c);
}
void Canvas::roundRect(int x, int y, int w, int h, int r, uint8_t c, bool filled, int t) {
  r = std::min(r, std::min(w, h) / 2); if (r <= 0) { filled ? fill(x, y, w, h, c) : rect(x, y, w, h, c, t); return; }
  for (int j = 0; j < h; j++) {
    int dy = j < r ? r - j - 1 : (j >= h - r ? j - (h - r) : -1);
    int inset = dy < 0 ? 0 : r - (int)floorf(sqrtf((float)r * r - (dy + 0.5f) * (dy + 0.5f)) + 0.5f);
    if (filled) { hspan(x + inset, x + w - 1 - inset, y + j, c); continue; }
    int ri = r - t; int dyi = dy; int insetIn;
    if (j < t || j >= h - t) { hspan(x + inset, x + w - 1 - inset, y + j, c); continue; }
    if (dy < 0 || ri <= 0) insetIn = t; else {
      int yy = dyi - t; insetIn = (yy < 0 || yy >= ri) ? t + (yy >= ri ? ri : 0) : t + ri - (int)floorf(sqrtf((float)ri * ri - (yy + 0.5f) * (yy + 0.5f)) + 0.5f);
      if (yy < 0) insetIn = inset + t;
    }
    insetIn = std::max(insetIn, inset + t);
    hspan(x + inset, x + insetIn - 1, y + j, c); hspan(x + w - insetIn, x + w - 1 - inset, y + j, c);
  }
}
void Canvas::line(int x0, int y0, int x1, int y1, uint8_t c, int t) {
  int dx = abs(x1 - x0), sx = x0 < x1 ? 1 : -1, dy = -abs(y1 - y0), sy = y0 < y1 ? 1 : -1, err = dx + dy;
  int o = (t - 1) / 2;
  while (true) {
    if (t <= 1) pixel(x0, y0, c); else fill(x0 - o, y0 - o, t, t, c);
    if (x0 == x1 && y0 == y1) break;
    int e2 = 2 * err; if (e2 >= dy) { err += dy; x0 += sx; } if (e2 <= dx) { err += dx; y0 += sy; }
  }
}
void Canvas::circle(int cx, int cy, int r, uint8_t c, bool filled, int t) {
  if (r <= 0) { pixel(cx, cy, c); return; }
  for (int dy = -r; dy <= r; dy++) {
    int w = (int)floorf(sqrtf((float)r * r - dy * dy) + 0.5f);
    if (filled) { hspan(cx - w, cx + w, cy + dy, c); continue; }
    int ri = r - t; int wi = (ri > 0 && abs(dy) < ri) ? (int)floorf(sqrtf((float)ri * ri - dy * dy) + 0.5f) : -1;
    if (wi < 0) hspan(cx - w, cx + w, cy + dy, c);
    else { hspan(cx - w, cx - wi - 1, cy + dy, c); hspan(cx + wi + 1, cx + w, cy + dy, c); }
  }
}
void Canvas::ellipse(int cx, int cy, int rx, int ry, uint8_t c, bool filled) {
  if (rx <= 0 || ry <= 0) return;
  int px = -1;
  for (int dy = -ry; dy <= ry; dy++) {
    float f = 1.f - (float)dy * dy / ((float)ry * ry); int w = (int)floorf(rx * sqrtf(std::max(0.f, f)) + 0.5f);
    if (filled) hspan(cx - w, cx + w, cy + dy, c);
    else { int a = px < 0 ? w : std::min(w, px); hspan(cx - w, cx - a, cy + dy, c); hspan(cx + a, cx + w, cy + dy, c);
      pixel(cx - w, cy + dy, c); pixel(cx + w, cy + dy, c); }
    px = w;
  }
}
void Canvas::polygon(const std::vector<int>& xy, uint8_t c, bool filled, int t) {
  size_t n = xy.size() / 2; if (n < 2) return;
  if (!filled) { for (size_t i = 0; i < n; i++) { size_t j = (i + 1) % n; line(xy[i * 2], xy[i * 2 + 1], xy[j * 2], xy[j * 2 + 1], c, t); } return; }
  int miny = 1 << 30, maxy = -(1 << 30);
  for (size_t i = 0; i < n; i++) { miny = std::min(miny, xy[i * 2 + 1]); maxy = std::max(maxy, xy[i * 2 + 1]); }
  std::vector<float> xs;
  for (int y = std::max(miny, cy0_); y <= std::min(maxy, cy1_ - 1); y++) {
    xs.clear(); float fy = y + 0.5f;
    for (size_t i = 0; i < n; i++) {
      size_t j = (i + 1) % n; float y0 = xy[i * 2 + 1], y1 = xy[j * 2 + 1];
      if ((fy >= y0 && fy < y1) || (fy >= y1 && fy < y0)) xs.push_back(xy[i * 2] + (fy - y0) / (y1 - y0) * (xy[j * 2] - xy[i * 2]));
    }
    std::sort(xs.begin(), xs.end());
    for (size_t k = 0; k + 1 < xs.size(); k += 2) hspan((int)ceilf(xs[k] - 0.5f), (int)floorf(xs[k + 1] - 0.5f), y, c);
  }
}
void Canvas::pattern(int x, int y, int w, int h, int level, int style) {
  level = std::max(0, std::min(16, level));
  for (int j = std::max(y, cy0_); j < std::min(y + h, cy1_); j++)
    for (int i = std::max(x, cx0_); i < std::min(x + w, cx1_); i++) {
      bool ink;
      if (style == 1) ink = ((i + j) % 8) < level / 2;                                  // diagonal hatch
      else if (style == 2) ink = ((i + j) % 8) < level / 4 || ((i - j + 800) % 8) < level / 4;   // crosshatch
      else if (style == 3) { int s = 6; int dx = i % s - s / 2, dy = j % s - s / 2; ink = dx * dx + dy * dy < level * 9 / 16; }
      else ink = BAYER4[j & 3][i & 3] < level;
      if (ink) buf_[j * w_ + i] = 0;
    }
}
void Canvas::invert(int x, int y, int w, int h) {
  for (int j = std::max(y, cy0_); j < std::min(y + h, cy1_); j++)
    for (int i = std::max(x, cx0_); i < std::min(x + w, cx1_); i++) buf_[j * w_ + i] = 255 - buf_[j * w_ + i];
}
void Canvas::dither(int x, int y, int w, int h) {
  int x0 = std::max(x, 0), y0 = std::max(y, 0), x1 = std::min(x + w, w_), y1 = std::min(y + h, h_); if (x1 <= x0) return;
  std::vector<int16_t> err((x1 - x0 + 2) * 2, 0);
  for (int j = y0; j < y1; j++) {
    int16_t* cur = &err[((j & 1) ? 0 : 1) * (x1 - x0 + 2)]; int16_t* nxt = &err[((j & 1) ? 1 : 0) * (x1 - x0 + 2)];
    memset(nxt, 0, (x1 - x0 + 2) * sizeof(int16_t));
    for (int i = x0; i < x1; i++) {
      int k = i - x0 + 1; int v = buf_[j * w_ + i] + cur[k] / 16; int o = v < 128 ? 0 : 255; int e = v - o;
      buf_[j * w_ + i] = o; cur[k + 1] += e * 7; nxt[k - 1] += e * 3; nxt[k] += e * 5; nxt[k + 1] += e;
    }
  }
}
void Canvas::blit(const Canvas& s, int dx, int dy, int sx, int sy, int sw, int sh, int key) {
  if (sw < 0) sw = s.w_; if (sh < 0) sh = s.h_;
  for (int j = 0; j < sh; j++) {
    int ty = dy + j, fy = sy + j; if (ty < cy0_ || ty >= cy1_ || fy < 0 || fy >= s.h_) continue;
    for (int i = 0; i < sw; i++) {
      int tx = dx + i, fx = sx + i; if (tx < cx0_ || tx >= cx1_ || fx < 0 || fx >= s.w_) continue;
      uint8_t v = s.buf_[fy * s.w_ + fx]; if (key >= 0 && v == key) continue; buf_[ty * w_ + tx] = v;
    }
  }
}
void Canvas::blitScaled(const Canvas& s, int dx, int dy, int dw, int dh, int key) {
  if (dw <= 0 || dh <= 0 || !s.w_) return;
  for (int j = std::max(0, cy0_ - dy); j < dh && dy + j < cy1_; j++) {
    int fy = j * s.h_ / dh;
    for (int i = std::max(0, cx0_ - dx); i < dw && dx + i < cx1_; i++) {
      uint8_t v = s.buf_[fy * s.w_ + i * s.w_ / dw]; if (key >= 0 && v == key) continue; buf_[(dy + j) * w_ + dx + i] = v;
    }
  }
}
void Canvas::drawPacked(const uint8_t* bits, int bpp, int w, int h, int dx, int dy, int dw, int dh, bool inv, int key) {
  if (dw <= 0) dw = w; if (dh <= 0) dh = h;
  int stride = bpp == 8 ? w : bpp == 2 ? (w + 3) / 4 : (w + 7) / 8;
  static const uint8_t L2[4] = {0, 85, 170, 255};
  auto px = [&](int fx, int fy) -> int {
    const uint8_t* row = bits + (size_t)fy * stride;
    if (bpp == 1) return (row[fx >> 3] & (0x80 >> (fx & 7))) ? 0 : 255;
    if (bpp == 2) return L2[(row[fx >> 2] >> (6 - 2 * (fx & 3))) & 3];
    return row[fx];
  };
  // shrinking: average the source box under each target pixel (a dithered picture shrunk by picking
  // pixels turns to noise; averaged it becomes gray, which the panel dither then renders cleanly)
  bool shrink = dw < w || dh < h;
  for (int j = std::max(0, cy0_ - dy); j < dh && dy + j < cy1_; j++) {
    int fy0 = (int)((int64_t)j * h / dh), fy1 = std::max(fy0 + 1, (int)((int64_t)(j + 1) * h / dh));
    for (int i = std::max(0, cx0_ - dx); i < dw && dx + i < cx1_; i++) {
      int fx0 = (int)((int64_t)i * w / dw); int v;
      if (shrink) {
        int fx1 = std::max(fx0 + 1, (int)((int64_t)(i + 1) * w / dw)), sum = 0, n = 0;
        for (int yy = fy0; yy < fy1 && yy < h; yy++) for (int xx = fx0; xx < fx1 && xx < w; xx++) { sum += px(xx, yy); n++; }
        v = n ? sum / n : 255;
      } else v = px(fx0, fy0);
      if (inv) v = 255 - v;
      if (key >= 0 && v == key) continue;
      buf_[(dy + j) * w_ + dx + i] = (uint8_t)v;
    }
  }
}

// ---------------- text ----------------
uint32_t utf8Next(const char*& p) {
  unsigned char c = *p; if (!c) return 0; p++;
  if (c < 0x80) return c;
  int n = c >= 0xF0 ? 3 : c >= 0xE0 ? 2 : c >= 0xC0 ? 1 : 0; uint32_t cp = c & (0x3F >> n);
  for (int i = 0; i < n && (*p & 0xC0) == 0x80; i++) cp = (cp << 6) | (*p++ & 0x3F);
  return n ? cp : 0xFFFD;
}
void utf8Append(std::string& s, uint32_t cp) {
  if (cp < 0x80) s += (char)cp;
  else if (cp < 0x800) { s += (char)(0xC0 | cp >> 6); s += (char)(0x80 | (cp & 0x3F)); }
  else if (cp < 0x10000) { s += (char)(0xE0 | cp >> 12); s += (char)(0x80 | ((cp >> 6) & 0x3F)); s += (char)(0x80 | (cp & 0x3F)); }
  else { s += (char)(0xF0 | cp >> 18); s += (char)(0x80 | ((cp >> 12) & 0x3F)); s += (char)(0x80 | ((cp >> 6) & 0x3F)); s += (char)(0x80 | (cp & 0x3F)); }
}
// a glyph the font lacks comes from the symbols font (astrology, I Ching, chess, dingbats...), else a substitute
static const Glyph* glyphFor(const Font& f, uint32_t cp, const Font** owner = nullptr) {
  if (owner) *owner = &f;
  const Glyph* g = f.find(cp); if (g) return g;
  if (cp >= 0x2000) {
    static const Font *sym = nullptr, *symSm = nullptr; static bool tried = false;
    if (!tried) { tried = true; sym = fonts::get("symbols"); symSm = fonts::get("symbols_sm"); }
    if (f.lineH < 30 && symSm && symSm != &f) { g = symSm->find(cp); if (g) { if (owner) *owner = symSm; return g; } }
    if (sym && sym != &f) { g = sym->find(cp); if (g) { if (owner) *owner = sym; return g; } }
  }
  // Latin Extended-A letters a font lacks: the plain letter is better than '?' (Ōsaka -> Osaka)
  static const char kBase[] = "AaAaAaCcCcCcCcDdDdEeEeEeEeEeGgGgGgGgHhHhIiIiIiIiIiJjJjKkkLlLlLlLlLlNnNnNnnNnOoOoOoOoRrRrRrSsSsSsSsTtTtTtUuUuUuUuUuUuWwYyYZzZzZzs";
  if (cp >= 0x100 && cp < 0x180) { g = f.find((uint8_t)kBase[cp - 0x100]); if (g) return g; }
  // Latin Extended Additional (dot-below letters of transliterated Sanskrit, Arabic, Vietnamese): the plain letter
  if (cp >= 0x1E00 && cp < 0x1F00) {
    static const char kAdd[] = "AaBbBbBbCcDdDdDdDdDdEeEeEeEeEeFfGgHhHhHhHhHhIiIiKkKkKkLlLlLlLlMmMmMmNnNnNnNnOoOoOoOoPpPpRrRrRrRrSsSsSsSsSsTtTtTtTtUuUuUuUuUuVvVvWwWwWwWwWwXxXxYyZzZzZzhtwyas";
    if (cp - 0x1E00 < sizeof(kAdd) - 1) { g = f.find((uint8_t)kAdd[cp - 0x1E00]); if (g) return g; }
  }
  if ((cp >= 0x2BB && cp <= 0x2BF) || cp == 0x2032) return f.find('\''); if (cp == 0x2033) return f.find('"');
  if (cp == 0x2018 || cp == 0x2019) return f.find('\''); if (cp == 0x201C || cp == 0x201D) return f.find('"');
  if (cp == 0x2013 || cp == 0x2014) return f.find('-'); if (cp == 0xA0) return f.find(' ');
  return f.find('?');
}
int Canvas::glyphs(const char* s, int x, int base, const Font& f, uint8_t c, int len) {
  const char* p = s; const char* end = len < 0 ? nullptr : s + len; int x0 = x;
  while (*p && (!end || p < end)) {
    uint32_t cp = utf8Next(p); const Font* of; const Glyph* g = glyphFor(f, cp, &of); if (!g) continue;
    if (g->w && g->h) {
      const uint8_t* b = of->bits + g->off; int rb = (g->w + 7) / 8; int gx = x + g->dx, gy = base + g->dy;
      for (int j = 0; j < g->h; j++) { int yy = gy + j; if (yy < cy0_ || yy >= cy1_) continue;
        for (int i = 0; i < g->w; i++) if (b[j * rb + (i >> 3)] & (0x80 >> (i & 7))) pixel(gx + i, yy, c); }
    }
    x += g->adv;
  }
  return x - x0;
}
int Canvas::measure(const char* s, const Font& f, int len) {
  const char* p = s; const char* end = len < 0 ? nullptr : s + len; int w = 0;
  while (*p && (!end || p < end)) { const Glyph* g = glyphFor(f, utf8Next(p)); if (g) w += g->adv; }
  return w;
}
std::vector<std::string> Canvas::wrap(const std::string& text, const Font& f, int maxW) {
  std::vector<std::string> out; size_t i = 0;
  while (i <= text.size()) {
    size_t nl = text.find('\n', i); std::string para = text.substr(i, nl == std::string::npos ? std::string::npos : nl - i);
    if (para.empty()) out.push_back("");
    size_t p = 0;
    while (p < para.size()) {
      // greedy: take words while they fit; split a single too-long word by characters
      size_t lineStart = p, lastBreak = std::string::npos; int w = 0; size_t q = p;
      while (q < para.size()) {
        const char* c = para.c_str() + q; uint32_t cp = utf8Next(c); size_t nq = c - para.c_str();
        const Glyph* g = glyphFor(f, cp); int a = g ? g->adv : 0;
        if (w + a > maxW && q > lineStart) break;
        if (cp == ' ' || cp == 0x2014 || cp == '-') lastBreak = cp == ' ' ? q : nq;
        w += a; q = nq;
      }
      if (q >= para.size()) { out.push_back(para.substr(lineStart)); p = q; break; }
      size_t cut = (lastBreak != std::string::npos && lastBreak > lineStart) ? lastBreak : q;
      std::string ln = para.substr(lineStart, cut - lineStart); while (!ln.empty() && ln.back() == ' ') ln.pop_back();
      out.push_back(ln); p = cut; while (p < para.size() && para[p] == ' ') p++;
    }
    if (nl == std::string::npos) break; i = nl + 1;
  }
  return out;
}
static std::vector<std::string> layoutLines(const std::string& s, const TextStyle& st) {
  const Font& f = *st.font;
  std::vector<std::string> lines = st.width > 0 ? Canvas::wrap(s, f, st.width) : std::vector<std::string>{};
  if (st.width <= 0) { size_t i = 0; while (true) { size_t nl = s.find('\n', i); lines.push_back(s.substr(i, nl == std::string::npos ? std::string::npos : nl - i)); if (nl == std::string::npos) break; i = nl + 1; } }
  if (st.maxLines > 0 && (int)lines.size() > st.maxLines) {
    lines.resize(st.maxLines); std::string& l = lines.back(); std::string ell = "\xE2\x80\xA6";
    int lim = st.width > 0 ? st.width : 1 << 20;
    while (!l.empty() && Canvas::measure((l + ell).c_str(), f) > lim) { do l.pop_back(); while (!l.empty() && (l.back() & 0xC0) == 0x80); }
    while (!l.empty() && l.back() == ' ') l.pop_back();
    l += ell;
  }
  return lines;
}
std::pair<int, int> Canvas::measureBox(const std::string& s, const TextStyle& st) {
  if (!st.font) return {0, 0}; auto lines = layoutLines(s, st); int w = 0;
  for (auto& l : lines) w = std::max(w, measure(l.c_str(), *st.font));
  int lh = st.font->lineH + st.lineGap; return {w, (int)lines.size() * lh - st.lineGap};
}
std::pair<int, int> Canvas::text(const std::string& s, int x, int y, const TextStyle& st) {
  if (!st.font) return {0, 0}; const Font& f = *st.font; auto lines = layoutLines(s, st);
  int lh = f.lineH + st.lineGap, w = 0, base = y + f.ascent;
  for (auto& l : lines) {
    int lw = measure(l.c_str(), f); w = std::max(w, lw);
    int lx = st.align == 1 ? x + (st.width > 0 ? (st.width - lw) / 2 : -lw / 2) : st.align == 2 ? x + (st.width > 0 ? st.width : 0) - lw : x;
    glyphs(l.c_str(), lx, base, f, st.color);
    if (st.bold) glyphs(l.c_str(), lx + 1, base, f, st.color);
    if (st.underline) fill(lx, base + 2, lw, 1, st.color);
    base += lh;
  }
  return {w, (int)lines.size() * lh - st.lineGap};
}
