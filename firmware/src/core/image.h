#pragma once
// inky images (.ib, made by tools/imgconv.py or the phone app):
//   "IMG1" u16 width, u16 height, u8 bpp (1, 2 or 8), u8 flags, u16 reserved, then rows padded to whole bytes.
//   bpp 1: bit set = black. bpp 2: 0 = black, 1 = dark, 2 = light, 3 = white (MSB first). bpp 8: 0 black .. 255 white.
// Loaded images are cached (LRU, by path) up to a PSRAM budget.
#include <stdint.h>
#include <string>
#include <memory>

struct Image {
  int w = 0, h = 0, bpp = 1; uint8_t* data = nullptr; size_t bytes = 0; std::string path;
  ~Image();
};
namespace images {
std::shared_ptr<Image> load(const std::string& path, std::string* err = nullptr);
void setBudget(size_t bytes);
size_t cachedBytes();
void clear();
}
