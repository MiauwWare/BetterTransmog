"""Works out the dominant colors of one item appearance from the game's own models and textures."""
import csv
import os
from collections import defaultdict
from functools import lru_cache

import numpy as np

from casc import Casc
from gamefiles import Model, decode_blp

COLORS = 3  # dominant colors kept per appearance

# Body texture sections (painted on the character): rough visible area, in square yards.
SECTION_AREA = {0: .35, 1: .30, 2: .15, 3: .50, 4: .25, 5: .60, 6: .50, 7: .20}

# Armor models are often shared by a whole set: which geoset groups belong to a slot, and which of the
# display's AttachmentGeosetGroup values picks the variant. Keyed by ItemAppearance.DisplayType.
GEOSETS = {
    0: ((27, 0), (21, 1)), 1: ((26, 0),), 2: ((8, 0), (10, 1)), 3: ((8, 0), (10, 1), (13, 2), (22, 3), (28, 4)),
    4: ((18, 0),), 5: ((11, 0), (9, 1), (13, 2)), 6: ((5, 0), (20, 1)), 8: ((4, 0), (23, 1)), 9: ((15, 0),),
    10: ((12, 0),),
}


# --- OKLab (Bjorn Ottosson, public domain) ------------------------------------------------------------

M1 = np.array([[.4122214708, .5363325363, .0514459929], [.2119034982, .6806995451, .1073969566],
               [.0883024619, .2817188376, .6299787005]])
M2 = np.array([[.2104542553, .7936177850, -.0040720468], [1.9779984951, -2.4285922050, .4505937099],
               [.0259040371, .7827717662, -.8086757660]])


def to_oklab(rgb):
    c = np.asarray(rgb, np.float64) / 255
    c = np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
    return np.cbrt(c @ M1.T) @ M2.T


def to_rgb(lab):
    c = ((np.asarray(lab) @ np.linalg.inv(M2).T) ** 3) @ np.linalg.inv(M1).T
    c = np.clip(c, 0, 1)
    c = np.where(c <= .0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - .055)
    return np.clip(np.round(c * 255), 0, 255).astype(int)


def dominant(rgb, weight):
    """Weighted clustering in OKLab -> [(r, g, b, share)], biggest first. Shares sum to 1."""
    # Group equal-ish colors first: a few hundred bins instead of thousands of samples.
    key = (rgb >> 3).astype(np.int64) @ np.array([1024, 32, 1])
    keys, inverse = np.unique(key, return_inverse=True)
    w = np.bincount(inverse, weight, len(keys))
    mean = np.stack([np.bincount(inverse, weight * rgb[:, i], len(keys)) for i in range(3)], 1) / np.maximum(w, 1e-12)[:, None]
    lab = to_oklab(mean)
    chroma = np.hypot(lab[:, 1], lab[:, 2])
    # Painted shadows are nearly black on every item and do not read as a color; vivid parts do.
    w = w * (.15 + .85 * np.clip((lab[:, 0] - .12) / .2, 0, 1)) * (1 + 4 * np.minimum(chroma, .25))
    # k-means from farthest-point seeds (deterministic); lightness matters less than hue.
    space = lab * np.array([.7, 1.5, 1.5])
    centers = [space[np.argmax(w)]]
    for _ in range(5):
        d = np.min([((space - c) ** 2).sum(1) for c in centers], 0)
        if d.max() < 1e-4:
            break
        centers.append(space[np.argmax(d * w)])
    centers = np.array(centers)
    for _ in range(12):
        group = ((space[:, None] - centers[None]) ** 2).sum(2).argmin(1)
        total = np.bincount(group, w, len(centers))
        keep = total > 0
        moved = np.stack([np.bincount(group, w * space[:, i], len(centers)) for i in range(3)], 1)[keep] / total[keep][:, None]
        if len(moved) == len(centers) and np.abs(moved - centers).max() < 1e-4:
            break
        centers = moved
    group = ((space[:, None] - centers[None]) ** 2).sum(2).argmin(1)
    total = np.bincount(group, w, len(centers))
    clusters = [[total[i], centers[i]] for i in range(len(centers)) if total[i] > 0]
    # Merge clusters that look alike.
    while len(clusters) > 1:
        best = min(((np.linalg.norm(clusters[i][1] - clusters[j][1]), i, j)
                    for i in range(len(clusters)) for j in range(i)), key=lambda x: x[0])
        if best[0] > .09 and len(clusters) <= COLORS + 2:
            break
        _, i, j = best
        a, b = clusters[i], clusters[j]
        merged = [a[0] + b[0], (a[0] * a[1] + b[0] * b[1]) / (a[0] + b[0])]
        clusters = [c for k, c in enumerate(clusters) if k not in (i, j)] + [merged]
    clusters.sort(key=lambda c: -c[0])
    whole = sum(c[0] for c in clusters)
    clusters = [c for c in clusters[:COLORS] if c[0] >= .08 * whole]
    whole = sum(c[0] for c in clusters)
    return [tuple(to_rgb(c[1] / np.array([.7, 1.5, 1.5])).tolist()) + (c[0] / whole,) for c in clusters]


