#pragma once
#include "../core/text.h"
#include <memory>
// A book = ordered chapters of Blocks, loaded lazily one chapter at a time.
struct BookSource {
  std::string title; std::vector<std::string> chapterTitles; std::string error;
  virtual ~BookSource() {}
  int chapters() const { return (int)chapterTitles.size(); }
  virtual void load(int ch, std::vector<Block>& out) = 0;
};
std::unique_ptr<BookSource> openBook(const std::string& fullPath);
// PDF text extraction (simple fonts only; image/CID PDFs should be converted to .ink by the companion app)
bool pdfExtract(const std::string& data, std::vector<std::vector<Block>>& pages);
