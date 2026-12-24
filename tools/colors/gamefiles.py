"""Decoders for the two game file formats the color generator needs: BLP textures (one small mip
level) and M2 models + their skins (which part of a texture an item really shows)."""
import struct

import numpy as np


# --- BLP -------------------------------------------------------------------------------------------

def _dxt(data, w, h, kind):
    """kind: 1, 3 or 5. Returns uint8 RGBA (h, w, 4)."""
    bw, bh = max(1, (w + 3) // 4), max(1, (h + 3) // 4)
    n, size = bw * bh, 8 if kind == 1 else 16
    if len(data) < n * size:
        return None
    blocks = np.frombuffer(data, np.uint8, n * size).reshape(n, size)
    color = blocks[:, -8:]
    c = color[:, :4].copy().view("<u2").astype(np.int32)
    rgb = np.stack([(c >> 11) * 255 // 31, ((c >> 5) & 63) * 255 // 63, (c & 31) * 255 // 31], -1)  # n,2,3
    pal = np.zeros((n, 4, 4), np.int32)
    pal[..., 3] = 255
    pal[:, 0, :3], pal[:, 1, :3] = rgb[:, 0], rgb[:, 1]
    four = np.ones(n, bool) if kind != 1 else c[:, 0] > c[:, 1]
    a, b = rgb[:, 0], rgb[:, 1]
    pal[:, 2, :3] = np.where(four[:, None], (2 * a + b) // 3, (a + b) // 2)
    pal[:, 3, :3] = np.where(four[:, None], (a + 2 * b) // 3, 0)
    if kind == 1:
        pal[:, 3, 3] = np.where(four, 255, 0)
    bits = color[:, 4:].copy().view("<u4")[:, 0]
    idx = (bits[:, None] >> (2 * np.arange(16, dtype=np.uint32))) & 3
    out = np.take_along_axis(pal, idx[..., None].astype(np.int64), 1)  # n,16,4
    if kind == 3:
        raw = blocks[:, :8].copy().view("<u8")[:, 0]
        out[..., 3] = ((raw[:, None] >> (4 * np.arange(16, dtype=np.uint64))) & np.uint64(15)).astype(np.int32) * 17
    elif kind == 5:
        raw = blocks[:, :8].copy().view("<u8")[:, 0]
        a0, a1 = blocks[:, 0].astype(np.int32), blocks[:, 1].astype(np.int32)
        table = np.zeros((n, 8), np.int32)
        table[:, 0], table[:, 1] = a0, a1
        eight = a0 > a1
        for i in range(1, 7):
            five = (a0 * (5 - i) + a1 * i) // 5 if i < 5 else np.full(n, 0 if i == 5 else 255)
            table[:, i + 1] = np.where(eight, (a0 * (7 - i) + a1 * i) // 7, five)
        ai = ((raw[:, None] >> (np.uint64(16) + 3 * np.arange(16, dtype=np.uint64))) & np.uint64(7)).astype(np.int64)
        out[..., 3] = np.take_along_axis(table, ai, 1)
    img = out.reshape(bh, bw, 4, 4, 4).transpose(0, 2, 1, 3, 4).reshape(bh * 4, bw * 4, 4)
    return img[:h, :w].astype(np.uint8)


def decode_blp(data, max_side=256):
    """The largest mip level whose longest side is <= max_side, as uint8 RGBA, or None."""
    if not data or data[:4] != b"BLP2" or len(data) < 1172:
        return None
    encoding, alpha_depth, alpha_kind, _ = data[8:12]
    width, height = struct.unpack_from("<II", data, 12)
    offsets = struct.unpack_from("<16I", data, 20)
    sizes = struct.unpack_from("<16I", data, 84)
    level = 0
    while (max(width, height) >> level) > max_side and level < 15 and sizes[level + 1]:
        level += 1
    w, h = max(1, width >> level), max(1, height >> level)
    raw = data[offsets[level]:offsets[level] + sizes[level]]
    if encoding == 2:
        kind = 1 if alpha_kind not in (1, 7) or alpha_depth <= 1 else 3 if alpha_kind == 1 else 5
        img = _dxt(raw, w, h, kind)
        if img is not None and alpha_depth == 0:
            img[..., 3] = 255
        return img
    if encoding == 1:
        palette = np.frombuffer(data, np.uint8, 1024, 148).reshape(256, 4)
        n = w * h
        if len(raw) < n:
            return None
        img = palette[np.frombuffer(raw, np.uint8, n)][:, [2, 1, 0, 3]].copy()
        img[:, 3] = 255
        rest = np.frombuffer(raw, np.uint8, offset=n)
        if alpha_depth == 8 and len(rest) >= n:
            img[:, 3] = rest[:n]
        elif alpha_depth == 4 and len(rest) * 2 >= n:
            img[:, 3] = (np.stack([rest & 15, rest >> 4], 1).reshape(-1)[:n]) * 17
        elif alpha_depth == 1 and len(rest) * 8 >= n:
            img[:, 3] = np.unpackbits(rest, bitorder="little")[:n] * 255
        return img.reshape(h, w, 4)
    if encoding in (3, 4) and len(raw) >= w * h * 4:
        img = np.frombuffer(raw, np.uint8, w * h * 4).reshape(h, w, 4)[..., [2, 1, 0, 3]].copy()
        if alpha_depth == 0:
            img[..., 3] = 255
        return img
    return None


# --- M2 --------------------------------------------------------------------------------------------

class Model:
    """textures: [(type, file_id)]; parts: [(geoset id, texture index, blend mode, uv (n,3,2), area (n,))]"""

    def __init__(self, data, read):
        self.textures, self.parts = [], []
        skins, tex_ids, md = [], [], None
        if data[:4] == b"MD20":
            md = data
        pos = 0
        while md is None or pos:
            if pos + 8 > len(data):
                break
            tag, size = data[pos:pos + 4], struct.unpack_from("<I", data, pos + 4)[0]
            body = data[pos + 8:pos + 8 + size]
            if tag == b"MD21":
                md = body
            elif tag == b"SFID":
                skins = np.frombuffer(body, "<u4", len(body) // 4).tolist()
            elif tag == b"TXID":
                tex_ids = np.frombuffer(body, "<u4", len(body) // 4).tolist()
            pos += 8 + size
        if md is None or not skins:
            return

        def array(offset):
            return struct.unpack_from("<II", md, offset)

        n, at = array(0x50)
        for i in range(n):
            kind = struct.unpack_from("<I", md, at + i * 16)[0]
            self.textures.append((kind, tex_ids[i] if i < len(tex_ids) else 0))
        n, at = array(0x3C)
        if not n:
            return
        verts = np.frombuffer(md, np.dtype([("p", "<f4", 3), ("b", "u1", 8), ("n", "<f4", 3), ("uv", "<f4", 2), ("uv2", "<f4", 2)]), n, at)
        n, at = array(0x70)
        materials = np.frombuffer(md, "<u2", n * 2, at).reshape(-1, 2)
        n, at = array(0x80)
        lookup = np.frombuffer(md, "<u2", n, at)

        skin = read(skins[0])
        if not skin or skin[:4] != b"SKIN":
            return
        head = struct.unpack_from("<10I", skin, 4)
        local = np.frombuffer(skin, "<u2", head[0], head[1])
        index = np.frombuffer(skin, "<u2", head[2], head[3])
        tri = local[index[:len(index) // 3 * 3]].reshape(-1, 3)
        submeshes = np.frombuffer(skin, "<u2", head[6] * 24, head[7]).reshape(-1, 24)
        batches = np.frombuffer(skin, "<u2", head[8] * 12, head[9]).reshape(-1, 12)
        for b in batches:
            sub = submeshes[b[2]]
            start = (int(sub[4]) + (int(sub[1]) << 16)) // 3
            faces = tri[start:start + int(sub[5]) // 3]
            if not len(faces) or int(b[8]) >= len(lookup):
                continue
            tex = int(lookup[b[8]])
            if tex >= len(self.textures):
                continue
            p = verts["p"][faces]
            area = np.linalg.norm(np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]), axis=1) / 2
            blend = int(materials[b[5]][1]) if int(b[5]) < len(materials) else 0
            self.parts.append((int(sub[0]), tex, blend, verts["uv"][faces], area))
