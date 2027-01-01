# Exevery runtime

The engine that runs Windows programs on Apple Silicon Macs in
[Exevery](https://exevery.app): ARM64-native Wine with FEX for x86 code, and
Direct3D drawn straight to Metal. This repository holds our changes to the
projects it is made of, our own graphics and helper sources, and the scripts
that build it. Its runtime id is `exevery-macos-arm64-fex-wine-v1`.

It starts from the engine bundle of [athei/mach9](https://github.com/athei/mach9)
and rebuilds from source what we change:

| Folder | Contents |
|---|---|
| `patches/wine`, `patches/SERIES` | changes to [athei/wine](https://github.com/athei/wine) |
| `patches/dxmt`, `patches/DXMT_SERIES` | changes to [athei/dxmt](https://github.com/athei/dxmt) (Direct3D 10, 11 and 12 on Metal) |
| `patches/fex`, `patches/FEX_SERIES` | changes to [athei/FEX](https://github.com/athei/FEX) (x86 and x64 code) |
| `patches/mesa`, `patches/MESA_SERIES` | changes to [athei/mesa](https://github.com/athei/mesa) (KosmicKrisp, Vulkan on Metal) |
| `patches/mtld3d` | changes to [athei/mtld3d](https://github.com/athei/mtld3d) (Direct3D 8 and 9 on Metal) |
| `patches/proton` | changes to Proton's Steamworks bridge |
| `src/render`, `src/present` | frame generation, overlay, and the present interface renderers share |
| `src/d3d12-upscalers` | FSR and XeSS entry points answered with MetalFX |
| `src/d3d12-unsupported` | `d3d12.dll` for 32-bit programs, which have no Direct3D 12 |
| `src/dxmt-pipeline`, `src/dxbc-codec` | shader preparation tools and shader container code |
| `src/exevery-wm` | the helper that lists and drives a program's windows |
| `loader/` | `Info.plist` and entitlements of the Wine loader |
| `licenses/`, `THIRD_PARTY_NOTICES.md` | licences and credits |
| `scripts/` | the build |

A series file lists its patches in the order they are applied; the commits they
apply to are pinned in the build scripts.

## Building

`scripts/build-arm64-fex-runtime.sh` builds the revision named in `REVISION`. It
downloads nothing: its header lists every input, with its version, and each one
is checked before anything is built. In short, it needs

- an Apple Silicon Mac with the Command Line Tools, and Xcode's Metal toolchain;
- Homebrew's `llvm@20`, `lld@20`, `llvm`, `spirv-llvm-translator`, `spirv-tools`,
  `bison`, `mingw-w64`, `meson`, `ninja`, `cmake`, `freetype`, `sdl2`, `zstd`;
- llvm-mingw, a Rust toolchain with the Windows targets, and the LLVM that
  `scripts/build-dxmt-llvm-darwin-arm64.sh` builds;
- the source archives and checkouts of the projects above;
- a Developer ID certificate, a provisioning profile for the loader and a
  `notarytool` keychain profile (`xcrun notarytool store-credentials`). The loader maps memory below 4 GB and runs 4 KB pages, which macOS allows only a
  signed and notarized program with that profile.

```sh
export EXEVERY_MACH9_TARBALL=... EXEVERY_ATHEI_WINE_TARBALL=...   # see the header
scripts/build-arm64-fex-runtime.sh
```

The archive and its manifest are left in `out` under the build folder
(`~/Library/Caches/exevery-runtime-build`, or `EXEVERY_ARM64_BUILD_DIR`).
`EXEVERY_BUILD_RESUME=1` reuses the pieces whose inputs have not changed.

### Kernel modules

Exevery's releases also contain kernel modules of our own
(`exevery_ntoskrnl.dll`, a replacement for `fltmgr.sys`, drivers for keyboard,
mouse and network filters, and a host for Linux libraries). They are not open
source and not needed: without them the build uses Wine's `fltmgr.sys`, and
drivers that need what only our modules have do not start.
`EXEVERY_KERNEL_DIR` names their checkout for those who have it. The runtime's
`EXEVERY_BUILD.json` records which of the two it is.

## Source of released runtimes

`scripts/build-runtime-source-bundle.py` makes the `source-<revision>.tar.gz`
published beside each released runtime: the upstream sources, the patches and
the build scripts of its LGPL and GPL components.

## Licences

Exevery's own work here, the build scripts and the folders of `src/` not named
below, is under the [LGPL 2.1](LICENSE) or, at your option, any later version.

Each patch is under the licence of the project it changes: LGPL-2.1-or-later for
Wine and DXMT, MIT for FEX and Mesa,
Zlib for mtld3d. Parts of these patches were written with AI assistance. DXMT
and mtld3d do not accept such changes, so they are not offered upstream.
`src/dxmt-pipeline` is under the Apache License 2.0. The AMD and Intel parts of
`src/d3d12-upscalers` are under the MIT License (`SDK-NOTICES.txt` there). See
`THIRD_PARTY_NOTICES.md`.
