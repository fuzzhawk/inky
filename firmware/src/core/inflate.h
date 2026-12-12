#pragma once
#include <string>
#include <stdint.h>
#include <stddef.h>
// raw DEFLATE (RFC 1951) decoder. Returns false on corrupt input.
bool inflateRaw(const uint8_t* src, size_t n, std::string& out, size_t maxOut = 32u << 20);
// zlib wrapper (RFC 1950): skips the 2-byte header
bool inflateZlib(const uint8_t* src, size_t n, std::string& out, size_t maxOut = 32u << 20);
