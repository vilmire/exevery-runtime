#!/usr/bin/env bash
# Builds mtld3d's Windows half (d3d9.dll and mtld3d.dll, ARM64X and i386, and
# d3d8.dll, i386 alone: Direct3D 8 was never 64-bit) the way its Makefile's
# `windows-i686` and `windows-arm64x` do at v0.21.0 with PROD=1. No Microsoft CRT or SDK is involved: the C runtime and import
# libraries are llvm-mingw's, ntdll's import library is Wine's own.
#
# usage: build-mtld3d-windows.sh <mtld3d source> <Wine tree with its link libraries> <output directory>
#
# Needs EXEVERY_MTLD3D_RUST (a Rust toolchain directory of version
# MTLD3D_RUST_VERSION with the three Windows targets) and
# EXEVERY_LLVM_MINGW_DIR. Builds offline: the crates have to be in cargo's cache.
# Leaves <output>/{aarch64-windows,i386-windows}/{d3d9,mtld3d}.dll and
# <output>/i386-windows/d3d8.dll, all marked as Wine builtins.
set -euo pipefail

MTLD3D_RUST_VERSION="${MTLD3D_RUST_VERSION:-1.100.0}"
# What Wine's own d3d9 says (mtld3d's Makefile, D3D_FILE_VERSION).
D3D_FILE_VERSION="5.3.1.904"

die() { echo "error: $*" >&2; exit 1; }

