#!/usr/bin/env node
// Render satu job studio lirik.
//
// Dua mesin:
//   kode2d   -> renderer 2D (PIL + OpenCV): editor kode, daun jatuh, kamera
//               miring, autocomplete. Cepat (~4 fps @720p) = default.
//   vscode3d -> engine LyricsEnrai (monitor OLED melengkung 3D, WebGL).
//               Berat: di server tanpa GPU cuma ~1 fps, jadi durasinya dibatasi.
//
// Dipanggil oleh server/lirikvid.js:
//   JOB_DIR=/path/ke/job node server/lirikvid/render.mjs
// Progres dilaporkan lewat stdout: "PROGRESS <0-100> <catatan>".

import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import http from 'node:http';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { buildChoreography, normalizeLines, slugFn } from './lib/build.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const JOB_DIR = process.env.JOB_DIR;
if (!JOB_DIR) {
  console.error('JOB_DIR wajib');
  process.exit(2);
}

const job = JSON.parse(fs.readFileSync(path.join(JOB_DIR, 'job.json'), 'utf8'));
const engine = job.engine === 'vscode3d' ? 'vscode3d' : 'kode2d';
const start = Number(job.start || 0);
const duration = Number(job.duration);
const q = job.quality || {};
const width = Number(q.width || 720);
const height = Number(q.height || 1280);
const fps = [30, 60].includes(Number(q.fps)) ? Number(q.fps) : 30;
const AUDIO = job.audio || path.join(JOB_DIR, 'audio.bin');
const OUT = path.join(JOB_DIR, 'out.mp4');
const style = ['oled', 'crisp', 'bold', 'rose'].includes(job.style) ? job.style : 'oled';
const dots = job.dots === true;
// true = baris lirik polos di editor (default sekarang), false = dibungkus
// sintaks kode (`const hati = "..."`) supaya tetap ada versi gaya kode.
const plain = job.plain !== false;
const watermark = String(job.watermark || '').slice(0, 40);


const report = (pct, note = '') => {
  if (!note) return;
  console.log(`PROGRESS ${Math.max(0, Math.min(99, Math.round(pct)))} ${note}`);
};

const lines = normalizeLines(job.lyrics, duration);
if (!lines.length) {
  console.error('Lirik kosong');
  process.exit(4);
}

// Gaya "do.you.think": spasi diganti titik. Diterapkan sekali di sini supaya
// mesin 2D dan 3D dapat teks yang sama.
if (dots) {
  for (const line of lines) {
    const words = String(line.text || '').split(/\s+/).filter(Boolean)
      .map((w) => w.replace(/[,;:.]+$/, ''));
    if (!words.length) continue;
    let text = words.join('.');
    if (!/[.,!?…]$/.test(text)) text += '...';
    line.text = text;
  }
}

const title = String(job.title || 'lirik.ts').slice(0, 40);
const artist = String(job.artist || '').slice(0, 40);
const author = String(job.author || 'ZaveDown').slice(0, 24);
const fnName = job.fnName ? slugFn(job.fnName) : slugFn(title.replace(/\.\w+$/, ''));

function run(cmd, args, { onLine } = {}) {
  return new Promise((resolve, reject) => {
    const child = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '';
    let err = '';
    let buf = '';
    child.stdout.on('data', (d) => {
      out += String(d);
      if (!onLine) return;
      buf += String(d);
      const parts = buf.split('\n');
      buf = parts.pop();
      for (const line of parts) onLine(line);
    });
    child.stderr.on('data', (d) => { err = (err + String(d)).slice(-6000); });
    child.on('error', reject);
    child.on('close', (code) => resolve({ code, out, err }));
  });
}

// ------------------------------------------------------------------ kode2d

const PY = process.env.LIRIKVID_PY || path.join(HERE, 'py', '.venv', 'bin', 'python');
const PY_SCRIPT = path.join(HERE, 'py', 'render_lirik_kode.py');

