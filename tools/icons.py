"""Draws app/icon.png (80 px) and app/largeIcon.png (130 px): a package box in front of a console
window; and app/splash.png (1920x1080): the same logo in the middle of a black screen. Only plain
shapes, no fonts. Runs in the build container (make icons); the PNGs are
committed.
Usage: python3 icons.py <out dir> [size ...]   (extra sizes go to icon-<size>.png, for a closer look)"""
import sys
from PIL import Image, ImageDraw

CONSOLE = (16, 22, 28, 255)
BAR = (44, 56, 68, 255)
DOTS = [(237, 95, 87, 255), (245, 190, 79, 255), (98, 197, 84, 255)]
PROMPT = (98, 214, 120, 255)
TEXT = (96, 112, 126, 255)
BOX_TOP = (240, 186, 104, 255)
BOX_LEFT = (214, 146, 62, 255)
BOX_RIGHT = (176, 112, 40, 255)
TAPE = (250, 230, 190, 255)
TAPE_SIDE = (232, 200, 140, 255)
EDGE = (92, 56, 18, 255)


def lerp(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def logo(size):
    s = size * 4  # drawn large, scaled down for smooth edges
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # The console window fills the tile: a title bar with its three dots.
    rad = s // 6
    bar = s // 7
    d.rounded_rectangle([0, 0, s - 1, s - 1], radius=rad, fill=CONSOLE)
    d.rounded_rectangle([0, 0, s - 1, bar + rad], radius=rad, fill=BAR)
    d.rectangle([0, bar, s - 1, bar + rad], fill=CONSOLE)
    r = s // 36
    for i, c in enumerate(DOTS):
        cx = s // 7 + i * r * 3
        d.ellipse([cx - r, bar // 2 - r, cx + r, bar // 2 + r], fill=c)

    # A prompt, ">_" drawn as a chevron and a bar, and two lines of output.
    x0, y0 = s // 10, bar + s // 30
    st = max(2, int(s * 0.03))          # stroke
    top, gh, gw = y0 + s * 0.045, s * 0.10, s * 0.085
    d.line([(x0 + st / 2, top), (x0 + gw, top + gh / 2), (x0 + st / 2, top + gh)],
           fill=PROMPT, width=st, joint="curve")
    ux = x0 + gw + s * 0.035
    uy = top + gh + s * 0.02
    d.rectangle([ux, uy, ux + s * 0.12, uy + st], fill=PROMPT)
    lh = s // 26
    for i, w in enumerate((0.36, 0.24)):
        y = y0 + int(s * 0.30) + i * lh * 2
        d.rounded_rectangle([x0, y, x0 + int(s * w), y + lh], radius=lh // 2, fill=TEXT)

    # The package: an isometric box in the lower right, taped across the top.
    cx, cy = s * 0.665, s * 0.66      # front corner of the top face
    w, h, k = s * 0.26, s * 0.24, s * 0.13   # half width, height of the sides, depth of the top
    front = (cx, cy)
    left, right, back = (cx - w, cy - k), (cx + w, cy - k), (cx, cy - 2 * k)
    bottom, left_b, right_b = (cx, cy + h), (cx - w, cy - k + h), (cx + w, cy - k + h)
    d.polygon([left, front, bottom, left_b], fill=BOX_LEFT)
    d.polygon([front, right, right_b, bottom], fill=BOX_RIGHT)
    d.polygon([left, back, right, front], fill=BOX_TOP)
    t = 0.18
    a1, a2 = lerp(left, back, 0.5 - t / 2), lerp(left, back, 0.5 + t / 2)
    b1, b2 = lerp(front, right, 0.5 - t / 2), lerp(front, right, 0.5 + t / 2)
    c1, c2 = lerp(bottom, right_b, 0.5 - t / 2), lerp(bottom, right_b, 0.5 + t / 2)
    d.polygon([a1, a2, b2, b1], fill=TAPE)
    d.polygon([b1, b2, c2, c1], fill=TAPE_SIDE)
    ew = max(2, s // 80)
    d.line([left, back, right, right_b, bottom, left_b, left], fill=EDGE, width=ew, joint="curve")
    d.line([left, front, right], fill=EDGE, width=ew, joint="curve")
    d.line([front, bottom], fill=EDGE, width=ew)

    return img.resize((size, size), Image.LANCZOS)


def splash(out, w=1920, h=1080, size=360):
    img = Image.new("RGB", (w, h), (0, 0, 0))
    mark = logo(size)
    img.paste(mark, ((w - size) // 2, (h - size) // 2), mark)
    img.save(out, optimize=True)


logo(80).save(sys.argv[1] + "/icon.png")
logo(130).save(sys.argv[1] + "/largeIcon.png")
splash(sys.argv[1] + "/splash.png")
for extra in sys.argv[2:]:
    logo(int(extra)).save("%s/icon-%s.png" % (sys.argv[1], extra))
