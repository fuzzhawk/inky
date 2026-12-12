// 1-bit video player. .ivid = "IVID" u16 ver u16 w u16 h u16 fps u32 frames, then per frame:
//   u32 len, u8 type (0 = raw bitmap, 1 = XOR delta vs previous frame, RLE: [varint skip][varint lit][lit bytes]...)
// Frames smaller than the screen are scaled up by an integer factor. Made by tools/mkvideo.py or the phone app.
#include "apps.h"
#include "../core/ui.h"
#include <stdio.h>
#include <string.h>
#include <vector>

namespace {
class Video : public App {
  std::string path; FILE* f = nullptr; int w = 0, h = 0, fps = 0, count = 0, idx = 0, scale = 1, shown = 0, dropped = 0;
  std::vector<uint8_t> frame, tmp; uint32_t t0 = 0; bool playing = true, ok = false; long dataStart = 20; Canvas small;
  static uint32_t varint(const uint8_t*& p, const uint8_t* e) { uint32_t v = 0; int s = 0; while (p < e) { uint8_t b = *p++; v |= (b & 0x7F) << s; if (!(b & 0x80)) break; s += 7; } return v; }
  bool decodeNext() {
    uint8_t hd[5]; if (fread(hd, 1, 5, f) != 5) return false;
    uint32_t len = hd[0] | hd[1] << 8 | hd[2] << 16 | (uint32_t)hd[3] << 24; tmp.resize(len);
    if (fread(tmp.data(), 1, len, f) != len) return false;
    if (hd[4] == 0) memcpy(frame.data(), tmp.data(), std::min<size_t>(len, frame.size()));
    else { const uint8_t* p = tmp.data(); const uint8_t* e = p + len; size_t o = 0;
      while (p < e && o < frame.size()) { o += varint(p, e); uint32_t n = varint(p, e); for (uint32_t i = 0; i < n && o < frame.size() && p < e; i++) frame[o++] ^= *p++; } }
    idx++; return true;
  }
  void rewind() { fseek(f, dataStart, SEEK_SET); idx = 0; memset(frame.data(), 0, frame.size()); t0 = hal::millis(); shown = dropped = 0; }
  void blitFrame(Canvas& c) {
    int stride = (w + 7) / 8, ox = (SCREEN_W - w * scale) / 2, oy = (SCREEN_H - h * scale) / 2;
    if (scale == 1) { c.drawBitmap(ox, oy, frame.data(), w, h, stride, BLACK, true); return; }
    for (int y = 0; y < h; y++) { const uint8_t* r = &frame[y * stride];
      for (int x = 0; x < w; x++) if (r[x >> 3] & (0x80 >> (x & 7))) c.fillRect(ox + x * scale, oy + y * scale, scale, scale); }
  }
public:
  Video(const std::string& p) : path(p) {}
  ~Video() { if (f) fclose(f); }
  const char* title() override { return "Video"; }
  void enter() override {
    if (f) return; f = fopen(os::path(path).c_str(), "rb"); if (!f) return;
    uint8_t hd[20]; if (fread(hd, 1, 16, f) != 16 || memcmp(hd, "IVID", 4)) return;
    w = hd[6] | hd[7] << 8; h = hd[8] | hd[9] << 8; fps = hd[10] | hd[11] << 8; count = hd[12] | hd[13] << 8 | hd[14] << 16 | hd[15] << 24;
    dataStart = 16; scale = std::max(1, std::min(SCREEN_W / w, SCREEN_H / h)); frame.assign((size_t)(w + 7) / 8 * h, 0); ok = true; rewind();
  }
  void draw(Canvas& c) override {
    if (!ok) { ui::header(c, "Video"); c.textBox("Not a valid .ivid file. Make one with tools/mkvideo.py or the inky phone app.", 30, 120, 420, font_ui); return; }
    blitFrame(c);
  }
  void tick() override {
    if (!ok || !playing) return;
    // frame pacing: decode up to the frame we should be on; only present the latest (drops show the panel's limit)
    uint32_t due = (hal::millis() - t0) * fps / 1000; bool any = false;
    while ((uint32_t)idx <= due) { if (!decodeNext()) { rewind(); return; } if (any) dropped++; any = true; }
    if (!any) return;
    Canvas& c = os::fb(); c.clear(); blitFrame(c);
    char b[64]; snprintf(b, sizeof b, " %d/%d  %dx%d@%d  shown %d drop %d ", idx, count, w, h, fps, ++shown, dropped);
    if (os::cfgInt("videoHud", 1)) { c.fillRect(0, SCREEN_H - 24, SCREEN_W, 24, BLACK); c.fillText(b, 6, SCREEN_H - 6, font_small, WHITE); }
    os::present(Refresh::Fast);
    if (shown % 300 == 0) os::present(Refresh::Full);
  }
  void event(const Event& e) override {
    if (e.type == Event::Tap && e.y < 100 && e.x < 120) { os::back(); return; }
    if (e.type == Event::Tap || (e.type == Event::Button && e.btn == Btn::Ok)) { playing = !playing; if (playing) { t0 = hal::millis() - idx * 1000 / (fps ? fps : 1); } else { os::toast("Paused"); } }
    if (e.type == Event::LongPress) { os::setCfg("videoHud", os::cfgInt("videoHud", 1) ? "0" : "1"); }
  }
};
}
App* newVideo(const std::string& p) { return new Video(p); }
