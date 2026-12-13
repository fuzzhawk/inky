#pragma once
// 4-level grayscale waveform for the X4 Pro's UC8279, from the FreeInk SDK (MIT licence,
// github.com/Free-Ink/freeink-sdk: lut/Uc8279X3Luts.h and Uc8279X4Driver.cpp). The X3 "XTH4" four-grey table is
// time-scaled to 60 % with its DC balance restored, exactly as FreeInk's makeQualityBank() does; FreeInk reports
// it hardware-validated on an X4C. On inky it is EXPERIMENTAL until confirmed on an X4 Pro (Settings > Gray images).
#include <stdint.h>
namespace graylut {
constexpr uint8_t LEN = 49;
static constexpr uint8_t kUc8279X3_Xth4[5][49] = {
    {0x01, 0x10, 0x06, 0x02, 0x03, 0x01, 0x01, 0x01, 0x01, 0x01, 0x02, 0x02, 0x01, 0x01, 0x01,
     0x14, 0x03, 0x02, 0x03, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x07, 0x01, 0x01, 0x01,
     0x00, 0x00, 0x00, 0x00, 0x01, 0x01},
    {0x01, 0x90, 0x86, 0x02, 0x03, 0x01, 0x01, 0x01, 0x01, 0x01, 0x02, 0x02, 0x01, 0x01, 0x01,
     0x54, 0x83, 0x02, 0x83, 0x01, 0x01, 0x01, 0x81, 0x41, 0x41, 0x47, 0x01, 0x01, 0x01,
     0x00, 0x00, 0x00, 0x00, 0x01, 0x01},
    {0x01, 0x90, 0x06, 0x82, 0x83, 0x01, 0x01, 0x01, 0x01, 0x41, 0x42, 0x42, 0x01, 0x01, 0x01,
     0x54, 0x83, 0x42, 0x83, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x07, 0x01, 0x01, 0x01,
     0x00, 0x00, 0x00, 0x00, 0x01, 0x01},
    {0x01, 0x90, 0x06, 0x82, 0x83, 0x01, 0x01, 0x01, 0x81, 0x41, 0x42, 0x42, 0x01, 0x01, 0x01,
     0x54, 0x83, 0x02, 0x03, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x07, 0x01, 0x01, 0x01,
     0x00, 0x00, 0x00, 0x00, 0x01, 0x01},
    {0x01, 0x10, 0x06, 0x82, 0x83, 0x01, 0x01, 0x01, 0x81, 0x01, 0x42, 0x42, 0x01, 0x01, 0x01,
     0x54, 0x83, 0x82, 0x83, 0x01, 0x01, 0x01, 0x81, 0x81, 0x81, 0x87, 0x01, 0x01, 0x01,
     0x00, 0x00, 0x00, 0x00, 0x01, 0x01},
};
struct Bank { uint8_t data[5][LEN]{}; };
constexpr int SPEED = 60;
constexpr Bank makeBank() {
  Bank out{};
  constexpr uint8_t kGroups = 7, kPhases = 4;
  struct Phase { uint8_t rail = 0, frames = 0; };
  Phase ph[5][kGroups][kPhases] = {};
  uint8_t used[5] = {};
  for (uint8_t t = 0; t < 5; t++) {
    const uint8_t* src = kUc8279X3_Xth4[t]; uint8_t g = 0;
    for (; g < kGroups; g++) {
      const uint8_t* grp = src + g * 7; bool empty = true;
      for (uint8_t i = 0; i < kPhases; i++) if (grp[1 + i] != 0) empty = false;
      if (empty) break;
      for (uint8_t i = 0; i < kPhases; i++) {
        uint8_t b = grp[1 + i], frames = b & 0x3F;
        uint16_t sc = (uint16_t)((frames * SPEED + 50) / 100); if (frames && !sc) sc = 1; if (sc > 63) sc = 63;
        ph[t][g][i].rail = b >> 6; ph[t][g][i].frames = (uint8_t)sc;
      }
    }
    used[t] = g;
    for (int guard = 0; guard < 500; guard++) {       // restore DC balance
      int n = 0;
      for (uint8_t g2 = 0; g2 < used[t]; g2++) for (uint8_t i = 0; i < kPhases; i++) { if (ph[t][g2][i].rail == 1) n += ph[t][g2][i].frames; else if (ph[t][g2][i].rail == 2) n -= ph[t][g2][i].frames; }
      if (!n) break;
      uint8_t want = n > 0 ? 2 : 1, bg = 0xFF, bi = 0, best = 0;
      for (uint8_t g2 = 0; g2 < used[t]; g2++) for (uint8_t i = 0; i < kPhases; i++)
        if (ph[t][g2][i].rail == want && ph[t][g2][i].frames > best && ph[t][g2][i].frames < 63) { best = ph[t][g2][i].frames; bg = g2; bi = i; }
      if (bg == 0xFF) break;
      ph[t][bg][bi].frames++;
    }
  }
  int longest = 0, tot[5] = {};
  for (uint8_t t = 0; t < 5; t++) { for (uint8_t g = 0; g < used[t]; g++) for (uint8_t i = 0; i < kPhases; i++) tot[t] += ph[t][g][i].frames; if (tot[t] > longest) longest = tot[t]; }
  for (uint8_t t = 0; t < 5; t++) {
    int deficit = longest - tot[t];
    while (deficit > 0 && used[t] < kGroups - 1) { uint8_t chunk = (uint8_t)(deficit > 63 ? 63 : deficit); ph[t][used[t]][0].rail = 0; ph[t][used[t]][0].frames = chunk; used[t]++; deficit -= chunk; }
  }
  for (uint8_t t = 0; t < 5; t++) for (uint8_t g = 0; g < used[t]; g++) {
    uint8_t* d = out.data[t] + g * 7; d[0] = 1;
    for (uint8_t i = 0; i < kPhases; i++) d[1 + i] = (uint8_t)((ph[t][g][i].rail << 6) | (ph[t][g][i].frames & 0x3F));
    d[5] = 1; d[6] = 1;
  }
  return out;
}
constexpr Bank kBank = makeBank();
// tables run VCOM, black, light, dark, white; dark gray arrives as (DTM1, DTM2) = (0, 1), which selects 0x22
constexpr uint8_t kReg[5] = {0x20, 0x21, 0x23, 0x22, 0x24};
}
