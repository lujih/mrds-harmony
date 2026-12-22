#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""
每日大赛（mrds）站点结构化探针 —— 基于 Scrapling 静态 Fetcher，不启动浏览器。

用途：抓取并解析站点 HTML，输出与客户端 SiteService.ets 对齐的结构化字段，
      便于比对「站点字段 / 客户端解析 / 测试断言」三方覆盖度。

示例：
    python probe.py --url https://best.ghvygkjn.cc/ --type list
    python probe.py --url https://best.ghvygkjn.cc/archives/199930/ --type detail --json
    python probe.py --url https://best.ghvygkjn.cc/ --type search --keyword 吃瓜 --json
    python probe.py --type route --json            # 走官方入口 → JS 跳转 → 3 条线路
    python probe.py --url https://best.ghvygkjn.cc/ --type auto --save samples

设计约束：
  * 只抓 HTML/JSON 文本，不下载图片/视频；
  * 静态 Fetcher（curl_cffi 指纹）足够，站点无 UA 门槛、无限速；
  * 所有解析失败都降级为空字段，不抛异常中断整批。
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import re
import sys
import time
import urllib.parse
from pathlib import Path
from typing import Any, Dict, List, Optional

try:
    from scrapling.fetchers import Fetcher
except ImportError:  # pragma: no cover
    sys.stderr.write(
        "缺少 scrapling，请先安装：\n"
        "  <python> -m pip install scrapling curl_cffi patchright browserforge\n"
    )
    raise

# --------------------------------------------------------------------------
# 站点常量（2026-11 实测）
# --------------------------------------------------------------------------
DEFAULT_BASE = "https://best.ghvygkjn.cc"
GATEWAYS = ["https://mrdsv4.com", "https://mrdsv5.com", "https://mrdsy7.com"]
CANONICAL_HOST = "https://www.mrds66.com"
CLASH_PROXY = "http://127.0.0.1:7890"

UA = (
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)

# 与 SiteService.isNoise 对齐，另加实测漏网的噪声
NOISE_KEYS = [
    "最新地址", "永久地址", "推荐浏览器", "邮箱自动回复", "谨防假冒", "下载每日大赛",
    "复制最新网址", "在线约炮", "同城约炮", "杏吧直播", "免费看黄片", "官方网址",
    "重磅热瓜", "温馨提示", "关键词", "QQ群", "点我免费加入", "扫码进群",
]

AD_HOSTS = ("yftfz868.com", "zdgbn899.com", "9374503.cc", "ktlzhuik.cc")


# --------------------------------------------------------------------------
# HTTP
# --------------------------------------------------------------------------
class Http:
    """Scrapling 静态 Fetcher 的薄封装：UA / 超时 / 重试 / 代理。"""

    def __init__(self, timeout: float = 30.0, retries: int = 2, proxy: Optional[str] = None,
                 ua: str = UA, stealth: bool = True) -> None:
        self.timeout = timeout
        self.retries = retries
        self.proxy = proxy
        self.ua = ua
        self.stealth = stealth
        self.calls = 0
        self.errors: List[str] = []

    def get(self, url: str, follow: bool = True) -> Optional["Fetcher"]:
        kwargs: Dict[str, Any] = dict(
            timeout=self.timeout,
            retries=self.retries,
            follow_redirects=follow,
            stealthy_headers=self.stealth,
            headers={"User-Agent": self.ua, "Accept-Language": "zh-CN,zh;q=0.9"},
        )
        if self.proxy:
            kwargs["proxy"] = self.proxy
        self.calls += 1
        try:
            return Fetcher.get(url, **kwargs)
        except Exception as exc:  # noqa: BLE001 - 网络层失败只记录
            self.errors.append(f"{url} -> {type(exc).__name__}: {exc}")
            return None


def body_of(resp: Any) -> str:
    raw = resp.body
    if isinstance(raw, bytes):
        return raw.decode("utf-8", "ignore")
    return raw or ""


# --------------------------------------------------------------------------
# 通用工具（与 HtmlUtil.ets 语义一致）
# --------------------------------------------------------------------------
TAG_RE = re.compile(r"<[^>]+>")
WS_RE = re.compile(r"\s+")
SCRIPT_RE = re.compile(r"<script[\s\S]*?</script>", re.I)
STYLE_RE = re.compile(r"<style[\s\S]*?</style>", re.I)
COMMENT_RE = re.compile(r"<!--[\s\S]*?-->")


