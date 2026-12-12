// Compact canonical-Huffman inflater (in the spirit of tinf / puff). No allocations besides output.
#include "inflate.h"
#include <string.h>
namespace {
struct Huff { uint16_t count[16]; uint16_t sym[288]; };
struct St {
  const uint8_t* p; size_t n, pos = 0; uint32_t bitbuf = 0; int bitcnt = 0; bool err = false;
  std::string* out; size_t max;
  int bits(int need) {
    uint32_t v = bitbuf;
    while (bitcnt < need) { if (pos >= n) { err = true; return 0; } v |= (uint32_t)p[pos++] << bitcnt; bitcnt += 8; }
    bitbuf = v >> need; bitcnt -= need; return (int)(v & ((1u << need) - 1));
  }
  int decode(const Huff& h) {
    int code = 0, first = 0, index = 0;
    for (int len = 1; len < 16; len++) {
      code |= bits(1); if (err) return -1;
      int count = h.count[len];
      if (code - count < first) return h.sym[index + (code - first)];
      index += count; first += count; first <<= 1; code <<= 1;
    }
    err = true; return -1;
  }
};
void build(Huff& h, const uint8_t* len, int n) {
  uint16_t offs[16]; memset(h.count, 0, sizeof h.count);
  for (int i = 0; i < n; i++) h.count[len[i]]++;
  h.count[0] = 0; offs[1] = 0;
  for (int i = 1; i < 15; i++) offs[i + 1] = offs[i] + h.count[i];
  for (int i = 0; i < n; i++) if (len[i]) h.sym[offs[len[i]]++] = i;
}
const uint16_t LBASE[] = {3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258};
const uint8_t LEXT[] = {0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0};
const uint16_t DBASE[] = {1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577};
const uint8_t DEXT[] = {0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13};
bool codes(St& s, const Huff& lh, const Huff& dh) {
  for (;;) {
    int sym = s.decode(lh); if (s.err) return false;
    if (sym < 256) { if (s.out->size() >= s.max) return false; s.out->push_back((char)sym); continue; }
    if (sym == 256) return true;
    sym -= 257; if (sym >= 29) return false;
    int len = LBASE[sym] + s.bits(LEXT[sym]);
    int ds = s.decode(dh); if (s.err || ds >= 30) return false;
    size_t dist = DBASE[ds] + s.bits(DEXT[ds]);
    if (s.err || dist > s.out->size() || s.out->size() + len > s.max) return false;
    size_t from = s.out->size() - dist;
    for (int i = 0; i < len; i++) s.out->push_back((*s.out)[from + i]);
  }
}
}
bool inflateRaw(const uint8_t* src, size_t n, std::string& out, size_t maxOut) {
  St s; s.p = src; s.n = n; s.out = &out; s.max = maxOut;
  static Huff fl, fd; static bool fixedReady = false;
  if (!fixedReady) {
    uint8_t l[288]; int i = 0;
    for (; i < 144; i++) l[i] = 8; for (; i < 256; i++) l[i] = 9; for (; i < 280; i++) l[i] = 7; for (; i < 288; i++) l[i] = 8;
    build(fl, l, 288); for (i = 0; i < 30; i++) l[i] = 5; build(fd, l, 30); fixedReady = true;
  }
  int last;
  do {
    last = s.bits(1); int type = s.bits(2); if (s.err) return false;
    if (type == 0) {
      s.bitbuf = 0; s.bitcnt = 0;
      if (s.pos + 4 > n) return false;
      unsigned len = src[s.pos] | (src[s.pos + 1] << 8); s.pos += 4;
      if (s.pos + len > n || out.size() + len > maxOut) return false;
      out.append((const char*)src + s.pos, len); s.pos += len;
    } else if (type == 1) { if (!codes(s, fl, fd)) return false; }
    else if (type == 2) {
      static const uint8_t ORD[19] = {16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15};
      int nlen = s.bits(5) + 257, ndist = s.bits(5) + 1, ncode = s.bits(4) + 4;
      if (s.err || nlen > 286 || ndist > 30) return false;
      uint8_t lens[320] = {0};
      for (int i = 0; i < ncode; i++) lens[ORD[i]] = s.bits(3);
      Huff lc; build(lc, lens, 19);
      int idx = 0; memset(lens, 0, sizeof lens);
      while (idx < nlen + ndist) {
        int sym = s.decode(lc); if (s.err) return false;
        if (sym < 16) { lens[idx++] = sym; continue; }
        int len = 0, rep;
        if (sym == 16) { if (!idx) return false; len = lens[idx - 1]; rep = 3 + s.bits(2); }
        else if (sym == 17) rep = 3 + s.bits(3); else rep = 11 + s.bits(7);
        if (idx + rep > nlen + ndist) return false;
        while (rep--) lens[idx++] = len;
      }
      Huff lh, dh; build(lh, lens, nlen); build(dh, lens + nlen, ndist);
      if (!codes(s, lh, dh)) return false;
    } else return false;
  } while (!last);
  return true;
}
bool inflateZlib(const uint8_t* src, size_t n, std::string& out, size_t maxOut) {
  if (n < 2) return false;
  if ((src[0] & 0x0F) == 8 && ((src[0] << 8) | src[1]) % 31 == 0) return inflateRaw(src + 2, n - 2, out, maxOut);
  return inflateRaw(src, n, out, maxOut);  // some PDFs omit the header
}
