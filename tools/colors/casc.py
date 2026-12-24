"""Minimal read-only reader for a local World of Warcraft install (CASC storage).

    storage = Casc(r"d:/World of Warcraft", "wow")     # or "wowf" for WoW Forever
    data = storage.read(file_data_id)                  # bytes, or None if not installed / encrypted

Only opens files for reading; never writes to the game folder and never uses the network.
"""
import bisect
import os
import struct
import zlib

import numpy as np

LOCALE_EN_US = 0x2
CONTENT_LOW_VIOLENCE = 0x80
CONTENT_ALTERNATE = 0x1  # Forever and Classic Era list a second version of many textures; the game installs only the plain one
CONTENT_NO_NAME_HASH = 0x10000000


class Missing(Exception):
    """The data is not in the local install (or is encrypted)."""


def blte(data):
    if data[:4] != b"BLTE":
        raise Missing("not BLTE")
    header = struct.unpack_from(">I", data, 4)[0]
    if header == 0:
        return _chunk(data[8:])
    count = int.from_bytes(data[9:12], "big")
    pos, out = header, []
    for i in range(count):
        size = struct.unpack_from(">I", data, 12 + i * 24)[0]
        out.append(_chunk(data[pos:pos + size]))
        pos += size
    return b"".join(out)


def _chunk(chunk):
    mode = chunk[:1]
    if mode == b"N":
        return chunk[1:]
    if mode == b"Z":
        return zlib.decompress(chunk[1:])
    if mode == b"F":
        return blte(chunk[1:])
    raise Missing("encrypted" if mode == b"E" else "unknown chunk")


class Casc:
    def __init__(self, install, product):
        self.data = os.path.join(install, "Data", "data")
        self.files = {}
        self._load_indices()
        info = self._build_info(install, product)
        self.version = info["Version"]
        config = self._config(install, info["Build Key"])
        self._load_encoding(self._read_ekey(bytes.fromhex(config["encoding"].split()[1])))
        self._load_root(self.read_ckey(bytes.fromhex(config["root"].split()[0])))

    @staticmethod
    def _build_info(install, product):
        with open(os.path.join(install, ".build.info"), encoding="utf-8") as f:
            rows = [line.rstrip("\n").split("|") for line in f if line.strip()]
        names = [c.split("!")[0] for c in rows[0]]
        for row in rows[1:]:
            entry = dict(zip(names, row))
            if entry.get("Product") == product:
                return entry
        raise SystemExit("product %r is not installed in %s" % (product, install))

    @staticmethod
    def _config(install, key):
        path = os.path.join(install, "Data", "config", key[:2], key[2:4], key)
        with open(path, encoding="utf-8") as f:
            return dict(line.strip().split(" = ", 1) for line in f if " = " in line)

    # Local index: first 9 bytes of the encoding key -> archive, offset, size.
    def _load_indices(self):
        newest = {}
        for name in os.listdir(self.data):
            if name.endswith(".idx"):
                bucket = name[:2]
                newest[bucket] = max(newest.get(bucket, ""), name)
        self.index = {}
        for name in newest.values():
            with open(os.path.join(self.data, name), "rb") as f:
                raw = f.read()
            start = (8 + struct.unpack_from("<I", raw, 0)[0] + 15) & ~15
            size = struct.unpack_from("<I", raw, start)[0]
            pos = start + 8
            for p in range(pos, pos + size - 17, 18):
                self.index.setdefault(raw[p:p + 9], raw[p + 9:p + 18])

    def _read_ekey(self, ekey):
        entry = self.index.get(ekey[:9])
        if entry is None:
            raise Missing("not installed")
        packed = int.from_bytes(entry[:5], "big")
        size = struct.unpack("<I", entry[5:])[0]
        archive = packed >> 30
        f = self.files.get(archive)
        if f is None:
            f = self.files[archive] = open(os.path.join(self.data, "data.%03d" % archive), "rb")
        f.seek((packed & 0x3FFFFFFF) + 30)
        return blte(f.read(size - 30))

    # Encoding table: content key -> encoding key (pages sorted by content key).
    def _load_encoding(self, raw):
        ckey_len, page_kb, page_count = raw[3], struct.unpack_from(">H", raw, 5)[0], struct.unpack_from(">I", raw, 9)[0]
        spec_size = struct.unpack_from(">I", raw, 18)[0]
        assert raw[:2] == b"EN" and ckey_len == 16
        pos = 22 + spec_size
        self.page_first = [raw[pos + i * 32:pos + i * 32 + 16] for i in range(page_count)]
        self.pages_at, self.page_size, self.encoding = pos + page_count * 32, page_kb * 1024, raw

    def ekeys(self, ckey):
        page = bisect.bisect_right(self.page_first, ckey) - 1
        if page < 0:
            return []
        pos = self.pages_at + page * self.page_size
        end = pos + self.page_size
        raw = self.encoding
        while pos < end and raw[pos]:
            count = raw[pos]
            if raw[pos + 6:pos + 22] == ckey:
                return [raw[pos + 22 + i * 16:pos + 38 + i * 16] for i in range(count)]
            pos += 22 + count * 16
        return []

    def read_ckey(self, ckey):
        error = Missing("no encoding entry")
        for ekey in self.ekeys(ckey):
            try:
                return self._read_ekey(ekey)
            except Missing as e:
                error = e
        raise error

    # Root file: FileDataID -> content key.
    def _load_root(self, raw):
        assert raw[:4] == b"TSFM"
        header, version = struct.unpack_from("<II", raw, 4)
        pos = header
        self.root, self.alternate = {}, {}
        while pos < len(raw):
            if version == 2:
                count, locale, a, b, c = struct.unpack_from("<IIIIB", raw, pos)
                content = a | b | (c << 17)
                pos += 17
            else:
                count, content, locale = struct.unpack_from("<III", raw, pos)
                pos += 12
            ids = np.cumsum(np.frombuffer(raw, "<i4", count, pos).astype(np.int64) + 1) - 1
            pos += 4 * count
            keys = pos
            pos += 16 * count
            if not content & CONTENT_NO_NAME_HASH:
                pos += 8 * count
            if not locale & LOCALE_EN_US or content & CONTENT_LOW_VIOLENCE:
                continue
            target = self.alternate if content & CONTENT_ALTERNATE else self.root
            for i, file_id in enumerate(ids.tolist()):
                target.setdefault(file_id, raw[keys + i * 16:keys + i * 16 + 16])

    def read(self, file_id):
        for table in (self.root, self.alternate):
            ckey = table.get(file_id)
            if ckey:
                try:
                    return self.read_ckey(ckey)
                except (Missing, zlib.error, struct.error, OSError):
                    pass
        return None
