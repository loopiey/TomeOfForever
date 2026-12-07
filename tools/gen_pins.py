#!/usr/bin/env python3
"""Draw TOF's own textures (64x64 TGA, 32-bit).

    python tools/gen_pins.py

Media/Pins, the world map: circle.tga is a small dot with a thick dark ring (41% of the texture) and halo.tga the
flat light disk drawn behind it, untinted (the look of Questie's pfQuest-style nodes); quest.tga "!" and questEnd.tga "?" quest marks; area.tga a soft patch for the "areas" style (many run
together into a region); glow.tga the soft ring shown on hover.
Media/Icons, the lists: dot.tga (a mob), ring.tga (around an elite or rare mob: gold or silver) with disc.tga, an
unoutlined fill, under it so the color runs right up to the ring, bag.tga (a vendor) with bagTie.tga, its rope, drawn over it in another color.
All white with a dark outline: the game tints the white with SetVertexColor and the outline stays dark.
Needs Pillow. Not shipped with the addon.
"""
import math
import os

from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Media", "Pins")
SIZE = 64
SS = 4                       # supersampling
S = SIZE * SS
EDGE = (14, 12, 12, 255)     # outline (#0e0c0c), close to the mockup's dark pin borders
FILL = (255, 255, 255, 255)
LINE = 5 * SS                # outline width


def scaled(points, k, c=S / 2):
    return [(c + (x - c) * k, c + (y - c) * k) for x, y in points]


def polygon_pin(points):
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.polygon(points, fill=EDGE)
    # inset: the same polygon, smaller around the middle
    xs = [p[0] for p in points]
    k = (max(xs) - min(xs) - 2 * LINE * 1.3) / (max(xs) - min(xs))
    d.polygon(scaled(points, k), fill=FILL)
    return img


def diamond():
    m, r = S / 2, S * 0.46
    return polygon_pin([(m, m - r), (m + r, m), (m, m + r), (m - r, m)])


def hexagon():
    m, r = S / 2, S * 0.45
    pts = [(m + r * math.cos(math.radians(a)), m + r * 0.9 * math.sin(math.radians(a))) for a in range(0, 360, 60)]
    return polygon_pin(pts)


def shaded_disk(img, box):
    """a white disk, a little darker at the bottom: tinted, it reads as round"""
    x0, y0, x1, y1 = box
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).ellipse(box, fill=255)
    grad = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grad)
    for y in range(int(y0), int(y1) + 1):
        t = (y - y0) / max(1, (y1 - y0))
        v = int(255 - 52 * t * t)
        gd.line([(x0, y), (x1, y)], fill=(v, v, v, 255))
    img.paste(grad, (0, 0), mask)


def circle():
    """map dot, like Questie's: a small fill and a thick dark ring (41% of the texture); halo.tga goes behind it"""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    r = S * 0.205
    d.ellipse([S / 2 - r, S / 2 - r, S / 2 + r, S / 2 + r], fill=EDGE)
    r2 = S * 0.14
    shaded_disk(img, [S / 2 - r2, S / 2 - r2, S / 2 + r2, S / 2 + r2])
    return img


def halo():
    """a flat light disk with a crisp edge, behind a map dot (not tinted)"""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(img).ellipse([S * 0.02, S * 0.02, S * 0.98, S * 0.98], fill=(214, 214, 214, 40))
    return img


def dot():
    """list icon for a mob: outlined, shaded"""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    r = S * 0.46
    d.ellipse([S / 2 - r, S / 2 - r, S / 2 + r, S / 2 + r], fill=EDGE)
    r2 = S * 0.34
    shaded_disk(img, [S / 2 - r2, S / 2 - r2, S / 2 + r2, S / 2 + r2])
    return img


def disc():
    """an elite or rare mob's fill: a shaded disk with no outline, drawn under ring.tga so the color meets the ring"""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    shaded_disk(img, [S * 0.01, S * 0.01, S * 0.99, S * 0.99])
    return img


