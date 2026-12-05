# Studio Lirik (`/lirikvid`)

Render video lirik gaya editor kode langsung dari server mirror ZaveDown.
Pintu masuknya halaman web: **https://zavedown.zavedya.id/lirikvid/**.

Alur: upload audio → pilih bagian (mulai + durasi) → tempel lirik bertimestamp
→ server merender MP4 → hasil bisa diputar / diunduh di halaman yang sama.

## Dua mesin

| Mesin | Isi | Kecepatan di box ini |
|---|---|---|
| `kode2d` (default) | PIL + OpenCV: editor kode, kata disorot, autocomplete, daun jatuh, kamera miring | ~4 fps @720p (lagu 60 detik ≈ 8 menit) |
| `vscode3d` | Engine LyricsEnrai: monitor OLED melengkung 3D + kamera sinematik WebGL | ~1 fps (tanpa GPU) → dibatasi 20 detik |

## Endpoint

Semua di bawah `/lirikvid`:

- `GET  /` — halaman studio
- `POST /api/upload` — body = file audio mentah; balikin `code` + durasi
- `POST /api/render` — JSON `{code,start,duration,lyrics:[{t,text}],engine,quality,title,author,artist,style}`
- `GET  /api/status?code=` — progress render
- `GET  /api/audio?code=` — audio asli (Range)
- `GET  /api/result?code=&download=1` — MP4 hasil (Range)

Render diserialkan (satu per satu) dan disimpan di `server/.spool/lirikvid/<KODE>/`.

## Setup ulang di mesin baru

```bash
cd server/lirikvid
npm install --no-audit --no-fund          # playwright-core untuk mesin 3D
python3 -m venv py/.venv
py/.venv/bin/pip install numpy scipy opencv-python-headless pillow
systemctl restart zavedown-web
```

Butuh `ffmpeg`/`ffprobe` di PATH, dan Chromium Playwright
(`~/.cache/ms-playwright`) untuk mesin `vscode3d`.

## Catatan teknis

- `META.fps` engine LyricsEnrai selalu **120**: spring kamera/kursor dituning
  untuk step 1/120 s. Kalau diisi 30/60, `focusDist` meledak jadi NaN
  ("Non-finite camera/scene"). Output 30/60 fps tetap benar karena renderer
  cuma memanggil `seek` lebih jarang.
- `lib/build.mjs` merangkai `choreography.js` per job: deklarasi array +
  tiap baris lirik jadi string literal, plus autocomplete, squiggle, badge,
  live-replace, dan shot kamera tiap ~1,1 detik.
- Mesin visual: [LyricsEnrai](https://github.com/enraidev/lyricsenrai).
