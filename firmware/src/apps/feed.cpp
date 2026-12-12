// Endless world-news feed: RSS/Atom from many sources, interleaved, cached on SD,
// drag-scrolled from a pre-rendered PSRAM strip with fast-waveform frames.
#include "apps.h"
#include "../core/ui.h"
#include "../core/text.h"
#include <thread>
#include <mutex>
#include <atomic>
#include <set>
#include <time.h>
#include <string.h>
#include <algorithm>
#include <random>
#include <math.h>

namespace {
using namespace text;
struct Item { long when = 0; std::string source, title, link, summary; int h = 0; long y = 0; bool again = false; };

const char* DEFAULT_SOURCES =
  "BBC World|https://feeds.bbci.co.uk/news/world/rss.xml\n"
  "Al Jazeera|https://www.aljazeera.com/xml/rss/all.xml\n"
  "Guardian|https://www.theguardian.com/world/rss\n"
  "NPR|https://feeds.npr.org/1004/rss.xml\n"
  "DW|https://rss.dw.com/rdf/rss-en-world\n"
  "France 24|https://www.france24.com/en/rss\n"
  "NYT|https://rss.nytimes.com/services/xml/rss/nyt/World.xml\n"
  "CBC|https://www.cbc.ca/webfeed/rss/rss-world\n"
  "ABC Australia|https://www.abc.net.au/news/feed/52278/rss.xml\n"
  "Sky News|https://feeds.skynews.com/feeds/rss/world.xml\n"
  "UN News|https://news.un.org/feed/subscribe/en/news/all/rss.xml\n"
  "SCMP|https://www.scmp.com/rss/91/feed\n"
  "Euronews|https://www.euronews.com/rss?level=theme&name=news\n"
  "Global Voices|https://globalvoices.org/feed/\n"
  "Japan Times|https://www.japantimes.co.jp/feed/\n"
  "Times of India|https://timesofindia.indiatimes.com/rssfeeds/296589292.cms\n";

static int monthIdx(const char* m) { static const char* M = "JanFebMarAprMayJunJulAugSepOctNovDec"; const char* p = strstr(M, std::string(m, 3).c_str()); return p ? (int)(p - M) / 3 : 0; }
static long timegmPortable(struct tm* t) {
  int y = t->tm_year + 1900, m = t->tm_mon + 1; if (m <= 2) { y--; m += 12; }
  long days = 365L * y + y / 4 - y / 100 + y / 400 + (153 * (m - 3) + 2) / 5 + t->tm_mday - 719469;
  return days * 86400 + t->tm_hour * 3600 + t->tm_min * 60 + t->tm_sec;
}
long parseDate(const std::string& s) {
  struct tm t {}; char mon[4] = {0}; int tz = 0; char sign = '+';
  if (s.size() >= 19 && s[4] == '-') {   // ISO 8601
    sscanf(s.c_str(), "%d-%d-%dT%d:%d:%d", &t.tm_year, &t.tm_mon, &t.tm_mday, &t.tm_hour, &t.tm_min, &t.tm_sec);
    t.tm_year -= 1900; t.tm_mon -= 1; long v = timegmPortable(&t);
    size_t z = s.find_first_of("+-", 19); if (z != std::string::npos) { int hh = 0, mm = 0; sscanf(s.c_str() + z + 1, "%d:%d", &hh, &mm); v -= (s[z] == '-' ? -1 : 1) * (hh * 3600 + mm * 60); }
    return v;
  }
  const char* p = s.c_str(); const char* comma = strchr(p, ','); if (comma) p = comma + 1;
  char zone[8] = {0};
  if (sscanf(p, "%d %3s %d %d:%d:%d %7s", &t.tm_mday, mon, &t.tm_year, &t.tm_hour, &t.tm_min, &t.tm_sec, zone) < 6) return 0;
  t.tm_mon = monthIdx(mon); if (t.tm_year < 100) t.tm_year += 2000; t.tm_year -= 1900;
  long v = timegmPortable(&t);
  if (zone[0] == '+' || zone[0] == '-') { sign = zone[0]; tz = atoi(zone + 1); v -= (sign == '-' ? -1 : 1) * ((tz / 100) * 3600 + (tz % 100) * 60); }
  else if (!strcmp(zone, "EST")) v += 5 * 3600; else if (!strcmp(zone, "EDT")) v += 4 * 3600; else if (!strcmp(zone, "PST")) v += 8 * 3600; else if (!strcmp(zone, "PDT")) v += 7 * 3600;
  return v;
}
static std::string clean(std::string s, size_t max) {
  s = stripTags(decodeEntities(s));   // feeds often double-escape HTML
  for (auto& c : s) if (c == '\t' || c == '\n' || c == '\r') c = ' ';
  if (s.size() > max) { s.resize(max); while (!s.empty() && ((uint8_t)s.back() & 0xC0) == 0x80) s.pop_back(); if (!s.empty() && ((uint8_t)s.back() & 0xC0) == 0xC0) s.pop_back(); s += "\xE2\x80\xA6"; }
  return s;
}
void parseFeed(const std::string& xml, const std::string& source, std::vector<Item>& out) {
  bool atom = xml.find("<entry") != std::string::npos && xml.find("<item") == std::string::npos;
  const char* itag = atom ? "entry" : "item";
  size_t p = 0;
  for (;;) {
    size_t end; std::string body = tagText(xml, itag, p, &end); if (body.empty()) break; p = end;
    Item it; it.source = source;
    it.title = clean(tagText(body, "title"), 300);
    std::string d = tagText(body, "description"); if (d.empty()) d = tagText(body, "summary"); if (d.empty()) d = tagText(body, "content:encoded"); if (d.empty()) d = tagText(body, "content");
    it.summary = clean(d, 420);
    if (atom) { size_t l = body.find("<link"); if (l != std::string::npos) it.link = attr(body.substr(l, body.find('>', l) - l), "href"); }
    else it.link = trim(tagText(body, "link"));
    if (it.link.empty()) it.link = trim(tagText(body, "guid"));
    std::string ds = tagText(body, "pubDate"); if (ds.empty()) ds = tagText(body, "updated"); if (ds.empty()) ds = tagText(body, "published"); if (ds.empty()) ds = tagText(body, "dc:date");
    it.when = parseDate(trim(ds));
    if (it.summary == it.title) it.summary.clear();
    if (!it.title.empty()) out.push_back(it);
  }
}

class Feed : public App {
  std::vector<Item> items; std::set<std::string> seen;
  std::mutex mu; std::vector<Item> incoming; std::atomic<bool> fetching{false}; std::thread worker;
  std::string status; long lastFetch = -100000;
  long scrollY = 0; Canvas strip; long stripTop = -1; bool frameDue = false, dragging = false;
  float vel = 0; int recycled = 0;
  static constexpr int VY = ui::HEADER_H, VH = SCREEN_H - ui::HEADER_H, STRIP_H = VH * 3, PAD = 26;
  std::mt19937 rng{(unsigned)time(nullptr)};