def decode_entities(s: str) -> str:
    s = (s.replace("&nbsp;", " ").replace("&quot;", '"').replace("&#39;", "'")
         .replace("&apos;", "'").replace("&lt;", "<").replace("&gt;", ">")
         .replace("&mdash;", "—").replace("&hellip;", "…").replace("&amp;", "&"))
    for ent in set(re.findall(r"&#\d+;", s)):
        s = s.replace(ent, chr(int(ent[2:-1])))
    return s


def strip_tags(s: str) -> str:
    s = SCRIPT_RE.sub(" ", s)
    s = STYLE_RE.sub(" ", s)
    s = COMMENT_RE.sub(" ", s)
    s = re.sub(r"<br\s*/?>", " ", s, flags=re.I)
    s = TAG_RE.sub(" ", s)
    return WS_RE.sub(" ", decode_entities(s)).strip()


def pick(text: str, pattern: str, group: int = 1) -> str:
    m = re.search(pattern, text)
    return m.group(group) if m and len(m.groups()) >= group else ""


def pick_all(text: str, pattern: str, group: int = 1, limit: int = 500) -> List[str]:
    out: List[str] = []
    for m in re.finditer(pattern, text):
        if len(out) >= limit:
            break
        out.append(m.group(group) if len(m.groups()) >= group else m.group(0))
    return out


def attr(tag: str, name: str) -> str:
    m = re.search(name + r'\s*=\s*"([^"]*)"', tag) or re.search(name + r"\s*=\s*'([^']*)'", tag)
    return decode_entities(m.group(1)) if m else ""


def abs_url(base: str, url: str) -> str:
    u = (url or "").strip()
    if not u:
        return ""
    if u.startswith("http://") or u.startswith("https://"):
        return u
    if u.startswith("//"):
        return "https:" + u
    if u.startswith("/"):
        return base + u
    return base + "/" + u


def origin_of(url: str) -> str:
    m = re.match(r"^(https?://[^/]+)", url or "")
    return m.group(1) if m else ""


def is_noise(text: str) -> bool:
    if len(text) < 8:
        return True
    if any(k in text for k in NOISE_KEYS):
        return True
    if text.startswith("http") and " " not in text:
        return True
    return False


def json_ld(html: str) -> List[Dict[str, Any]]:
    out: List[Dict[str, Any]] = []
    for blob in pick_all(html, r'<script[^>]+application/ld\+json[^>]*>([\s\S]*?)</script>', 1, 8):
        try:
            data = json.loads(blob.strip())
        except Exception:  # noqa: BLE001
            continue
        for item in data if isinstance(data, list) else [data]:
            if isinstance(item, dict):
                out.append(item)
    return out


# --------------------------------------------------------------------------
# 列表页（首页 / 频道 / 搜索 / 标签）
# --------------------------------------------------------------------------
def parse_pagination(html: str) -> Dict[str, Any]:
    m = re.search(r'<ul[^>]*class="page-navigator"[^>]*>([\s\S]*?)</ul>', html)
    if not m:
        m = re.search(r'class="page-navigator"[^>]*>([\s\S]*?)</ul>', html)
    block = m.group(1) if m else ""
    numbers = [int(x) for x in re.findall(r'<li[^>]*>\s*<a[^>]*href="[^"]*?/(\d+)/"[^>]*>', block)]
    return {
        "next": pick(block, r'<li class="next">\s*<a[^>]*href="([^"]+)"'),
        "prev": pick(block, r'<li class="prev">\s*<a[^>]*href="([^"]+)"'),
        "active": pick(block, r'<li class="active">\s*<a[^>]*href="([^"]+)"'),
        "last_page": max(numbers) if numbers else 0,
        "total_pages_hint": (max(numbers) if numbers else 0),
    }


