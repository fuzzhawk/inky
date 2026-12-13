#include "text.h"
#include "font.h"
#include <string.h>
#include <strings.h>
#include <stdlib.h>
#include <ctype.h>
namespace text {
static const struct { const char* n; uint32_t cp; } ENT[] = {
  {"amp", '&'}, {"lt", '<'}, {"gt", '>'}, {"quot", '"'}, {"apos", '\''}, {"nbsp", ' '}, {"mdash", 0x2014}, {"ndash", 0x2013},
  {"hellip", 0x2026}, {"rsquo", 0x2019}, {"lsquo", 0x2018}, {"rdquo", 0x201D}, {"ldquo", 0x201C}, {"copy", 0xA9}, {"reg", 0xAE},
  {"eacute", 0xE9}, {"egrave", 0xE8}, {"aacute", 0xE1}, {"agrave", 0xE0}, {"ouml", 0xF6}, {"uuml", 0xFC}, {"auml", 0xE4},
  {"ccedil", 0xE7}, {"iacute", 0xED}, {"oacute", 0xF3}, {"uacute", 0xFA}, {"ntilde", 0xF1}, {"szlig", 0xDF}, {"bull", 0x2022},
  {"middot", 0xB7}, {"euro", 0x20AC}, {"pound", 0xA3}, {"deg", 0xB0}, {"laquo", 0xAB}, {"raquo", 0xBB}, {"shy", 0}, {"zwj", 0}, {"zwnj", 0}, {"thinsp", ' '}, {"ensp", ' '}, {"emsp", ' '}};
std::string decodeEntities(const std::string& s) {
  std::string o; o.reserve(s.size());
  for (size_t i = 0; i < s.size(); i++) {
    if (s[i] != '&') { o += s[i]; continue; }
    size_t sc = s.find(';', i); if (sc == std::string::npos || sc - i > 10) { o += '&'; continue; }
    std::string n = s.substr(i + 1, sc - i - 1); uint32_t cp = 0xFFFFFFFF;
    if (!n.empty() && n[0] == '#') cp = (n.size() > 1 && (n[1] == 'x' || n[1] == 'X')) ? strtoul(n.c_str() + 2, 0, 16) : strtoul(n.c_str() + 1, 0, 10);
    else for (auto& e : ENT) if (n == e.n) { cp = e.cp; break; }
    if (cp == 0xFFFFFFFF) { o += '&'; continue; }
    if (cp == 0xA0) cp = ' ';
    if (cp) utf8Append(o, cp);
    i = sc;
  }
  return o;
}
static void collapse(std::string& s) {
  std::string o; bool sp = true;
  for (char c : s) { if (c == ' ' || c == '\n' || c == '\r' || c == '\t') { if (!sp) { o += ' '; sp = true; } } else { o += c; sp = false; } }
  while (!o.empty() && o.back() == ' ') o.pop_back(); s.swap(o);
}
std::string stripTags(const std::string& h) {
  std::string o; bool in = false;
  for (char c : h) { if (c == '<') { in = true; o += ' '; } else if (c == '>') in = false; else if (!in) o += c; }
  o = decodeEntities(o); collapse(o); return o;
}
void htmlToBlocks(const std::string& h, std::vector<Block>& out, std::string* title) {
  std::string cur; Block::Kind kind = Block::Para; int skip = 0;
  auto flush = [&]() { std::string t = decodeEntities(cur); collapse(t); if (!t.empty()) out.push_back({kind, t}); cur.clear(); kind = Block::Para; };
  size_t i = 0, n = h.size();
  while (i < n) {
    if (h[i] != '<') { if (!skip) cur += h[i]; i++; continue; }
    if (h.compare(i, 4, "<!--") == 0) { size_t e = h.find("-->", i); i = e == std::string::npos ? n : e + 3; continue; }
    size_t e = h.find('>', i); if (e == std::string::npos) break;
    std::string tag = h.substr(i + 1, e - i - 1); i = e + 1;
    bool close = !tag.empty() && tag[0] == '/'; if (close) tag.erase(0, 1);
    size_t k = 0; std::string name; while (k < tag.size() && (isalnum((unsigned char)tag[k]) || tag[k] == ':')) name += tolower(tag[k++]);
    if (name.find(':') != std::string::npos) name = name.substr(name.find(':') + 1);
    if (name == "script" || name == "style" || name == "head" || name == "nav" || name == "svg" || name == "noscript" || name == "figcaption" || name == "aside" || name == "footer") {
      if (!close && tag.back() != '/') skip++; else if (close && skip) skip--;
      if (name == "head" && !close && title) { size_t te = h.find("</title", i); size_t ts = h.find("<title", i); if (ts != std::string::npos && te != std::string::npos && ts < te) { size_t gt = h.find('>', ts); *title = stripTags(h.substr(gt + 1, te - gt - 1)); } }
      continue;
    }
    if (skip) continue;
    bool heading = name.size() == 2 && name[0] == 'h' && name[1] >= '1' && name[1] <= '6';
    if (name == "p" || name == "div" || name == "li" || name == "blockquote" || name == "section" || name == "tr" || name == "dd" || name == "dt" || name == "article" || name == "pre" || heading || name == "title") {
      if (name == "title") { if (!close) skip++; continue; }
      flush(); if (heading && !close) kind = Block::Heading;
      if (name == "li" && !close) cur += "\xE2\x80\xA2 ";
    } else if (name == "br") { flush(); }
    else if (name == "hr") { flush(); out.push_back({Block::Rule, ""}); }
    else if (name == "img" && !close) { std::string alt = attr(tag, "alt"); if (!alt.empty()) cur += " [" + alt + "] "; }
    else if (name == "td" || name == "th") cur += "  ";
  }
  flush();
}
void plainToBlocks(const std::string& t, std::vector<Block>& out) {
  // paragraphs: blank-line separated; if the file has no blank lines, every line is a paragraph
  bool hasBlank = t.find("\n\n") != std::string::npos || t.find("\r\n\r\n") != std::string::npos;
  std::string cur; size_t i = 0;
  auto flush = [&]() { std::string s = cur; collapse(s); if (!s.empty()) out.push_back({Block::Para, s}); cur.clear(); };
  while (i <= t.size()) {
    size_t e = t.find('\n', i); if (e == std::string::npos) e = t.size();
    std::string line = t.substr(i, e - i); if (!line.empty() && line.back() == '\r') line.pop_back();
    bool blank = trim(line).empty();
    if (blank || !hasBlank) { if (!blank) cur += line; flush(); } else { cur += line; cur += ' '; }
    i = e + 1;
  }
  flush();
}
std::string tagText(const std::string& x, const char* tag, size_t from, size_t* end) {
  std::string open = std::string("<") + tag; size_t p = from;
  for (;;) {
    p = x.find(open, p); if (p == std::string::npos) return "";
    char c = x[p + open.size()]; if (c == '>' || c == ' ' || c == '/' || c == '\n' || c == '\t' || c == '\r') break; p++;
  }
  size_t gt = x.find('>', p); if (gt == std::string::npos) return "";
  if (x[gt - 1] == '/') { if (end) *end = gt + 1; return ""; }
  std::string close = std::string("</") + tag + ">"; size_t ce = x.find(close, gt);
  if (ce == std::string::npos) return "";
  if (end) *end = ce + close.size();
  std::string v = x.substr(gt + 1, ce - gt - 1);
  if (v.compare(0, 9, "<![CDATA[") == 0) { size_t q = v.rfind("]]>"); v = v.substr(9, q == std::string::npos ? std::string::npos : q - 9); }
  return v;
}
std::string attr(const std::string& tag, const char* name) {
  std::string n = std::string(name) + "="; size_t p = 0;
  while ((p = tag.find(n, p)) != std::string::npos) {
    if (p == 0 || isspace((unsigned char)tag[p - 1])) {
      char q = tag[p + n.size()]; if (q != '"' && q != '\'') return "";
      size_t e = tag.find(q, p + n.size() + 1); if (e == std::string::npos) return "";
      return decodeEntities(tag.substr(p + n.size() + 1, e - p - n.size() - 1));
    }
    p++;
  }
  return "";
}
std::string trim(const std::string& s) { size_t a = s.find_first_not_of(" \t\r\n"); if (a == std::string::npos) return ""; size_t b = s.find_last_not_of(" \t\r\n"); return s.substr(a, b - a + 1); }
std::string latin1ToUtf8(const std::string& s) {
  static const uint16_t CP1252[32] = {0x20AC, 0, 0x201A, 0x192, 0x201E, 0x2026, 0x2020, 0x2021, 0x2C6, 0x2030, 0x160, 0x2039, 0x152, 0, 0x17D, 0, 0, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x2DC, 0x2122, 0x161, 0x203A, 0x153, 0, 0x17E, 0x178};
  std::string o; for (unsigned char c : s) { uint32_t cp = c; if (c >= 0x80 && c < 0xA0) cp = CP1252[c - 0x80] ? CP1252[c - 0x80] : '?'; utf8Append(o, cp); } return o;
}
bool looksUtf8(const std::string& s) {
  const char* p = s.c_str(); const char* e = p + s.size(); int bad = 0;
  while (p < e) { uint32_t cp = utf8Next(p); if (cp == 0xFFFD) bad++; if (!cp) break; }
  return bad * 100 < (int)s.size() / 50 + 1;
}
std::string urlDecode(const std::string& s) {
  std::string o; for (size_t i = 0; i < s.size(); i++) { if (s[i] == '%' && i + 2 < s.size()) { o += (char)strtol(s.substr(i + 1, 2).c_str(), 0, 16); i += 2; } else o += s[i]; } return o;
}
std::string resolvePath(const std::string& base, const std::string& rel) {
  std::string r = urlDecode(rel); size_t h = r.find('#'); if (h != std::string::npos) r.resize(h);
  std::vector<std::string> parts; std::string all = (r.size() && r[0] == '/') ? r.substr(1) : (base.empty() ? r : base + "/" + r);
  size_t p = 0;
  while (p <= all.size()) { size_t e = all.find('/', p); if (e == std::string::npos) e = all.size(); std::string seg = all.substr(p, e - p);
    if (seg == "..") { if (!parts.empty()) parts.pop_back(); } else if (!seg.empty() && seg != ".") parts.push_back(seg); p = e + 1; }
  std::string o; for (auto& s : parts) { if (!o.empty()) o += '/'; o += s; } return o;
}
}
