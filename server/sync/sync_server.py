#!/usr/bin/env python3
"""Relay for yourLyrics device sync.

Passes small encrypted messages between devices that share a code. It cannot read them,
keeps them in memory only, and forgets a room ten minutes after its last visitor.

    python3 sync_server.py --port 8787

It listens on this computer only and speaks plain HTTP: put it behind the web server that
already does HTTPS (see README.md in this folder). Needs Python 3.9 or newer, nothing else.

    GET  /                              a page that shows the song in a browser
    GET  /v1/time                       {"now": ms}
    POST /v1/r/<room>/<slot>            body: the message. Replaces the slot's last one.
    GET  /v1/r/<room>?after=N&me=<id>   waits up to 25 s for messages newer than N
"""
import argparse
import asyncio
import base64
import hashlib
import json
import re
import time
from collections import OrderedDict
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

ROOM = re.compile(r"[0-9a-f]{32}")
SLOT = re.compile(r"[sck]\.[0-9a-f]{16}")  # state, cover or commands of one device
MAX_BODY = 96 * 1024
MAX_SLOTS = 24
MAX_ROOMS = 5000
MAX_BYTES = 256 * 1024 * 1024
MAX_WAITING = 32       # open waits from one address
RATE, BURST = 15.0, 80.0  # requests a second from one address
KEEP = 600
WAIT = 25


# The page's files, read once at the start. Nothing else is ever served.
KINDS = {".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8", ".js": "text/javascript; charset=utf-8",
         ".svg": "image/svg+xml", ".png": "image/png", ".jpg": "image/jpeg"}
FOLDER = Path(__file__).resolve().parent / "page"
PAGES = {"/" + path.relative_to(FOLDER).as_posix(): (KINDS[path.suffix], path.read_bytes())
         for path in FOLDER.rglob("*") if path.suffix in KINDS and path.is_file()}
# Every file but the page itself also has an address with a version in it, which changes with
# any of them: browsers and caches keep the files, and still never mix old ones with new ones.
VERSION = hashlib.sha256(b"".join(name.encode() + data for name, (_, data) in sorted(PAGES.items()))).hexdigest()[:12]
VERSIONED = {f"/{VERSION}{name}": page for name, page in PAGES.items() if name != "/index.html"}
if "/index.html" in PAGES:
    kind, html = PAGES.pop("/index.html")
    html = re.sub(r'((?:href|src)=")(/[^"]+")', rf'\g<1>/{VERSION}\g<2>', html.decode())
    # All scripts at once, instead of finding out about the next one after reading the last.
    scripts = "".join(f'<link rel="modulepreload" href="{name}">\n' for name in VERSIONED if name.endswith(".js"))
    PAGES["/"] = (kind, html.replace("</head>", scripts + "</head>").encode())
PAGE_HEADERS = (
    "Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; "
    "img-src 'self' blob:; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'\r\n"
    "Referrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\n")
FRESH = PAGE_HEADERS + "Cache-Control: no-cache\r\n"
KEPT = PAGE_HEADERS + "Cache-Control: public, max-age=31536000, immutable\r\n"


class Room:
    def __init__(self):
        self.seq = int(time.time() * 1000)  # so a restarted server is never behind its visitors
        self.slots = {}
        self.seen = time.monotonic()
        self.news = asyncio.Event()
        self.waiting = 0


