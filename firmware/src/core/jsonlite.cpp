#include "jsonlite.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>

const JVal& JVal::operator[](const std::string& k) const {
  static const JVal none; if (t != Obj) return none; auto it = o.find(k); return it == o.end() ? none : it->second;
}
namespace {
struct P {
  const char* p; const char* e; std::string err; int depth = 0;
  void ws() { while (p < e && (*p == ' ' || *p == '\n' || *p == '\r' || *p == '\t')) p++; }
  bool fail(const char* m) { if (err.empty()) err = m; return false; }
  void utf8(std::string& o, unsigned c) {
    if (c < 0x80) o += (char)c;
    else if (c < 0x800) { o += (char)(0xC0 | c >> 6); o += (char)(0x80 | (c & 63)); }
    else if (c < 0x10000) { o += (char)(0xE0 | c >> 12); o += (char)(0x80 | (c >> 6 & 63)); o += (char)(0x80 | (c & 63)); }
    else { o += (char)(0xF0 | c >> 18); o += (char)(0x80 | (c >> 12 & 63)); o += (char)(0x80 | (c >> 6 & 63)); o += (char)(0x80 | (c & 63)); }
  }
  bool hex4(unsigned& c) {
    if (e - p < 4) return false; c = 0;
    for (int i = 0; i < 4; i++) { char h = *p++; c <<= 4; if (h >= '0' && h <= '9') c |= h - '0'; else if (h >= 'a' && h <= 'f') c |= h - 'a' + 10; else if (h >= 'A' && h <= 'F') c |= h - 'A' + 10; else return false; }
    return true;
  }
  bool str(std::string& o) {
    p++;   // opening quote
    while (p < e && *p != '"') {
      if (*p != '\\') { o += *p++; continue; }
      if (++p >= e) return fail("bad escape");
      char c = *p++;
      switch (c) {
        case 'n': o += '\n'; break; case 't': o += '\t'; break; case 'r': o += '\r'; break; case 'b': o += '\b'; break; case 'f': o += '\f'; break;
        case 'u': { unsigned u; if (!hex4(u)) return fail("bad \\u escape");
          if (u >= 0xD800 && u < 0xDC00 && e - p >= 6 && p[0] == '\\' && p[1] == 'u') { p += 2; unsigned l; if (!hex4(l)) return fail("bad \\u escape"); u = 0x10000 + ((u - 0xD800) << 10) + (l - 0xDC00); }
          utf8(o, u); break; }
        default: o += c;
      }
    }
    if (p >= e) return fail("unterminated string");
    p++; return true;
  }
  bool val(JVal& v) {
    ws(); if (p >= e) return fail("unexpected end");
    if (++depth > 64) return fail("nested too deep");
    bool ok = true;
    if (*p == '{') {
      v.t = JVal::Obj; p++; ws();
      if (p < e && *p == '}') p++;
      else for (;;) {
        ws(); if (p >= e || *p != '"') { ok = fail("expected a key"); break; }
        std::string k; if (!str(k)) { ok = false; break; }
        ws(); if (p >= e || *p != ':') { ok = fail("expected ':'"); break; } p++;
        if (!val(v.o[k])) { ok = false; break; }
        ws(); if (p < e && *p == ',') { p++; continue; } if (p < e && *p == '}') { p++; break; }
        ok = fail("expected ',' or '}'"); break;
      }
    } else if (*p == '[') {
      v.t = JVal::Arr; p++; ws();
      if (p < e && *p == ']') p++;
      else for (;;) {
        v.a.emplace_back(); if (!val(v.a.back())) { ok = false; break; }
        ws(); if (p < e && *p == ',') { p++; continue; } if (p < e && *p == ']') { p++; break; }
        ok = fail("expected ',' or ']'"); break;
      }
    } else if (*p == '"') { v.t = JVal::Str; ok = str(v.s); }
    else if (e - p >= 4 && !strncmp(p, "true", 4)) { v.t = JVal::Bool; v.b = true; p += 4; }
    else if (e - p >= 5 && !strncmp(p, "false", 5)) { v.t = JVal::Bool; p += 5; }
    else if (e - p >= 4 && !strncmp(p, "null", 4)) { p += 4; }
    else {
      std::string num; while (p < e && strchr("+-0123456789.eE", *p)) num += *p++;
      if (num.empty()) ok = fail("unexpected character"); else { v.t = JVal::Num; v.n = strtod(num.c_str(), nullptr); }
    }
    depth--; return ok;
  }
};
}
bool jsonParse(const std::string& text, JVal& out, std::string* err) {
  P ps{text.data(), text.data() + text.size()}; out = JVal();
  bool ok = ps.val(out); if (ok) { ps.ws(); if (ps.p != ps.e) ok = ps.fail("text after the value"); }
  if (!ok && err) *err = ps.err; return ok;
}
std::string jsonQuote(const std::string& s) {
  std::string o = "\"";
  for (unsigned char c : s) {
    if (c == '"' || c == '\\') { o += '\\'; o += (char)c; }
    else if (c == '\n') o += "\\n"; else if (c == '\r') o += "\\r"; else if (c == '\t') o += "\\t";
    else if (c < 32) { char b[8]; snprintf(b, sizeof b, "\\u%04x", c); o += b; }
    else o += (char)c;
  }
  return o + "\"";
}
