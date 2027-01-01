#!/usr/bin/env bash
# build-arm64-fex-runtime.sh: builds Exevery's ARM64 + FEX runtime for macOS,
# exevery-macos-arm64-fex-wine-v1.
#
# It starts from athei/mach9's relocatable ARM64 Wine + FEX bundle and replaces
# what we change, rebuilt from the pinned commits plus our patch series:
#   patches/SERIES         wineserver, the unix libraries in UNIX_LIBS, the PE
#                          modules in PE_MODULES and wine.inf
#   patches/DXMT_SERIES    DXMT's DLLs and winemetal.so, with the shader
#                          preparation tools (lib/wine/dxgi/dxmt/tools)
#   patches/FEX_SERIES     FEX's ARM64EC and WOW64 modules
#   patches/MESA_SERIES    KosmicKrisp
#   patches/mtld3d/SERIES  both halves of mtld3d
#   patches/proton/SERIES  the Steamworks bridge
# No binary is edited in place.
#
# Inputs, all supplied by the caller; this script downloads nothing:
#   EXEVERY_MACH9_TARBALL        wine-v0.4.0-macos-arm64.tar.xz (athei/mach9 v0.4.0)
#   EXEVERY_ATHEI_WINE_TARBALL   GitHub's source tarball of athei/wine at
#                               $ATHEI_WINE_COMMIT (wine-501796b0ed1.tar.gz)
#   EXEVERY_ATHEI_DXMT_SRC       a clean git checkout of athei/dxmt at
#                               $ATHEI_DXMT_COMMIT, submodules initialized
#   EXEVERY_ATHEI_FEX_SRC        a clean git checkout of athei/FEX at
#                               $ATHEI_FEX_COMMIT, submodules initialized
#   EXEVERY_ATHEI_MESA_SRC       a clean git checkout of athei/mesa at
#                               $ATHEI_MESA_COMMIT (macos-patched);
#                               scripts/build-kosmickrisp.sh rebuilds
#                               KosmicKrisp from it (needs Homebrew's llvm,
#                               spirv-llvm-translator, spirv-tools, bison)
#   EXEVERY_LLVM_MINGW_DIR       llvm-mingw-$LLVM_MINGW_VERSION-ucrt-macos-universal
#                               (DXMT's own CI toolchain; builds ARM64X C++)
#   EXEVERY_WINE_MONO_TARBALL    wine-mono-$WINE_MONO_VERSION-x86.tar.xz (the shared
#                               build Wine finds in share/wine/mono; .NET
#                               programs and MSI managed custom actions need it)
#   EXEVERY_WINE_MONO_SRC_TARBALL wine-mono-$WINE_MONO_VERSION-src.tar.xz (its
#                               COPYING ships with it; the source offer has it)
#   EXEVERY_WINE_GECKO_X86_TARBALL / EXEVERY_WINE_GECKO_X86_64_TARBALL
#                               wine-gecko-$WINE_GECKO_VERSION-{x86,x86_64}.tar.xz from
#                               dl.winehq.org (the shared builds mshtml finds
#                               in share/wine/gecko; embedded Internet Explorer
#                               views, such as an installer's licence page)
#   EXEVERY_MTLD3D_TARBALL       mtld3d.tar.xz of the athei/mtld3d $MTLD3D_VERSION release
#                               (the default Direct3D 9; replaces the build
#                               inside the mach9 bundle)
#   EXEVERY_MTLD3D_SRC           a clean git checkout of athei/mtld3d at
#                               $MTLD3D_COMMIT (the $MTLD3D_VERSION tag) whose
#                               crates are fetched (`cargo fetch --locked` in
#                               unix/ and in windows/): both halves of mtld3d are
#                               built offline from it plus patches/mtld3d/SERIES
#   EXEVERY_MTLD3D_RUST          the directory of Rust's own $MTLD3D_RUST_VERSION
#                               toolchain (bin/cargo, bin/rustc) with the targets
#                               i686-, aarch64- and arm64ec-pc-windows-msvc.
#   EXEVERY_LIBINOTIFY_TARBALL   libinotify-$LIBINOTIFY_VERSION.tar.gz (libinotify-kqueue;
#                               wineserver's directory change notifications)
#   EXEVERY_PROTON_LSTEAMCLIENT_TARBALL
#                               `git archive --prefix=proton-lsteamclient/
#                               $PROTON_COMMIT lsteamclient steam_helper LICENSE
#                               LICENSE.proton | gzip -n -9` of ValveSoftware/Proton
#                               (the Steamworks bridge for games started from
#                               Mac Steam)
#   EXEVERY_DXMT_LLVM_DIR        the LLVM airconv links against in winemetal.so:
#                               the prefix scripts/build-dxmt-llvm-darwin-arm64.sh
#                               made (LLVM 15.0.7 as athei/dxmt's CI builds it),
#                               checked against its EXEVERY_LLVM_BUILD.json
#   EXEVERY_GST_SOURCES          the folder with gstreamer-1.28.8, gst-plugins-base-1.28.8,
#                               libogg-1.3.6 and libvorbis-1.3.7 (.tar.xz); GStreamer's
#                               headers for winegstreamer.so and its ogg and vorbis
#                               plugins are built from them. Needs meson, ninja,
#                               cmake, and Homebrew's glib and gettext headers
#   EXEVERY_LOADER_PROFILE       the Developer ID provisioning profile for
#                               $LOADER_BUNDLE_ID with cross-architecture-support
#                               (never committed; it becomes the loader's
#                               embedded.provisionprofile)
#   EXEVERY_LOADER_SIGN_IDENTITY the Developer ID Application identity in the
#                               keychain that profile is bound to
#   EXEVERY_LOADER_NOTARY_PROFILE a `notarytool store-credentials` keychain
#                               profile for the same team; the loader is
#                               notarized and stapled, so a published bundle
#                               does not depend on the certificate staying valid
#
# The revision built is the one line of REVISION, which must not be listed in
# PUBLISHED_REVISIONS.
#
# Exevery's own kernel modules are not in this repository and are not needed:
#   EXEVERY_KERNEL_DIR          a checkout of them. Unset, the runtime has Wine's
#                               own fltmgr.sys, no exevery_ntoskrnl.dll (a driver
#                               that imports one of its routines does not start,
#                               see wine-ntoskrnl-extension-unavailable-arm64),
#                               no licence record and no Linux module host, and
#                               EXEVERY_BUILD.json says so. The rest of this
#                               list is then neither read nor asked for:
#   EXEVERY_KERNEL_LICENCE_KEY   the private key the modules' licence record is
#                               signed with, a file outside every repository
#                               that only its owner can read
#   EXEVERY_KERNEL_LICENCE_DEVELOPMENT=1  that key is a developer's own. The
#                               modules then accept only records it signed, and
#                               no repository manifest is written: such a runtime
#                               is not for release
#   EXEVERY_LINUX_USERLAND_SRC   a directory holding musl-1.2.5.tar.gz,
#                               compiler-rt-21.1.8.src.tar.xz and
#                               libunwind-21.1.8.src.tar.xz (the Linux side of
#                               the module host, whose build checks their sha256)
#
# Optional:
#   EXEVERY_RUNTIME_REVISION     checked against REVISION when set
#   EXEVERY_ARM64_BUILD_DIR      scratch (default ~/Library/Caches/exevery-runtime-build,
#                               made for this user alone). Never a symlink or
#                               another user's folder: what it holds is reused
#   EXEVERY_ARM64_OUT_DIR        where the artifact and manifest go
#                               (default $EXEVERY_ARM64_BUILD_DIR/out); usable
#                               as `runtime prepare --source-dir`
#   EXEVERY_BUILD_JOBS           make -j (default 6)
#   EXEVERY_BUILD_CCACHE         a ccache command to compile Wine and FEX through (default
#                               none); its cache is where ccache keeps it, see
#                               CCACHE_DIR
#   EXEVERY_EMIT_REPO_MANIFEST=1 also write runtime-manifest.example.json
#   EXEVERY_BUILD_RESUME=1       reuse the expensive pieces a previous run left in
#                               $EXEVERY_ARM64_BUILD_DIR when nothing they are built
#                               from has changed (see "Resume" below). Unset or 0:
#                               the clean full build, as a release should use.
#
# Resume. Each expensive piece writes $BUILD_DIR/resume/<piece>.stamp once it has
# built: a plain-text list of what it was built from (commits, archive and patch
# sha256s, the build steps' own shell code, the variables, toolchain and
# environment, and the build id of every piece it depends on). A clean build
# writes them too. With EXEVERY_BUILD_RESUME=1 a piece is reused when its stamp
# equals what it would be built from now and its outputs are there and unchanged;
# anything else is rebuilt, and every piece that depends on it after it. Staging,
# signing, notarization, the records, the archive and the manifest are always
# redone, and every stamp is checked again before packing, so a patch edited
# during the run fails the build.
#
# The loader, `wine.app` (`bin/wine` links to it), is built from the same
# athei/wine commit (`loader/main.c`: the 4K-page re-exec and the low 4 GB
# mapping) and signed with our own Developer ID, hardened runtime, the
# entitlements in loader/wine.entitlements and the profile above. Its Info.plist
# is loader/Info.plist.
#
# DXMT's built-in Metal library is compiled with Xcode's Metal Toolchain and
# checked against its sha256 below. airconv's three helper shaders (air_msad,
# air_samplepos, air_tessellation) are taken from the bundle's winemetal.so, where
# each is an exported data symbol, unless DXMT_SERIES changes one's source: that
# one is compiled too.
#
# Toolchain: Apple clang for the host side, llvm-mingw's clang (with
# --target=*-windows, and its own lld) for the aarch64/arm64ec/x86_64 PE side,
# i686-w64-mingw32-gcc for i386, Homebrew llvm@20's binutils (llvm-readobj,
# llvm-objcopy) and Homebrew freetype's headers (win32u.so dlopens the bundle's
# own FreeType).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNTIME_ID="exevery-macos-arm64-fex-wine-v1"
RT_REPO="$REPO_ROOT"
KERNEL_DIR="${EXEVERY_KERNEL_DIR:-}"
WINE_PATCHES="$RT_REPO/patches/wine"
DXMT_PATCHES="$RT_REPO/patches/dxmt"
FEX_PATCHES="$RT_REPO/patches/fex"
REVISION="$(cat "$RT_REPO/REVISION" 2>/dev/null || true)"
BUILD_DIR_DEFAULT="${HOME:?}/Library/Caches/exevery-runtime-build"
BUILD_DIR="${EXEVERY_ARM64_BUILD_DIR:-$BUILD_DIR_DEFAULT}"
while [ "$BUILD_DIR" != / ] && [ "${BUILD_DIR%/}" != "$BUILD_DIR" ]; do BUILD_DIR="${BUILD_DIR%/}"; done
OUT_DIR="${EXEVERY_ARM64_OUT_DIR:-$BUILD_DIR/out}"
JOBS="${EXEVERY_BUILD_JOBS:-6}"
RESUME="${EXEVERY_BUILD_RESUME:-0}"
case "$RESUME" in 0|1) ;; *) echo "ERROR: EXEVERY_BUILD_RESUME must be 0 or 1" >&2; exit 1 ;; esac
RESUME_DIR="$BUILD_DIR/resume"
RESUME_CHECKED=()
RESUME_REUSED=()
RESUME_BUILT=()
ARTIFACT_NAME="wine-macos-arm64-fex.tar.zst"
# The PE modules rebuilt from patched source, as <source dir>:<file>, staged
# as lib/wine/<arch>/<file> for each of aarch64-windows (ARM64X) and
# i386-windows that the bundle ships it for; a module the bundle does not have
# (one a patch adds) is staged for both. check_patch_coverage fails the build
# when a SERIES patch changes a module that is not listed here.
PE_MODULES=(dlls/advapi32:advapi32.dll dlls/odbc32:odbc32.dll dlls/combase:combase.dll dlls/kernelbase:kernelbase.dll dlls/crypt32:crypt32.dll
            dlls/kernel32:kernel32.dll dlls/bcrypt:bcrypt.dll dlls/dwmapi:dwmapi.dll
            dlls/gdi32:gdi32.dll dlls/user32:user32.dll dlls/sechost:sechost.dll dlls/ws2_32:ws2_32.dll
            dlls/iphlpapi:iphlpapi.dll
            dlls/win32u:win32u.dll dlls/wow64win:wow64win.dll
            dlls/msacm32:msacm32.dll dlls/ddraw:ddraw.dll dlls/wined3d:wined3d.dll
            dlls/mmdevapi:mmdevapi.dll dlls/mfh264enc:mfh264enc.dll dlls/winemacmf:winemacmf.dll
            programs/services:services.exe programs/plugplay:plugplay.exe dlls/msi:msi.dll programs/powershell:powershell.exe dlls/ntdll:ntdll.dll
            programs/csrss:csrss.exe programs/tasklist:tasklist.exe programs/winecfg:winecfg.exe programs/winemenubuilder:winemenubuilder.exe dlls/qmgr:qmgr.dll
            dlls/msvcrt:msvcrt.dll dlls/ucrtbase:ucrtbase.dll
            dlls/cfgmgr32:cfgmgr32.dll dlls/setupapi:setupapi.dll dlls/rsaenh:rsaenh.dll dlls/wintrust:wintrust.dll dlls/msisip:msisip.dll
            dlls/mssign32:mssign32.dll dlls/ntoskrnl.exe:ntoskrnl.exe dlls/fltmgr.sys:fltmgr.sys
            programs/winedevice:winedevice.exe dlls/ndis.sys:ndis.sys
            dlls/hidclass.sys:hidclass.sys dlls/hal:hal.dll
            programs/wineboot:wineboot.exe dlls/mountmgr.sys:mountmgr.sys
            dlls/wow64:wow64.dll dlls/ncrypt:ncrypt.dll programs/explorer:explorer.exe
            dlls/shell32:shell32.dll dlls/httpapi:httpapi.dll dlls/dwrite:dwrite.dll
            dlls/imm32:imm32.dll dlls/ole32:ole32.dll dlls/wtsapi32:wtsapi32.dll
            dlls/mshtml:mshtml.dll dlls/ieframe:ieframe.dll dlls/jscript:jscript.dll dlls/urlmon:urlmon.dll dlls/mlang:mlang.dll dlls/msctf:msctf.dll
            dlls/netprofm:netprofm.dll dlls/powrprof:powrprof.dll dlls/taskschd:taskschd.dll
            dlls/ktmw32:ktmw32.dll dlls/hid:hid.dll dlls/hidparse.sys:hidparse.sys dlls/usbd.sys:usbd.sys
            dlls/tdi.sys:tdi.sys dlls/scsiport.sys:scsiport.sys dlls/wmilib.sys:wmilib.sys dlls/cng.sys:cng.sys dlls/ksecdd.sys:ksecdd.sys dlls/netio.sys:netio.sys
            dlls/fltlib:fltlib.dll dlls/cryptnet:cryptnet.dll dlls/wevtapi:wevtapi.dll dlls/secur32:secur32.dll
            dlls/msv1_0:msv1_0.dll programs/lsass:lsass.exe
            dlls/fwpuclnt:fwpuclnt.dll dlls/newdev:newdev.dll dlls/rasapi32:rasapi32.dll dlls/netapi32:netapi32.dll
            dlls/mpr:mpr.dll dlls/tdh:tdh.dll dlls/wlanapi:wlanapi.dll dlls/wkscli:wkscli.dll
            dlls/mfmediaengine:mfmediaengine.dll dlls/mfsrcsnk:mfsrcsnk.dll dlls/mfasfsrcsnk:mfasfsrcsnk.dll
            dlls/mfmp4srcsnk:mfmp4srcsnk.dll dlls/mf:mf.dll dlls/mfreadwrite:mfreadwrite.dll dlls/dinput:dinput.dll dlls/dinput8:dinput8.dll dlls/fusion:fusion.dll dlls/sxs:sxs.dll dlls/winspool.drv:winspool.drv dlls/winegstreamer:winegstreamer.dll
            dlls/msvproc:msvproc.dll dlls/colorcnv:colorcnv.dll dlls/iyuv_32:iyuv_32.dll dlls/vidreszr:vidreszr.dll
            dlls/quartz:quartz.dll dlls/resampledmo:resampledmo.dll
            dlls/rpcrt4:rpcrt4.dll programs/rpcss:rpcss.exe dlls/propsys:propsys.dll dlls/shcore:shcore.dll
            dlls/oleaut32:oleaut32.dll
            dlls/wbemprox:wbemprox.dll dlls/wbemdisp:wbemdisp.dll dlls/wscapi:wscapi.dll
            dlls/gameinput:gameinput.dll dlls/winebus.sys:winebus.sys dlls/pdh:pdh.dll dlls/dxcore:dxcore.dll
            dlls/wmiutils:wmiutils.dll dlls/schedsvc:schedsvc.dll dlls/mstask:mstask.dll programs/schtasks:schtasks.exe
            dlls/cryptbase:cryptbase.dll dlls/hnetcfg:hnetcfg.dll dlls/userenv:userenv.dll dlls/uxtheme:uxtheme.dll
            dlls/wevtsvc:wevtsvc.dll dlls/wininet:wininet.dll dlls/wldp:wldp.dll dlls/wpc:wpc.dll
            dlls/wintypes:wintypes.dll dlls/wpnapps:wpnapps.dll dlls/windows.ui:windows.ui.dll
            dlls/windows.media:windows.media.dll dlls/windows.applicationmodel:windows.applicationmodel.dll
            dlls/windows.devices.enumeration:windows.devices.enumeration.dll
            dlls/windows.system.profile.systemid:windows.system.profile.systemid.dll
            dlls/xinput1_1:xinput1_1.dll dlls/xinput1_2:xinput1_2.dll dlls/xinput1_3:xinput1_3.dll
            dlls/xinput1_4:xinput1_4.dll dlls/xinputuap:xinputuap.dll
            dlls/dcomp:dcomp.dll dlls/directmanipulation:directmanipulation.dll dlls/wmi:wmi.dll
            dlls/nsiproxy.sys:nsiproxy.sys dlls/nsi:nsi.dll programs/conhost:conhost.exe
            dlls/mfplat:mfplat.dll dlls/windowscodecs:windowscodecs.dll dlls/winmm:winmm.dll programs/netsh:netsh.exe
            dlls/crtdll:crtdll.dll dlls/msvcrtd:msvcrtd.dll dlls/msvcr70:msvcr70.dll
            dlls/msvcr71:msvcr71.dll dlls/msvcr80:msvcr80.dll dlls/msvcr90:msvcr90.dll
            dlls/msvcr100:msvcr100.dll dlls/msvcr110:msvcr110.dll dlls/msvcr120:msvcr120.dll
            dlls/gdiplus:gdiplus.dll dlls/comctl32:comctl32.dll dlls/comctl32_v6:comctl32_v6.dll
            dlls/opengl32:opengl32.dll dlls/dsound:dsound.dll dlls/msmpeg2vdec:msmpeg2vdec.dll dlls/winemac.drv:winemac.drv
            dlls/actxprxy:actxprxy.dll dlls/explorerframe:explorerframe.dll dlls/oleacc:oleacc.dll
            dlls/uiautomationcore:uiautomationcore.dll dlls/winusb:winusb.dll
            dlls/msspellcheckingfacility:msspellcheckingfacility.dll
            dlls/dxdiagn:dxdiagn.dll dlls/appxdeploymentclient:appxdeploymentclient.dll
            dlls/windows.security.authentication.onlineid:windows.security.authentication.onlineid.dll
            dlls/windows.security.credentials.ui.userconsentverifier:windows.security.credentials.ui.userconsentverifier.dll
            dlls/msvcp60:msvcp60.dll dlls/msvcp70:msvcp70.dll dlls/msvcp71:msvcp71.dll dlls/msvcp80:msvcp80.dll
            dlls/msvcp90:msvcp90.dll dlls/msvcp100:msvcp100.dll dlls/msvcp110:msvcp110.dll
            dlls/msvcp120:msvcp120.dll dlls/msvcp120_app:msvcp120_app.dll dlls/msvcp140:msvcp140.dll
            dlls/msvcp_win:msvcp_win.dll
            dlls/atl100:atl100.dll dlls/atl110:atl110.dll dlls/atl80:atl80.dll dlls/atl90:atl90.dll
            dlls/concrt140:concrt140.dll dlls/msvcm80:msvcm80.dll dlls/msvcm90:msvcm90.dll
            dlls/msvcp140_1:msvcp140_1.dll dlls/msvcp140_atomic_wait:msvcp140_atomic_wait.dll
            dlls/msvcp140_codecvt_ids:msvcp140_codecvt_ids.dll dlls/msvcr120_app:msvcr120_app.dll
            dlls/vccorlib140:vccorlib140.dll dlls/vcomp:vcomp.dll dlls/vcomp100:vcomp100.dll
            dlls/vcomp110:vcomp110.dll dlls/vcomp120:vcomp120.dll dlls/vcomp140:vcomp140.dll
            dlls/vcomp90:vcomp90.dll dlls/vcruntime140:vcruntime140.dll
            dlls/sspicli:sspicli.dll programs/taskkill:taskkill.exe)
# Modules whose machine type deliberately differs from the bundle's file, as
# <file>:<arch>:<machine>. winedevice.exe is ARM64X so that services.exe can
# start it as an x64 (ARM64EC) process for an x64 driver
# (wine-arm64ec-x64-driver-host-arm64.patch); the bundle's is plain ARM64.
# ntoskrnl.exe and hal.dll are plain ARM64, for the native driver host only:
# the x64 one loads the x86_64 builtins build_x64_kernel makes
# (wine-ntoskrnl-hal-split-arm64-x64-arm64.patch).
# wineboot.exe is ARM64X so that it can run itself as an x64 process to write
# the processor keys x64 code sees (wine-arm64ec-x64-machine-view-arm64.patch).
PE_MACHINE_CHANGES=(winedevice.exe:aarch64-windows:IMAGE_FILE_MACHINE_ARM64X
                    wineboot.exe:aarch64-windows:IMAGE_FILE_MACHINE_ARM64X
                    ntoskrnl.exe:aarch64-windows:IMAGE_FILE_MACHINE_ARM64
                    hal.dll:aarch64-windows:IMAGE_FILE_MACHINE_ARM64
                    csrss.exe:aarch64-windows:IMAGE_FILE_MACHINE_ARM64)
# The Steamworks bridge: Proton's lsteamclient and steam.exe helper, built in
# the Wine tree as dlls/lsteamclient and programs/exevery-steam from
# $PROTON_COMMIT plus patches/proton/SERIES. A Windows game started from Mac
# Steam reaches Mac Steam's steamclient.dylib through it.
PROTON_COMMIT="e78e12322b45bb31e95420a98d41e9aa13c2c07f"
PROTON_LSTEAMCLIENT_SHA256="074975ee4dbccb080809d72b8719345a76601e29b46fe4db515041bc313a982f"
PROTON_PATCHES="$RT_REPO/patches/proton"
# The kernel modules of the x64 (ARM64EC) driver host, which FEX runs: x86_64
# builtins built from the same patched source by a second, x86_64-only
# configure with mingw-w64 gcc, so a driver there sees x64 code, as on
# Windows, instead of ARM64EC entry thunks. Wine's drivers are among them, so
# their files are x64 ones too; the ARM64X ones stay for ARM64 drivers and for
# WINE_EXEVERY_KERNEL=0 (wine-x64-driver-host-x64-drivers-arm64.patch). Their
# unix side is the aarch64 one. As <source dir>:<name> (-> lib/wine/x86_64-windows).
X64_KERNEL_PE=(dlls/ntoskrnl.exe:ntoskrnl.exe dlls/hal:hal.dll
               dlls/cng.sys:cng.sys dlls/hidclass.sys:hidclass.sys dlls/hidparse.sys:hidparse.sys
               dlls/http.sys:http.sys dlls/ksecdd.sys:ksecdd.sys dlls/mouhid.sys:mouhid.sys
               dlls/mountmgr.sys:mountmgr.sys dlls/ndis.sys:ndis.sys dlls/netio.sys:netio.sys
               dlls/nsiproxy.sys:nsiproxy.sys dlls/scsiport.sys:scsiport.sys dlls/tdi.sys:tdi.sys
               dlls/usbd.sys:usbd.sys dlls/winebth.sys:winebth.sys dlls/winebus.sys:winebus.sys
               dlls/winehid.sys:winehid.sys dlls/winexinput.sys:winexinput.sys dlls/wmilib.sys:wmilib.sys)
# Its unix libraries rebuilt the same way, as <source dir>:<name>
# (dlls/<source dir>/<name> -> lib/wine/aarch64-unix/<name>).
UNIX_LIBS=(ntdll:ntdll.so win32u:win32u.so winemac.drv:winemac.so
           winecoreaudio.drv:winecoreaudio.so winemacmf:winemacmf.so
           winebth.sys:winebth.so winebus.sys:winebus.so
           ntoskrnl.exe:ntoskrnl.so mountmgr.sys:mountmgr.so ws2_32:ws2_32.so nsiproxy.sys:nsiproxy.so
           msspellcheckingfacility:msspellcheckingfacility.so odbc32:odbc32.so
           winegstreamer:winegstreamer.so)
# The libraries the bundle's unix side dlopens, as its own build names them.
# win32u.so and winemac.so are configured with these, so a rebuilt one loads
# the same FreeType, EGL and Vulkan loader the shipped one did.
BUNDLE_SONAME_FREETYPE="@loader_path/../../external/libfreetype.6.dylib"
BUNDLE_SONAME_EGL="@loader_path/../../external/libEGL.1.dylib"
BUNDLE_SONAME_VULKAN="@loader_path/../../external/libvulkan.1.dylib"
FREETYPE_PREFIX="/opt/homebrew/opt/freetype"
# winebus.so dlopens the bundle's SDL; only the SDL 2 headers come from here.
BUNDLE_SONAME_SDL2="@loader_path/../../external/libSDL2-2.0.0.dylib"
SDL2_PREFIX="/opt/homebrew/opt/sdl2"

