#!/bin/bash
# Builds KosmicKrisp (Mesa's Vulkan driver on Metal) for the ARM64 + FEX
# runtime from source: athei/mesa's macos-patched branch with patches/MESA_SERIES
# applied, the way build-mesa.sh of athei/mach9 (cc71942ace) does it.
#
#   scripts/build-kosmickrisp.sh <mesa checkout> <work dir> <out dir>
#
# <mesa checkout> must be a clean athei/mesa tree at MESA_COMMIT. Output:
# <out dir>/libvulkan_kosmickrisp.dylib, install name
# @loader_path/libvulkan_kosmickrisp.dylib, ad-hoc signed, as mach9 stages it.
#
# Two stages, as in mach9. Stage 1 builds the driver's OpenCL C kernel
# compilers (mesa_clc, vtn_bindgen2, kk_clc) for this host against Homebrew's
# llvm, spirv-llvm-translator and spirv-tools. Stage 2 builds the driver for
# the macOS floor with LLVM and SPIRV-Tools off, naming the stage 1 tools in
# its native file, so it links system libraries only. Only the Vulkan driver
# is built: mach9's Zink and EGL come from the same tree, but nothing in them
# depends on the driver binary, so the bundle's are kept.
set -euo pipefail

MESA_COMMIT="3e9849f7ba2f8839717d9eb56f6c58b539295c9a"
MACOS_FLOOR="26.4"
MESA_PYTHON_REQUIREMENTS="mako==1.4.3 markupsafe==3.0.4 packaging==26.3 pyyaml==6.0.3"
DEPS_PREFIX="${EXEVERY_BREW_PREFIX:-/opt/homebrew}"

die() { echo "build-kosmickrisp: $*" >&2; exit 1; }
[ $# -eq 3 ] || die "usage: $0 <mesa checkout> <work dir> <out dir>"
MESA_GIT="$(cd "$1" && pwd)"
WORK="$2"
OUT="$3"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PATCHES="$REPO_ROOT/patches"

[ "$(git -C "$MESA_GIT" rev-parse HEAD)" = "$MESA_COMMIT" ] || die "$MESA_GIT is not at $MESA_COMMIT"
[ -z "$(git -C "$MESA_GIT" status --porcelain --untracked-files=no)" ] || die "$MESA_GIT has local changes"
for f in llvm spirv-llvm-translator spirv-tools bison; do
  [ -d "$DEPS_PREFIX/opt/$f" ] || die "$DEPS_PREFIX/opt/$f missing (brew install $f)"
done
for t in meson ninja python3 pkg-config; do command -v "$t" >/dev/null || die "$t not found"; done
MESON="$(command -v meson)"
NINJA="$(command -v ninja)"
LLVM_CONFIG="$DEPS_PREFIX/opt/llvm/bin/llvm-config"
BISON="$DEPS_PREFIX/opt/bison/bin/bison"
FLEX=/usr/bin/flex

# mach9's SDK, as the runtime build uses (a newer one declares APIs macOS 26
# lacks); the runtime build passes it in SDKROOT.
if [ -z "${SDKROOT:-}" ]; then
  SDKROOT="$(xcrun --sdk macosx26.5 --show-sdk-path 2>/dev/null)" || die "the macOS 26.5 SDK is not installed"
  export SDKROOT
fi
unset CC CXX OBJC OBJCXX CFLAGS CXXFLAGS OBJCFLAGS CPPFLAGS LDFLAGS PKG_CONFIG_PATH PKG_CONFIG_LIBDIR

SRC="$WORK/mesa-src"
VENV="$WORK/venv"
TOOLS_BUILD="$WORK/tools"
DRIVER_BUILD="$WORK/driver"
mkdir -p "$WORK" "$OUT"

echo "==> Mesa $MESA_COMMIT + MESA_SERIES"
rm -rf "$SRC"
mkdir -p "$SRC"
git -C "$MESA_GIT" archive "$MESA_COMMIT" | tar -x -C "$SRC"
while read -r name; do
  case "$name" in ''|'#'*) continue ;; esac
  echo "    $name"
  patch -d "$SRC" -p1 --forward --no-backup-if-mismatch -s < "$PATCHES/mesa/$name" || die "$name does not apply"
done < "$PATCHES/MESA_SERIES"

if [ "$(cat "$VENV/REQUIREMENTS" 2>/dev/null)" != "$MESA_PYTHON_REQUIREMENTS" ]; then
  echo "==> Python environment"
  rm -rf "$VENV"
  python3 -m venv "$VENV"
  # shellcheck disable=SC2086 # one word per requirement
  "$VENV/bin/python3" -m pip install --quiet --disable-pip-version-check $MESA_PYTHON_REQUIREMENTS
  echo "$MESA_PYTHON_REQUIREMENTS" > "$VENV/REQUIREMENTS"
fi
export PATH="$VENV/bin:$PATH"

