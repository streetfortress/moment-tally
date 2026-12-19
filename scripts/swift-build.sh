#!/bin/bash
# `swift build`, plus the linked-SDK stamp the Swift Build backend drops (#408).
#
# Every Mach-O carries LC_BUILD_VERSION: the minimum OS and the SDK the
# binary was linked against. macOS keys its linked-on-or-after behaviour on
# that SDK field. For this app the visible part is the MenuBarExtra popover:
# read as linked before the macOS 26 SDK, it gets the pre-26 material and
# corner radius, and its window stops following a content change while it
# is open — a quick-start row expanding on hover then clips the top and the
# bottom of the menu instead of growing it.
#
# swiftc's link job hands clang the SDK as a sysroot for the linker, not as
# -isysroot, so clang learns the SDK *version* only from SDKROOT in its
# environment. Xcode exports SDKROOT; the Swift Build backend behind
# `swift build` runs the link with a bare PATH, and clang falls back to the
# deployment target — `sdk 14.0`, whatever SDK compiled the code. Observed
# with Xcode 27.2 (swift-driver 1.168, clang 2100.4). Passing -isysroot
# through to clang restores the real version; -Xswiftc reaches the link
# job, and the compile jobs ignore a clang-linker flag.
#
# Usage: scripts/swift-build.sh [swift build arguments]
# bundle-app.sh checks the stamp after its build, so a toolchain that moves
# this quirk fails the bundle instead of shipping a compatibility-mode app.
set -euo pipefail
SDK=$(xcrun --sdk macosx --show-sdk-path)
exec swift build \
    -Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc "$SDK" \
    "$@"
