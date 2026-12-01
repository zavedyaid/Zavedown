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
- **Auto update** — cek versi baru saat dibuka (throttled), unduh + verifikasi
  SHA-256, lalu serahkan ke installer Android. Manual lewat Pengaturan >
  Periksa update.
- Mode terang & gelap (Sistem / Terang / Gelap di Pengaturan).

## Cara ambil link (engine)

ZaveDown pakai **rantai scraper on-device** — sumber pertama yang berhasil
dipakai:

| Platform | Sumber (scrape) | Status |
|---|---|---|
| TikTok | `ssstik.io` (token + POST) -> fallback `tikwm.com` (JSON) | langsung jalan |
| Twitter / X | `fxtwitter.com` (JSON publik) | langsung jalan |

Platform lain (YouTube, Instagram, Facebook, dll) belum didukung karena tidak
ada server fallback — link-nya akan ditolak dengan pesan yang jelas.

Semua request pakai User-Agent browser mobile, jadi lolos gate UA yang dipakai
banyak situs downloader.

Nambah situs scrape baru: buat class di `lib/services/providers/` yang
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
  models/          MediaResult, DownloadOption
  services/
    engine.dart    rantai scraper on-device
    platform.dart  deteksi platform dari URL
    downloader.dart simpan file + progress (+ cancel)
    download_manager.dart  antrian unduhan (satu slot, FIFO)
    history_store.dart     riwayat unduhan persisten (galeri)
    updater.dart           cek + unduh + verifikasi APK update
    providers/     ssstik, tikwm, fxtwitter
  screens/         home, result, queue (Unduhan), gallery (Galeri), settings,
                   update
```
