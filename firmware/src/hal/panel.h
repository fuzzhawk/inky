#pragma once
// 8-bit canvas -> what the e-paper can show. Shared by the device and the simulator so screenshots match.
#include <stdint.h>
namespace panel {
// 4x4 ordered dither: stable between frames (no shimmer on partial refreshes), exact for pure black/white
static const uint8_t BAYER4[4][4] = {{0, 8, 2, 10}, {12, 4, 14, 6}, {3, 11, 1, 9}, {15, 7, 13, 5}};
inline bool black(uint8_t v, int x, int y) {   // 1-bit refresh
  if (v == 0) return true; if (v == 255) return false;
  return (int)v < BAYER4[y & 3][x & 3] * 16 + 8;
}
// 4-level gray: 0 black, 1 dark, 2 light, 3 white (ordered dither between neighbouring levels)
inline uint8_t level4(uint8_t v, int x, int y) {
  int t = v * 3;                // 0..765: level = t / 255, remainder dithered
  int lv = t / 255, rem = t % 255;
  if (lv < 3 && rem * 16 > (BAYER4[y & 3][x & 3] * 2 + 1) * 255 / 2) lv++;
  return (uint8_t)(lv > 3 ? 3 : lv);
}
// what each gray level looks like on the X4 Pro (measured): used by simulator screenshots
static const uint8_t SHOWN[4] = {0, 43, 125, 255};
}