/** Gabung potongan MP4 hasil worker paralel. Copy stream kalau bisa, encode ulang kalau tidak. */
async function concatParts(parts, outFile) {
  const listFile = path.join(JOB_DIR, 'parts.txt');
  fs.writeFileSync(listFile, parts.map((p) => `file '${path.basename(p)}'`).join('\n') + '\n');
  const base = ['-v', 'error', '-y', '-f', 'concat', '-safe', '0', '-i', listFile];
  let res = await run('ffmpeg', [...base, '-c', 'copy', '-movflags', '+faststart', outFile]);
  const ok = res.code === 0 && fs.existsSync(outFile) && fs.statSync(outFile).size > 8192;
  if (ok) return res;
  // Fallback: sebagian build x264 tidak bisa di-concat copy.
  console.error(res.err);
  return run('ffmpeg', [...base, '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20',
    '-pix_fmt', 'yuv420p', '-movflags', '+faststart', outFile]);
}

async function renderKode2d() {
  report(2, 'memotong audio');
  const wav = path.join(JOB_DIR, 'seg.wav');
  const fadeOut = Math.min(1.4, Math.max(0.25, duration * 0.06));
  const cut = await run('ffmpeg', [
    '-v', 'error', '-y', '-ss', String(start), '-t', String(duration), '-i', AUDIO,
    '-af', `afade=t=in:st=0:d=0.10,afade=t=out:st=${Math.max(0, duration - fadeOut).toFixed(2)}:d=${fadeOut.toFixed(2)}`,
    '-ac', '2', '-ar', '48000', wav,
  ]);
  if (cut.code !== 0) {
    console.error(cut.err);
    process.exit(3);
  }

  const lirikFile = path.join(JOB_DIR, 'lirik.txt');
  fs.writeFileSync(
    lirikFile,
    lines.map((l) => `${l.t.toFixed(2)} | ${l.text}`).join('\n') + '\n',
  );

  const totalFrames = Math.round(duration * fps);
  // Render paralel: tiap worker pegang rentang frame sendiri. Ini yang bikin
  // 360p selesai hitungan detik, bukan belasan menit, di server 4 core.
  const wanted = Number(process.env.LIRIKVID_WORKERS || 4);
  const parts = Math.max(1, Math.min(Number.isFinite(wanted) ? wanted : 4, Math.ceil(totalFrames / 90)));
  const per = Math.ceil(totalFrames / parts);
  const outs = [];
  const doneFrames = new Array(parts).fill(0);
  const pyArgs = (s, e, outFile) => [
    PY_SCRIPT, lirikFile, outFile,
    '--judul', title,
    '--start', String(s), '--end', String(e),
    '--w', String(width), '--h', String(height),
    '--fps', String(fps),
    '--dur', String(duration),
    '--style', style,
    '--dots', '0',
    '--plain', plain ? '1' : '0',
    '--tabname', `${slugFn(String(title).replace(/\.\w+$/, ''))}.${plain ? 'txt' : 'js'}`,
    '--watermark', watermark,
  ];

  report(5, parts > 1 ? `merender ${parts} bagian paralel` : 'merender frame');
  const jobs = [];
  for (let i = 0; i < parts; i++) {
    const s = i * per;
    const e = Math.min(totalFrames, (i + 1) * per);
    if (s >= e) continue;
    const partOut = path.join(JOB_DIR, `part-${i}.mp4`);
    outs.push(partOut);
    const jobIndex = outs.length - 1;
    jobs.push(run(PY, pyArgs(s, e, partOut), {
      onLine: (line) => {
        const m = /^PROGRESS (\d+)/.exec(line.trim());
        if (!m) return;
        doneFrames[jobIndex] = ((e - s) * Number(m[1])) / 100;
        const sum = doneFrames.reduce((a, b) => a + b, 0);
        report(5 + (Math.min(sum, totalFrames) / totalFrames) * 90, 'merender frame');
      },
    }));
  }

  const results = await Promise.all(jobs);
  for (const r of results) {
    if (r.code !== 0) {
      console.error(r.err || r.out);
      process.exit(3);
    }
  }
  for (const [i, f] of outs.entries()) {
    if (!fs.existsSync(f) || fs.statSync(f).size < 4096) {
      console.error(`bagian ${i} kosong`);
      process.exit(5);
    }
  }

  report(96, 'menggabung audio');
  const rawOut = path.join(JOB_DIR, 'video-only.mp4');
  const cat = outs.length === 1
    ? { code: 0 }
    : await concatParts(outs, rawOut);
  if (cat.code !== 0) {
    console.error(cat.err || 'gabung bagian gagal');
    process.exit(3);
  }
  const videoOnly = outs.length === 1 ? outs[0] : rawOut;

  const mux = await run('ffmpeg', [
    '-v', 'error', '-y',
    '-i', videoOnly, '-i', wav,
    '-map', '0:v:0', '-map', '1:a:0',
    '-c:v', 'copy', '-c:a', 'aac', '-b:a', '160k',
    '-shortest', '-movflags', '+faststart',
    OUT,
  ]);
  if (mux.code !== 0) {
    console.error(mux.err);
    process.exit(3);
  }
  await Promise.all([...outs, rawOut, wav, path.join(JOB_DIR, 'parts.txt')]
    .map((f) => fsp.rm(f, { force: true }).catch(() => {})));
}