# The DXMT libraries rebuilt (lib/wine/dxgi/dxmt/<arch>/<name>).
# dxgi: the adapter reports an NVIDIA device id under NVEXT (dxmt-metalfx-upscaling-arm64).
# d3d11 imports the PE thunks from winemetal.dll. Replacing the Unix
# winemetal.so alone leaves the bundled thunks on an older call table.
DXMT_DLLS=(d3d11 dxgi winemetal)
# NVIDIA's DLSS entry points answered with MetalFX, built in the arm64ec tree
# only (ARM64X, for x64 games): src/<dir>/<dll>.dll -> dxgi/dxmt/aarch64-windows.
# They are new files, not replacements; nvapi64 answers only when
# DXMT_ENABLE_NVEXT=1, and exevery-core copies nvngx.dll into system32 then.
# Intel XeSS's D3D11 API answered with MetalFX the same way
# (dxmt-xess-metalfx-arm64): libxess_dx11.dll, loaded in place of a game's own.
DXMT_NV_DLLS=(nvapi:nvapi64 nvngx:nvngx xess:libxess_dx11)
# DXMT's own D3D12 (arm64ec tree only, ARM64X): lib/wine/<tree>/aarch64-windows/
# d3d12.dll, which a program gets with WINE_D3D12_IMPL=dxmt.
DXMT_D3D12_TREE="d3d12/dxmt"
# DXMT's unix side, built natively in the arm64ec tree
# (src/winemetal/unix/winemetal.so -> lib/wine/aarch64-unix/winemetal.so; the
# lib/wine/dxgi/dxmt/aarch64-unix copy is a link to it). Its exports may only
# grow by the pipeline cache's own (dxmt-shader-pack-arm64: its functions and
# Objective-C classes) and by libc++ inline instantiations that carry this
# SDK's ABI tag (B8nn<version>; athei built with a newer SDK whose libc++ hides
# them), and by the stats overlay's two entry points for presents DXMT does
# not make (exevery_overlay_*, dxmt-d3d12-overlay-arm64: KosmicKrisp finds
# them with dlsym) and exevery_present_api_v1, the present interface other
# renderers find the same way (src/present/exevery_present.h). Nothing links
# against winemetal.so's C++ symbols: Wine reaches it only through
# __wine_unix_call_funcs. airconv's C API grows by
# SM50GetLibraryExports (dxmt-d3d12-raytracing-arm64: a DXIL library's
# exports), which winemetal.dll reaches through unix call 153 like the other
# SM50 entry points.
DXMT_UNIX_MIN_MACOS="26.4"
DXMT_UNIX_EXTRA_EXPORTS='^_(dxmt_pipeline_cache_|dxmt_recipe_|exevery_overlay_|exevery_present_api_v1$|SM50GetLibraryExports$)|^_OBJC_(CLASS|METACLASS|IVAR)_\$_DXMT(PipelineCache|RecipeRetry)(\.|$)|^__ZNK?St3__1.*B8nn[0-9]+'
# airconv's own C++ (namespaces dxmt and llvm::air) leaks out with default
# visibility and changes with every airconv change; nothing links against it, so
# it may come and go. CheckGSBBIsPassThrough(BasicBlock *) is one more, outside
# the namespaces: dxmt-airconv-geometry-pass-through-arm64 replaces it.
DXMT_UNIX_AIRCONV_EXPORTS='^__ZNK?4dxmt|^__ZNK?4llvm3air|^__Z22CheckGSBBIsPassThroughPN4dxmt4dxbc10BasicBlockE$'
DXMT_LLVM_SCRIPT="$REPO_ROOT/scripts/build-dxmt-llvm-darwin-arm64.sh"
# The Xcode whose Metal Toolchain compiles DXMT's Metal library; the rest of
# the build uses the Command Line Tools' macOS SDK, which has no Metal.
METAL_DEVELOPER_DIR="${EXEVERY_METAL_DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# airconv's helper shaders, as athei/dxmt 10e27ae's CI compiled them into the
# bundle's winemetal.so.
DXMT_AIR_SHA256=(air_msad:661d947fcb74558ff4ec9a09889e5a1dd55ceea5514216042c944780974d22af
                 air_samplepos:b0f8e03002ad250f77f5d44d90a1050705c025c412b0cd8242a3f7c4218a5f28
                 air_tessellation:f1d6f38353b8b400835b01e55f866de2a448917b9a734ddac0288b114745dc74)
# The shader preparation tools (Apache-2.0, after Recall's), built for arm64
# into lib/wine/dxgi/dxmt/tools. They link the renderer's own pipeline cache.
DXMT_TOOLS_SRC="$RT_REPO/src/dxmt-pipeline"
# Runtime-owned extensions loaded by DXMT through versioned interfaces.
DXBC_CODEC_SRC="$RT_REPO/src/dxbc-codec"
EXEVERY_RENDER_SRC="$RT_REPO/src/render"
EXEVERY_D3D12_SRC="$RT_REPO/src/d3d12-upscalers"
# The d3d12.dll of 32-bit programs, which have no Direct3D 12 (its d3d12.c says why it is there)
EXEVERY_D3D12_I386_SRC="$RT_REPO/src/d3d12-unsupported"
# The rest of this block is used only with EXEVERY_KERNEL_DIR.
# The ntoskrnl extension module (exevery_ntoskrnl.dll), which the ported
# kernel patches use for exports implemented outside Wine. Built for aarch64
# (llvm-mingw, arm64/armddk.h) for the native driver host and x86_64 (mingw-w64
# gcc) for the x64 host.
# The i386 kernel image also contains the thunks, so stage its matching DLL.
NTOS_EXT_SRC="$KERNEL_DIR/src/ntoskrnl-ext"
# The licence handshake compiled into it and into fltmgr.sys, and the tool that
# signs the runtime's record. preflight_kernel_licence sets the other two.
LICENCE_SRC="$KERNEL_DIR/src/exevery-licence"
KERNEL_LICENCE_KIND=
KERNEL_LICENCE_DEV_PUBLIC=
NTOS_EXT_ARCHS=(aarch64 x86_64 i386)
# Exevery's Filter Manager (fltmgr.sys), in place of Wine's builtin: aarch64
# (llvm-mingw, arm64/armddk.h) for the native driver host, x86_64 for the x64
# one, and i386.
# A minifilter driver checks that fltmgr.sys is in the kernel module list.
FLTMGR_SRC="$KERNEL_DIR/src/fltmgr"
# Wine's own fltmgr.sys, built from the same Wine source, ships beside it in a
# tree of its own: ntdll.so searches that tree first with WINE_EXEVERY_KERNEL=0
# (wine-ntdll-exevery-kernel-switch-arm64), so an app can run without the
# modules Exevery owns. Its ARM64X file serves the x64 driver host too.
WINE_FLTMGR_TREE="fltmgr/wine"
FLTMGR_ARCHS=(aarch64 x86_64 i386)
# Drivers Wine has none of: the keyboard and mouse class drivers with the port
# drivers below them (src/input), the Windows Filtering Platform for drivers
# (src/fwpkclnt), and the kernel-mode driver framework with its loader
# (src/kmdf, from Microsoft's MIT source, and src/wdfldr), and the routines of
# the graphics engine that drivers import (src/win32k). ntdll.so does not load them with WINE_EXEVERY_KERNEL=0
# (wine-ntdll-exevery-kernel-switch-arm64).
KERNEL_DRIVER_SRCS=("$KERNEL_DIR/src/input" "$KERNEL_DIR/src/fwpkclnt" "$KERNEL_DIR/src/wdfldr" "$KERNEL_DIR/src/kmdf"
                    "$KERNEL_DIR/src/win32k")
KERNEL_DRIVERS=(kbdclass.sys exkbdprt.sys mouclass.sys exmouprt.sys fwpkclnt.sys wdfldr.sys wdf01000.sys win32k.sys)
KERNEL_DRIVER_ARCHS=(aarch64 x86_64)
# The processes that start a Windows session (src/session). wineboot starts
# smss.exe where there is one (wine-wineboot-session-manager-arm64).
KERNEL_SESSION_SRC="$KERNEL_DIR/src/session"
KERNEL_PROGRAMS=(smss.exe wininit.exe winlogon.exe)
# The drivers that every Windows has started, for the x64 driver host they share
# with x64 drivers, and ARM64 for the files of the environment.
KERNEL_SYSTEM_SRC="$KERNEL_DIR/src/system"
KERNEL_SYSTEM_DRIVERS=()
[ ! -s "$KERNEL_SYSTEM_SRC/build.sh" ] || KERNEL_SYSTEM_DRIVERS=($(bash "$KERNEL_SYSTEM_SRC/build.sh" --list))
KMDF_SOURCE="$KERNEL_DIR/third-party/windows-driver-frameworks"
# Exevery's Linux module host (linuxhost.dll), from src/linuxhost: the x86_64
# Windows DLL that runs a Linux library a program brings along. Shipped in
# lib/linuxhost; a prefix loads it only when the user turns the option on
# (EXEVERY_LINUX_MODULE_HOST).
LINUXHOST_SRC="$KERNEL_DIR/src/linuxhost"
# Exevery's window helper (exevery-wm.exe), from src/exevery-wm: run in an
# app's session by exevery-metal-runner --window-helper, it lists the app's
# windows and tray icons and acts on them for the host app. Shipped in
# lib/exevery/aarch64-windows.
EXEVERY_WM_SRC="$RT_REPO/src/exevery-wm"
DXMT_TOOLS=(libpipeline_prepare.dylib pipeline-prepare pipeline-warm)
ATHEI_DXMT_COMMIT="10e27aed3f5ce32c70a64ab05db0d50fb117f270"
# athei/FEX's macos-patched branch: FEX-2611.1 plus athei's macOS series.
ATHEI_FEX_COMMIT="83d5b75d4cb50a739dfa4e72e51ba36605fcac8c"
# The FEX modules rebuilt and staged as lib/wine/aarch64-windows/<name>:
# <cmake target>:<MINGW_TRIPLE>:<Bin/ name>:<staged name>. The ARM64EC module
# runs x64 code, the WOW64 one 32-bit x86 code; mach9 ships the WOW64 one
# under both of its names (libwow64fex.dll, xtajit.dll, byte-identical).
FEX_BUILDS=(
  arm64ecfex:arm64ec-w64-mingw32:libarm64ecfex.dll:libarm64ecfex.dll
  wow64fex:aarch64-w64-mingw32:libwow64fex.dll:libwow64fex.dll
  wow64fex:aarch64-w64-mingw32:libwow64fex.dll:xtajit.dll
)
FEX_DLLS=()
for _b in "${FEX_BUILDS[@]}"; do FEX_DLLS+=("${_b##*:}"); done
DXMT_METALLIB_SHA256="f64d1f9780c209fd994459e553b52c2d3a233cd260955afdd230d405a67fd869"
# DXMT's built-in Metal library (dxmt_command.metal with DXMT_SERIES applied)
# is compiled here, by Xcode's Metal Toolchain (a separate download:
# xcodebuild -downloadComponent MetalToolchain), for macOS 26.4 like the
# bundle's (MACOSX_DEPLOYMENT_TARGET; Metal 4 language, the metallib header
# says macOS 26.4). The output is byte-for-byte reproducible for a given
# toolchain and source, and does not depend on the source's path, so both are
# pinned: the bundle's own metallib (above) predates kernels the D3D12 port
# needs (cs_occlusion_query_resolve, per-slice 3D clears).
DXMT_METAL_TOOLCHAIN="metalfe-32023.928.1"
DXMT_BUILT_METALLIB_SHA256="02c931f102ad972bc2d10c88ba5e12615241fe977f09850b46b7434d08164e09"
LLVM_MINGW_VERSION="20260908"

LOADER_DIR="$RT_REPO/loader"
LOADER_BUNDLE_ID="com.exevery.loader"
# As mach9 builds it, and as LSMinimumSystemVersion says:
# posix_spawnattr_set_4k_page_size_np, the 4K-page re-exec, is macOS 26.4's.
LOADER_MIN_MACOS="26.4"
# The SDK everything macOS-side is built against: mach9's. A newer SDK
# declares functions macOS 26 does not have, and configure then uses them
# (pipe2 in SDK 27.2: ntdll.so then calls a NULL pointer at startup).
MACOS_SDK_VERSION="26.5"

MACH9_VERSION="v0.4.0"
MACH9_SHA256="3b81aac9b93d5652872673b400769ec525f3bc2f1f7e2ec82c9f851d0a0db05d"
ATHEI_WINE_COMMIT="501796b0ed15759127c2a5f415d31570cdee34f3"
ATHEI_WINE_SHA256="64eb9d557ddc1f017517bea16a854717ea60515d3f8a5b89e410a05d0f916e29"
# Wine Mono, unpacked where Wine looks for a shared install
# (share/wine/mono/wine-mono-<version>). The version is the one athei/wine's
# mscoree asks for (WINE_MONO_VERSION in dlls/mscoree/mscoree_private.h). Without
# it every .NET program and every MSI with managed custom actions fails.
WINE_MONO_VERSION="11.3.0"
WINE_MONO_SHA256="54a1b0111c3fe4b785eae688af94d27e64995707ad648b6fee8000381b80d298"
WINE_MONO_SRC_SHA256="9f4f03285fbeed484980efbb1eba1c19069244aea401d2ff1585e3990782edf7"
# Wine Gecko, unpacked where mshtml looks for a shared install
# (share/wine/gecko/wine-gecko-<version>-<arch>), so no prefix needs its own
# copy and nothing is downloaded or installed at first boot. The version is the
# one athei/wine's mshtml asks for (GECKO_VERSION in dlls/appwiz.cpl/addons.c).
# Without it mshtml is off and every embedded web view is an empty box. winehq
# publishes no checksum for these archives (addons.c pins the MSIs only); these
# are of the files as downloaded from dl.winehq.org over HTTPS.
WINE_GECKO_VERSION="2.47.4"
WINE_GECKO_X86_SHA256="2cfc8d5c948602e21eff8a78613e1826f2d033df9672cace87fed56e8310afb6"
WINE_GECKO_X86_64_SHA256="fd88fc7e537d058d7a8abf0c1ebc90c574892a466de86706a26d254710a82814"
# mtld3d, the default Direct3D 9 (Zlib). athei's release is the reference: it
# fixes the files and their exports. The mach9 v0.4.0 bundle carries v0.15.5,
# whose depth-only passes do not reach the whole depth surface.
MTLD3D_VERSION="v0.21.0"
MTLD3D_SHA256="f3112c6d54c67a375e09208aba3eae54b3dab624a8cd1cb1076b2f282e477183"
MTLD3D_FILES=(aarch64-unix/mtld3d.so aarch64-windows/d3d9.dll aarch64-windows/mtld3d.dll
              i386-windows/d3d9.dll i386-windows/mtld3d.dll)
# Its Direct3D 8, for 32-bit programs (there are no others), in a tree of its
# own: wine-ntdll-d3d8-follows-d3d9-arm64 says who gets it.
MTLD3D_D3D8_TREE="d3d8/mtld3d"
MTLD3D_D3D8_FILE="i386-windows/d3d8.dll"
# What ships is built here, from the tag's source plus patches/mtld3d/SERIES:
# the unix half with cargo, the Windows half by scripts/build-mtld3d-windows.sh.
# Neither needs Microsoft's CRT or SDK: the C runtime is llvm-mingw's and ntdll's
# import library Wine's.
# One Rust for both halves, Rust's own build of this version: Homebrew's names
# itself differently and refuses the standard library of the Windows targets.
MTLD3D_RUST_VERSION="1.100.0"
EXEVERY_MTLD3D_RUST="${EXEVERY_MTLD3D_RUST:-}"
MTLD3D_COMMIT="1148014c763a3f350db0c0bf6f48b2a7f3d79282"
MTLD3D_PATCHES="$RT_REPO/patches/mtld3d"
# libinotify-kqueue: without inotify wineserver never signals a directory change
# (FindFirstChangeNotification, ReadDirectoryChangesW).
LIBINOTIFY_VERSION="20240724"
LIBINOTIFY_SHA256="5cc3fb7af407b17b7daa871cc98bb882716c4b5c296fadfb66bfe86c37cc599c"

LLVM_BIN="/opt/homebrew/opt/llvm@20/bin"
LLD_BIN="/opt/homebrew/opt/lld@20/bin"
# The compiler for the aarch64, arm64ec and x86_64 PE side: llvm-mingw's clang,
# which finds its own lld. Not Homebrew LLVM: llvm@20 (20.1.8) and llvm@22
# (22.1.4) emit an ARM64EC variadic exit thunk that passes x4/x5 instead of
# copying the stack arguments, so a variadic call from x64 code gets wrong ones.
# check_pe_compiler compiles a canary and refuses a compiler that does this.
PE_CC_VERSION="clang version 23.1.1 (https://github.com/llvm/llvm-project.git 6dfe1677ab8dffbc6ec13d53a1e0215d75147689)"
pe_cc() { echo "${EXEVERY_LLVM_MINGW_DIR:?}/bin/clang"; }

# A compiler, through ccache when that is asked for: Wine is compiled in a fresh
# folder each time, and a file that did not change comes from the cache. By its
# version, because /usr/bin/clang only starts the compiler of the chosen Xcode.
export CCACHE_COMPILERCHECK='%compiler% --version'
cached() { echo "${EXEVERY_BUILD_CCACHE:+$EXEVERY_BUILD_CCACHE }$1"; }

# Compiler flags that keep this Mac's folders out of what is built: __FILE__
# (Wine names its critical sections and assertions with it) and debug info get
# a neutral prefix. The last match wins, so the widest folder comes first. Only
# those two change: the folders Wine looks in at run time are -D strings
# (BINDIR, LIBDIR, DATADIR), which configure's /usr/local prefix decides.
c_path_maps() {
  echo "-ffile-prefix-map=$HOME=/exevery/home -ffile-prefix-map=$BUILD_DIR=/exevery/build -ffile-prefix-map=$WINE_SRC=/exevery/wine"
}

die() { echo "ERROR: $*" >&2; exit 1; }
# grep -q for a pipe. It reads all of the input first: grep -q leaves at the
# first match, and under pipefail the command before it then counts as failed.
seen() { local input; input="$(cat)"; grep -q "$@" <<< "$input"; }
sha256() { shasum -a 256 "$1" | awk '{print $1}'; }

# >>> resume helpers
# A piece's inputs are described by a resume_inputs_<piece> function printing
# lines made with these helpers; the description itself is the stamp.
resume_sha() { shasum -a 256 | awk '{print $1}'; }
resume_file() {
  if [ -f "$2" ]; then printf 'file %s %s\n' "$1" "$(resume_sha < "$2")"; else printf 'file %s missing\n' "$1"; fi
}
# Every file and link under a directory: path, executable bit, content.
resume_tree() {
  local label="$1" dir="$2"
  if [ ! -d "$dir" ]; then printf 'tree %s missing\n' "$label"; return 0; fi
  printf 'tree %s %s\n' "$label" "$(cd "$dir" && find . \( -type f -o -type l \) ! -name .DS_Store | LC_ALL=C sort \
    | while IFS= read -r f; do
        if [ -L "$f" ]; then printf 'L %s %s\n' "$f" "$(readlink "$f")"
        else printf 'F %s %s %s\n' "$f" "$([ -x "$f" ] && echo x || echo -)" "$(resume_sha < "$f")"; fi
      done | resume_sha)"
}
# A patch series, read the way the build reads it: the list, then each patch.
resume_series() {
  local label="$1" series="$2" dir="$3" name
  resume_file "series:$label" "$series"
  [ -f "$series" ] || return 0
  while read -r name; do
    case "$name" in ''|'#'*) continue ;; esac
    resume_file "patch:$label/$name" "$dir/$name"
  done < "$series"
}
# The build steps' own code, as bash holds it.
resume_fn() {
  local f
  for f; do
    declare -F "$f" >/dev/null || { printf 'fn %s undefined\n' "$f"; return 1; }
    printf 'fn %s %s\n' "$f" "$(declare -f "$f" | resume_sha)"
  done
}
# Script variables (scalars or arrays); an unset one fails the description.
resume_vars() {
  local v
  for v; do eval "printf 'var %s=%s\n' \"\$v\" \"\${$v[*]}\""; done
}
resume_env() {
  local v
  for v; do printf 'env %s=%s\n' "$v" "${!v-<unset>}"; done
}
# A library that is only linked against: its name, versions and exported symbols
# decide the output, not its code.
resume_linked() {
  local seen_by_linker
  [ -f "$2" ] || return 1
  seen_by_linker="$(otool -D "$2" | tail -n +2; otool -l "$2" | grep -E '^ *(cmd LC_(ID_DYLIB|BUILD_VERSION|REEXPORT_DYLIB)|current version|compatibility version|minos|platform) *'
    nm -gU "$2" | awk '{print $2, $3}' | LC_ALL=C sort)" || return 1
  printf 'linked %s %s\n' "$1" "$(resume_sha <<< "$seen_by_linker")"
}
# The build id of a piece this one is built from: a new one each time it builds.
resume_dep() { printf 'dep %s %s\n' "$1" "$(cat "$RESUME_DIR/$1.id" 2>/dev/null || echo none)"; }

# resume_check PIECE DESCRIBE OUTPUT...: succeeds when PIECE may be reused.
# Always records what PIECE would be built from (for resume_done); reuses only
# with EXEVERY_BUILD_RESUME=1, a stamp equal to that, and every OUTPUT present
# and not modified after the stamp was written.
resume_check() {
  local name="$1" describe="$2" stamp="$RESUME_DIR/$1.stamp" out changed
  shift 2
  mkdir -p "$RESUME_DIR"
  rm -f "$RESUME_DIR/$name.want"
  if ! "$describe" > "$RESUME_DIR/$name.want.tmp"; then
    rm -f "$RESUME_DIR/$name.want.tmp"
    [ "$RESUME" = 1 ] && die "cannot describe what $name is built from"
    return 1
  fi
  mv -f "$RESUME_DIR/$name.want.tmp" "$RESUME_DIR/$name.want"
  RESUME_CHECKED+=("$name:$describe")
  [ "$RESUME" = 1 ] || return 1
  if [ ! -f "$stamp" ]; then
    echo "==> resume: $name has no stamp; building it"
    return 1
  fi
  if ! cmp -s "$stamp" "$RESUME_DIR/$name.want"; then
    echo "==> resume: what $name is built from changed; rebuilding it (< stamp, > now):"
    diff "$stamp" "$RESUME_DIR/$name.want" | grep '^[<>]' | head -20 | sed 's/^/    /' || true
    return 1
  fi
  for out; do
    if [ ! -e "$out" ]; then
      echo "==> resume: $name's $out is gone; rebuilding it"
      return 1
    fi
    changed="$(find "$out" -newer "$stamp" -print 2>/dev/null | head -1 || true)"
    if [ -n "$changed" ]; then
      echo "==> resume: $changed changed after $name's stamp; rebuilding it"
      return 1
    fi
  done
  echo "==> resume: reusing $name (built from exactly these inputs before)"
  RESUME_REUSED+=("$name")
  return 0
}
resume_begin() {
  rm -f "$RESUME_DIR/$1.stamp" "$RESUME_DIR/$1.id"
  RESUME_BUILT+=("$1")
}
# The stamp is the description taken before the build started, written only
# once the piece built, with a fresh mtime: its outputs are all older.
resume_done() {
  [ -f "$RESUME_DIR/$1.want" ] || return 0
  printf '%s %s %s\n' "$(date -u +%Y%m%dT%H%M%SZ)" "$$" "$RANDOM$RANDOM" > "$RESUME_DIR/$1.id"
  cp -f "$RESUME_DIR/$1.want" "$RESUME_DIR/$1.stamp"
}
# Before packing: every piece's inputs must still be what its stamp says, or
# the provenance written from today's patch files would not describe it.
resume_verify() {
  [ "$RESUME" = 1 ] || return 0
  local entry name
  echo "==> resume: checking every piece's inputs are still what it was built from"
  RESUME_TOOLCHAIN="$(cd / && resume_toolchain)"
  for entry in ${RESUME_CHECKED[@]+"${RESUME_CHECKED[@]}"}; do
    name="${entry%%:*}"
    "${entry#*:}" > "$RESUME_DIR/$name.now" || die "cannot describe what $name is built from"
    if ! cmp -s "$RESUME_DIR/$name.stamp" "$RESUME_DIR/$name.now"; then
      diff "$RESUME_DIR/$name.stamp" "$RESUME_DIR/$name.now" | grep '^[<>]' | head -20 | sed 's/^/    /' >&2 || true
      die "what $name is built from changed during this build (< built from, > now); run it again"
    fi
    rm -f "$RESUME_DIR/$name.now"
  done
}
# <<< resume helpers

# Everything a piece's output can depend on beyond its own inputs: the tools,
# SDK and environment. Taken once per run (resume_init) and again by
# resume_verify.
resume_toolchain() {
  local t brew
  echo "bash $BASH_VERSION"
  echo "macos $(sw_vers -productVersion 2>/dev/null) $(sw_vers -buildVersion 2>/dev/null)"
  echo "sdk ${SDKROOT:-} $(xcrun --show-sdk-version 2>/dev/null) $(xcrun --show-sdk-build-version 2>/dev/null)"
  echo "developer-dir $(xcode-select -p 2>/dev/null)"
  echo "metal $METAL_DEVELOPER_DIR $(DEVELOPER_DIR="$METAL_DEVELOPER_DIR" /usr/bin/xcrun -sdk macosx metal --version 2>/dev/null | head -1)"
  echo "llvm-mingw ${EXEVERY_LLVM_MINGW_DIR:-}"
  for t in /usr/bin/clang /usr/bin/cc /usr/bin/c++ "$LLVM_BIN/clang" "$LLD_BIN/lld-link" \
           "${EXEVERY_LLVM_MINGW_DIR:-}/bin/clang" "${EXEVERY_LLVM_MINGW_DIR:-}/bin/arm64ec-w64-mingw32-g++" \
           "${EXEVERY_LLVM_MINGW_DIR:-}/bin/i686-w64-mingw32-g++" "${EXEVERY_LLVM_MINGW_DIR:-}/bin/llvm-strip"; do
    echo "tool $t $("$t" --version 2>/dev/null | head -1)"
  done
  for t in i686-w64-mingw32-gcc i686-w64-mingw32-objcopy x86_64-w64-mingw32-gcc x86_64-w64-mingw32-objcopy \
           meson ninja cmake cargo rustc python3 pkg-config patch tar rsync bison flex; do
    echo "tool $t $(command -v "$t" || echo missing) $("$t" --version 2>/dev/null | head -1)"
  done
  for brew in /opt/homebrew ${EXEVERY_BREW_PREFIX:+"$EXEVERY_BREW_PREFIX"}; do
    for t in freetype sdl2 bison llvm llvm@20 lld@20 spirv-llvm-translator spirv-tools; do
      echo "brew $brew/opt/$t $(readlink "$brew/opt/$t" 2>/dev/null || echo missing)"
    done
  done
  resume_env PATH CC CXX OBJC OBJCXX CFLAGS CXXFLAGS OBJCFLAGS CPPFLAGS LDFLAGS MACOSX_DEPLOYMENT_TARGET \
    SDKROOT DEVELOPER_DIR PKG_CONFIG_PATH PKG_CONFIG_LIBDIR EXEVERY_BREW_PREFIX FLTMGR_EXTRA_CFLAGS
  env | LC_ALL=C sort | grep -E '^(CARGO|RUST)' || true
}

resume_init() {
  RESUME_TOOLCHAIN="$(cd / && resume_toolchain)"
  [ "$RESUME" = 1 ] && echo "==> Resuming: pieces built before from the same inputs are reused ($RESUME_DIR)"
  return 0
}

