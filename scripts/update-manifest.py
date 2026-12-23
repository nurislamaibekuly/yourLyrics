#!/usr/bin/env python3
"""Split a packaged desktop build into update components and write a manifest.

The app downloads the manifest, hashes its own files, and fetches only the
components whose files differ (see src/app/updateinstaller.cpp).

  update-manifest.py <root> <platform> <version> <outdir>

<root> is the folder holding the whole app (the .app bundle on macOS, the
folder with the executable elsewhere). <platform> is one of macos-arm64,
macos-x64, windows-x64, linux-x64. Writes into <outdir>:

  yourLyrics-<version>-<platform>.update.json
  yourLyrics-<version>-<platform>-update-<component>.tgz
"""

import hashlib
import json
import os
import sys
import tarfile

FORMAT = 1


def component_for(platform: str, rel: str) -> str:
    """app: the executable and everything small that changes with it.
    assets: the bundled fonts and images. runtime: the Qt libraries."""
    if platform.startswith("macos"):
        if rel == "Contents/Resources/shared_assets.rcc":
            return "assets"
        if rel.startswith(("Contents/Frameworks/", "Contents/PlugIns/", "Contents/Resources/qml/")):
            return "runtime"
        return "app"
    if platform.startswith("windows"):
        if rel.lower() == "yourlyricssharedassets.dll":
            return "assets"
        if rel.lower() == "yourlyrics.exe":
            return "app"
        return "runtime"
    # Linux ships the app, its asset library and what Sing mode needs.
    if rel.startswith(("libonnxruntime.so", "onnxruntime-")):
        return "runtime"
    if os.path.basename(rel).startswith("libyourLyricsSharedAssets.so"):
        return "assets"
    return "app"


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def walk(root: str):
    """Yield (relative path, absolute path) for files and symlinks, without
    following symlinked directories (macOS frameworks are full of them)."""
    for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
        names = list(filenames)
        for d in list(dirnames):
            if os.path.islink(os.path.join(dirpath, d)):
                names.append(d)
                dirnames.remove(d)
        for name in sorted(names):
            full = os.path.join(dirpath, name)
            rel = os.path.relpath(full, root).replace(os.sep, "/")
            yield rel, full


def main() -> int:
    if len(sys.argv) != 5:
        print(__doc__, file=sys.stderr)
        return 2
    root, platform, version, outdir = sys.argv[1:]
    root = os.path.abspath(root)
    os.makedirs(outdir, exist_ok=True)

    groups: dict[str, list[dict]] = {}
    paths: dict[str, list[tuple[str, str]]] = {}
    for rel, full in walk(root):
        if rel.endswith(".DS_Store"):
            continue
        entry = {"path": rel}
        if os.path.islink(full):
            target = os.readlink(full)
            entry["link"] = target
            entry["sha256"] = hashlib.sha256(b"link:" + target.encode()).hexdigest()
            entry["size"] = 0
        else:
            entry["sha256"] = sha256_file(full)
            entry["size"] = os.path.getsize(full)
        name = component_for(platform, rel)
        groups.setdefault(name, []).append(entry)
        paths.setdefault(name, []).append((rel, full))

    components = []
    for name in ("app", "assets", "runtime"):
        if name not in groups:
            continue
        archive = f"yourLyrics-{version}-{platform}-update-{name}.tgz"
        archive_path = os.path.join(outdir, archive)
        with tarfile.open(archive_path, "w:gz", format=tarfile.PAX_FORMAT) as tar:
            for rel, full in paths[name]:
                # Symlinks stay symlinks; executable bits are kept.
                tar.add(full, arcname=rel, recursive=False)
        components.append({
            "name": name,
            "archive": archive,
            "sha256": sha256_file(archive_path),
            "size": os.path.getsize(archive_path),
            "files": groups[name],
        })
        print(f"{name}: {len(groups[name])} files, {os.path.getsize(archive_path) / 1048576:.1f} MB")

    manifest = {"format": FORMAT, "version": version, "platform": platform, "components": components}
    manifest_path = os.path.join(outdir, f"yourLyrics-{version}-{platform}.update.json")
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, separators=(",", ":"))
    print(f"wrote {manifest_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
