# PlatformIO pre-build step: pack firmware/lua into src/core/factory_data.h
import os, subprocess, sys
Import("env")  # noqa: F821  (provided by PlatformIO)
proj = env.subst("$PROJECT_DIR")  # noqa: F821
subprocess.check_call([sys.executable, os.path.join(proj, "..", "tools", "mkfactory.py"),
                       os.path.join(proj, "lua"), os.path.join(proj, "src", "core", "factory_data.h")])
