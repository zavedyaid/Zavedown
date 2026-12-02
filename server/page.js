'use strict';

/**
 * The landing page: one server-rendered HTML string, neo-brutalist like the app
 * (sharp corners, 2px borders, hard offset shadows, red accent, Anton/DMMono).
 *
 * Everything the page shows comes from the release manifest, so a new tag
 * updates the site with no deploy: version, sizes, changelog, delta sizes.
 */

const ABI_LABEL = {
  'arm64-v8a': 'arm64-v8a',
  'armeabi-v7a': 'armeabi-v7a',
  'x86_64': 'x86_64',
};

const ABI_HINT = {
  'arm64-v8a': 'HP Android modern (2017 ke atas) — pilih ini kalau ragu',
  'armeabi-v7a': 'HP 32-bit lama',
  'x86_64': 'emulator / Chromebook',
};

const ABI_OFFSET = { 'arm64-v8a': 2000, 'armeabi-v7a': 1000, x86_64: 4000 };

const KIND_COLOR = {
  fitur: '#128A4B',
  api: '#29B6F6',
  fix: '#B26A00',
  tampilan: '#F4483A',
  internal: '#9a9a9a',
};

const KIND_LABEL = {
  fitur: 'FITUR',
  api: 'API',
  fix: 'FIX',
  tampilan: 'TAMPILAN',
  internal: 'INTERNAL',
};

