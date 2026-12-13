#pragma once
// Device settings: a flat JSON object of strings at /inky/settings.json, shared by the firmware and scripts.
#include <string>
#include <map>
namespace settings {
void load();
std::string get(const std::string& k, const std::string& def = "");
int getInt(const std::string& k, int def);
void set(const std::string& k, const std::string& v);   // saved immediately
void remove(const std::string& k);
std::map<std::string, std::string> all();
}
