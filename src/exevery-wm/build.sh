#!/usr/bin/env bash
# Builds exevery-wm.exe, the helper that lists and acts on a running app's
# windows and tray icons, for aarch64 Windows with llvm-mingw, from this
# directory only: no Wine header, library or tool.
#
# Copyright 2026 Exevery. LGPL-2.1-or-later.
#
# Usage: build.sh OUT_DIR [LLVM_MINGW_DIR]
#   OUT_DIR/aarch64-windows/exevery-wm.exe
# It imports only user32, advapi32 and the Windows C runtime.
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${1:?usage: build.sh OUT_DIR [LLVM_MINGW_DIR]}"
MINGW="${2:-${EXEVERY_LLVM_MINGW_DIR:?set EXEVERY_LLVM_MINGW_DIR or pass it}}"
mkdir -p "$OUT/aarch64-windows"
OUT="$(cd "$OUT" && pwd)"

CC="$MINGW/bin/aarch64-w64-mingw32-clang"
[ -x "$CC" ] || { echo "no aarch64-w64-mingw32-clang in $MINGW/bin" >&2; exit 1; }

"$CC" -O2 -Wall -Wextra -Wno-unused-parameter -municode \
    "$SRC/exevery-wm.c" -luser32 -ladvapi32 \
    -o "$OUT/aarch64-windows/exevery-wm.exe"
echo "built $OUT/aarch64-windows/exevery-wm.exe"
