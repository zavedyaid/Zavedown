"""Generates the hand-drawn 'How to Use' step illustrations.

Sketchy look = every stroke is drawn a few times with a small random jitter and
slightly rounded caps, so lines wobble like a marker doodle instead of a
straight vector. Run:  python3 tool/gen_howto.py
"""
import math
import os
import random

from PIL import Image, ImageDraw

INK = (23, 23, 23, 255)
ACCENT = (240, 39, 25, 255)
MUTED = (97, 97, 97, 255)
W, H = 760, 520
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "howto")

random.seed(7)


def jitter(pts, amp=2.2):
    return [(x + random.uniform(-amp, amp), y + random.uniform(-amp, amp)) for x, y in pts]


def stroke(d, pts, color=INK, width=5, passes=2, amp=2.2):
    for p in range(passes):
        j = jitter(pts, amp)
        d.line(j, fill=color, width=width, joint="curve")
        for x, y in j:
            r = width / 2
            d.ellipse([x - r, y - r, x + r, y + r], fill=color)


def rect(d, box, color=INK, width=5, radius=0, passes=2):
    x0, y0, x1, y1 = box
    if radius <= 0:
        stroke(d, [(x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0)], color, width, passes)
        return
    # rounded rect: corners as arcs approximated by short segments
    r = radius
    seg = 6
    pts = []

    def arc(cx, cy, a0, a1):
        for i in range(seg + 1):
            a = math.radians(a0 + (a1 - a0) * i / seg)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))

    arc(x0 + r, y0 + r, 180, 270)
    arc(x1 - r, y0 + r, 270, 360)
    arc(x1 - r, y1 - r, 0, 90)
    arc(x0 + r, y1 - r, 90, 180)
    pts.append(pts[0])
    stroke(d, pts, color, width, passes)


def circle(d, cx, cy, rad, color=INK, width=5, passes=2):
    pts = []
    n = 28
    for i in range(n + 1):
        a = 2 * math.pi * i / n
        rr = rad + random.uniform(-1.5, 1.5)
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    stroke(d, pts, color, width, passes)


def arrow(d, x0, y0, x1, y1, color=INK, width=5, head=26):
    stroke(d, [(x0, y0), (x1, y1)], color, width)
    ang = math.atan2(y1 - y0, x1 - x0)
    for s in (math.radians(150), math.radians(-150)):
        hx = x1 + head * math.cos(ang + s)
        hy = y1 + head * math.sin(ang + s)
        stroke(d, [(x1, y1), (hx, hy)], color, width)


def squiggle(d, x0, y, x1, color=MUTED, amp=5, step=18, width=4):
    pts = []
    for x in range(int(x0), int(x1), step):
        pts.append((x, y + random.uniform(-amp, amp)))
    stroke(d, pts, color, width, passes=1, amp=1.0)


def phone(d, box, color=INK, width=5):
    rect(d, box, color, width, radius=26)
    x0, y0, x1, y1 = box
    cx = (x0 + x1) / 2
    stroke(d, [(cx - 22, y0 + 20), (cx + 22, y0 + 20)], color, 4)  # speaker


def play(d, cx, cy, s, color=INK):
    stroke(d, [(cx - s * 0.55, cy - s), (cx + s * 0.75, cy), (cx - s * 0.55, cy + s), (cx - s * 0.55, cy - s)], color, 5)


def note(d, cx, cy, s, color=INK):
    stroke(d, [(cx, cy + s), (cx, cy - s)], color, 5)
    stroke(d, [(cx, cy - s), (cx + s * 0.8, cy - s * 0.7)], color, 5)
    circle(d, cx - s * 0.35, cy + s, s * 0.45, color, 4, passes=1)


def chain(d, cx, cy, s, color=ACCENT):
    circle(d, cx - s * 0.55, cy, s * 0.55, color, 4, passes=1)
    circle(d, cx + s * 0.55, cy, s * 0.55, color, 4, passes=1)
    stroke(d, [(cx - s * 0.1, cy), (cx + s * 0.1, cy)], color, 4)


def canvas():
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img)


def step1(path):
    img, d = canvas()
    phone(d, (250, 70, 510, 450))
    play(d, 380, 230, 42, ACCENT)
    chain(d, 380, 380, 34)
    arrow(d, 560, 150, 640, 150, ACCENT)  # share out
    img.save(path)


def step2(path):
    img, d = canvas()
    rect(d, (90, 190, 670, 330), INK, 5, radius=18)
    squiggle(d, 130, 250, 470)
    squiggle(d, 130, 285, 380)
    stroke(d, [(120, 300), (120, 230)], ACCENT, 5)  # cursor
    arrow(d, 380, 60, 380, 160, ACCENT)  # paste in
    img.save(path)


def step3(path):
    img, d = canvas()
    rect(d, (110, 110, 650, 240), INK, 5, radius=16)
    play(d, 175, 175, 32, ACCENT)
    squiggle(d, 240, 175, 470)
    rect(d, (110, 290, 650, 420), MUTED, 5, radius=16)
    note(d, 175, 355, 30, MUTED)
    squiggle(d, 240, 355, 470, MUTED)
    # check mark on the first
    stroke(d, [(600, 175), (622, 200), (665, 130)], ACCENT, 6)
    img.save(path)


def step4(path):
    img, d = canvas()
    arrow(d, 380, 80, 380, 320, ACCENT)
    stroke(d, [(200, 300), (200, 420), (560, 420), (560, 300)], INK, 5)  # tray
    stroke(d, [(150, 440), (610, 440)], MUTED, 5)
    img.save(path)


def main():
    os.makedirs(OUT, exist_ok=True)
    step1(os.path.join(OUT, "step1.png"))
    step2(os.path.join(OUT, "step2.png"))
    step3(os.path.join(OUT, "step3.png"))
    step4(os.path.join(OUT, "step4.png"))
    print("wrote 4 illustrations to", os.path.abspath(OUT))


if __name__ == "__main__":
    main()
