#pragma once
#include <string>
#include <vector>
#include <stdio.h>
#include <stdint.h>
// Read-only ZIP (EPUB) access: central directory + stored/deflated entries.
class Zip {
public:
  struct Entry { std::string name; uint16_t method; uint32_t csize, usize, localOff; };
  bool open(const std::string& fullPath);
  ~Zip() { if (f_) fclose(f_); }
  const Entry* find(const std::string& name) const;
  bool read(const std::string& name, std::string& out);
  const std::vector<Entry>& entries() const { return e_; }
private:
  FILE* f_ = nullptr; std::vector<Entry> e_;
};