# What each piece is built from. Conservative: when in doubt, it is listed.
resume_inputs_wine_src() {
  echo "piece wine-src"; echo "$RESUME_TOOLCHAIN"
  resume_vars ATHEI_WINE_COMMIT ATHEI_WINE_SHA256 PROTON_COMMIT PROTON_LSTEAMCLIENT_SHA256
  resume_series wine "$RT_REPO/patches/SERIES" "$WINE_PATCHES"
  resume_series proton "$PROTON_PATCHES/SERIES" "$PROTON_PATCHES"
  resume_fn extract_wine_source apply_patches add_steam_bridge_sources
}
resume_inputs_libinotify() {
  echo "piece libinotify"; echo "$RESUME_TOOLCHAIN"
  resume_vars LIBINOTIFY_VERSION LIBINOTIFY_SHA256
  resume_fn libinotify_compile
}
resume_inputs_wine_build() {
  echo "piece wine-build"; echo "$RESUME_TOOLCHAIN"
  resume_file gstreamer-plugins.sh "$RT_REPO/scripts/build-gstreamer-plugins.sh"
  resume_dep wine-src; resume_dep libinotify
  resume_vars MACH9_SHA256 UNIX_LIBS PE_MODULES BUNDLE_SONAME_FREETYPE BUNDLE_SONAME_EGL BUNDLE_SONAME_VULKAN \
    BUNDLE_SONAME_SDL2 FREETYPE_PREFIX SDL2_PREFIX LLVM_BIN LLD_BIN LOADER_MIN_MACOS MACOS_SDK_VERSION PE_CC_VERSION
  resume_file sdk-compat.h "$BUILD_DIR/sdk-compat.h"
  resume_fn build_wine_tree pe_archs pe_cc c_path_maps
}
resume_inputs_wine_x64() {
  echo "piece wine-x64"; echo "$RESUME_TOOLCHAIN"
  resume_dep wine-src
  resume_vars X64_KERNEL_PE LLVM_BIN LLD_BIN
  resume_file sdk-compat.h "$BUILD_DIR/sdk-compat.h"
  resume_fn build_x64_kernel c_path_maps
}
# DXMT also links against the stage: winemetal.so against its winemac.so and
# ntdll.so (ours by then), the PE side against mach9's import libraries.
resume_inputs_dxmt() {
  local w="$BUILD_DIR/stage/wine" arch lib
  echo "piece dxmt"; echo "$RESUME_TOOLCHAIN"
  resume_vars ATHEI_DXMT_COMMIT MACH9_SHA256 DXMT_DLLS DXMT_NV_DLLS DXMT_D3D12_TREE DXMT_UNIX_MIN_MACOS \
    DXMT_METALLIB_SHA256 DXMT_AIR_SHA256 METAL_DEVELOPER_DIR DXMT_METAL_TOOLCHAIN EXEVERY_DXMT_LLVM_DIR
  resume_file llvm-build "$EXEVERY_DXMT_LLVM_DIR/EXEVERY_LLVM_BUILD.json"
  resume_series dxmt "$RT_REPO/patches/DXMT_SERIES" "$DXMT_PATCHES"
  resume_file stage:bin/winebuild "$w/bin/winebuild"
  for lib in winemac.so ntdll.so; do resume_linked "stage:aarch64-unix/$lib" "$w/lib/wine/aarch64-unix/$lib"; done
  for arch in aarch64-windows i386-windows; do
    for lib in libwinecrt0.a libntdll.a libdbghelp.a; do resume_file "stage:$arch/$lib" "$w/lib/wine/$arch/$lib"; done
  done
  resume_fn dxmt_patched_source dxmt_prepare_tools dxmt_compile extract_metallib extract_air_shaders
}
resume_inputs_fex() {
  echo "piece fex"; echo "$RESUME_TOOLCHAIN"
  resume_vars ATHEI_FEX_COMMIT FEX_BUILDS
  resume_series fex "$RT_REPO/patches/FEX_SERIES" "$FEX_PATCHES"
  resume_fn fex_compile
}
resume_inputs_kosmickrisp() {
  echo "piece kosmickrisp"; echo "$RESUME_TOOLCHAIN"
  resume_vars ATHEI_MESA_COMMIT KK_DYLIB
  resume_file build-kosmickrisp.sh "$REPO_ROOT/scripts/build-kosmickrisp.sh"
  resume_series mesa "$RT_REPO/patches/MESA_SERIES" "$RT_REPO/patches/mesa"
  resume_fn build_kosmickrisp
}
resume_inputs_mtld3d_unix() {
  echo "piece mtld3d-unix"; echo "$RESUME_TOOLCHAIN"
  resume_vars MTLD3D_VERSION MTLD3D_COMMIT MTLD3D_SHA256 MTLD3D_RUST_VERSION
  resume_series mtld3d "$MTLD3D_PATCHES/SERIES" "$MTLD3D_PATCHES"
  resume_fn mtld3d_source mtld3d_compile c_path_maps
}
resume_inputs_mtld3d_windows() {
  local w="$BUILD_DIR/stage/wine" arch lib
  echo "piece mtld3d-windows"; echo "$RESUME_TOOLCHAIN"
  resume_vars MTLD3D_VERSION MTLD3D_COMMIT MTLD3D_SHA256 MTLD3D_RUST_VERSION
  resume_series mtld3d "$MTLD3D_PATCHES/SERIES" "$MTLD3D_PATCHES"
  resume_file build-mtld3d-windows.sh "$REPO_ROOT/scripts/build-mtld3d-windows.sh"
  resume_file stage:bin/winebuild "$w/bin/winebuild"
  for arch in aarch64-windows i386-windows; do
    for lib in libwinecrt0.a libntdll.a; do resume_file "stage:$arch/$lib" "$w/lib/wine/$arch/$lib"; done
  done
  resume_fn mtld3d_source c_path_maps
}
resume_inputs_ntoskrnl_ext() {
  echo "piece ntoskrnl-ext"; echo "$RESUME_TOOLCHAIN"
  resume_vars NTOS_EXT_ARCHS KERNEL_LICENCE_DEV_PUBLIC
  resume_tree src/ntoskrnl-ext "$NTOS_EXT_SRC"
  resume_tree src/fltmgr/arm64 "$FLTMGR_SRC/arm64"
  resume_tree src/exevery-licence "$LICENCE_SRC"
  resume_fn stage_ntoskrnl_ext
}
resume_inputs_fltmgr() {
  echo "piece fltmgr"; echo "$RESUME_TOOLCHAIN"
  resume_vars FLTMGR_ARCHS KERNEL_LICENCE_DEV_PUBLIC
  resume_tree src/fltmgr "$FLTMGR_SRC"
  resume_tree src/exevery-licence "$LICENCE_SRC"
  resume_fn stage_exevery_fltmgr
}
resume_inputs_kernel_drivers() {
  local src
  echo "piece kernel-drivers"; echo "$RESUME_TOOLCHAIN"
  resume_vars KERNEL_DRIVERS KERNEL_DRIVER_ARCHS KERNEL_LICENCE_DEV_PUBLIC
  for src in "${KERNEL_DRIVER_SRCS[@]}"; do resume_tree "src/${src##*/}" "$src"; done
  resume_vars KERNEL_PROGRAMS KERNEL_SYSTEM_DRIVERS; resume_tree src/session "$KERNEL_SESSION_SRC"; resume_tree src/system "$KERNEL_SYSTEM_SRC"
  resume_tree third-party/windows-driver-frameworks "$KMDF_SOURCE"
  resume_tree src/fltmgr/arm64 "$FLTMGR_SRC/arm64"
  resume_tree src/exevery-licence "$LICENCE_SRC"
  resume_fn stage_kernel_drivers
}
resume_inputs_linuxhost() {
  echo "piece linuxhost"; echo "$RESUME_TOOLCHAIN"
  resume_tree src/linuxhost "$LINUXHOST_SRC"
  resume_fn stage_linuxhost
}
resume_inputs_linux_userland() {
  echo "piece linux-userland"; echo "$RESUME_TOOLCHAIN"
  resume_tree src/linuxhost "$LINUXHOST_SRC"
  resume_tree userland-sources "$EXEVERY_LINUX_USERLAND_SRC"
  resume_fn stage_linux_userland
}
resume_inputs_exevery_wm() {
  echo "piece exevery-wm"; echo "$RESUME_TOOLCHAIN"
  resume_tree src/exevery-wm "$EXEVERY_WM_SRC"
  resume_fn stage_exevery_wm
}

preflight() {
  SDKROOT="$(xcrun --sdk "macosx$MACOS_SDK_VERSION" --show-sdk-path 2>/dev/null)" \
    && [ -d "$SDKROOT" ] || die "the macOS $MACOS_SDK_VERSION SDK is not installed (Command Line Tools ship it)"
  export SDKROOT
  [ "$(xcrun --show-sdk-version)" = "$MACOS_SDK_VERSION" ] || die "xcrun does not use the macOS $MACOS_SDK_VERSION SDK"
  [[ "$REVISION" =~ ^[0-9A-Za-z][0-9A-Za-z.-]*$ ]] || die "REVISION does not hold one revision"
  [ "${EXEVERY_RUNTIME_REVISION:-$REVISION}" = "$REVISION" ] || die "EXEVERY_RUNTIME_REVISION is $EXEVERY_RUNTIME_REVISION, but REVISION says $REVISION"
  if [ -f "$RT_REPO/PUBLISHED_REVISIONS" ] && grep -qx "$REVISION" "$RT_REPO/PUBLISHED_REVISIONS"; then
    die "$REVISION is published; revisions are immutable, pick a new one"
  fi
  [ -f "${EXEVERY_MACH9_TARBALL:-}" ] || die "set EXEVERY_MACH9_TARBALL to wine-$MACH9_VERSION-macos-arm64.tar.xz"
  [ -f "${EXEVERY_ATHEI_WINE_TARBALL:-}" ] || die "set EXEVERY_ATHEI_WINE_TARBALL to the athei/wine $ATHEI_WINE_COMMIT source tarball"
  [ "$(sha256 "$EXEVERY_MACH9_TARBALL")" = "$MACH9_SHA256" ] || die "mach9 tarball sha256 mismatch"
  [ -f "${EXEVERY_MTLD3D_TARBALL:-}" ] || die "set EXEVERY_MTLD3D_TARBALL to the athei/mtld3d $MTLD3D_VERSION release's mtld3d.tar.xz"
  [ "$(sha256 "$EXEVERY_MTLD3D_TARBALL")" = "$MTLD3D_SHA256" ] || die "mtld3d tarball sha256 mismatch"
  [ "$(git -C "${EXEVERY_MTLD3D_SRC:-/nonexistent}" rev-parse HEAD 2>/dev/null)" = "$MTLD3D_COMMIT" ] \
    || die "set EXEVERY_MTLD3D_SRC to a git checkout of athei/mtld3d at $MTLD3D_COMMIT ($MTLD3D_VERSION)"
  check_mtld3d_rust
  while read -r name; do
    case "$name" in ''|'#'*) continue ;; esac
    [ -f "$MTLD3D_PATCHES/$name" ] || die "patch $name is missing from $MTLD3D_PATCHES"
  done < "$MTLD3D_PATCHES/SERIES"
  [ -d "${EXEVERY_GST_SOURCES:-}" ] || die "set EXEVERY_GST_SOURCES to the folder of GStreamer's, libogg's and libvorbis's source archives"
  [ -f "${EXEVERY_LIBINOTIFY_TARBALL:-}" ] || die "set EXEVERY_LIBINOTIFY_TARBALL to libinotify-$LIBINOTIFY_VERSION.tar.gz"
  [ "$(sha256 "$EXEVERY_LIBINOTIFY_TARBALL")" = "$LIBINOTIFY_SHA256" ] || die "libinotify tarball sha256 mismatch"
  [ -f "${EXEVERY_WINE_MONO_TARBALL:-}" ] || die "set EXEVERY_WINE_MONO_TARBALL to wine-mono-$WINE_MONO_VERSION-x86.tar.xz"
  [ "$(sha256 "$EXEVERY_WINE_MONO_TARBALL")" = "$WINE_MONO_SHA256" ] || die "Wine Mono tarball sha256 mismatch"
  [ -f "${EXEVERY_WINE_MONO_SRC_TARBALL:-}" ] || die "set EXEVERY_WINE_MONO_SRC_TARBALL to wine-mono-$WINE_MONO_VERSION-src.tar.xz"
  [ "$(sha256 "$EXEVERY_WINE_MONO_SRC_TARBALL")" = "$WINE_MONO_SRC_SHA256" ] || die "Wine Mono source tarball sha256 mismatch"
  [ -f "${EXEVERY_WINE_GECKO_X86_TARBALL:-}" ] || die "set EXEVERY_WINE_GECKO_X86_TARBALL to wine-gecko-$WINE_GECKO_VERSION-x86.tar.xz"
  [ "$(sha256 "$EXEVERY_WINE_GECKO_X86_TARBALL")" = "$WINE_GECKO_X86_SHA256" ] || die "Wine Gecko x86 tarball sha256 mismatch"
  [ -f "${EXEVERY_WINE_GECKO_X86_64_TARBALL:-}" ] || die "set EXEVERY_WINE_GECKO_X86_64_TARBALL to wine-gecko-$WINE_GECKO_VERSION-x86_64.tar.xz"
  [ "$(sha256 "$EXEVERY_WINE_GECKO_X86_64_TARBALL")" = "$WINE_GECKO_X86_64_SHA256" ] || die "Wine Gecko x86_64 tarball sha256 mismatch"
  [ -f "${EXEVERY_PROTON_LSTEAMCLIENT_TARBALL:-}" ] \
    || die "set EXEVERY_PROTON_LSTEAMCLIENT_TARBALL to the Proton $PROTON_COMMIT lsteamclient archive"
  [ "$(sha256 "$EXEVERY_PROTON_LSTEAMCLIENT_TARBALL")" = "$PROTON_LSTEAMCLIENT_SHA256" ] \
    || die "Proton lsteamclient archive sha256 mismatch"
  while read -r name; do
    case "$name" in ''|'#'*) continue ;; esac
    [ -f "$PROTON_PATCHES/$name" ] || die "patch $name is missing from $PROTON_PATCHES"
  done < "$PROTON_PATCHES/SERIES"
  local wine_sha
  wine_sha="$(sha256 "$EXEVERY_ATHEI_WINE_TARBALL")"
  if [ "$ATHEI_WINE_SHA256" != "$wine_sha" ]; then
    die "athei/wine tarball sha256 $wine_sha does not match the pinned $ATHEI_WINE_SHA256"
  fi
  git -C "${EXEVERY_ATHEI_DXMT_SRC:-/nonexistent}" rev-parse HEAD >/dev/null 2>&1 \
    || die "set EXEVERY_ATHEI_DXMT_SRC to a git checkout of athei/dxmt"
  git -C "${EXEVERY_ATHEI_FEX_SRC:-/nonexistent}" rev-parse HEAD >/dev/null 2>&1 \
    || die "set EXEVERY_ATHEI_FEX_SRC to a git checkout of athei/FEX"
  [ "$(git -C "${EXEVERY_ATHEI_MESA_SRC:-/nonexistent}" rev-parse HEAD 2>/dev/null)" = "$ATHEI_MESA_COMMIT" ] \
    || die "set EXEVERY_ATHEI_MESA_SRC to a git checkout of athei/mesa at $ATHEI_MESA_COMMIT"
  command -v cmake >/dev/null || die "missing build tool (cmake)"
  while read -r name; do
    case "$name" in ''|'#'*) continue ;; esac
    [ -f "$FEX_PATCHES/$name" ] || die "patch $name is missing from $FEX_PATCHES"
  done < "$RT_REPO/patches/FEX_SERIES"
  case "$(basename "${EXEVERY_LLVM_MINGW_DIR:-}")" in
    "llvm-mingw-$LLVM_MINGW_VERSION-"*) ;;
    *) die "set EXEVERY_LLVM_MINGW_DIR to llvm-mingw-$LLVM_MINGW_VERSION-ucrt-macos-universal" ;;
  esac
  for tool in arm64ec-w64-mingw32-g++ i686-w64-mingw32-g++ llvm-strip llvm-readobj clang lld-link; do
    [ -x "$EXEVERY_LLVM_MINGW_DIR/bin/$tool" ] || die "llvm-mingw has no $tool"
  done
  [ "$("$(pe_cc)" --version | head -1)" = "$PE_CC_VERSION" ] \
    || die "llvm-mingw's clang is not $PE_CC_VERSION"
  for tool in meson ninja; do command -v "$tool" >/dev/null || die "missing build tool ($tool)"; done
  preflight_dxmt_llvm
  while read -r name; do
    case "$name" in ''|'#'*) continue ;; esac
    [ -f "$DXMT_PATCHES/$name" ] || die "patch $name is missing from $DXMT_PATCHES"
  done < "$RT_REPO/patches/DXMT_SERIES"
  [ -f "$FREETYPE_PREFIX/include/freetype2/ft2build.h" ] || die "missing FreeType headers ($FREETYPE_PREFIX, brew install freetype)"
  [ -f "$SDL2_PREFIX/include/SDL2/SDL.h" ] || die "missing SDL 2 headers ($SDL2_PREFIX, brew install sdl2)"
  for tool in "$LLVM_BIN/clang" "$LLD_BIN/lld-link" "$(command -v i686-w64-mingw32-gcc || true)" "$(command -v i686-w64-mingw32-objcopy || true)" "$(command -v x86_64-w64-mingw32-gcc || true)" "$(command -v x86_64-w64-mingw32-objcopy || true)" "$(command -v zstd || true)"; do
    [ -n "$tool" ] && [ -x "$tool" ] || die "missing build tool ($tool)"
  done
  while read -r name; do
    case "$name" in ''|'#'*) continue ;; esac
    [ -f "$WINE_PATCHES/$name" ] || die "patch $name is missing from $WINE_PATCHES"
  done < "$RT_REPO/patches/SERIES"
  preflight_loader_signing
  preflight_kernel
}

# The LLVM winemetal.so's airconv links: exactly what
# build-dxmt-llvm-darwin-arm64.sh builds (its source sha256 and cmake options).
preflight_dxmt_llvm() {
  [ -f "${EXEVERY_DXMT_LLVM_DIR:-/nonexistent}/EXEVERY_LLVM_BUILD.json" ] \
    || die "set EXEVERY_DXMT_LLVM_DIR to an LLVM built by scripts/build-dxmt-llvm-darwin-arm64.sh"
  python3 -I - "$EXEVERY_DXMT_LLVM_DIR/EXEVERY_LLVM_BUILD.json" "$("$DXMT_LLVM_SCRIPT" --expect)" <<'PY' \
    || die "EXEVERY_DXMT_LLVM_DIR is not the LLVM build-dxmt-llvm-darwin-arm64.sh pins"
import json, sys
have, want = json.load(open(sys.argv[1])), json.loads(sys.argv[2])
bad = [k for k in want if have.get(k) != want[k]]
for k in bad:
    print(f"ERROR: EXEVERY_LLVM_BUILD.json {k} is {have.get(k)!r}, not {want[k]!r}", file=sys.stderr)
sys.exit(1 if bad else 0)
PY
  local lib
  for lib in libLLVMCore.a libLLVMPasses.a libLLVMBitWriter.a libLLVMSupport.a; do
    [ -f "$EXEVERY_DXMT_LLVM_DIR/lib/$lib" ] || die "EXEVERY_DXMT_LLVM_DIR has no lib/$lib"
  done
  [ -f "$DXMT_TOOLS_SRC/pipeline_prepare.m" ] && [ -f "$DXMT_TOOLS_SRC/pipeline_warm.m" ] \
    || die "missing the shader preparation tool sources ($DXMT_TOOLS_SRC)"
  DEVELOPER_DIR="$METAL_DEVELOPER_DIR" /usr/bin/xcrun -sdk macosx metal --version 2>/dev/null \
    | seen -F "($DXMT_METAL_TOOLCHAIN)" \
    || die "Xcode at $METAL_DEVELOPER_DIR (EXEVERY_METAL_DEVELOPER_DIR) has no Metal Toolchain $DXMT_METAL_TOOLCHAIN (xcodebuild -downloadComponent MetalToolchain)"
}

# With EXEVERY_KERNEL_DIR, everything its modules need; without it, nothing.
preflight_kernel() {
  local d
  if [ -z "$KERNEL_DIR" ]; then
    [ "${EXEVERY_EMIT_REPO_MANIFEST:-0}" != 1 ] || die "the repository's manifest describes the runtime Exevery releases, which has its kernel modules: set EXEVERY_KERNEL_DIR or unset EXEVERY_EMIT_REPO_MANIFEST"
    echo "==> No EXEVERY_KERNEL_DIR: building without Exevery's kernel modules and Linux module host"
    return 0
  fi
  for d in "$NTOS_EXT_SRC/build.sh" "$LICENCE_SRC/licence.py" "$FLTMGR_SRC/build.sh" "${KERNEL_DRIVER_SRCS[@]/%//build.sh}" "$LINUXHOST_SRC/build.sh" "$KERNEL_DIR/src/catalog/make-system-catalog.py" "$EXEVERY_KERNEL_TERMS"; do
    [ -s "$d" ] || die "EXEVERY_KERNEL_DIR is not a checkout of Exevery's kernel modules (no $d)"
  done
  [ -d "${EXEVERY_LINUX_USERLAND_SRC:-}" ] || die "set EXEVERY_LINUX_USERLAND_SRC to the musl/compiler-rt/libunwind tarballs' directory"
  preflight_kernel_licence
}

# Fails closed: without the key there is no record, and without the record the
# modules do not run. A release needs the key whose public half they hold.
preflight_kernel_licence() {
  local public
  [ -n "${EXEVERY_KERNEL_LICENCE_KEY:-}" ] || die "set EXEVERY_KERNEL_LICENCE_KEY to the private key for the kernel modules' licence record"
  public="$(python3 -I "$LICENCE_SRC/licence.py" public "$EXEVERY_KERNEL_LICENCE_KEY")" || die "EXEVERY_KERNEL_LICENCE_KEY is not usable"
  if [ "${EXEVERY_KERNEL_LICENCE_DEVELOPMENT:-0}" = 1 ]; then
    [ "${EXEVERY_EMIT_REPO_MANIFEST:-0}" != 1 ] || die "a runtime with a development licence key is not for release: unset EXEVERY_EMIT_REPO_MANIFEST"
    KERNEL_LICENCE_KIND=development
    KERNEL_LICENCE_DEV_PUBLIC="$public"
  else
    grep -qF "\"$public\"" "$LICENCE_SRC/release_key.h" \
      || die "EXEVERY_KERNEL_LICENCE_KEY is not the release key (release_key.h beside licence.py); for your own key set EXEVERY_KERNEL_LICENCE_DEVELOPMENT=1"
    KERNEL_LICENCE_KIND=release
    KERNEL_LICENCE_DEV_PUBLIC=
  fi
}

# Fails closed: without our profile and identity there is no loader that can
# run, so nothing is built.
preflight_loader_signing() {
  [ -f "${EXEVERY_LOADER_PROFILE:-}" ] || die "set EXEVERY_LOADER_PROFILE to the $LOADER_BUNDLE_ID Developer ID provisioning profile"
  [ -n "${EXEVERY_LOADER_SIGN_IDENTITY:-}" ] || die "set EXEVERY_LOADER_SIGN_IDENTITY to the Developer ID Application identity"
  [ -n "${EXEVERY_LOADER_NOTARY_PROFILE:-}" ] || die "set EXEVERY_LOADER_NOTARY_PROFILE to a notarytool keychain profile"
  xcrun notarytool history --keychain-profile "$EXEVERY_LOADER_NOTARY_PROFILE" > /dev/null 2>&1 \
    || die "notarytool keychain profile \"$EXEVERY_LOADER_NOTARY_PROFILE\" does not work"
  security find-identity -v -p codesigning | seen -F "\"$EXEVERY_LOADER_SIGN_IDENTITY\"" \
    || die "no valid code-signing identity \"$EXEVERY_LOADER_SIGN_IDENTITY\" in the keychain"
  [ -f "$LOADER_DIR/Info.plist" ] && [ -f "$LOADER_DIR/wine.entitlements" ] || die "missing $LOADER_DIR/Info.plist or wine.entitlements"
  [ "$(plutil -extract CFBundleIdentifier raw -o - "$LOADER_DIR/Info.plist")" = "$LOADER_BUNDLE_ID" ] \
    || die "$LOADER_DIR/Info.plist is not $LOADER_BUNDLE_ID"
  # The profile must grant what the signature claims: the same App ID and team,
  # and the one restricted entitlement.
  security cms -D -i "$EXEVERY_LOADER_PROFILE" > "$BUILD_DIR/loader-profile.plist" 2>/dev/null \
    || die "cannot read $EXEVERY_LOADER_PROFILE"
  python3 -I - "$BUILD_DIR/loader-profile.plist" "$LOADER_DIR/wine.entitlements" "$LOADER_BUNDLE_ID" <<'PY' \
    || { rm -f "$BUILD_DIR/loader-profile.plist"; die "the loader profile does not match wine.entitlements"; }
import plistlib, sys
profile = plistlib.load(open(sys.argv[1], "rb"))["Entitlements"]
ent = plistlib.load(open(sys.argv[2], "rb"))
app, team = ent["com.apple.application-identifier"], ent["com.apple.developer.team-identifier"]
problems = []
if app != f"{team}.{sys.argv[3]}":
    problems.append(f"wine.entitlements names {app}, not {team}.{sys.argv[3]}")
if profile.get("com.apple.application-identifier") != app:
    problems.append(f"the profile is not for {app}")
if profile.get("com.apple.developer.team-identifier") != team:
    problems.append(f"the profile is not for team {team}")
if profile.get("com.apple.developer.cross-architecture-support") is not True:
    problems.append("the profile does not grant com.apple.developer.cross-architecture-support")
for p in problems:
    print("ERROR:", p, file=sys.stderr)
sys.exit(1 if problems else 0)
PY
  rm -f "$BUILD_DIR/loader-profile.plist"
}

# The build folder holds finished pieces a later run reuses and signs, so it
# must be this user's own and must not lead elsewhere.
prepare_build_dir() {
  [ "$BUILD_DIR" != / ] || die "/ is not a build folder"
  [ ! -L "$BUILD_DIR" ] || die "the build folder $BUILD_DIR is a symbolic link"
  if [ ! -e "$BUILD_DIR" ]; then
    mkdir -p "$(dirname "$BUILD_DIR")" && mkdir -m 700 "$BUILD_DIR" || die "cannot make the build folder $BUILD_DIR"
  fi
  # Again, for one that appeared since.
  [ ! -L "$BUILD_DIR" ] && [ -d "$BUILD_DIR" ] || die "the build folder $BUILD_DIR is not a directory"
  [ -O "$BUILD_DIR" ] || die "the build folder $BUILD_DIR belongs to another user"
  [ "$BUILD_DIR" != "$BUILD_DIR_DEFAULT" ] || chmod 700 "$BUILD_DIR"
}