def _flat(img):
    """The pixels of a whole texture (about 64 x 64 of them). Pure white areas are unpainted canvas."""
    step = max(1, max(img.shape[:2]) // 64)
    px = img[::step, ::step].reshape(-1, 4).copy()
    blank = (px[:, :3] >= 254).all(1)
    if blank.mean() < .5:
        px[blank, 3] = 0
    return px


# --- Tables + textures -----------------------------------------------------------------------------

class Extractor:
    def __init__(self, install, product, csv_dir):
        self.casc = Casc(install, product)
        self.build = self.casc.version
        self.csv_dir = csv_dir
        self._load_tables()
        self.texture = lru_cache(256)(self._texture)
        self.model = lru_cache(256)(self._model)

    def _table(self, name):
        with open(os.path.join(self.csv_dir, "%s_%s.csv" % (name, self.build)), encoding="utf-8", newline="") as f:
            for row in csv.DictReader(f):
                yield {k: int(v) if v.lstrip("-").isdigit() else 0 for k, v in row.items()}

    def _load_tables(self):
        used = {r["ItemAppearanceID"] for r in self._table("ItemModifiedAppearance")}
        self.appearances = {r["ID"]: (r["ItemDisplayInfoID"], r["DisplayType"]) for r in self._table("ItemAppearance")
                            if r["ID"] in used and r["ItemDisplayInfoID"]}
        shown = {d for d, _ in self.appearances.values()}
        self.display = {r["ID"]: r for r in self._table("ItemDisplayInfo") if r["ID"] in shown}
        self.body, self.skins = defaultdict(list), defaultdict(dict)
        for r in self._table("ItemDisplayInfoMaterialRes"):
            if r["ItemDisplayInfoID"] in shown:
                self.body[r["ItemDisplayInfoID"]].append((r["ComponentSection"], r["MaterialResourcesID"]))
        for r in self._table("ItemDisplayInfoModelMatRes"):
            if r["ItemDisplayInfoID"] in shown:
                self.skins[r["ItemDisplayInfoID"]][(r["ModelIndex"], r["TextureType"])] = r["MaterialResourcesID"]
        # Files made for one gender / race / class: prefer the general or male human one, always the same.
        def rank(name):
            order = {}
            for r in self._table(name):
                order[r["ID"]] = ((r["RaceID"] not in (0, 1)) * 4 + (r["GenderIndex"] == 1) * 2
                                  + (r["ClassID"] != 0) + (r.get("PositionIndex", -1) == 1) * .5)
            return order
        texture_rank, model_rank = rank("ComponentTextureFileData"), rank("ComponentModelFileData")
        self.materials, self.models = defaultdict(list), defaultdict(list)
        for r in self._table("TextureFileData"):
            if r["UsageType"] == 0:
                self.materials[r["MaterialResourcesID"]].append((texture_rank.get(r["FileDataID"], 0), r["FileDataID"]))
        for r in self._table("ModelFileData"):
            if r["ModelResourcesID"]:
                self.models[r["ModelResourcesID"]].append((model_rank.get(r["FileDataID"], 0), r["FileDataID"]))
        for table in (self.materials, self.models):
            for files in table.values():
                files.sort()

    def _texture(self, file_id):
        return decode_blp(self.casc.read(file_id))

    def _model(self, file_id):
        data = self.casc.read(file_id)
        return Model(data, self.casc.read) if data else None

    def _first(self, files, load):
        for _, file_id in files[:4]:
            result = load(file_id)
            if result is not None:
                return result

    # -> rgb (n, 3) uint8, weight (n,), or None when the game's data does not lead to a texture.
    def samples(self, display_id, display_type):
        info = self.display.get(display_id)
        if not info:
            return None
        out = []
        for section, material in self.body.get(display_id, ()):
            img = self._first(self.materials.get(material, ()), self.texture)
            if img is None or section not in SECTION_AREA:
                continue
            px = _flat(img)
            out.append((px[:, :3], px[:, 3] / 255 * SECTION_AREA[section] / len(px)))
        for i in (0, 1):
            files = self.models.get(info["ModelResourcesID_%d" % i])
            model = files and self._first(files, self.model)
            skins = {t: m for (index, t), m in self.skins.get(display_id, {}).items() if index == i}
            if info["ModelMaterialResourcesID_%d" % i]:
                skins.setdefault(2, info["ModelMaterialResourcesID_%d" % i])
            if model and model.parts:
                out += self._model_samples(model, skins, info, display_type)
            elif skins and not (files and out):
                # No model (cloaks) or one we cannot read: the whole texture counts.
                img = self._first(self.materials.get(skins.get(2, 0), ()), self.texture)
                if img is not None:
                    px = _flat(img)
                    out.append((px[:, :3], px[:, 3] / 255 / len(px)))
        if not out:
            return None
        rgb, weight = np.concatenate([o[0] for o in out]), np.concatenate([o[1] for o in out])
        keep = weight > 1e-7
        if keep.sum() < 8:
            return None
        return rgb[keep], weight[keep] / weight[keep].sum()

    def _model_samples(self, model, skins, info, display_type):
        parts = model.parts
        ids = {p[0] for p in parts}
        groups = GEOSETS.get(display_type, ())
        if groups and any(g >= 100 for g in ids):
            wanted = {group * 100 + 1 + info["AttachmentGeosetGroup_%d" % k] for group, k in groups}
            chosen = [p for p in parts if p[0] in wanted]
            if not chosen:
                numbers = {group for group, _ in groups}
                chosen = [p for p in parts if p[0] // 100 in numbers]
            # Geoset 0 is always shown.
            parts = [p for p in parts if p[0] == 0] + chosen or parts
        out = []
        # Glow layers (additive blending) only count when there is nothing else.
        for layers in ([p for p in parts if p[2] < 3], [p for p in parts if p[2] >= 3]):
            for _, tex, blend, uv, area in layers:
                kind, file_id = model.textures[tex]
                if kind == 0:
                    img = self.texture(file_id) if file_id else None
                else:
                    img = self._first(self.materials.get(skins.get(kind, 0), ()), self.texture)
                if img is None or area.sum() <= 0:
                    continue
                n = min(3000, max(400, len(area) * 4))
                rng = np.random.default_rng(1)
                face = np.searchsorted(np.cumsum(area) / area.sum(), rng.random(n)).clip(0, len(area) - 1)
                a, b = rng.random(n), rng.random(n)
                flip = a + b > 1
                a, b = np.where(flip, 1 - a, a), np.where(flip, 1 - b, b)
                t = uv[face]
                p = np.nan_to_num(t[:, 0] * (1 - a - b)[:, None] + t[:, 1] * a[:, None] + t[:, 2] * b[:, None])
                h, w = img.shape[:2]
                px = img[(np.mod(p[:, 1], 1) * h).astype(int).clip(0, h - 1), (np.mod(p[:, 0], 1) * w).astype(int).clip(0, w - 1)]
                # Flames, auras and other see-through layers count less than the item itself.
                alpha = np.ones(n) if blend == 0 else (px[:, 3] >= 128) * 1. if blend == 1 else px[:, 3] / 255 * .35
                out.append((px[:, :3], alpha * area.sum() / n))
            if out:
                break
        return out

    def colors(self, appearance_id):
        found = self.samples(*self.appearances[appearance_id])
        return dominant(*found) if found else None
