# -*- coding: utf-8 -*-
"""Find player element, video config JS, and post body text/images."""
import re
import sys

sys.path.insert(0, r"C:\Users\33696\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\Lib\site-packages")
from lxml import html as LH

OUT = r"E:\workspace\mrds\tmp"
post = open(OUT + r"\post.out", "rb").read().decode("utf-8", "ignore")
doc = LH.fromstring(post)
buf = []

# player element
for el in doc.xpath("//*[@data-video_id]"):
    buf.append("PLAYER TAG: %s" % LH.tostring(el, encoding="unicode", pretty_print=True)[:1500])
    break

# JS config vars with video url references
buf.append("### JS SNIPPETS with video")
for m in re.finditer(r"<script[^>]*>(.*?)</script>", post, re.S):
    js = m.group(1)
    if "video" in js and ("url" in js or "src" in js):
        buf.append("----\n" + js[:2500])

# m3u8/mp4 anywhere
buf.append("### MEDIA URLS")
for u in set(re.findall(r"https?://[^\s\"'<>]+?\.(?:mp4|m3u8|ts)[^\s\"'<>]*", post)):
    buf.append(u)
for u in set(re.findall(r"[\\/]{1,2}[^\s\"'<>]+?\.(?:mp4|m3u8)[^\s\"'<>]*", post)):
    buf.append("REL " + u)

# body text first 3000
body = doc.xpath("//*[@itemprop='articleBody']")[0]
txt = re.sub(r"\s+", " ", "".join(body.itertext()))
buf.append("### BODY TEXT\n" + txt[:3000])

open(OUT + r"\player.txt", "w", encoding="utf-8").write("\n".join(buf))
print("ok", len("\n".join(buf)))
