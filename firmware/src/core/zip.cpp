#include "zip.h"
#include "inflate.h"
#include <string.h>
#include <strings.h>
static uint32_t le32(const uint8_t* p) { return p[0] | (p[1] << 8) | (p[2] << 16) | ((uint32_t)p[3] << 24); }
static uint16_t le16(const uint8_t* p) { return p[0] | (p[1] << 8); }
bool Zip::open(const std::string& path) {
  f_ = fopen(path.c_str(), "rb"); if (!f_) return false;
  fseek(f_, 0, SEEK_END); long sz = ftell(f_);
  long tail = sz < 66000 ? sz : 66000; std::vector<uint8_t> b(tail);
  fseek(f_, sz - tail, SEEK_SET); if (fread(b.data(), 1, tail, f_) != (size_t)tail) return false;
  long eocd = -1;
  for (long i = tail - 22; i >= 0; i--) if (le32(&b[i]) == 0x06054b50) { eocd = i; break; }
  if (eocd < 0) return false;
  uint16_t n = le16(&b[eocd + 10]); uint32_t cdSize = le32(&b[eocd + 12]), cdOff = le32(&b[eocd + 16]);
  std::vector<uint8_t> cd(cdSize); fseek(f_, cdOff, SEEK_SET);
  if (fread(cd.data(), 1, cdSize, f_) != cdSize) return false;
  size_t p = 0;
  for (int i = 0; i < n && p + 46 <= cd.size(); i++) {
    if (le32(&cd[p]) != 0x02014b50) break;
    Entry e; e.method = le16(&cd[p + 10]); e.csize = le32(&cd[p + 20]); e.usize = le32(&cd[p + 24]);
    uint16_t nl = le16(&cd[p + 28]), xl = le16(&cd[p + 30]), cl = le16(&cd[p + 32]); e.localOff = le32(&cd[p + 42]);
    e.name.assign((const char*)&cd[p + 46], nl); e_.push_back(e); p += 46 + nl + xl + cl;
  }
  return true;
}
const Zip::Entry* Zip::find(const std::string& name) const {
  for (auto& e : e_) if (e.name == name) return &e;
  for (auto& e : e_) if (strcasecmp(e.name.c_str(), name.c_str()) == 0) return &e;
  return nullptr;
}
bool Zip::read(const std::string& name, std::string& out) {
  const Entry* e = find(name); if (!e) return false;
  uint8_t lh[30]; fseek(f_, e->localOff, SEEK_SET);
  if (fread(lh, 1, 30, f_) != 30 || le32(lh) != 0x04034b50) return false;
  fseek(f_, e->localOff + 30 + le16(lh + 26) + le16(lh + 28), SEEK_SET);
  std::string c(e->csize, '\0'); if (fread(&c[0], 1, e->csize, f_) != e->csize) return false;
  out.clear();
  if (e->method == 0) { out.swap(c); return true; }
  if (e->method == 8) { out.reserve(e->usize); return inflateRaw((const uint8_t*)c.data(), c.size(), out, e->usize + 16); }
  return false;
}