  long contentH() const { return items.empty() ? 0 : items.back().y + items.back().h + 160; }
  void layoutItem(Item& it) {
    int w = SCREEN_W - 2 * PAD;
    int h = 22 + font_small.lineH + 6;
    h += (int)Canvas::wrap(it.title, font_ui_bold, w, 4).size() * (font_ui_bold.lineH + 2);
    if (!it.summary.empty()) h += 8 + (int)Canvas::wrap(it.summary, font_ui, w, 4).size() * (font_ui.lineH + 1);
    it.h = h + 22; it.y = items.empty() ? 0 : items.back().y + items.back().h;
  }
  void add(Item it) { layoutItem(it); items.push_back(std::move(it)); }
  std::string key(const Item& i) { return i.link.empty() ? i.title : i.link; }

  void loadCache() {
    std::string s; if (!fs::read("feed/items.tsv", s)) return;
    size_t p = 0; std::vector<Item> all;
    while (p < s.size()) {
      size_t e = s.find('\n', p); if (e == std::string::npos) e = s.size();
      std::string l = s.substr(p, e - p); p = e + 1;
      Item it; size_t a = 0; std::string f[5]; int k = 0;
      for (; k < 5; k++) { size_t t = l.find('\t', a); f[k] = l.substr(a, t == std::string::npos ? std::string::npos : t - a); if (t == std::string::npos) { k++; break; } a = t + 1; }
      if (k < 5) continue;
      it.when = atol(f[0].c_str()); it.source = f[1]; it.title = f[2]; it.link = f[3]; it.summary = f[4];
      all.push_back(it);
    }
    if (all.size() > 1500) all.erase(all.begin(), all.end() - 1500);
    for (auto& it : all) { seen.insert(key(it)); add(it); }
    if (s.size() > 3u << 20) { std::string keep; for (auto& it : all) keep += std::to_string(it.when) + "\t" + it.source + "\t" + it.title + "\t" + it.link + "\t" + it.summary + "\n"; fs::write("feed/items.tsv", keep); }
  }
  std::vector<std::pair<std::string, std::string>> sources() {
    std::string s; if (!fs::read("feed/sources.txt", s)) { s = DEFAULT_SOURCES; fs::write("feed/sources.txt", s); }
    std::vector<std::pair<std::string, std::string>> v; size_t p = 0;
    while (p < s.size()) { size_t e = s.find('\n', p); if (e == std::string::npos) e = s.size(); std::string l = trim(s.substr(p, e - p)); p = e + 1;
      if (l.empty() || l[0] == '#') continue; size_t b = l.find('|'); if (b == std::string::npos) v.push_back({l, l}); else v.push_back({l.substr(0, b), l.substr(b + 1)}); }
    return v;
  }
  void startFetch() {
    if (fetching) return; fetching = true; lastFetch = hal::millis(); status = "Fetching\xE2\x80\xA6";
    auto srcs = sources(); std::set<std::string> known = seen;
    if (worker.joinable()) worker.join();
    hal::prepareThread(24 * 1024, 0);   // network + XML on core 0; UI stays on core 1
    worker = std::thread([this, srcs, known]() {
      std::vector<std::vector<Item>> per; int ok = 0;
      if (!hal::netEnsure()) { std::lock_guard<std::mutex> l(mu); status = "No Wi-Fi. Set it up in Settings or via the phone app."; fetching = false; return; }
      for (auto& s : srcs) {
        std::string body; int code = hal::httpGet(s.second, body, 1500 * 1024);
        if (code != 200) { hal::log("feed %s -> %d", s.first.c_str(), code); continue; }
        std::vector<Item> got; parseFeed(body, s.first, got); ok++;
        std::vector<Item> fresh; for (auto& it : got) if (!known.count(it.link.empty() ? it.title : it.link)) fresh.push_back(it);
        std::sort(fresh.begin(), fresh.end(), [](const Item& a, const Item& b) { return a.when > b.when; });
        if (!fresh.empty()) per.push_back(fresh);
      }
      // interleave: shuffled source order, round-robin, newest first within a source
      std::mt19937 r((unsigned)time(nullptr)); std::shuffle(per.begin(), per.end(), r);
      std::vector<Item> mixed; bool any = true;
      for (size_t i = 0; any; i++) { any = false; for (auto& v : per) if (i < v.size()) { mixed.push_back(v[i]); any = true; } }
      std::string app; for (auto& it : mixed) app += std::to_string(it.when) + "\t" + it.source + "\t" + it.title + "\t" + it.link + "\t" + it.summary + "\n";
      if (!app.empty()) fs::append("feed/items.tsv", app);
      if (os::cfgInt("wifiBurst", 1)) hal::wifiOff();   // burst fetching: radio off between refills
      std::lock_guard<std::mutex> l(mu);
      for (auto& it : mixed) incoming.push_back(it);
      status = mixed.empty() ? (ok ? "No new stories yet" : "Feeds unreachable") : "";
      fetching = false;
    });
  }
  void recycle() {   // endless: once fresh stories run out, resurface older ones, reshuffled
    size_t n = items.size(); if (n < 10) return;
    std::vector<Item> old(items.begin(), items.begin() + std::min(n - 5, (size_t)60 + recycled % 200));
    std::shuffle(old.begin(), old.end(), rng);
    for (size_t i = 0; i < old.size() && i < 30; i++) { Item it = old[i]; it.again = true; add(it); }
    recycled += 30;
  }
  void renderStrip(long top) {
    if (!strip.data()) strip.resize(SCREEN_W, STRIP_H);
    stripTop = top < 0 ? 0 : top; strip.clear();
    int w = SCREEN_W - 2 * PAD; time_t now = time(nullptr);
    // binary search the first visible item
    size_t lo = 0, hi = items.size();
    while (lo < hi) { size_t m = (lo + hi) / 2; if (items[m].y + items[m].h < stripTop) lo = m + 1; else hi = m; }
    for (size_t i = lo; i < items.size(); i++) {
      const Item& it = items[i]; long y = it.y - stripTop; if (y > STRIP_H) break;
      int yy = (int)y + 22;
      std::string meta = it.source;
      if (it.when > 1500000000 && now > 1600000000) { long a = now - it.when; char b[24]; if (a < 3600) snprintf(b, sizeof b, "%ldm", a / 60); else if (a < 86400) snprintf(b, sizeof b, "%ldh", a / 3600); else snprintf(b, sizeof b, "%ldd", a / 86400); meta += " \xC2\xB7 "; meta += b; }
      if (it.again) meta += " \xC2\xB7 again";
      strip.fillText(meta, PAD, yy + font_small.ascent, font_small); yy += font_small.lineH + 6;
      yy += strip.textBox(it.title, PAD, yy, w, font_ui_bold, 4, BLACK, 2);
      if (!it.summary.empty()) { yy += 8; strip.textBox(it.summary, PAD, yy, w, font_ui, 4, BLACK, 1); }
      strip.fillRect(PAD, (int)(it.y + it.h - stripTop) - 2, w, 2);
    }
    long endY = contentH() - 160 - stripTop;
    if (endY < STRIP_H) {
      std::string msg = fetching ? "Loading more\xE2\x80\xA6" : status.empty() ? "Pull for more" : status;
      strip.textCentered(msg.c_str(), SCREEN_W / 2, (int)endY + 70, font_ui);
    }
  }
  void compose() {   // copy the visible slice of the strip into the framebuffer
    long maxY = std::max(0L, contentH() - VH); if (scrollY > maxY) scrollY = maxY; if (scrollY < 0) scrollY = 0;
    if (stripTop < 0 || scrollY < stripTop || scrollY + VH > stripTop + STRIP_H) renderStrip(scrollY - VH);
    os::fb().blitRows(strip, (int)(scrollY - stripTop), VY, VH);
  }
  void savePos() { size_t i = 0; while (i + 1 < items.size() && items[i].y + items[i].h <= scrollY) i++; os::setCfg("feedPos", std::to_string(i)); }
public:
  const char* title() override { return "Feed"; }
  ~Feed() { if (worker.joinable()) worker.join(); }
  void enter() override {
    if (!items.empty()) return;
    loadCache();
    size_t pos = os::cfgInt("feedPos", 0); if (pos < items.size()) scrollY = items[pos].y;
    if (items.empty() || items.size() - pos < 60) startFetch();
  }
  void exit() override { savePos(); }
  void draw(Canvas& c) override {
    char r[32]; snprintf(r, sizeof r, "%s%d%%", fetching ? "\xE2\x86\xBB " : "", hal::batteryPercent());
    ui::header(c, "Feed", r);
    if (items.empty()) { c.textBox(status.empty() ? "Fetching the first batch of stories\xE2\x80\xA6" : status, 30, 140, 420, font_ui); return; }
    compose();
  }
  void tick() override {
    { std::lock_guard<std::mutex> l(mu);
      if (!incoming.empty()) { bool atEnd = scrollY + VH >= contentH() - 200; for (auto& it : incoming) { seen.insert(key(it)); add(it); } incoming.clear(); stripTop = -1; if (items.size() < 40 || atEnd) os::invalidate(Refresh::Partial); }
    }
    // refill when close to the end
    long remaining = contentH() - (scrollY + VH);
    if (!items.empty() && remaining < 25 * 220 && !fetching) {
      if ((long)hal::millis() - lastFetch > 10 * 60 * 1000) startFetch();
      else if (remaining < 3 * VH) { recycle(); stripTop = -1; }
    }
    if (vel != 0 && !dragging) {   // fling: a few decelerating jumps
      long step = (long)(vel * std::max<uint32_t>(os::lastPushMs(), 60) / 1000.f);
      scrollY -= step; vel *= 0.55f; if (fabsf(vel) < 250) { vel = 0; os::settleLater(250); savePos(); }
      frameDue = true;
    }
    if (frameDue) { frameDue = false; compose(); os::present(Refresh::Fast); if (!dragging && vel == 0) os::settleLater(300); }
  }
  void event(const Event& e) override {
    switch (e.type) {
      case Event::DragStart: dragging = true; vel = 0; break;
      case Event::Drag: scrollY -= e.ddy; frameDue = true; break;
      case Event::DragEnd: dragging = false;
        if (fabsf(e.vy) > 700) vel = std::max(-6000.f, std::min(6000.f, e.vy)); else { os::settleLater(300); savePos(); }
        break;
      case Event::Tap: {
        if (ui::hitBack(e)) { os::back(); return; }
        if (e.y < VY) return;
        long cy = scrollY + e.y - VY;
        for (auto& it : items) if (cy >= it.y && cy < it.y + it.h) { openArticle(it); return; }
        break;
      }
      case Event::Button: case Event::ButtonRepeat:
        if (e.btn == Btn::Down || e.btn == Btn::Right) { scrollY += VH * 85 / 100; savePos(); os::invalidate(Refresh::Partial); }
        if (e.btn == Btn::Up || e.btn == Btn::Left) { scrollY -= VH * 85 / 100; savePos(); os::invalidate(Refresh::Partial); }
        if (e.btn == Btn::Ok) { startFetch(); os::toast("Refreshing"); }
        break;
      default: break;
    }
  }
  static std::string esc(const std::string& s) { std::string o; for (char c : s) { if (c == '<') o += "&lt;"; else if (c == '&') o += "&amp;"; else o += c; } return o; }
  void openArticle(const Item& it) {
    Canvas& c = os::fb(); c.fillRect(60, 360, 360, 80, WHITE); c.strokeRect(60, 360, 360, 80, BLACK, 3);
    c.textCentered("Opening article\xE2\x80\xA6", SCREEN_W / 2, 408, font_ui_bold); os::present(Refresh::Fast);
    std::string html = "<h1>" + esc(it.title) + "</h1><p>" + esc(it.source) + "</p><p>" + esc(it.summary) + "</p><hr>";
    std::string page;
    if (!it.link.empty() && hal::netEnsure() && hal::httpGet(it.link, page, 2u << 20) == 200) {
      std::vector<Block> bl; htmlToBlocks(page, bl); int kept = 0;   // readability-lite: keep prose-length paragraphs
      for (auto& b : bl) if (b.kind == Block::Para && b.text.size() > 80 && b.text.find("cookie") == std::string::npos) { html += "<p>" + esc(b.text) + "</p>"; kept++; }
      if (!kept) html += "<p>(Full text not available offline or behind a paywall.)</p>";
    } else html += "<p>(Offline: showing the feed summary only.)</p>";
    html += "<p>" + esc(it.link) + "</p>";
    fs::remove("feed/.pos/article.html.pos"); fs::write("feed/article.html", html);
    os::launch(newReader("feed/article.html"));
  }
};
}
App* newFeed() { return new Feed(); }
