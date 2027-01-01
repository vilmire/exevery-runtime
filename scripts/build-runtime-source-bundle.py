#!/usr/bin/env python3
"""Build the LGPL/GPL source bundle for one published runtime revision.

    source-<revision>.tar.gz
      SOURCE-OFFER.md        what is offered, under which license, from where
      build-record.json      the record the runtime itself ships (copied as is)
      exevery/                patches, loader inputs and build scripts,
                             taken from the commit the revision was built at
      upstream/              the upstream source archives the build started
                             from, each checked against its pinned sha256
      dxmt-<commit>.tar.gz   DXMT at the pinned commit, submodules included

It is published next to the revision's artifacts
(<artifact_base_url>/source-<revision>.tar.gz), which is where the binaries
are downloaded from — LGPL-2.1 section 4's "equivalent access from the same
place". The app's download page links it.

Every patch the runtime's own record names is checked by sha256 against the
copy in exevery/, so the bundle cannot quietly drift from what shipped. Nothing
here downloads: missing upstream archives are reported and the bundle is not
written.

usage:
  build-runtime-source-bundle.py --runtime-root <installed runtime dir or
      dir holding the built archive> --commit <sha> --upstream-dir <dir>
      [--upstream-dir <dir> ...] --dxmt-repo <git dir> --out <dir>
      [--candidate]

--candidate builds the same bundle for a revision that is not published yet, to
find out early that its sources are complete. The file is then called
source-<revision>.candidate.tar.gz and is not the one to publish.

Exevery's kernel modules are not in this repository. When EXEVERY_KERNEL_DIR
names a checkout of them, nothing of it may be in the bundle either.
"""
import argparse
import gzip
import hashlib
import io
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
ARM64 = "exevery-macos-arm64-fex-wine-v1"
ARTIFACT_NAME = "wine-macos-arm64-fex.tar.zst"
PATCHES = "patches"
# GnuTLS and its dependencies, as the pinned Mach9 bundle ships them
# (licenses/gnutls/SHA256SUMS); recognised by the bundle's own sha256.
TLS_NOTICES = ("NOTICE.md", "SHA256SUMS", "LGPL-2.1.txt", "LGPL-3.0.txt", "GPL-3.0.txt",
               "Unicode.txt", "p11-kit.txt")
