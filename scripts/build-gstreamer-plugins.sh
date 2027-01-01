#!/bin/bash
# Builds GStreamer's ogg and vorbis plugins for the runtime's lib/external.
#   build-gstreamer-plugins.sh ARCHIVES EXTERNAL WORK OUT
# ARCHIVES holds the four source archives below, EXTERNAL is the bundle's
# wine/lib/external (the plugins link its GLib and GStreamer, and nothing else
# but the system), WORK is scratch and OUT receives the two plugins. glib's
# headers and tools come from GLIB_PREFIX (Homebrew); GStreamer's build limits
# itself to the API of GLib 2.64, older than the bundle's library.
set -euo pipefail
[ $# = 4 ] || { echo "usage: $0 ARCHIVES EXTERNAL WORK OUT" >&2; exit 2; }
archives=$(cd "$1" && pwd); external=$(cd "$2" && pwd); mkdir -p "$3" "$4"; work=$(cd "$3" && pwd); out=$(cd "$4" && pwd)
jobs=${JOBS:-2}
GLIB_PREFIX=${GLIB_PREFIX:-/opt/homebrew}
GLIB_VERSION=2.86.1
die() { echo "$0: $*" >&2; exit 1; }

export MACOSX_DEPLOYMENT_TARGET
MACOSX_DEPLOYMENT_TARGET=$(otool -l "$external/libgstreamer-1.0.0.dylib" | awk '/LC_BUILD_VERSION/{f=1} f&&$1=="minos"{print $2; exit}')

while read -r sum name; do
  [ "$(shasum -a 256 "$archives/$name.tar.xz" | cut -d' ' -f1)" = "$sum" ] || die "$name.tar.xz: wrong SHA-256"
  [ -d "$work/$name" ] || tar -xf "$archives/$name.tar.xz" -C "$work"
done <<'SUMS'
baa8e86985ad6417cc0ad6e7b79ff2884c6779c8b1c7a6240e7121822c86e524 gstreamer-1.28.8
ade70e3381fcbb024f1f20aa9ede9b5654aeed39d5bd70b1a98f53015e501117 gst-plugins-base-1.28.8
5c8253428e181840cd20d41f3ca16557a9cc04bad4a3d04cce84808677fa1061 libogg-1.3.6
b33cc4934322bcbf6efcbacf49e3ca01aadbea4114ec9589d1b1e9d20f72954b libvorbis-1.3.7
SUMS

stage=$work/stage
pc=$work/pkgconfig
libs=$work/bundle-libs
mkdir -p "$pc" "$libs"
# The bundle's libraries under the names -l finds; winegstreamer.so is linked against them too.
for lib in gstreamer-1.0.0 gstbase-1.0.0 gstvideo-1.0.0 gstaudio-1.0.0 gsttag-1.0.0 glib-2.0.0 gobject-2.0.0 gmodule-2.0.0 gio-2.0.0; do
  base=lib${lib%.0}; ln -sf "$external/lib$lib.dylib" "$libs/${base%.0}.dylib"; ln -sf "$external/lib$lib.dylib" "$libs/$base.dylib"
done
write_pc() { # name, requires, libs
  cat > "$pc/$1.pc" <<PC
prefix=$GLIB_PREFIX
libdir=$libs
giomoduledir=$libs/gio/modules
schemasdir=$GLIB_PREFIX/share/glib-2.0/schemas
glib_mkenums=$GLIB_PREFIX/bin/glib-mkenums
glib_genmarshal=$GLIB_PREFIX/bin/glib-genmarshal
gio_querymodules=$GLIB_PREFIX/bin/gio-querymodules
glib_compile_resources=$GLIB_PREFIX/bin/glib-compile-resources
glib_compile_schemas=$GLIB_PREFIX/bin/glib-compile-schemas
gdbus_codegen=$GLIB_PREFIX/bin/gdbus-codegen
Name: $1
Description: the bundle's $1
Version: $GLIB_VERSION
Requires: $2
Libs: -L$libs $3
Cflags: -I$GLIB_PREFIX/include/glib-2.0 -I$GLIB_PREFIX/lib/glib-2.0/include -I$GLIB_PREFIX/include/gio-unix-2.0 -I$GLIB_PREFIX/opt/gettext/include
PC
}
ln -sf "$external/libintl.8.dylib" "$libs/libintl.dylib"
write_pc glib-2.0 "" "-lglib-2.0 -lintl"
write_pc gobject-2.0 glib-2.0 -lgobject-2.0
write_pc gmodule-2.0 glib-2.0 -lgmodule-2.0
write_pc gmodule-no-export-2.0 glib-2.0 -lgmodule-2.0
write_pc gio-2.0 gobject-2.0 -lgio-2.0
write_pc gio-unix-2.0 gio-2.0 ""

# The Mac's compiler, whatever else is first on the PATH.
export CC=/usr/bin/clang

for lib in libogg-1.3.6 libvorbis-1.3.7; do
  PKG_CONFIG_LIBDIR="$stage/lib/pkgconfig" cmake -S "$work/$lib" -B "$work/build-$lib" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
    -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_INSTALL_PREFIX="$stage" -DCMAKE_PREFIX_PATH="$stage" \
    -DCMAKE_INSTALL_LIBDIR=lib -DINSTALL_DOCS=OFF -DBUILD_TESTING=OFF -DCMAKE_POLICY_VERSION_MINIMUM=3.5 >/dev/null
  cmake --build "$work/build-$lib" --parallel "$jobs" >"$work/ninja.log" \
    || { grep -E "error" -A2 "$work/ninja.log" | head -20; die "$lib does not compile"; }
  cmake --install "$work/build-$lib" >/dev/null
done

# The libraries are static, so whoever links vorbis needs ogg too.
sed -i "" "s/^Requires.private: ogg/Requires: ogg/" "$stage/lib/pkgconfig/vorbis.pc"
export PKG_CONFIG_LIBDIR="$pc:$stage/lib/pkgconfig"
common=(--wrap-mode=nodownload --prefix="$stage" --libdir=lib --buildtype=release -Dauto_features=disabled)
[ -f "$work/build-gst/build.ninja" ] || meson setup "$work/build-gst" "$work/gstreamer-1.28.8" "${common[@]}" \
  -Dgst_parse=false -Dexamples=disabled -Dtests=disabled -Dtools=disabled >/dev/null
ninja -C "$work/build-gst" -j "$jobs" >"$work/ninja.log" || { grep -E "error" -A2 "$work/ninja.log" | head -20; die "compile failed"; }
meson install -C "$work/build-gst" >/dev/null
[ -f "$work/build-base/build.ninja" ] || meson setup "$work/build-base" "$work/gst-plugins-base-1.28.8" "${common[@]}" \
  -Dogg=enabled -Dvorbis=enabled -Dexamples=disabled -Dtests=disabled -Dtools=disabled >/dev/null
ninja -C "$work/build-base" -j "$jobs" >"$work/ninja.log" || { grep -E "error" -A2 "$work/ninja.log" | head -20; die "compile failed"; }
meson install -C "$work/build-base" >/dev/null

for plugin in libgstogg libgstvorbis; do
  f=$out/$plugin.dylib
  cp "$stage/lib/gstreamer-1.0/$plugin.dylib" "$f"
  install_name_tool -id "@loader_path/$plugin.dylib" "$f" 2>/dev/null
  otool -L "$f" | awk 'NR>2{print $1}' | while read -r dep; do
    case $dep in
      /usr/lib/*|/System/*) continue ;;
    esac
    base=${dep##*/}
    [ -f "$external/$base" ] || die "$plugin needs $base, which the bundle lacks"
    install_name_tool -change "$dep" "@loader_path/../$base" "$f" 2>/dev/null
  done
  while read -r rpath; do install_name_tool -delete_rpath "$rpath" "$f" 2>/dev/null; done \
    < <(otool -l "$f" | awk '/LC_RPATH/{f=1} f&&$1=="path"{print $2; f=0}')
  strip -x "$f" 2>/dev/null
  codesign -f -s - "$f" 2>/dev/null
done
echo "built $(ls "$out" | tr '\n' ' ')for macOS $MACOSX_DEPLOYMENT_TARGET"