def parse_list(html: str, base: str) -> Dict[str, Any]:
    items: List[Dict[str, Any]] = []
    dropped: List[Dict[str, Any]] = []
    seen: set = set()
    cards = 0
    ads = 0
    for art in pick_all(html, r"<article\b[\s\S]*?</article>", 0, 400):
        head = art[:400]
        if "ad-item" in head:
            ads += 1
            continue
        cards += 1
        link = pick(art, r'<meta itemprop="url mainEntityOfPage" content="([^"]+)"')
        if not link:
            dropped.append({"reason": "no-meta-url", "head": head[:120]})
            continue
        pid = pick(link, r"/archives/(\d+)")
        if not pid or pid in seen:
            continue
        seen.add(pid)

        title_html = pick(art, r'<h2[^>]*class="post-card-title"[^>]*>([\s\S]*?)</h2>')
        if not title_html:
            title_html = pick(art, r"<h2[^>]*>([\s\S]*?)</h2>")
        cut = title_html.find('<div class="wrap"')
        if cut >= 0:
            title_html = title_html[:cut]
        title = strip_tags(title_html)

        cover = pick(art, r"loadBannerDirect\('([^']+)'")
        if not cover:
            cover = pick(art, r'loadBannerDirect\("([^"]+)"')
        if not cover:
            cover = pick(art, r'data-bg="([^"]+)"')

        info = pick(art, r'<div class="post-card-info">([\s\S]*?)</div>')
        author = pick(info, r'itemprop="author"[^>]*>([\s\S]*?)</span>').replace("•", "").strip()
        author_meta = pick(art, r'itemscope itemprop="author"[\s\S]{0,200}?<meta itemprop="name" content="([^"]*)"')
        date_iso = pick(art, r'itemprop="datePublished" content="([^"]+)"')
        date_text = pick(info, r'itemprop="datePublished"[^>]*>([\s\S]*?)</span>').replace("•", "").strip()
        date_modified = pick(art, r'itemprop="dateModified" content="([^"]+)"')
        cats_raw = pick_all(info, r"<span>([^<]+)</span>", 1, 8)
        categories = cats_raw[-1].strip() if cats_raw else ""
        cat_list = [c.strip() for c in re.split(r"[,，/]", categories) if c.strip()]
        badge = pick(art, r'<span class="wraps">([^<]*)</span>').strip()
        mask_cls = pick(art, r'<div class="(post-card-mask[^"]*)"')

        if not title and not date_iso:
            dropped.append({"id": pid, "reason": "no-title-no-date", "author": author_meta})
            continue

        items.append({
            "id": pid,
            "url": abs_url(base, link),
            "path": link,
            "title": title or "未命名内容",
            "cover": abs_url(base, cover),
            "cover_raw": cover,
            "author": author or author_meta or "每日大赛",
            "author_meta": author_meta,
            "date_text": date_text,
            "date_iso": date_iso,
            "date_modified": date_modified,
            "categories": categories,
            "category_list": cat_list,
            "badge": badge,
            "mask_class": mask_cls,
        })
    return {
        "kind": "list",
        "base": base,
        "counts": {"cards": cards, "ads": ads, "items": len(items), "dropped": len(dropped)},
        "pagination": parse_pagination(html),
        "dropped": dropped[:8],
        "items": items,
    }


def parse_search(html: str, base: str, keyword: str) -> Dict[str, Any]:
    data = parse_list(html, base)
    data["kind"] = "search"
    data["keyword"] = keyword
    data["keyword_enc"] = urllib.parse.quote(keyword)
    h1 = strip_tags(pick(html, r"<h1[^>]*>([\s\S]*?)</h1>"))
    data["heading"] = h1
    data["empty"] = bool(
        re.search(r'class="post-title no-content"', html)
        or "没有找到内容" in html
        or (data["counts"]["items"] == 0)
    )
    # 站点会把搜索词小写化、去掉空格，h1 里能看到归一化结果
    data["keyword_normalized"] = pick(h1, r"包含关键字\s*(.+?)\s*的文章") or ""
    return data