TLS_BASE_SHA256 = "3b81aac9b93d5652872673b400769ec525f3bc2f1f7e2ec82c9f851d0a0db05d"
TLS_INPUTS = (
    ("gettext-1.0.tar.gz", "85d99b79c981a404874c02e0342176cf75c7698e2b51fe41031cf6526d974f1a"),
    ("gmp-6.3.0.tar.xz", "a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898"),
    ("gnutls-3.8.13.tar.xz", "ffed8ec1bf09c2426d4f14aae377de4753b53e537d685e604e99a8b16ca9c97e"),
    ("gnutls.diff", "c0bfc0164ff131c9d2e1c4d0367430f8b767b64c9c21e0f408bd634d21fb0302"),
    ("libidn2-2.3.8.tar.gz", "f557911bf6171621e1f72ff35f5b1825bb35b52ed45325dcdee931e5d3c0787a"),
    ("libtasn1-4.21.0.tar.gz", "1d8a444a223cc5464240777346e125de51d8e6abf0b8bac742ac84609167dc87"),
    ("libunistring-1.5.tar.gz", "5b0ecd46cbf225375f20ab4056197e66a7ac590e2684c069af407ae3383c9d81"),
    ("nettle-4.0.tar.gz", "3addbc00da01846b232fb3bc453538ea5468da43033f21bb345cb1e9073f5094"),
    ("p11-kit-0.26.6.tar.xz", "5fda95dc89964af32dbd8e01b139c166717cf96c4fee3d601bcd60bdb23d23c6"),
)
# The Mach9 media build uses the monorepo. The extra plugins use release tarballs.
MEDIA_SCRIPT = "scripts/build-gstreamer-plugins.sh"
MEDIA_INPUTS = (
    ("gstreamer-1b2a95a1b72787cda146b46df9605b168e5b683b.tar.gz",
     "c1560e9d881a0166ad8794abec3e3c0060add38bb037c7e3056cc270cc9f4e7b",
     "LGPL-2.1-or-later", "GStreamer 1.28.8, including core, base, good, bad, ugly, gst-libav and wrap patches"),
    ("ffmpeg-cde7209117ec2be9da087b9e5f96d48450fdecd2.tar.gz",
     "74f4a0c93d57480a43a007cf81eff8bb7540a90b1bbd3e046ea4f09ae46d2b65",
     "LGPL-2.1-or-later", "FFmpeg, GStreamer Meson port (meson-7.1.1)"),
    ("glib-2.86.3.tar.xz",
     "b3211d8d34b9df5dca05787ef0ad5d7ca75dec998b970e1aab0001d229977c65",
     "LGPL-2.1-or-later", "GLib, GObject, GModule and GIO"),
    ("proxy-libintl-0.5.tar.gz",
     "f7a1cbd7579baaf575c66f9d99fb6295e9b0684a28b095967cfda17857595303",
     "LGPL-2.0-or-later", "Static internationalization fallback"),
    ("libffi-meson-3.2.9999.5.tar.bz2",
     "b4d403932a8860589e571300e807e40bb4f7d9d2630c8ec19c29fb9e7b0fd227",
     "MIT", "libffi Meson port"),
    ("pcre2-10.47.tar.bz2",
     "47fe8c99461250d42f89e6e8fdaeba9da057855d06eb7fc08d9ca03fd08d7bc7",
     "BSD-3-Clause and others", "PCRE2"),
    ("pcre2_10.47-3_patch.zip",
     "42df135f63e216141ffcc30e3e7c8ae6bdea21f7638828cbab5f7ad484fa9044",
     "see archive", "PCRE2 Meson build files"),
    ("zlib-1.3.1.tar.gz",
     "9a93b2b7dfdac77ceba5a558a580e74667dd6fede4585b91eefb60f03b72df23",
     "Zlib", "zlib wrap source"),
    ("zlib_1.3.1-3_patch.zip",
     "fe43804f04c4dedc11fe6b5e1790666989cf9983f4e20ae0fad3fe88a428abad",
     "see archive", "zlib Meson build files"),
    ("mach9-v0.4.0-gstreamer.tar.gz",
     "17f8401343f3a8249145deb89dda52ef40260c534bb83cce0035357d12e9cd8d",
     "Zlib", "Mach9 v0.4.0 media build script, profile, pins and license"),
    ("gstreamer-1.28.8.tar.xz",
     "baa8e86985ad6417cc0ad6e7b79ff2884c6779c8b1c7a6240e7121822c86e524",
     "LGPL-2.1-or-later", "GStreamer release for building the Ogg and Vorbis plugins"),
    ("gst-plugins-base-1.28.8.tar.xz",
     "ade70e3381fcbb024f1f20aa9ede9b5654aeed39d5bd70b1a98f53015e501117",
     "LGPL-2.1-or-later", "Ogg and Vorbis plugin sources"),
    ("libogg-1.3.6.tar.xz",
     "5c8253428e181840cd20d41f3ca16557a9cc04bad4a3d04cce84808677fa1061",
     "BSD-3-Clause", "libogg"),
    ("libvorbis-1.3.7.tar.xz",
     "b33cc4934322bcbf6efcbacf49e3ca01aadbea4114ec9589d1b1e9d20f72954b",
     "BSD-3-Clause", "libvorbis"),
)
MEDIA_NOTE = """## Media sources and build inputs

The GStreamer and FFmpeg archive names identify Git commits at
<https://github.com/GStreamer/gstreamer> and
<https://gitlab.freedesktop.org/gstreamer/meson-ports/ffmpeg>.
The Mach9 files come from <https://github.com/athei/mach9> at
`cc71942acedec93aa48c98fcdba73ddf0f383399`. See its
`bin/build-gstreamer.sh` for the plugin list and FFmpeg configuration.
The build disables GPL, version 3 and nonfree FFmpeg features.

Use the GStreamer tree as the Meson source directory with FFmpeg in
`subprojects/FFmpeg`. Put the remaining wrap archives and patch ZIPs in
`subprojects/packagecache`. The monorepo's `subprojects/glib.wrap`
applies 4987, 4996, 4992 and 4997 from `subprojects/packagefiles/glib`,
in that order. Keep the PCRE2 Apple patch in its packagefiles directory.
The Meson build uses static proxy-libintl. The released GStreamer and
gst-plugins-base tarballs, libogg and libvorbis are separate inputs to
`exevery/scripts/build-gstreamer-plugins.sh`.

See COPYING in the GStreamer subprojects, GLib and proxy-libintl,
FFmpeg's LICENSE.md and COPYING.LGPLv2.1, and the license files in each
dependency. These sources supplement the notices in the original build tree.
"""

