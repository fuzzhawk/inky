#pragma once
// Virtual file system rooted at /inky on the SD card. Paths are relative ("decks/x/deck.json"); ".." and absolute
// paths are refused. Files under sys/ fall back to the factory copy built into the firmware when the SD card has
// no copy, so a fresh card (or "restore factory scripts") still boots. Set vfs::factoryOnly(true) to ignore SD
// copies of sys/ (safe mode).
#include <string>
#include <vector>
#include <stdint.h>
#include <stddef.h>

namespace vfs {
bool valid(const std::string& rel);
std::string abs(const std::string& rel);                 // SD path (does not check existence)
bool read(const std::string& rel, std::string& out, size_t max = 32u << 20);
bool write(const std::string& rel, const std::string& data);   // atomic (tmp + rename), makes parent dirs
bool append(const std::string& rel, const std::string& data);
bool remove(const std::string& rel);                     // file, or empty directory
bool removeTree(const std::string& rel);
bool rename(const std::string& from, const std::string& to);
bool exists(const std::string& rel);
bool isDir(const std::string& rel);
long size(const std::string& rel);
bool mkdirs(const std::string& rel);
struct Entry { std::string name; bool dir; long size; bool factory; };
std::vector<Entry> list(const std::string& rel);         // SD entries plus factory entries not overridden
bool onSd(const std::string& rel);
std::string ext(const std::string& name);                // lowercase, no dot
std::string base(const std::string& path);               // file name without directories
std::string dir(const std::string& path);
void factoryOnly(bool on); bool factoryOnlyMode();

// factory archive (built into the firmware)
const uint8_t* factoryFile(const std::string& rel, size_t* n);
std::vector<std::string> factoryNames();
int restoreFactory(const std::string& prefix = "sys/");  // delete SD overrides under prefix; returns count
}
bool vfsMkdirs(const std::string& absPath);