# --------------------------------------------------------------------------
# 详情页
# --------------------------------------------------------------------------
def parse_dplayer(html: str, base: str) -> List[Dict[str, Any]]:
    videos: List[Dict[str, Any]] = []
    for m in re.finditer(r'<div class="dplayer"([^>]*)>', html):
        tag = m.group(1)
        # data-config 就在同一个开标签里；个别模板会放到紧随其后的兄弟节点
        cfg_raw = pick(tag, r"data-config='([\s\S]*?)'") or pick(tag, r'data-config="([\s\S]*?)"')
        if not cfg_raw:
            cfg_raw = pick(html[m.end(): m.end() + 2000], r"data-config='([\s\S]*?)'") or \
                      pick(html[m.end(): m.end() + 2000], r'data-config="([\s\S]*?)"')
        cfg: Dict[str, Any] = {}
        if cfg_raw:
            try:
                cfg = json.loads(cfg_raw)
            except Exception:  # noqa: BLE001 - 非法 JSON 时退回正则
                cfg = {}
        video = cfg.get("video") or {}
        url = video.get("url") or ""
        if not url and cfg_raw:
            url = pick(cfg_raw, r'"video"\s*:\s*\{[^}]*?"url"\s*:\s*"([^"]+)"')
            if not url:
                url = pick(cfg_raw, r'"url"\s*:\s*"(https?:[^"]+\.m3u8[^"]*)"')
        url = url.replace("\\/", "/")
        videos.append({
            "video_id": attr(tag, "data-video_id"),
            "video_title": attr(tag, "data-video_title"),
            "type_name": attr(tag, "data-video_type_name"),
            "tag_key": attr(tag, "data-video_tag_key"),
            "tag_name": attr(tag, "data-video_tag_name"),
            "url": url,
            "hls": video.get("type") or ("hls" if ".m3u8" in url else ""),
            "host": origin_of(url),
            "has_config": bool(cfg_raw),
            "config_keys": sorted(cfg.keys()) if cfg else [],
            "h265": len(cfg.get("video_h265") or []) if isinstance(cfg, dict) else 0,
            "ads_in_config": len(cfg.get("video_player_ads") or []) if isinstance(cfg, dict) else 0,
            "auth_key_exp": (int(m2.group(1)) if (m2 := re.search(r"auth_key=(\d+)-", url)) else 0),
        })
    return videos


def parse_detail(html: str, base: str, url: str = "") -> Dict[str, Any]:
    title = strip_tags(pick(html, r"<h1[^>]*>([\s\S]*?)</h1>"))
    ld = json_ld(html)
    blog = next((x for x in ld if x.get("@type") == "BlogPosting"), {})
    vid_ld = blog.get("video") or {}

    cfg_all = pick_all(html, r"data-config='([\s\S]*?)'", 1, 4)
    first_cfg = cfg_all[0] if cfg_all else ""

    body_start = html.find('itemprop="articleBody"')
    body_end = html.find('<div class="tags"', body_start if body_start >= 0 else 0)
    body = html[body_start:body_end] if body_start >= 0 and body_end > body_start else html[body_start:]
    body = SCRIPT_RE.sub("", body)
    body = STYLE_RE.sub("", body)
    body = re.sub(r'<div class="article-ads-btn"[\s\S]*?</div>', "", body)
    body = re.sub(r'<div class="article-download"[\s\S]*?</div>', "", body)
    body = re.sub(r"<video[\s\S]*?</video>", "", body, flags=re.I)
    body = re.sub(r"<iframe[\s\S]*?</iframe>", "", body, flags=re.I)
    tabs_at = body.find('<div class="content-tabs"')
    if tabs_at > 0:
        body = body[:tabs_at]

    refs: List[Dict[str, Any]] = []
    for m in re.finditer(r"<img[^>]*>", body, re.I):
        tag = m.group(0)
        src = attr(tag, "data-xkrkllgl") or attr(tag, "data-src") or attr(tag, "src")
        if src and "/usr/plugins/" not in src and "zw.png" not in src:
            refs.append({"pos": m.start(), "kind": "image", "src": abs_url(base, src),
                         "raw": src, "alt": attr(tag, "alt")})
    for m in re.finditer(r"<p[^>]*>([\s\S]*?)</p>", body):
        text = strip_tags(m.group(1))
        if text:
            refs.append({"pos": m.start(), "kind": "text", "text": text, "noise": is_noise(text)})
    refs.sort(key=lambda r: r["pos"])

    blocks = []
    for r in refs:
        if r["kind"] == "image":
            blocks.append({"kind": "image", "src": r["src"], "raw": r["raw"], "alt": r.get("alt", "")})
        else:
            blocks.append({"kind": "text", "text": r["text"], "noise": r["noise"]})

    tag_block = pick(html, r'class="keywords[^"]*"[^>]*>([\s\S]*?)</div>')
    tags = [strip_tags(x) for x in pick_all(tag_block, r"<a[^>]*>([^<]+)</a>", 1, 30)]
    tags = [t for t in tags if t]

    images = [b["src"] for b in blocks if b["kind"] == "image"]
    paragraphs = [b["text"] for b in blocks if b["kind"] == "text"]
    noise_paras = [b["text"] for b in blocks if b["kind"] == "text" and b["noise"]]

    duration_raw = str(vid_ld.get("duration") or pick(html, r'"duration"\s*:\s*"(PT[^"]+)"'))
    return {
        "kind": "detail",
        "base": base,
        "url": url,
        "id": pick(url or blog.get("@id", ""), r"/archives/(\d+)") or pick(html, r"/archives/(\d+)/"),
        "title": title,
        "canonical": pick(html, r'<link rel="canonical" href="([^"]+)"'),
        "og_title": pick(html, r'<meta property="og:title" content="([^"]+)"'),
        "og_image": pick(html, r'<meta property="og:image" content="([^"]+)"'),
        "author": (blog.get("author") or {}).get("name") or
                  pick(html, r'"author"[\s\S]{0,120}?"name"\s*:\s*"([^"]+)"'),
        "date_iso": blog.get("datePublished") or pick(html, r'"datePublished"\s*:\s*"([^"]+)"'),
        "date_modified": blog.get("dateModified") or "",
        "duration": duration_raw,
        "duration_seconds": (lambda s: (int(m.group(1)) * 60 + int(m.group(2))) if (m := re.search(r"PT(\d+)M(\d+)S", s)) else 0)(duration_raw),
        "section": blog.get("articleSection") or pick(html, r'"articleSection"\s*:\s*"([^"]+)"'),
        "keywords_ld": blog.get("keywords") or "",
        "tags": tags,
        "videos": parse_dplayer(html, base),
        "first_config_len": len(first_cfg),
        "images": images,
        "image_count": len(images),
        "blocks": blocks[:200],
        "paragraphs": paragraphs,
        "noise_paragraphs": noise_paras,
        "has_content_tabs": "content-tabs" in html,
        "has_related_block": bool(re.search(r"相关推荐|相关文章|猜你喜欢|热门推荐", html)),
        "ads": {
            "ad_domains": sorted({d for d in AD_HOSTS if d in html}),
            "ad_articles": html.count('class="ad-item"'),
            "article_ads_btn": html.count("article-ads-btn"),
            "download_cta": html.count("article-download"),
        },
        "body_len": len(body),
    }