# The shader preparation tools.
PIPELINE = "src/dxmt-pipeline"
PIPELINE_INPUTS = ("pipeline_prepare.m", "pipeline_warm.m", "LICENSE", "NOTICE")
SDK_NOTICES = "src/d3d12-upscalers/SDK-NOTICES.txt"
SERIES = (
    ("rebuilt", f"{PATCHES}/SERIES", "wine"),
    ("rebuilt_dxmt", f"{PATCHES}/DXMT_SERIES", "dxmt"),
)

# Repository paths that make up "the scripts used to control compilation and
# installation". Our changes to FEX-Emu and Mesa are not here: both are MIT,
# which asks for the notice (THIRD_PARTY_NOTICES.md) and not for source.
REPO_PATHS = [
    "loader/Info.plist",
    "loader/wine.entitlements",
    "runtime-manifest.example.json",
    "REVISION",
    "PUBLISHED_REVISIONS",
    f"{PATCHES}/DXMT_OPTIONS",
    f"{PATCHES}/proton",
    *(f"licenses/gnutls/{name}" for name in TLS_NOTICES),
    "scripts/build-arm64-fex-runtime.sh",
    MEDIA_SCRIPT,
    "scripts/build-dxmt-llvm-darwin-arm64.sh",
    "scripts/check-arm64ec-varargs-thunks.py",
    "THIRD_PARTY_NOTICES.md",
]
BUILD_SCRIPT = "scripts/build-arm64-fex-runtime.sh"


def die(msg: str) -> None:
    sys.exit(f"build-runtime-source-bundle: {msg}")


def sha256(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def git(*args: str, cwd: pathlib.Path = REPO) -> bytes:
    return subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True).stdout


def untar(archive: pathlib.Path, mode: str, *args: str) -> bytes:
    """tar's output for a .tar.zst; both zstd and tar have to succeed."""
    with subprocess.Popen(["zstd", "-dc", "--", str(archive.absolute())], stdout=subprocess.PIPE) as zstd:
        tar = subprocess.run(["tar", mode, "-f", "-", *args], stdin=zstd.stdout, stdout=subprocess.PIPE)
        # What follows the archive's end, so that zstd reads its whole input.
        while zstd.stdout.read(1 << 20):
            pass
    if zstd.returncode or tar.returncode:
        die(f"cannot read {archive} (zstd exit {zstd.returncode}, tar exit {tar.returncode})")
    return tar.stdout


def read_record(root: pathlib.Path) -> tuple[str, str, dict]:
    """The runtime's own record, EXEVERY_BUILD.json, from an installed dir or
    the built archive."""
    name = "wine/EXEVERY_BUILD.json"
    if (root / name).is_file():
        data = (root / name).read_bytes()
    else:
        archives = sorted(p.name for p in root.glob("wine-*.tar.zst"))
        if archives != [ARTIFACT_NAME] or not (root / ARTIFACT_NAME).is_file():
            die(f"no record in {root} and not exactly one {ARTIFACT_NAME} to read it from")
        archive = root / ARTIFACT_NAME
        if untar(archive, "-t").decode().splitlines().count(name) != 1:
            die(f"{archive} does not carry one build record")
        data = untar(archive, "-x", "-O", name)
    rec = json.loads(data)
    return rec["runtime_id"], rec["revision"], rec


def find_upstream(dirs: list[pathlib.Path], name: str, want: str | None) -> pathlib.Path:
    for d in dirs:
        p = d / name
        if p.is_file():
            if want and sha256(p) != want:
                die(f"{p} has sha256 {sha256(p)}, the build pinned {want}")
            return p
    die(f"upstream archive {name} not found in {', '.join(map(str, dirs))}")


def upstream_list(rec: dict) -> list[tuple[str, str | None, str, str]]:
    """(filename, pinned sha256, license, what) for each copyleft upstream archive."""
    r = rec["rebuilt"]
    out = [(f"wine-{r['commit'][:11]}.tar.gz", r["source_tarball_sha256"], r["license"],
            f"athei/wine {r['commit']} (base of every Wine binary in this runtime)")]
    # The runtime ships Wine Mono's binary build; offer its source release.
    m = rec.get("wine_mono")
    if m:
        out.append((m["source"]["file"], m["source"]["sha256"], m["license"],
                    f"Wine Mono {m['version']} (.NET runtime for Wine)"))
    return out


