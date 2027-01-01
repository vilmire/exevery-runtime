#!/usr/bin/env python3
"""Refuse PE files that carry a broken ARM64EC variadic exit thunk.

An ARM64EC call to a variadic function whose target is x64 code goes through
`$iexit_thunk$cdecl$<ret>$varargs`. Under the x64 convention the thunk must copy
the x5 bytes of stack arguments at [x4] onto the x64 stack before it
dispatches. Homebrew LLVM 20.1.8 and 22.1.4 emit instead

    stp  x4, x5, [sp, #0x20]                   ; a90217e4
    ldr  x16, [x8, #:lo12:__os_arm64x_dispatch_call_no_redirect]
    blr  x16                                    ; d63f0200

which passes the pointer and the size as the 5th and 6th arguments, so the
called function reads wrong ones. llvm-mingw
20260908 (clang 23.1.1), and Mach9's own build, emit the copying thunk.

Run it on a canary object compiled by the PE compiler (build-arm64-fex-runtime.sh
check_pe_compiler), not on shipped DLLs. In a linked DLL the same three
instructions also form other exit thunks that are not used for a variadic
call: Mach9's own correctly built modules contain them too (543 of its aarch64
PE files), so a DLL scan cannot tell a good build from a bad one. In a canary
whose only variadic call has stack arguments, the varargs thunk is the only
exit thunk, and the pattern means the compiler is broken.

The three instructions are matched at 4-byte-aligned offsets anywhere in the
file.

usage: check-arm64ec-varargs-thunks.py FILE...
Exit 0 when no file has the pattern, 1 when any does (each hit is printed).
"""
import struct
import sys

STP_X4_X5_SP_20 = 0xA90217E4
LDR_X16_X8_MASK, LDR_X16_X8 = 0xFFC003FF, 0xF9400110  # ldr x16, [x8, #imm]
BLR_X16 = 0xD63F0200


def hits(data: bytes):
    n = len(data) // 4
    words = struct.unpack_from("<%dI" % n, data)
    for i in range(n - 2):
        if (words[i] == STP_X4_X5_SP_20
                and words[i + 1] & LDR_X16_X8_MASK == LDR_X16_X8
                and words[i + 2] == BLR_X16):
            yield i * 4


def main(paths):
    bad = 0
    for path in paths:
        with open(path, "rb") as f:
            data = f.read()
        offsets = list(hits(data))
        if offsets:
            bad += 1
            print(f"{path}: broken ARM64EC varargs exit thunk at file offset "
                  + ", ".join(f"0x{o:x}" for o in offsets))
    if bad:
        print(f"FAIL: {bad} file(s) built by a compiler that does not copy variadic "
              "stack arguments in ARM64EC exit thunks (build the PE side with llvm-mingw)")
        return 1
    print(f"OK: {len(paths)} file(s), no broken ARM64EC varargs exit thunk")
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1:]))
