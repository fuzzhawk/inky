#pragma once
#include <string>
#include <vector>
#include <stdint.h>
// Document model shared by the reader and the feed's article view.
struct Block {
  enum Kind : uint8_t { Para, Heading, Rule } kind = Para;
  std::string text;
};
namespace text {
std::string decodeEntities(const std::string& s);
std::string stripTags(const std::string& html);          // inline text, whitespace collapsed
void htmlToBlocks(const std::string& html, std::vector<Block>& out, std::string* title = nullptr);
void plainToBlocks(const std::string& txt, std::vector<Block>& out);
// tiny XML helpers (good enough for RSS/OPF/FB2, not a validating parser)
std::string tagText(const std::string& xml, const char* tag, size_t from = 0, size_t* end = nullptr);
std::string attr(const std::string& tag, const char* name);
std::string trim(const std::string& s);
std::string latin1ToUtf8(const std::string& s);
bool looksUtf8(const std::string& s);
std::string urlDecode(const std::string& s);
std::string resolvePath(const std::string& baseDir, const std::string& rel);
}
