"""從既有 Node 24.16 發行檔抽出正式 ICU 78.3 資料；開發時重現用。"""
import argparse
import base64
import hashlib
import mmap
from pathlib import Path
import struct
import textwrap
import zlib

DEST = Path(__file__).resolve().parents[4] / "game/core/collation"
PINNED = {
    "root": "22e8a8ae4b3291ead304290ca73c5facc4e8c330e21ebf5b2437dbe8b2fd93e0",
    "stroke": "f52f493f2d0354e06be367ca0f3ead1e7ef1a4286d092cf1be7a03ae09b3854c",
    "nfc": "7a81553e2c498e2f729d2b90bf2231e35f134faa505214001aaefa1ff4401c91",
}


def u16(data, offset):
    return struct.unpack_from("<H", data, offset)[0]


def u32(data, offset):
    return struct.unpack_from("<I", data, offset)[0]


def bundle_table(data, base, ref):
    assert ref >> 28 == 2
    start = base + 4 * (ref & 0x0fffffff)
    count = u16(data, start)
    values = start + 2 * ((count + 2) & ~1)
    result = {}
    for i in range(count):
        key = base + u16(data, start + 2 + 2 * i)
        result[data[key:data.find(b"\0", key)].decode()] = u32(data, values + 4 * i)
    return result


def extract(data):
    header = data.find(b"CmnD") - 12
    assert data[header + 2:header + 4] == b"\xda\x27"
    base = header + u16(data, header)
    entries = []
    for i in range(u32(data, base)):
        name, offset = struct.unpack_from("<II", data, base + 4 + 8 * i)
        key = base + name
        entries.append((data[key:data.find(b"\0", key)].decode(), base + offset))
    positions = {k: (p, q) for (k, p), (_, q) in zip(entries, entries[1:])}
    start, end = positions["icudt78l/coll/ucadata.icu"]
    yield "root", start, data[start:end]
    start, end = positions["icudt78l/coll/zh.res"]
    base = start + u16(data, start)
    ref = u32(data, base)
    for key in ("collations", "stroke", "%%CollationBin"):
        ref = bundle_table(data, base, ref)[key]
    assert ref >> 28 == 1
    start = base + 4 * (ref & 0x0fffffff)
    length = u32(data, start)
    yield "stroke", start + 4, data[start + 4:start + 4 + length]


def materialize(name, start, resource):
    if name == "nfc":
        raw = resource
    else:
        assert resource[12:17] == b"UCol\x05"
        raw = resource[u16(resource, 0):]
    digest = hashlib.sha256(raw).hexdigest()
    if digest != PINNED[name]:
        raise ValueError(f"ICU source changed: {name} {digest}")
    encoded = base64.b64encode(zlib.compress(raw, 9)).decode()
    text = ('[gd_resource type="Resource" format=3]\n\n[resource]\n'
            f'metadata/length = {len(raw)}\nmetadata/data = PackedByteArray("{encoded}")\n')
    (DEST / f"{name}.tres").write_text(text, encoding="ascii", newline="\n")
    print(f"{name} offset={start} resource={len(resource)} bytes={len(raw)} sha256={digest}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("node", type=Path)
    args = parser.parse_args()
    DEST.mkdir(parents=True, exist_ok=True)
    with args.node.open("rb") as source, mmap.mmap(source.fileno(), 0, access=mmap.ACCESS_READ) as data:
        for name, start, section in extract(data):
            materialize(name, start, section)
        # ICU 將 canonical NFC 正式陣列編譯進程式。固定自同版 norm2_nfc_data.h 的四個陣列。
        ranges = [(54415808, 88), (54415904, 3776), (54419680, 16324), (54399920, 15836)]
        materialize("nfc", ranges, b"".join(data[p:p + n] for p, n in ranges))
    license_text = args.node.with_name("LICENSE").read_text(encoding="utf8")
    notice = license_text.split("- ICU, located at deps/icu-small, is licensed as follows:", 1)[1]
    notice = textwrap.dedent(notice.split('"""', 2)[1]).strip()
    (DEST / "LICENSE-ICU.txt").write_text(notice + "\n", encoding="utf8", newline="\n")


if __name__ == "__main__":
    main()