extract_inputs() {
  if [ "$RESUME" = 1 ]; then
    # Only the stage starts over; each piece decides about its own tree.
    rm -rf "$BUILD_DIR/stage"
  else
    # A clean build: no piece is kept, and no stamp from an earlier run.
    rm -rf "$BUILD_DIR/src" "$BUILD_DIR/stage" "$BUILD_DIR/wine-build" "$BUILD_DIR/wine-build-x64" "$RESUME_DIR"
  fi
  mkdir -p "$BUILD_DIR/stage" "$OUT_DIR"
  echo "==> Extracting mach9 $MACH9_VERSION"
  tar -xJf "$EXEVERY_MACH9_TARBALL" -C "$BUILD_DIR/stage"
  [ -x "$BUILD_DIR/stage/wine/bin/wine" ] || die "mach9 tarball has no wine/bin/wine"
}

# The patched athei/wine tree with the Steamworks bridge in it.
prepare_wine_source() {
  if resume_check wine-src resume_inputs_wine_src "$BUILD_DIR/src" "$BUILD_DIR/proton-lsteamclient"; then
    WINE_SRC="$(find "$BUILD_DIR/src" -mindepth 1 -maxdepth 1 -type d | head -1)"
    [ -f "$WINE_SRC/configure" ] || die "no configure in $WINE_SRC"
    return 0
  fi
  resume_begin wine-src
  extract_wine_source
  apply_patches
  add_steam_bridge_sources
  resume_done wine-src
}

extract_wine_source() {
  rm -rf "$BUILD_DIR/src"
  mkdir -p "$BUILD_DIR/src"
  echo "==> Extracting athei/wine $ATHEI_WINE_COMMIT"
  tar -xzf "$EXEVERY_ATHEI_WINE_TARBALL" -C "$BUILD_DIR/src"
  WINE_SRC="$(find "$BUILD_DIR/src" -mindepth 1 -maxdepth 1 -type d | head -1)"
  [ -f "$WINE_SRC/configure" ] || die "no configure in $WINE_SRC"
}

apply_patches() {
  echo "==> Applying patches/SERIES"
  while read -r name; do
    case "$name" in ''|'#'*) continue ;; esac
    echo "    $name"
    patch -d "$WINE_SRC" -p1 --forward --no-backup-if-mismatch -s < "$WINE_PATCHES/$name" \
      || die "$name does not apply to athei/wine $ATHEI_WINE_COMMIT"
  done < "$RT_REPO/patches/SERIES"
}

# The Steamworks bridge's sources, from the pinned Proton archive plus
# patches/proton/SERIES, placed in the Wine tree as two more modules.
add_steam_bridge_sources() {
  local src="$BUILD_DIR/proton-lsteamclient" name
  echo "==> Adding the Steamworks bridge (Proton ${PROTON_COMMIT:0:8})"
  rm -rf "$src"
  tar -xzf "$EXEVERY_PROTON_LSTEAMCLIENT_TARBALL" -C "$BUILD_DIR"
  [ -f "$src/lsteamclient/Makefile.in" ] || die "the Proton archive has no lsteamclient"
  while read -r name; do
    case "$name" in ''|'#'*) continue ;; esac
    echo "    $name"
    patch -d "$src" -p1 --forward --no-backup-if-mismatch -s < "$PROTON_PATCHES/$name" \
      || die "$name does not apply to Proton $PROTON_COMMIT"
  done < "$PROTON_PATCHES/SERIES"
  rm -rf "$WINE_SRC/dlls/lsteamclient" "$WINE_SRC/programs/exevery-steam"
  cp -R "$src/lsteamclient" "$WINE_SRC/dlls/lsteamclient"
  cp -R "$src/steam_helper" "$WINE_SRC/programs/exevery-steam"
}

# Refuse a PE compiler whose ARM64EC variadic exit thunk does not copy the
# stack arguments (see PE_CC_VERSION). A canary with a variadic import called
# with stack arguments is compiled, and its $iexit_thunk$...$varargs checked.
check_pe_compiler() {
  echo "==> Checking the PE compiler's ARM64EC variadic exit thunk"
  local dir="$BUILD_DIR/pe-cc-canary"
  mkdir -p "$dir"
  cat > "$dir/canary.c" <<'C'
__declspec(dllimport) long canary_varargs(void *a, void *b, ...);
long canary(void *a, void *b, void *c, void *d, int e, void *f) { return canary_varargs(a, b, c, d, e, f); }
C
  "$(pe_cc)" --target=arm64ec-windows -O2 -c "$dir/canary.c" -o "$dir/canary.o" \
    || die "the PE compiler cannot build for arm64ec"
  "$EXEVERY_LLVM_MINGW_DIR/bin/llvm-objdump" -t "$dir/canary.o" | seen 'iexit_thunk\$cdecl\$.*\$varargs' \
    || die "the canary has no ARM64EC variadic exit thunk; the check would prove nothing"
  python3 -I "$REPO_ROOT/scripts/check-arm64ec-varargs-thunks.py" "$dir/canary.o" \
    || die "the PE compiler emits a broken ARM64EC variadic exit thunk"
}

# libinotify-kqueue for wineserver, built for the bundle's macOS (26.0).
# fdclosedir is off: the 26.5 SDK declares it, but only from macOS 26.4.
build_libinotify() {
  local src="$BUILD_DIR/libinotify-src" out="$BUILD_DIR/libinotify-out"
  if ! resume_check libinotify resume_inputs_libinotify "$src" "$out"; then
    resume_begin libinotify
    libinotify_compile "$src" "$out"
    resume_done libinotify
  fi
  [ -f "$out/include/sys/inotify.h" ] || die "libinotify installed no sys/inotify.h"
  LIBINOTIFY_DIR="$out"
}

libinotify_compile() {
  local src="$1" out="$2"
  echo "==> Building libinotify-kqueue $LIBINOTIFY_VERSION"
  rm -rf "$src" "$out"
  mkdir -p "$src"
  tar -xzf "$EXEVERY_LIBINOTIFY_TARBALL" -C "$src" --strip-components 1
  (cd "$src" && ./configure --prefix=/ --disable-static ac_cv_func_fdclosedir=no CC=/usr/bin/clang \
      CFLAGS="-O2 -arch arm64 -mmacosx-version-min=26.0" LDFLAGS="-arch arm64 -mmacosx-version-min=26.0" \
      > "$BUILD_DIR/libinotify-configure.log" 2>&1 \
    && make -j"$JOBS" > "$BUILD_DIR/libinotify-make.log" 2>&1 \
    && make install DESTDIR="$out" >> "$BUILD_DIR/libinotify-make.log" 2>&1) \
    || { tail -20 "$BUILD_DIR/libinotify-make.log" "$BUILD_DIR/libinotify-configure.log" 2>/dev/null; die "libinotify does not build"; }
  install_name_tool -id "@rpath/libinotify.0.dylib" "$out/lib/libinotify.0.dylib"
}

build_pieces() {
  check_pe_compiler
  build_libinotify
  # athei/wine calls posix_spawnattr_set_4k_page_size_np, which macOS exports
  # from libsystem_kernel but the 26.0 SDK neither declares nor lists in its
  # .tbd. Declare it when the SDK does not (newer SDKs do, with another
  # signature), and let the linker leave it to dyld.
  if grep -q "posix_spawnattr_set_4k_page_size_np" "$(xcrun --show-sdk-path)/usr/include/spawn.h"; then
    printf '#include <spawn.h>\n' > "$BUILD_DIR/sdk-compat.h"
  else
    cat > "$BUILD_DIR/sdk-compat.h" <<'H'
#include <spawn.h>
int posix_spawnattr_set_4k_page_size_np(posix_spawnattr_t *attr);
H
  fi
  # Outside the piece: its output is staged and linked against in every run, and it keeps what it has.
  build_gstreamer
  if resume_check wine-build resume_inputs_wine_build "$BUILD_DIR/wine-build"; then
    cd "$BUILD_DIR/wine-build"
  else
    resume_begin wine-build
    build_wine_tree
    resume_done wine-build
  fi
  # Its place in the bundle has no path to libinotify (wine-winebus-gamepad-layout-arm64).
  ! otool -L dlls/winebus.sys/winebus.so | seen libinotify || die "winebus.so links libinotify"
  otool -l loader/wine | grep -A3 LC_BUILD_VERSION | seen "minos $LOADER_MIN_MACOS" \
    || die "loader/wine is not built for macOS $LOADER_MIN_MACOS"
  [ -x server/wineserver ] || die "no server/wineserver"
  [ -f loader/wine.inf ] || die "no loader/wine.inf"
  for lib in "${UNIX_LIBS[@]}"; do
    [ -f "dlls/${lib%%:*}/${lib#*:}" ] || die "no dlls/${lib%%:*}/${lib#*:}"
  done
  local entry arch
  for entry in "${PE_MODULES[@]}"; do
    for arch in $(pe_archs "$entry"); do
      [ -f "${entry%%:*}/$arch/${entry#*:}" ] || die "no $arch ${entry#*:}"
    done
  done
}

# configure and make in a fresh wine-build (cwd stays there).
build_gstreamer() {
  echo "==> Building GStreamer's headers and the ogg and vorbis plugins"
  JOBS="$JOBS" "$RT_REPO/scripts/build-gstreamer-plugins.sh" "$EXEVERY_GST_SOURCES" \
    "$BUILD_DIR/stage/wine/lib/external" "$BUILD_DIR/gstreamer" "$BUILD_DIR/gstreamer/plugins" \
    > "$BUILD_DIR/gstreamer.log" 2>&1 || { tail -40 "$BUILD_DIR/gstreamer.log"; die "GStreamer build failed"; }
}

build_wine_tree() {
  echo "==> Configuring athei/wine (aarch64, arm64ec, i386)"
  rm -rf "$BUILD_DIR/wine-build"
  mkdir -p "$BUILD_DIR/wine-build"
  cd "$BUILD_DIR/wine-build"
  # Only wineserver, the unix libraries in UNIX_LIBS and the PE modules in
  # PE_MODULES are built. FreeType, EGL (OpenGL) and Vulkan stay on, with the
  # bundle's sonames preset, because win32u.so and winemac.so compile their
  # font, OpenGL and Vulkan paths only when configure finds them; CoreAudio
  # stays on for winecoreaudio.so (system frameworks only); every other
  # optional library is off, none of these links one. GStreamer is on for
  # winegstreamer.so, built against the headers of the bundle's version and
  # linked against the bundle's own libraries.
  # x86_64_CC: ARM64X ntdll.dll carries x86_64 code (signal_x86_64.c), and
  # GNU as cannot assemble Wine's arm64ec x86_64 thunks, so not mingw gcc.
  local gst="$BUILD_DIR/gstreamer"
  PATH="$LLVM_BIN:$LLD_BIN:/opt/homebrew/opt/bison/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
  CC="$(cached /usr/bin/clang)" \
  CFLAGS="-g -O2 $(c_path_maps) -include $BUILD_DIR/sdk-compat.h" CXXFLAGS="-g -O2 $(c_path_maps)" \
  CROSSCFLAGS="-g -O2 $(c_path_maps)" \
  LDFLAGS="-Wl,-U,_posix_spawnattr_set_4k_page_size_np" \
  aarch64_CC="$(cached "$(pe_cc)")" arm64ec_CC="$(cached "$(pe_cc)")" x86_64_CC="$(cached "$(pe_cc)")" i386_CC="$(cached i686-w64-mingw32-gcc)" \
  GSTREAMER_CFLAGS="-I$gst/stage/include/gstreamer-1.0 -I/opt/homebrew/include/glib-2.0 -I/opt/homebrew/lib/glib-2.0/include -I/opt/homebrew/opt/gettext/include -DGLIB_VERSION_MIN_REQUIRED=GLIB_VERSION_2_64 -DGLIB_VERSION_MAX_ALLOWED=GLIB_VERSION_2_64" \
  GSTREAMER_LIBS="-L$gst/bundle-libs -Wl,-headerpad_max_install_names -lgstvideo-1.0 -lgstaudio-1.0 -lgsttag-1.0 -lgstbase-1.0 -lgstreamer-1.0 -lgobject-2.0 -lglib-2.0" \
  FREETYPE_CFLAGS="-I$FREETYPE_PREFIX/include/freetype2" FREETYPE_LIBS="-L$FREETYPE_PREFIX/lib -lfreetype" \
  EGL_CFLAGS=" " EGL_LIBS=" " \
  SDL2_CFLAGS="-I$SDL2_PREFIX/include/SDL2" SDL2_LIBS="-L$SDL2_PREFIX/lib -lSDL2" \
  INOTIFY_CFLAGS="-I$LIBINOTIFY_DIR/include" INOTIFY_LIBS="-L$LIBINOTIFY_DIR/lib -linotify" \
  ac_cv_lib_soname_freetype="$BUNDLE_SONAME_FREETYPE" \
  ac_cv_lib_soname_EGL="$BUNDLE_SONAME_EGL" \
  ac_cv_lib_soname_vulkan="$BUNDLE_SONAME_VULKAN" \
  ac_cv_lib_soname_SDL2="$BUNDLE_SONAME_SDL2" \
    "$WINE_SRC/configure" \
      --enable-archs=aarch64,arm64ec,i386 \
      --without-x --without-gnutls --with-gstreamer --enable-winegstreamer \
      --without-opencl \
      --without-cups --without-dbus --without-fontconfig --without-gettext --without-gphoto \
      --without-gssapi --without-krb5 --without-netapi --without-pcap --without-pcsclite \
      --without-pulse --without-sane --without-usb --without-v4l2 --without-wayland \
      --without-ffmpeg --without-capi --without-udev \
      > "$BUILD_DIR/configure.log" 2>&1 || { tail -40 "$BUILD_DIR/configure.log"; die "configure failed"; }
  grep -qx "#define HAVE_SYS_INOTIFY_H 1" include/config.h || die "configure did not find libinotify's sys/inotify.h"
  local define
  for define in "SONAME_LIBFREETYPE \"$BUNDLE_SONAME_FREETYPE\"" "SONAME_LIBEGL \"$BUNDLE_SONAME_EGL\"" \
                "SONAME_LIBVULKAN \"$BUNDLE_SONAME_VULKAN\"" "HAVE_FT2BUILD_H 1" \
                "SONAME_LIBSDL2 \"$BUNDLE_SONAME_SDL2\"" "HAVE_SDL_H 1"; do
    grep -qxF "#define $define" include/config.h || die "configure did not define $define"
  done
  # The bridge's two modules are not in athei/wine's configure; add them to the
  # generated Makefile's SUBDIRS and let makedep write their rules.
  python3 -I - Makefile <<'PY' || die "cannot add the Steamworks bridge to the Makefile"
import sys
p = sys.argv[1]; s = open(p).read()
head = "\nSUBDIRS =  \\\n"
if s.count(head) != 1: sys.exit("SUBDIRS not found once")
s = s.replace(head, head + "\tdlls/lsteamclient \\\n\tprograms/exevery-steam \\\n", 1)
open(p, "w").write(s)
PY
  tools/makedep || die "makedep failed with the Steamworks bridge"
  echo "==> Building wineserver, ${UNIX_LIBS[*]#*:}, ${PE_MODULES[*]#*:}, wine.inf"
  local targets=(server/wineserver loader/wine.inf) entry arch
  targets+=(dlls/lsteamclient/lsteamclient.so
            dlls/lsteamclient/aarch64-windows/lsteamclient.dll dlls/lsteamclient/i386-windows/lsteamclient.dll
            programs/exevery-steam/aarch64-windows/steam.exe programs/exevery-steam/i386-windows/steam.exe)
  for lib in "${UNIX_LIBS[@]}"; do targets+=("dlls/${lib%%:*}/${lib#*:}"); done
  # Only the PE files: `dlls/<dll>/all` would also build a DLL's unix side
  # (crypt32.so), and with it ntdll's, which needs a newer macOS SDK.
  for entry in "${PE_MODULES[@]}"; do
    for arch in $(pe_archs "$entry"); do targets+=("${entry%%:*}/$arch/${entry#*:}"); done
  done
  PATH="$LLVM_BIN:$LLD_BIN:/opt/homebrew/opt/bison/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
    make -j"$JOBS" "${targets[@]}" > "$BUILD_DIR/make.log" 2>&1 \
    || { tail -60 "$BUILD_DIR/make.log"; die "build failed"; }
  echo "==> Building the loader (macOS $LOADER_MIN_MACOS)"
  PATH="$LLVM_BIN:$LLD_BIN:/opt/homebrew/opt/bison/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
  MACOSX_DEPLOYMENT_TARGET="$LOADER_MIN_MACOS" \
    make -j"$JOBS" loader/wine >> "$BUILD_DIR/make.log" 2>&1 \
    || { tail -40 "$BUILD_DIR/make.log"; die "loader build failed"; }
}

build_x64_kernel() {
  if resume_check wine-x64 resume_inputs_wine_x64 "$BUILD_DIR/wine-build-x64"; then
    return 0
  fi
  resume_begin wine-x64
  echo "==> Configuring athei/wine (x86_64) for ${X64_KERNEL_PE[*]#*:}"
  # Fresh: make would not rebuild an object whose source a re-extraction
  # handed an older mtime (a patch dropped from SERIES).
  rm -rf "$BUILD_DIR/wine-build-x64"
  mkdir -p "$BUILD_DIR/wine-build-x64"
  cd "$BUILD_DIR/wine-build-x64"
  PATH="$LLVM_BIN:$LLD_BIN:/opt/homebrew/opt/bison/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
  CC="$(cached /usr/bin/clang)" \
  CFLAGS="-g -O2 $(c_path_maps) -include $BUILD_DIR/sdk-compat.h" CXXFLAGS="-g -O2 $(c_path_maps)" \
  CROSSCFLAGS="-g -O2 $(c_path_maps)" \
  LDFLAGS="-Wl,-U,_posix_spawnattr_set_4k_page_size_np" \
  x86_64_CC="$(cached x86_64-w64-mingw32-gcc)" \
    "$WINE_SRC/configure" \
      --enable-archs=x86_64 \
      --without-x --without-gnutls --without-gstreamer --without-opencl --without-sdl \
      --without-cups --without-dbus --without-fontconfig --without-gettext --without-gphoto \
      --without-gssapi --without-krb5 --without-netapi --without-pcap --without-pcsclite \
      --without-pulse --without-sane --without-usb --without-v4l2 --without-wayland \
      --without-ffmpeg --without-capi --without-inotify --without-udev --without-freetype \
      --without-vulkan --without-opengl \
      > "$BUILD_DIR/configure-x64.log" 2>&1 || { tail -40 "$BUILD_DIR/configure-x64.log"; die "x86_64 configure failed"; }
  local targets=() entry
  for entry in "${X64_KERNEL_PE[@]}"; do targets+=("${entry%%:*}/x86_64-windows/${entry#*:}"); done
  PATH="$LLVM_BIN:$LLD_BIN:/opt/homebrew/opt/bison/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
    make -j"$JOBS" "${targets[@]}" > "$BUILD_DIR/make-x64.log" 2>&1 \
    || { tail -60 "$BUILD_DIR/make-x64.log"; die "x86_64 kernel build failed"; }
  resume_done wine-x64
}

# Stages X64_KERNEL_PE: AMD64, Wine builtins (the loader refuses a native file
# as a builtin), stripped with mingw's own objcopy as the i386 side is.
stage_x64_kernel() {
  local stage="$BUILD_DIR/stage" b="$BUILD_DIR/wine-build-x64" entry file got
  mkdir -p "$stage/wine/lib/wine/x86_64-windows"
  for entry in "${X64_KERNEL_PE[@]}"; do
    file="${entry#*:}"
    x86_64-w64-mingw32-objcopy --strip-debug "$b/${entry%%:*}/x86_64-windows/$file" "$stage/wine/lib/wine/x86_64-windows/$file" \
      || die "cannot strip x86_64 $file"
    got="$(machine_of "$stage/wine/lib/wine/x86_64-windows/$file")"
    [ "$got" = IMAGE_FILE_MACHINE_AMD64 ] || die "x86_64 $file is $got, not IMAGE_FILE_MACHINE_AMD64"
    [ "$(dd if="$stage/wine/lib/wine/x86_64-windows/$file" bs=1 skip=64 count=16 2>/dev/null)" = "Wine builtin DLL" ] \
      || die "x86_64 $file has no builtin marker"
    STAGED_PE+=("lib/wine/x86_64-windows/$file")
  done
  # Every driver Wine has, but the filter manager, which stage_exevery_fltmgr brings.
  for file in "$stage/wine/lib/wine/aarch64-windows/"*.sys; do
    file="${file##*/}"
    [ "$file" = fltmgr.sys ] || [ -s "$stage/wine/lib/wine/x86_64-windows/$file" ] || die "$file has no x86_64 build: add it to X64_KERNEL_PE"
  done
}

# The architectures a PE module is staged for: those the bundle ships it for,
# both for a module the bundle does not have.
pe_archs() {
  local file="${1#*:}" arch found=""
  # The split finally fix only changes ARM64. Keep mach9's shipped i386 CRTs.
  case "$file" in
    msvcrt.dll|ucrtbase.dll) echo aarch64-windows; return ;;
    # New, and there is one for the whole session.
    csrss.exe) echo aarch64-windows; return ;;
  esac
  for arch in aarch64-windows i386-windows; do
    [ -f "$BUILD_DIR/stage/wine/lib/wine/$arch/$file" ] && found="$found $arch"
  done
  echo "${found:-aarch64-windows i386-windows}"
}

# Every module a SERIES patch changes must be one this build rebuilds, on the
# side (PE or unix) the patch changes, and so must every module that compiles the
# same file (PARENTSRC); otherwise the patch would be listed and applied but
# never shipped. Headers, configure and include/ are build inputs
# only.
check_patch_coverage() {
  python3 -I - "$WINE_SRC" "$RT_REPO/patches/SERIES" "$WINE_PATCHES" \
    "${PE_MODULES[*]%%:*}" "${UNIX_LIBS[*]%%:*}" <<'PY' || die "a SERIES patch changes a module this build does not rebuild"
import re, sys
from pathlib import Path
src, series, patch_dir, pe, unix = sys.argv[1:]
pe = set(pe.split()); unix = {"dlls/" + u for u in unix.split()}
problems = []
sharing = {}
ffmpeg = set()
vkd3d = set()
for makefile in [*Path(src).glob("dlls/*/Makefile.in"), *Path(src).glob("programs/*/Makefile.in")]:
    text = makefile.read_text(errors="replace")
    parent = re.search(r"^PARENTSRC\s*=\s*\S*?([^/\s]+)\s*$", text, re.M)
    if "$(FFMPEG_PE_LIBS)" in text:
        ffmpeg.add("/".join(makefile.parts[-3:-1]))
    if "$(VKD3D_PE_LIBS)" in text:
        vkd3d.add("/".join(makefile.parts[-3:-1]))
    if parent:
        for source in re.findall(r"[\w.]+\.(?:c|rc|idl|S)\b", text):
            sharing.setdefault((parent[1], source), []).append("/".join(makefile.parts[-3:-1]))
for name in [l.strip() for l in Path(series).read_text().splitlines()]:
    if not name or name.startswith("#"):
        continue
    for path in re.findall(r"^\+\+\+ b/(\S+)", (Path(patch_dir) / name).read_text(errors="replace"), re.M):
        top = path.split("/")
        if top[0] in ("server", "loader", "include", "configure", "configure.ac", "tools"):
            continue
        # interface ids in a static library: what uses one is linked with it anew
        if path == "libs/uuid/uuid.c":
            continue
        # a static library of Wine's own: whatever links it
        if path.startswith(("libs/ffmpeg/", "libs/vkd3d/")):
            for other in sorted((ffmpeg if path.startswith("libs/ffmpeg/") else vkd3d) - pe):
                problems.append(f"{name}: {path} is linked into {other}, which is not rebuilt")
            continue
        if top[0] not in ("dlls", "programs") or len(top) < 3:
            problems.append(f"{name}: {path} is outside dlls/ and programs/")
            continue
        module = "/".join(top[:2])
        # what the two sides pass each other: the bundle's unix library would not know
        if top[2:] == ["unixlib.h"] and module in pe and module not in unix \
                and any("#pragma makedep unix" in c.read_text(errors="replace") for c in (Path(src) / module).glob("*.c")):
            problems.append(f"{name}: {path} changes, and {module}'s unix library is not rebuilt")
        if path.endswith(".h") or path.endswith("/Makefile.in"):
            if module not in pe and module not in unix:
                problems.append(f"{name}: {path} belongs to {module}, which is not rebuilt")
            continue
        f = Path(src) / path
        is_unix = "/unix/" in path or (f.is_file() and "#pragma makedep unix" in f.read_text(errors="replace")) \
            or path.endswith(".m")
        if is_unix and module not in unix:
            problems.append(f"{name}: {path} is unix-side and {module}'s unix library is not rebuilt")
        if not is_unix and module not in pe:
            problems.append(f"{name}: {path} is PE-side and {module} is not rebuilt")
        if not is_unix and len(top) == 3:
            for other in sharing.get((top[1], top[2]), []):
                if other not in pe:
                    problems.append(f"{name}: {path} is compiled into {other} too, which is not rebuilt")
for p in problems:
    print("ERROR:", p, file=sys.stderr)
sys.exit(1 if problems else 0)
PY
}

# Pulls DXMT's embedded Metal library out of a shipped DLL: the one region
# that starts with the metallib magic and whose header length fits the file.
extract_metallib() {
  python3 -I - "$1" "$2" <<'PY2'
import struct, sys
data = open(sys.argv[1], "rb").read()
found = set()
i = data.find(b"MTLB")
while i >= 0:
    size = struct.unpack_from("<Q", data, i + 16)[0]
    if 4096 < size <= len(data) - i:
        found.add(data[i:i + size])
    i = data.find(b"MTLB", i + 4)
if len(found) != 1:
    sys.exit(f"expected one embedded metallib in {sys.argv[1]}, found {len(found)}")
open(sys.argv[2], "wb").write(found.pop())
PY2
}

# Pulls airconv's helper shaders out of a shipped winemetal.so: each is an
# exported byte array (_air_<name>) with its length (_air_<name>_len), as
# xxd -i writes them, and must be an LLVM bitcode wrapper.
extract_air_shaders() {
  python3 -I - "$1" "$2" <<'PY3'
import struct, subprocess, sys
so, outdir = sys.argv[1], sys.argv[2]
data = open(so, "rb").read()
magic, _, _, _, ncmds = struct.unpack_from("<IiiII", data, 0)
if magic != 0xfeedfacf:
    sys.exit(f"{so} is not a thin 64-bit Mach-O")
off, sections = 32, []
for _ in range(ncmds):
    cmd, size = struct.unpack_from("<II", data, off)
    if cmd == 0x19:  # LC_SEGMENT_64
        for i in range(struct.unpack_from("<I", data, off + 64)[0]):
            s = off + 72 + i * 80
            addr, ssize, fileoff = struct.unpack_from("<QQI", data, s + 32)
            flags = struct.unpack_from("<I", data, s + 64)[0]
            if flags & 0xff not in (0x1, 0xc, 0x12):  # not zerofill
                sections.append((addr, ssize, fileoff))
    off += size
syms = {}
for line in subprocess.run(["nm", "-gU", so], check=True, capture_output=True, text=True).stdout.splitlines():
    parts = line.split()
    if len(parts) == 3:
        syms[parts[2]] = int(parts[0], 16)
def read(addr, n):
    for a, s, fo in sections:
        if a <= addr and addr + n <= a + s:
            return data[fo + addr - a: fo + addr - a + n]
    sys.exit(f"0x{addr:x} is not in a file-backed section of {so}")
for name in ("air_msad", "air_samplepos", "air_tessellation"):
    if "_" + name not in syms or "_" + name + "_len" not in syms:
        sys.exit(f"{so} does not export _{name}")
    length = struct.unpack("<I", read(syms["_" + name + "_len"], 4))[0]
    blob = read(syms["_" + name], length)
    if blob[:4] != b"\xde\xc0\x17\x0b":
        sys.exit(f"{name} in {so} is not LLVM bitcode")
    open(f"{outdir}/{name}.air", "wb").write(blob)
PY3
}