# --------------------------------------------------------------------------
# 线路页（网关 → JS 跳转 → Base64 → lineAry/backupLine）
# --------------------------------------------------------------------------
def parse_route_page(html: str) -> Dict[str, Any]:
    text = html
    b64 = pick(html, r"([A-Za-z0-9+/=]{500,})")
    decoded = ""
    if len(b64) > 100:
        try:
            decoded = base64.b64decode(b64 + "=" * (-len(b64) % 4)).decode("utf-8", "ignore")
        except Exception:  # noqa: BLE001
            decoded = ""
    if decoded:
        text = decoded
    main = pick(text, r"lineAry[\s\S]{0,320}?'\.([a-z0-9]+\.[a-z]{2,})'")
    backup = pick(text, r"backupLine[\s\S]{0,320}?'\.([a-z0-9]+\.[a-z]{2,})'")
    words = pick(text, r"words\s*=\s*'([a-z,]+)'")
    return {
        "kind": "route",
        "base64_len": len(b64),
        "decoded_len": len(decoded),
        "lineAry_suffix": main,
        "backupLine_suffix": backup,
        "word_count": len(words.split(",")) if words else 0,
        "word_sample": words.split(",")[:6] if words else [],
        "has_baseTime": "baseTime" in text,
        "has_aff_code": "aff_code" in text,
        "candidates_main": ["https://actual." + main, "https://adviser." + main] if main else [],
        "candidates_backup": ["https://bear." + backup] if backup else [],
        "contact_lines": pick_all(text, r'"name":"([^"]+)","url":"([^"]+)"', 1, 8),
    }


