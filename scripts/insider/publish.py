# Runs on the server, sent there by insider.sh with JOB defined above it.
# Downloads a finished build, checks it, and makes it the current one.
import datetime
import hashlib
import html
import json
import os
import re
import shutil
import tempfile
import urllib.request
import zipfile

KEEP = 3

folder, version, url = JOB["folder"], JOB["version"], JOB["url"].rstrip("/")
assert re.fullmatch(r"\d+\.\d+(?:\.\d+)?-insider\.\d+", version), version
os.makedirs(folder, mode=0o755, exist_ok=True)
if shutil.disk_usage(folder).free < 2 << 30:
    raise SystemExit("Less than 2 GB free on the server.")


def write(name, text):
    path = os.path.join(folder, name)
    with open(path + ".new", "w", encoding="utf-8") as f:
        f.write(text)
    os.chmod(path + ".new", 0o644)
    os.replace(path + ".new", path)


work = tempfile.mkdtemp(prefix=".new-", dir=folder)
try:
    archive = os.path.join(work, "build.zip")
    with urllib.request.urlopen(JOB["link"], timeout=60) as r, open(archive, "wb") as f:
        shutil.copyfileobj(r, f)
    ready = os.path.join(work, "files")
    os.mkdir(ready, 0o755)
    with zipfile.ZipFile(archive) as z:
        for item in z.infolist():
            if not re.fullmatch(r"yourLyrics-[\w.-]+", item.filename) or version not in item.filename:
                raise SystemExit(f"Unexpected file: {item.filename}")
            z.extract(item, ready)
            os.chmod(os.path.join(ready, item.filename), 0o644)
    names = sorted(os.listdir(ready))
    manifests = [n for n in names if n.endswith(".update.json")]
    if not manifests:
        raise SystemExit("The build has no update list.")
    for name in manifests:
        for part in json.load(open(os.path.join(ready, name)))["components"]:
            data = open(os.path.join(ready, part["archive"]), "rb").read()
            if hashlib.sha256(data).hexdigest() != part["sha256"]:
                raise SystemExit(f"{part['archive']} is damaged.")
    final = os.path.join(folder, version)
    # Left by a publish that stopped halfway; insider.sh only reuses a number
    # that was never announced.
    shutil.rmtree(final, ignore_errors=True)
    os.rename(ready, final)
finally:
    shutil.rmtree(work, ignore_errors=True)

notes = [line.strip().lstrip("-• ").strip() for line in JOB["notes"].splitlines() if line.strip()]
sizes = {n: os.path.getsize(os.path.join(final, n)) for n in names}
today = datetime.datetime.now(datetime.timezone.utc)
download = next(n for n in names if n.endswith("-windows-x64.zip"))

page = """<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow"><meta name="referrer" content="no-referrer">
<title>yourLyrics Insider</title>
<style>
:root{color-scheme:dark}*{box-sizing:border-box}
body{margin:0;min-height:100vh;display:grid;place-items:center;padding:48px 20px;background:#0b0b0d;color:#f5f5f7;
font:17px/1.5 -apple-system,"SF Pro Text","Segoe UI Variable Text","Segoe UI",system-ui,sans-serif}
main{width:100%;max-width:440px}
img{width:88px;height:88px;border-radius:20px;display:block}
h1{font-size:32px;line-height:1.15;margin:22px 0 4px;letter-spacing:-.02em}
.v{color:#98989f;margin:0 0 26px}
a.get{display:block;text-align:center;padding:14px;border-radius:26px;background:#0a84ff;color:#fff;font-weight:600;text-decoration:none}
a.get:hover{background:#2b95ff}a.get:focus-visible{outline:3px solid #fff;outline-offset:3px}
section{background:#1c1c1e;border-radius:24px;padding:18px 22px;margin-top:20px}
h2{font-size:15px;margin:0 0 8px;color:#98989f;font-weight:500}
ul,ol{margin:0;padding-left:20px}li+li{margin-top:6px}
p.f{color:#98989f;font-size:15px;margin:22px 0 0}p.f a{color:#f5f5f7}
</style></head><body><main>
<img src="https://yourlyrics.necois.fun/icon.png" alt="">
<h1>yourLyrics Insider</h1>
<p class="v">@version@ &middot; @date@</p>
<a class="get" href="@file@">Download for Windows &middot; @size@ MB</a>
<section><h2>What to try</h2><ul>@notes@</ul></section>
<section><h2>How to install</h2><ol>
<li>Right-click the zip and choose Extract All.</li>
<li>Open yourLyrics.exe. Windows may warn you because the app isn't signed: choose More info, then Run anyway.</li>
<li>Choose Install, then play something. New builds show up inside the app.</li>
</ol></section>
<p class="f">Test builds can break, and installing one replaces your normal yourLyrics. Found a bug?
<a href="https://necois.gay/discord">Tell us on Discord</a>.</p>
</main></body></html>
"""
for key, value in {
    "version": html.escape(version),
    "date": today.strftime("%-d %B %Y"),
    "file": html.escape(f"{version}/{download}"),
    "size": str(round(sizes[download] / 1048576)),
    "notes": "".join(f"<li>{html.escape(n)}</li>" for n in notes),
}.items():
    page = page.replace(f"@{key}@", value)
# The page first: the app only offers an update once everything is in place.
write("index.html", page)
write("latest.json", json.dumps({
    "tag_name": "v" + version,
    "html_url": url + "/",
    "body": "\n".join("- " + n for n in notes),
    "published_at": today.strftime("%Y-%m-%dT%H:%M:%SZ"),
    "assets": [{"name": n, "size": sizes[n], "browser_download_url": f"{url}/{version}/{n}"} for n in names],
}, indent=1))

builds = [d for d in os.listdir(folder) if re.fullmatch(r"\d+\.\d+(?:\.\d+)?-insider\.\d+", d)]
for old in sorted(builds, key=lambda d: int(d.rsplit(".", 1)[1]))[:-KEEP]:
    shutil.rmtree(os.path.join(folder, old))
print("Published", version, "with", len(names), "files")
