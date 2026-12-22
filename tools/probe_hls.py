# -*- coding: utf-8 -*-
"""Fetch a post page, extract the HLS url, and probe it."""
import re
import urllib.request

page = "https://actual.iehbwxbzq.cc/archives/199000/"
req = urllib.request.Request(page, headers={"User-Agent": "Mozilla/5.0"})
html = urllib.request.urlopen(req, timeout=25).read().decode("utf-8", "ignore")
print("page bytes", len(html))
cfg = re.search(r"data-config='([\s\S]*?)'", html)
if not cfg:
    print("no player config")
    raise SystemExit
url = re.search(r'"video"\s*:\s*\{[^}]*?"url"\s*:\s*"([^"]+)"', cfg.group(1))
if not url:
    print("no video url")
    raise SystemExit
video = url.group(1).replace("\\/", "/")
print("hls:", video[:140])
try:
    resp = urllib.request.urlopen(urllib.request.Request(video, headers={"User-Agent": "Mozilla/5.0"}), timeout=25)
    body = resp.read()
    print("hls status", resp.status, "bytes", len(body))
    print(body[:120].decode("utf-8", "ignore"))
except Exception as e:
    print("hls error:", e)
