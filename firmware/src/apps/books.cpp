#include "books.h"
#include "../core/zip.h"
#include "../core/inflate.h"
#include "../core/os.h"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <ctype.h>
using namespace text;

static bool slurp(const std::string& p, std::string& out) {
  FILE* f = fopen(p.c_str(), "rb"); if (!f) return false;
  fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
  out.resize(n); bool ok = fread(&out[0], 1, n, f) == (size_t)n; fclose(f); return ok;
}
static std::string fixEnc(const std::string& s) { return looksUtf8(s) ? s : latin1ToUtf8(s); }

// Static sources: all blocks in memory, sliced into pseudo-chapters
struct BlocksSource : BookSource {
  std::vector<std::vector<Block>> ch;
  void load(int i, std::vector<Block>& out) override { out = ch[i]; }
  void slice(std::vector<Block>& all, size_t per = 150) {
    for (size_t i = 0; i < all.size(); i += per) {
      ch.emplace_back(all.begin() + i, all.begin() + std::min(all.size(), i + per));
      std::string t; for (auto& b : ch.back()) if (b.kind == Block::Heading) { t = b.text; break; }
      if (t.empty()) { t = ch.back()[0].text.substr(0, 40); }
      chapterTitles.push_back(t);
    }
    if (ch.empty()) { ch.push_back({{Block::Para, "(empty)"}}); chapterTitles.push_back("-"); }
  }
};

struct EpubSource : BookSource {
  Zip zip; std::vector<std::string> spine;
  bool init(const std::string& path) {
    if (!zip.open(path)) { error = "not a zip file"; return false; }
    std::string cont, opf;
    if (!zip.read("META-INF/container.xml", cont)) { error = "no container.xml"; return false; }
    size_t rp = cont.find("<rootfile "); std::string opfPath = rp == std::string::npos ? "" : attr(cont.substr(rp, cont.find('>', rp) - rp), "full-path");
    if (!zip.read(opfPath, opf)) { error = "missing OPF"; return false; }
    std::string dir = opfPath.find('/') == std::string::npos ? "" : opfPath.substr(0, opfPath.rfind('/'));
    title = stripTags(tagText(opf, "dc:title"));
    std::vector<std::pair<std::string, std::string>> man;
    for (size_t p = 0; (p = opf.find("<item ", p)) != std::string::npos; p++) {
      std::string t = opf.substr(p, opf.find('>', p) - p); man.push_back({attr(t, "id"), attr(t, "href")});
    }
    // optional nav titles from NCX
    std::string ncx; std::vector<std::pair<std::string, std::string>> navs;
    for (auto& m : man) if (fs::ext(m.second) == "ncx") { zip.read(resolvePath(dir, m.second), ncx); 
      for (size_t p = 0; (p = ncx.find("<navPoint", p)) != std::string::npos; p++) {
        size_t e; std::string lab = stripTags(tagText(ncx, "text", p, &e)); size_t c = ncx.find("<content", p);
        if (c != std::string::npos) navs.push_back({resolvePath(dir, attr(ncx.substr(c, ncx.find('>', c) - c), "src")), lab});
      } }
    for (size_t p = 0; (p = opf.find("<itemref", p)) != std::string::npos; p++) {
      std::string idr = attr(opf.substr(p, opf.find('>', p) - p), "idref");
      for (auto& m : man) if (m.first == idr) {
        std::string full = resolvePath(dir, m.second); spine.push_back(full);
        std::string t; for (auto& n : navs) if (n.first == full) { t = n.second; break; }
        chapterTitles.push_back(t.empty() ? "Section " + std::to_string(spine.size()) : t);
      }
    }
    if (spine.empty()) { error = "empty spine"; return false; }
    return true;
  }
  void load(int i, std::vector<Block>& out) override {
    out.clear(); std::string h; if (!zip.read(spine[i], h)) { out.push_back({Block::Para, "(could not read " + spine[i] + ")"}); return; }
    htmlToBlocks(h, out);
    if (out.empty()) out.push_back({Block::Rule, ""});
  }
};

static std::unique_ptr<BookSource> fb2(const std::string& data) {
  auto s = std::make_unique<BlocksSource>(); std::string d = data;
  s->title = stripTags(tagText(d, "book-title"));
  size_t b = d.find("<body"); if (b != std::string::npos) d = d.substr(b);
  size_t pos = 0; std::string out;
  while ((pos = d.find("<title>", pos)) != std::string::npos) { d.replace(pos, 7, "<h2>"); }
  while ((pos = d.find("</title>")) != std::string::npos) { d.replace(pos, 8, "</h2>"); }
  std::vector<Block> all; htmlToBlocks(d, all);
  s->slice(all); return s;
}

