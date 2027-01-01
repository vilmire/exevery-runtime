#!/usr/bin/env bash
# build-dxmt-llvm-darwin-arm64.sh: the LLVM that DXMT's airconv links against
# in winemetal.so, for scripts/build-arm64-fex-runtime.sh.
#
# athei/dxmt's CI (.github/workflows/ci.yml, job setup-llvm-darwin-arm64)
# builds LLVM $LLVM_VERSION from source, libraries only, with no code
# generation targets and assertions on, and passes the install prefix as
# -Dnative_llvm_path. LLVM's own release binaries have assertions off and every
# target, so this builds it with CI's exact cmake options.
#
#   build-dxmt-llvm-darwin-arm64.sh --expect   prints the fields the stamp must have
#
# Input (this script downloads nothing):
#   $1  llvm-project-15.0.7.src.tar.xz, LLVM's official release source:
#       https://github.com/llvm/llvm-project/releases/download/llvmorg-15.0.7/llvm-project-15.0.7.src.tar.xz
#   $2  the install prefix to create (must not exist)
# Optional: EXEVERY_BUILD_JOBS (default 6), EXEVERY_LLVM_BUILD_DIR (scratch,
# default <prefix>.build; removed on success).
#
# The prefix gets EXEVERY_LLVM_BUILD.json, which build-arm64-fex-runtime.sh
# checks: the source sha256 and the options are the pinned ones.
set -euo pipefail

LLVM_VERSION="15.0.7"
LLVM_TAG="llvmorg-$LLVM_VERSION"
LLVM_COMMIT="8dfdcc7b7bf66834a761bd8de445840ef68e4d1a"
LLVM_SRC_SHA256="8b5fcb24b4128cf04df1b0b9410ce8b1a729cb3c544e6da885d234280dedeac6"
LLVM_SRC_SIZE=110936452
# athei/dxmt 10e27ae ci.yml setup-llvm-darwin-arm64, in its order. Only
# CMAKE_INSTALL_PREFIX differs, and CMAKE_POLICY_VERSION_MINIMUM is added:
# CMake 4 refuses LLVM 15's bundled third-party projects without it, and it
# changes no LLVM option.
CMAKE_OPTIONS=(
  -DCMAKE_OSX_ARCHITECTURES=arm64
  -DLLVM_HOST_TRIPLE=arm64-apple-darwin
  -DLLVM_ENABLE_ASSERTIONS=On
  -DLLVM_ENABLE_ZSTD=Off
  -DCMAKE_BUILD_TYPE=Release
  "-DCMAKE_CXX_FLAGS=-D_LIBCPP_KEEP_TRANSITIVE_INCLUDES_LLVM23"
  -DLLVM_TARGETS_TO_BUILD=
  -DLLVM_BUILD_TOOLS=Off
  -DLLVM_INCLUDE_BENCHMARKS=Off
  -DBUG_REPORT_URL=https://github.com/3Shain/dxmt
  -DPACKAGE_VENDOR=DXMT
  -DLLVM_VERSION_PRINTER_SHOW_HOST_TARGET_INFO=Off
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5
)

die() { echo "ERROR: $*" >&2; exit 1; }

# --expect: what EXEVERY_LLVM_BUILD.json must say, for build-arm64-fex-runtime.sh.
if [ "${1:-}" = "--expect" ]; then
  python3 -I -c 'import json, sys; print(json.dumps({"llvm_version": sys.argv[1], "commit": sys.argv[2], "source_sha256": sys.argv[3], "cmake_options": sys.argv[4:]}))' \
    "$LLVM_VERSION" "$LLVM_COMMIT" "$LLVM_SRC_SHA256" "${CMAKE_OPTIONS[@]}"
  exit 0
fi

src_tar="${1:-}"; prefix="${2:-}"
[ -f "$src_tar" ] && [ -n "$prefix" ] || die "usage: $0 llvm-project-$LLVM_VERSION.src.tar.xz <install prefix>"
[ ! -e "$prefix" ] || die "$prefix exists; remove it or pick another prefix"
[ "$(stat -f %z "$src_tar")" = "$LLVM_SRC_SIZE" ] || die "$src_tar is not $LLVM_SRC_SIZE bytes"
[ "$(shasum -a 256 "$src_tar" | awk '{print $1}')" = "$LLVM_SRC_SHA256" ] || die "$src_tar sha256 is not the pinned $LLVM_SRC_SHA256"
for tool in cmake ninja; do command -v "$tool" >/dev/null || die "missing build tool ($tool)"; done

build="${EXEVERY_LLVM_BUILD_DIR:-$prefix.build}"
rm -rf "$build"; mkdir -p "$build"
echo "==> Extracting LLVM $LLVM_VERSION"
tar -xJf "$src_tar" -C "$build"
srcdir="$build/llvm-project-$LLVM_VERSION.src"
[ -f "$srcdir/llvm/CMakeLists.txt" ] || die "no llvm/CMakeLists.txt in $src_tar"

echo "==> Configuring"
cmake -B "$build/obj" -S "$srcdir/llvm" -DCMAKE_INSTALL_PREFIX="$prefix" "${CMAKE_OPTIONS[@]}" -G Ninja \
  > "$build/configure.log" 2>&1 || { tail -40 "$build/configure.log"; die "LLVM configure failed"; }
echo "==> Building (this takes a while)"
nice -n 10 cmake --build "$build/obj" -j "${EXEVERY_BUILD_JOBS:-6}" > "$build/build.log" 2>&1 \
  || { tail -40 "$build/build.log"; die "LLVM build failed"; }
cmake --install "$build/obj" > "$build/install.log" 2>&1 || { tail -20 "$build/install.log"; die "LLVM install failed"; }

grep -q "#define LLVM_VERSION_STRING \"$LLVM_VERSION\"" "$prefix/include/llvm/Config/llvm-config.h" \
  || die "installed headers are not LLVM $LLVM_VERSION"
grep -q "#define LLVM_ENABLE_ABI_BREAKING_CHECKS 1" "$prefix/include/llvm/Config/abi-breaking.h" \
  || die "installed LLVM is not an assertions build"
[ -f "$prefix/lib/libLLVMCore.a" ] || die "no libLLVMCore.a"

python3 -I - "$prefix/EXEVERY_LLVM_BUILD.json" "$LLVM_VERSION" "$LLVM_TAG" "$LLVM_COMMIT" \
  "$LLVM_SRC_SHA256" "$LLVM_SRC_SIZE" "$(cmake --version | head -1)" "$(/usr/bin/clang --version | head -1)" \
  "${CMAKE_OPTIONS[@]}" <<'PY'
import json, sys
out, version, tag, commit, sha, size, cmake, cc, *options = sys.argv[1:]
json.dump({"schema_version": 1, "llvm_version": version, "tag": tag, "commit": commit,
           "source": f"https://github.com/llvm/llvm-project/releases/download/{tag}/llvm-project-{version}.src.tar.xz",
           "source_sha256": sha, "source_size": int(size), "cmake_options": options,
           "cmake": cmake, "compiler": cc,
           "matches": "athei/dxmt ci.yml setup-llvm-darwin-arm64"}, open(out, "w"), indent=2)
open(out, "a").write("\n")
PY
rm -rf "$build"
echo "==> LLVM $LLVM_VERSION installed in $prefix"
