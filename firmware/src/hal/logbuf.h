#pragma once
#include <string>
#include <mutex>
// small shared ring of recent log lines (used by both HAL implementations)
struct LogBuf {
  std::mutex m; std::string s;
  void add(const char* line) { std::lock_guard<std::mutex> l(m); s += line; s += '\n'; if (s.size() > 8192) s.erase(0, s.size() - 6144); }
  std::string get() { std::lock_guard<std::mutex> l(m); return s; }
};
