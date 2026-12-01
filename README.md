# ZaveDown

Aplikasi Android **downloader yang scrape langsung di HP**. Tempel satu link,
ZaveDown cari videonya (tanpa watermark kalau platform mengizinkan) lalu unduh
ke HP.

Bukan website — ini aplikasi Android native (Flutter/Dart).

**Tanpa server. Tanpa API key. Tanpa `api.zavedya.id`.** Semua resolusi link
jalan di perangkat lewat scraper.

## Tampilan

UI neo-brutalist — sudut tajam, border hitam 2px, hard offset shadow, accent
merah `#F02719`, font Anton + DM Mono + Nunito. Ada mode terang & gelap.

Beranda berbentuk landing page: hero + status "System Status: Active", kartu
input link, marquee daftar platform, section **How to Use** (4 langkah bergambar
doodle), grid fitur, kartu Tentang, dan footer.

Animasi: logo beranimasi (panah naik-turun), headline muncul kata per kata,
angka statistik menghitung naik, tombol & kartu "tekan ke dalam shadow",
pergantian halaman fade + naik, loader kotak-berputar, pulsing dot, marquee
berjalan, chip "ada link di clipboard" yang muncul sendiri saat app dibuka lagi.

Logo: monogram **ZD** bersambung (angular, huruf Z dan D menyatu) dengan palet
biru — dipakai sebagai ikon launcher (legacy + adaptive Android 8+, backing
putih) sekaligus logo in-app, jadi ikon dan header pakai mark yang sama.
Digenerate oleh `tool/gen_icon.py`.

## Fitur

- **Preview lengkap** — begitu link berhasil, tampil cover / video (tap to
  play), slideshow foto yang bisa di-slide, caption + tombol *Salin Caption*,
  kartu author (foto profil + username), statistik (Views / Likes / Comments /
  Shares), dan **3 komentar teratas** beserta foto profil & jumlah like.
- **Pilih format & kualitas** — Video HD tanpa watermark, Video Standard
  (watermarked), atau Audio MP3. Pilih salah satu, tekan Download.
- **Download priority** — Low / Medium / High.
- **Schedule download** — jadwalkan unduhan pada jam tertentu.
- **Antrian unduhan** — semua unduhan (satu link, pilih kualitas, atau batch)
  masuk ke satu antrian; progres, batal, ulangi, buka/bagikan dari layar
  Unduhan.
- **Batch / multi-link** — tempel banyak link sekaligus (satu per baris),
  ZaveDown selesaikan semuanya lalu masukkan ke antrian otomatis (kualitas
  terbaik non-watermark).
- **Galeri riwayat** — semua file yang tersimpan tampil sebagai grid thumbnail;
  buka, bagikan, buka folder, atau hapus per file / semua.
- **Halaman "How to Use"** — 4 langkah bergambar (doodle tangan) + kartu fitur
  di beranda, plus marquee daftar platform.
- **Tentang** — info aplikasi + pembuat.
- **Notifikasi pengembangan** — popup sekali di pembukaan pertama.
- **Chip clipboard** — begitu app dibuka lagi, link yang ada di clipboard
  langsung ditawarkan sebagai chip sekali-tap di atas kolom input.
- **Auto update** — cek versi baru saat dibuka (throttled), unduh + verifikasi
  SHA-256, lalu serahkan ke installer Android. Manual lewat Pengaturan >
  Periksa update.
- Mode terang & gelap (Sistem / Terang / Gelap di Pengaturan).

## Cara ambil link (engine)

ZaveDown pakai **rantai scraper on-device**: beberapa sumber dicoba berurutan,
sumber pertama yang berhasil yang dipakai. Sumbernya sengaja tidak didaftar di
sini maupun di dalam aplikasi.

| Platform | Status |
|---|---|
| TikTok (video, foto/slideshow, audio) | langsung jalan |
| Twitter / X | langsung jalan |

Platform lain (YouTube, Instagram, Facebook, Pinterest, dll) belum didukung
karena tidak ada server fallback — link-nya akan ditolak dengan pesan yang
jelas. Daftar platform tampil di beranda sebagai target berikutnya.

Semua request pakai User-Agent browser mobile, jadi lolos gate UA yang dipakai
banyak situs downloader.

Nambah sumber scrape baru: buat class di `lib/services/providers/` yang
implement `DownloadProvider`, lalu daftarkan di `lib/services/engine.dart`.
Tidak ada bagian lain yang perlu diubah.

## Auto update

Aplikasi membandingkan `versionCode` terpasang dengan manifest rilis:

```
https://github.com/zavedyaid/zavedown/releases/latest/download/latest.json
```

Setiap rilis menerbitkan `zavedown.apk` (nama tetap) + `latest.json`
(`versionCode`, `versionName`, `apkUrl`, `sha256`). APK diverifikasi SHA-256
sebelum diserahkan ke installer Android. Signing release pakai keystore tetap
(secret `KEYSTORE_BASE64`) — kalau keystore berubah, update in-place gagal.

## Build

APK dibangun otomatis oleh GitHub Actions (`.github/workflows/build-apk.yml`):

- push ke `main` -> artifact `zavedown-apk`
- push tag `v*` -> GitHub Release berisi `zavedown.apk`, `latest.json`, dan
  `ZaveDown-<versi>.apk`

Build lokal:

```bash
flutter pub get
flutter build apk --release
# hasil: build/app/outputs/flutter-apk/app-release.apk
```

Untuk release lokal yang ter-sign, set env `ZAVEDOWN_KEYSTORE`,
`ZAVEDOWN_KEYSTORE_PASSWORD`, `ZAVEDOWN_KEY_ALIAS`, `ZAVEDOWN_KEY_PASSWORD`.

## Struktur

```
lib/
  core/            theme + widget neo-brutalist (NeoCard, NeoButton, ...)
                   anim.dart  animasi (loader, pulsing dot, marquee, enter-fade)
  models/          MediaResult, DownloadOption, MediaStats, MediaComment
  widgets/         howto.dart  section "How to Use" + kartu fitur
  services/
    engine.dart    rantai scraper on-device
    platform.dart  deteksi platform dari URL
    downloader.dart simpan file + progress (+ cancel)
    download_manager.dart  antrian unduhan (satu slot, FIFO) + schedule
    history_store.dart     riwayat unduhan persisten (galeri)
    updater.dart           cek + unduh + verifikasi APK update
    providers/     sumber scrape (nama sengaja tidak didaftar di dokumen publik)
  screens/         home, result, queue (Unduhan), gallery (Galeri), settings,
                   update, about
assets/howto/      ilustrasi langkah (doodle tangan, di-generate)
assets/brand/      logo aplikasi (di-generate)
tool/              probe.dart (uji scraper di host), gen_howto.py, gen_icon.py
```

Regenerate aset: `python3 tool/gen_howto.py` (ilustrasi langkah),
`python3 tool/gen_icon.py` (ikon launcher + logo brand).
Uji scraper tanpa emulator: `dart run tool/probe.dart`.