# A PE can load with unresolved imports in Wine and fail only on first use.
# Check both ARM64X views independently, including the x64-facing EC imports.
# check_dxmt_imports DIR [CONSUMERS] [WINEMETAL_DIR]: the consumers (d3d11 and
# dxgi by default) in DIR against the winemetal.dll in WINEMETAL_DIR (DIR).
check_dxmt_imports() {
  local dir="$1" tool="$EXEVERY_LLVM_MINGW_DIR/bin/llvm-readobj" consumer views
  local consumers="${2:-d3d11 dxgi}" winemetal_dir="${3:-$1}"
  case "${dir##*/}" in
    aarch64-windows) views="COFF-ARM64X COFF-ARM64EC" ;;
    i386-windows) views="COFF-i386" ;;
    *) return 1 ;;
  esac
  for consumer in $consumers; do
    {
      "$tool" --coff-exports "$winemetal_dir/winemetal.dll" || exit 1
      "$tool" --coff-imports "$dir/$consumer.dll" || exit 1
    } | awk -v dll="$consumer.dll" -v views="$views" '
      $1 == "Format:" { view = $2; importing = 0 }
      $1 == "Export" { exporting = 1; name = "" }
      $1 == "Import" || $1 == "DelayImport" { exporting = importing = 0 }
      exporting && $1 == "Name:" { name = $2 }
      exporting && $1 == "RVA:" && $2 !~ /^(0x)?0+$/ { exports[view,name] = 1 }
      !exporting && $1 == "Name:" { importing = tolower($2) == "winemetal.dll" }
      importing && $1 == "Symbol:" {
        seen[view]++
        if (!exports[view,$2]) {
          print view, dll, "cannot resolve winemetal.dll." $2
          bad = 1
        }
      }
      END {
        n = split(views, expected, " ")
        for (i = 1; i <= n; i++) if (!seen[expected[i]]) {
          print expected[i], dll, "has no readable winemetal.dll imports"
          bad = 1
        }
        exit bad
      }' >&2 || return 1
  done
}

build_dxmt() {
  local src="$BUILD_DIR/dxmt-src" tools="$BUILD_DIR/dxmt-tools" stage="$BUILD_DIR/stage"
  local dxmt_dir="$stage/wine/lib/wine/dxgi/dxmt" reuse=0
  echo "==> Building DXMT ${DXMT_DLLS[*]} from athei/dxmt ${ATHEI_DXMT_COMMIT:0:11}"
  # The checkout must be exactly the pinned commit with its
  # submodules at their recorded commits; it is copied without .git, so the
  # build reads nothing from the network.
  [ "$(git -C "$EXEVERY_ATHEI_DXMT_SRC" rev-parse HEAD)" = "$ATHEI_DXMT_COMMIT" ] \
    || die "EXEVERY_ATHEI_DXMT_SRC is not checked out at $ATHEI_DXMT_COMMIT"
  [ -z "$(git -C "$EXEVERY_ATHEI_DXMT_SRC" status --porcelain --ignore-submodules=none)" ] \
    || die "EXEVERY_ATHEI_DXMT_SRC has local changes"
  if git -C "$EXEVERY_ATHEI_DXMT_SRC" submodule status --recursive | seen '^[-+U]'; then
    die "EXEVERY_ATHEI_DXMT_SRC submodules are not initialized at their recorded commits"
  fi
  resume_check dxmt resume_inputs_dxmt "$src" && reuse=1
  rm -rf "$tools"
  if [ "$reuse" = 0 ]; then
    resume_begin dxmt
    rm -rf "$src"
    dxmt_patched_source "$src"
  fi
  # patches/DXMT_OPTIONS is what exevery-core writes into this engine's
  # dxmt.conf; it must be exactly the options this DXMT reads.
  if ! diff <(grep -rhoE 'getOption<[^>]+>\("[^"]+"' "$src/src" | sed 's/.*("//; s/"$//' | sort -u) \
            <(grep -v '^#' "$RT_REPO/patches/DXMT_OPTIONS" | sed '/^$/d' | sort -u) >&2; then
    die "patches/DXMT_OPTIONS is not the set of options athei/dxmt with DXMT_SERIES reads (< read, > listed)"
  fi

  dxmt_prepare_tools "$tools" "$dxmt_dir" "$src"
  if [ "$reuse" = 0 ]; then
    dxmt_compile "$src" "$tools" "$stage"
    resume_done dxmt
  fi

  local cross arch dir dll
  for cross in arm64ec:aarch64-windows win32:i386-windows; do
    arch="${cross#*:}"; dir="build-${cross%%:*}"
    for dll in "${DXMT_DLLS[@]}"; do
      "$EXEVERY_LLVM_MINGW_DIR/bin/llvm-strip" -o "$dxmt_dir/$arch/$dll.dll" "$src/$dir/src/$dll/$dll.dll"
      # Mark it a Wine builtin, as DXMT's own install step does: compatdb loads
      # these as builtins, and the loader skips a DLL without the marker.
      "$stage/wine/bin/winebuild" --builtin "$dxmt_dir/$arch/$dll.dll"
      [ "$(dd if="$dxmt_dir/$arch/$dll.dll" bs=1 skip=64 count=16 2>/dev/null)" = "Wine builtin DLL" ] \
        || die "DXMT $arch $dll.dll has no Wine builtin marker"
    done
    # llvm-readobj lists both the native and the EC view of an ARM64X DLL.
    "$EXEVERY_LLVM_MINGW_DIR/bin/llvm-readobj" --coff-exports "$dxmt_dir/$arch/winemetal.dll" \
      | awk -v arch="$arch" '$1 == "Name:" && $2 == "WMTMachPortRelease" { n++ }
          END { exit n != (arch == "aarch64-windows" ? 2 : 1) }' \
      || die "DXMT $arch winemetal.dll is missing the WMTMachPortRelease export"
    check_dxmt_imports "$dxmt_dir/$arch" || die "DXMT $arch WineMetal import check failed"
    extract_metallib "$dxmt_dir/$arch/d3d11.dll" "$tools/built-$arch.metallib"
    [ "$(sha256 "$tools/built-$arch.metallib")" = "$DXMT_BUILT_METALLIB_SHA256" ] \
      || die "DXMT $arch d3d11.dll's metallib is not the pinned build ($(sha256 "$tools/built-$arch.metallib")); a changed dxmt_command.metal or toolchain needs a new DXMT_BUILT_METALLIB_SHA256"
  done
  local nv
  for nv in "${DXMT_NV_DLLS[@]}"; do
    dll="${nv#*:}"
    "$EXEVERY_LLVM_MINGW_DIR/bin/llvm-strip" -o "$dxmt_dir/aarch64-windows/$dll.dll" "$src/build-arm64ec/src/${nv%%:*}/$dll.dll"
    "$stage/wine/bin/winebuild" --builtin "$dxmt_dir/aarch64-windows/$dll.dll"
    [ "$(dd if="$dxmt_dir/aarch64-windows/$dll.dll" bs=1 skip=64 count=16 2>/dev/null)" = "Wine builtin DLL" ] \
      || die "DXMT $dll.dll has no Wine builtin marker"
  done
  # DXMT's own D3D12 (dxmt-d3d12-3shain-arm64): a tree of its own,
  # lib/wine/d3d12/dxmt, which a program gets with WINE_D3D12_IMPL=dxmt
  # (wine-ntdll-d3d12-impl-arm64). The base bundle's vkd3d-proton, in dxgi/dxmt,
  # is not shipped.
  rm -f "$dxmt_dir"/{aarch64,i386}-windows/{d3d12,d3d12core}.dll
  local d3d12_dir="$stage/wine/lib/wine/$DXMT_D3D12_TREE/aarch64-windows"
  mkdir -p "$d3d12_dir"
  "$EXEVERY_LLVM_MINGW_DIR/bin/llvm-strip" -o "$d3d12_dir/d3d12.dll" "$src/build-arm64ec/src/d3d12/d3d12.dll"
  "$stage/wine/bin/winebuild" --builtin "$d3d12_dir/d3d12.dll"
  [ "$(dd if="$d3d12_dir/d3d12.dll" bs=1 skip=64 count=16 2>/dev/null)" = "Wine builtin DLL" ] \
    || die "DXMT d3d12.dll has no Wine builtin marker"
  "$EXEVERY_LLVM_MINGW_DIR/bin/llvm-readobj" --file-headers "$d3d12_dir/d3d12.dll" | seen "IMAGE_FILE_MACHINE_ARM64X" \
    || die "DXMT d3d12.dll is not ARM64X"
  local d3d12_i386="$stage/wine/lib/wine/$DXMT_D3D12_TREE/i386-windows"
  mkdir -p "$d3d12_i386"
  "$EXEVERY_LLVM_MINGW_DIR/bin/i686-w64-mingw32-gcc" -O2 -s -shared -nostdlib -Wl,--kill-at -Wl,--file-alignment=4096 \
    "$EXEVERY_D3D12_I386_SRC"/d3d12.{c,def} -lkernel32 -o "$d3d12_i386/d3d12.dll" \
    || die "the 32-bit d3d12.dll failed to build"
  "$stage/wine/bin/winebuild" --builtin "$d3d12_i386/d3d12.dll"
  check_dxmt_imports "$d3d12_dir" d3d12 "$dxmt_dir/aarch64-windows" || die "DXMT d3d12.dll WineMetal import check failed"
  for dll in "${DXMT_DLLS[@]}" nvapi64 nvngx libxess_dx11; do
    "$EXEVERY_LLVM_MINGW_DIR/bin/llvm-readobj" --file-headers "$dxmt_dir/aarch64-windows/$dll.dll" | seen "IMAGE_FILE_MACHINE_ARM64X" \
      || die "DXMT $dll.dll is not ARM64X"
  done
  stage_winemetal_unix "$src/build-arm64ec/src/winemetal/unix/winemetal.so" "$stage/wine/lib/wine/aarch64-unix/winemetal.so"
  cmp -s "$RT_REPO/src/present/exevery_present.h" "$src/src/winemetal/unix/exevery_present.h" \
    || die "DXMT's copy of exevery_present.h is not src/present's"
  cmp -s "$RT_REPO/src/present/exevery_present.h" "$WINE_SRC/dlls/winemac.drv/exevery_present.h" \
    || die "Wine's copy of exevery_present.h is not src/present's"
  cmp -s "$EXEVERY_RENDER_SRC/exevery_render_abi.h" "$src/src/winemetal/unix/exevery_render_abi.h" \
    || die "DXMT and Exevery render extension ABIs differ"
  stage_dxmt_extensions "$stage/wine"
  stage_d3d12_upscalers "$stage/wine"
  build_dxmt_pipeline_tools "$src/src/winemetal/unix" "$dxmt_dir/tools"
}

# athei/dxmt from the given checkout plus DXMT_SERIES.
dxmt_patched_source() {
  local src="$1" name
  mkdir -p "$src"
  rsync -a --exclude .git --exclude '/build-*/' "$EXEVERY_ATHEI_DXMT_SRC/" "$src/"
  while read -r name; do
    case "$name" in ''|'#'*) continue ;; esac
    echo "    $name"
    patch -d "$src" -p1 --forward --no-backup-if-mismatch -s < "$DXMT_PATCHES/$name" || die "$name does not apply to athei/dxmt $ATHEI_DXMT_COMMIT"
  done < "$RT_REPO/patches/DXMT_SERIES"
}

# The bundle's metallib and airconv shaders, checked against their pins, and
# the xcrun stand-in the DXMT build calls.
dxmt_prepare_tools() {
  local tools="$1" dxmt_dir="$2" src="$3" stage="$BUILD_DIR/stage" shader
  mkdir -p "$tools"
  extract_metallib "$dxmt_dir/aarch64-windows/d3d11.dll" "$tools/dxmt_command.metallib"
  extract_metallib "$dxmt_dir/i386-windows/d3d11.dll" "$tools/dxmt_command-i386.metallib"
  cmp -s "$tools/dxmt_command.metallib" "$tools/dxmt_command-i386.metallib" || die "the bundle's two DXMT metallibs differ"
  [ "$(sha256 "$tools/dxmt_command.metallib")" = "$DXMT_METALLIB_SHA256" ] || die "the bundle's DXMT metallib is not the pinned one"
  # From the bundle's own winemetal.so, before it is replaced.
  local shipped_winemetal="$stage/wine/lib/wine/aarch64-unix/winemetal.so" pin
  [ -f "$shipped_winemetal" ] && [ ! -L "$shipped_winemetal" ] || die "the bundle has no lib/wine/aarch64-unix/winemetal.so"
  [ "$(readlink "$dxmt_dir/aarch64-unix/winemetal.so")" = "../../../aarch64-unix/winemetal.so" ] \
    || die "the bundle's dxgi/dxmt/aarch64-unix/winemetal.so is not the link to aarch64-unix/winemetal.so"
  cp -f "$shipped_winemetal" "$BUILD_DIR/bundle-winemetal.so"
  extract_air_shaders "$BUILD_DIR/bundle-winemetal.so" "$tools" || die "cannot take airconv's shaders from the bundle's winemetal.so"
  for pin in "${DXMT_AIR_SHA256[@]}"; do
    [ "$(sha256 "$tools/${pin%%:*}.air")" = "${pin#*:}" ] || die "the bundle's ${pin%%:*} shader is not the pinned one"
  done
  printf '%s\n' "$METAL_DEVELOPER_DIR" > "$tools/metal-developer-dir"
  # A helper shader DXMT_SERIES changes is compiled from the patched source by
  # the Metal Toolchain: the bundle's copy lacks the functions a patch adds, and
  # pipelines naming them fail to link. An unchanged one is still the bundle's,
  # byte for byte.
  for shader in air_msad air_samplepos air_tessellation; do
    rm -f "$tools/$shader.compile"
    cmp -s "$EXEVERY_ATHEI_DXMT_SRC/src/airconv/shaders/$shader.metal" "$src/src/airconv/shaders/$shader.metal" \
      || : > "$tools/$shader.compile"
  done
  cat > "$tools/xcrun" <<'SH'
#!/bin/bash
# Stands in for `xcrun metal`/`metallib`: DXMT's built-in library goes to the
# real Metal Toolchain (macOS 26.4, MACOSX_DEPLOYMENT_TARGET from the build);
# airconv's three helper shaders are taken from the bundle unless the series
# changed their source (a <name>.compile marker), then compiled.
here="$(cd "$(dirname "$0")" && pwd)"; out=""; prev=""; tool=""
for a in "$@"; do [ "$prev" = "-o" ] && out="$a"; case "$a" in metal|metallib) tool="$a" ;; esac; prev="$a"; done
case "$tool:$(basename "$out")" in
  metal:dxmt_command.air|metallib:dxmt_command.metallib)
    [ "$MACOSX_DEPLOYMENT_TARGET" = 26.4 ] || { echo "xcrun stand-in: DXMT's metallib is for macOS 26.4" >&2; exit 1; }
    DEVELOPER_DIR="$(cat "$here/metal-developer-dir")" exec /usr/bin/xcrun "$@" ;;
  metal:air_msad.air|metal:air_samplepos.air|metal:air_tessellation.air)
    name="$(basename "$out" .air)"
    if [ -f "$here/$name.compile" ]; then
      # The compiler records its input's full path (a relative one is made
      # full, and -ffile-prefix-map does not change it), so it reads the
      # source from standard input and has no path to record.
      args=(); src=""
      for a in "$@"; do
        case "$a" in
          *.metal)
            [ -z "$src" ] || { echo "xcrun stand-in: more than one source for $out" >&2; exit 1; }
            src="$a"; args+=(-x metal -) ;;
          *) args+=("$a") ;;
        esac
      done
      [ -n "$src" ] || { echo "xcrun stand-in: no source for $out" >&2; exit 1; }
      DEVELOPER_DIR="$(cat "$here/metal-developer-dir")" exec /usr/bin/xcrun "${args[@]}" < "$src"
    fi
    cp "$here/$name.air" "$out" ;;
  *) echo "xcrun stand-in: refusing $tool -> $out" >&2; exit 1 ;;
esac
SH
  chmod +x "$tools/xcrun"

}

# Both DXMT trees: arm64ec (ARM64X, plus the native unix side and the
# extension DLLs) and i386.
dxmt_compile() {
  local src="$1" tools="$2" stage="$3"
  local cross arch dir targets nv nv_opts
  for cross in arm64ec:aarch64-windows win32:i386-windows; do
    arch="${cross#*:}"; dir="build-${cross%%:*}"
    targets="$(for d in "${DXMT_DLLS[@]}"; do echo "src/$d/$d.dll"; done)"
    nv_opts=""
    # The arm64ec tree also builds the unix side natively, with Apple clang,
    # against EXEVERY_DXMT_LLVM_DIR, and the NVIDIA extension DLLs; the i386 tree has neither.
    if [ "$arch" = aarch64-windows ]; then
      targets="$targets src/winemetal/unix/winemetal.so"
      for nv in "${DXMT_NV_DLLS[@]}"; do targets="$targets src/${nv%%:*}/${nv#*:}.dll"; done
      nv_opts="-Denable_nvapi=true -Denable_nvngx=true -Denable_xess=true -Denable_d3d12=true"
      targets="$targets src/d3d12/d3d12.dll"
    fi
    ( cd "$src" && PATH="$tools:$EXEVERY_LLVM_MINGW_DIR/bin:/opt/homebrew/bin:/usr/bin:/bin" \
        MACOSX_DEPLOYMENT_TARGET="$DXMT_UNIX_MIN_MACOS" CC=/usr/bin/cc CXX=/usr/bin/c++ \
        meson setup --cross-file "build-${cross%%:*}.txt" -Dnative_llvm_path="$EXEVERY_DXMT_LLVM_DIR" \
          $nv_opts -Dwine_install_path="$stage/wine" "$dir" --buildtype release > "$BUILD_DIR/dxmt-$dir.log" 2>&1 \
      && PATH="$tools:$EXEVERY_LLVM_MINGW_DIR/bin:/opt/homebrew/bin:/usr/bin:/bin" \
        MACOSX_DEPLOYMENT_TARGET="$DXMT_UNIX_MIN_MACOS" \
        ninja -C "$dir" -j"$JOBS" $targets >> "$BUILD_DIR/dxmt-$dir.log" 2>&1 ) \
      || { tail -40 "$BUILD_DIR/dxmt-$dir.log"; die "DXMT $arch build failed"; }
  done
}

# FEX's modules from athei/FEX $ATHEI_FEX_COMMIT plus FEX_SERIES, built with the
# same llvm-mingw as the Wine PE side, in place of the bundle's.
build_fex() {
  local src="$BUILD_DIR/fex-src" stage="$BUILD_DIR/stage" want got entry target triple bin staged bld
  echo "==> Building FEX ${FEX_DLLS[*]} from athei/FEX ${ATHEI_FEX_COMMIT:0:11}"
  [ "$(git -C "$EXEVERY_ATHEI_FEX_SRC" rev-parse HEAD)" = "$ATHEI_FEX_COMMIT" ] \
    || die "EXEVERY_ATHEI_FEX_SRC is not checked out at $ATHEI_FEX_COMMIT"
  [ -z "$(git -C "$EXEVERY_ATHEI_FEX_SRC" status --porcelain --ignore-submodules=none)" ] \
    || die "EXEVERY_ATHEI_FEX_SRC has local changes"
  if git -C "$EXEVERY_ATHEI_FEX_SRC" submodule status --recursive | seen '^[-+U]'; then
    die "EXEVERY_ATHEI_FEX_SRC submodules are not initialized at their recorded commits"
  fi
  local outputs=("$src")
  for entry in "${FEX_BUILDS[@]}"; do
    IFS=: read -r target triple bin staged <<< "$entry"
    outputs+=("$BUILD_DIR/fex-build-$triple/Bin/$bin")
  done
  if ! resume_check fex resume_inputs_fex "${outputs[@]}"; then
    resume_begin fex
    fex_compile "$src"
    resume_done fex
  fi
  for entry in "${FEX_BUILDS[@]}"; do
    IFS=: read -r target triple bin staged <<< "$entry"
    bld="$BUILD_DIR/fex-build-$triple"
    [ -f "$stage/wine/lib/wine/aarch64-windows/$staged" ] || die "the bundle has no $staged to replace"
    want="$(machine_of "$stage/wine/lib/wine/aarch64-windows/$staged")"
    "$EXEVERY_LLVM_MINGW_DIR/bin/llvm-strip" --strip-debug -o "$stage/wine/lib/wine/aarch64-windows/$staged" "$bld/Bin/$bin" \
      || die "cannot strip $bin"
    got="$(machine_of "$stage/wine/lib/wine/aarch64-windows/$staged")"
    [ "$got" = "$want" ] || die "$staged is $got, not $want like the bundle's"
  done
}

# athei/FEX plus FEX_SERIES, and each FEX_BUILDS target built once.
fex_compile() {
  local src="$1" name entry target triple bin staged bld
  rm -rf "$src" "$BUILD_DIR"/fex-build-*
  mkdir -p "$src"
  rsync -a --exclude .git "$EXEVERY_ATHEI_FEX_SRC/" "$src/"
  while read -r name; do
    case "$name" in ''|'#'*) continue ;; esac
    echo "    $name"
    patch -d "$src" -p1 --forward --no-backup-if-mismatch -s < "$FEX_PATCHES/$name" || die "$name does not apply to athei/FEX $ATHEI_FEX_COMMIT"
  done < "$RT_REPO/patches/FEX_SERIES"
  for entry in "${FEX_BUILDS[@]}"; do
    IFS=: read -r target triple bin staged <<< "$entry"
    bld="$BUILD_DIR/fex-build-$triple"
    if [ ! -f "$bld/Bin/$bin" ]; then
      mkdir -p "$bld"
      (
        cd "$bld"
        PATH="$EXEVERY_LLVM_MINGW_DIR/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
          cmake -G Ninja "$src" -DCMAKE_TOOLCHAIN_FILE="$src/Data/CMake/toolchain_mingw.cmake" \
            -DMINGW_TRIPLE="$triple" -DCMAKE_BUILD_TYPE=Release -DENABLE_ASSERTIONS=False \
            -DENABLE_LTO=False -DENABLE_CCACHE=OFF -DBUILD_TESTING=False -DBUILD_FEX_MINGW_TESTS=OFF \
            -DBUILD_THUNKS=OFF -DBUILD_STEAM_SUPPORT=OFF -DENABLE_JEMALLOC_GLIBC_ALLOC=False \
            -DTUNE_CPU=none -DTUNE_ARCH=generic \
            ${EXEVERY_BUILD_CCACHE:+-DCMAKE_C_COMPILER_LAUNCHER="$EXEVERY_BUILD_CCACHE" -DCMAKE_CXX_COMPILER_LAUNCHER="$EXEVERY_BUILD_CCACHE"} \
            > "$BUILD_DIR/configure-fex-$triple.log" 2>&1 \
          || { tail -30 "$BUILD_DIR/configure-fex-$triple.log"; die "FEX configure ($triple) failed"; }
        PATH="$EXEVERY_LLVM_MINGW_DIR/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
          ninja -j"$JOBS" "$target" > "$BUILD_DIR/make-fex-$triple.log" 2>&1 \
          || { tail -40 "$BUILD_DIR/make-fex-$triple.log"; die "FEX build ($target) failed"; }
      ) || exit 1
      [ -f "$bld/Bin/$bin" ] || die "FEX build has no Bin/$bin"
    fi
  done
}

# KosmicKrisp, rebuilt from athei/mesa's macos-patched branch plus
# patches/MESA_SERIES (scripts/build-kosmickrisp.sh). Only the driver is
# replaced; the bundle's Zink, EGL and Vulkan loader stay.
ATHEI_MESA_COMMIT="3e9849f7ba2f8839717d9eb56f6c58b539295c9a"
MACH9_MESA_COMMIT="d62ee13d1802dd076267611dbbc09cddece95f9c"
KK_DYLIB="lib/external/libvulkan_kosmickrisp.dylib"

build_kosmickrisp() {
  local out="$BUILD_DIR/kk-out" f="$BUILD_DIR/stage/wine/$KK_DYLIB"
  echo "==> Building KosmicKrisp from athei/mesa ${ATHEI_MESA_COMMIT:0:10}"
  [ -f "$f" ] || die "the bundle has no $KK_DYLIB"
  grep -aq "git-${MACH9_MESA_COMMIT:0:10}" "$f" || die "the bundle's $KK_DYLIB is not mach9's (athei/mesa ${MACH9_MESA_COMMIT:0:10})"
  if ! resume_check kosmickrisp resume_inputs_kosmickrisp "$out/libvulkan_kosmickrisp.dylib"; then
    resume_begin kosmickrisp
    rm -rf "$out"
    "$REPO_ROOT/scripts/build-kosmickrisp.sh" "$EXEVERY_ATHEI_MESA_SRC" "$BUILD_DIR/kk-build" "$out" \
      || die "KosmicKrisp does not build"
    resume_done kosmickrisp
  fi
  cp -f "$out/libvulkan_kosmickrisp.dylib" "$f"
}