echo "==> Stage 1: KosmicKrisp's host tools"
cat > "$WORK/tools-native.ini" <<EOF
[binaries]
c = '/usr/bin/clang'
cpp = '/usr/bin/clang++'
objc = '/usr/bin/clang'
objcpp = '/usr/bin/clang++'
llvm-config = '$LLVM_CONFIG'
EOF
TOOLS="src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 src/kosmickrisp/clc/kk_clc"
(
  unset MACOSX_DEPLOYMENT_TARGET
  export PKG_CONFIG_PATH="$DEPS_PREFIX/lib/pkgconfig"
  rm -rf "$TOOLS_BUILD"
  "$MESON" setup "$TOOLS_BUILD" "$SRC" --native-file "$WORK/tools-native.ini" \
    --buildtype=release -Dplatforms=macos -Dvulkan-drivers=kosmickrisp -Dgallium-drivers= \
    -Dopengl=false -Dzstd=disabled -Dmesa-clc=enabled -Dprecomp-compiler=enabled > "$WORK/tools-setup.log" 2>&1 \
    || { tail -30 "$WORK/tools-setup.log"; die "stage 1 setup failed"; }
  # shellcheck disable=SC2086 # one word per target
  nice -n 10 "$NINJA" -C "$TOOLS_BUILD" $TOOLS > "$WORK/tools-build.log" 2>&1 \
    || { tail -40 "$WORK/tools-build.log"; die "stage 1 build failed"; }
)

echo "==> Stage 2: the driver, for macOS $MACOS_FLOOR"
min="-mmacosx-version-min=$MACOS_FLOOR"
cat > "$WORK/driver-native.ini" <<EOF
[binaries]
c = '/usr/bin/clang'
cpp = '/usr/bin/clang++'
objc = '/usr/bin/clang'
objcpp = '/usr/bin/clang++'
mesa_clc = '$TOOLS_BUILD/src/compiler/clc/mesa_clc'
vtn_bindgen2 = '$TOOLS_BUILD/src/compiler/spirv/vtn_bindgen2'
kk_clc = '$TOOLS_BUILD/src/kosmickrisp/clc/kk_clc'
bison = '$BISON'
flex = '$FLEX'
cmake = 'false'

[built-in options]
c_args = ['$min']
cpp_args = ['$min']
objc_args = ['$min']
c_link_args = ['$min', '-framework', 'CoreGraphics']
cpp_link_args = ['$min', '-framework', 'CoreGraphics']
objc_link_args = ['$min', '-framework', 'CoreGraphics']
EOF
(
  export MACOSX_DEPLOYMENT_TARGET="$MACOS_FLOOR"
  export PKG_CONFIG_LIBDIR=
  export NINJA
  export PATH="$VENV/bin:/usr/bin:/bin:/usr/sbin:/sbin"
  rm -rf "$DRIVER_BUILD"
  "$MESON" setup "$DRIVER_BUILD" "$SRC" --native-file "$WORK/driver-native.ini" \
    --buildtype=release -Dplatforms=macos -Dvulkan-drivers=kosmickrisp -Dgallium-drivers= \
    -Dopengl=false -Degl=disabled -Dgles1=disabled -Dgles2=disabled \
    -Dglx=disabled -Dgbm=disabled \
    -Dmesa-clc=system -Dprecomp-compiler=system \
    -Dllvm=disabled -Dspirv-tools=disabled \
    -Dzstd=disabled -Ddisplay-info=disabled -Dexpat=disabled \
    -Dxmlconfig=disabled -Dvalgrind=disabled -Dlibunwind=disabled \
    -Dlmsensors=disabled -Dglvnd=disabled -Dgallium-va=disabled > "$WORK/driver-setup.log" 2>&1 \
    || { tail -30 "$WORK/driver-setup.log"; die "stage 2 setup failed"; }
  nice -n 10 "$NINJA" -C "$DRIVER_BUILD" src/kosmickrisp/vulkan/libvulkan_kosmickrisp.dylib > "$WORK/driver-build.log" 2>&1 \
    || { tail -40 "$WORK/driver-build.log"; die "stage 2 build failed"; }
)

lib="$DRIVER_BUILD/src/kosmickrisp/vulkan/libvulkan_kosmickrisp.dylib"
[ -f "$lib" ] || die "no $lib"
cp -f "$lib" "$OUT/libvulkan_kosmickrisp.dylib"
f="$OUT/libvulkan_kosmickrisp.dylib"
chmod u+w "$f"
install_name_tool -id "@loader_path/libvulkan_kosmickrisp.dylib" "$f" 2>/dev/null
strip -S "$f"
codesign --force --sign - "$f" >/dev/null 2>&1
[ "$(lipo -archs "$f")" = arm64 ] || die "not arm64-only"
deps="$(otool -L "$f" | tail -n +3 | awk '{print $1}' | grep -vE '^(/usr/lib/|/System/Library/)' || true)"
[ -z "$deps" ] || die "links outside the system: $deps"
nm -gU "$f" | awk '{print $NF}' | grep -qx _vk_icdGetInstanceProcAddr || die "does not export _vk_icdGetInstanceProcAddr"
if strings -a "$f" | grep -qx sparseBufferTier; then die "still asks for sparseBufferTier"; fi
echo "==> $f ($(strings -a "$f" | grep -m1 -o 'Mesa 2[0-9][^ ]* ([^)]*)'))"