def resolve_route(http: Http) -> Dict[str, Any]:
    """走官方入口 → JS 跳转页 → 3 条线路中转页，返回可用内容域。"""
    result: Dict[str, Any] = {"kind": "route", "steps": [], "bases": []}
    page_html = ""
    for gw in GATEWAYS:
        resp = http.get(gw + "/", follow=False)
        if resp is None:
            result["steps"].append({"url": gw, "status": None, "note": "network error"})
            continue
        html = body_of(resp)
        jump = pick(html, r'href="(https?://[^"]+)"')
        result["steps"].append({"url": gw, "status": resp.status, "bytes": len(html), "jump": jump})
        if jump:
            resp2 = http.get(jump, follow=False)
            if resp2 is not None:
                page_html = body_of(resp2)
                result["steps"].append({"url": jump, "status": resp2.status, "bytes": len(page_html)})
                break
        if "lineAry" in html or len(html) > 5000:
            page_html = html
            break
    if not page_html:
        result["error"] = "no transit page"
        return result
    result.update(parse_route_page(page_html))
    cands = list(result.get("candidates_main", [])) + list(result.get("candidates_backup", []))
    for cand in cands:
        resp = http.get(cand + "/", follow=True)
        if resp is None:
            result.setdefault("probe", []).append({"candidate": cand, "ok": False})
            continue
        html = body_of(resp)
        ok = "post-card-container" in html or 'itemprop="articleBody"' in html
        item = {"candidate": cand, "status": resp.status, "final": resp.url, "ok": ok,
                "articles": html.count("<article")}
        result.setdefault("probe", []).append(item)
        if ok and resp.url:
            base = origin_of(resp.url)
            if base and base not in result["bases"]:
                result["bases"].append(base)
    return result


# --------------------------------------------------------------------------
# 类型嗅探
# --------------------------------------------------------------------------
def sniff(html: str, url: str) -> str:
    if "lineAry" in html and len(html) < 120000:
        return "route"
    if 'itemprop="articleBody"' in html or 'class="dplayer' in html:
        return "detail"
    if "/search/" in url:
        return "search"
    if "<article" in html:
        return "list"
    return "list"


# --------------------------------------------------------------------------
# CLI
# --------------------------------------------------------------------------
def build_argparser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        description="每日大赛站点结构化探针（Scrapling 静态 Fetcher）",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="示例见 tools/scrapling/README.md",
    )
    p.add_argument("--url", help="目标 URL（list/detail/search 必需；route 可省略）")
    p.add_argument("--type", default="auto", choices=["auto", "list", "detail", "search", "route"],
                   help="解析类型，默认 auto 嗅探")
    p.add_argument("--keyword", help="--type search 时的关键词（自动 URL 编码）")
    p.add_argument("--site", default=DEFAULT_BASE, help=f"内容域 origin，默认 {DEFAULT_BASE}")
    p.add_argument("--page", type=int, default=0, help="列表分页：>1 时拼 /page/N/ 或 /category/<slug>/N/")
    p.add_argument("--json", action="store_true", help="只输出 JSON")
    p.add_argument("--save", metavar="DIR", help="把原始 HTML 存到该目录（仅文本，不抓媒体）")
    p.add_argument("--timeout", type=float, default=30.0)
    p.add_argument("--retries", type=int, default=2)
    p.add_argument("--ua", default=UA, help="覆盖 User-Agent")
    p.add_argument("--no-stealth", action="store_true", help="关闭 scrapling 指纹化请求头")
    p.add_argument("--proxy", help="显式代理，如 http://127.0.0.1:7890")
    p.add_argument("--clash", action="store_true", help="使用本机 Clash 代理 127.0.0.1:7890")
    p.add_argument("--resolve", action="store_true", help="先解析线路，输出可用内容域后再抓取")
    return p


def save_html(directory: str, name: str, html: str) -> str:
    d = Path(directory)
    d.mkdir(parents=True, exist_ok=True)
    path = d / name
    path.write_text(html, encoding="utf-8")
    return str(path)


