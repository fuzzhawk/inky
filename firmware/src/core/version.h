#pragma once
// One place for the firmware's identity. INKY_API is the native API level that system packages are written
// against: a package whose manifest asks for a higher level is refused. Raise it when api.cpp gains functions
// that sys/ scripts rely on; never remove a function a released level had.
#ifndef INKY_BUILD
#define INKY_BUILD ""
#endif
#ifndef INKY_SEQ
#define INKY_SEQ ""            // CI run number: orders builds (local builds: 0)
#endif
#ifndef INKY_NATIVE
#define INKY_NATIVE ""         // fingerprint of the native sources (CI): same value = no firmware update needed
#endif
#ifndef INKY_VARIANT
#ifdef INKY_SIM
#define INKY_VARIANT "sim"
#else
#define INKY_VARIANT "x4pro"
#endif
#endif
#define INKY_VERSION "3.0.0"
#define INKY_API 3
