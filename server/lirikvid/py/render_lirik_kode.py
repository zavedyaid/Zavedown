#!/usr/bin/env python3
"""
Render video lirik bergaya editor kode (kata disorot, autocomplete, daun jatuh,
kamera miring 3D) -- 720x1280, 30fps.

Pakai:
  python3 render_lirik_kode.py lirik.txt out.mp4 [--audio lagu.mp3] [--judul "teh hijau"]
  (opsional, untuk render bertahap: --start 0 --end 400)

Format lirik.txt (satu baris per lirik):  detik | teks     contoh:  4.2 | halo dunia
Butuh: python3, numpy, scipy, opencv-python, pillow, ffmpeg.
"""
import argparse, math, os, subprocess, sys
import numpy as np, cv2
from PIL import Image, ImageDraw, ImageFont
from scipy.ndimage import gaussian_filter1d

W, H, FPS = 1080, 1920, 30
FS, LH = 32, 68
CWD, CHT = 2200, 2140          # ukuran kanvas editor (datar)
X0, Y0 = 170, 526              # awal kode & baris pertama (koordinat global)

def pick_font(bold):
    here = os.path.dirname(os.path.abspath(__file__))
    nm = 'DejaVuSansMono-Bold.ttf' if bold else 'DejaVuSansMono.ttf'
    cands = [os.path.join(here, nm), os.path.join(os.getcwd(), nm),
             '/usr/share/fonts/truetype/dejavu/' + nm,
             '/usr/share/fonts/truetype/liberation/LiberationMono-%s.ttf' % ('Bold' if bold else 'Regular')]
    for c in cands:
        if os.path.exists(c):
            return ImageFont.truetype(c, FS)
    return ImageFont.load_default()

FR, FB = pick_font(False), pick_font(True)
CW = FR.getlength('M')

BASE, KW, FN = (205, 228, 178), (165, 214, 105), (105, 200, 180)
STR, PU, COM = (228, 196, 128), (236, 190, 112), (92, 124, 100)
BAND, DARK = (104, 140, 62), (12, 30, 14)
VARS = ['hati', 'suara', 'waktu', 'malam', 'cahaya', 'angin']
POOL = ['cari', 'catch', 'concat', 'console', 'create', 'clone', 'cinta', 'data', 'debug',
        'dan', 'diri', 'done', 'hidden', 'handle', 'has', 'select', 'string', 'setTimeout',
        'update', 'use', 'tulis', 'ucap', 'waktu', 'suara', 'hati', 'siklus', 'sedang']

# ---------------------------------------------------------------- data lirik
def parse(path):
    out = []
    for raw in open(path, encoding='utf-8'):
        raw = raw.strip()
        if not raw or raw.startswith('#') or '|' not in raw:
            continue
        a, b = raw.split('|', 1)
        a = a.strip().replace(',', '.')
        t = int(a.split(':')[0]) * 60 + float(a.split(':')[1]) if ':' in a else float(a)
        out.append((t, b.strip()))
    out.sort(key=lambda x: x[0])
    return out

def build(lyr, title):
    gaps = [lyr[i + 1][0] - lyr[i][0] for i in range(len(lyr) - 1)]
    gap = (sum(gaps) / len(gaps)) if gaps else 1.4
    L = [dict(pre=[('// ' + title, COM)], text='', suf=[], t0=-1, td=0),
         dict(pre=[('async ', KW), ('function ', KW), ('lirik', FN), ('() {', PU)], text='', suf=[], t0=-1, td=0)]
    for i, (t, tx) in enumerate(lyr):
        nxt = lyr[i + 1][0] if i + 1 < len(lyr) else t + gap
        td = max(0.8, 0.72 * (nxt - t))
        v, k = VARS[i % len(VARS)], i % 3
        if k == 0:
            pre = [('  ', BASE), ('const ', KW), (v, BASE), (' = ', PU), ('"', PU)]; suf = [('";', PU)]
        elif k == 1:
            pre = [('  ', BASE), (v, BASE), ('.', PU), ('tulis', FN), ('("', PU)]; suf = [('");', PU)]
        else:
            pre = [('  ', BASE), ('await ', KW), (v, BASE), ('.', PU), ('ucap', FN), ('("', PU)]; suf = [('");', PU)]
        L.append(dict(pre=pre, text=tx, suf=suf, t0=t, td=td))
    last = L[-1]
    L.append(dict(pre=[('}', PU)], text='', suf=[], t0=last['t0'] + last['td'] + 0.7, td=0))
    return L, L[-1]['t0'] + 3.0

