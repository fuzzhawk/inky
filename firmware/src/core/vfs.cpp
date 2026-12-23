#include "vfs.h"
#include "log.h"
#include "../hal/hal.h"
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <dirent.h>
#include <unistd.h>
#include <algorithm>
#include <map>
#include "factory_data.h"     // generated: kFactory[], kFactorySize (tools/mkfactory.py)

namespace {
bool g_factoryOnly = false; std::string g_pkg;
struct FEntry { const uint8_t* p; size_t n; };
std::map<std::string, FEntry>& factory() {
  static std::map<std::string, FEntry> m; static bool parsed = false;
  if (!parsed) {
    parsed = true; size_t i = 8;   // "INKYFAC1"
    while (i + 6 <= kFactorySize) {
      uint16_t nl = kFactory[i] | kFactory[i + 1] << 8; i += 2; if (!nl || i + nl + 4 > kFactorySize) break;
      std::string name((const char*)kFactory + i, nl); i += nl;
      uint32_t sz = kFactory[i] | kFactory[i + 1] << 8 | kFactory[i + 2] << 16 | (uint32_t)kFactory[i + 3] << 24; i += 4;
      if (i + sz > kFactorySize) break;
      m[name] = {kFactory + i, sz}; i += sz;
    }
  }
  return m;
}
bool sysPath(const std::string& rel) { return rel.compare(0, 4, "sys/") == 0 || rel == "sys" || rel.compare(0, 4, "web/") == 0 || rel == "web"; }
bool statOk(const std::string& a, struct stat* st) { return ::stat(a.c_str(), st) == 0; }
}
bool vfsMkdirs(const std::string& a) {
  std::string cur; size_t i = 0;
  while (i <= a.size()) {
    size_t s = a.find('/', i + 1); cur = a.substr(0, s);
    if (!cur.empty()) mkdir(cur.c_str(), 0775);
    if (s == std::string::npos) break; i = s;
  }
  struct stat st; return stat(a.c_str(), &st) == 0 && S_ISDIR(st.st_mode);
}

