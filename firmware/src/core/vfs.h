#pragma once
// Virtual file system rooted at /inky on the SD card. Paths are relative ("decks/x/deck.json"); ".." and absolute
// paths are refused. Files under sys/ and web/ (the "system": scripts, fonts, the web console) come in three layers:
//   1. an SD override   /inky/sys/...            (single files pushed while developing)
//   2. the installed system package   /inky/system/<id>/sys/...   (whole-system updates, see update.h)
//   3. the factory copy built into the firmware
// The first layer that has the file wins, so a fresh card (or "restore factory") still boots. vfs::factoryOnly(true)
// ignores layers 1 and 2 (safe mode's "Run factory scripts"). Writes always go to layer 1.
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
struct Entry { std::string name; bool dir; long size; bool factory; int layer; };   // layer: 0 SD, 1 package, 2 factory
std::vector<Entry> list(const std::string& rel);         // SD entries plus package and factory entries not overridden
bool onSd(const std::string& rel);                       // served from a file on the card (override or package)
std::string locate(const std::string& rel);              // that file's absolute path, or ""
bool overridden(const std::string& rel);                 // an SD override (layer 1) exists
bool layered(const std::string& rel);                    // under sys/ or web/
void setPackage(const std::string& absDir);              // "" = none
const std::string& package();
std::string ext(const std::string& name);                // lowercase, no dot
std::string base(const std::string& path);               // file name without directories
std::string dir(const std::string& path);
void factoryOnly(bool on); bool factoryOnlyMode();

// factory archive (built into the firmware)
const uint8_t* factoryFile(const std::string& rel, size_t* n);
std::vector<std::string> factoryNames();
int restoreFactory(const std::string& prefix = "sys/");  // delete SD overrides under prefix; returns count
int moveOverrides(const std::string& toRel);            // move sys/ and web/ overrides aside (into toRel); returns count
}
bool vfsMkdirs(const std::string& absPath);