def slen(segs): return sum(len(s) for s, _ in segs)

def lstate(Ln, t):
    if t < Ln['t0']: return None
    if Ln['td'] == 0: return ('done', len(Ln['text']))
    p = min(1.0, (t - Ln['t0']) / Ln['td'])
    return ('done' if p >= 1 else 'typing', int(round(p * len(Ln['text']))))

def active_info(LINES, t):
    ai = 0
    for i, Ln in enumerate(LINES):
        if t >= Ln['t0']: ai = i
    Ln = LINES[ai]; st = lstate(Ln, t) or ('done', 0)
    n = st[1]; x = X0 + CW * (slen(Ln['pre']) + n + (slen(Ln['suf']) if st[0] == 'done' else 0))
    return ai, x, Y0 + ai * LH

# ---------------------------------------------------------------- efek statis
BG = np.empty((CHT, CWD, 3), np.uint8); BG[:] = (10, 22, 16)
def set_res(w, h):
    global W, H, yy, xx, VIG
    W, H = int(w), int(h)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    VIG = (1.0 - 0.55 * np.clip(((xx - W / 2) / (W * 0.75)) ** 2 + ((yy - H / 2) / (H * 0.72)) ** 2, 0, 1))[..., None].astype(np.float32)

set_res(W, H)


class Leaf: pass
def make_leaves(seed=7):
    rng = np.random.default_rng(seed); out = []
    for i in range(22):
        lf = Leaf(); r = rng.random()
        if r < 0.14:   lf.sz, lf.blur, lf.op = rng.uniform(150, 240), rng.uniform(9, 14), 0.38   # depan, kabur
        elif r < 0.72: lf.sz, lf.blur, lf.op = rng.uniform(45, 100), rng.uniform(0.6, 2.2), 0.6
        else:          lf.sz, lf.blur, lf.op = rng.uniform(22, 38), 0.8, 0.7
        col = (190, 118, 46) if rng.random() < 0.18 else (rng.uniform(95, 140), rng.uniform(160, 195), rng.uniform(35, 60))
        lf.S = int(lf.sz * 1.5) // 2 * 2 + 2
        lf.sprite = leaf_sprite(lf.sz, col, lf.blur, lf.S, rng)
        lf.x0, lf.y0 = rng.uniform(0, W), rng.uniform(0, H + 400)
        lf.vy, lf.vx = rng.uniform(25, 120) * (0.6 + lf.sz / 160), rng.uniform(-30, 30)
        lf.amp, lf.ph, lf.w = rng.uniform(15, 70), rng.uniform(0, 6.28), rng.uniform(0.3, 1.0)
        lf.a0, lf.av = rng.uniform(0, 360), rng.uniform(-50, 50)
        out.append(lf)
    return out

