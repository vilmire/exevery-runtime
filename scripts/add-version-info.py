#!/usr/bin/env python3
# Gives the Windows files of a runtime the version information that every file
# of Windows has. The layout is Windows', the contents say whose file it is.
#
#   add-version-info.py DIR...      files in DIR that have none get it
#   add-version-info.py --check DIR...   fails if one still has none
#
# The resource goes into a section of its own at the end, with the file's other
# resources, so nothing that is there moves.
#
# Copyright 2026 Exevery. SPDX-License-Identifier: LGPL-2.1-or-later
import re, struct, sys
from pathlib import Path

VERSION = (10, 0, 19045, 5796)   # what Wine's own files say (ntverp.h)
COMPANY = "Exevery"
PRODUCT = "Exevery (Wine and FEX on ARM64)"
COPYRIGHT = "Copyright of the respective authors, see the licenses folder of the Exevery runtime"
SUFFIXES = {".dll", ".exe", ".sys", ".ocx", ".cpl", ".drv", ".acm", ".ax", ".com"}
# Their versions are those of Visual C++, which installers compare
VISUAL_C = re.compile(r"(msvc[mpr]\d|vcruntime|vccorlib|vcomp|concrt|atl\d|mfc\d)")
RT_VERSION = 16
SECTION, OLD_SECTION = b".rsrc", b".rsrcold"   # some tools look for the name


def align(value, to):
    return (value + to - 1) & -to


def block(key, value=b"", length=None, text=False, children=()):
    out = bytearray(6) + key.encode("utf-16-le") + b"\0\0"
    out += bytes(-len(out) % 4) + value
    for child in children:
        out += bytes(-len(out) % 4) + child
    struct.pack_into("<HHH", out, 0, len(out), len(value) if length is None else length, text)
    return bytes(out)