# The symbols of the system calls that patches of SERIES add to dlls/$1/$1.spec.
added_system_calls() {
  local name
  while read -r name; do
    case "$name" in ''|'#'*) continue ;; esac
    awk -v spec_file="b/dlls/$1/$1.spec" '/^\+\+\+ /{spec = $2 == spec_file}
         spec && /^\+@ .*-syscall/{for (i = 1; i <= NF; i++) if ($i ~ /^Nt[A-Za-z0-9]+\(/) {sub(/\(.*/, "", $i); print "_" $i}}' \
      "$REPO_ROOT/patches/wine/$name"
  done < "$REPO_ROOT/patches/SERIES" | sort -u
}

# The rebuilt winemetal.so replaces the bundle's only if it is the same kind of
# library: arm64, for macOS $DXMT_UNIX_MIN_MACOS, the same dependencies, and
# every export the bundle's has (airconv links LLVM statically and exports
# all of it, so a different LLVM or configuration shows up here). The only
# additions allowed are those of DXMT_UNIX_EXTRA_EXPORTS.
stage_winemetal_unix() {
  local built="$1" shipped="$2" missing extra
  [ -f "$built" ] || die "no $built"
  file "$built" | seen "Mach-O 64-bit dynamically linked shared library arm64" || die "rebuilt winemetal.so is not an arm64 dylib"
  otool -l "$built" | grep -A3 LC_BUILD_VERSION | seen "minos $DXMT_UNIX_MIN_MACOS" \
    || die "rebuilt winemetal.so is not built for macOS $DXMT_UNIX_MIN_MACOS"
  missing="$(comm -23 <(nm -gU "$BUILD_DIR/bundle-winemetal.so" | awk '{print $3}' | sort) <(nm -gU "$built" | awk '{print $3}' | sort) \
             | grep -Ev "$DXMT_UNIX_AIRCONV_EXPORTS" || true)"
  extra="$(comm -13 <(nm -gU "$BUILD_DIR/bundle-winemetal.so" | awk '{print $3}' | sort) <(nm -gU "$built" | awk '{print $3}' | sort) \
             | grep -Ev "$DXMT_UNIX_EXTRA_EXPORTS" | grep -Ev "$DXMT_UNIX_AIRCONV_EXPORTS" || true)"
  [ -z "$missing" ] || die "rebuilt winemetal.so lacks $(echo "$missing" | wc -l | tr -d ' ') exports of the bundle's: $(echo $missing | cut -c1-400)"
  [ -z "$extra" ] || die "rebuilt winemetal.so exports what the bundle's does not: $(echo $extra | cut -c1-400)"
  diff <(otool -L "$BUILD_DIR/bundle-winemetal.so" | tail -n +2 | awk '{print $1}' | sort) \
       <(otool -L "$built" | tail -n +2 | awk '{print $1}' | sort) >&2 \
    || die "rebuilt winemetal.so links other libraries than the bundle's (< bundle, > rebuilt)"
  cp -f "$built" "$shipped"
  codesign --force --sign - "$shipped" >/dev/null
}

# Stage both builds of the PE codec in the Wine system DLL directory
# for their architecture, and the native renderer next to winemetal.so.
stage_dxmt_extensions() {
  local wine="$1" bin="$EXEVERY_LLVM_MINGW_DIR/bin" out exports arch compiler machine
  local log="$BUILD_DIR/dxmt-extensions.log"
  echo "==> Building Exevery DXBC and rendering extensions"
  : > "$log"
  for arch in aarch64 i386; do
    case "$arch" in
      aarch64) compiler=arm64ec; machine=ARM64X; set -- -marm64x ;;
      i386) compiler=i686; machine=I386; set -- ;;
    esac
    out="$wine/lib/wine/$arch-windows/exevery_dxbc.dll"
    "$bin/$compiler-w64-mingw32-g++" "$@" -std=c++17 -O2 -static -shared \
      "$DXBC_CODEC_SRC/dxbc_codec.cpp" -o "$out" >> "$log" 2>&1 \
      || { tail -20 "$log"; die "DXBC codec build failed for $arch"; }
    "$bin/llvm-strip" "$out"
    "$wine/bin/winebuild" --builtin "$out"
    [ "$(dd if="$out" bs=1 skip=64 count=16 2>/dev/null)" = "Wine builtin DLL" ] \
      || die "DXBC codec for $arch has no Wine builtin marker"
    "$bin/llvm-readobj" --file-headers "$out" | seen "IMAGE_FILE_MACHINE_$machine" \
      || die "DXBC codec for $arch is not $machine"
    exports="$("$bin/llvm-readobj" --coff-exports "$out" | awk '/^  Name: / {print $2}' | sort)"
    [ "$exports" = "$(printf '%s\n' exevery_dxbc_pack_v1 exevery_dxbc_unpack_v1)" ] \
      || die "unexpected DXBC codec exports for $arch"
  done
  out="$wine/lib/wine/aarch64-unix/libexevery_render.dylib"
  /usr/bin/clang -arch arm64 -mmacosx-version-min="$DXMT_UNIX_MIN_MACOS" -O2 \
    -fno-objc-arc -fvisibility=hidden -dynamiclib \
    "$EXEVERY_RENDER_SRC/frame_policy.c" "$EXEVERY_RENDER_SRC/frame_shaders.m" \
    "$EXEVERY_RENDER_SRC/frame_detail.m" \
    "$EXEVERY_RENDER_SRC/overlay_panel.m" \
    "$EXEVERY_RENDER_SRC/present_capture.m" \
    -framework Cocoa -framework CoreGraphics -framework Metal -framework QuartzCore \
    -install_name @loader_path/libexevery_render.dylib -o "$out" >> "$log" 2>&1 \
    || { tail -20 "$log"; die "Exevery render extension build failed"; }
  strip -x "$out"
  codesign --force --sign - "$out" >/dev/null
  exports="$(nm -gU "$out" | awk '{print $3}' | sort)"
  [ "$exports" = "$(printf '%s\n' _exevery_capture_present_v1 _exevery_render_api_v15)" ] \
    || die "unexpected Exevery render extension exports"
}

# Keep these builtins at their existing Wine lookup paths. The SDK bindings
# and conversion are built without DXMT's source tree.
stage_d3d12_upscalers() {
  local wine="$1" bin="$EXEVERY_LLVM_MINGW_DIR/bin" pair out log="$BUILD_DIR/d3d12-upscalers.log"
  local dir="$wine/lib/wine/dxgi/dxmt/aarch64-windows"
  echo "==> Building Exevery D3D12 upscalers"
  : > "$log"
  for pair in ffx:amd_fidelityfx_dx12 xess12:libxess; do
    out="$dir/${pair#*:}.dll"
    "$bin/arm64ec-w64-mingw32-g++" -marm64x -std=c++20 -DNOMINMAX -D_WIN32_WINNT=0xa00 \
      -O2 -static -shared -Wl,--file-alignment=4096 "$EXEVERY_D3D12_SRC/${pair%:*}.cpp" \
      "$EXEVERY_D3D12_SRC/upscaler.cpp" \
      "$EXEVERY_D3D12_SRC/diagnostics.cpp" -o "$out" >> "$log" 2>&1 \
      || { tail -20 "$log"; die "D3D12 upscaler ${pair#*:} failed to build"; }
    "$bin/llvm-strip" "$out"
    "$wine/bin/winebuild" --builtin "$out"
    [ "$(dd if="$out" bs=1 skip=64 count=16 2>/dev/null)" = "Wine builtin DLL" ] \
      || die "D3D12 upscaler ${pair#*:} has no Wine builtin marker"
    "$bin/llvm-readobj" --file-headers "$out" | seen "IMAGE_FILE_MACHINE_ARM64X" \
      || die "D3D12 upscaler ${pair#*:} is not ARM64X"
  done
  mkdir -p "$wine/licenses/d3d12-upscalers"
  cp "$EXEVERY_D3D12_SRC/SDK-NOTICES.txt" "$wine/licenses/d3d12-upscalers/"
}

# The shader preparation tools against the same patched pipeline cache
# source as winemetal.so, so what they prepare is what the game loads.
# pipeline-prepare builds learned pipelines into the shader pack's archives;
# pipeline-warm compiles them into a game program's Metal shader cache.
build_dxmt_pipeline_tools() {
  local native="$1" out="$2" tool
  echo "==> Building DXMT shader preparation tools (arm64)"
  [ -f "$native/pipeline_cache.c" ] || die "DXMT_SERIES has no pipeline cache (dxmt-shader-pack-arm64.patch)"
  mkdir -p "$out"
  /usr/bin/clang -arch arm64 -mmacosx-version-min="$DXMT_UNIX_MIN_MACOS" -x objective-c -fblocks -fno-objc-arc \
    -DDXMT_PIPELINE_CACHE_OFFLINE_TOOL -O2 -dynamiclib \
    "$native/pipeline_recipe.c" "$native/pipeline_cache.c" \
    -framework Foundation -framework Metal -framework QuartzCore \
    -install_name @rpath/libpipeline_prepare.dylib -o "$out/libpipeline_prepare.dylib" \
    > "$BUILD_DIR/dxmt-tools.log" 2>&1 || { tail -20 "$BUILD_DIR/dxmt-tools.log"; die "libpipeline_prepare.dylib build failed"; }
  /usr/bin/clang -arch arm64 -mmacosx-version-min="$DXMT_UNIX_MIN_MACOS" -x objective-c -fblocks -fobjc-arc \
    -DDXMT_PIPELINE_CACHE_OFFLINE_TOOL -O2 -I "$native" "$DXMT_TOOLS_SRC/pipeline_prepare.m" \
    -x none "$out/libpipeline_prepare.dylib" -Wl,-rpath,@executable_path \
    -framework Foundation -framework Metal -o "$out/pipeline-prepare" \
    >> "$BUILD_DIR/dxmt-tools.log" 2>&1 || { tail -20 "$BUILD_DIR/dxmt-tools.log"; die "pipeline-prepare build failed"; }
  /usr/bin/clang -arch arm64 -mmacosx-version-min="$DXMT_UNIX_MIN_MACOS" -x objective-c -fblocks -fno-objc-arc \
    -O2 -I "$native" "$DXMT_TOOLS_SRC/pipeline_warm.m" \
    -x none "$out/libpipeline_prepare.dylib" -Wl,-rpath,@executable_path \
    -framework Foundation -framework Metal -o "$out/pipeline-warm" \
    >> "$BUILD_DIR/dxmt-tools.log" 2>&1 || { tail -20 "$BUILD_DIR/dxmt-tools.log"; die "pipeline-warm build failed"; }
  for tool in "${DXMT_TOOLS[@]}"; do
    strip -x "$out/$tool"
    codesign --force --sign - "$out/$tool" >/dev/null
    file "$out/$tool" | seen "arm64" || die "$tool is not arm64"
  done
}

# Replaces the bundle's wine.app with ours: the loader built above, our
# Info.plist and profile, signed with our Developer ID and a secure timestamp,
# then notarized and stapled. Without the timestamp the signature would stop
# being valid when the certificate expires or is revoked, and a published
# revision cannot be re-signed.
stage_loader() {
  local app="$BUILD_DIR/stage/wine/lib/wine/aarch64-unix/wine.app"
  echo "==> Signing the loader ($LOADER_BUNDLE_ID)"
  [ -L "$BUILD_DIR/stage/wine/bin/wine" ] && [ "$(readlink "$BUILD_DIR/stage/wine/bin/wine")" = "../lib/wine/aarch64-unix/wine.app/Contents/MacOS/wine" ] \
    || die "the bundle's bin/wine is not the link to wine.app this script replaces"
  rm -rf "$app"
  mkdir -p "$app/Contents/MacOS"
  cp "$BUILD_DIR/wine-build/loader/wine" "$app/Contents/MacOS/wine"
  strip -S "$app/Contents/MacOS/wine"
  cp "$LOADER_DIR/Info.plist" "$app/Contents/Info.plist"
  cp "$EXEVERY_LOADER_PROFILE" "$app/Contents/embedded.provisionprofile"
  # The timestamp comes from a server, which does not always answer.
  local try error
  for try in 1 2 3 4; do
    error="$(codesign --force --sign "$EXEVERY_LOADER_SIGN_IDENTITY" --options runtime --timestamp \
      --entitlements "$LOADER_DIR/wine.entitlements" "$app" 2>&1)" && break
    echo "codesign of wine.app, attempt $try: $error" >&2
    [ "$try" -lt 4 ] || die "codesign of wine.app failed"
    sleep $((try * 5))
  done
  codesign --verify --strict --deep "$app" || die "wine.app does not verify"
  local info
  info="$(codesign -dv "$app" 2>&1)"
  printf '%s\n' "$info" | seen -x "Identifier=$LOADER_BUNDLE_ID" || die "wine.app is not signed as $LOADER_BUNDLE_ID"
  printf '%s\n' "$info" | seen -x "TeamIdentifier=$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.team-identifier' "$LOADER_DIR/wine.entitlements")" \
    || die "wine.app is not signed by the entitlements' team"
  printf '%s\n' "$info" | seen "flags=.*(runtime)" || die "wine.app is not signed with the hardened runtime"
  # Read it whole first: under pipefail, `grep -q` closing the pipe early
  # fails codesign with SIGPIPE and the pipeline with it.
  info="$(codesign -dvv "$app" 2>&1)"
  printf '%s\n' "$info" | seen "^Timestamp=" || die "wine.app has no secure timestamp"
  echo "==> Notarizing the loader"
  local zip="$BUILD_DIR/wine.app-notarize.zip"
  rm -f "$zip"
  ditto -c -k --keepParent "$app" "$zip"
  xcrun notarytool submit "$zip" --keychain-profile "$EXEVERY_LOADER_NOTARY_PROFILE" --wait \
    > "$BUILD_DIR/notarize.log" 2>&1 || { tail -20 "$BUILD_DIR/notarize.log"; die "notarization of wine.app failed"; }
  grep -q "status: Accepted" "$BUILD_DIR/notarize.log" || { tail -20 "$BUILD_DIR/notarize.log"; die "wine.app was not accepted by notarization"; }
  rm -f "$zip"
  xcrun stapler staple "$app" > /dev/null || die "stapling wine.app failed"
  xcrun stapler validate "$app" > /dev/null || die "wine.app's notarization ticket does not validate"
  info="$(spctl -a -t exec -vv "$app" 2>&1 || true)"
  printf '%s\n' "$info" | seen "source=Notarized Developer ID" || die "Gatekeeper does not see wine.app as notarized"
}

# The PE machine type of a file, empty for none (and never a failing status:
# it is used in assignments under set -e).
machine_of() {
  if [ -f "$1" ]; then
    "$LLVM_BIN/llvm-readobj" --file-headers "$1" | sed -n 's/^  Machine: \(IMAGE_FILE_MACHINE_[A-Z0-9]*\).*/\1/p' | head -1
  fi
  return 0
}

# The extension module, one per driver host (NTOS_EXT_ARCHS). build.sh checks
# each: builtin marker, machine, exports and imports.
stage_ntoskrnl_ext() {
  local stage="$BUILD_DIR/stage" out="$BUILD_DIR/ntoskrnl-ext" arch
  echo "==> Building the ntoskrnl extension module (exevery_ntoskrnl.dll: ${NTOS_EXT_ARCHS[*]})"
  if ! resume_check ntoskrnl-ext resume_inputs_ntoskrnl_ext "$out"; then
    resume_begin ntoskrnl-ext
    rm -rf "$out"
    EXEVERY_LLVM_MINGW_DIR="$EXEVERY_LLVM_MINGW_DIR" EXEVERY_LICENCE_DEV_PUBLIC_KEY="$KERNEL_LICENCE_DEV_PUBLIC" sh "$NTOS_EXT_SRC/build.sh" "$out" --arm64-runtime "${NTOS_EXT_ARCHS[@]}" \
      || die "the ntoskrnl extension module does not build"
    resume_done ntoskrnl-ext
  fi
  for arch in "${NTOS_EXT_ARCHS[@]}"; do
    mkdir -p "$stage/wine/lib/wine/$arch-windows"
    cp -f "$out/$arch-windows/exevery_ntoskrnl.dll" "$stage/wine/lib/wine/$arch-windows/exevery_ntoskrnl.dll"
  done
  [ "$RESUME" = 1 ] || rm -rf "$out"
}

# Fail closed unless the shipped file is the one just built from Exevery source.
stage_exevery_fltmgr() {
  local stage="$BUILD_DIR/stage" out="$BUILD_DIR/exevery-fltmgr" arch dst built wines i
  echo "==> Building Exevery's fltmgr.sys (${FLTMGR_ARCHS[*]})"
  if ! resume_check fltmgr resume_inputs_fltmgr "$out"; then
    resume_begin fltmgr
    rm -rf "$out"
    EXEVERY_LLVM_MINGW_DIR="$EXEVERY_LLVM_MINGW_DIR" EXEVERY_LICENCE_DEV_PUBLIC_KEY="$KERNEL_LICENCE_DEV_PUBLIC" bash "$FLTMGR_SRC/build.sh" "$out" "${FLTMGR_ARCHS[@]}" \
      || die "Exevery's fltmgr.sys does not build"
    resume_done fltmgr
  fi
  for arch in "${FLTMGR_ARCHS[@]}"; do
    mkdir -p "$stage/wine/lib/wine/$arch-windows"
    dst="$stage/wine/lib/wine/$arch-windows/fltmgr.sys"
    if [ "$arch" != x86_64 ]; then
      # Wine's, staged just now with the rebuilt Wine files
      wines="$stage/wine/lib/wine/$WINE_FLTMGR_TREE/$arch-windows/fltmgr.sys"
      [[ " ${STAGED_PE[*]} " == *" lib/wine/$arch-windows/fltmgr.sys "* ]] || die "Wine's own $arch fltmgr.sys was not built"
      mkdir -p "$(dirname "$wines")"
      mv -f "$dst" "$wines"
      ! grep -aq "Exevery" "$wines" || die "$wines is not Wine's own fltmgr.sys"
      for i in "${!STAGED_PE[@]}"; do
        [ "${STAGED_PE[$i]}" != "lib/wine/$arch-windows/fltmgr.sys" ] || STAGED_PE[$i]="lib/wine/$WINE_FLTMGR_TREE/$arch-windows/fltmgr.sys"
      done
    fi
    built="$out/$arch-windows/fltmgr.sys"
    cp -f "$built" "$dst"
    cmp -s "$built" "$dst" && grep -aq "Exevery Filter Manager" "$dst" && ! grep -aq "__wine_dbg_" "$dst" \
      || die "$dst is not the fltmgr.sys built from src/fltmgr"
  done
  [ "$RESUME" = 1 ] || rm -rf "$out"
}

stage_kernel_drivers() {
  local stage="$BUILD_DIR/stage" out="$BUILD_DIR/exevery-kernel-drivers" src arch file dst
  echo "==> Building Exevery's input and network drivers and the driver framework (${KERNEL_DRIVER_ARCHS[*]})"
  if ! resume_check kernel-drivers resume_inputs_kernel_drivers "$out"; then
    resume_begin kernel-drivers
    rm -rf "$out"
    for src in "${KERNEL_DRIVER_SRCS[@]}"; do
      EXEVERY_LLVM_MINGW_DIR="$EXEVERY_LLVM_MINGW_DIR" EXEVERY_LICENCE_DEV_PUBLIC_KEY="$KERNEL_LICENCE_DEV_PUBLIC" bash "$src/build.sh" "$out" "${KERNEL_DRIVER_ARCHS[@]}" \
        || die "Exevery's src/${src##*/} does not build"
    done
    EXEVERY_LLVM_MINGW_DIR="$EXEVERY_LLVM_MINGW_DIR" bash "$KERNEL_SESSION_SRC/build.sh" "$out" || die "Exevery's src/session does not build"
    EXEVERY_LLVM_MINGW_DIR="$EXEVERY_LLVM_MINGW_DIR" bash "$KERNEL_SYSTEM_SRC/build.sh" "$out" "${KERNEL_DRIVER_ARCHS[@]}" || die "Exevery's src/system does not build"
    resume_done kernel-drivers
  fi
  for arch in "${KERNEL_DRIVER_ARCHS[@]}"; do
    for file in "${KERNEL_DRIVERS[@]}"; do
      dst="$stage/wine/lib/wine/$arch-windows/$file"
      [ ! -e "$dst" ] || die "Wine has a $file of its own"
      cp "$out/$arch-windows/$file" "$dst" || die "no $arch $file"
      grep -aq "Wine builtin DLL" "$dst" && ! grep -aq "__wine_dbg_" "$dst" || die "$dst is not a driver of Exevery's"
    done
  done
  local files=("${KERNEL_PROGRAMS[@]/#/aarch64-windows/}")
  [ "${#KERNEL_SYSTEM_DRIVERS[@]}" = 0 ] || for arch in "${KERNEL_DRIVER_ARCHS[@]}"; do files+=("${KERNEL_SYSTEM_DRIVERS[@]/#/$arch-windows/}"); done
  for file in "${files[@]}"; do
    dst="$stage/wine/lib/wine/$file"
    [ ! -e "$dst" ] || die "Wine has a $file of its own"
    cp "$out/$file" "$dst" || die "no $file"
    grep -aq "Wine builtin DLL" "$dst" && grep -aqF "$EXEVERY_KERNEL_NOTICE" "$dst" || die "$dst is not a file of Exevery's"
  done
  [ "$RESUME" = 1 ] || rm -rf "$out"
}

# The terms of the kernel modules Exevery owns, and the notice each image
# carries. Fail closed: a module without them would ship with no terms at all.
EXEVERY_KERNEL_TERMS="$KERNEL_DIR/licenses/exevery-kernel/LICENSE.txt"
EXEVERY_KERNEL_NOTICE="Copyright 2026 RacoLab (Exevery). All rights reserved. Not licensed for redistribution or use in other products; see licenses/exevery-kernel/LICENSE.txt."
stage_exevery_kernel_terms() {
  local wine="$BUILD_DIR/stage/wine" file dir arch files
  [ -s "$EXEVERY_KERNEL_TERMS" ] || die "no terms for Exevery's kernel modules at $EXEVERY_KERNEL_TERMS"
  files=("${NTOS_EXT_ARCHS[@]/%/-windows/exevery_ntoskrnl.dll}" "${FLTMGR_ARCHS[@]/%/-windows/fltmgr.sys}")
  for arch in "${KERNEL_DRIVER_ARCHS[@]}"; do files+=("${KERNEL_DRIVERS[@]/#/$arch-windows/}"); done
  for file in "${files[@]}"; do
    grep -aqF "$EXEVERY_KERNEL_NOTICE" "$wine/lib/wine/$file" || die "$file lacks Exevery's copyright notice"
    # the framework runs only through wdfldr.sys, which asks for the record
    [ "${file##*/}" = wdf01000.sys ] || grep -aqF "Exevery licence key: $KERNEL_LICENCE_KIND" "$wine/lib/wine/$file" || die "$file was not built for a $KERNEL_LICENCE_KIND licence record"
  done
  dir="$wine/licenses/exevery-kernel"
  mkdir -p "$dir/third-party"
  cp -f "$EXEVERY_KERNEL_TERMS" "$dir/LICENSE.txt"
  # the licence record the modules ask for, and the licences of the signature
  # code in them
  python3 -I "$LICENCE_SRC/licence.py" sign --key "$EXEVERY_KERNEL_LICENCE_KEY" --kind "$KERNEL_LICENCE_KIND" \
    --terms "$EXEVERY_KERNEL_TERMS" --out "$dir/RECORD.txt" || die "cannot sign the kernel modules' licence record"
  cp -f "$LICENCE_SRC/vendor/ORIGIN.txt" "$dir/third-party/ORIGIN.txt"
  cp -f "$LICENCE_SRC/vendor/ring/LICENSE-BoringSSL" "$dir/third-party/LICENSE-BoringSSL.txt"
  cp -f "$LICENCE_SRC/vendor/ring/third_party/fiat/LICENSE" "$dir/third-party/LICENSE-fiat-crypto.txt"
  cp -f "$LICENCE_SRC/vendor/aws-lc/LICENSE" "$dir/third-party/LICENSE-AWS-LC.txt"
  cp -f "$KMDF_SOURCE/LICENSE" "$dir/third-party/LICENSE-windows-driver-frameworks.txt"
}

# Without EXEVERY_KERNEL_DIR: Wine's own fltmgr.sys stays where the rebuilt
# Wine files put it (its ARM64X file serves the x64 driver host too), and
# nothing of Exevery's kernel modules is in the stage.
check_no_exevery_kernel() {
  local wine="$BUILD_DIR/stage/wine" arch f
  for arch in aarch64 i386; do
    f="$wine/lib/wine/$arch-windows/fltmgr.sys"
    [[ " ${STAGED_PE[*]} " == *" lib/wine/$arch-windows/fltmgr.sys "* ]] && [ -s "$f" ] || die "Wine's own $arch fltmgr.sys was not built"
    ! grep -aq "Exevery" "$f" || die "$f is not Wine's own fltmgr.sys"
  done
  f="$(find "$wine" -name 'exevery_ntoskrnl*' -o -name 'linuxhost*' -o -name kbdclass.sys -o -name fwpkclnt.sys -o -name 'wdf*.sys' -o -name win32k.sys -o -name smss.exe -o -name wininit.exe -o -name winlogon.exe -o -name tcpip.sys -o -name ci.dll -o -name exevery-system.cat -o -path "*/$WINE_FLTMGR_TREE" -o -path '*/licenses/exevery-kernel')"
  [ -z "$f" ] || die "the stage holds parts of Exevery's kernel modules without EXEVERY_KERNEL_DIR: $f"
}

stage_linuxhost() {
  local stage="$BUILD_DIR/stage" out="$BUILD_DIR/exevery-linuxhost" dst built
  echo "==> Building Exevery's linuxhost.dll (x86_64)"
  if ! resume_check linuxhost resume_inputs_linuxhost "$out"; then
    resume_begin linuxhost
    rm -rf "$out"
    EXEVERY_LLVM_MINGW_DIR="$EXEVERY_LLVM_MINGW_DIR" bash "$LINUXHOST_SRC/build.sh" "$out" \
      || die "Exevery's linuxhost.dll does not build"
    resume_done linuxhost
  fi
  mkdir -p "$stage/wine/lib/linuxhost/x86_64-windows"
  dst="$stage/wine/lib/linuxhost/x86_64-windows/linuxhost.dll"
  built="$out/x86_64-windows/linuxhost.dll"
  cp -f "$built" "$dst"
  cmp -s "$built" "$dst" || die "$dst is not the linuxhost.dll built from src/linuxhost"
  [ "$RESUME" = 1 ] || rm -rf "$out"
}

