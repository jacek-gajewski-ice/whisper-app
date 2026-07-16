#!/usr/bin/env bash
# Run `swift test` with the framework search paths required by swift-testing
# on a Command Line Tools-only setup (no Xcode installed).
#
# CLT 26 ships swift-testing at:
#   /Library/Developer/CommandLineTools/Library/Developer/Frameworks/Testing.framework
# and its interop helper at:
#   /Library/Developer/CommandLineTools/Library/Developer/usr/lib/lib_TestingInterop.dylib
#
# Package.swift bakes these paths into linkerSettings, but `swift test`'s
# helper-invocation phase silently no-ops if they aren't ALSO on the cmdline.
# So this wrapper passes them every time. Forward any extra args (e.g.
# `--filter Foo`) verbatim.
set -euo pipefail

CLT_FRAMEWORKS="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
CLT_INTEROP="/Library/Developer/CommandLineTools/Library/Developer/usr/lib"

exec swift test \
  --no-parallel \
  -Xswiftc -F -Xswiftc "$CLT_FRAMEWORKS" \
  -Xlinker -F -Xlinker "$CLT_FRAMEWORKS" \
  -Xlinker -rpath -Xlinker "$CLT_FRAMEWORKS" \
  -Xlinker -rpath -Xlinker "$CLT_INTEROP" \
  "$@"
