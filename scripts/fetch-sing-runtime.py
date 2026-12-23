#!/usr/bin/env python3
"""Fetch what building Sing mode needs on Windows and Linux: ONNX Runtime.

Usage: fetch-sing-runtime.py <folder> [windows|linux]   (default: the system it runs on)

Every download is checked against a pinned SHA-256. The voice model isn't part of the app:
yourLyrics downloads it when the user asks for it (src/media/singmodel.cpp).
"""
import hashlib
import io
import pathlib
import platform
import sys
import tarfile
import urllib.request
import zipfile

RUNTIME_VERSION = "1.32.0"
RUNTIME_URL = f"https://github.com/microsoft/onnxruntime/releases/download/v{RUNTIME_VERSION}/"
RUNTIMES = {
    "windows": (
        f"onnxruntime-win-x64-{RUNTIME_VERSION}", ".zip",
        "aaa1d04fcf86bd31e84b90bc0cbde80e632bd0720dcc5d8ba05c4fe45c09d127",
        {"lib/onnxruntime.dll": "lib/onnxruntime.dll", "lib/onnxruntime.lib": "lib/onnxruntime.lib"},
    ),
    "linux": (
        f"onnxruntime-linux-x64-{RUNTIME_VERSION}", ".tgz",
        "bb169b7e374731730d2ae406fb39de7be4b315f413a9132efe896261c31bb503",
        {f"lib/libonnxruntime.so.{RUNTIME_VERSION}": "lib/libonnxruntime.so.1"},
    ),
}


def fetch(url, digest):
    with urllib.request.urlopen(url) as reply:
        data = reply.read()
    actual = hashlib.sha256(data).hexdigest()
    if actual != digest:
        sys.exit(f"{url}\n  expected {digest}\n  got      {actual}")
    return io.BytesIO(data)


def runtime_files(name, suffix, digest):
    """Yield (path inside the package, contents)."""
    data = fetch(RUNTIME_URL + name + suffix, digest)
    if suffix == ".zip":
        with zipfile.ZipFile(data) as archive:
            for item in archive.namelist():
                if not item.endswith("/"):
                    yield item.removeprefix("./").removeprefix(name + "/"), archive.read(item)
    else:
        with tarfile.open(fileobj=data, mode="r:gz") as archive:
            for item in archive:
                if item.isfile():
                    yield item.name.removeprefix("./").removeprefix(name + "/"), archive.extractfile(item).read()


def main():
    out = pathlib.Path(sys.argv[1])
    system = sys.argv[2] if len(sys.argv) > 2 else platform.system().lower()
    if system not in RUNTIMES:
        sys.exit(f"Sing mode does not use ONNX Runtime on {system}")

    name, suffix, digest, libraries = RUNTIMES[system]
    libraries = {**libraries, "LICENSE": "onnxruntime-LICENSE.txt"}
    missing = set(libraries)
    for part, contents in runtime_files(name, suffix, digest):
        if part in libraries or part.startswith("include/"):
            missing.discard(part)
            target = out / libraries.get(part, part)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(contents)
    if missing:
        sys.exit(f"{name}: missing {', '.join(sorted(missing))}")


if __name__ == "__main__":
    main()
