"""Prepare masks for 96px MobileNet. Run from the Flutter root."""
import hashlib
import io
from pathlib import Path
import sys
import numpy as np
import pyarrow.parquet as pq
from PIL import Image, ImageOps

root, shard, dest = map(Path, sys.argv[1:4])
rng = np.random.default_rng(2901)
images, masks, valid = [], [], []
size = (96, 96)


def add(im, mask, hold):
    images.append(np.asarray(im.resize(size)))
    masks.append(np.asarray(mask.resize((24, 24), Image.Resampling.BOX)))
    valid.append(hold)


def photo(path):
    with Image.open(path) as im:
        return ImageOps.fit(ImageOps.exif_transpose(im).convert("RGB"), size)


for row in Path("tool/camera/training.sha256").read_text().splitlines():
    sha, name = row.split()
    if hashlib.sha256((root / name).read_bytes()).hexdigest() != sha:
        raise ValueError(name)

# Match the image split used by the frame classifier.
split = np.random.default_rng(21122026)
objects, skin = [sorted((root / d).glob("*.jpg")) for d in ("objects", "pad")]
for paths in (objects, skin):
    split.shuffle(paths)
    assert len(paths) == 300
yy, xx = np.mgrid[:96, :96]
for i, (a, b) in enumerate(zip(objects, skin)):
    bg, patch = photo(a), photo(b)
    hold = i < 60
    add(bg, Image.new("L", size, 0), hold)
    add(patch, Image.new("L", size, 255), hold)
    for radius in (20, 32, 49):
        cx, cy = rng.integers(12, 84, 2)
        ry = radius * rng.uniform(.65, 1.4)
        m = ((xx-cx)/radius)**2 + ((yy-cy)/ry)**2 < 1
        mask = Image.fromarray(m.astype("uint8") * 255)
        add(Image.composite(patch, bg, mask), mask, hold)
print("weak labels and composites", len(images), flush=True)

# Body-part masks are proxies for exposed skin. Preserve exact crop alignment.
for i, row in enumerate(pq.ParquetFile(shard).iter_batches(64)):
    if i == 24:
        break
    for sample in row.to_pylist():
        im = Image.open(io.BytesIO(sample["image"]["bytes"])).convert("RGB")
        labels = np.asarray(Image.open(io.BytesIO(sample["mask"]["bytes"])))
        m = (labels >= 11) & (labels <= 15)
        y, x = np.nonzero(m)
        if len(x) < 200:
            continue
        mask = Image.fromarray(m.astype("uint8") * 255)
        side = int(rng.uniform(.18, .98)*min(im.size))
        k = rng.integers(len(x))
        x0 = int(np.clip(x[k]-side*rng.uniform(.1,.9),0,im.width-side))
        y0 = int(np.clip(y[k]-side*rng.uniform(.1,.9),0,im.height-side))
        box = x0, y0, x0+side, y0+side
        add(im.crop(box), mask.crop(box), i < 4)
print(len(images), sum(valid), flush=True)
np.savez(dest, x=images, y=masks, valid=valid)
