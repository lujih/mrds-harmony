# -*- coding: utf-8 -*-
"""Inspect the decoded doorway page for its domain-list source."""
import base64
import re

raw = open(r"E:\workspace\mrds\tmp\ecd.html", "rb").read().decode("utf-8", "ignore")
blob = re.findall(r"[A-Za-z0-9+/=]{500,}", raw)[0]
text = base64.b64decode(blob).decode("utf-8", "ignore")

for kw in ["newList", "item.url", "fetch(", "api", "domain", "urls", "list"]:
    idxs = [m.start() for m in re.finditer(re.escape(kw), text)][:5]
    print(kw, idxs)

i = text.find("newList")
print("=== context ===")
print(text[max(0, i - 1500):i + 800])