// --------------------------------------------------------------- vscode3d

const STUDIO = path.join(JOB_DIR, 'studio');
const TEMPLATE = path.join(HERE, 'studio');

async function renderVscode3d() {
  const totalFrames = Math.round(duration * 120);
  report(1, 'memotong audio');
  if (fs.existsSync(STUDIO)) await fsp.rm(STUDIO, { recursive: true, force: true });
  await fsp.cp(TEMPLATE, STUDIO, { recursive: true });

  const extract = await run(process.execPath, [
    path.join(HERE, 'scripts', 'extract_audio_beats.mjs'),
    '--input', AUDIO,
    '--start', String(start),
    '--duration', String(duration),
    '--fade-in', '0.10',
    '--fade-out', String(Math.min(1.4, Math.max(0.25, duration * 0.06)).toFixed(2)),
    '--fps', '120',
    '--outdir', path.join(STUDIO, 'assets'),
  ]);
  if (extract.code !== 0) {
    console.error(extract.err || extract.out);
    process.exit(3);
  }
  let bpm = 110;
  let beatPhase = 0;
  try {
    const env = JSON.parse(fs.readFileSync(path.join(STUDIO, 'assets', 'edit_envelopes.json'), 'utf8'));
    bpm = Number(env.bpm) || bpm;
    beatPhase = Number(env.beatPhase) || 0;
  } catch {}
  report(6, 'mendeteksi beat');

  const choreo = buildChoreography({
    title,
    artist,
    author,
    fnName,
    duration,
    // Fisika engine (spring kamera/kursor) dituning buat step 1/120s: META.fps
    // HARUS tetap 120 walau output-nya 30/60fps, kalau tidak springnya meledak.
    totalFrames,
    bpm,
    beatPhase,
    style: job.style || 'oled',
    lines,
    seed: Number(job.seed) || 2026,
    width,
    height,
    fps: 120,
  });
  fs.writeFileSync(path.join(STUDIO, 'choreography.js'), choreo);
  report(9, 'merangkai kamera');

  const MIME = {
    '.html': 'text/html; charset=utf-8',
    '.js': 'text/javascript; charset=utf-8',
    '.json': 'application/json; charset=utf-8',
    '.ttf': 'font/ttf',
    '.mp3': 'audio/mpeg',
    '.wav': 'audio/wav',
    '.png': 'image/png',
  };
  const server = http.createServer((req, res) => {
    const rel = decodeURIComponent((req.url || '/').split('?')[0]);
    const file = path.resolve(STUDIO, '.' + (rel === '/' ? '/index.html' : rel));
    if (!file.startsWith(STUDIO)) { res.writeHead(403).end(); return; }
    fs.stat(file, (err, st) => {
      if (err || !st.isFile()) { res.writeHead(404).end(); return; }
      res.writeHead(200, {
        'Content-Type': MIME[path.extname(file).toLowerCase()] || 'application/octet-stream',
        'Content-Length': st.size,
        'Cache-Control': 'no-cache',
      });
      fs.createReadStream(file).pipe(res);
    });
  });
  const port = await new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server.address().port)));

  const playwrightPath = [
    process.env.PLAYWRIGHT_PATH,
    path.join(HERE, 'node_modules', 'playwright-core', 'index.mjs'),
    '/root/.hermes/skills/creative/lyricsenrai/node_modules/playwright-core/index.mjs',
  ].find((p) => p && fs.existsSync(p));

  try {
    await new Promise((resolve, reject) => {
      const child = spawn(process.execPath, [path.join(HERE, 'scripts', 'render_120fps.mjs'), '--preset', `${width}p${fps}`], {
        env: {
          ...process.env,
          STUDIO_URL: `http://127.0.0.1:${port}/?capture=1`,
          AUDIO_WAV: path.join(STUDIO, 'assets', 'edit.wav'),
          OUTPUT_MP4: OUT,
          WIDTH: String(width),
          HEIGHT: String(height),
          FPS: String(fps),
          DURATION: String(duration),
          ...(playwrightPath ? { PLAYWRIGHT_PATH: playwrightPath } : {}),
        },
        stdio: ['ignore', 'pipe', 'pipe'],
      });
      let stderr = '';
      let buf = '';
      child.stdout.on('data', (d) => {
        buf += String(d);
        const parts = buf.split('\n');
        buf = parts.pop();
        for (const line of parts) {
          const m = /Rendered (\d+)\/(\d+) \(([\d.]+)%\)/.exec(line);
          if (m) report(9 + (Number(m[3]) / 100) * 90, 'merender frame');
          else if (line.trim()) console.log(`[render] ${line}`);
        }
      });
      child.stderr.on('data', (d) => { stderr = (stderr + String(d)).slice(-6000); });
      child.on('error', reject);
      child.on('close', (code) => {
        if (code === 0) return resolve();
        console.error(stderr);
        return reject(new Error(stderr.trim().split('\n').pop() || `render exit ${code}`));
      });
    });
  } finally {
    server.close();
  }
  await burnWatermark();
}