class Relay:
    def __init__(self, client_header="x-forwarded-for"):
        self.client_header = client_header.lower()
        self.rooms = OrderedDict()
        self.bytes = 0
        self.buckets = {}
        self.waiting = {}

    def allowed(self, who):
        now = time.monotonic()
        left, at = self.buckets.get(who, (BURST, now))
        left = min(BURST, left + (now - at) * RATE)
        self.buckets[who] = (left - 1 if left >= 1 else left, now)
        return left >= 1

    def drop(self, key):
        room = self.rooms.pop(key)
        self.bytes -= sum(len(data) for _, data in room.slots.values())

    def clean(self):
        now = time.monotonic()
        for key in [k for k, r in self.rooms.items() if not r.waiting and now - r.seen > KEEP]:
            self.drop(key)
        for who in [w for w, (_, at) in self.buckets.items() if now - at > 60]:
            del self.buckets[who]

    def room(self, key):
        room = self.rooms.get(key)
        if room is None:
            if len(self.rooms) >= MAX_ROOMS:
                self.clean()
            if len(self.rooms) >= MAX_ROOMS:
                return None
            room = self.rooms[key] = Room()
        room.seen = time.monotonic()
        return room

    def put(self, key, slot, data):
        room = self.room(key)
        if room is None:
            return 503, {}
        old = len(room.slots[slot][1]) if slot in room.slots else 0
        if (slot not in room.slots and len(room.slots) >= MAX_SLOTS) or self.bytes - old + len(data) > MAX_BYTES:
            return 507, {}
        self.bytes += len(data) - old
        room.seq += 1
        room.slots[slot] = (room.seq, data)
        room.news.set()
        room.news = asyncio.Event()
        return 200, {"seq": room.seq}

    async def wait(self, key, after, me, who, gone):
        room = self.room(key)
        if room is None:
            return 503, {}
        if self.waiting.get(who, 0) >= MAX_WAITING:
            return 429, {}
        self.waiting[who] = self.waiting.get(who, 0) + 1
        room.waiting += 1
        end = time.monotonic() + WAIT
        try:
            while True:
                fresh = [(s, q, d) for s, (q, d) in room.slots.items() if q > after and s[2:] != me]
                left = end - time.monotonic()
                if fresh or left <= 0 or gone.is_set():
                    break
                news = asyncio.ensure_future(room.news.wait())
                left_early = asyncio.ensure_future(gone.wait())
                await asyncio.wait({news, left_early}, timeout=left, return_when=asyncio.FIRST_COMPLETED)
                news.cancel()
                left_early.cancel()
            return 200, {"seq": room.seq, "slots": [
                {"slot": s, "data": base64.b64encode(d).decode()} for s, _, d in fresh]}
        finally:
            room.waiting -= 1
            room.seen = time.monotonic()
            self.waiting[who] -= 1
            if not self.waiting[who]:
                del self.waiting[who]

    async def answer(self, method, target, body, who, gone):
        url = urlsplit(target)
        # Not counted: opening the page takes 25 of these, and one refused would leave it blank.
        if method == "GET" and url.path in VERSIONED:
            return 200, {"page": (*VERSIONED[url.path], KEPT)}
        if method == "GET" and url.path in PAGES:
            return 200, {"page": (*PAGES[url.path], FRESH)}
        if not self.allowed(who):
            return 429, {}
        parts = url.path.strip("/").split("/")
        if method == "GET" and parts == ["v1", "time"]:
            return 200, {}
        if parts[:2] != ["v1", "r"] or len(parts) not in (3, 4) or not ROOM.fullmatch(parts[2]):
            return 404, {}
        if method == "POST" and len(parts) == 4 and SLOT.fullmatch(parts[3]):
            return self.put(parts[2], parts[3], body)
        if method == "GET" and len(parts) == 3:
            query = parse_qs(url.query)
            after = query.get("after", ["0"])[0]
            if not re.fullmatch(r"\d{1,16}", after):
                return 400, {}
            return await self.wait(parts[2], int(after), query.get("me", [""])[0], who, gone)
        return 405, {}

    async def client(self, reader, writer):
        peer = (writer.get_extra_info("peername") or ("?",))[0]
        try:
            while True:
                head = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), 60)
                lines = head.decode("latin-1").split("\r\n")
                method, target, _ = lines[0].split(" ", 2)
                headers = {k.strip().lower(): v.strip() for k, _, v in (l.partition(":") for l in lines[1:] if l)}
                size = headers.get("content-length", "0")
                who = peer
                # Only the web server in front, on this computer, may say who is asking.
                if peer in ("127.0.0.1", "::1") and headers.get(self.client_header):
                    who = headers[self.client_header].split(",")[-1].strip()
                keep = headers.get("connection", "").lower() != "close"
                if "transfer-encoding" in headers or not re.fullmatch(r"\d{1,9}", size) or int(size) > MAX_BODY:
                    code, reply, keep = 413, {}, False
                else:
                    body = await asyncio.wait_for(reader.readexactly(int(size)), 30) if int(size) else b""
                    gone = asyncio.Event()
                    # Notices a visitor who hangs up while waiting.
                    work = asyncio.ensure_future(self.answer(method, target, body, who, gone))
                    while not work.done():
                        await asyncio.wait({work}, timeout=2)
                        if reader.at_eof() or writer.is_closing():
                            gone.set()
                    code, reply = work.result()
                kind, extra = "application/json", "Cache-Control: no-store\r\n"
                if "page" in reply:
                    kind, data, extra = reply["page"]
                else:
                    reply["now"] = int(time.time() * 1000)
                    data = json.dumps(reply, separators=(",", ":")).encode()
                writer.write((f"HTTP/1.1 {code} {'OK' if code == 200 else 'Error'}\r\n"
                              f"Content-Type: {kind}\r\n{extra}"
                              f"Content-Length: {len(data)}\r\n"
                              f"Connection: {'keep-alive' if keep else 'close'}\r\n\r\n").encode() + data)
                await asyncio.wait_for(writer.drain(), 30)
                if not keep:
                    break
        except (asyncio.IncompleteReadError, asyncio.LimitOverrunError, asyncio.TimeoutError,
                ConnectionError, ValueError):
            pass
        finally:
            writer.close()

    async def run(self, host, port):
        server = await asyncio.start_server(self.client, host, port, limit=16 * 1024)
        print(f"Listening on {host}:{port}", flush=True)
        async with server:
            while True:
                await asyncio.sleep(30)
                self.clean()


if __name__ == "__main__":
    options = argparse.ArgumentParser(description="Relay for yourLyrics device sync.")
    options.add_argument("--host", default="127.0.0.1")
    options.add_argument("--port", type=int, default=8787)
    options.add_argument("--client-header", default="X-Forwarded-For",
                         help="where the web server in front puts the visitor's address")
    chosen = options.parse_args()
    try:
        asyncio.run(Relay(chosen.client_header).run(chosen.host, chosen.port))
    except KeyboardInterrupt:
        pass