# Every file of Windows has version information, and programs read it: Wine's
# and ours get it where they have none. Last, as the files must be complete.
stage_version_info() {
  local lib="$BUILD_DIR/stage/wine/lib/wine"
  echo "==> Version information"
  python3 -I "$RT_REPO/scripts/add-version-info.py" "$lib"/*-windows || die "cannot add version information"
  python3 -I "$RT_REPO/scripts/add-version-info.py" --check "$lib"/*-windows || die "a file has no version information"
}

# The catalog of the runtime's Windows files, which wineboot puts where Windows
# keeps its own. It holds the hashes of the finished files, so nothing may
# change them after this.
stage_system_catalog() {
  local wine="$BUILD_DIR/stage/wine"
  [ -n "$KERNEL_DIR" ] || return 0
  echo "==> Catalog of the Windows files"
  python3 -I "$KERNEL_DIR/src/catalog/make-system-catalog.py" "$wine/lib/wine" "$wine/share/wine/exevery-system.cat" \
    || die "cannot write the catalog of the Windows files"
}

stage_exevery_wm() {
  local stage="$BUILD_DIR/stage" out="$BUILD_DIR/exevery-wm" dst built
  echo "==> Building Exevery's window helper (aarch64)"
  if ! resume_check exevery-wm resume_inputs_exevery_wm "$out"; then
    resume_begin exevery-wm
    rm -rf "$out"
    EXEVERY_LLVM_MINGW_DIR="$EXEVERY_LLVM_MINGW_DIR" bash "$EXEVERY_WM_SRC/build.sh" "$out" \
      || die "Exevery's exevery-wm.exe does not build"
    resume_done exevery-wm
  fi
  mkdir -p "$stage/wine/lib/exevery/aarch64-windows"
  dst="$stage/wine/lib/exevery/aarch64-windows/exevery-wm.exe"
  built="$out/aarch64-windows/exevery-wm.exe"
  cp -f "$built" "$dst"
  cmp -s "$built" "$dst" || die "$dst is not the exevery-wm.exe built from src/exevery-wm"
  [ "$RESUME" = 1 ] || rm -rf "$out"
}

# The Steamworks bridge, as Wine builtins: lsteamclient.dll (ARM64X and i386),
# the same files as steamclient64.dll (64-bit games) and steamclient.dll
# (32-bit games), which is what a game's steam_api loads, Proton's steam.exe
# helper, and one unix library under the three names the loader looks up.
# wineboot puts the builtins in system32/syswow64 of every prefix.
stage_steam_bridge() {
  local stage="$BUILD_DIR/stage" b="$BUILD_DIR/wine-build" lib="$BUILD_DIR/stage/wine/lib/wine" f got
  echo "==> Staging the Steamworks bridge"
  "$LLVM_BIN/llvm-objcopy" --strip-debug "$b/dlls/lsteamclient/aarch64-windows/lsteamclient.dll" "$lib/aarch64-windows/lsteamclient.dll" \
    || die "cannot strip aarch64 lsteamclient.dll"
  i686-w64-mingw32-objcopy --strip-debug "$b/dlls/lsteamclient/i386-windows/lsteamclient.dll" "$lib/i386-windows/lsteamclient.dll" \
    || die "cannot strip i386 lsteamclient.dll"
  "$LLVM_BIN/llvm-objcopy" --strip-debug "$b/programs/exevery-steam/aarch64-windows/steam.exe" "$lib/aarch64-windows/steam.exe" \
    || die "cannot strip aarch64 steam.exe"
  i686-w64-mingw32-objcopy --strip-debug "$b/programs/exevery-steam/i386-windows/steam.exe" "$lib/i386-windows/steam.exe" \
    || die "cannot strip i386 steam.exe"
  cp -f "$lib/aarch64-windows/lsteamclient.dll" "$lib/aarch64-windows/steamclient64.dll"
  cp -f "$lib/i386-windows/lsteamclient.dll" "$lib/i386-windows/steamclient.dll"
  got="$(machine_of "$lib/aarch64-windows/lsteamclient.dll")"
  [ "$got" = IMAGE_FILE_MACHINE_ARM64X ] || die "aarch64 lsteamclient.dll is $got, not IMAGE_FILE_MACHINE_ARM64X"
  for f in aarch64-windows/lsteamclient.dll aarch64-windows/steamclient64.dll aarch64-windows/steam.exe \
           i386-windows/lsteamclient.dll i386-windows/steamclient.dll i386-windows/steam.exe; do
    [ "$(dd if="$lib/$f" bs=1 skip=64 count=16 2>/dev/null)" = "Wine builtin DLL" ] || die "$f has no builtin marker"
    STAGED_PE+=("lib/wine/$f")
  done
  for f in lsteamclient.so steamclient.so steamclient64.so; do
    cp -f "$b/dlls/lsteamclient/lsteamclient.so" "$lib/aarch64-unix/$f"
    strip -S "$lib/aarch64-unix/$f"
    codesign --force --sign - "$lib/aarch64-unix/$f" >/dev/null
    STEAM_BRIDGE_UNIX+=("lib/wine/aarch64-unix/$f")
  done
  mkdir -p "$stage/wine/licenses/proton-lsteamclient"
  cp -f "$BUILD_DIR/proton-lsteamclient/LICENSE.proton" "$stage/wine/licenses/proton-lsteamclient/LICENSE.proton"
  cp -f "$BUILD_DIR/proton-lsteamclient/lsteamclient/LICENSE" "$stage/wine/licenses/proton-lsteamclient/LICENSE.lsteamclient"
}

# linuxhost's Linux side, in lib/linuxhost/x86_64-linux beside the DLL, where
# the host looks for it: musl (the C library a module runs on, also its dynamic
# linker), LLVM libunwind as libgcc_s.so.1, Exevery's glibc entry points, and
# the program musl is started on.
stage_linux_userland() {
  local stage="$BUILD_DIR/stage" out="$BUILD_DIR/linux-userland" lic="$BUILD_DIR/stage/wine/licenses" f
  echo "==> Building linuxhost's Linux side (musl, libunwind)"
  if ! resume_check linux-userland resume_inputs_linux_userland "$out"; then
    resume_begin linux-userland
    rm -rf "$out"
    bash "$LINUXHOST_SRC/linux/build-linux.sh" "$EXEVERY_LINUX_USERLAND_SRC" "$out" "$EXEVERY_LLVM_MINGW_DIR" \
      > "$BUILD_DIR/linux-userland.log" 2>&1 || { tail -30 "$BUILD_DIR/linux-userland.log"; die "linuxhost's Linux side does not build"; }
    resume_done linux-userland
  fi
  mkdir -p "$stage/wine/lib/linuxhost/x86_64-linux"
  for f in libc.so ld-linux-x86-64.so.2 libgcc_s.so.1 libexevery-glibc.so exevery-linux-init; do
    [ -f "$out/x86_64-linux/$f" ] || die "the Linux side has no $f"
    cp -f "$out/x86_64-linux/$f" "$stage/wine/lib/linuxhost/x86_64-linux/$f"
  done
  mkdir -p "$lic/musl" "$lic/llvm-compiler-rt" "$lic/llvm-libunwind"
  tar -xzf "$EXEVERY_LINUX_USERLAND_SRC/musl-1.2.5.tar.gz" -O musl-1.2.5/COPYRIGHT > "$lic/musl/COPYRIGHT"
  tar -xJf "$EXEVERY_LINUX_USERLAND_SRC/compiler-rt-21.1.8.src.tar.xz" -O compiler-rt-21.1.8.src/LICENSE.TXT > "$lic/llvm-compiler-rt/LICENSE.TXT"
  tar -xJf "$EXEVERY_LINUX_USERLAND_SRC/libunwind-21.1.8.src.tar.xz" -O libunwind-21.1.8.src/LICENSE.TXT > "$lic/llvm-libunwind/LICENSE.TXT"
  for f in musl/COPYRIGHT llvm-compiler-rt/LICENSE.TXT llvm-libunwind/LICENSE.TXT; do
    [ -s "$lic/$f" ] || die "no licence text for $f"
  done
  [ "$RESUME" = 1 ] || rm -rf "$out"
}

# GnuTLS and the libraries it links, which the Mach9 bundle ships in
# lib/external. The notices were checked against exactly these files.
stage_gnutls_notices() {
  local src="$REPO_ROOT/licenses/gnutls" dst="$BUILD_DIR/stage/wine/licenses/gnutls" name
  (cd "$BUILD_DIR/stage/wine/lib/external" && shasum -a 256 --strict -c "$src/SHA256SUMS" >/dev/null) \
    || die "the bundle's GnuTLS libraries are not the ones licenses/gnutls describes; review the notices"
  mkdir -p "$dst"
  for name in NOTICE.md SHA256SUMS LGPL-2.1.txt LGPL-3.0.txt GPL-3.0.txt Unicode.txt p11-kit.txt; do
    [ -s "$src/$name" ] && [ ! -L "$src/$name" ] || die "missing GnuTLS notice $name"
    cp "$src/$name" "$dst/$name"
  done
}

stage_wine_mono() {
  local stage="$BUILD_DIR/stage" dir="wine-mono-$WINE_MONO_VERSION"
  echo "==> Staging Wine Mono $WINE_MONO_VERSION"
  grep -q "WINE_MONO_VERSION \"$WINE_MONO_VERSION\"" "$WINE_SRC/dlls/mscoree/mscoree_private.h" \
    || die "athei/wine's mscoree does not ask for Wine Mono $WINE_MONO_VERSION"
  rm -rf "$stage/wine/share/wine/mono"
  mkdir -p "$stage/wine/share/wine/mono" "$stage/wine/licenses/wine-mono"
  tar -xJf "$EXEVERY_WINE_MONO_TARBALL" -C "$stage/wine/share/wine/mono"
  [ -f "$stage/wine/share/wine/mono/$dir/bin/libmono-2.0-x86_64.dll" ] \
    && [ -f "$stage/wine/share/wine/mono/$dir/bin/libmono-2.0-x86.dll" ] \
    || die "the Wine Mono tarball has no $dir/bin/libmono-2.0-{x86,x86_64}.dll"
  tar -xJf "$EXEVERY_WINE_MONO_SRC_TARBALL" -C "$stage/wine/licenses/wine-mono" --strip-components 1 "$dir/COPYING"
  [ -s "$stage/wine/licenses/wine-mono/COPYING" ] || die "no COPYING in the Wine Mono source tarball"
}

# The Rust both halves of mtld3d are built with, checked before anything is.
check_mtld3d_rust() {
  local rust="$EXEVERY_MTLD3D_RUST" have t hint
  hint="install it with rustup (RUSTUP_HOME=<dir> rustup toolchain install $MTLD3D_RUST_VERSION --profile minimal --target i686-pc-windows-msvc,aarch64-pc-windows-msvc,arm64ec-pc-windows-msvc) and set EXEVERY_MTLD3D_RUST to <dir>/toolchains/$MTLD3D_RUST_VERSION-aarch64-apple-darwin"
  [ -x "$rust/bin/cargo" ] && [ -x "$rust/bin/rustc" ] || die "no Rust toolchain for mtld3d at $rust; $hint"
  have="$("$rust/bin/rustc" --version)"
  case "$have" in
    *Homebrew*) die "mtld3d needs Rust's own build of $MTLD3D_RUST_VERSION, not $have; $hint" ;;
    "rustc $MTLD3D_RUST_VERSION "*) ;;
    *) die "mtld3d needs Rust $MTLD3D_RUST_VERSION; $rust is $have; $hint" ;;
  esac
  for t in aarch64-apple-darwin i686-pc-windows-msvc aarch64-pc-windows-msvc arm64ec-pc-windows-msvc; do
    [ -d "$rust/lib/rustlib/$t/lib" ] || die "the Rust at $rust lacks the target $t; $hint"
  done
}

# Replaces the bundle's mtld3d with ours. Only the files under
# lib/wine/d3d9/mtld3d change: the placeholders in lib/wine/<arch>-windows stay
# (mtld3d's INSTALL.md: never copy over them). Its d3d8.dll goes to a tree of
# its own, lib/wine/d3d8/mtld3d: beside d3d9.dll every 32-bit program would get
# it whatever wine-ntdll-d3d8-follows-d3d9-arm64 says.
stage_mtld3d() {
  local stage="$BUILD_DIR/stage" tree="$BUILD_DIR/stage/wine/lib/wine/d3d9/mtld3d" tmp="$BUILD_DIR/mtld3d-release" f
  local d3d8="$BUILD_DIR/stage/wine/lib/wine/$MTLD3D_D3D8_TREE"
  echo "==> Staging mtld3d $MTLD3D_VERSION"
  rm -rf "$tmp"; mkdir -p "$tmp"
  tar -xJf "$EXEVERY_MTLD3D_TARBALL" -C "$tmp"
  for f in "${MTLD3D_FILES[@]}"; do
    [ -f "$tree/$f" ] || die "the bundle has no lib/wine/d3d9/mtld3d/$f to replace"
    [ -f "$tmp/wine/$f" ] || die "the mtld3d tarball has no wine/$f"
    cp -f "$tmp/wine/$f" "$tree/$f"
  done
  [ "$(find "$tree" -type f | wc -l | tr -d ' ')" = "${#MTLD3D_FILES[@]}" ] \
    || die "lib/wine/d3d9/mtld3d holds files this step does not replace"
  build_mtld3d_unix "$tmp/wine/aarch64-unix/mtld3d.so" "$tree/aarch64-unix/mtld3d.so"
  build_mtld3d_windows "$tmp/wine" "$tree" "$d3d8"
  mkdir -p "$stage/wine/licenses/mtld3d"
  cp -f "$tmp/LICENSE" "$stage/wine/licenses/mtld3d/LICENSE"
  # Zlib, clause 2: an altered version is plainly marked as such.
  {
    echo "The files under lib/wine/d3d9/mtld3d and lib/wine/$MTLD3D_D3D8_TREE are not"
    echo "athei's release build: they are built by Exevery from athei/mtld3d $MTLD3D_VERSION ($MTLD3D_COMMIT) with"
    echo "these changes (patches/mtld3d/ in Exevery's runtime repository;"
    echo "THIRD_PARTY_NOTICES.md there names them too):"
    grep -v '^#' "$MTLD3D_PATCHES/SERIES" | sed '/^$/d; s/^/  /'
  } > "$stage/wine/licenses/mtld3d/MODIFIED"
}

# mtld3d's unix half from EXEVERY_MTLD3D_SRC plus patches/mtld3d/SERIES, built
# the way mtld3d's Makefile builds its release (`make unix-arm64 PROD=1`), with
# no network. The release's own .so ($1) fixes the ABI: the rebuilt one ($2)
# must export exactly the same symbols, since the PE half calls into it.
build_mtld3d_unix() {
  local release_so="$1" out="$2" src="$BUILD_DIR/mtld3d-src" built
  echo "==> Building mtld3d's unix half from athei/mtld3d ${MTLD3D_COMMIT:0:11} + patches/mtld3d"
  [ "$(git -C "$EXEVERY_MTLD3D_SRC" rev-parse HEAD)" = "$MTLD3D_COMMIT" ] \
    || die "EXEVERY_MTLD3D_SRC is not checked out at $MTLD3D_COMMIT"
  [ -z "$(git -C "$EXEVERY_MTLD3D_SRC" status --porcelain)" ] || die "EXEVERY_MTLD3D_SRC has local changes"
  built="$src/unix/target/aarch64-apple-darwin/production/libmtld3d_unix.dylib"
  if ! resume_check mtld3d-unix resume_inputs_mtld3d_unix "$src" "$built"; then
    resume_begin mtld3d-unix
    mtld3d_source "$src"
    mtld3d_compile "$src"
    resume_done mtld3d-unix
  fi
  [ -f "$built" ] || die "mtld3d's unix build left no libmtld3d_unix.dylib"
  diff <(nm -gUj "$release_so" | sort) <(nm -gUj "$built" | sort) >/dev/null \
    || die "the rebuilt mtld3d.so does not export what the $MTLD3D_VERSION release's does"
  [ "$(otool -D "$built" | sed -n 2p)" = "@rpath/mtld3d.so" ] || die "the rebuilt mtld3d.so has the wrong install name"
  cp -f "$built" "$out"
  # The linker's debug map names every object file by its full path.
  strip -S "$out"
  codesign --force --sign - "$out" >/dev/null
}

# mtld3d's Windows half from the same source. The release ($1) again fixes the
# ABI: each DLL has to export the same names under the same ordinals.
build_mtld3d_windows() {
  local release="$1" tree="$2" d3d8="$3" src="$BUILD_DIR/mtld3d-windows-src" out="$BUILD_DIR/mtld3d-windows" f
  local readobj="$EXEVERY_LLVM_MINGW_DIR/bin/llvm-readobj"
  echo "==> Building mtld3d's Windows half from athei/mtld3d ${MTLD3D_COMMIT:0:11} + patches/mtld3d"
  if ! resume_check mtld3d-windows resume_inputs_mtld3d_windows "$src" "$out"; then
    resume_begin mtld3d-windows
    mtld3d_source "$src"
    rm -rf "$out"
    EXEVERY_MTLD3D_RUST="$EXEVERY_MTLD3D_RUST" EXEVERY_LLVM_MINGW_DIR="$EXEVERY_LLVM_MINGW_DIR" \
      MTLD3D_RUST_VERSION="$MTLD3D_RUST_VERSION" MTLD3D_CFLAGS="$(c_path_maps)" \
      bash "$REPO_ROOT/scripts/build-mtld3d-windows.sh" "$src" "$BUILD_DIR/stage/wine" "$out" \
      > "$BUILD_DIR/mtld3d-windows.log" 2>&1 || die "mtld3d's Windows half failed to build (see $BUILD_DIR/mtld3d-windows.log)"
    resume_done mtld3d-windows
  fi
  rm -rf "$d3d8"; mkdir -p "$d3d8/i386-windows"
  for f in "${MTLD3D_FILES[@]}" "$MTLD3D_D3D8_FILE"; do
    case "$f" in *.dll) ;; *) continue ;; esac
    [ -f "$out/$f" ] || die "mtld3d's Windows build left no $f"
    [ "$(dd if="$out/$f" bs=1 skip=64 count=16 2>/dev/null)" = "Wine builtin DLL" ] || die "the rebuilt $f has no Wine builtin marker"
    diff <("$readobj" --coff-exports "$release/$f" | grep -E 'Ordinal|Name') \
         <("$readobj" --coff-exports "$out/$f" | grep -E 'Ordinal|Name') >/dev/null \
      || die "the rebuilt $f does not export what the $MTLD3D_VERSION release's does"
    case "$f" in "$MTLD3D_D3D8_FILE") cp -f "$out/$f" "$d3d8/$f" ;; *) cp -f "$out/$f" "$tree/$f" ;; esac
  done
}

# athei/mtld3d plus patches/mtld3d/SERIES.
mtld3d_source() {
  local src="$1" name
  rm -rf "$src"; mkdir -p "$src"
  rsync -a --exclude .git --exclude target/ "$EXEVERY_MTLD3D_SRC/" "$src/"
  while read -r name; do
    case "$name" in ''|'#'*) continue ;; esac
    echo "    $name"
    patch -d "$src" -p1 --forward --no-backup-if-mismatch -s < "$MTLD3D_PATCHES/$name" \
      || die "$name does not apply to athei/mtld3d $MTLD3D_COMMIT"
  done < "$MTLD3D_PATCHES/SERIES"
}

# The unix half, built offline.
mtld3d_compile() {
  local src="$1"
  # rustc also takes the last matching prefix; panic messages hold these paths.
  ( cd "$src/unix" && CFLAGS="-DNDEBUG $(c_path_maps)" CXXFLAGS="-DNDEBUG $(c_path_maps)" \
      RUSTC="$EXEVERY_MTLD3D_RUST/bin/rustc" \
      RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=$HOME=/exevery/home --remap-path-prefix=$src=/exevery/mtld3d" \
      "$EXEVERY_MTLD3D_RUST/bin/cargo" rustc --offline --locked --profile production --target aarch64-apple-darwin \
        -p mtld3d-unix --crate-type cdylib -- -C link-arg=-Wl,-install_name,@rpath/mtld3d.so ) \
    > "$BUILD_DIR/mtld3d-unix.log" 2>&1 || die "mtld3d's unix half failed to build (see $BUILD_DIR/mtld3d-unix.log)"
}

stage_wine_gecko() {
  local stage="$BUILD_DIR/stage" arch
  echo "==> Staging Wine Gecko $WINE_GECKO_VERSION"
  grep -q "#define GECKO_VERSION \"$WINE_GECKO_VERSION\"" "$WINE_SRC/dlls/appwiz.cpl/addons.c" \
    || die "athei/wine's mshtml does not ask for Wine Gecko $WINE_GECKO_VERSION"
  rm -rf "$stage/wine/share/wine/gecko"
  mkdir -p "$stage/wine/share/wine/gecko" "$stage/wine/licenses/wine-gecko"
  tar -xJf "$EXEVERY_WINE_GECKO_X86_TARBALL" -C "$stage/wine/share/wine/gecko"
  tar -xJf "$EXEVERY_WINE_GECKO_X86_64_TARBALL" -C "$stage/wine/share/wine/gecko"
  for arch in x86 x86_64; do
    [ -f "$stage/wine/share/wine/gecko/wine-gecko-$WINE_GECKO_VERSION-$arch/xul.dll" ] \
      || die "the Wine Gecko $arch tarball has no wine-gecko-$WINE_GECKO_VERSION-$arch/xul.dll"
  done
  # The archives carry no licence text of their own. Gecko is under the
  # Mozilla Public License 2.0, which asks that recipients be told where the
  # source is.
  cat > "$stage/wine/licenses/wine-gecko/NOTICE" <<EOF
Wine Gecko $WINE_GECKO_VERSION (share/wine/gecko) is the Wine project's build of Mozilla's
Gecko layout engine, distributed unmodified. It is licensed under the Mozilla
Public License 2.0 (https://www.mozilla.org/MPL/2.0/), with some components
under other licences named in its source.

Source: https://dl.winehq.org/wine/wine-gecko/$WINE_GECKO_VERSION/wine-gecko-$WINE_GECKO_VERSION-src.tar.xz
        https://gitlab.winehq.org/wine/wine-gecko
EOF
}

# The bundle's libraries name themselves next to the loader; a unix library
# that links them finds them in lib/external.
relink_external() {
  local dep
  for dep in $(otool -L "$1" | awk '$1 ~ /^@loader_path\/lib/ {print $1}'); do
    [ -f "$BUILD_DIR/stage/wine/lib/external/${dep##*/}" ] || die "${1##*/} needs ${dep##*/}, which the bundle lacks"
    install_name_tool -change "$dep" "@loader_path/../../external/${dep##*/}" "$1"
  done
  ! otool -L "$1" | seen homebrew || die "${1##*/} links a Homebrew library"
}

# Ogg files and Vorbis sound: GStreamer's own plugins, beside the bundle's.
stage_gstreamer_plugins() {
  local w="$BUILD_DIR/stage/wine" lic src="$BUILD_DIR/gstreamer" name
  cp -f "$src/plugins/libgstogg.dylib" "$src/plugins/libgstvorbis.dylib" "$w/lib/external/gstreamer-1.0/"
  lic="$w/licenses/gstreamer"
  mkdir -p "$lic"
  cp -f "$src/gst-plugins-base-1.28.8/COPYING" "$lic/gst-plugins-base-COPYING"
  for name in libogg-1.3.6 libvorbis-1.3.7; do
    cp -f "$src/$name/COPYING" "$lic/$name-COPYING"
  done
}