def in_commit(commit: str, path: str) -> bool:
    return subprocess.run(["git", "cat-file", "-e", f"{commit}:{path}"], cwd=REPO,
                          stderr=subprocess.DEVNULL).returncode == 0


def arm64_patch_paths(commit: str, rec: dict) -> list[tuple[str, dict]]:
    """Read the exact Wine and DXMT inputs in their build order."""
    out = []
    for component, series, kind in SERIES:
        names = [
            line.strip() for line in git("show", f"{commit}:{series}").decode().splitlines()
            if line.strip() and not line.strip().startswith("#")
        ]
        patches = rec[component]["patches"]
        if names != [p["name"] for p in patches]:
            die(f"{series} at {commit[:10]} disagrees with the ordered {component} patch record")
        for p in patches:
            name = p["name"]
            if pathlib.PurePosixPath(name).name != name or not name.endswith(".patch"):
                die(f"invalid patch name {name!r} in {series}")
            out.append((f"{PATCHES}/{kind}/{name}", p))
    return out


def public_component_path(path: str) -> bool:
    return path == SDK_NOTICES or path in [f"{PIPELINE}/{name}" for name in PIPELINE_INPUTS]


def private_files(commit: str):
    """(path, content) of every source the offer does not cover: Exevery's own
    modules here, and the kernel modules when their checkout is at hand."""
    for entry in git("ls-tree", "-rz", commit, "--", "src").split(b"\0"):
        if not entry:
            continue
        meta, raw_path = entry.split(b"\t", 1)
        _, kind, oid = meta.split()
        path = os.fsdecode(raw_path)
        if kind == b"blob" and not public_component_path(path):
            yield path, git("cat-file", "blob", oid.decode())
    kernel = os.environ.get("EXEVERY_KERNEL_DIR")
    if kernel:
        src = pathlib.Path(kernel) / "src"
        if not (src / "ntoskrnl-ext").is_dir():
            die(f"EXEVERY_KERNEL_DIR={kernel} has no src/ntoskrnl-ext")
        for p in sorted(src.rglob("*")):
            if p.is_file():
                yield p.relative_to(kernel).as_posix(), p.read_bytes()


def check_arm64_archive(archive: tarfile.TarFile, commit: str) -> None:
    """Check committed archive contents before exposing the corresponding source."""
    private_hashes = set()
    exports = {}
    for path, body in private_files(commit):
        if body:
            private_hashes.add(hashlib.sha256(body).digest())
        if path in ("src/ntoskrnl-ext/exports.txt", "src/ntoskrnl-ext/exports-arm64.txt"):
            for row in body.decode().splitlines():
                fields = row.partition("#")[0].split()
                if fields:
                    exports[fields[0]] = fields[1]

    functions = "|".join(re.escape(name) for name, conv in exports.items() if conv != "data")
    data = "|".join(re.escape(name) for name, conv in exports.items() if conv == "data")
    definition = re.compile(r"^[A-Za-z_][\w \t*]*[\s*](?:" + functions + r")\s*\((?!.*;\s*$)") if functions else None
    variable = re.compile(r"^(?!extern\b)[A-Za-z_][\w \t*]*[\s*](?:" + data + r")\s*(\[[^\]]*\])?\s*[=;]") if data else None

    for member in archive:
        if member.isdir():
            continue
        path = member.name.removeprefix("exevery/")
        if not member.isfile():
            die(f"non-regular member in the ARM64 source bundle: {path}")
        if path.startswith("src/") and not public_component_path(path):
            die(f"internal component selected for the ARM64 source bundle: {path}")
        with archive.extractfile(member) as stream:
            body = stream.read()
        if hashlib.sha256(body).digest() in private_hashes:
            die(f"copy of an internal component selected for the ARM64 source bundle: {path}")
        if not path.startswith("patches/wine/"):
            continue
        target = ""
        for line in body.decode(errors="replace").splitlines():
            if line.startswith("+++ "):
                target = line[4:].split("\t")[0]
            elif line.startswith("+") and "/ntoskrnl.exe/" in target and target.endswith(".c") and "/tests/" not in target:
                if (definition and definition.match(line[1:])) or (variable and variable.match(line[1:])):
                    die(f"internal kernel export implemented in a Wine patch: {path}")