std::unique_ptr<BookSource> openBook(const std::string& path) {
  std::string e = fs::ext(path);
  if (e == "epub") {
    auto s = std::make_unique<EpubSource>();
    if (s->init(path)) { if (s->title.empty()) s->title = fs::base(path); return s; }
    auto f = std::make_unique<BlocksSource>(); f->title = fs::base(path); f->error = s->error;
    std::vector<Block> m{{Block::Heading, "Can't open this EPUB"}, {Block::Para, s->error}}; f->slice(m); return f;
  }
  auto s = std::make_unique<BlocksSource>(); s->title = fs::base(path);
  std::string data; if (!slurp(path, data)) { s->error = "cannot open file"; std::vector<Block> none; s->slice(none); return s; }
  std::vector<Block> all;
  if (e == "fb2") return fb2(fixEnc(data));
  if (e == "html" || e == "htm" || e == "xhtml") { std::string t; htmlToBlocks(fixEnc(data), all, &t); if (!t.empty()) s->title = t; s->slice(all); }
  else if (e == "pdf") {
    std::vector<std::vector<Block>> pages;
    if (!pdfExtract(data, pages) || pages.empty()) {
      s->error = "No extractable text. Convert this PDF with the inky phone app (it renders pages to .ink).";
      std::vector<Block> m{{Block::Heading, "Can't read this PDF"}, {Block::Para, s->error}}; s->slice(m);
    } else for (size_t i = 0; i < pages.size(); i += 8) {
      std::vector<Block> c; for (size_t j = i; j < pages.size() && j < i + 8; j++) { c.insert(c.end(), pages[j].begin(), pages[j].end()); c.push_back({Block::Rule, ""}); }
      s->ch.push_back(c); s->chapterTitles.push_back("Pages " + std::to_string(i + 1) + "\xE2\x80\x93" + std::to_string(std::min(pages.size(), i + 8)));
    }
  } else { plainToBlocks(fixEnc(data), all); s->slice(all); }
  return s;
}

