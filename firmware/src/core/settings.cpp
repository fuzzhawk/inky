#include "settings.h"
#include "vfs.h"
#include "log.h"
#include <stdlib.h>
#include <mutex>

namespace settings {
namespace {
std::map<std::string, std::string> g; std::recursive_mutex mu;
std::string esc(const std::string& s) {
  std::string o; for (char c : s) { if (c == '"' || c == '\\') { o += '\\'; o += c; } else if (c == '\n') o += "\\n"; else if ((unsigned char)c < 32) o += ' '; else o += c; }
  return o;
}
void save() {
  std::string s = "{\n"; bool first = true;
  for (auto& kv : g) { if (!first) s += ",\n"; first = false; s += "  \"" + esc(kv.first) + "\": \"" + esc(kv.second) + "\""; }
  s += "\n}\n";
  if (!vfs::write("settings.json", s)) LOGW("settings", "could not save settings.json");
}
// flat {"k": "v", "n": 3, "b": true} only
bool parseStr(const std::string& s, size_t& i, std::string& out) {
  if (s[i] != '"') return false; i++;
  while (i < s.size() && s[i] != '"') { if (s[i] == '\\' && i + 1 < s.size()) { i++; out += s[i] == 'n' ? '\n' : s[i]; } else out += s[i]; i++; }
  i++; return true;
}
}
void load() {
  std::lock_guard<std::recursive_mutex> l(mu); g.clear(); std::string s;
  if (!vfs::read("settings.json", s)) { LOGI("settings", "no settings.json yet, using defaults"); return; }
  size_t i = s.find('{'); if (i == std::string::npos) { LOGW("settings", "settings.json is not an object; ignored"); return; }
  i++;
  while (i < s.size()) {
    while (i < s.size() && (isspace((unsigned char)s[i]) || s[i] == ',')) i++;
    if (i >= s.size() || s[i] == '}') break;
    std::string k, v; if (!parseStr(s, i, k)) { LOGW("settings", "settings.json parse error at %u", (unsigned)i); break; }
    while (i < s.size() && (isspace((unsigned char)s[i]) || s[i] == ':')) i++;
    if (i < s.size() && s[i] == '"') parseStr(s, i, v);
    else { size_t e = s.find_first_of(",}\n", i); v = s.substr(i, e - i); while (!v.empty() && isspace((unsigned char)v.back())) v.pop_back(); i = e; }
    g[k] = v;
  }
  LOGI("settings", "loaded %u settings", (unsigned)g.size());
}
std::string get(const std::string& k, const std::string& def) { std::lock_guard<std::recursive_mutex> l(mu); auto it = g.find(k); return it == g.end() ? def : it->second; }
int getInt(const std::string& k, int def) { std::string v = get(k); return v.empty() ? def : atoi(v.c_str()); }
void set(const std::string& k, const std::string& v) { std::lock_guard<std::recursive_mutex> l(mu); auto it = g.find(k); if (it != g.end() && it->second == v) return; g[k] = v; save(); }
void remove(const std::string& k) { std::lock_guard<std::recursive_mutex> l(mu); if (g.erase(k)) save(); }
std::map<std::string, std::string> all() { std::lock_guard<std::recursive_mutex> l(mu); return g; }
}
