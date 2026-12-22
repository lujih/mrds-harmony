# -*- coding: utf-8 -*-
"""Analyze list/detail HTML structure of the target site (XPath only)."""
import sys

sys.path.insert(0, r"C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\Lib\site-packages")

from lxml import html as LH


def load(p):
    with open(p, "rb") as f:
        raw = f.read()
    return raw.decode("utf-8", "ignore")


home = load(r"E:\workspace\mrds\tmp\actual_home.html")
cat = load(r"E:\workspace\mrds\tmp\cat.out")
post = load(r"E:\workspace\mrds\tmp\post.out")

print("=" * 25, "HOME articles")
h = LH.fromstring(home)
for art in h.xpath('//article[contains(@class,"post-card-container")]')[:3]:
    print(LH.tostring(art, encoding="unicode")[:1100])
    print("-" * 40)

print("=" * 25, "CATEGORY articles")
c = LH.fromstring(cat)
for art in c.xpath('//article[contains(@class,"post-card-container")]')[:2]:
    print(LH.tostring(art, encoding="unicode")[:1100])
    print("-" * 40)
print("cat <title>:", "".join(c.xpath("//title")[0].itertext()) if c.xpath("//title") else None)
print("pagination:", [(a.get("href"), "".join(a.itertext()).strip())
                      for a in c.xpath('//*[contains(@class,"page-navigator") or contains(@class,"pagination")]//a')][:14])

print("=" * 25, "POST")
p = LH.fromstring(post)
for xp in ["//h1", "//article", "//*[contains(@class,'post-content')]", "//*[contains(@class,'entry-content')]", "//video", "//iframe"]:
    print(xp, "->", len(p.xpath(xp)))
h1 = p.xpath("//h1")
if h1:
    print("H1:", "".join(h1[0].itertext()).strip())
for xp in ["//*[contains(@class,'post-content')]", "//*[contains(@class,'entry-content')]", "//article"]:
    n = p.xpath(xp)
    if n:
        print("CONTENT XPATH", xp, len(n))
        print(LH.tostring(n[0], encoding="unicode")[:2500])
        break
print("IMGS:", [(i.get("src") or i.get("data-src") or i.get("data-original")) for i in p.xpath("//img")][:15])
print("MEDIA:", [(v.tag, v.get("src")) for v in p.xpath("//video|//video/source|//iframe")][:15])
