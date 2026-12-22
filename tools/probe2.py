# -*- coding: utf-8 -*-
"""Detect encoding + inspect lxml parse quality."""
import re
import sys

sys.path.insert(0, r"C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\Lib\site-packages")
from lxml import html as LH

FILES = {
    "home": r"E:\workspace\mrds\tmp\actual_home.html",
    "cat": r"E:\workspace\mrds\tmp\cat.out",
    "post": r"E:\workspace\mrds\tmp\post.out",
}

for name, path in FILES.items():
    raw = open(path, "rb").read()
    meta = re.search(rb'charset=["\']?([\w-]+)', raw[:3000])
    print("==", name, "size", len(raw), "meta charset:", meta.group(1) if meta else None)
    for enc in ("utf-8", "gbk"):
        try:
            txt = raw.decode(enc)
            ok = "OK"
        except UnicodeDecodeError as e:
            print("   ", enc, "decode error", e)
            continue
        print("   ", enc, ok, "| sample:", txt[txt.find("<title>"):txt.find("<title>") + 80].replace("\n", " "))
        doc = LH.fromstring(txt)
        print("      counts: article=%d post-card=%d imgs=%d nodes=%d" % (
            len(doc.xpath("//article")),
            len(doc.xpath('//*[contains(@class,"post-card")]')),
            len(doc.xpath("//img")),
            len(doc.xpath("//*")),
        ))
        print("      body text len:", len("".join(doc.xpath("//body")[0].itertext())) if doc.xpath("//body") else 0)
