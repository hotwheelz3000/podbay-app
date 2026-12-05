#!/usr/bin/env python3
"""Download the site's largest icon and save it as a 1024x1024 PNG app icon.

Looks at the page's <link rel="icon"/"apple-touch-icon"> tags, its web app manifest
and the usual /apple-touch-icon.png and /favicon.ico, then keeps the biggest image.
Resizing uses macOS `sips`. On any failure the committed icon is left as it is.
Also saves the page's HTML to site/ so the run can keep it for reference.

Usage: python3 scripts/fetch-site-icon.py <site URL> <output PNG>
"""
import html.parser
import json
import os
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request

SITE, OUT = sys.argv[1], sys.argv[2]
UA = ("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 "
      "(KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1")


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=20) as resp:
        return resp.read()


class Links(html.parser.HTMLParser):
    def __init__(self):
        super().__init__()
        self.icons, self.manifest = [], None

    def handle_starttag(self, tag, attrs):
        if tag != "link":
            return
        a = dict(attrs)
        rel = (a.get("rel") or "").lower()
        href = a.get("href")
        if not href:
            return
        if "icon" in rel:
            self.icons.append(href)
        elif "manifest" in rel:
            self.manifest = href


def pixel_width(path):
    out = subprocess.run(["sips", "-g", "pixelWidth", path], capture_output=True, text=True).stdout
    for line in out.splitlines():
        if "pixelWidth" in line:
            return int(line.split()[-1])
    return 0


def pixel_height(path):
    out = subprocess.run(["sips", "-g", "pixelHeight", path], capture_output=True, text=True).stdout
    for line in out.splitlines():
        if "pixelHeight" in line:
            return int(line.split()[-1])
    return 0


def print_nav(page):
    """Log the page's header/nav markup, to check what the app's tab bar will pick up."""
    import re
    text = page.decode("utf-8", "replace")
    for tag in ("header", "nav"):
        for match in re.finditer(rf"<{tag}\b.*?</{tag}>", text, re.S | re.I):
            print(f"--- <{tag}> ---")
            print(match.group(0)[:3000])
    links = re.findall(r'<a\b[^>]*href="(/[^"]*)"[^>]*>(.*?)</a>', text, re.S | re.I)
    print("--- first links ---")
    for href, inner in links[:40]:
        print(href, "|", re.sub(r"<[^>]+>", " ", inner).strip()[:60])


def main():
    candidates = []
    try:
        page = get(SITE)
        os.makedirs("site", exist_ok=True)
        with open("site/index.html", "wb") as f:
            f.write(page)
        print_nav(page)
        parser = Links()
        parser.feed(page.decode("utf-8", "replace"))
        candidates += [urllib.parse.urljoin(SITE, h) for h in parser.icons]
        if parser.manifest:
            murl = urllib.parse.urljoin(SITE, parser.manifest)
            manifest = json.loads(get(murl))
            candidates += [urllib.parse.urljoin(murl, i["src"]) for i in manifest.get("icons", []) if i.get("src")]
    except Exception as err:  # noqa: BLE001
        print(f"::warning::Could not read {SITE}: {err}")
    candidates += [urllib.parse.urljoin(SITE, p) for p in
                   ("/apple-touch-icon.png", "/apple-touch-icon-precomposed.png", "/favicon.ico")]

    best, best_width = None, 0
    tmp = tempfile.mkdtemp()
    for i, url in enumerate(dict.fromkeys(candidates)):
        if url.lower().endswith(".svg"):
            continue
        try:
            data = get(url)
        except Exception as err:  # noqa: BLE001
            print(f"skip {url}: {err}")
            continue
        raw = os.path.join(tmp, f"icon{i}")
        with open(raw, "wb") as f:
            f.write(data)
        png = raw + ".png"
        if subprocess.run(["sips", "-s", "format", "png", raw, "--out", png], capture_output=True).returncode != 0:
            print(f"skip {url}: not an image sips can read")
            continue
        width = pixel_width(png)
        print(f"{url}: {width}px")
        # The favicon set is square; skip logos and maskable (padded) versions.
        name = url.lower()
        if width != pixel_height(png) or "logo" in name or "maskable" in name:
            continue
        if width > best_width:
            best, best_width = png, width

    if not best:
        print("::warning::No site icon found; keeping the committed icon.")
        return 0
    subprocess.run(["sips", "-z", "1024", "1024", best, "--out", OUT], check=True, capture_output=True)
    print(f"Icon: {best_width}px source scaled to 1024px -> {OUT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
