# -*- coding: utf-8 -*-
"""Extract and verify HLS url from a post page."""
import json
import re
import sys
import urllib.request

sys.path.insert(0, r"C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\Lib\site-packages")
from lxml import html as LH

raw = open(r"E:\workspace\mrds\tmp\post.out", "rb").read().decode("utf-8", "ignore")
doc = LH.fromstring(raw)
cfg_attr = doc.xpath("//*[@data-config]/@data-config")
print("config count:", len(cfg_attr))
cfg = json.loads(cfg_attr[0])
url = cfg["video"]["url"]
print("HLS:", url[:160])
req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
with urllib.request.urlopen(req, timeout=25) as r:
    body = r.read()
print("status:", r.status, "bytes:", len(body))
print(body.decode("utf-8", "ignore")[:400])