def archive_build_tree(commit: str, rec: dict, root: pathlib.Path) -> int:
    paths = [p for p in [*REPO_PATHS, SDK_NOTICES] if in_commit(commit, p)]
    if BUILD_SCRIPT not in paths:
        die(f"missing {BUILD_SCRIPT} at {commit[:10]}")

    if "licenses/gnutls/NOTICE.md" in paths:
        for name in TLS_NOTICES:
            if f"licenses/gnutls/{name}" not in paths:
                die(f"missing GnuTLS notice {name}")

    # The tools the record says were built, never a path a record made up.
    if rec["rebuilt_dxmt"].get("tools", {}).get("source") != PIPELINE:
        die("unknown DXMT tool source directory")
    build = git("show", f"{commit}:{BUILD_SCRIPT}")
    if MEDIA_SCRIPT.encode() in build and MEDIA_SCRIPT not in paths:
        die(f"missing {MEDIA_SCRIPT} at {commit[:10]}")
    if b'DXMT_TOOLS_SRC="$RT_REPO/src/dxmt-pipeline"' not in build:
        die("DXMT tool source is inconsistent with the ARM64 build script")
    paths += [f"{PIPELINE}/{name}" for name in PIPELINE_INPUTS]
    inputs = arm64_patch_paths(commit, rec)
    paths += [series for _, series, _ in SERIES]
    paths += [path for path, _ in inputs]
    tar = git("archive", "--format=tar", "--prefix=exevery/", commit, *paths)
    with tarfile.open(fileobj=io.BytesIO(tar)) as t:
        members = t.getmembers()
        check_arm64_archive(t, commit)
        t.extractall(root, members=members, filter="data")

    for path, p in inputs:
        c = root / "exevery" / path
        if not c.is_file() or sha256(c) != p["sha256"]:
            die(f"patch {p['name']} (sha256 {p['sha256']}) is not in the bundle at {commit[:10]}; "
                "wrong --commit for this revision?")
    return len(inputs)


