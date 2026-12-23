#pragma once
// A small JSON reader for native code (update manifests, the package state) that must work without Lua.
#include <string>
#include <vector>
#include <map>
#include <memory>

struct JVal {
  enum T { Null, Bool, Num, Str, Arr, Obj } t = Null;
  bool b = false; double n = 0; std::string s; std::vector<JVal> a; std::map<std::string, JVal> o;
  const JVal& operator[](const std::string& k) const;   // missing keys read as null
  std::string str(const std::string& def = "") const { return t == Str ? s : def; }
  double num(double def = 0) const { return t == Num ? n : def; }
  bool truthy() const { return t == Bool ? b : t == Num ? n != 0 : false; }
};
bool jsonParse(const std::string& text, JVal& out, std::string* err = nullptr);
std::string jsonQuote(const std::string& s);