def main(argv: Optional[List[str]] = None) -> int:
    args = build_argparser().parse_args(argv)
    proxy = args.proxy or (CLASH_PROXY if args.clash else os.environ.get("HTTPS_PROXY")
                          or os.environ.get("https_proxy") or None)
    http = Http(timeout=args.timeout, retries=args.retries, proxy=proxy,
                ua=args.ua, stealth=not args.no_stealth)
    t0 = time.time()
    payload: Dict[str, Any] = {"generated_at": time.strftime("%Y-%m-%dT%H:%M:%S%z")}

    if args.type == "route" or (args.resolve and not args.url):
        route = resolve_route(http)
        payload.update(route)
        if route.get("bases") and not args.url:
            payload["suggest_base"] = route["bases"][0]
        if args.save and route.get("bases"):
            args.site = route["bases"][0]
        if not args.url:
            return emit(payload, args)

    url = args.url
    if args.type == "search" and args.keyword and (not url or "/search/" not in url):
        url = f"{args.site.rstrip('/')}/search/{urllib.parse.quote(args.keyword)}/"
    if not url:
        if args.type == "search" and args.keyword:
            url = f"{args.site.rstrip('/')}/search/{urllib.parse.quote(args.keyword)}/"
        elif args.page > 1:
            url = f"{args.site.rstrip('/')}/page/{args.page}/"
        else:
            url = args.site.rstrip("/") + "/"

    resp = http.get(url, follow=True)
    if resp is None:
        payload.update({"kind": "error", "url": url, "errors": http.errors})
        return emit(payload, args, code=1)
    html = body_of(resp)
    base = origin_of(resp.url) or args.site
    ptype = sniff(html, resp.url) if args.type == "auto" else args.type

    if ptype == "route":
        payload.update(parse_route_page(html))
    elif ptype == "detail":
        payload.update(parse_detail(html, base, resp.url))
    elif ptype == "search":
        kw = args.keyword or urllib.parse.unquote(pick(resp.url, r"/search/([^/]+)/") or "")
        payload.update(parse_search(html, base, kw))
    else:
        payload.update(parse_list(html, base))

    payload["fetch"] = {
        "requested": url,
        "final_url": resp.url,
        "status": resp.status,
        "bytes": len(html),
        "redirects": len(getattr(resp, "history", []) or []),
        "elapsed_s": round(time.time() - t0, 2),
        "proxy": proxy or "",
        "calls": http.calls,
        "errors": http.errors,
    }
    if args.save:
        name = re.sub(r"[^A-Za-z0-9._-]+", "_", urllib.parse.urlparse(resp.url).path.strip("/")) or "index"
        payload["saved"] = save_html(args.save, f"{ptype}_{name}.html", html)
    return emit(payload, args)


def emit(payload: Dict[str, Any], args: argparse.Namespace, code: int = 0) -> int:
    if args.json:
        print(json.dumps(payload, ensure_ascii=False, indent=2))
        return code
    kind = payload.get("kind")
    print(f"# type={kind} url={payload.get('fetch', {}).get('final_url', payload.get('url', ''))}")
    if kind == "list" or kind == "search":
        c = payload.get("counts", {})
        print(f"# cards={c.get('cards')} ads={c.get('ads')} items={c.get('items')} dropped={c.get('dropped')}")
        pg = payload.get("pagination", {})
        print(f"# pagination next={pg.get('next')} last={pg.get('last_page')}")
        if kind == "search":
            print(f"# keyword={payload.get('keyword')!r} normalized={payload.get('keyword_normalized')!r} empty={payload.get('empty')}")
        for it in payload.get("items", [])[:10]:
            print(f"  [{it['id']}] {it['title'][:46]!s:<46} | {it['author']:<6} | {it['date_text']:<16} | {it['categories']} | {it['badge']}")
        if payload.get("dropped"):
            print("  dropped:", payload["dropped"])
    elif kind == "detail":
        print(f"# title={payload.get('title', '')[:70]}")
        print(f"# author={payload.get('author')} date={payload.get('date_iso')} duration={payload.get('duration')} section={payload.get('section')}")
        print(f"# canonical={payload.get('canonical')}")
        print(f"# videos={len(payload.get('videos', []))} images={payload.get('image_count')} paragraphs={len(payload.get('paragraphs', []))} noise={len(payload.get('noise_paragraphs', []))}")
        for v in payload.get("videos", []):
            print(f"  video {v['video_id']} host={v['host']} hls={v['hls']} url={v['url'][:90]}")
        print(f"  tags={payload.get('tags')}")
        print(f"  ads={payload.get('ads')}")
    elif kind == "route":
        print(f"# main={payload.get('lineAry_suffix')} backup={payload.get('backupLine_suffix')} words={payload.get('word_count')}")
        for st in payload.get("steps", []):
            print("  step", st)
        for pr in payload.get("probe", []):
            print("  probe", pr)
        print("  bases:", payload.get("bases"))
    else:
        print(json.dumps(payload, ensure_ascii=False, indent=2)[:2000])
    if payload.get("fetch"):
        print("# fetch:", json.dumps(payload["fetch"], ensure_ascii=False))
    return code


if __name__ == "__main__":
    sys.exit(main())