def archive_dxmt(repo: pathlib.Path, commit: str, dest: pathlib.Path) -> None:
    git("cat-file", "-e", f"{commit}^{{commit}}", cwd=repo)
    prefix = f"dxmt-{commit[:10]}/"
    with tempfile.TemporaryDirectory() as tmp:
        tmpd = pathlib.Path(tmp)
        main = tmpd / "main.tar"
        main.write_bytes(git("archive", "--format=tar", f"--prefix={prefix}", commit, cwd=repo))
        parts = [main]
        # Submodules at the commits the superproject pins (gitlinks).
        tree = git("ls-tree", "-r", commit, cwd=repo).decode().splitlines()
        for line in tree:
            meta, path = line.split("\t", 1)
            mode, typ, sha = meta.split()
            if typ != "commit":
                continue
            subrepo = repo / ".git" / "modules" / path
            if not subrepo.exists():
                subrepo = repo / path
            try:
                data = git("archive", "--format=tar", f"--prefix={prefix}{path}/", sha, cwd=subrepo)
            except subprocess.CalledProcessError:
                die(f"DXMT submodule {path}@{sha} is not available in {repo}; fetch it (git submodule update --init)")
            p = tmpd / f"sub{len(parts)}.tar"
            p.write_bytes(data)
            parts.append(p)
        with dest.open("xb") as raw, gzip.GzipFile("", "wb", 6, raw, mtime=0) as compressed, \
                tarfile.open(fileobj=compressed, mode="w") as out:
            for p in parts:
                with tarfile.open(p) as t:
                    for m in t.getmembers():
                        if m.type == tarfile.XGLTYPE or m.name == "pax_global_header":
                            continue
                        out.addfile(m, t.extractfile(m) if m.isfile() else None)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--runtime-root", required=True, type=pathlib.Path)
    ap.add_argument("--commit", required=True)
    ap.add_argument("--upstream-dir", action="append", type=pathlib.Path, required=True)
    ap.add_argument("--dxmt-repo", required=True, type=pathlib.Path)
    ap.add_argument("--out", required=True, type=pathlib.Path)
    ap.add_argument("--candidate", action="store_true",
                    help="a trial bundle for a revision that is not published yet")
    a = ap.parse_args()

    runtime_id, revision, rec = read_record(a.runtime_root)
    if runtime_id != ARM64:
        die(f"unknown runtime {runtime_id}")
    commit = git("rev-parse", f"{a.commit}^{{commit}}").decode().strip()
    published = (REPO / "PUBLISHED_REVISIONS").read_text().split()
    if a.candidate and revision in published:
        die(f"{revision} is published; build its bundle without --candidate")
    if not a.candidate and revision not in published:
        die(f"{revision} is not in PUBLISHED_REVISIONS; source bundles are for published revisions")

    name = f"source-{revision}"
    a.out.mkdir(parents=True, exist_ok=True)
    stage = pathlib.Path(tempfile.mkdtemp(prefix=f"{name}.", dir=a.out))
    root = stage / name
    (root / "upstream").mkdir(parents=True)

    checked = archive_build_tree(commit, rec, root)

    lines = []
    inputs = upstream_list(rec)
    tls = rec.get("base", {}).get("sha256") == TLS_BASE_SHA256
    if tls:
        inputs += [(fname, sha, "see `exevery/licenses/gnutls/NOTICE.md`", "GnuTLS and the libraries it links")
                   for fname, sha in TLS_INPUTS]
    elif (root / "exevery/licenses/gnutls/NOTICE.md").exists():
        die("the runtime's base bundle is not the one the GnuTLS source pins describe")
    media = (root / "exevery" / MEDIA_SCRIPT).is_file()
    if media and not tls:
        die("unknown base for the media source pins")
    if media:
        inputs.extend(MEDIA_INPUTS)
    for fname, sha, lic, what in inputs:
        src = find_upstream(a.upstream_dir, fname, sha)
        shutil.copy2(src, root / "upstream" / fname)
        lines.append(f"| `upstream/{fname}` | {what} | {lic} | `{sha256(src)}` |")

    dxmt_commit = rec["rebuilt_dxmt"]["commit"]
    dxmt_name = f"dxmt-{dxmt_commit[:10]}.tar.gz"
    archive_dxmt(a.dxmt_repo, dxmt_commit, root / dxmt_name)
    lines.append(f"| `{dxmt_name}` | DXMT at `{dxmt_commit}`, submodules included | LGPL-2.1-or-later AND MIT | `{sha256(root / dxmt_name)}` |")

    tls_note = ("- `upstream/gnutls.diff` is applied to GnuTLS with `patch -p1` before it is configured.\n"
                if tls else "")
    (root / "build-record.json").write_text(json.dumps(rec, indent=2) + "\n")
    (root / "SOURCE-OFFER.md").write_text(f"""# Corresponding source for runtime `{revision}`

Runtime `{runtime_id}`, revision `{revision}`, distributed by Exevery.

This archive is the complete corresponding source for the LGPL and GPL
components of that runtime: the upstream sources it was built from, every
patch applied to them, and the scripts used to build and install it. It is
available alongside the runtime binaries.

- `exevery/` contains the patch series and build inputs from Exevery's build
  tree at commit `{commit}`, including `{BUILD_SCRIPT}`. The patches are applied
  in the order their `SERIES` files list.
- `build-record.json` is the record the runtime ships. The {checked} Wine and
  DXMT patch entries were checked against `exevery/` by sha256.
- `upstream/` and `{dxmt_name}` are the upstream sources, identified by the
  SHA-256 digests below. Git snapshots use the pinned commits.
{tls_note}
| File | Source | License | sha256 |
|---|---|---|---|
{chr(10).join(lines)}

{MEDIA_NOTE if media else ""}
Components under permissive licenses (FEX-Emu MIT, mtld3d Zlib,
FreeType FTL, SDL2 Zlib, Mesa MIT) are credited in
`exevery/THIRD_PARTY_NOTICES.md`; their upstream sources are public at the
addresses listed in `build-record.json`. The separate build steps for FEX-Emu and
Mesa require additional patches outside this source offer.

Questions: support@exevery.app
""")

    final = a.out / f"{name}{'.candidate' if a.candidate else ''}.tar.gz"
    if final.exists():
        die(f"{final} exists; bundles are immutable per revision")
    def anonymous(member: tarfile.TarInfo) -> tarfile.TarInfo:
        member.uid = member.gid = 0
        member.uname = member.gname = ""
        # A verified candidate and its release must hash identically.
        member.mtime = 0
        member.mode = 0o755 if member.mode & 0o111 else 0o644
        return member

    with final.open("xb") as raw, gzip.GzipFile("", "wb", 6, raw, mtime=0) as compressed, \
            tarfile.open(fileobj=compressed, mode="w") as t:
        t.add(root, arcname=name, filter=anonymous)
    shutil.rmtree(stage)
    print(json.dumps({"runtime_id": runtime_id, "revision": revision, "commit": commit,
                      "patches_checked": checked, "bundle": str(final),
                      "size_bytes": final.stat().st_size, "sha256": sha256(final)}, indent=1))


if __name__ == "__main__":
    main()