stage_bundle() {
  local stage="$BUILD_DIR/stage" b="$BUILD_DIR/wine-build"
  echo "==> Overlaying our pieces onto the bundle"
  cp -f "$b/server/wineserver" "$stage/wine/bin/wineserver"
  otool -L "$stage/wine/bin/wineserver" | seen "@rpath/libinotify.0.dylib" || die "wineserver does not link libinotify"
  install_name_tool -add_rpath "@loader_path/../lib" "$stage/wine/bin/wineserver"
  # The linker's debug map names every object file by its full path.
  strip -S "$stage/wine/bin/wineserver"
  codesign --force --sign - "$stage/wine/bin/wineserver" >/dev/null
  cp -f "$LIBINOTIFY_DIR/lib/libinotify.0.dylib" "$stage/wine/lib/libinotify.0.dylib"
  codesign --force --sign - "$stage/wine/lib/libinotify.0.dylib" >/dev/null
  mkdir -p "$stage/wine/licenses/libinotify"
  cp -f "$BUILD_DIR/libinotify-src/LICENSE" "$stage/wine/licenses/libinotify/LICENSE"
  cp -f "$b/loader/wine.inf" "$stage/wine/share/wine/wine.inf"
  local entry lib
  for entry in "${UNIX_LIBS[@]}"; do
    lib="${entry#*:}"
    if [ "$lib" = winemacmf.so ]; then
      nm -gU "$b/dlls/winemacmf/$lib" | awk '{print $3}' | grep -Fx '___wine_unix_call_wow64_funcs' >/dev/null \
        || die "winemacmf.so lacks the WoW64 entry table"
    fi
    if [ ! -e "$stage/wine/lib/wine/aarch64-unix/$lib" ]; then
      # One a patch adds (winemacmf.so): nothing to compare with.
      cp -f "$b/dlls/${entry%%:*}/$lib" "$stage/wine/lib/wine/aarch64-unix/$lib"
      strip -S "$stage/wine/lib/wine/aarch64-unix/$lib"
      codesign --force --sign - "$stage/wine/lib/wine/aarch64-unix/$lib" >/dev/null
      continue
    fi
    # A library built from the same source with the same configuration
    # exports everything the shipped one does; a missing export means this
    # build's configure drifted from the bundle's (a font, OpenGL or Vulkan
    # path). The only additions allowed are the ones our patches make:
    # winemac.so's canvas entry points (wine-v1-canvas-arm64) and its remote
    # layer for DXMT (macdrv_dxmt_*, wine-winemac-dxmt-remote-layer-arm64).
    local missing extra
    missing="$(comm -23 <(nm -gU "$stage/wine/lib/wine/aarch64-unix/$lib" | awk '{print $3}' | sort) \
                        <(nm -gU "$b/dlls/${entry%%:*}/$lib" | awk '{print $3}' | sort))"
    extra="$(comm -13 <(nm -gU "$stage/wine/lib/wine/aarch64-unix/$lib" | awk '{print $3}' | sort) \
                      <(nm -gU "$b/dlls/${entry%%:*}/$lib" | awk '{print $3}' | sort) | grep -Ev '^_macdrv_(v1_|dxmt_)' || true)"
    if [ "$lib" = winemacmf.so ] && [ "$extra" = ___wine_unix_call_wow64_funcs ]; then
      extra=
    fi
    # The system calls our patches declare, and each of them.
    if [ "$lib" = ntdll.so ] || [ "$lib" = win32u.so ]; then
      local declared
      declared="$(added_system_calls "${lib%.so}")"
      missing="$missing$(comm -23 <(printf '%s\n' "$declared") <(nm -gU "$b/dlls/${entry%%:*}/$lib" | awk '{print $3}' | sort))"
      extra="$(comm -13 <(printf '%s\n' "$declared") <(printf '%s\n' "$extra" | sort))"
    fi
    [ -z "$missing" ] || die "rebuilt $lib lacks exports of the bundle's: $(echo $missing)"
    [ -z "$extra" ] || die "rebuilt $lib exports what the bundle's does not: $(echo $extra)"
    cp -f "$b/dlls/${entry%%:*}/$lib" "$stage/wine/lib/wine/aarch64-unix/$lib"
    strip -S "$stage/wine/lib/wine/aarch64-unix/$lib"
    if [ "$lib" = winegstreamer.so ]; then
      relink_external "$stage/wine/lib/wine/aarch64-unix/$lib"
    fi
    codesign --force --sign - "$stage/wine/lib/wine/aarch64-unix/$lib" >/dev/null
    file "$stage/wine/lib/wine/aarch64-unix/$lib" | seen "arm64" || die "$lib is not arm64"
  done
  # Built with -g; the bundle ships its DLLs without debug sections, so do we.
  # Each keeps the machine type of the file it replaces (an aarch64 DLL is
  # ARM64X, so x64 programs under ARM64EC can load it; services.exe is plain
  # ARM64); a new aarch64 module must be ARM64X.
  local arch file want got
  STAGED_PE=()
  STEAM_BRIDGE_UNIX=()
  for entry in "${PE_MODULES[@]}"; do
    file="${entry#*:}"
    for arch in $(pe_archs "$entry"); do
      want="$(machine_of "$stage/wine/lib/wine/$arch/$file")"
      [ -n "$want" ] || { [ "$arch" = aarch64-windows ] && want=IMAGE_FILE_MACHINE_ARM64X || want=IMAGE_FILE_MACHINE_I386; }
      local change
      for change in "${PE_MACHINE_CHANGES[@]}"; do
        [ "${change%%:*}:$(cut -d: -f2 <<< "$change")" = "$file:$arch" ] && want="${change##*:}"
      done
      # i386 files come from mingw-w64 gcc, whose symbol tables llvm-objcopy
      # can refuse; its own objcopy strips them.
      if [ "$arch" = i386-windows ]; then
        i686-w64-mingw32-objcopy --strip-debug "$b/${entry%%:*}/$arch/$file" "$stage/wine/lib/wine/$arch/$file"
      else
        "$LLVM_BIN/llvm-objcopy" --strip-debug "$b/${entry%%:*}/$arch/$file" "$stage/wine/lib/wine/$arch/$file"
      fi \
        || die "cannot strip $arch $file"
      got="$(machine_of "$stage/wine/lib/wine/$arch/$file")"
      [ "$got" = "$want" ] || die "$arch $file is $got, not $want"
      STAGED_PE+=("lib/wine/$arch/$file")
    done
  done
  file "$stage/wine/bin/wineserver" | seen "arm64" || die "wineserver is not arm64"
  stage_x64_kernel
  # Before runtime.json below, which lists every file staged so far.
  if [ -n "$KERNEL_DIR" ]; then
    stage_ntoskrnl_ext
    stage_exevery_fltmgr
    stage_kernel_drivers
    stage_exevery_kernel_terms
    stage_linuxhost
    stage_linux_userland
  else
    check_no_exevery_kernel
  fi
  stage_exevery_wm
  stage_steam_bridge
  stage_loader
  stage_gnutls_notices
  stage_gstreamer_plugins
  mkdir -p "$stage/wine/licenses/dxmt-pipeline"
  cp "$DXMT_TOOLS_SRC/LICENSE" "$DXMT_TOOLS_SRC/NOTICE" "$stage/wine/licenses/dxmt-pipeline/"
  stage_wine_mono
  stage_wine_gecko
  stage_mtld3d
  build_dxmt
  build_fex
  build_kosmickrisp
  stage_version_info
  stage_system_catalog
  EXEVERY_STEAM_BRIDGE_JSON="$(python3 -I -c 'import json,sys; print(json.dumps({"source": "https://github.com/ValveSoftware/Proton", "commit": sys.argv[1], "archive_sha256": sys.argv[2], "license": "BSD-3-Clause (Proton); Steamworks SDK licence for the SDK headers it is generated from (licenses/proton-lsteamclient)", "modules": ["dlls/lsteamclient", "programs/exevery-steam (steam_helper)"], "patches": [l.strip() for l in open(sys.argv[3]) if l.strip() and not l.startswith("#")], "files": sys.argv[4].split() + sys.argv[5].split()}))' \
    "$PROTON_COMMIT" "$PROTON_LSTEAMCLIENT_SHA256" "$PROTON_PATCHES/SERIES" "${STEAM_BRIDGE_UNIX[*]}" \
    "lib/wine/aarch64-windows/lsteamclient.dll lib/wine/aarch64-windows/steamclient64.dll lib/wine/aarch64-windows/steam.exe lib/wine/i386-windows/lsteamclient.dll lib/wine/i386-windows/steamclient.dll lib/wine/i386-windows/steam.exe")" \
  EXEVERY_MTLD3D_BUILD="$MTLD3D_COMMIT|$("$EXEVERY_MTLD3D_RUST/bin/rustc" --version)|$MTLD3D_PATCHES" \
  EXEVERY_KERNEL_INCLUDED="${KERNEL_DIR:+1}" EXEVERY_KERNEL_SYSTEM_DRIVERS="${KERNEL_SYSTEM_DRIVERS[*]:-}" EXEVERY_KERNEL_LICENCE_KIND="$KERNEL_LICENCE_KIND" \
  EXEVERY_RESUMED_PIECES="$([ "$RESUME" = 1 ] && printf '%s|%s' "${RESUME_REUSED[*]-}" "${RESUME_BUILT[*]-}" || true)" \
  python3 -I - "$stage" "$REVISION" "$RUNTIME_ID" "$RT_REPO/patches/SERIES" "$WINE_PATCHES" \
    "$MACH9_VERSION" "$MACH9_SHA256" "$ATHEI_WINE_COMMIT" "$ATHEI_WINE_SHA256" "${STAGED_PE[*]}" "${UNIX_LIBS[*]#*:}" \
    "$RT_REPO/patches/DXMT_SERIES" "$DXMT_PATCHES" "$ATHEI_DXMT_COMMIT" "${DXMT_DLLS[*]}" "$DXMT_BUILT_METALLIB_SHA256:$DXMT_METAL_TOOLCHAIN" \
    "$LLVM_MINGW_VERSION" "$LOADER_BUNDLE_ID" "$LOADER_MIN_MACOS" "$EXEVERY_LOADER_SIGN_IDENTITY" \
    "$LOADER_DIR/wine.entitlements" "$EXEVERY_LOADER_PROFILE" "$EXEVERY_DXMT_LLVM_DIR/EXEVERY_LLVM_BUILD.json" \
    "${DXMT_AIR_SHA256[*]}" "${DXMT_TOOLS[*]}" \
    "$RT_REPO/patches/FEX_SERIES" "$FEX_PATCHES" "$ATHEI_FEX_COMMIT" "${FEX_DLLS[*]}" \
    "$KK_DYLIB" "$ATHEI_MESA_COMMIT" "$RT_REPO/patches/MESA_SERIES" "$RT_REPO/patches/mesa" \
    "$WINE_MONO_VERSION" "$WINE_MONO_SHA256" "$WINE_MONO_SRC_SHA256" \
    "$LIBINOTIFY_VERSION" "$LIBINOTIFY_SHA256" \
    "$WINE_GECKO_VERSION" "$WINE_GECKO_X86_SHA256" "$WINE_GECKO_X86_64_SHA256" \
    "$MTLD3D_VERSION" "$MTLD3D_SHA256" "${MTLD3D_FILES[*]}" "$MTLD3D_D3D8_TREE/$MTLD3D_D3D8_FILE" <<'PY'
import hashlib, json, os, stat, sys
from pathlib import Path
(stage, revision, runtime_id, series, patch_dir, m9v, m9sha, wcommit, wsha, pe_dlls, unix_libs,
 dxmt_series, dxmt_patch_dir, dxmt_commit, dxmt_dlls, metallib_sha, llvm_mingw,
 loader_id, loader_minos, sign_identity, entitlements, profile, llvm_stamp, air_pins, dxmt_tools,
 fex_series, fex_patch_dir, fex_commit, fex_dlls,
 kk_dylib, mesa_commit, mesa_series, mesa_patch_dir,
 mono_version, mono_sha, mono_src_sha, inotify_version, inotify_sha,
 gecko_version, gecko_x86_sha, gecko_x86_64_sha,
 mtld3d_version, mtld3d_sha, mtld3d_files, mtld3d_d3d8) = sys.argv[1:]
mtld3d_paths = [f"lib/wine/d3d9/mtld3d/{f}" for f in mtld3d_files.split()] + [f"lib/wine/{mtld3d_d3d8}"]
llvm_build = json.load(open(llvm_stamp))
import plistlib, subprocess
profile_info = plistlib.loads(subprocess.run(["security", "cms", "-D", "-i", profile],
                                             check=True, capture_output=True).stdout)
stage = Path(stage); wine = stage / "wine"
def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()
def series_patches(series, patch_dir):
    out = []
    for line in Path(series).read_text().splitlines():
        name = line.strip()
        if name and not name.startswith("#"):
            out.append({"name": name, "sha256": sha(Path(patch_dir) / name)})
    return out
patches = series_patches(series, patch_dir)
build = {
    "schema_version": 1,
    "runtime_id": runtime_id,
    "revision": revision,
    "base": {"name": "athei/mach9 engine bundle", "version": m9v,
             "file": f"wine-{m9v}-macos-arm64.tar.xz", "sha256": m9sha,
             "licenses": {"mach9": "Zlib", "wine": "LGPL-2.1-or-later", "fex": "MIT",
                          "dxmt": "LGPL-2.1-or-later", "mtld3d": "Zlib", "mesa": "MIT"}},
    "rebuilt": {"source": "https://github.com/athei/wine", "commit": wcommit,
                "source_tarball_sha256": wsha, "license": "LGPL-2.1-or-later",
                "files": ["bin/wineserver", "share/wine/wine.inf"]
                         + [f"lib/wine/aarch64-unix/{u}" for u in unix_libs.split()]
                         + pe_dlls.split(),
                "pe_toolchain": {"aarch64_arm64ec_x86_64": f"llvm-mingw {llvm_mingw}",
                                 "i386": "mingw-w64 gcc"},
                "patches": patches},
    "rebuilt_dxmt": {"source": "https://github.com/athei/dxmt", "commit": dxmt_commit,
                     "license": "LGPL-2.1-or-later", "toolchain": f"llvm-mingw {llvm_mingw}",
                     "files": [f"lib/wine/dxgi/dxmt/{arch}/{d}.dll" for d in dxmt_dlls.split()
                               for arch in ("aarch64-windows", "i386-windows")]
                              + [f"lib/wine/dxgi/dxmt/aarch64-windows/{d}.dll" for d in ("nvapi64", "nvngx", "libxess_dx11")]
                              + ["lib/wine/d3d12/dxmt/aarch64-windows/d3d12.dll"]
                              + ["lib/wine/aarch64-unix/winemetal.so"],
                     "unix_toolchain": {"llvm": llvm_build["llvm_version"], "llvm_tag": llvm_build["tag"],
                                        "llvm_source_sha256": llvm_build["source_sha256"],
                                        "llvm_cmake_options": llvm_build["cmake_options"],
                                        "built_by": "scripts/build-dxmt-llvm-darwin-arm64.sh"},
                     "air_shaders": {"from": "the bundle's own winemetal.so",
                                     "sha256": dict(p.split(":") for p in air_pins.split())},
                     "tools": {"source": "src/dxmt-pipeline",
                               "license": "Apache-2.0 (front ends, after Recall), LGPL-2.1-or-later (cache library)",
                               "files": [f"lib/wine/dxgi/dxmt/tools/{t}" for t in dxmt_tools.split()]},
                     "metallib": {"from": "dxmt_command.metal, built for macOS 26.4",
                                  "metal_toolchain": metallib_sha.split(":")[1],
                                  "sha256": metallib_sha.split(":")[0]},
                     "patches": series_patches(dxmt_series, dxmt_patch_dir)},
    "dxmt_extensions": {"license": "Exevery (owned)",
                        "files": ["lib/wine/d3d12/dxmt/i386-windows/d3d12.dll",
                                  "lib/wine/aarch64-windows/exevery_dxbc.dll",
                                  "lib/wine/i386-windows/exevery_dxbc.dll",
                                  "lib/wine/aarch64-unix/libexevery_render.dylib"]},
    "d3d12_upscalers": {"license": "Exevery (owned); AMD and Intel SDK headers (MIT)",
                        "sdk_notices": "licenses/d3d12-upscalers/SDK-NOTICES.txt",
                        "files": [f"lib/wine/dxgi/dxmt/aarch64-windows/{d}.dll"
                                  for d in ("amd_fidelityfx_dx12", "libxess")]},
    "rebuilt_kosmickrisp": {"source": "https://github.com/athei/mesa", "commit": mesa_commit, "license": "MIT",
                            "build": "scripts/build-kosmickrisp.sh", "files": [kk_dylib],
                            "patches": series_patches(mesa_series, mesa_patch_dir)},
    "rebuilt_fex": {"source": "https://github.com/athei/FEX", "commit": fex_commit, "license": "MIT",
                    "toolchain": f"llvm-mingw {llvm_mingw}",
                    "files": [f"lib/wine/aarch64-windows/{d}" for d in fex_dlls.split()],
                    "patches": series_patches(fex_series, fex_patch_dir)},
    "ntoskrnl_ext": {"source": "exevery-kernel: src/ntoskrnl-ext",
                     "license": "Exevery (owned; no Wine source or header); licenses/exevery-kernel/LICENSE.txt",
                     "files": ["lib/wine/aarch64-windows/exevery_ntoskrnl.dll",
                               "lib/wine/x86_64-windows/exevery_ntoskrnl.dll",
                               "lib/wine/i386-windows/exevery_ntoskrnl.dll"],
                     "licence_record": {"file": "licenses/exevery-kernel/RECORD.txt",
                                        "key": os.environ["EXEVERY_KERNEL_LICENCE_KIND"]},
                     "toolchain": {"aarch64": f"llvm-mingw {llvm_mingw}",
                                   "x86_64": "mingw-w64 gcc", "i386": "mingw-w64 gcc"}},
    "kernel_drivers": {"source": "exevery-kernel: src/input, src/fwpkclnt, src/wdfldr, src/kmdf, src/win32k, src/session, src/system",
                       "license": "Exevery (owned; no Wine source or header); licenses/exevery-kernel/LICENSE.txt. "
                                  "wdf01000.sys: Microsoft's Windows Driver Frameworks, MIT",
                       "files": [f"lib/wine/{arch}-windows/{name}.sys" for arch in ("aarch64", "x86_64")
                                 for name in ("kbdclass", "exkbdprt", "mouclass", "exmouprt", "fwpkclnt", "wdfldr", "wdf01000", "win32k")]
                                + [f"lib/wine/aarch64-windows/{name}.exe" for name in ("smss", "wininit", "winlogon")]
                                + [f"lib/wine/{arch}-windows/{name}" for arch in ("aarch64", "x86_64")
                                   for name in os.environ["EXEVERY_KERNEL_SYSTEM_DRIVERS"].split()]},
    "loader": {"source": "https://github.com/athei/wine", "commit": wcommit,
               "files": ["lib/wine/aarch64-unix/wine.app"],
               "built_from": "loader/main.c", "macos_min": loader_minos,
               "bundle_identifier": loader_id,
               "signing": {"identity": sign_identity, "hardened_runtime": True, "timestamp": True, "notarized": True,
                           "team": profile_info["TeamIdentifier"][0],
                           "entitlements": {"file": "loader/wine.entitlements",
                                            "sha256": sha(entitlements)},
                           "provisioning_profile": {"name": profile_info["Name"], "uuid": profile_info["UUID"],
                                                    "expires": profile_info["ExpirationDate"].strftime("%Y-%m-%d")}}},
    "wine_mono": {"name": "Wine Mono", "version": mono_version,
                  "file": f"wine-mono-{mono_version}-x86.tar.xz", "sha256": mono_sha,
                  "source": {"file": f"wine-mono-{mono_version}-src.tar.xz", "sha256": mono_src_sha},
                  "upstream_url": f"https://github.com/wine-mono/wine-mono/releases/tag/wine-mono-{mono_version}",
                  "license": "MIT, LGPL-2.1, GPL and others per component (licenses/wine-mono/COPYING)",
                  "files": [f"share/wine/mono/wine-mono-{mono_version}", "licenses/wine-mono/COPYING"]},
    "mtld3d": {"name": "mtld3d", "version": mtld3d_version, "file": "mtld3d.tar.xz", "sha256": mtld3d_sha,
               "upstream_url": f"https://github.com/athei/mtld3d/releases/tag/{mtld3d_version}",
               "license": "Zlib (licenses/mtld3d/LICENSE)",
               "files": mtld3d_paths + ["licenses/mtld3d/LICENSE"]},
    "wine_gecko": {"name": "Wine Gecko", "version": gecko_version,
                   "archives": [{"file": f"wine-gecko-{gecko_version}-x86.tar.xz", "sha256": gecko_x86_sha},
                                {"file": f"wine-gecko-{gecko_version}-x86_64.tar.xz", "sha256": gecko_x86_64_sha}],
                   "source": {"file": f"wine-gecko-{gecko_version}-src.tar.xz",
                              "url": f"https://dl.winehq.org/wine/wine-gecko/{gecko_version}/wine-gecko-{gecko_version}-src.tar.xz"},
                   "upstream_url": f"https://dl.winehq.org/wine/wine-gecko/{gecko_version}/",
                   "license": "MPL-2.0 and others per component (licenses/wine-gecko/NOTICE)",
                   "files": [f"share/wine/gecko/wine-gecko-{gecko_version}-x86",
                             f"share/wine/gecko/wine-gecko-{gecko_version}-x86_64",
                             "licenses/wine-gecko/NOTICE"]},
    "linuxhost": {"source": "exevery-kernel: src/linuxhost",
                  "license": "Exevery (owned; no Wine source or header)",
                  "files": ["lib/linuxhost/x86_64-windows/linuxhost.dll"],
                  "linux_side": {"built_by": "exevery-kernel: src/linuxhost/linux/build-linux.sh",
                                 "files": [f"lib/linuxhost/x86_64-linux/{f}" for f in
                                           ("libc.so", "ld-linux-x86-64.so.2", "libgcc_s.so.1",
                                            "libexevery-glibc.so", "exevery-linux-init")],
                                 "components": [
                                     {"name": "musl", "version": "1.2.5", "license": "MIT",
                                      "file": "musl-1.2.5.tar.gz", "licence_text": "licenses/musl/COPYRIGHT"},
                                     {"name": "LLVM compiler-rt builtins", "version": "21.1.8",
                                      "license": "Apache-2.0 WITH LLVM-exception",
                                      "file": "compiler-rt-21.1.8.src.tar.xz",
                                      "licence_text": "licenses/llvm-compiler-rt/LICENSE.TXT"},
                                     {"name": "LLVM libunwind", "version": "21.1.8",
                                      "license": "Apache-2.0 WITH LLVM-exception",
                                      "file": "libunwind-21.1.8.src.tar.xz",
                                      "licence_text": "licenses/llvm-libunwind/LICENSE.TXT"}]}},
    "exevery_wm": {"source": "src/exevery-wm",
                   "license": "Exevery (owned; no Wine source or header)",
                   "files": ["lib/exevery/aarch64-windows/exevery-wm.exe"],
                   "toolchain": f"llvm-mingw {llvm_mingw}"},
    "libinotify": {"name": "libinotify-kqueue", "version": inotify_version, "license": "MIT",
                   "file": f"libinotify-{inotify_version}.tar.gz", "sha256": inotify_sha,
                   "upstream_url": f"https://github.com/libinotify-kqueue/libinotify-kqueue/releases/tag/{inotify_version}",
                   "files": ["lib/libinotify.0.dylib", "licenses/libinotify/LICENSE"], "used_by": "bin/wineserver"},
    "signing": "wine.app is built from source and signed with our Developer ID (see loader); wineserver, libinotify, the rebuilt unix libraries, the Exevery render extension and the DXMT tools are ad-hoc signed",
}
if not os.environ["EXEVERY_KERNEL_INCLUDED"]:
    del build["ntoskrnl_ext"], build["kernel_drivers"], build["linuxhost"]
    build["exevery_kernel_modules"] = {
        "included": False,
        "note": "built without Exevery's kernel modules and Linux module host: fltmgr.sys is Wine's own, "
                "and drivers that need exevery_ntoskrnl.dll do not start"}
build["steamworks_bridge"] = json.loads(os.environ["EXEVERY_STEAM_BRIDGE_JSON"])
mtld3d_commit, mtld3d_rust, mtld3d_patch_dir = os.environ["EXEVERY_MTLD3D_BUILD"].split("|", 2)
build["mtld3d"]["files"].append("licenses/mtld3d/MODIFIED")
build["mtld3d"]["rebuilt"] = {
    "source": "https://github.com/athei/mtld3d", "commit": mtld3d_commit, "license": "Zlib",
    "files": list(mtld3d_paths), "rust": mtld3d_rust,
    "build": "mtld3d's `make unix-arm64 PROD=1`; its `windows-i686` and `windows-arm64x` as in "
             "scripts/build-mtld3d-windows.sh (llvm-mingw's C runtime and import libraries)",
    "patches": series_patches(Path(mtld3d_patch_dir) / "SERIES", mtld3d_patch_dir)}
if os.environ.get("EXEVERY_RESUMED_PIECES"):
    reused, rebuilt = os.environ["EXEVERY_RESUMED_PIECES"].split("|", 1)
    build["build_resume"] = {
        "reused": reused.split(), "rebuilt": rebuilt.split(),
        "note": "EXEVERY_BUILD_RESUME=1: the reused pieces were built earlier in the same build directory "
                "from exactly the inputs recorded above (sources, patch series, build steps, toolchain), "
                "checked again before packing"}
(wine / "EXEVERY_BUILD.json").write_text(json.dumps(build, indent=2) + "\n")
files = {}
for root, dirs, names in os.walk(wine):
    dirs.sort()
    for n in sorted(names):
        p = Path(root) / n
        rel = p.relative_to(wine).as_posix()
        if rel == "runtime.json" or p.is_symlink():
            continue
        st = p.stat()
        files[rel] = {"sha256": sha(p), "size": st.st_size, "executable": bool(st.st_mode & stat.S_IXUSR)}
(wine / "runtime.json").write_text(json.dumps({
    "schema_version": 2, "runtime_id": runtime_id, "revision": revision,
    "builder": "scripts/build-arm64-fex-runtime.sh",
    "apple_gptk_redistributables_included": False, "files": files}, indent=2) + "\n")
print(f"    runtime.json lists {len(files)} files")
PY
  check_no_build_paths "$stage/wine"
}

# Nothing that ships may name the home folder of whoever built it, or this
# build's own folders: in a file's bytes (as text, UTF-16, or the way clang
# writes a string into a symbol name), in a file name or in a link's target.
# Paths of an upstream project's CI (/Users/runner) are not ours and pass.
check_no_build_paths() {
  python3 -I - "$1" "${HOME:?}" "$BUILD_DIR" "$REPO_ROOT" ${KERNEL_DIR:+"$KERNEL_DIR"} <<'PY' || die "the bundle names this Mac's build folders (above)"
import os, re, sys
tree, *roots = sys.argv[1:]
roots = {r.rstrip("/") for root in roots for r in (root, os.path.realpath(root))} - {""}
forms = set()
for r in roots:
    forms |= {r.encode(), r.encode("utf-16-le"), r.replace("/", "?1").encode()}
# A folder name ends here: /Users/ann does not match /Users/anna.
found = re.compile(b"(?:" + b"|".join(re.escape(f) for f in sorted(forms, key=len, reverse=True)) + b")(?![A-Za-z0-9._-])")
bad = seen = 0
for folder, dirs, names in os.walk(tree):
    for name in sorted(dirs + names):
        path = os.path.join(folder, name)
        rel = os.path.relpath(path, tree)
        if os.path.islink(path):
            data = os.fsencode(os.readlink(path))
        elif os.path.isfile(path):
            with open(path, "rb") as f: data = f.read()
            seen += 1
        else:
            data = b""
        data += b"\0" + os.fsencode(rel)
        hits = list(found.finditer(data)) if any(f in data for f in forms) else []
        if hits:
            bad += 1
            at = hits[0].start()
            text = re.match(rb"[\x20-\x7e]*", data[at:at + 400].replace(b"\0", b"") if b"\0" in hits[0].group() else data[at:at + 200])
            print(f"    {rel}: {len(hits)} ({text.group().decode()})", file=sys.stderr)
if not seen: sys.exit(f"no files in {tree}")
if bad: sys.exit(f"    {bad} files name a build folder")
print(f"    no build folder is named in {seen} files")
PY
}

pack_and_emit() {
  echo "==> Packing $ARTIFACT_NAME"
  local tarball="$OUT_DIR/$ARTIFACT_NAME"
  rm -f "$tarball"
  (cd "$BUILD_DIR/stage" && COPYFILE_DISABLE=1 tar -cf - wine) | zstd -q -19 -T0 -o "$tarball"
  python3 -I - "$tarball" "$REVISION" "$RUNTIME_ID" "$OUT_DIR/runtime-manifest.json" "$RT_REPO/patches/SERIES" <<'PY'
import hashlib, json, os, sys
tarball, revision, runtime_id, out, series = sys.argv[1:]
h = hashlib.sha256()
with open(tarball, "rb") as f:
    for chunk in iter(lambda: f.read(1 << 20), b""):
        h.update(chunk)
manifest = {
    "schema_version": 1, "id": runtime_id, "revision": revision, "backend": "host-metal-v1",
    "experimental": True,
    "guest": {"os": "macOS Apple Silicon (Host Direct, arm64)",
              "instance_root": "~/Library/Application Support/Exevery/instances"},
    "wine": {"command": "exevery-metal-runner wine"},
    "translation": {"engine": "fex-arm64ec-wow64", "version": "athei-fex-83d5b75d4"},
    "artifacts": [{"role": "wine-runtime", "filename": os.path.basename(tarball),
                   "size_bytes": os.path.getsize(tarball), "sha256": h.hexdigest()}],
    "graphics": {"strategy": "metal", "display": "", "smoke_timeout_seconds": 60},
    "markers": ["EXEVERY_METAL_RUNTIME_READY", "EXEVERY_WINE_READY"],
    "workarounds": [line.strip().removesuffix(".patch") for line in open(series)
                    if line.strip() and not line.startswith("#")],
}
with open(out, "w") as f:
    f.write(json.dumps(manifest, indent=2) + "\n")
print(f"    {os.path.basename(tarball)} {os.path.getsize(tarball)} bytes sha256 {h.hexdigest()}")
PY
  if [ "${EXEVERY_EMIT_REPO_MANIFEST:-0}" = "1" ]; then
    # Keep the publishing host: the committed manifest's base URL, pointed at
    # this revision (served as <base>/<file>).
    python3 -I - "$RT_REPO/runtime-manifest.example.json" "$OUT_DIR/runtime-manifest.json" "$REVISION" <<'PY'
import json, sys
old_path, new_path, revision = sys.argv[1:]
try:
    old = json.load(open(old_path))
except (OSError, ValueError):
    old = {}
base = old.get("artifact_base_url", "")
new = json.load(open(new_path))
if base and old.get("revision") and base.endswith("/" + old["revision"]):
    out = {}
    for k, v in new.items():
        out[k] = v
        if k == "revision":
            out["artifact_base_url"] = base[: -len(old["revision"])] + revision
    new = out
open(new_path, "w").write(json.dumps(new, indent=2) + "\n")
PY
    cp "$OUT_DIR/runtime-manifest.json" "$RT_REPO/runtime-manifest.example.json"
    echo "    emitted $RT_REPO/runtime-manifest.example.json"
  fi
  echo "==> Done. Prepare with:"
  echo "    exevery-core runtime prepare --manifest $OUT_DIR/runtime-manifest.json --cache-dir <runtimes dir> --source-dir $OUT_DIR --json"
}

prepare_build_dir
preflight
resume_init
extract_inputs
prepare_wine_source
check_patch_coverage
build_pieces
build_x64_kernel
stage_bundle
resume_verify
pack_and_emit