function esc(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

/** 12807 (arm64) -> "1.8.7" */
function versionFromCode(code, abi) {
  const base = Number(code) - (ABI_OFFSET[abi] || 0);
  if (!Number.isFinite(base) || base <= 0) return null;
  const major = Math.floor(base / 10000);
  const minor = Math.floor(base / 100) % 100;
  const patch = base % 100;
  return `${major}.${minor}.${patch}`;
}

function renderChip(text, icon) {
  return `<span class="chip">${icon ? `<span class="chip-i">${icon}</span>` : ''}${esc(text)}</span>`;
}

function renderChanges(info) {
  const changes = Array.isArray(info?.changes) ? info.changes : [];
  if (!changes.length) return '';
  const rows = changes
    .slice(0, 10)
    .map((c) => {
      const kind = (c.kind || 'internal').toLowerCase();
      const color = KIND_COLOR[kind] || KIND_COLOR.internal;
      const label = KIND_LABEL[kind] || 'UPDATE';
      return `<li><span class="tag" style="color:${color};border-color:${color}">${label}</span>
        <span class="txt">${esc(c.text)}</span></li>`;
    })
    .join('\n');
  return `<ul class="changes">${rows}</ul>`;
}

function renderDownloads(info, fmtBytes) {
  const abis = info?.abis && typeof info.abis === 'object' ? info.abis : {};
  const order = ['arm64-v8a', 'armeabi-v7a', 'x86_64'].filter((abi) => abis[abi]);
  if (!order.length) {
    return `<div class="card pad">
      <h3>APK</h3>
      <p class="muted">Daftar APK belum bisa dibaca dari GitHub. Ambil langsung dari
      <a href="https://github.com/zavedyaid/zavedown/releases/latest" rel="noopener">halaman release</a>.</p>
    </div>`;
  }
  return order
    .map((abi, index) => {
      const asset = abis[abi];
      const size = asset.size ? `<span class="mono">${esc(fmtBytes(asset.size))}</span>` : '';
      return `<div class="dl ${index === 0 ? 'primary' : ''}">
        <div class="dl-top">
          <span class="abi">${esc(ABI_LABEL[abi] || abi)}</span>
          ${index === 0 ? '<span class="badge">PALING COCOK</span>' : ''}
        </div>
        <p class="hint">${esc(ABI_HINT[abi] || '')}</p>
        <a class="btn ${index === 0 ? 'btn-main' : ''}" href="/apk/${abi}" download>
          <span class="btn-t">Unduh APK</span>
          <span class="btn-s">${size}</span>
        </a>
      </div>`;
    })
    .join('\n');
}

function renderDelta(info, fmtBytes) {
  const arm = info?.abis?.['arm64-v8a'];
  const patches = Array.isArray(arm?.patches) ? arm.patches.slice() : [];
  if (!patches.length) return '';
  patches.sort((a, b) => (b.fromVersionCode || 0) - (a.fromVersionCode || 0));
  const rows = patches
    .map((patch) => {
      const from = versionFromCode(patch.fromVersionCode, 'arm64-v8a') || String(patch.fromVersionCode || '?');
      return `<li><span class="mono">dari v${esc(from)}</span><span class="mono accent">±${esc(fmtBytes(patch.size))}</span></li>`;
    })
    .join('');
  const smallest = patches.reduce((min, p) => (p.size > 0 && (!min || p.size < min) ? p.size : min), 0);
  const headline = smallest ? `±${fmtBytes(smallest)}` : 'beberapa MB';
  return `<section class="card pad update-box" id="update">
    <div class="eyebrow">UPDATE DI DALAM APP</div>
    <h3>Sudah pakai ZaveDown? Update-nya ${esc(headline)}, bukan ${esc(info?.size ? fmtBytes(info.size) : '20 MB')}.</h3>
    <p class="muted">App mengunduh selisihnya saja (patch bsdiff) dari server ini, lalu menyusun APK baru
    di HP dan memasangnya. APK penuh cuma dipakai kalau versi terpasang terlalu tua untuk di-patch.</p>
    <ul class="deltas">${rows}</ul>
  </section>`;
}

function renderPage({ self, repo, info, fmtBytes, abis }) {
  const version = info?.versionName ? `v${info.versionName}` : 'terbaru';
  const size = info?.size ? fmtBytes(info.size) : '';
  const changes = renderChanges(info);
  const downloads = renderDownloads(info, fmtBytes);
  const delta = renderDelta(info, fmtBytes);
  const armPatches = Array.isArray(info?.abis?.['arm64-v8a']?.patches)
    ? info.abis['arm64-v8a'].patches
    : [];
  const smallestDelta = armPatches.reduce((min, p) => (p.size > 0 && (!min || p.size < min) ? p.size : min), 0);
  const deltaChip = smallestDelta ? `update ±${fmtBytes(smallestDelta)}` : 'update kecil';
  const published = info?.versionName ? `Rilis ${esc(version)}` : 'Rilis terbaru';
  const year = new Date().getFullYear();

  return `<!doctype html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>ZaveDown ${esc(version)} — downloader all-in-one, scrape di HP</title>
<meta name="description" content="ZaveDown: downloader TikTok, YouTube, Facebook, Twitter/X, Instagram, Pinterest, TeraBox yang scrape langsung di HP. Tanpa server, tanpa API key. Unduh APK ${esc(version)}.">
<meta property="og:title" content="ZaveDown ${esc(version)} — downloader all-in-one">
<meta property="og:description" content="Scrape langsung di HP. Tanpa server, tanpa API key. Unduh APK terbaru di sini.">
<meta property="og:type" content="website">
<meta property="og:url" content="${esc(self)}/">
<meta property="og:image" content="${esc(self)}/brand/logo_tile.png">
<link rel="icon" href="/brand/logo.png">
<link rel="canonical" href="${esc(self)}/">
<style>
  @font-face{font-family:Anton;src:url(/fonts/Anton-Regular.ttf) format('truetype');font-display:swap}
  @font-face{font-family:DMMono;src:url(/fonts/DMMono-Regular.ttf) format('truetype');font-display:swap}
  @font-face{font-family:DMMono;src:url(/fonts/DMMono-Medium.ttf) format('truetype');font-weight:600;font-display:swap}
  :root{
    --bg:#131316; --card:#1D1D20; --muted:#2A2A2E; --ink:#F5F5F5; --dim:#B4B4B8;
    --line:#F5F5F5; --accent:#F4483A; --ok:#128A4B;
  }
  *{box-sizing:border-box}
  html,body{margin:0;padding:0}
  body{
    background:var(--bg); color:var(--ink);
    font-family:DMMono,ui-monospace,SFMono-Regular,Menlo,monospace;
    font-size:14px; line-height:1.6;
    background-image:radial-gradient(circle at 12% -10%,rgba(244,72,58,.18),transparent 45%),radial-gradient(circle at 92% 6%,rgba(41,182,246,.12),transparent 42%);
    background-repeat:no-repeat;
  }
  a{color:var(--ink)}
  .wrap{max-width:1080px;margin:0 auto;padding:0 18px}
  header{border-bottom:2px solid var(--line);background:rgba(19,19,22,.85);position:sticky;top:0;z-index:9;backdrop-filter:blur(6px)}
  .nav{display:flex;align-items:center;gap:14px;height:64px}
  .brand{display:flex;align-items:center;gap:10px;font-family:Anton,sans-serif;font-size:22px;letter-spacing:.5px;text-decoration:none}
  .brand img{width:34px;height:34px;border:2px solid var(--line);background:#fff}
  .nav .sp{flex:1}
  .nav a.link{text-decoration:none;font-size:12px;letter-spacing:.6px;color:var(--dim)}
  .nav a.link:hover{color:var(--ink)}
  @media(max-width:640px){.nav a.link.hide{display:none}}
  main{padding:34px 0 60px}
  .hero{display:grid;grid-template-columns:1.15fr .85fr;gap:26px;align-items:start}
  @media(max-width:860px){.hero{grid-template-columns:1fr}}
  h1{font-family:Anton,sans-serif;font-size:clamp(34px,6vw,58px);line-height:1.08;letter-spacing:.5px;margin:0 0 16px}
  h1 em{color:var(--accent);font-style:normal}
  .lead{color:var(--dim);max-width:52ch;margin:0 0 18px}
  .chips{display:flex;flex-wrap:wrap;gap:8px;margin:0 0 22px}
  .chip{display:inline-flex;align-items:center;gap:6px;border:2px solid var(--line);padding:5px 9px;font-size:11px;line-height:1.25;letter-spacing:.5px;background:var(--card)}
  .chip-i{color:var(--accent)}
  .cta{display:flex;flex-wrap:wrap;gap:10px;align-items:center}
  .btn{
    display:inline-flex;flex-direction:column;gap:2px;text-decoration:none;
    border:2px solid var(--line);background:var(--card);padding:11px 16px;
    box-shadow:4px 4px 0 var(--line);transition:transform .06s ease,box-shadow .06s ease;
  }
  .btn:hover{transform:translate(-1px,-1px);box-shadow:6px 6px 0 var(--line)}
  .btn:active{transform:translate(3px,3px);box-shadow:1px 1px 0 var(--line)}
  .btn-main{background:var(--accent);border-color:var(--line);box-shadow:4px 4px 0 var(--line)}
  .btn-t{font-family:Anton,sans-serif;font-size:17px;letter-spacing:.6px}
  .btn-s{font-size:11px;color:rgba(19,19,22,.75)}
  .card{border:2px solid var(--line);background:var(--card);box-shadow:6px 6px 0 rgba(245,245,245,.92)}
  .card.pad{padding:18px}
  .dark .card{box-shadow:6px 6px 0 var(--line)}
  .card h3{font-family:Anton,sans-serif;font-size:20px;letter-spacing:.4px;margin:0 0 10px}
  .eyebrow{font-size:10px;letter-spacing:1.4px;color:var(--accent);margin-bottom:6px}
  .muted{color:var(--dim);font-size:12.5px}
  .mono{font-family:DMMono,monospace}
  .accent{color:var(--accent)}
  section{margin-top:34px}
  .sec-h{display:flex;align-items:baseline;gap:10px;margin:0 0 14px}
  .sec-h h2{font-family:Anton,sans-serif;font-size:26px;letter-spacing:.5px;margin:0}
  .sec-h .line{flex:1;border-top:2px solid var(--line);opacity:.35}
  .dl-grid{display:grid;grid-template-columns:repeat(3,1fr);gap:14px}
  @media(max-width:860px){.dl-grid{grid-template-columns:1fr}}
  .dl{border:2px solid var(--line);background:var(--card);padding:14px;display:flex;flex-direction:column;gap:8px;box-shadow:4px 4px 0 rgba(245,245,245,.9)}
  .dl.primary{background:linear-gradient(180deg,rgba(244,72,58,.12),var(--card))}
  .dl-top{display:flex;align-items:center;justify-content:space-between;gap:8px}
  .abi{font-family:Anton,sans-serif;font-size:18px;letter-spacing:.5px}
  .badge{font-size:9px;letter-spacing:1px;border:2px solid var(--ok);color:var(--ok);padding:2px 5px}
  .hint{color:var(--dim);font-size:11.5px;margin:0;min-height:32px}
  .dl .btn{width:100%}
  .changes{list-style:none;margin:0;padding:0;display:grid;gap:8px}
  .changes li{display:flex;gap:10px;align-items:flex-start;border-left:2px solid var(--muted);padding-left:10px}
  .tag{font-size:8.5px;letter-spacing:.6px;border:2px solid;padding:1px 4px;white-space:nowrap;margin-top:1px}
  .txt{font-size:12.5px}
  .update-box{background:linear-gradient(180deg,rgba(18,138,75,.14),var(--card))}
  .deltas{list-style:none;margin:12px 0 0;padding:0;display:flex;flex-wrap:wrap;gap:8px}
  .deltas li{display:flex;gap:8px;border:2px solid var(--muted);padding:5px 9px;font-size:11.5px;background:rgba(19,19,22,.5)}
  .steps{counter-reset:s;list-style:none;margin:0;padding:0;display:grid;gap:10px;grid-template-columns:repeat(2,1fr)}
  @media(max-width:700px){.steps{grid-template-columns:1fr}}
  .steps li{counter-increment:s;border:2px solid var(--muted);padding:12px 14px 12px 46px;position:relative;background:var(--card)}
  .steps li:before{content:counter(s);position:absolute;left:12px;top:10px;font-family:Anton,sans-serif;font-size:20px;color:var(--accent)}
  .steps b{display:block;font-family:Anton,sans-serif;letter-spacing:.4px;font-size:15px;margin-bottom:2px}
  .steps span{color:var(--dim);font-size:11.5px}
  .plats{display:flex;flex-wrap:wrap;gap:8px}
  .plats span{border:2px solid var(--muted);padding:5px 9px;font-size:11.5px;background:var(--card)}
  footer{border-top:2px solid var(--line);padding:22px 0 40px;color:var(--dim);font-size:11.5px}
  footer .row{display:flex;flex-wrap:wrap;gap:14px;justify-content:space-between}
  code{background:var(--muted);padding:1px 4px;font-size:11.5px}
</style>
</head>
<body>
<header>
  <div class="wrap nav">
    <a class="brand" href="/"><img src="/brand/logo.png" alt="ZaveDown">ZaveDown</a>
    <span class="sp"></span>
    <a class="link hide" href="#unduh">UNDUH</a>
    <a class="link hide" href="#update">UPDATE</a>
    <a class="link hide" href="#changelog">CHANGELOG</a>
    <a class="link" href="https://github.com/${esc(repo)}" rel="noopener">GITHUB ↗</a>
  </div>
</header>

<main class="wrap">
  <div class="hero">
    <div>
      <h1>Downloader all-in-one.<br>Scrape <em>langsung di HP</em>.</h1>
      <p class="lead">TikTok, YouTube, Facebook, Twitter/X, Instagram, Pinterest, TeraBox — tanpa server,
      tanpa API key. Pencarian video/audio/foto juga ada di dalam app, dan update-nya cuma beberapa MB.</p>
      <div class="chips">
        ${renderChip(version, '◆')}
        ${renderChip(size ? `${size} (arm64-v8a)` : 'APK per ABI', '↓')}
        ${renderChip(deltaChip, '⚡')}
        ${renderChip('tanpa server', '◎')}
      </div>
      <div class="cta">
        <a class="btn btn-main" href="/apk/arm64-v8a" download><span class="btn-t">UNDUH APK</span><span class="btn-s">${esc(size || 'arm64-v8a')}</span></a>
        <a class="btn" href="/latest.json"><span class="btn-t">MANIFEST</span><span class="btn-s">latest.json</span></a>
      </div>
      <p class="muted" style="margin-top:12px">${published}. APK juga tetap public di GitHub —
      <a href="https://github.com/${esc(repo)}/releases/latest" rel="noopener">halaman release</a>.</p>
    </div>
    <div class="card pad">
      <div class="eyebrow">APA YANG BARU</div>
      ${changes || '<p class="muted">Belum ada catatan rilis.</p>'}
      <p class="muted" style="margin:12px 0 0">Versi terpasang di HP lama-kelamaan harus update — tombol
      download otomatis dikunci sampai app-nya diperbarui.</p>
    </div>
  </div>

  ${delta}

  <section id="unduh">
    <div class="sec-h"><h2>UNDUH APK</h2><span class="line"></span><span class="mono muted">${esc(version)}</span></div>
    <div class="dl-grid">${downloads}</div>
    <p class="muted" style="margin-top:10px">APK dipecah per ABI, jadi ukurannya lebih kecil dari satu APK
    universal. File di atas dilayani server ini; sumber aslinya release GitHub (public).</p>
  </section>

  <section id="changelog">
    <div class="sec-h"><h2>CHANGELOG</h2><span class="line"></span><span class="mono muted">${esc(version)}</span></div>
    <div class="card pad">${changes || '<p class="muted">Belum ada catatan rilis untuk versi ini.</p>'}</div>
  </section>

  <section>
    <div class="sec-h"><h2>CARA PASANG</h2><span class="line"></span></div>
    <ol class="steps">
      <li><b>Unduh APK</b><span>Pilih sesuai ABI HP. Ragu? Ambil arm64-v8a.</span></li>
      <li><b>Buka filenya</b><span>Chrome biasanya menanyakan izin "instal aplikasi tak dikenal" — izinkan.</span></li>
      <li><b>Pasang</b><span>Kalau sudah ada ZaveDown versi lama, Android menawarkan Update — pilih itu.</span></li>
      <li><b>Selesai</b><span>Berikutnya update cukup dari dialog di dalam app, cuma beberapa MB.</span></li>
    </ol>
  </section>

  <section>
    <div class="sec-h"><h2>PLATFORM</h2><span class="line"></span></div>
    <div class="plats">
      <span>TikTok</span><span>YouTube</span><span>Facebook</span><span>Twitter / X</span>
      <span>Instagram</span><span>Pinterest</span><span>TeraBox</span><span>link media langsung</span>
    </div>
  </section>
</main>

<footer>
  <div class="wrap row">
    <span>ZaveDown ${esc(version)} · dibangun dari release GitHub <a href="https://github.com/${esc(repo)}" rel="noopener">${esc(repo)}</a></span>
    <span>server: ${esc(self.replace(/^https?:\/\//, ''))} · ${year}</span>
  </div>
</footer>
</body>
</html>`;
}

module.exports = { renderPage };
