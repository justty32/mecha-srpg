"""Root-authorized single-character official supplement for the existing name 凪."""
from pathlib import Path
import hashlib
import json
import re
import urllib.request

ROOT = Path(__file__).resolve().parents[3]
DEST = ROOT / 'assets/ui/fonts'
CSS_URL = 'https://fonts.googleapis.com/css2?family=Noto+Sans+JP:wght@400&text=%E5%87%AA'
LICENSE = 'https://raw.githubusercontent.com/google/fonts/main/ofl/notosansjp/OFL.txt'
PREFIX = 'https://fonts.gstatic.com/s/notosansjp/'
MICRO = 'https://fonts.gstatic.com/l/font?kit=-F6jfjtqLzI2JPCgQBnw7HFyzSD-AsregP8VFBEj757A1VG4Eg&skey=72472b0eb8793570&v=v57'
CAP = 100_000
UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'


class Redirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, request, response, code, message, headers, url):
        if url not in [CSS_URL, LICENSE, MICRO] and not url.startswith(PREFIX):
            raise RuntimeError('Redirect outside root-approved font endpoints')
        return super().redirect_request(request, response, code, message, headers, url)


def fetch(url, name, font_file=False):
    if url not in [CSS_URL, LICENSE, MICRO] and not url.startswith(PREFIX):
        raise RuntimeError('Font URL outside exact authorization: ' + url)
    opener = urllib.request.build_opener(Redirects())
    with opener.open(urllib.request.Request(url, headers={'User-Agent': UA}), timeout=30) as response:
        data = response.read(CAP)
        if len(data) >= CAP or response.read(1):
            raise RuntimeError('Official single-character supplement exceeds 100KB gate')
        content_type = response.headers.get('Content-Type', '')
    if font_file:
        extensions = {b'wOF2': '.woff2', b'wOFF': '.woff', b'OTTO': '.otf', b'\x00\x01\x00\x00': '.ttf', b'true': '.ttf'}
        if data[:4] not in extensions:
            raise RuntimeError('Unrecognized official font magic: ' + repr(data[:4]))
        name += extensions[data[:4]]
    path = DEST / name
    with path.open('xb') as target:
        target.write(data)
    return dict(file=name, url=url, bytes=len(data), sha256=hashlib.sha256(data).hexdigest(), content_type=content_type)


def main():
    existing = DEST / 'source-jp.css'
    data = existing.read_bytes()
    css = dict(file=existing.name, url=CSS_URL, bytes=len(data), sha256=hashlib.sha256(data).hexdigest())
    text = (DEST / css['file']).read_text(encoding='utf-8')
    urls = list(dict.fromkeys(re.findall(r'src:\s*url\(([^)]+)\)', text)))
    if len(urls) != 1 or not (urls[0].startswith(PREFIX) or urls[0] == MICRO):
        raise RuntimeError('Official response needs explicit root approval for URL: ' + str(urls))
    font = fetch(urls[0], 'noto-sans-jp-nagi', True)
    license_info = fetch(LICENSE, 'OFL-JP.txt')
    value = dict(font=font, css=css, license=license_info)
    (DEST / 'jp-download.json').write_text(json.dumps(value, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps(value, ensure_ascii=False))


if __name__ == '__main__':
    main()
