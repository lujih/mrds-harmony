#!/usr/bin/env python3
"""解析规则回归：用 parser.json 的规则抓取线上页面并校验字段。

用法：
  python tools/scrapling/regress.py --type list
  python tools/scrapling/regress.py --type list --url https://best.ghvygkjn.cc/
  python tools/scrapling/regress.py --type detail --url https://best.ghvygkjn.cc/archives/199930/
  python tools/scrapling/regress.py --type search --url https://best.ghvygkjn.cc/search/吃瓜/

退出码：0 通过；1 规则失配/抓取失败。
"""
import argparse
import json
import os
import re
import sys

from scrapling.fetchers import Fetcher

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DEFAULT_RULES = os.path.join(ROOT, "parser.json")


def first(html, patterns):
    for p in patterns:
        m = re.search(p, html)
        if m and m.group(1):
            return m.group(1)
    return ""


def strip_tags(s):
    return re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", s)).strip()


def check_list(html, rules):
    items = []
    for art in re.findall(r"<article\b[\s\S]*?</article>", html):
        if "ad-item" in art:
            continue
        title = strip_tags(first(art, rules["list"]["title"]))
        cover = first(art, rules["list"]["cover"])
        link = re.search(r'itemprop="url mainEntityOfPage" content="([^"]+)"', art)
        if title or cover:
            items.append({"title": title, "cover": cover, "link": link.group(1) if link else ""})
    if len(items) < 5:
        raise AssertionError(f"list items too few: {len(items)}")
    if not any(i["title"] for i in items):
        raise AssertionError("no title parsed")
    if not any(i["cover"].startswith("http") for i in items):
        raise AssertionError("no absolute cover parsed")
    return {"items": len(items), "sample": items[0]}


def check_detail(html, rules):
    d = rules["detail"]
    title = strip_tags(first(html, d["title"]))
    body = ""
    for end in d["bodyEnd"]:
        m = re.search(re.escape(d["bodyStart"]) + r"[\s\S]*?" + re.escape(end), html)
        if m:
            body = m.group(0)
            break
    imgs = []
    for tag in re.findall(r"<img[^>]*>", body):
        for attr in d["imageAttrs"]:
            m = re.search(attr + r'="([^"]+)"', tag)
            if m:
                imgs.append(m.group(1))
                break
    videos = []
    for cfg in re.findall(d["videoConfig"], html):
        m = re.search(d["videoUrl"], cfg)
        if m:
            videos.append(m.group(1).replace("\\/", "/"))
    if not title:
        raise AssertionError("detail title empty")
    if not body:
        raise AssertionError("detail body empty")
    if not imgs and not videos:
        raise AssertionError("detail has neither images nor video")
    return {"title": title, "images": len(imgs), "videos": len(videos)}


def check_search(html, rules):
    m = re.search(rules["search"]["next"], html)
    if not m:
        # 单页结果允许没有下一页
        return {"next": None}
    return {"next": m.group(1)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--type", choices=["list", "detail", "search"], default="list")
    ap.add_argument("--url", default="https://actual.coeeyore.cc/")
    ap.add_argument("--rules", default=DEFAULT_RULES)
    ap.add_argument("--proxy", default=os.environ.get("HTTPS_PROXY", ""))
    args = ap.parse_args()

    rules = json.load(open(args.rules, encoding="utf-8"))
    kwargs = {"timeout": 30}
    if args.proxy:
        kwargs["proxy"] = args.proxy
    page = Fetcher.get(args.url, **kwargs)
    html = page.body.decode("utf-8", "ignore") if isinstance(page.body, bytes) else str(page.body)

    if args.type == "list":
        result = check_list(html, rules)
    elif args.type == "detail":
        result = check_detail(html, rules)
    else:
        result = check_search(html, rules)
    print(json.dumps({"ok": True, "type": args.type, "url": args.url, "result": result},
                     ensure_ascii=False, indent=2))


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print(json.dumps({"ok": False, "error": str(e)}, ensure_ascii=False))
        sys.exit(1)
