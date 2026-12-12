// Reflowing book reader (EPUB, FB2, HTML, TXT/MD, text PDFs) + pre-rendered page viewer (.ink)
#include "apps.h"
#include "books.h"
#include "../core/ui.h"
#include <stdio.h>
#include <string.h>

namespace {
constexpr int MX = 30, TOP = 28, FOOT = 44;
struct Line { int block; uint32_t start, end; int16_t y; uint16_t page; };

// wrap one block into (start,end) byte ranges
static void wrapRanges(const std::string& t, const Font& f, int maxW, std::vector<std::pair<uint32_t, uint32_t>>& out) {
  size_t i = 0, n = t.size(); int sp = Canvas::measureText(" ", f);
  while (i < n) {
    while (i < n && t[i] == ' ') i++; if (i >= n) break;
    size_t ls = i, le = i; int w = 0;
    while (i < n) {
      size_t j = i; while (j < n && t[j] != ' ') j++;
      int ww = Canvas::measureText(t.c_str() + i, f, (int)(j - i));
      int add = (le > ls ? sp : 0) + ww;
      if (w + add > maxW) {
        if (le == ls) {   // single word longer than the line: hard break
          size_t k = i; int acc = 0;
          while (k < j) { const char* q = t.c_str() + k; const char* q0 = q; utf8Next(q); int cw = Canvas::measureText(q0, f, (int)(q - q0)); if (acc + cw > maxW && k > i) break; acc += cw; k += q - q0; }
          le = k; i = k;
        }
        break;
      }
      w += add; le = j; i = j; while (i < n && t[i] == ' ') i++;
    }
    out.push_back({(uint32_t)ls, (uint32_t)le});
  }
}

class Reader : public App {
  std::string path, posPath; std::unique_ptr<BookSource> book;
  int chapter = 0, page = 0, pagesInCh = 1; std::vector<Block> blocks; std::vector<Line> lines;
  bool menu = false; ui::ListView toc; int big = 0; int turns = 0;
  const Font& body() { return big ? font_body_lg : font_body; }
  void paginate() {
    lines.clear(); const int maxW = SCREEN_W - 2 * MX, bottom = SCREEN_H - FOOT;
    int y = TOP, pg = 0; std::vector<std::pair<uint32_t, uint32_t>> rs;
    for (int b = 0; b < (int)blocks.size(); b++) {
      const Block& bl = blocks[b];
      if (bl.kind == Block::Rule) { if (y + 30 > bottom) { pg++; y = TOP; } lines.push_back({b, 0, 0, (int16_t)y, (uint16_t)pg}); y += 30; continue; }
      const Font& f = bl.kind == Block::Heading ? font_title : body();
      int lh = f.lineH + (bl.kind == Block::Heading ? 2 : 4);
      if (bl.kind == Block::Heading && y > TOP) y += lh / 2;
      rs.clear(); wrapRanges(bl.text, f, maxW, rs);
      for (auto& r : rs) {
        if (y + lh > bottom) { pg++; y = TOP; }
        lines.push_back({b, r.first, r.second, (int16_t)y, (uint16_t)pg}); y += lh;
      }
      y += bl.kind == Block::Heading ? lh / 2 : lh / 3;
    }
    pagesInCh = pg + 1;
  }
  void loadChapter(int ch, bool atEnd = false) {
    chapter = ch; book->load(ch, blocks); paginate(); page = atEnd ? pagesInCh - 1 : 0;
  }
  void savePos() {
    int b = 0; uint32_t off = 0; for (auto& l : lines) if (l.page == page) { b = l.block; off = l.start; break; }
    char buf[64]; snprintf(buf, sizeof buf, "%d %d %u %d", chapter, b, off, big); fs::write(posPath, buf);
  }
  void next() { if (page + 1 < pagesInCh) page++; else if (chapter + 1 < book->chapters()) loadChapter(chapter + 1); else { os::toast("End of book"); return; } turn(); }
  void prev() { if (page > 0) page--; else if (chapter > 0) loadChapter(chapter - 1, true); else return; turn(); }
  void turn() { savePos(); os::invalidate(Refresh::Partial); }
public:
  Reader(const std::string& p) : path(p) {
    std::string base = fs::base(p); std::string dir = p.substr(0, p.size() - base.size());
    posPath = dir + ".pos/" + base + ".pos";
  }
  const char* title() override { return "Reader"; }
  bool wantsBackButton() override { return true; }
  void enter() override {
    if (book) return;
    book = openBook(os::path(path));
    int ch = 0, b = 0, bg = 0; unsigned off = 0; std::string s;
    if (fs::read(posPath, s)) sscanf(s.c_str(), "%d %d %u %d", &ch, &b, &off, &bg);
    big = os::cfgInt("bigText", bg);
    if (ch >= book->chapters()) ch = 0;
    loadChapter(ch);
    for (auto& l : lines) if (l.block > b || (l.block == b && l.end > off)) { page = l.page; break; }
    toc.y0 = ui::HEADER_H; toc.rowH = 60; toc.count = book->chapters();
    toc.drawRow = [this](Canvas& c, int i, int x, int y, int w, int h, bool sel) {
      if (i == chapter) c.fillRect(0, y, 8, h - 1);
      std::string t = book->chapterTitles[i]; auto ls = Canvas::wrap(t, font_ui, w - 60, 1);
      c.fillText(ls.empty() ? "" : ls[0], 24, y + 38, sel ? font_ui_bold : font_ui);
    };
    toc.onPick = [this](int i) { menu = false; loadChapter(i); turn(); };
  }
  void exit() override { savePos(); }
  void draw(Canvas& c) override {
    if (menu) {
      ui::header(c, book->title.c_str(), "Aa");
      toc.draw(c); return;
    }
    for (auto& l : lines) {
      if (l.page != page) continue;
      const Block& b = blocks[l.block];
      if (b.kind == Block::Rule) { c.hline(SCREEN_W / 2 - 40, l.y + 15, 80); continue; }
      const Font& f = b.kind == Block::Heading ? font_title : body();
      c.fillText(b.text.substr(l.start, l.end - l.start), MX, l.y + f.ascent, f);
    }
    // footer
    int fy = SCREEN_H - 16;
    std::string ct = book->chapterTitles.empty() ? "" : book->chapterTitles[chapter];
    auto tl = Canvas::wrap(ct, font_small, SCREEN_W - 170, 1);
    c.fillText(tl.empty() ? "" : tl[0], MX, fy, font_small);
    char b[48]; snprintf(b, sizeof b, "%d/%d \xC2\xB7 %d/%d", page + 1, pagesInCh, chapter + 1, book->chapters());
    c.fillText(b, SCREEN_W - MX - Canvas::measureText(b, font_small), fy, font_small);
    int pw = SCREEN_W - 2 * MX; int done = book->chapters() ? (int)((chapter + (page + 1.0f) / pagesInCh) * pw / book->chapters()) : 0;
    c.hline(MX, SCREEN_H - 34, pw); c.fillRect(MX, SCREEN_H - 36, done, 3);
  }
  void event(const Event& e) override {
    if (menu) {
      if (ui::hitBack(e) || (e.type == Event::Button && e.btn == Btn::Back)) { menu = false; os::invalidate(Refresh::Full); return; }
      if (e.type == Event::Tap && e.y < ui::HEADER_H && e.x > SCREEN_W - 100) {
        big = !big; os::setCfg("bigText", big ? "1" : "0");
        int b = 0; uint32_t off = 0; for (auto& l : lines) if (l.page == page) { b = l.block; off = l.start; break; }
        paginate(); page = 0; for (auto& l : lines) if (l.block > b || (l.block == b && l.end > off)) { page = l.page; break; }
        menu = false; os::invalidate(Refresh::Full); return;
      }
      toc.sel = chapter == toc.sel ? toc.sel : toc.sel; toc.event(e); return;
    }
    switch (e.type) {
      case Event::Tap:
        if (e.y < 110 && e.x > SCREEN_W / 3 && e.x < 2 * SCREEN_W / 3) { menu = true; toc.sel = chapter; os::invalidate(Refresh::Partial); return; }
        if (e.y < 110 && e.x < 100) { os::back(); return; }
        if (e.x < SCREEN_W / 3) prev(); else next();
        break;
      case Event::DragEnd: if (abs(e.dx) > 50 && abs(e.dx) > abs(e.dy)) { if (e.dx < 0) next(); else prev(); } break;
      case Event::Button:
        if (e.btn == Btn::Right || e.btn == Btn::Down) next();
        else if (e.btn == Btn::Left || e.btn == Btn::Up) prev();
        else if (e.btn == Btn::Ok) { menu = true; toc.sel = chapter; os::invalidate(Refresh::Partial); }
        else if (e.btn == Btn::Back) os::back();
        break;
      default: break;
    }
  }
};

// ---- .ink: pages pre-rendered by the phone app (PDF/comics). Header: "INKP" u16 ver u16 w u16 h u16 bpp u32 count ----
class PageImages : public App {
  std::string path; FILE* f = nullptr; int w = 0, h = 0, count = 0, page = 0, bpp = 1;
  std::string posPath;
public:
  PageImages(const std::string& p) : path(p) { posPath = p + ".pos"; }
  ~PageImages() { if (f) fclose(f); }
  const char* title() override { return "Pages"; }
  void enter() override {
    if (f) return; f = fopen(os::path(path).c_str(), "rb"); if (!f) return;
    uint8_t hd[16]; if (fread(hd, 1, 16, f) != 16 || memcmp(hd, "INKP", 4)) { fclose(f); f = nullptr; return; }
    w = hd[6] | hd[7] << 8; h = hd[8] | hd[9] << 8; bpp = hd[10] | hd[11] << 8; count = hd[12] | hd[13] << 8 | hd[14] << 16 | hd[15] << 24;
    std::string s; if (fs::read(posPath, s)) page = atoi(s.c_str()); if (page >= count) page = 0;
  }
  void draw(Canvas& c) override {
    if (!f) { ui::header(c, "Pages"); c.textBox("Not a valid .ink file.", 30, 120, 420, font_ui); return; }
    size_t sz = (size_t)((w + 7) / 8) * h; std::string buf(sz, '\0');
    fseek(f, 16 + (long)sz * page, SEEK_SET); if (fread(&buf[0], 1, sz, f) != sz) return;
    c.drawBitmap((SCREEN_W - w) / 2, (SCREEN_H - h) / 2, (const uint8_t*)buf.data(), w, h);
    char b[32]; snprintf(b, sizeof b, " %d / %d ", page + 1, count);
    int tw = Canvas::measureText(b, font_small); c.fillRect(SCREEN_W - tw - 6, SCREEN_H - 22, tw + 6, 22, WHITE); c.fillText(b, SCREEN_W - tw - 4, SCREEN_H - 6, font_small);
  }
  void go(int d) { int p = page + d; if (p < 0 || p >= count) return; page = p; fs::write(posPath, std::to_string(page)); os::invalidate(Refresh::Partial); }
  void event(const Event& e) override {
    if (e.type == Event::Tap) { if (e.y < 90 && e.x < 100) os::back(); else go(e.x < SCREEN_W / 3 ? -1 : 1); }
    if (e.type == Event::DragEnd && abs(e.dx) > 50) go(e.dx < 0 ? 1 : -1);
    if (e.type == Event::Button || e.type == Event::ButtonRepeat) { if (e.btn == Btn::Right || e.btn == Btn::Down) go(1); if (e.btn == Btn::Left || e.btn == Btn::Up) go(-1); }
  }
};

// ---- library / file browser ----
class Library : public App {
  std::string dir, root, name; std::vector<fs::Entry> items; ui::ListView lv;
public:
  Library(const std::string& d, const char* t) : dir(d), root(d), name(t) {}
  const char* title() override { return name.c_str(); }
  bool wantsBackButton() override { return true; }
  void refresh() {
    fs::mkdirs(dir); items.clear();
    for (auto& e : fs::list(dir)) { std::string x = fs::ext(e.name); if (e.dir || x == "epub" || x == "txt" || x == "md" || x == "pdf" || x == "fb2" || x == "html" || x == "htm" || x == "ink" || x == "ivid") items.push_back(e); }
    lv.count = (int)items.size();
  }
  void enter() override {
    refresh(); lv.rowH = 76;
    lv.drawRow = [this](Canvas& c, int i, int x, int y, int w, int h, bool sel) {
      auto& e = items[i]; std::string x2 = e.dir ? "folder" : fs::ext(e.name);
      c.roundRect(16, y + 14, 64, 46, 6, BLACK, sel); c.textCentered(x2.c_str(), 48, y + 43, font_small, sel ? WHITE : BLACK);
      std::string nm = e.dir ? e.name : e.name.substr(0, e.name.size() - x2.size() - 1);
      auto ls = Canvas::wrap(nm, font_ui, w - 120, 1);
      c.fillText(ls.empty() ? "" : ls[0], 96, y + 34, sel ? font_ui_bold : font_ui);
      char b[32]; if (!e.dir) { snprintf(b, sizeof b, "%.1f MB", e.size / 1048576.0); if (e.size < 1048576) snprintf(b, sizeof b, "%ld KB", e.size / 1024); c.fillText(b, 96, y + 60, font_small); }
    };
    lv.onPick = [this](int i) {
      auto& e = items[i]; std::string p = dir + "/" + e.name;
      if (e.dir) { dir = p; lv.sel = 0; refresh(); os::invalidate(Refresh::Partial); } else os::openFile(p);
    };
    lv.onHold = [this](int i) { os::toast(items[i].name); };
  }
  void draw(Canvas& c) override {
    ui::header(c, dir == root ? name.c_str() : fs::base(dir).c_str());
    if (items.empty()) { c.textBox("Nothing here yet. Open Transfer on the device and send files from the inky phone app, or copy them to /" + root + " on the SD card.", 30, 120, 420, font_ui); return; }
    lv.draw(c);
  }
  void up() { if (dir == root) os::back(); else { dir = dir.substr(0, dir.rfind('/')); lv.sel = 0; refresh(); os::invalidate(Refresh::Partial); } }
  void event(const Event& e) override {
    if (ui::hitBack(e) || (e.type == Event::Button && e.btn == Btn::Back)) { up(); return; }
    lv.event(e);
  }
};
}
App* newReader(const std::string& p) { return new Reader(p); }
App* newPageImages(const std::string& p) { return new PageImages(p); }
App* newLibrary(const std::string& d, const char* t) { return new Library(d, t); }