def ring():
    """around the dot: elite (tinted gold) or rare (silver); a dark edge outside only, nothing between it and the fill"""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = S / 2
    for r, fill in ((0.49, EDGE), (0.455, FILL), (0.37, (0, 0, 0, 0))):
        d.ellipse([c - S * r, c - S * r, c + S * r, c + S * r], fill=fill)
    return img


def outlined(mask, holes=None):
    """white shape from mask, a dark outline around it, dark holes inside (eyes, a tie)"""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    k = LINE * 2 + 1
    edge = mask.filter(ImageFilter.MaxFilter(k if k % 2 else k + 1))
    img.paste(Image.new("RGBA", (S, S), EDGE), (0, 0), edge)
    img.paste(Image.new("RGBA", (S, S), FILL), (0, 0), mask)
    if holes is not None:
        img.paste(Image.new("RGBA", (S, S), EDGE), (0, 0), holes)
    return img


def bag():
    mask = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(mask)
    d.ellipse([S * 0.17, S * 0.36, S * 0.83, S * 0.93], fill=255)            # the sack
    d.polygon([(S * 0.38, S * 0.27), (S * 0.62, S * 0.27), (S * 0.58, S * 0.42), (S * 0.42, S * 0.42)], fill=255)  # neck
    d.polygon([(S * 0.26, S * 0.08), (S * 0.42, S * 0.20), (S * 0.5, S * 0.12), (S * 0.58, S * 0.20),
               (S * 0.74, S * 0.08), (S * 0.66, S * 0.29), (S * 0.34, S * 0.29)], fill=255)   # the gathered top
    return outlined(mask)


def bag_tie():
    """the rope round the bag's neck, drawn over bag.tga in its own color"""
    mask = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle([S * 0.32, S * 0.26, S * 0.68, S * 0.35], radius=S * 0.035, fill=255)     # the band
    w = int(S * 0.045)
    d.line([(S * 0.47, S * 0.33), (S * 0.41, S * 0.50)], fill=255, width=w)                       # the ends
    d.line([(S * 0.53, S * 0.33), (S * 0.59, S * 0.47)], fill=255, width=w)
    return outlined(mask)


def square():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    p = S * 0.12
    d.rounded_rectangle([p, p, S - p, S - p], radius=S * 0.1, fill=EDGE)
    d.rounded_rectangle([p + LINE, p + LINE, S - p - LINE, S - p - LINE], radius=S * 0.06, fill=FILL)
    return img


def leaf():
    """CSS border-radius: 50% 0 -- the top-left and bottom-right corners are round, the other two square: a circle
    joined with the top-right and bottom-left quarters of the square"""
    def shape(inset):
        m = Image.new("L", (S, S), 0)
        d = ImageDraw.Draw(m)
        p = S * 0.1 + inset
        c = S / 2
        d.ellipse([p, p, S - p, S - p], fill=255)
        d.rectangle([c, p, S - p, c], fill=255)      # top-right quarter
        d.rectangle([p, c, c, S - p], fill=255)      # bottom-left quarter
        return m
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    img.paste(Image.new("RGBA", (S, S), EDGE), (0, 0), shape(0))
    img.paste(Image.new("RGBA", (S, S), FILL), (0, 0), shape(LINE))
    return img


