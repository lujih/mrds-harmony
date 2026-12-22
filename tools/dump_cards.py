# -*- coding: utf-8 -*-
"""Dump one full article card + post body media details."""
import sys

sys.path.insert(0, r"C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\Lib\site-packages")
from lxml import html as LH

OUT = r"E:\workspace\mrds\tmp"
load = lambda p: open(p, "rb").read().decode("utf-8", "ignore")

home = load(OUT + r"\actual_home.html")
post = load(OUT + r"\post.out")

buf = []
h = LH.fromstring(home)
art = h.xpath('//article')[:3]
for i, a in enumerate(art):
    buf.append("#### ARTICLE %d\n%s" % (i, LH.tostring(a, encoding="unicode", pretty_print=True)))

p = LH.fromstring(post)
body = p.xpath("//*[@itemprop='articleBody']")[0]
buf.append("#### BODY IMG TAGS")
for img in body.xpath(".//img")[:12]:
    buf.append(LH.tostring(img, encoding="unicode"))
buf.append("#### BODY SCRIPTS")
for s in body.xpath(".//script")[:6]:
    txt = "".join(s.itertext())
    buf.append(txt[:800])
buf.append("#### BODY TEXT (first 2000)")
buf.append("".join(body.itertext())[:2000])

open(OUT + r"\cards.txt", "w", encoding="utf-8").write("\n".join(buf))
print("ok")
