# -*- coding: utf-8 -*-
"""Decode the base64 payload used by the anti-block gateway page."""
import base64
import re
import sys

raw = open(r"E:\workspace\mrds\tmp\ecd.html", "rb").read().decode("utf-8", "ignore")
blobs = re.findall(r"[A-Za-z0-9+/=]{500,}", raw)
print("blobs:", [len(b) for b in blobs][:5])
for b in blobs[:2]:
    try:
        data = base64.b64decode(b)
        text = data.decode("utf-8", "ignore")
        print("decoded bytes", len(text))
        print(text[:1500])
        domains = sorted(set(re.findall(r"https?://[a-z0-9.-]+", text)))
        print("domains:", domains[:40])
    except Exception as e:
        print("decode fail", e)
