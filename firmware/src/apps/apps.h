#pragma once
#include "../core/os.h"
App* newLauncher();
App* newLibrary(const std::string& dir = "books", const char* title = "Library");
App* newReader(const std::string& path);
App* newPageImages(const std::string& path);   // .ink pre-rasterised PDF pages
App* newFeed();
App* newMines();
App* newLife();
App* newLab();
App* newVideo(const std::string& path);
App* newTransfer();
App* newSettings();
