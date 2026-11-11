#!/usr/bin/env bash
# Run `swift test` with the framework search paths required by swift-testing
# on a Command Line Tools-only setup (no Xcode installed).
#
# CLT 26 ships swift-testing at:
#   /Library/Developer/CommandLineTools/Library/Developer/Frameworks/Testing.framework
# and its interop helper at:
#   /Library/Developer/CommandLineTools/Library/Developer/usr/lib/lib_TestingInterop.dylib
#
# Package.swift only adds the framework search path for compiling; the linker
# and runtime paths have to come from the command line, or `swift test`
# silently runs nothing. The `@Test` / `#expect` macro plugin lives in a
# `testing/` subdirectory that SwiftPM's default build system doesn't search,
# so that is passed explicitly too. Forward any extra args (e.g.
# `--filter Foo`) verbatim.
set -euo pipefail

source "$(dirname "$0")/clt-sdk.sh"

CLT_FRAMEWORKS="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
CLT_INTEROP="/Library/Developer/CommandLineTools/Library/Developer/usr/lib"
CLT_TESTING_PLUGINS="/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"

exec swift test \
  --no-parallel \
  -Xswiftc -plugin-path -Xswiftc "$CLT_TESTING_PLUGINS" \
  -Xswiftc -F -Xswiftc "$CLT_FRAMEWORKS" \
  -Xlinker -F -Xlinker "$CLT_FRAMEWORKS" \
  -Xlinker -rpath -Xlinker "$CLT_FRAMEWORKS" \
  -Xlinker -rpath -Xlinker "$CLT_INTEROP" \
  "$@"