def string(key, value):
    data = (value + "\0").encode("utf-16-le")
    return block(key, data, len(data) // 2, True)


def version_info(name):
    driver = name.endswith(".sys")
    kind = 3 if driver else 1 if name.endswith((".exe", ".com")) else 2
    major, minor, build, patch = VERSION
    numbers = (major << 16 | minor, build << 16 | patch)
    fixed = struct.pack("<13I", 0xFEEF04BD, 0x10000, *numbers, *numbers, 0x3F, 0, 0x40004, kind, 7 if driver else 0, 0, 0)
    text = ".".join(map(str, VERSION))
    strings = [string(k, v) for k, v in (
        ("CompanyName", COMPANY), ("FileDescription", f"{name} of Exevery"), ("FileVersion", text),
        ("InternalName", name), ("LegalCopyright", COPYRIGHT), ("OriginalFilename", name),
        ("ProductName", PRODUCT), ("ProductVersion", text))]
    return block("VS_VERSION_INFO", fixed, children=(
        block("StringFileInfo", text=True, children=(block("040904B0", text=True, children=strings),)),
        block("VarFileInfo", text=True, children=(block("Translation", struct.pack("<HH", 0x409, 0x4B0)),))))


class Image:
    def __init__(self, data):
        self.data = data
        self.pe, = struct.unpack_from("<I", data, 0x3C)
        if data[self.pe:self.pe + 4] != b"PE\0\0":
            raise ValueError("not a PE file")
        self.count, = struct.unpack_from("<H", data, self.pe + 6)
        optional_size, = struct.unpack_from("<H", data, self.pe + 20)
        self.optional = self.pe + 24
        magic, = struct.unpack_from("<H", data, self.optional)
        self.directories = self.optional + {0x10B: 96, 0x20B: 112}[magic]
        self.table = self.optional + optional_size
        self.section_align, self.file_align = struct.unpack_from("<II", data, self.optional + 32)
        self.headers, = struct.unpack_from("<I", data, self.optional + 60)

    def sections(self):
        for i in range(self.count):
            yield struct.unpack_from("<8sIIII", self.data, self.table + 40 * i)

    def offset(self, rva):
        for _, size, start, raw_size, raw in self.sections():
            if start <= rva < start + min(max(size, raw_size), raw_size):
                return raw + rva - start
        raise ValueError(f"address {rva:#x} is not in the file")

    def resources(self):
        """{type: {name: {language: (data, codepage)}}}"""
        root, _ = struct.unpack_from("<II", self.data, self.directories + 16)
        if not root:
            return {}
        base = self.offset(root)

        def key(value):
            if not value & 0x80000000:
                return value
            at = base + (value & 0x7FFFFFFF)
            length, = struct.unpack_from("<H", self.data, at)
            return self.data[at + 2:at + 2 + 2 * length].decode("utf-16-le")

        def read(at, level):
            named, ids = struct.unpack_from("<HH", self.data, base + at + 12)
            out = {}
            for i in range(named + ids):
                name, child = struct.unpack_from("<II", self.data, base + at + 16 + 8 * i)
                if child & 0x80000000:
                    if level == 2:
                        raise ValueError("a resource tree that is too deep")
                    out[key(name)] = read(child & 0x7FFFFFFF, level + 1)
                else:
                    rva, size, codepage, _ = struct.unpack_from("<IIII", self.data, base + child)
                    start = self.offset(rva)
                    out[key(name)] = (self.data[start:start + size], codepage)
            return out

        return read(0, 0)


def build_resources(tree, rva):
    """the section for a tree that starts at rva"""
    def order(name):
        return (isinstance(name, int), name)

    directories, strings, leaves = [], {}, []

    def collect(node):
        directories.append(node)
        for name in sorted(node, key=order):
            if isinstance(name, str):
                strings.setdefault(name, None)

    level = [tree]
    while level:   # breadth first, as the format's tools do
        following = []
        for node in level:
            collect(node)
            for name in sorted(node, key=order):
                (following if isinstance(node[name], dict) else leaves).append(node[name])
        level = following

    where, at = {}, 0
    for node in directories:
        where[id(node)] = at
        at += 16 + 8 * len(node)
    entries = at
    at += 16 * len(leaves)
    for name in strings:
        strings[name] = at
        at += 2 + 2 * len(name.encode("utf-16-le")) // 2
    out = bytearray(align(at, 8))
    leaf = 0
    for node in directories:
        at = where[id(node)]
        named = sum(isinstance(name, str) for name in node)
        struct.pack_into("<IIHHHH", out, at, 0, 0, 0, 0, named, len(node) - named)
        for i, name in enumerate(sorted(node, key=order)):
            child = node[name]
            if isinstance(child, dict):
                target = where[id(child)] | 0x80000000
            else:
                target = entries + 16 * leaf
                data, codepage = child
                struct.pack_into("<IIII", out, target, rva + len(out), len(data), codepage, 0)
                out += data
                out += bytes(-len(out) % 8)
                leaf += 1
            struct.pack_into("<II", out, at + 16 + 8 * i,
                             strings[name] | 0x80000000 if isinstance(name, str) else name, target)
    for name, at in strings.items():
        data = name.encode("utf-16-le")
        struct.pack_into("<H", out, at, len(data) // 2)
        out[at + 2:at + 2 + len(data)] = data
    return bytes(out)


def grow_headers(image):
    """makes room for a section header: everything behind the headers moves in the file, not in memory"""
    step, out = image.file_align, bytearray(image.data)
    if image.headers + step > min(start for _, _, start, _, _ in image.sections()):
        raise ValueError("no room for a section header")
    struct.pack_into("<I", out, image.optional + 60, image.headers + step)
    for i, (_, _, _, size, raw) in enumerate(image.sections()):
        if size:
            struct.pack_into("<I", out, image.table + 40 * i + 20, raw + step)
    symbols, = struct.unpack_from("<I", out, image.pe + 12)
    if symbols:
        struct.pack_into("<I", out, image.pe + 12, symbols + step)
    debug, size = struct.unpack_from("<II", out, image.directories + 48)
    for at in range(image.offset(debug), image.offset(debug) + size, 28) if debug else ():
        raw, = struct.unpack_from("<I", out, at + 24)
        if raw:
            struct.pack_into("<I", out, at + 24, raw + step)
    return bytes(out[:image.headers]) + bytes(step) + bytes(out[image.headers:])


def add(data, name):
    image = Image(data)
    tree = image.resources()
    if RT_VERSION in tree:
        return None
    if struct.unpack_from("<I", data, image.directories + 32)[0]:
        raise ValueError("signed: a change would break the signature")
    header = image.table + 40 * image.count
    first = min(raw for _, _, _, size, raw in image.sections() if size)
    if header + 40 > min(image.headers, first):
        data = grow_headers(image)
        image = Image(data)
    if any(data[header:header + 40]):
        raise ValueError("something stands behind the section headers")
    rva = align(max(start + max(size, raw) for _, size, start, raw, _ in image.sections()), image.section_align)
    tree[RT_VERSION] = {1: {0x409: (version_info(name), 0)}}
    section = build_resources(tree, rva)

    out = bytearray(data)
    out += bytes(-len(out) % image.file_align)
    raw = len(out)
    out += section + bytes(-len(section) % image.file_align)
    for i, (section_name, *_) in enumerate(image.sections()):
        if section_name.rstrip(b"\0") == SECTION:
            struct.pack_into("<8s", out, image.table + 40 * i, OLD_SECTION)
    struct.pack_into("<8sIIIIIIHHI", out, header, SECTION, len(section), rva, len(out) - raw, raw, 0, 0, 0, 0, 0x40000040)
    struct.pack_into("<H", out, image.pe + 6, image.count + 1)
    struct.pack_into("<I", out, image.optional + 56, align(rva + len(section), image.section_align))   # SizeOfImage
    initialized, = struct.unpack_from("<I", out, image.optional + 8)
    struct.pack_into("<I", out, image.optional + 8, initialized + len(out) - raw)
    struct.pack_into("<II", out, image.directories + 16, rva, len(section))
    if struct.unpack_from("<I", out, image.optional + 64)[0]:
        struct.pack_into("<I", out, image.optional + 64, checksum(out, image.optional + 64))
    check = Image(bytes(out)).resources()
    if check != tree:
        raise ValueError("the resources do not read back")
    return bytes(out)


def checksum(data, at):
    data = bytes(data[:at]) + bytes(4) + bytes(data[at + 4:]) + bytes(len(data) % 2)
    total = sum(struct.unpack(f"<{len(data) // 2}H", data))
    while total >> 16:
        total = (total & 0xFFFF) + (total >> 16)
    return total + len(data)


def main():
    arguments = sys.argv[1:]
    only_check = arguments[:1] == ["--check"]
    done = missing = 0
    for directory in arguments[only_check:]:
        for path in sorted(Path(directory).iterdir()):
            name = path.name.lower()
            if path.suffix.lower() not in SUFFIXES or path.is_symlink() or VISUAL_C.match(name):
                continue
            data = path.read_bytes()
            if data[:2] != b"MZ":
                continue
            try:
                out = add(data, name)
            except (ValueError, KeyError, struct.error) as error:
                sys.exit(f"add-version-info.py: {path}: {error}")
            if out is None:
                continue
            missing += 1
            if only_check:
                print(f"no version information: {path}", file=sys.stderr)
                continue
            path.write_bytes(out)
            done += 1
    if only_check and missing:
        sys.exit(1)
    if not only_check:
        print(f"version information added to {done} files")


if __name__ == "__main__":
    main()
