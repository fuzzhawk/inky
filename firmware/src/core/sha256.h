#pragma once
// SHA-256 (FIPS 180-4), portable: used to check update packages and firmware images on the device and in the simulator.
#include <stdint.h>
#include <stddef.h>
#include <string>

class Sha256 {
public:
  Sha256() { reset(); }
  void reset();
  void update(const void* data, size_t n);
  std::string hex();                  // finishes; call reset() before reusing
private:
  void block(const uint8_t* p);
  uint32_t h_[8]; uint8_t buf_[64]; size_t used_ = 0; uint64_t bits_ = 0;
};
std::string sha256File(const std::string& absPath, long* size = nullptr);   // "" if unreadable