def bang(question=False):
    """quest pins: "!" (starts) and "?" (ends), white with an outline"""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    mask = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(mask)
    w = S * 0.2
    if not question:
        d.rounded_rectangle([S / 2 - w / 2, S * 0.08, S / 2 + w / 2, S * 0.64], radius=w / 2, fill=255)
        d.ellipse([S / 2 - w / 2, S * 0.72, S / 2 + w / 2, S * 0.72 + w], fill=255)
    else:
        t = S * 0.11
        d.arc([S * 0.26, S * 0.06, S * 0.74, S * 0.5], start=180, end=90, fill=255, width=int(t))
        d.rounded_rectangle([S / 2 - t / 2, S * 0.4, S / 2 + t / 2, S * 0.64], radius=t / 3, fill=255)
        d.ellipse([S / 2 - w / 2, S * 0.72, S / 2 + w / 2, S * 0.72 + w], fill=255)
    edge = mask.filter(ImageFilter.MaxFilter(LINE * 2 + 1 if (LINE * 2 + 1) % 2 else LINE * 2 + 2))
    img.paste(Image.new("RGBA", (S, S), EDGE), (0, 0), edge)
    img.paste(Image.new("RGBA", (S, S), FILL), (0, 0), mask)
    return img


def area():
    """white, opaque in the middle, fading to nothing at the edge"""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    a = Image.new("L", (S, S), 0)
    ImageDraw.Draw(a).ellipse([S * 0.18, S * 0.18, S * 0.82, S * 0.82], fill=235)
    a = a.filter(ImageFilter.GaussianBlur(S * 0.09))
    img.paste(Image.new("RGBA", (S, S), FILL), (0, 0), a)
    return img


def glow():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    a = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(a)
    d.ellipse([S * 0.12, S * 0.12, S * 0.88, S * 0.88], fill=150)
    d.ellipse([S * 0.3, S * 0.3, S * 0.7, S * 0.7], fill=0)
    a = a.filter(ImageFilter.GaussianBlur(S * 0.05))
    img.paste(Image.new("RGBA", (S, S), FILL), (0, 0), a)
    return img


def arrow(down=False):
    """a sort arrow for column headers, shown inline in text"""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    pts = [(S * 0.2, S * 0.66), (S * 0.5, S * 0.3), (S * 0.8, S * 0.66)]
    if down:
        pts = [(x, S - y) for x, y in pts]
    d.polygon(pts, fill=FILL)
    return img


def save(img, name, folder=OUT):
    img = img.resize((SIZE, SIZE), Image.LANCZOS)
    img.save(os.path.join(folder, name + ".tga"))


ICONS = os.path.join(HERE, "..", "Media", "Icons")


def main():
    os.makedirs(OUT, exist_ok=True)
    save(circle(), "circle")
    save(halo(), "halo")
    save(bang(), "quest")
    save(bang(True), "questEnd")
    save(area(), "area")
    save(glow(), "glow")
    os.makedirs(ICONS, exist_ok=True)
    for name, fn in (("dot", dot), ("disc", disc), ("ring", ring), ("bag", bag), ("bagTie", bag_tie),
                     ("sortUp", arrow), ("sortDown", lambda: arrow(True))):
        save(fn(), name, ICONS)
    # a preview sheet, tinted, for checking by eye (not shipped)
    colors = {"circle": (226, 86, 74), "area": (226, 86, 74), "quest": (224, 180, 76), "questEnd": (224, 180, 76),
              "Icons/dot": (226, 86, 74), "Icons/ring": (224, 180, 76),
              "Icons/bag": (92, 150, 230)}
    sheet = Image.new("RGBA", (SIZE * len(colors) + 8 * (len(colors) + 1), SIZE + 16), (26, 33, 25, 255))
    for i, (name, c) in enumerate(colors.items()):
        path = os.path.join(ICONS, name[6:] + ".tga") if name.startswith("Icons/") else os.path.join(OUT, name + ".tga")
        im = Image.open(path).convert("RGBA")
        px = im.load()
        for y in range(SIZE):
            for x in range(SIZE):
                r, g, b, a = px[x, y]
                px[x, y] = (r * c[0] // 255, g * c[1] // 255, b * c[2] // 255, a)
        sheet.alpha_composite(im, (8 + i * (SIZE + 8), 8))
    sheet.save(os.path.join(HERE, "cache", "pins_preview.png"))


if __name__ == "__main__":
    main()
