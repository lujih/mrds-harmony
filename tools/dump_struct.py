# -*- coding: utf-8 -*-
"""Dump precise structural samples as UTF-8 files for inspection."""
import re
import sys

sys.path.insert(0, r"C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\Lib\site-packages")
from lxml import html as LH

OUT = r"E:\workspace\mrds\tmp"


def load(p):
    return open(p, "rb").read().decode("utf-8", "ignore")


home = load(OUT + r"\actual_home.html")
cat = load(OUT + r"\cat.out")
post = load(OUT + r"\post.out")

buf = []

# 1. first post card from home
h = LH.fromstring(home)
cards = h.xpath('//*[contains(@class,"post-card-container")]')
buf.append("### CARD COUNT %d" % len(cards))
if cards:
    buf.append(LH.tostring(cards[0], encoding="unicode", pretty_print=True)[:2500])

# 2. nav categories
buf.append("\n### NAV LINKS")
seen = set()
for a in h.xpath("//a[contains(@href,'/category/')]"):
    href = a.get("href")
    name = "".join(a.itertext()).strip()
    if href and (href, name) not in seen:
        seen.add((href, name))
        buf.append("%s | %s" % (href, name))

# 3. pagination on category
buf.append("\n### CAT PAGINATION")
c = LH.fromstring(cat)
for a in c.xpath('//*[contains(@class,"page-navigator")]//a'):
    buf.append("%s | %s" % (a.get("href"), "".join(a.itertext()).strip()))

# 4. detail article body (first 2 paragraphs + media)
buf.append("\n### POST META")
for xp in ["//*[@itemprop='articleBody']", "//*[contains(@class,'post-content')]"]:
    n = p_nodes = LH.fromstring(post).xpath(xp)
    buf.append("xpath %s -> %d" % (xp, len(n)))
    if n:
        # strip ad blocks
        html_str = LH.tostring(n[0], encoding="unicode")
        buf.append("LEN %d" % len(html_str))
        buf.append(html_str[:1500])
        buf.append("... MEDIA:")
        for m in n[0].xpath(".//img|.//video|.//source|.//iframe"):
            buf.append("  %s src=%s data-src=%s" % (m.tag, m.get("src"), m.get("data-src")))
        break

open(OUT + r"\structure.txt", "w", encoding="utf-8").write("\n".join(buf))
print("written", len("\n".join(buf)))
