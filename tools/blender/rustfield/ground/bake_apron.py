"""Generate a packed PBR decal for the frozen Container Port review. Distances in metres."""
from __future__ import annotations

import argparse
import math
from pathlib import Path
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

TILE = 16.0
FONT = Path(__file__).resolve().parents[4] / "art/barlow/BarlowCondensed-Black.ttf"


def transform(x, z, yaw=0.0):
    """Map local X/Z into the port's gantry coordinates using Godot's Y rotation."""
    c, s = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    return lambda u, v: (x + u * c + v * s, z + v * c - u * s)


def texture(size=3072):
    if size < 512 or size > 4096:
        raise ValueError("Choose a mask size from 512 to 4096")
    rng = random.Random(20417)
    generator = np.random.default_rng(508)
    scale = size / TILE

    def pixel(p):
        return tuple(round((v + TILE / 2) * scale) for v in p)

    def layer():
        return Image.new("L", (size, size))

    def rect(draw, pos, x, y, w, h, opacity):
        draw.polygon([pixel(pos(x + i * w, y + j * h)) for i, j in (
            (-.5, -.5), (-.5, .5), (.5, .5), (.5, -.5))], fill=opacity)

    def stroke(draw, path, width, opacity):
        draw.line(list(map(pixel, path)), width=max(1, round(width * scale)), fill=opacity, joint="curve")

    def pool(draw, pos, a, b, alpha):
        # The angular harmonics give the lobes of a spill a common direction.
        phases = [rng.uniform(0, 2 * math.pi) for _ in range(3)]
        points = []
        for j in range(74):
            t = j * math.tau / 74
            r = rng.uniform(.93, 1.07) + sum(v * math.cos(freq * t + p)
                    for freq, v, p in zip((3, 5, 9), (.19, .13, .095), phases))
            points.append(pixel(pos(a * r * math.cos(t), b * r * math.sin(t))))
        draw.polygon(points, fill=alpha)

    # Soft dirt accumulates at the closed corners and under the vehicle's contact patches.
    dirt, tracks, paint, oil, oxide = [layer() for _ in range(5)]
    dust = ImageDraw.Draw(dirt)
    marks = ImageDraw.Draw(tracks)
    lines = ImageDraw.Draw(paint)
    wet = ImageDraw.Draw(oil)
    rust = ImageDraw.Draw(oxide)
    box = transform(2.63, 2.83, -121)
    lift = transform(-1.89, -1.16, 132)
    rect(dust, box, 0, 0, 2.62, 6.25, 190)
    rect(dust, lift, 0, -.21, 1.55, 3.12, 160)
    rect(dust, lift, 0, 1.8, 1.44, 1.28, 155)
    for side in (-1, 1):
        for end in (-1, 1):
            x, z = box(1.24 * side, 3.04 * end)
            pool(rust, transform(x, z, -121), .47, .47, rng.randint(100, 192))
            pool(dust, transform(x, z), .39, .36, 175)
            stroke(lines, [box(1.5 * side, 2.64 * end), box(1.5 * side, 3.42 * end),
                           box(.77 * side, 3.42 * end)], .103, 245)
        for j in range(-3, 4):
            rect(lines, box, 1.52 * side, .74 * j, .058, .36, 183)
    # Forklift tread pitch is circumference divided by lug count. Front and rear differ.
    for sign in (-1, 1):
        for axle, center, width, radius, lugs, length in (
                (-1.014, .619, .312, .354, 22, 5.6), (.91, .669, .338, .46, 26, 7.4)):
            pitch = math.tau * radius / lugs
            curve = []
            for i in range(int(length / pitch)):
                t = pitch * i
                bend = max(0, t + min(0, -axle - 1.0))
                u = sign * center + .044 * bend ** 2
                turn = math.atan(.088 * bend)
                pt = lift(u, axle - t)
                curve.append(pt)
                lug = transform(*pt, 132 - math.degrees(turn))
                opacity = int(rng.uniform(90, 174) * (1 - .45 * t / length))
                for a in (-1, 1):
                    marks.polygon([pixel(lug(b * a * width, d * pitch)) for b, d in
                                   ((.018, -.28), (.422, -.04), (.422, .55), (.018, .28))], opacity)
            stroke(dust, curve, width * .97, 89)
            rect(marks, lift, sign * center, axle, width, .26, 222)
    # A broken diagonal keep-clear line and two old curved tyre sweeps cross the apron.
    lane = transform(0, -4.23, 11)
    rect(lines, lane, .0, 0, 14.8, .109, 192)
    for i in range(15):
        rect(lines, lane, -6.8 + .94 * i, -.18, .34, .038, 134)
    for i in range(6):
        u = -4.26 - .47 * i
        stroke(lines, [lane(u, .11), lane(u - .95, 1.07)], .156, 210)
    for slide in (.0, 1.66):
        for offset, weight in ((-.069, 64), (.0, 50), (.075, 75)):
            path = [(x, -5.37 - slide + .053 * (x + 2.4) ** 2 + offset)
                    for x in np.linspace(-8.1, 7.94, 100)]
            stroke(marks, path, .057, weight)
    # Stencil on the camera side of the freight bay, facing outward along its long edge.
    stamp = Image.new("L", (round(2.2 * scale), round(.51 * scale)))
    tag = ImageDraw.Draw(stamp)
    tag.text((stamp.width // 2, stamp.height // 2), "C  /  17", font=ImageFont.truetype(
        str(FONT), round(.57 * scale)), fill=250, anchor="mm")
    tag.line((0, stamp.height * .61, stamp.width, stamp.height * .61), fill=0, width=max(1, int(.018 * scale)))
    stamp = stamp.rotate(149, Image.Resampling.BICUBIC, expand=True)
    px, py = pixel(box(-1.97, .4))
    paint.paste(255, (px - stamp.width // 2, py - stamp.height // 2), stamp)
    # Hydraulic oil spreads outward along the pavement, surrounded by finer spots.
    for x, z, a, b, angle in [(-1.27, -2.21, .5, .27, 37), (-2.58, -1.2, .35, .19, 68),
                                (2.24, .36, .38, .12, 19), (3.42, -2.63, .23, .14, 120)]:
        pivot = transform(x, z, angle)
        pool(dust, pivot, a * 1.36, b * 1.7, 125)
        pool(wet, pivot, a, b, 223)
        for _ in range(33):
            dx, dz = rng.gauss(0, a * 1.46), rng.gauss(0, b * 1.36)
            r = rng.uniform(.006, .048)
            pool(wet, transform(*pivot(dx, dz)), r, r * .76, rng.randrange(110, 247))
    # Failing slab joints. Separate fine branches and the dusty ploughed-out edges.
    for x in (-5.56, -.87, 3.82):
        stroke(marks, [(x, -8), (x, 8)], .017, 113)
    for z in (-6.94, -2.29, 2.36, 7.01):
        stroke(marks, [(-8, z), (8, z)], .014, 128)
    for _ in range(34):
        x, z = rng.choice([-5.56, -.87, 3.82]), rng.uniform(-7.3, 7.3)
        d = rng.uniform(0, math.tau)
        for i in range(rng.randint(5, 23)):
            end = x + math.cos(d) * rng.uniform(.03, .2), z + math.sin(d) * rng.uniform(.03, .2)
            stroke(marks, [(x, z), end], max(.003, .018 - .00087 * i), rng.randrange(95, 186))
            if rng.uniform(0, 1) < .19:
                stroke(marks, [(x, z), (x + .12 * math.cos(d + 1.1), z + .12 * math.sin(d + 1.1))], .005, 132)
            d += rng.uniform(-.69, .69)
            x, z = end

    def noise(n):
        field = generator.random((n, n), dtype=np.float32)
        return np.asarray(Image.fromarray(field).resize((size, size), Image.Resampling.BICUBIC))

    def values(im, blur=0):
        if blur:
            im = im.filter(ImageFilter.GaussianBlur(blur * scale))
        return np.asarray(im, dtype=np.float32) / 255

    large = noise(57)
    grain = noise(size)
    abrasion = noise(420) * .32 + grain * .32 + large * .20 + noise(116) * .16
    edge = np.minimum(1, np.maximum(0, (1.0 - np.abs(np.linspace(-1, 1, size, dtype=np.float32))) * 6.0))
    fade = edge[None, :] * edge[:, None]

    def pack(channel):
        return Image.fromarray(np.clip(channel * fade * 255, 0, 255).astype(np.uint8))

    smooth = values(dirt, .18)
    dust_mask = pack((smooth * .77 + values(tracks) * .88) * (.34 + abrasion * 1.22))
    paint_mask = pack(values(paint) * np.clip((abrasion - .332) * 4.8, 0, 1))
    oil_mask = pack((values(oil) * .72 + values(oil, .048) * .28) * (.76 + .38 * grain))
    rust_mask = pack(values(oxide, .05) * np.clip((abrasion - .29) * 4.1, 0, 1))
    return Image.merge("RGBA", (dust_mask, paint_mask, oil_mask, rust_mask))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--size", default=3072, type=int)
    args = parser.parse_args()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    texture(args.size).save(args.out)