/** Watermark teks untuk mesin 3D (mesin 2D digambar langsung di Python). */
async function burnWatermark() {
  if (!watermark || !fs.existsSync(OUT)) return;
  const font = [
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
  ].find((p) => fs.existsSync(p));
  const size = Math.max(14, Math.round((30 * width) / 1080));
  const marg = Math.max(10, Math.round((34 * width) / 1080));
  const safe = watermark.replace(/[\\':%]/g, ' ');
  const draw = `drawtext=text='${safe}':x=w-tw-${marg}:y=h-th-${marg}:fontsize=${size}` +
    `:fontcolor=white@0.78:shadowcolor=black@0.55:shadowx=1:shadowy=1` +
    (font ? `:fontfile=${font}` : '');
  const tmp = path.join(JOB_DIR, 'out-wm.mp4');
  const res = await run('ffmpeg', ['-v', 'error', '-y', '-i', OUT, '-vf', draw,
    '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18', '-pix_fmt', 'yuv420p',
    '-c:a', 'copy', '-movflags', '+faststart', tmp]);
  if (res.code === 0 && fs.existsSync(tmp) && fs.statSync(tmp).size > 4096) {
    fs.renameSync(tmp, OUT);
  } else {
    console.error(res.err || 'watermark 3D gagal');
    await fsp.rm(tmp, { force: true }).catch(() => {});
  }
}

if (engine === 'vscode3d') await renderVscode3d();
else await renderKode2d();

if (!fs.existsSync(OUT) || fs.statSync(OUT).size < 4096) {
  console.error('output kosong');
  process.exit(5);
}
console.log('PROGRESS 100 selesai');
console.log(`DONE ${OUT}`);