// ---------------- PDF text extraction ----------------
// Walks every stream in file order, inflates FlateDecode content streams and interprets the text operators.
static std::string pdfString(const std::string& s, size_t& i) {  // s[i]=='('
  std::string o; int depth = 0;
  for (; i < s.size(); i++) {
    char c = s[i];
    if (c == '(') { if (depth++) o += c; continue; }
    if (c == ')') { if (--depth == 0) { i++; break; } o += c; continue; }
    if (c == '\\' && i + 1 < s.size()) {
      char n = s[++i];
      if (n == 'n') o += ' '; else if (n == 'r' || n == 't') o += ' '; else if (n == 'b' || n == 'f') {}
      else if (n >= '0' && n <= '7') { int v = 0, k = 0; while (k < 3 && i < s.size() && s[i] >= '0' && s[i] <= '7') { v = v * 8 + (s[i++] - '0'); k++; } i--; o += (char)v; }
      else if (n == '\r' || n == '\n') {} else o += n;
      continue;
    }
    o += c;
  }
  return o;
}
static std::string pdfHex(const std::string& s, size_t& i) {
  std::string o, h; i++;
  while (i < s.size() && s[i] != '>') { if (isxdigit((unsigned char)s[i])) h += s[i]; i++; } i++;
  if (h.size() % 2) h += '0';
  for (size_t k = 0; k < h.size(); k += 2) o += (char)strtol(h.substr(k, 2).c_str(), 0, 16);
  return o;
}
static void contentToText(const std::string& c, std::string& out) {
  std::vector<std::string> ops; std::string pending; double lastY = 1e9;
  std::vector<double> nums;
  size_t i = 0, n = c.size();
  auto emit = [&](const std::string& s) { out += s; };
  while (i < n) {
    char ch = c[i];
    if (isspace((unsigned char)ch)) { i++; continue; }
    if (ch == '%') { while (i < n && c[i] != '\n') i++; continue; }
    if (ch == '(') { pending += pdfString(c, i); continue; }
    if (ch == '<' && i + 1 < n && c[i + 1] != '<') { pending += pdfHex(c, i); continue; }
    if (ch == '[') { i++; continue; }
    if (ch == ']') { i++; continue; }
    if (isdigit((unsigned char)ch) || ch == '-' || ch == '.' || ch == '+') {
      size_t s = i; while (i < n && (isdigit((unsigned char)c[i]) || c[i] == '.' || c[i] == '-' || c[i] == '+')) i++;
      double v = atof(c.substr(s, i - s).c_str()); nums.push_back(v);
      if (v < -180 && !pending.empty() && pending.back() != ' ') pending += ' ';  // TJ kerning gap = space
      continue;
    }
    if (ch == '/') { i++; while (i < n && !isspace((unsigned char)c[i]) && !strchr("/[]()<>{}%", c[i])) i++; nums.clear(); continue; }
    if (ch == '<' || ch == '>' || ch == '{' || ch == '}') { i++; continue; }
    size_t s = i; while (i < n && (isalpha((unsigned char)c[i]) || c[i] == '*' || c[i] == '\'' || c[i] == '"')) i++;
    if (i == s) { i++; continue; }
    std::string op = c.substr(s, i - s);
    if (op == "Tj" || op == "TJ") { emit(pending); }
    else if (op == "'" || op == "\"") { emit("\n"); emit(pending); }
    else if (op == "Td" || op == "TD" || op == "Tm") {
      double y = nums.size() >= 1 ? nums.back() : 0; bool moved = (op == "Tm") ? (y != lastY) : (y != 0);
      if (op == "Tm") lastY = y;
      if (moved) emit("\n"); else if (!out.empty() && out.back() != ' ' && out.back() != '\n') emit(" ");
    }
    else if (op == "T*") emit("\n");
    else if (op == "ET") emit("\n");
    else if (op == "BI") { size_t e = c.find("EI", i); i = e == std::string::npos ? n : e + 2; }
    pending.clear(); nums.clear();
  }
}
static void linesToBlocks(const std::string& t, std::vector<Block>& out) {
  // join lines into paragraphs: a short line (or one ending in sentence punctuation and followed by indent-ish cap) ends a paragraph
  std::vector<std::string> lines; size_t p = 0;
  while (p <= t.size()) { size_t e = t.find('\n', p); if (e == std::string::npos) e = t.size(); std::string l = trim(t.substr(p, e - p)); if (!l.empty()) lines.push_back(l); p = e + 1; }
  size_t maxLen = 0; for (auto& l : lines) maxLen = std::max(maxLen, l.size());
  std::string cur;
  for (auto& l : lines) {
    if (!cur.empty()) { if (cur.back() == '-' && cur.size() > 1 && isalpha((unsigned char)cur[cur.size() - 2])) cur.pop_back(); else cur += ' '; }
    cur += l;
    if (l.size() < maxLen * 0.7) { out.push_back({Block::Para, cur}); cur.clear(); }
  }
  if (!cur.empty()) out.push_back({Block::Para, cur});
}
bool pdfExtract(const std::string& d, std::vector<std::vector<Block>>& pages) {
  size_t p = 0; int good = 0, total = 0;
  while ((p = d.find("stream", p)) != std::string::npos) {
    if (p >= 3 && d.compare(p - 3, 3, "end") == 0) { p += 6; continue; }
    size_t ds = d.rfind("<<", p); std::string dict = ds == std::string::npos ? "" : d.substr(ds, p - ds);
    size_t s = p + 6; if (d[s] == '\r') s++; if (d[s] == '\n') s++;
    size_t e = d.find("endstream", s); if (e == std::string::npos) break;
    p = e + 9;
    if (dict.find("/Image") != std::string::npos || dict.find("/Length1") != std::string::npos || dict.find("/FontFile") != std::string::npos ||
        dict.find("/ObjStm") != std::string::npos || dict.find("/XRef") != std::string::npos || dict.find("/Metadata") != std::string::npos || dict.find("/ICC") != std::string::npos || dict.find("/N ") != std::string::npos) continue;
    std::string body;
    if (dict.find("/FlateDecode") != std::string::npos) { if (!inflateZlib((const uint8_t*)d.data() + s, e - s, body, 8u << 20)) continue; }
    else if (dict.find("/Filter") != std::string::npos) continue;
    else body = d.substr(s, e - s);
    if (body.find("BT") == std::string::npos) continue;
    std::string txt; contentToText(body, txt); total++;
    int printable = 0; for (unsigned char c : txt) if (isprint(c) || c == '\n' || c >= 0xA0) printable++;
    if (txt.size() < 4 || printable < (int)txt.size() * 0.9) continue;
    good++;
    std::vector<Block> pg; linesToBlocks(latin1ToUtf8(txt), pg); pages.push_back(pg);
  }
  return good > 0 && good * 2 >= total;
}