namespace vfs {
bool valid(const std::string& r) {
  if (r.empty()) return true;
  if (r[0] == '/' || r.find("..") != std::string::npos || r.find('\\') != std::string::npos || r.find("//") != std::string::npos) return false;
  for (char c : r) if ((unsigned char)c < 32) return false;
  return true;
}
std::string abs(const std::string& rel) { return std::string(hal::fsRoot()) + "/inky" + (rel.empty() ? "" : "/" + rel); }
void factoryOnly(bool on) { g_factoryOnly = on; }
bool factoryOnlyMode() { return g_factoryOnly; }
bool layered(const std::string& rel) { return sysPath(rel); }
void setPackage(const std::string& d) { g_pkg = d; }
const std::string& package() { return g_pkg; }
std::string locate(const std::string& rel) {
  if (!valid(rel) || !hal::sdMounted()) return "";
  bool lay = sysPath(rel); if (lay && g_factoryOnly) return "";
  struct stat st; std::string a = abs(rel); if (statOk(a, &st)) return a;
  if (lay && !g_pkg.empty()) { std::string b = g_pkg + (rel.empty() ? "" : "/" + rel); if (statOk(b, &st)) return b; }
  return "";
}
bool onSd(const std::string& rel) { return !locate(rel).empty(); }
bool overridden(const std::string& rel) {
  if (!valid(rel) || !hal::sdMounted() || (g_factoryOnly && sysPath(rel))) return false;
  struct stat st; return statOk(abs(rel), &st);
}
const uint8_t* factoryFile(const std::string& rel, size_t* n) {
  auto& m = factory(); auto it = m.find(rel); if (it == m.end()) return nullptr; if (n) *n = it->second.n; return it->second.p;
}
std::vector<std::string> factoryNames() { std::vector<std::string> v; for (auto& e : factory()) v.push_back(e.first); return v; }

bool read(const std::string& rel, std::string& out, size_t max) {
  if (!valid(rel)) return false;
  std::string at = locate(rel);
  if (!at.empty()) {
    FILE* f = fopen(at.c_str(), "rb");
    if (f) {
      fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
      if (n >= 0 && (size_t)n <= max) { out.resize(n); bool ok = n == 0 || fread(&out[0], 1, n, f) == (size_t)n; fclose(f); if (ok) return true; }
      else fclose(f);
      LOGW("vfs", "read failed or too large: %s", rel.c_str());
    }
  }
  size_t n; const uint8_t* p = factoryFile(rel, &n);
  if (p && n <= max) { out.assign((const char*)p, n); return true; }
  return false;
}
bool write(const std::string& rel, const std::string& data) {
  if (!valid(rel) || rel.empty() || !hal::sdMounted()) return false;
  std::string a = abs(rel), tmp = a + ".tmp"; vfsMkdirs(a.substr(0, a.rfind('/')));
  FILE* f = fopen(tmp.c_str(), "wb"); if (!f) { LOGW("vfs", "cannot write %s", rel.c_str()); return false; }
  bool ok = fwrite(data.data(), 1, data.size(), f) == data.size(); ok = fclose(f) == 0 && ok;
  if (!ok) { ::remove(tmp.c_str()); LOGW("vfs", "write failed: %s", rel.c_str()); return false; }
  ::remove(a.c_str());
  if (::rename(tmp.c_str(), a.c_str()) != 0) { LOGW("vfs", "rename failed: %s", rel.c_str()); return false; }
  return true;
}
bool append(const std::string& rel, const std::string& data) {
  if (!valid(rel) || rel.empty() || !hal::sdMounted()) return false;
  std::string a = abs(rel); vfsMkdirs(a.substr(0, a.rfind('/')));
  FILE* f = fopen(a.c_str(), "ab"); if (!f) return false;
  bool ok = fwrite(data.data(), 1, data.size(), f) == data.size(); fclose(f); return ok;
}
bool remove(const std::string& rel) {
  if (!valid(rel) || rel.empty()) return false;
  std::string a = abs(rel); struct stat st; if (stat(a.c_str(), &st) != 0) return false;
  return S_ISDIR(st.st_mode) ? rmdir(a.c_str()) == 0 : ::remove(a.c_str()) == 0;
}
bool removeTree(const std::string& rel) {
  if (!valid(rel) || rel.empty()) return false;
  for (auto& e : list(rel)) if (e.layer == 0) { std::string p = rel + "/" + e.name; if (e.dir) removeTree(p); else remove(p); }
  return remove(rel);
}
bool rename(const std::string& from, const std::string& to) {
  if (!valid(from) || !valid(to) || from.empty() || to.empty()) return false;
  std::string b = abs(to); vfsMkdirs(b.substr(0, b.rfind('/'))); ::remove(b.c_str());
  return ::rename(abs(from).c_str(), b.c_str()) == 0;
}
bool exists(const std::string& rel) {
  if (onSd(rel)) return true;
  if (factoryFile(rel, nullptr)) return true;
  std::string pre = rel + "/"; for (auto& e : factory()) if (e.first.compare(0, pre.size(), pre) == 0) return true;
  return false;
}
bool isDir(const std::string& rel) {
  std::string at = locate(rel); if (!at.empty()) { struct stat st; if (stat(at.c_str(), &st) == 0 && S_ISDIR(st.st_mode)) return true; if (!sysPath(rel)) return false; }
  std::string pre = rel.empty() ? "" : rel + "/"; for (auto& e : factory()) if (e.first.compare(0, pre.size(), pre) == 0 && e.first != rel) return true;
  return false;
}
long size(const std::string& rel) {
  std::string at = locate(rel); if (!at.empty()) { struct stat st; if (stat(at.c_str(), &st) == 0) return st.st_size; }
  size_t n; return factoryFile(rel, &n) ? (long)n : -1;
}
bool mkdirs(const std::string& rel) { return valid(rel) && hal::sdMounted() && vfsMkdirs(abs(rel)); }
std::vector<Entry> list(const std::string& rel) {
  std::vector<Entry> out; if (!valid(rel)) return out;
  auto have = [&](const std::string& n) { for (auto& o : out) if (o.name == n) return true; return false; };
  auto scan = [&](const std::string& dirAbs, int layer) {
    if (DIR* d = opendir(dirAbs.c_str())) {
      while (dirent* e = readdir(d)) {
        std::string n = e->d_name; if (n == "." || n == ".." || have(n)) continue;
        if (n.size() > 5 && (n.compare(n.size() - 5, 5, ".part") == 0)) continue;
        std::string full = dirAbs + "/" + n; struct stat st; bool isd = false; long sz = 0;
        if (stat(full.c_str(), &st) == 0) { isd = S_ISDIR(st.st_mode); sz = st.st_size; }
        out.push_back({n, isd, sz, false, layer});
      }
      closedir(d);
    }
  };
  bool lay = sysPath(rel + "/");
  if (hal::sdMounted() && !(g_factoryOnly && lay)) {
    scan(abs(rel), 0);
    if (lay && !g_pkg.empty()) scan(g_pkg + (rel.empty() ? "" : "/" + rel), 1);
  }
  std::string pre = rel.empty() ? "" : rel + "/";
  for (auto& e : factory()) {
    if (e.first.compare(0, pre.size(), pre) != 0) continue;
    std::string rest = e.first.substr(pre.size()); size_t sl = rest.find('/');
    std::string n = sl == std::string::npos ? rest : rest.substr(0, sl);
    if (!have(n)) out.push_back({n, sl != std::string::npos, sl == std::string::npos ? (long)e.second.n : 0, true, 2});
  }
  std::sort(out.begin(), out.end(), [](const Entry& a, const Entry& b) { return a.dir != b.dir ? a.dir : a.name < b.name; });
  return out;
}
std::string ext(const std::string& name) {
  size_t d = name.find_last_of('.'), s = name.find_last_of('/');
  if (d == std::string::npos || (s != std::string::npos && d < s)) return "";
  std::string e = name.substr(d + 1); for (char& c : e) c = tolower(c); return e;
}
std::string base(const std::string& p) { size_t s = p.find_last_of('/'); return s == std::string::npos ? p : p.substr(s + 1); }
std::string dir(const std::string& p) { size_t s = p.find_last_of('/'); return s == std::string::npos ? "" : p.substr(0, s); }
int restoreFactory(const std::string& prefix) {
  int n = 0;
  for (auto& name : factoryNames()) if (name.compare(0, prefix.size(), prefix) == 0 && overridden(name)) { if (remove(name)) n++; }
  LOGW("vfs", "restored factory copies: removed %d SD overrides under %s", n, prefix.c_str());
  return n;
}
int moveOverrides(const std::string& to) {
  int n = 0;
  for (const char* top : {"sys", "web"}) {
    struct stat st; if (!statOk(abs(top), &st) || !S_ISDIR(st.st_mode)) continue;
    int files = 0; std::vector<std::string> stack{top};
    while (!stack.empty()) { std::string d = stack.back(); stack.pop_back(); for (auto& e : list(d)) if (e.layer == 0) { if (e.dir) stack.push_back(d + "/" + e.name); else files++; } }
    vfsMkdirs(abs(to));
    if (::rename(abs(top).c_str(), abs(to + "/" + top).c_str()) == 0) { n += files; LOGW("vfs", "moved %d override file(s) from %s/ to %s/%s/", files, top, to.c_str(), top); }
    else LOGW("vfs", "could not move the %s/ overrides aside", top);
  }
  return n;
}
}
