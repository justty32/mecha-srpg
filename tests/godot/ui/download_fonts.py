"""Root-authorized official Unicode font shards; no package installs or binary slicing."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import re
import sys
import threading
import urllib.request

ROOT = Path(__file__).resolve().parents[3]
DEST = ROOT / 'assets/ui/fonts'
CSS = ROOT / '.godot-tools/portable-font-css-modern.txt'
LICENSE = 'https://raw.githubusercontent.com/google/fonts/main/ofl/notosanstc/OFL.txt'
PREFIX = 'https://fonts.gstatic.com/s/notosanstc/v40/'
CAP = 999_999
LOCK = threading.Lock()
TOTAL = 0


class OfficialRedirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, response, code, message, headers, new_url):
        if not (new_url.startswith(PREFIX) or new_url == LICENSE):
            raise RuntimeError('Redirect outside explicit official authorization')
        return super().redirect_request(request, response, code, message, headers, new_url)


def fetch(url, path):
    global TOTAL
    if not (url.startswith(PREFIX) and url.endswith('.woff2') or url == LICENSE):
        raise RuntimeError('URL outside root authorization')
    if path.exists():
        raise RuntimeError('Refusing to overwrite existing download: ' + path.name)
    digest = hashlib.sha256()
    length = 0
    opener = urllib.request.build_opener(OfficialRedirects())
    with opener.open(url, timeout=30) as response, path.open('xb') as target:
        declared = response.headers.get('Content-Length')
        if declared and int(declared) > CAP:
            raise RuntimeError('Declared font exceeds per-file gate')
        while block := response.read(65536):
            if length + len(block) > CAP:
                raise RuntimeError('Font exceeds per-file gate; partial file retained')
            with LOCK:
                if TOTAL + len(block) > 10_000_000:
                    raise RuntimeError('Font budget exceeds reserved gate; stop before total UI 12MB')
                TOTAL += len(block)
            target.write(block)
            digest.update(block)
            length += len(block)
    return dict(bytes=length, sha256=digest.hexdigest())


def main():
    DEST.mkdir(parents=True, exist_ok=True)
    source = CSS.read_text(encoding='utf-8')
    shards = {}
    for block in re.findall(r'@font-face\s*\{(.*?)\}', source, re.S):
        match = re.search(r'src:\s*url\(([^)]+)\)', block)
        ranges = re.search(r'unicode-range:\s*([^;]+)', block)
        if not match or not ranges:
            raise RuntimeError('Malformed official font CSS')
        url = match[1]
        shards.setdefault(url, []).append(ranges[1].strip())
    if len(shards) != 108:
        raise RuntimeError('Expected exactly 108 root-reviewed Unicode shards')
    rows = []
    with ThreadPoolExecutor(max_workers=3) as pool:
        pending = []
        for index, (url, ranges) in enumerate(shards.items()):
            path = DEST / ('noto-sans-tc-%03d.woff2' % index)
            pending.append((dict(id=str(index), file=path.name, url=url,
                                 unicode_ranges=ranges), pool.submit(fetch, url, path)))
        for row, future in pending:
            row.update(future.result())
            rows.append(row)
    license_info = fetch(LICENSE, DEST / 'OFL.txt')
    (DEST / 'source.css').write_bytes(CSS.read_bytes())
    manifest = DEST / 'manifest.json'
    if manifest.exists():
        raise RuntimeError('Refusing to overwrite manifest')
    manifest.write_text(json.dumps(dict(contract='wf-table/1', source='README.md', extracted='2026-12-08',
                                       columns=['id', 'file', 'url', 'unicode_ranges', 'bytes', 'sha256'],
                                       license=dict(url=LICENSE, **license_info), rows=[])), encoding='utf-8')
    sys.path.insert(0, str(ROOT / 'wf/tools'))
    from tabledb import load
    table = load(str(manifest))
    for row in rows:
        table.add(row)
    table.save()
    print(json.dumps(dict(shards=len(rows), bytes=sum(row['bytes'] for row in rows),
                          largest=max(row['bytes'] for row in rows), license=license_info), ensure_ascii=False))


if __name__ == '__main__':
    main()