def leaf_sprite(sz, col, blur, S, rng):
    ss = 3; im = Image.new('RGBA', (S * ss, S * ss), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    Lh, wd, bend = sz * ss, sz * ss * rng.uniform(0.2, 0.3), rng.uniform(-0.1, 0.1) * sz * ss
    up, lo = [], []
    for k in range(25):
        u = k / 24; cx = S * ss / 2 - Lh / 2 + Lh * u; w = wd * math.sin(math.pi * u) ** 0.85 * (1 - 0.25 * u)
        cy = S * ss / 2 + bend * math.sin(math.pi * u)
        up.append((cx, cy - w)); lo.append((cx, cy + w))
    d.polygon(up + lo[::-1], fill=tuple(int(c) for c in col) + (255,))
    rib = tuple(int(min(255, c * 1.25)) for c in col) + (255,)
    d.line([(p[0], (p[1] + q[1]) / 2) for p, q in zip(up, lo)], fill=rib, width=max(2, int(sz * ss * 0.015)))
    a = np.asarray(im.resize((S, S), Image.LANCZOS)).astype(np.float32) / 255.0
    rgb = a[..., :3] * a[..., 3:4]
    if blur > 0.5: rgb = cv2.GaussianBlur(rgb, (0, 0), blur)
    return rgb

LEAVES = make_leaves()
DOTS = [(np.random.default_rng(3).random(6)) for _ in range(70)]

def draw_leaves_dots(F, t):
    for lf in LEAVES:
        x = (lf.x0 + lf.vx * t + lf.amp * math.sin(lf.ph + lf.w * t)) % (W + 300) - 150
        y = (lf.y0 + lf.vy * t) % (H + 400) - 200
        ang = lf.a0 + lf.av * t; S = lf.S
        M = cv2.getRotationMatrix2D((S / 2, S / 2), ang, 1.0)
        rot = cv2.warpAffine(lf.sprite, M, (S, S), flags=cv2.INTER_LINEAR)
        xa, ya = int(x - S / 2), int(y - S / 2)
        x1, y1, x2, y2 = max(0, xa), max(0, ya), min(W, xa + S), min(H, ya + S)
        if x2 <= x1 or y2 <= y1: continue
        F[y1:y2, x1:x2] += rot[y1 - ya:y2 - ya, x1 - xa:x2 - xa] * (lf.op * 255.0)
    dots = np.zeros((H, W, 3), np.uint8); bok = np.zeros((H, W, 3), np.uint8)
    for i, r in enumerate(DOTS):
        x = (r[0] * W + 12 * math.sin(t * 0.7 + i)) % W
        y = (r[1] * (H + 200) - t * (8 + r[2] * 22)) % (H + 200) - 100
        pulse = 0.55 + 0.45 * math.sin(t * (0.8 + r[3] * 1.5) + r[4] * 6.28)
        if i % 6 == 0:
            cv2.circle(bok, (int(x), int(y)), int(8 + r[5] * 12), (int(60 * pulse), int(110 * pulse), int(40 * pulse)), -1, cv2.LINE_AA)
        else:
            cv2.circle(dots, (int(x), int(y)), 1 + int(r[5] * 2), (int(190 * pulse), int(235 * pulse), int(120 * pulse)), -1, cv2.LINE_AA)
    F += cv2.GaussianBlur(bok, (0, 0), 5).astype(np.float32) + cv2.GaussianBlur(dots, (0, 0), 0.9).astype(np.float32)

# ---------------------------------------------------------------- kanvas editor
def candidates(word, prefix, vocab):
    p = prefix.lower(); out = [word]
    for w in POOL + vocab:
        if w.lower().startswith(p) and w not in out: out.append(w)
    if len(out) < 4:
        for w in POOL:
            if w[0].lower() == p[0] and w not in out: out.append(w)
    if len(out) < 4:
        for w in POOL:
            if p[0] in w and w not in out: out.append(w)
    return out[:5]

def draw_canvas(LINES, VOCAB, t, ox, oy, ai):
    canvas = BG.copy()
    gy = Y0 + ai * LH
    y0 = int(gy - LH / 2 - oy); y1 = y0 + LH
    if y1 > 0 and y0 < CHT:
        a0, a1 = max(0, y0), min(CHT, y1)
        al = np.linspace(0.66, 0.42, CWD, dtype=np.float32)[None, :, None]
        reg = canvas[a0:a1].astype(np.float32)
        canvas[a0:a1] = (reg * (1 - al) + np.array(BAND, np.float32) * al).astype(np.uint8)
        if 0 <= y0 < CHT - 3: canvas[y0:y0 + 3] = (150, 190, 98)
    img = Image.fromarray(canvas); d = ImageDraw.Draw(img)
    d.rectangle([-5000, -5000 - oy + 0, 5000, 150 - oy], fill=(12, 26, 19))
    for k, c in enumerate([(220, 70, 60), (230, 180, 50), (80, 200, 90)]):
        d.ellipse([46 + k * 48 - ox - 13, 75 - oy - 13, 46 + k * 48 - ox + 13, 75 - oy + 13], fill=c)
    d.text((240 - ox, 75 - oy), 'tulisan.js', font=FR, fill=(70, 105, 80), anchor='lm')
    popup = None
    for i, Ln in enumerate(LINES):
        st = lstate(Ln, t)
        if st is None: continue
        dist = abs(i - ai)
        if dist > 8: continue
        f = 1.0 if i == ai else max(0.5, 1 - 0.1 * dist)
        cy = Y0 + i * LH - oy; base = cy + 16
        num_c = tuple(int(v * f) for v in ((215, 238, 175) if i == ai else (120, 150, 120)))
        d.text((125 - ox, base), str(i + 1), font=FR, fill=num_c, anchor='rs')
        x = X0 - ox
        for s, c in Ln['pre']:
            d.text((x, base), s, font=FR, fill=tuple(int(v * f) for v in c), anchor='ls'); x += CW * len(s)
        text, (kind, n) = Ln['text'], st; typed = text[:n]
        if typed:
            ws = typed.rfind(' ') + 1
            hl = (kind == 'typing' and i == ai and n > ws)
            if hl:
                if ws: d.text((x, base), typed[:ws], font=FR, fill=STR, anchor='ls')
                xs, xe = x + CW * ws, x + CW * n
                d.rounded_rectangle([xs - 7, cy - 40, xe + 5, cy + 40], 10, fill=(150, 206, 92))
                d.text((xs, base), typed[ws:], font=FB, fill=DARK, anchor='ls')
                word = text[ws:].split(' ')[0]
                if n - ws < len(word):
                    cand = candidates(word, typed[ws:], VOCAB)
                    if len(cand) >= 2: popup = (xs - 30, cy + 58, cand, n - ws)
            else:
                d.text((x, base), typed, font=FR, fill=tuple(int(v * f) for v in STR), anchor='ls')
            x += CW * n
        if kind == 'done':
            for s, c in Ln['suf']:
                d.text((x, base), s, font=FR, fill=tuple(int(v * f) for v in c), anchor='ls'); x += CW * len(s)
        if i == ai and (kind == 'typing' or int(t * 2.2) % 2 == 0):
            d.rounded_rectangle([x + 4, cy - 42, x + 13, cy + 42], 3, fill=(205, 238, 145))
    if popup:
        px, py, cand, pl = popup; rh, pw = 84, 470
        px = min(max(px, CWD / 2 - 588), CWD / 2 + 588 - pw)
        py = min(py, CHT / 2 + 1060 - rh * len(cand) - 14)
        d.rounded_rectangle([px, py, px + pw, py + rh * len(cand) + 14], 14, fill=(13, 27, 20), outline=(44, 78, 50), width=3)
        for k, w in enumerate(cand):
            ry = py + 7 + k * rh
            if k == 0:
                d.rectangle([px + 4, ry, px + pw - 4, ry + rh], fill=(34, 68, 38)); d.rectangle([px + 4, ry, px + 10, ry + rh], fill=(170, 220, 90))
            ic = [('f', (184, 124, 224)), ('x', (92, 162, 232)), ('{}', (232, 152, 82))][(len(w) + k) % 3 if k else 0][0:2]
            d.text((px + 40, ry + rh / 2 + 14), ic[0], font=FR, fill=ic[1], anchor='ls')
            d.text((px + 104, ry + rh / 2 + 14), w[:pl], font=FB, fill=(172, 224, 92), anchor='ls')
            d.text((px + 104 + CW * pl, ry + rh / 2 + 14), w[pl:], font=FR, fill=(150, 176, 150), anchor='ls')
    return np.asarray(img)

# ---------------------------------------------------------------- kamera 3D
def rot(ax, ay, az):
    cx_, sx_, cy_, sy_, cz_, sz_ = math.cos(ax), math.sin(ax), math.cos(ay), math.sin(ay), math.cos(az), math.sin(az)
    Rx = np.array([[1, 0, 0], [0, cx_, -sx_], [0, sx_, cx_]]); Ry = np.array([[cy_, 0, sy_], [0, 1, 0], [-sy_, 0, cy_]])
    Rz = np.array([[cz_, -sz_, 0], [sz_, cz_, 0], [0, 0, 1]])
    return Rz @ Ry @ Rx

def homography(t, fx, fy):
    sc = 1.0 + 0.04 * math.sin(2 * math.pi * t / 9.0)
    psi = 0.17 * math.sin(2 * math.pi * t / 11 + 0.6) - 0.05
    th = 0.20 + 0.07 * math.sin(2 * math.pi * t / 8.0)
    ph = -0.13 + 0.05 * math.sin(2 * math.pi * t / 13.0 + 1.0)
    R = rot(th, psi, ph); D = 1500.0
    ZX = 1.30                                  # zoom-out: lebar dunia kelihatan ~1200 px
    world = [(-620, -950), (620, -950), (620, 950), (-620, 950)]
    proj = []
    for x, y in world:
        p = R @ np.array([x, y, 0.0]); k = D / (D + p[2])
        proj.append((p[0] * k, p[1] * k))
    pw = max(q[0] for q in proj) - min(q[0] for q in proj)
    phh = max(q[1] for q in proj) - min(q[1] for q in proj)
    ky = (pw / (1240.0 * ZX)) / (phh / (1900.0 * ZX))   # samakan skala x & y -> piksel kotak
    src, dst = [], []
    s = W / 1080.0                            # skala absolut -> ikut resolusi output
    for (x, y), (px, py) in zip(world, proj):
        src.append((CWD / 2 + fx + x * ZX / sc, CHT / 2 + fy + y * ZX / sc))
        dst.append((W / 2 + px * s, H / 2 + py * ky * s))
    return cv2.getPerspectiveTransform(np.float32(src), np.float32(dst))

# ---------------------------------------------------------------- render
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('lirik'); ap.add_argument('out'); ap.add_argument('--audio'); ap.add_argument('--judul', default='lirik')
    ap.add_argument('--start', type=int, default=0); ap.add_argument('--end', type=int, default=-1)
    ap.add_argument('--w', type=int, default=1080); ap.add_argument('--h', type=int, default=1920)
    a = ap.parse_args()
    global LEAVES
    if (a.w, a.h) != (W, H):
        set_res(a.w, a.h); LEAVES = make_leaves()

    lyr = parse(a.lirik); LINES, dur = build(lyr, a.judul)
    VOCAB = sorted({w for _, tx in lyr for w in tx.replace(',', ' ').split() if len(w) > 2})
    N = int(dur * FPS); fs, fe = a.start, (N if a.end < 0 else min(a.end, N))
    tx_, ty_ = [], []
    for f in range(N):
        ai, cx, cy = active_info(LINES, f / FPS); Ln = LINES[ai]
        wpx = CW * (slen(Ln['pre']) + len(Ln['text']) + slen(Ln['suf']))
        tx_.append(min(max(600.0, (125.0 + X0 + wpx) / 2.0), CWD - 600.0)); ty_.append(CHT / 2.0)
    camx = gaussian_filter1d(np.array(tx_), 11, mode='nearest'); camy = gaussian_filter1d(np.array(ty_), 10, mode='nearest')
    cmd = ['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', f'{W}x{H}', '-r', str(FPS), '-i', '-']
    if a.audio and fs == 0 and fe == N: cmd += ['-i', a.audio, '-map', '0:v', '-map', '1:a', '-shortest', '-c:a', 'aac']
    cmd += ['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p', a.out]
    pr = subprocess.Popen(cmd, stdin=subprocess.PIPE)
    for f in range(fs, fe):
        t = f / FPS; ai, cx, cy = active_info(LINES, t)
        rx, ry = round(camx[f]), round(camy[f]); ox, oy = rx - CWD // 2, ry - CHT // 2
        cv_ = draw_canvas(LINES, VOCAB, t, ox, oy, ai)
        Hm = homography(t, camx[f] - rx, camy[f] - ry)
        F = cv2.warpPerspective(cv_, Hm, (W, H), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE).astype(np.float32)
        # fokus: kabur makin jauh dari baris aktif
        lyc = cy - oy; ptsA = cv2.perspectiveTransform(np.float32([[[CWD / 2 - 250 - (camx[f] - rx), lyc], [CWD / 2 + 250 - (camx[f] - rx), lyc], [CWD / 2 - (camx[f] - rx), lyc - 100]]]), Hm)[0]
        A, B, T = ptsA; v = B - A; nrm = np.array([-v[1], v[0]]) / (np.linalg.norm(v) + 1e-6)
        if np.dot(T - A, nrm) < 0: nrm = -nrm            # nrm menunjuk ke arah "atas"
        sd = (xx - A[0]) * nrm[0] + (yy - A[1]) * nrm[1]  # >0 di atas garis
        sd = sd / (W / 1080.0)                            # jarak fokus ikut resolusi

        m = np.where(sd > 0, np.clip((sd - 120) / 380, 0, 1), np.clip((-sd - 430) / 300, 0, 1))[..., None] ** 1.2
        F = F * (1 - m) + cv2.GaussianBlur(F, (0, 0), 5) * m
        # bloom
        sm = cv2.resize(F, (W // 4, H // 4), interpolation=cv2.INTER_AREA)
        bl = cv2.GaussianBlur(np.clip(sm - 145, 0, None), (0, 0), 4)
        F += cv2.resize(bl, (W, H), interpolation=cv2.INTER_LINEAR) * 0.6
        draw_leaves_dots(F, t)
        F *= VIG
        fade = min(1.0, t / 0.5) * min(1.0, max(0.0, (dur - t) / 0.8))
        F = F * fade + np.random.default_rng(f).standard_normal((H, W, 1), dtype=np.float32) * 2.2
        pr.stdin.write(np.clip(F, 0, 255).astype(np.uint8).tobytes())
        if (f - fs) % 30 == 0 or f == fe - 1:
            print('PROGRESS %d' % round(((f - fs + 1) / max(1, fe - fs)) * 100), flush=True)
    pr.stdin.close(); pr.wait()
    print('selesai', a.out, 'frame', fs, '-', fe, 'dari', N)

if __name__ == '__main__':
    main()