[ $# = 3 ] || die "usage: $0 <mtld3d source> <wine tree> <output directory>"
SRC="$(cd "$1" && pwd)"; WINE="$(cd "$2" && pwd)"; mkdir -p "$3"; OUT="$(cd "$3" && pwd)"
RUST="${EXEVERY_MTLD3D_RUST:?set EXEVERY_MTLD3D_RUST to the directory of the Rust $MTLD3D_RUST_VERSION toolchain}"
MINGW="${EXEVERY_LLVM_MINGW_DIR:?set EXEVERY_LLVM_MINGW_DIR}"

[ -x "$RUST/bin/cargo" ] && [ -x "$RUST/bin/rustc" ] || die "EXEVERY_MTLD3D_RUST=$RUST has no bin/cargo and bin/rustc"
[ "$("$RUST/bin/rustc" --version | awk '{print $2}')" = "$MTLD3D_RUST_VERSION" ] \
  || die "EXEVERY_MTLD3D_RUST is $("$RUST/bin/rustc" --version), not Rust $MTLD3D_RUST_VERSION"
for t in i686-pc-windows-msvc aarch64-pc-windows-msvc arm64ec-pc-windows-msvc; do
  [ -d "$RUST/lib/rustlib/$t/lib" ] || die "Rust $MTLD3D_RUST_VERSION at $RUST lacks the target $t"
done
for f in bin/clang bin/clang++ bin/lld-link bin/llvm-ar bin/llvm-rc bin/llvm-readobj \
         i686-w64-mingw32/lib/dllcrt2.o aarch64-w64-mingw32/lib/dllcrt2.o; do
  [ -e "$MINGW/$f" ] || die "EXEVERY_LLVM_MINGW_DIR=$MINGW has no $f"
done
"$MINGW/bin/llvm-readobj" --file-headers "$MINGW/aarch64-w64-mingw32/lib/dllcrt2.o" | grep IMAGE_FILE_MACHINE_ARM64EC >/dev/null \
  || die "llvm-mingw's aarch64 sysroot has no ARM64EC half (20260826 or newer has)"
# LLD 22 gives both views of an ARM64X image the ARM64 TLS directory.
lld_major="$("$MINGW/bin/lld-link" --version | sed -n 's/.*LLD \([0-9]*\)\..*/\1/p')"
[ "${lld_major:-0}" -ge 23 ] || die "llvm-mingw's lld-link is LLD ${lld_major:-unknown}; ARM64X needs 23 or newer"
for f in bin/winebuild lib/wine/i386-windows/libntdll.a lib/wine/i386-windows/libwinecrt0.a \
         lib/wine/aarch64-windows/libntdll.a lib/wine/aarch64-windows/libwinecrt0.a; do
  [ -e "$WINE/$f" ] || die "the Wine tree $WINE has no $f"
done

# lld-link and llvm-lib by name, without putting llvm-mingw's clang in front
# of the Mac compiler that build scripts and proc macros need.
TOOLS="$OUT/tools"; mkdir -p "$TOOLS"
ln -sf "$MINGW/bin/lld-link" "$TOOLS/lld-link"
ln -sf "$MINGW/bin/llvm-ar" "$TOOLS/llvm-lib"
export PATH="$RUST/bin:$TOOLS:/usr/bin:/bin:/usr/sbin:/sbin"
export RUSTC="$RUST/bin/rustc" WINE_SDK="$WINE" LLVM_MINGW="$MINGW" LLVM_AR="$MINGW/bin/llvm-ar"
export CFLAGS="-DNDEBUG ${MTLD3D_CFLAGS:-}" CXXFLAGS="-DNDEBUG ${MTLD3D_CFLAGS:-}"
for t in i686 aarch64 arm64ec; do
  export "CC_${t}_pc_windows_msvc=$MINGW/bin/clang" "CXX_${t}_pc_windows_msvc=$MINGW/bin/clang++"
done
export CXXFLAGS_arm64ec_pc_windows_msvc="-include $SRC/windows/snmalloc_arm64ec.h"

# Path prefixes for panic messages. As --config, which adds to the rustflags of
# windows/.cargo/config.toml: RUSTFLAGS would replace them, target-cpu included.
remap="[\"--remap-path-prefix=$HOME=/exevery/home\",\"--remap-path-prefix=$SRC=/exevery/mtld3d\"]"
for arch in i686 aarch64 arm64ec; do
  target="$arch-pc-windows-msvc"
  for crate in mtld3d d3d9 d3d8; do
    [ "$crate" != d3d8 ] || [ "$arch" = i686 ] || continue
    ( cd "$SRC/windows" && cargo rustc --offline --locked --profile production --target "$target" \
        --config "target.$target.rustflags=$remap" -p "$crate" --crate-type staticlib )
  done
done

T="$SRC/windows/target"
mkdir -p "$OUT/i386-windows" "$OUT/aarch64-windows" "$OUT/link"
# From inside windows/: llvm-rc takes a path that starts with / for an option.
for dll in d3d9 d3d8; do
  ( cd "$SRC/windows" && "$MINGW/bin/llvm-rc" "-DD3D_FILE_VERSION=${D3D_FILE_VERSION//./,}" "-DD3D_FILE_VERSION_STR=\"$D3D_FILE_VERSION\"" \
    "-DD3D_FILE_NAME=\"$dll.dll\"" -FO "$OUT/link/$dll.res" version.rc )
done

link_i686() { # <name> <def> [resource]
  local crt="$MINGW/i686-w64-mingw32/lib" libs=() l
  for l in mingw32 mingwex ucrt gdi32 advapi32 user32 kernel32 mincore ws2_32 userenv bcrypt dbghelp synchronization; do
    libs+=("$crt/lib$l.a")
  done
  lld-link -lldmingw /dll /machine:x86 /nodefaultlib /opt:ref,icf /largeaddressaware /Brepro \
    /entry:DllMainCRTStartup "/def:$SRC/windows/$2" /debug "/pdb:$OUT/link/$1-i386.pdb" /pdbaltpath:%_PDB% \
    "/out:$OUT/i386-windows/$1.dll" "$crt/dllcrt2.o" "$T/i686-pc-windows-msvc/production/$1.lib" ${3:+"$3"} "${libs[@]}" \
    "$("$MINGW/bin/clang" --target=i686-w64-mingw32 -print-libgcc-file-name)" "$WINE/lib/wine/i386-windows/libntdll.a"
}
link_arm64x() { # <name> <def> [resource]
  local crt="$MINGW/aarch64-w64-mingw32/lib" libs=() l
  for l in mingw32 mingwex ucrt kernel32 mincore user32 advapi32 gdi32 ws2_32 userenv bcrypt dbghelp; do
    libs+=("$crt/lib$l.a")
  done
  lld-link -lldmingw /dll /machine:arm64x /nodefaultlib /opt:ref,icf /Brepro \
    /entry:DllMainCRTStartup "/def:$SRC/windows/$2" "/defarm64native:$SRC/windows/$2" \
    /debug "/pdb:$OUT/link/$1-arm64x.pdb" /pdbaltpath:%_PDB% "/out:$OUT/aarch64-windows/$1.dll" "$crt/dllcrt2.o" \
    "$T/aarch64-pc-windows-msvc/production/$1.lib" "$T/arm64ec-pc-windows-msvc/production/$1.lib" ${3:+"$3"} "${libs[@]}" \
    "$WINE/lib/wine/aarch64-windows/libntdll.a"
}
link_i686 mtld3d shim/mtld3d.def
link_i686 d3d9 d3d9/d3d9.def "$OUT/link/d3d9.res"
link_i686 d3d8 d3d8/d3d8.def "$OUT/link/d3d8.res"
link_arm64x mtld3d shim/mtld3d.def
link_arm64x d3d9 d3d9/d3d9.def "$OUT/link/d3d9.res"

for file in i386-windows/{d3d8,d3d9,mtld3d}.dll aarch64-windows/{d3d9,mtld3d}.dll; do
  # Wine takes a DLL from its own folders only with this marker.
  "$WINE/bin/winebuild" --builtin "$OUT/$file"
  [ "$(dd if="$OUT/$file" bs=1 skip=64 count=16 2>/dev/null)" = "Wine builtin DLL" ] || die "$file has no Wine builtin marker"
  case "$file" in i386-*) machine=I386 ;; *) machine=ARM64X ;; esac
  "$MINGW/bin/llvm-readobj" --file-headers "$OUT/$file" | grep "IMAGE_FILE_MACHINE_$machine" >/dev/null \
    || die "$file is not $machine"
done
