# ZaveDown

Aplikasi Android **downloader all-platform**. Tempel satu link, ZaveDown cari
videonya (tanpa watermark kalau platform mengizinkan) lalu unduh ke HP.

Bukan website — ini aplikasi Android native (Flutter/Dart).

## Tampilan

UI-nya mengikuti gaya **api.zavedya.id**: neo-brutalist — sudut tajam, border
hitam 2px, hard offset shadow, accent merah `#F02719`, font Anton + DM Mono +
Nunito. Ada mode terang & gelap.

## Fitur

- **Antrian unduhan** — semua unduhan (satu link, pilih kualitas, atau batch)
  masuk ke satu antrian; progres, batal, ulangi, buka/bagikan dari layar
  Unduhan.
- **Batch / multi-link** — tempel banyak link sekaligus (satu per baris),
  ZaveDown selesaikan semuanya lalu masukkan ke antrian otomatis (kualitas
  terbaik non-watermark).
- **Galeri riwayat** — semua file yang tersimpan tampil sebagai grid thumbnail;
  buka, bagikan, buka folder, atau hapus per file / semua.
- **Riwayat link** — 20 link terakhir, tap untuk ulangi.
- Mode terang & gelap (Sistem / Terang / Gelap di Pengaturan).

## Cara ambil link (engine)

ZaveDown pakai **rantai provider** — sumber pertama yang berhasil dipakai:

| Platform | Sumber (scrape) | Status |
|---|---|---|
| TikTok | `ssstik.io` (token + POST) -> fallback `tikwm.com` (JSON) | langsung jalan |
| Twitter / X | `fxtwitter.com` (JSON publik) | langsung jalan |
| YouTube, Instagram, Facebook, Reddit, Pinterest, Spotify, dll | **fallback server** (api.zavedya.id: `aio` / `ytmp3v2` / `ytmp4v2`) | butuh API key di Pengaturan |

Semua request pakai User-Agent browser mobile, jadi lolos gate UA yang dipakai
banyak situs downloader.

Nambah situs scrape baru: buat class di `lib/services/providers/` yang
implement `DownloadProvider`, lalu daftarkan di `lib/services/engine.dart`.
Tidak ada bagian lain yang perlu diubah.

## Build

APK dibangun otomatis oleh GitHub Actions (`.github/workflows/build-apk.yml`):

- push ke `main` -> artifact `zavedown-apk`
- push tag `v*` -> GitHub Release berisi APK

Build lokal:

```bash
flutter pub get
flutter build apk --release
# hasil: build/app/outputs/flutter-apk/app-release.apk
```

## Struktur

```
lib/
  core/            theme + widget neo-brutalist (NeoCard, NeoButton, ...)
  models/          MediaResult, DownloadOption
  services/
    engine.dart    rantai provider
    platform.dart  deteksi platform dari URL
    downloader.dart simpan file + progress (+ cancel)
    download_manager.dart  antrian unduhan (satu slot, FIFO)
    history_store.dart     riwayat unduhan persisten (galeri)
    providers/     ssstik, tikwm, fxtwitter, api_fallback
  screens/         home, result, queue (Unduhan), gallery (Galeri), settings
```
