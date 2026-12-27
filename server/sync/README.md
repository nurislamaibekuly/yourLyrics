# Device sync relay

Lets devices with the same code show the same song at the same moment. The song, cover and
buttons pass through encrypted with a key made from the code, which never reaches the server.
Nothing is written to disk and there are no logs.

Opened in a browser, it shows the app's player (the `page` folder) with the song, its position
and the play buttons. The QR code in the app leads there, with the code after the `#`, a part of the
address that browsers don't send. Keep that folder next to the script. The backdrop is
[amlbg](https://github.com/nurislamaibekuly/amlbg) (AGPL-3.0, `page/amlbg`).

Run it with `python3 sync_server.py --port 8787` (Python 3.9 or newer, no packages) and put
your web server in front for HTTPS. With Caddy:

```
sync.example.com {
    reverse_proxy 127.0.0.1:8787
}
```

With nginx, also turn off buffering and allow the 25 second waits:

```
location / {
    proxy_pass http://127.0.0.1:8787;
    proxy_http_version 1.1;
    proxy_set_header Connection "";
    proxy_set_header X-Forwarded-For $remote_addr;
    proxy_buffering off;
    proxy_read_timeout 60s;
    access_log off;
}
```

Behind a Cloudflare tunnel, add `--client-header CF-Connecting-IP`.

To use your own, build the app with `-DYOURLYRICS_SYNC_SERVER=https://sync.example.com`, or type the
address in Settings → Devices.
