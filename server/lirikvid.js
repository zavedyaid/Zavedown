'use strict';

/**
 * Studio Lirik — render video lirik gaya VS Code kinetic typography.
 *
 * Mesin visualnya LyricsEnrai (github.com/enraidev/lyricsenrai), dipasang di
 * server/lirikvid/studio. Modul ini cuma ngurus: upload lagu, potong bagian
 * yang dipilih (start + durasi), lalu render MP4 lewat child process
 * server/lirikvid/render.mjs.
 *
 * Alur:
 *   1. POST /lirikvid/api/upload   (body = file audio) -> kode + durasi lagu
 *   2. POST /lirikvid/api/render   (JSON: mulai, durasi, lirik, style)
 *   3. GET  /lirikvid/api/status?code=   polling progres
 *   4. GET  /lirikvid/api/result?code=   MP4 (Range, bisa langsung <video>)
 */

const fs = require('node:fs');
const fsp = require('node:fs/promises');
const path = require('node:path');
const { spawn, execFile } = require('node:child_process');
const { promisify } = require('node:util');

const execFileAsync = promisify(execFile);

const PREFIX = '/lirikvid';
const SPOOL = process.env.LIRIKVID_DIR || path.join(__dirname, '.spool', 'lirikvid');
const MAX_BYTES = Number(process.env.LIRIKVID_MAX_BYTES || 32 * 1024 * 1024);
const MAX_SECONDS = Number(process.env.LIRIKVID_MAX_SECONDS || 90);
const MIN_SECONDS = 3;
const PAGE = path.join(__dirname, 'public', 'lirikvid.html');
const RENDERER = path.join(__dirname, 'lirikvid', 'render.mjs');

const CODE_RE = /^[A-Z0-9]{4,10}$/;
const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

const QUALITIES = {
  p360: { label: '360×640 · tercepat', width: 360, height: 640 },
  p720: { label: '720×1280 · standar', width: 720, height: 1280 },
  p1080: { label: '1080×1920 · HD', width: 1080, height: 1920 },
};
// Nama lama tetap diterima biar app versi lama tidak langsung rusak.
const QUALITY_ALIAS = { cepat: 'p720', hd: 'p1080', '360': 'p360', '720': 'p720', '1080': 'p1080' };
const FPS_OPTIONS = [30, 60];
const MAX_3D_SECONDS = Number(process.env.LIRIKVID_MAX_3D_SECONDS || 20);

const STYLE_KEYS = ['oled', 'crisp', 'bold', 'rose'];

const qualityList = () => Object.entries(QUALITIES).map(([key, v]) => ({
  key, label: v.label, width: v.width, height: v.height,
}));

/** code -> { state, percent, note, error, ... } */
const jobs = new Map();
let queue = Promise.resolve();

fs.mkdirSync(SPOOL, { recursive: true });
const log = (...args) => console.log('[lirikvid]', ...args);

function newCode() {
  for (let attempt = 0; attempt < 20; attempt++) {
    let code = '';
    for (let i = 0; i < 6; i++) code += ALPHABET[Math.floor(Math.random() * ALPHABET.length)];
    if (!fs.existsSync(path.join(SPOOL, code))) return code;
  }
  return `L${Date.now().toString(36).toUpperCase().slice(-5)}`;
}

const readJson = (file) => {
  try {
    return JSON.parse(fs.readFileSync(file, 'utf8'));
  } catch {
    return null;
  }
};

function writeJson(file, value) {
  const tmp = `${file}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(value, null, 2));
  fs.renameSync(tmp, file);
}

function codeOf(url) {
  const raw = String(url.searchParams.get('code') || '').trim().toUpperCase();
  return CODE_RE.test(raw) ? raw : null;
}

function sessionOf(code) {
  const dir = path.join(SPOOL, code);
  const meta = readJson(path.join(dir, 'session.json'));
  if (!meta) return null;
  return { dir, meta };
}

function jobState(code, dir) {
  const persisted = readJson(path.join(dir, 'render.json'));
  const live = jobs.get(code);
  const src = live || persisted || {};
  return {
    state: src.state || 'idle',
    percent: src.percent || 0,
    note: src.note || '',
    quality: src.quality || null,
    fps: src.fps || null,
    style: src.style || null,
    dots: !!src.dots,
    watermark: src.watermark || '',
    error: src.error || null,
    startedAt: src.startedAt || null,
    finishedAt: src.finishedAt || null,
    duration: src.duration || 0,
    elapsed: src.startedAt && src.state === 'rendering'
      ? Math.round((Date.now() - new Date(src.startedAt).getTime()) / 1000)
      : null,
  };
}

const OUT = (dir) => path.join(dir, 'out.mp4');
const SOURCE = (dir) => path.join(dir, 'audio.bin');

async function probeAudio(file) {
  try {
    const { stdout } = await execFileAsync(
      'ffprobe',
      ['-v', 'error', '-print_format', 'json', '-show_format', '-show_streams', file],
      { maxBuffer: 4 * 1024 * 1024 },
    );
    const json = JSON.parse(stdout);
    const audio = (json.streams || []).find((s) => s.codec_type === 'audio') || null;
    return {
      duration: Number(json.format?.duration) || 0,
      size: Number(json.format?.size) || 0,
      codec: audio?.codec_name || null,
      channels: audio?.channels || 0,
      sampleRate: Number(audio?.sample_rate) || 0,
      hasAudio: !!audio,
    };
  } catch {
    return null;
  }
}

// API publik: siapa pun boleh memanggil dari browser/app lain.
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, X-File-Name, Range',
  'Access-Control-Expose-Headers': 'Content-Range, Accept-Ranges, Content-Length',
  'Access-Control-Max-Age': '86400',
};

function streamFile(req, res, file, { download = false, type = 'video/mp4' } = {}) {
  const stat = fs.statSync(file);
  const range = req.headers.range;
  const name = path.basename(file);
  const headers = {
    ...CORS,
    'Content-Type': type,
    'Accept-Ranges': 'bytes',
    'Cache-Control': 'no-store',
    ...(download ? { 'Content-Disposition': `attachment; filename="${name}"` } : {}),
  };

  if (range) {
    const m = /bytes=(\d*)-(\d*)/.exec(range);
    const start = m && m[1] ? Number(m[1]) : 0;
    const end = m && m[2] ? Number(m[2]) : stat.size - 1;
    if (start >= stat.size || end < start) {
      res.writeHead(416, { 'Content-Range': `bytes */${stat.size}` }).end();
      return;
    }
    res.writeHead(206, {
      ...headers,
      'Content-Range': `bytes ${start}-${end}/${stat.size}`,
      'Content-Length': end - start + 1,
    });
    fs.createReadStream(file, { start, end }).pipe(res);
    return;
  }
  res.writeHead(200, { ...headers, 'Content-Length': stat.size });
  fs.createReadStream(file).pipe(res);
}

function json(res, status, body) {
  const text = JSON.stringify(body);
  res.writeHead(status, {
    ...CORS,
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
    'Content-Length': Buffer.byteLength(text),
  });
  res.end(text);
}

function readBody(req, limit) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let bytes = 0;
    let done = false;
    const fail = (err) => {
      if (done) return;
      done = true;
      req.unpipe();
      req.resume();
      reject(err);
    };
    req.on('data', (c) => {
      bytes += c.length;
      if (bytes > limit) return fail(Object.assign(new Error('too-big'), { status: 413 }));
      chunks.push(c);
    });
    req.on('aborted', () => fail(Object.assign(new Error('aborted'), { status: 400 })));
    req.on('error', fail);
    req.on('end', () => {
      if (done) return;
      done = true;
      resolve(Buffer.concat(chunks));
    });
  });
}

// ------------------------------------------------------------------ render

function runRender(code, dir, spec) {
  const jobFile = path.join(dir, 'job.json');
  const out = OUT(dir);
  const state = {
    state: 'rendering',
    percent: 1,
    note: 'menyiapkan',
    quality: spec.qualityKey,
    fps: spec.fps,
    style: spec.style,
    duration: spec.duration,
    startedAt: new Date().toISOString(),
  };
  jobs.set(code, state);
  writeJson(path.join(dir, 'render.json'), state);
  writeJson(jobFile, spec);

  return new Promise((resolve) => {
    const child = spawn(process.execPath, [RENDERER], {
      env: { ...process.env, JOB_DIR: dir },
      stdio: ['ignore', 'pipe', 'pipe'],
    });

    let stderr = '';
    let buf = '';
    const save = () => writeJson(path.join(dir, 'render.json'), state);
    const timer = setTimeout(() => {
      stderr += '\nrender timeout';
      child.kill('SIGKILL');
    }, Math.max(180, spec.duration * 90) * 1000);

    child.stdout.on('data', (d) => {
      buf += String(d);
      const lines = buf.split('\n');
      buf = lines.pop();
      for (const line of lines) {
        const m = /^PROGRESS (\d+) ?(.*)$/.exec(line.trim());
        if (!m) continue;
        const pct = Number(m[1]);
        if (pct >= state.percent || m[2]) {
          state.percent = Math.max(state.percent, Math.min(99, pct));
          if (m[2]) state.note = m[2];
          save();
        }
      }
    });
    child.stderr.on('data', (d) => {
      stderr = (stderr + String(d)).slice(-6000);
    });

    child.on('error', (err) => {
      stderr += String(err?.message || err);
    });

    child.on('close', (exit) => {
      clearTimeout(timer);
      const ok = exit === 0 && fs.existsSync(out) && fs.statSync(out).size > 8192;
      const finished = {
        ...state,
        state: ok ? 'done' : 'error',
        percent: ok ? 100 : state.percent,
        note: ok ? 'selesai' : state.note,
        error: ok ? null : (stderr.trim().split('\n').filter(Boolean).pop() || `render exit ${exit}`).slice(0, 300),
        finishedAt: new Date().toISOString(),
      };
      jobs.set(code, finished);
      writeJson(path.join(dir, 'render.json'), finished);
      log('render', code, finished.state, `${finished.percent}%`, ok ? '' : finished.error);
      resolve(finished);
    });
  });
}

// ---------------------------------------------------------------- handlers

/** Buang job lama biar spool nggak menuhin disk (48 jam). */
const JOB_TTL_MS = Number(process.env.LIRIKVID_TTL_HOURS || 48) * 3600 * 1000;
function pruneOld() {
  let entries = [];
  try {
    entries = fs.readdirSync(SPOOL);
  } catch {
    return;
  }
  const now = Date.now();
  for (const code of entries) {
    if (jobs.get(code)) continue;
    const dir = path.join(SPOOL, code);
    try {
      const st = fs.statSync(dir);
      if (st.isDirectory() && now - st.mtimeMs > JOB_TTL_MS) {
        fs.rmSync(dir, { recursive: true, force: true });
      }
    } catch {
      /* sudah hilang */
    }
  }
}

async function upload(req, res) {
  pruneOld();
  const declared = Number(req.headers['content-length'] || 0);
  if (declared && declared > MAX_BYTES) {
    return json(res, 413, { error: `Audio maksimal ${Math.round(MAX_BYTES / 1048576)} MB` });
  }

  const code = newCode();
  const dir = path.join(SPOOL, code);
  await fsp.mkdir(dir, { recursive: true });
  const temp = path.join(dir, 'upload.bin');

  let bytes = 0;
  try {
    await new Promise((resolve, reject) => {
      const outStream = fs.createWriteStream(temp);
      const cleanup = (err) => {
        outStream.destroy();
        reject(err);
      };
      req.on('data', (c) => {
        bytes += c.length;
        if (bytes > MAX_BYTES) {
          cleanup(Object.assign(new Error('too-big'), { status: 413 }));
          req.unpipe(outStream);
          req.resume();
        }
      });
      req.on('aborted', () => cleanup(Object.assign(new Error('aborted'), { status: 400 })));
      req.on('error', cleanup);
      outStream.on('error', cleanup);
      outStream.on('finish', resolve);
      req.pipe(outStream);
    });
  } catch (err) {
    await fsp.rm(dir, { recursive: true, force: true }).catch(() => {});
    return json(res, err.status || 400, {
      error: err.status === 413 ? `Audio maksimal ${Math.round(MAX_BYTES / 1048576)} MB` : 'Upload gagal / terputus',
    });
  }

  if (!bytes) {
    await fsp.rm(dir, { recursive: true, force: true }).catch(() => {});
    return json(res, 413, { error: 'File kosong' });
  }

  const info = await probeAudio(temp);
  if (!info || !info.hasAudio || info.duration < MIN_SECONDS) {
    await fsp.rm(dir, { recursive: true, force: true }).catch(() => {});
    return json(res, 422, { error: 'File bukan audio yang bisa dibaca' });
  }

  await fsp.rename(temp, SOURCE(dir));
  const meta = {
    code,
    name: String(req.headers['x-file-name'] || 'lagu').slice(0, 80),
    createdAt: new Date().toISOString(),
    duration: info.duration,
    size: bytes,
    codec: info.codec,
    sampleRate: info.sampleRate,
    channels: info.channels,
  };
  writeJson(path.join(dir, 'session.json'), meta);
  log('upload', code, `${info.duration.toFixed(1)}s`, `${Math.round(bytes / 1024)}KB`);
  json(res, 200, {
    ...meta,
    minSeconds: MIN_SECONDS,
    maxSeconds: MAX_SECONDS,
    qualities: qualityList(),
    fps: FPS_OPTIONS,
    styles: STYLE_KEYS,
  });
}

function session(req, res, url) {
  const code = codeOf(url);
  if (!code) return json(res, 400, { error: 'Kode tidak valid' });
  const found = sessionOf(code);
  if (!found) return json(res, 404, { error: 'Kode tidak ditemukan' });
  if (!fs.existsSync(SOURCE(found.dir))) return json(res, 410, { error: 'Audio sudah dihapus' });
  const job = jobState(code, found.dir);
  json(res, 200, {
    code,
    name: found.meta.name,
    duration: found.meta.duration,
    size: fs.statSync(SOURCE(found.dir)).size,
    minSeconds: MIN_SECONDS,
    maxSeconds: MAX_SECONDS,
    qualities: qualityList(),
    fps: FPS_OPTIONS,
    styles: STYLE_KEYS,
    job,
    result: job.state === 'done' ? `${PREFIX}/api/result?code=${code}` : null,
  });
}

function audio(req, res, url) {
  const code = codeOf(url);
  if (!code) return res.writeHead(400).end();
  const found = sessionOf(code);
  if (!found) return res.writeHead(404).end();
  const file = SOURCE(found.dir);
  if (!fs.existsSync(file)) return res.writeHead(404).end();
  const type = /\.mp3$/i.test(found.meta.name) ? 'audio/mpeg' : 'audio/mpeg';
  streamFile(req, res, file, { type });
}

async function startRender(req, res, url) {
  const body = await readBody(req, 512 * 1024).catch(() => null);
  if (!body) return json(res, 400, { error: 'Body tidak terbaca' });
  let payload;
  try {
    payload = JSON.parse(body.toString('utf8') || '{}');
  } catch {
    return json(res, 400, { error: 'JSON tidak valid' });
  }

  const code = String(payload.code || url.searchParams.get('code') || '').trim().toUpperCase();
  if (!CODE_RE.test(code)) return json(res, 400, { error: 'Kode tidak valid' });
  const found = sessionOf(code);
  if (!found) return json(res, 404, { error: 'Kode tidak ditemukan' });
  if (!fs.existsSync(SOURCE(found.dir))) return json(res, 410, { error: 'Audio sudah dihapus' });

  const current = jobState(code, found.dir);
  if (current.state === 'rendering' || current.state === 'queued') {
    return json(res, 200, { ok: true, job: current });
  }

  const start = Math.max(0, Number(payload.start) || 0);
  const duration = Number(payload.duration) || 0;
  if (duration < MIN_SECONDS) return json(res, 422, { error: `Durasi minimal ${MIN_SECONDS} detik` });
  if (duration > MAX_SECONDS) return json(res, 422, { error: `Durasi maksimal ${MAX_SECONDS} detik` });
  if (start + duration > found.meta.duration + 0.5) {
    return json(res, 422, { error: 'Bagian lagu melewati durasi file' });
  }

  const lyrics = Array.isArray(payload.lyrics) ? payload.lyrics : [];
  const cleanLyrics = lyrics
    .map((l) => ({ t: Number(l.t), text: String(l.text || '').replace(/\s+/g, ' ').trim() }))
    .filter((l) => l.text && Number.isFinite(l.t) && l.t >= -0.2 && l.t <= duration + 0.2);
  if (!cleanLyrics.length) return json(res, 422, { error: 'Lirik masih kosong' });
  if (cleanLyrics.length > 90) return json(res, 422, { error: 'Lirik maksimal 90 baris' });

  const rawQuality = String(payload.quality || 'p720');
  const quality = QUALITIES[rawQuality] ? rawQuality : (QUALITY_ALIAS[rawQuality] || 'p720');
  const fps = FPS_OPTIONS.includes(Number(payload.fps)) ? Number(payload.fps) : 30;
  const style = STYLE_KEYS.includes(payload.style) ? payload.style : 'oled';
  const dots = payload.dots === true || payload.dots === 1;
  // Gaya teks: default lirik polos (yang kebaca lirik, bukan kode palsu).
  // Kirim plain:false kalau mau versi dibungkus sintaks kode.
  const plain = payload.plain !== false;
  const watermark = payload.watermark === ''
    ? ''
    : String(payload.watermark ?? payload.author ?? 'ZaveDyaID')
      .replace(/[\r\n\t]/g, ' ').trim().slice(0, 40);
  const engine = payload.engine === 'vscode3d' ? 'vscode3d' : 'kode2d';
  if (engine === 'vscode3d' && duration > MAX_3D_SECONDS) {
    return json(res, 422, { error: `Mesin 3D maksimal ${MAX_3D_SECONDS} detik` });
  }
  // 1080p60 di server 4 core paling lambat: batasi biar tetap di bawah 20 menit.
  if (quality === 'p1080' && fps === 60 && duration > 60) {
    return json(res, 422, { error: '1080p 60fps maksimal 60 detik — pakai 30fps atau turunkan resolusi' });
  }
  const spec = {
    audio: SOURCE(found.dir),
    start,
    duration,
    engine,
    quality: QUALITIES[quality],
    qualityKey: quality,
    fps,
    style,
    dots,
    plain,
    watermark,
    title: String(payload.title || 'lirik.ts').slice(0, 40),
    artist: String(payload.artist || '').slice(0, 40),
    author: String(payload.author || 'ZaveDown').slice(0, 24),
    lyrics: cleanLyrics,
    seed: Number(payload.seed) || 2026,
  };

  const queued = {
    state: 'queued',
    percent: 0,
    note: 'menunggu antrean',
    quality,
    fps,
    style,
    dots,
    plain,
    watermark,
    duration,
    error: null,
    startedAt: null,
    finishedAt: null,
  };
  jobs.set(code, queued);
  writeJson(path.join(found.dir, 'render.json'), queued);

  // Satu render sekaligus: Chromium + x264 sudah menghabiskan 4 core.
  queue = queue
    .then(() => runRender(code, found.dir, spec))
    .catch((error) => {
      const failed = {
        ...queued,
        state: 'error',
        error: String(error?.message || error).slice(0, 300),
        finishedAt: new Date().toISOString(),
      };
      jobs.set(code, failed);
      writeJson(path.join(found.dir, 'render.json'), failed);
      return failed;
    });

  json(res, 200, { ok: true, job: jobState(code, found.dir) });
}

function status(req, res, url) {
  const code = codeOf(url);
  if (!code) return json(res, 400, { error: 'Kode tidak valid' });
  const found = sessionOf(code);
  if (!found) return json(res, 404, { error: 'Kode tidak ditemukan' });
  const job = jobState(code, found.dir);
  const out = OUT(found.dir);
  json(res, 200, {
    ...job,
    result: job.state === 'done' && fs.existsSync(out) ? `${PREFIX}/api/result?code=${code}` : null,
    size: job.state === 'done' && fs.existsSync(out) ? fs.statSync(out).size : 0,
  });
}

function result(req, res, url) {
  const code = codeOf(url);
  if (!code) return res.writeHead(400).end();
  const found = sessionOf(code);
  if (!found) return res.writeHead(404).end();
  const file = OUT(found.dir);
  if (!fs.existsSync(file)) return json(res, 404, { error: 'Belum ada hasil render' });
  streamFile(req, res, file, { download: url.searchParams.get('download') === '1' });
}

// ------------------------------------------------------- cari lagu + lirik
//
// Alur tanpa upload: user cuma nulis judul lagu atau tempel link YouTube.
// Server yang (1) cari videonya lewat yt-dlp, (2) unduh audionya, dan
// (3) ambil lirik sinkron dari LRCLIB (fallback: auto-caption YouTube).
// Hasilnya sesi render yang sama dengan jalur upload — app tinggal pilih
// potongan lalu render.

const YTDLP = [
  process.env.YTDLP,
  '/root/.hermes/tools/python-3.14.9+20261021-linux-x64/bin/yt-dlp',
  '/usr/local/bin/yt-dlp',
  '/usr/bin/yt-dlp',
].find((p) => p && fs.existsSync(p)) || 'yt-dlp';

const FIND_TIMEOUT = 180 * 1000;

function runYtdlp(args, timeout = FIND_TIMEOUT) {
  return new Promise((resolve, reject) => {
    execFile(YTDLP, args, { maxBuffer: 64 * 1024 * 1024, timeout }, (err, stdout, stderr) => {
      if (err) {
        const raw = String(stderr || err.message || '').trim();
        const last = raw.split('\n').map((l) => l.trim()).filter(Boolean).pop();
        return reject(Object.assign(
          new Error(last ? last.replace(/^ERROR:\s*/i, '').slice(0, 200) : 'yt-dlp gagal'),
          { status: 502 },
        ));
      }
      resolve(String(stdout || ''));
    });
  });
}

function cleanSongTitle(raw) {
  return String(raw || '')
    .replace(/\[[^\]]*\]/g, ' ')
    .replace(/\([^)]*\)/g, ' ')
    .replace(/\b(official|music|video|audio|lyrics?|lyric\s+video|visuali[sz]er|m\/v|mv|hd|hq|4k|8k|explicit|remaster(ed)?|performance|color\s+coded)\b/gi, ' ')
    .replace(/[|_]+/g, ' ')
    .replace(/\s+-\s+Topic$/i, '')
    .replace(/\s+/g, ' ')
    .trim();
}

/** "Artist - Judul (Official Video)" -> { artist, track }. */
function splitArtistTrack(rawTitle, uploader) {
  const clean = cleanSongTitle(rawTitle);
  const m = /^(.{2,60}?)\s+[-–—]\s+(.{2,90})$/.exec(clean);
  if (m) return { artist: m[1].trim(), track: m[2].trim() };
  const up = cleanSongTitle(String(uploader || ''))
    .replace(/VEVO$/i, '')
    .replace(/\s*-\s*Topic$/i, '')
    .trim();
  return { artist: up, track: clean };
}

function parseLrc(text) {
  const out = [];
  for (const raw of String(text || '').split('\n')) {
    const m = /^\[(\d{1,2}):(\d{2}(?:[.:]\d{1,3})?)\]\s*(.*)$/.exec(raw.trim());
    if (!m) continue;
    const t = Number(m[1]) * 60 + Number(String(m[2]).replace(':', '.'));
    const txt = m[3].replace(/<\d{1,2}:\d{2}(?:[.:]\d{1,3})?>/g, '').trim();
    if (!txt || /^[[(].*[\])]$/.test(txt)) continue;
    out.push({ t: Math.max(0, Math.round(t * 100) / 100), text: txt });
  }
  out.sort((a, b) => a.t - b.t);
  const seen = new Set();
  return out.filter((l) => {
    const key = `${l.t}|${l.text.toLowerCase()}`;
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

const lrclibHttp = (url) => fetch(url, {
  headers: { 'User-Agent': 'ZaveDown/1.0 (lirikvid)' },
  signal: AbortSignal.timeout(20000),
}).then((r) => (r.ok ? r.json() : null)).catch(() => null);

async function lrclibLyrics(artist, track, wantDuration) {
  const attempts = [];
  if (artist && track) attempts.push({ track_name: track, artist_name: artist });
  if (artist) attempts.push({ q: `${artist} ${track}`.trim() });
  attempts.push({ q: track });

  for (const params of attempts) {
    const list = await lrclibHttp(`https://lrclib.net/api/search?${new URLSearchParams(params)}`);
    if (!Array.isArray(list) || !list.length) continue;
    const ranked = list
      .filter((e) => e && !e.instrumental && (e.syncedLyrics || e.plainLyrics))
      .map((e) => {
        const diff = wantDuration ? Math.abs((Number(e.duration) || 0) - wantDuration) : 0;
        let score = e.syncedLyrics ? 60 : 10;
        if (!wantDuration) score += 5;
        else if (diff <= 3) score += 30;
        else if (diff <= 10) score += 18;
        else if (diff <= 25) score += 6;
        if (/official|lyrics|audio/i.test(String(e.trackName || ''))) score += 2;
        return { entry: e, score };
      })
      .sort((a, b) => b.score - a.score);
    const best = ranked[0]?.entry;
    if (!best) continue;
    if (best.syncedLyrics) {
      const lines = parseLrc(best.syncedLyrics);
      if (lines.length) return { synced: true, lines, recordId: best.id };
    }
    const plain = String(best.plainLyrics || '')
      .split('\n').map((l) => l.trim()).filter(Boolean);
    if (plain.length) return { synced: false, lines: plain, recordId: best.id };
  }
  return null;
}

/** Auto-caption YouTube sebagai cadangan kalau LRCLIB tidak punya lagunya. */
async function captionLyrics(dir, pageUrl) {
  try {
    await runYtdlp([
      '--no-playlist', '--skip-download', '--write-auto-subs',
      '--sub-langs', 'en.*,id.*', '--sub-format', 'vtt',
      '-o', path.join(dir, 'cap.%(ext)s'), pageUrl,
    ], 90000);
  } catch {
    return null;
  }
  let files = [];
  try {
    files = fs.readdirSync(dir).filter((f) => /^cap\..*\.vtt$/i.test(f));
  } catch {
    return null;
  }
  if (!files.length) return null;
  const text = fs.readFileSync(path.join(dir, files[0]), 'utf8');
  const lines = [];
  const blocks = text.split(/\n{2,}/);
  for (const block of blocks) {
    const rows = block.split('\n').map((l) => l.trim()).filter(Boolean);
    const timeRow = rows.find((l) => l.includes('-->'));
    if (!timeRow) continue;
    const start = /^(\d{2}):(\d{2}):(\d{2})[.,](\d{3})/.exec(timeRow);
    if (!start) continue;
    const t = Number(start[1]) * 3600 + Number(start[2]) * 60 + Number(start[3]) + Number(start[4]) / 1000;
    const body = rows.slice(rows.indexOf(timeRow) + 1).join(' ').replace(/<[^>]+>/g, '').trim();
    if (!body) continue;
    if (lines.length && lines[lines.length - 1].text === body) continue;
    lines.push({ t: Math.round(t * 100) / 100, text: body });
  }
  return lines.length >= 3 ? { synced: true, lines, source: 'youtube-caption' } : null;
}

async function findSong(req, res) {
  const body = await readBody(req, 64 * 1024).catch(() => null);
  let payload = {};
  try {
    payload = JSON.parse(String(body || '{}'));
  } catch {
    return json(res, 400, { error: 'JSON tidak valid' });
  }

  const q = String(payload.q || '').trim().slice(0, 300);
  if (q.length < 2) return json(res, 400, { error: 'Tulis judul lagu atau link YouTube' });
  if (/^https?:\/\//i.test(q) && !/youtu\.?be|youtube\.com|music\.youtube\.com/i.test(q)) {
    return json(res, 400, { error: 'Link harus YouTube' });
  }

  pruneOld();
  const code = newCode();
  const dir = path.join(SPOOL, code);
  await fsp.mkdir(dir, { recursive: true });

  try {
    const target = /^https?:\/\//i.test(q) ? q : `ytsearch1:${q}`;
    const raw = await runYtdlp(['--no-playlist', '--no-warnings', '-J', '--skip-download', target], 90000);
    const info = JSON.parse(raw);
    const meta = Array.isArray(info.entries) ? info.entries[0] : info;
    if (!meta || !meta.id) throw Object.assign(new Error('Lagu tidak ditemukan di YouTube'), { status: 404 });

    const pageUrl = meta.webpage_url || `https://www.youtube.com/watch?v=${meta.id}`;
    const ytDuration = Number(meta.duration) || 0;
    const { artist, track } = splitArtistTrack(meta.title, meta.uploader || meta.channel);
    log('find', code, 'yt', meta.id, `${track} — ${artist}`);

    await runYtdlp([
      '--no-playlist', '--no-warnings', '-f', 'bestaudio',
      '-x', '--audio-format', 'mp3', '--audio-quality', '5',
      '-o', path.join(dir, 'src.%(ext)s'), pageUrl,
    ], 240000);

    const source = path.join(dir, 'src.mp3');
    if (!fs.existsSync(source)) throw Object.assign(new Error('Audio gagal diunduh'), { status: 502 });
    const bytes = fs.statSync(source).size;
    if (bytes > MAX_BYTES) throw Object.assign(new Error('Audio lagu terlalu besar'), { status: 413 });

    const probed = await probeAudio(source);
    const duration = probed?.duration || ytDuration;
    if (!probed?.hasAudio || !duration) throw Object.assign(new Error('Audio tidak bisa dibaca'), { status: 422 });

    // Nama file sesi disamakan dengan jalur upload (audio.bin) supaya render,
    // stream audio, dan status memakai sumber yang sama.
    await fsp.rename(source, SOURCE(dir));

    let lyrics = await lrclibLyrics(artist, track, ytDuration || duration);
    if (!lyrics) lyrics = await captionLyrics(dir, pageUrl);
    if (!lyrics) lyrics = { synced: false, lines: [], source: 'none' };

    // Lirik tanpa timestamp dibagi rata biar tetap bisa dirender.
    if (!lyrics.synced && lyrics.lines.length) {
      const lead = 1.0;
      const span = Math.max(2, duration - lead - 2);
      lyrics.lines = lyrics.lines.map((text, i) => ({
        t: Math.round((lead + (span * i) / lyrics.lines.length) * 100) / 100,
        text: String(text),
      }));
    }

    const session = {
      code,
      name: `${artist || 'lagu'} - ${track || 'lagu'}.mp3`.slice(0, 80),
      createdAt: new Date().toISOString(),
      duration,
      size: bytes,
      codec: probed.codec,
      sampleRate: probed.sampleRate,
      channels: probed.channels,
      origin: pageUrl,
      songTitle: track,
      artist,
      thumbnail: meta.thumbnail || (Array.isArray(meta.thumbnails) ? meta.thumbnails.at(-1)?.url : null),
      lyricsSource: lyrics.source || (lyrics.synced ? 'lrclib' : 'lrclib-plain'),
    };
    writeJson(path.join(dir, 'session.json'), session);
    writeJson(path.join(dir, 'lyrics.json'), {
      synced: lyrics.synced,
      syncedAt: new Date().toISOString(),
      lines: lyrics.lines,
    });

    log('find', code, 'ok', `${duration.toFixed(1)}s`, `${lyrics.lines.length} baris`, session.lyricsSource);
    json(res, 200, {
      ...session,
      minSeconds: MIN_SECONDS,
      maxSeconds: MAX_SECONDS,
      qualities: qualityList(),
      fps: FPS_OPTIONS,
      synced: !!lyrics.synced,
      lyrics: lyrics.lines,
    });
  } catch (err) {
    await fsp.rm(dir, { recursive: true, force: true }).catch(() => {});
    log('find', code, 'gagal', err.message);
    json(res, err.status || 500, { error: err.message || 'Gagal mencari lagu' });
  }
}

// ------------------------------------------------------------- API publik
// Semua endpoint /lirikvid/api/* punya CORS terbuka; batasnya cuma rate limit
// per IP + kuota durasi. Dokumentasi ada di /lirikvid/docs.
const API_DOCS = path.join(__dirname, 'public', 'lirikvid-api.html');
const RATE_MAX = Number(process.env.LIRIKVID_RATE_MAX || 30); // request berat / IP / menit
const rateHits = new Map();

function tooFast(req) {
  const ip = String(req.headers['cf-connecting-ip'] || req.headers['x-real-ip']
    || req.socket.remoteAddress || '?').trim();
  const now = Date.now();
  const rec = rateHits.get(ip);
  if (!rec || now - rec.start > 60000) {
    if (rateHits.size > 4000) rateHits.clear();
    rateHits.set(ip, { start: now, n: 1 });
    return false;
  }
  rec.n += 1;
  return rec.n > RATE_MAX;
}

function openapi() {
  const base = 'https://zavedown.zavedya.id';
  const err = { description: 'Error', content: { 'application/json': { schema: { $ref: '#/components/schemas/Error' } } } };
  const jsonBody = (schema) => ({ required: true, content: { 'application/json': { schema } } });
  return {
    openapi: '3.0.3',
    info: {
      title: 'ZaveDown Studio Lirik API',
      version: '1.1.0',
      description: 'Render video lirik bergaya editor kode. Alur: find -> render -> status -> result. '
        + 'Tanpa API key, CORS terbuka, dibatasi rate limit per IP.',
    },
    servers: [{ url: `${base}${PREFIX}` }, { url: `http://127.0.0.1:3500${PREFIX}` }],
    paths: {
      '/api/find': {
        post: {
          summary: 'Cari lagu + unduh audio + ambil lirik',
          requestBody: jsonBody({ type: 'object', required: ['q'], properties: {
            q: { type: 'string', description: 'Judul lagu atau link YouTube' } } }),
          responses: {
            200: { description: 'Sesi siap render', content: { 'application/json': { schema: {
              type: 'object', properties: {
                code: { type: 'string' }, songTitle: { type: 'string' }, artist: { type: 'string' },
                duration: { type: 'number' }, lyrics: { type: 'array', items: { $ref: '#/components/schemas/LyricLine' } },
                qualities: { type: 'array', items: { $ref: '#/components/schemas/Quality' } },
                fps: { type: 'array', items: { type: 'integer' } },
                styles: { type: 'array', items: { type: 'string' } },
              } } } } },
            404: err, 429: err, 502: err,
          },
        },
      },
      '/api/upload': {
        post: {
          summary: 'Pakai audio sendiri (body = file audio mentah)',
          parameters: [{ name: 'X-File-Name', in: 'header', schema: { type: 'string' } }],
          requestBody: { required: true, content: { 'application/octet-stream': { schema: { type: 'string', format: 'binary' } } } },
          responses: { 200: { description: 'Sesi dibuat' }, 413: err, 422: err },
        },
      },
      '/api/render': {
        post: {
          summary: 'Mulai render',
          requestBody: jsonBody({ $ref: '#/components/schemas/RenderRequest' }),
          responses: {
            200: { description: 'Job masuk antrean', content: { 'application/json': { schema: {
              type: 'object', properties: { ok: { type: 'boolean' }, job: { $ref: '#/components/schemas/Job' } } } } } },
            422: err, 429: err,
          },
        },
      },
      '/api/status': {
        get: {
          summary: 'Cek progres render',
          parameters: [{ name: 'code', in: 'query', required: true, schema: { type: 'string' } }],
          responses: { 200: { description: 'Status job', content: { 'application/json': { schema: { $ref: '#/components/schemas/Job' } } } }, 404: err },
        },
      },
      '/api/result': {
        get: {
          summary: 'Ambil MP4 (dukung HTTP Range)',
          parameters: [
            { name: 'code', in: 'query', required: true, schema: { type: 'string' } },
            { name: 'download', in: 'query', schema: { type: 'string', enum: ['1'] } },
          ],
          responses: { 200: { description: 'video/mp4', content: { 'video/mp4': { schema: { type: 'string', format: 'binary' } } } }, 404: err },
        },
      },
      '/api/session': {
        get: {
          summary: 'Info sesi + job terakhir',
          parameters: [{ name: 'code', in: 'query', required: true, schema: { type: 'string' } }],
          responses: { 200: { description: 'Sesi' }, 404: err },
        },
      },
      '/api/audio': {
        get: {
          summary: 'Stream audio sesi (untuk preview)',
          parameters: [{ name: 'code', in: 'query', required: true, schema: { type: 'string' } }],
          responses: { 200: { description: 'audio/mpeg' }, 404: err },
        },
      },
    },
    components: {
      schemas: {
        Error: { type: 'object', properties: { error: { type: 'string' } } },
        LyricLine: { type: 'object', required: ['t', 'text'], properties: {
          t: { type: 'number', description: 'detik dari awal potongan' }, text: { type: 'string' } } },
        Quality: { type: 'object', properties: {
          key: { type: 'string', enum: Object.keys(QUALITIES) },
          label: { type: 'string' }, width: { type: 'integer' }, height: { type: 'integer' } } },
        RenderRequest: { type: 'object', required: ['code', 'start', 'duration', 'lyrics'], properties: {
          code: { type: 'string' },
          start: { type: 'number', description: 'detik mulai di lagu' },
          duration: { type: 'number', description: `3-${MAX_SECONDS} detik` },
          quality: { type: 'string', enum: Object.keys(QUALITIES), default: 'p720' },
          fps: { type: 'integer', enum: FPS_OPTIONS, default: 30 },
          style: { type: 'string', enum: STYLE_KEYS, default: 'oled' },
          dots: { type: 'boolean', description: 'lirik gaya do.you.think' },
          plain: { type: 'boolean', default: true, description: 'true = baris lirik polos; false = dibungkus sintaks kode' },
          watermark: { type: 'string', description: 'teks kanan bawah, "" untuk tanpa watermark', default: 'ZaveDyaID' },
          engine: { type: 'string', enum: ['kode2d', 'vscode3d'], default: 'kode2d' },
          title: { type: 'string' }, artist: { type: 'string' }, author: { type: 'string' },
          lyrics: { type: 'array', items: { $ref: '#/components/schemas/LyricLine' } },
        } },
        Job: { type: 'object', properties: {
          state: { type: 'string', enum: ['idle', 'queued', 'rendering', 'done', 'error'] },
          percent: { type: 'integer' }, note: { type: 'string' }, error: { type: 'string', nullable: true },
          quality: { type: 'string' }, fps: { type: 'integer' }, style: { type: 'string' },
          result: { type: 'string', nullable: true }, size: { type: 'integer' },
        } },
      },
    },
  };
}

function apiIndex(res) {
  json(res, 200, {
    ok: true,
    name: 'ZaveDown Studio Lirik API',
    version: '1.1.0',
    docs: `${PREFIX}/docs`,
    openapi: `${PREFIX}/api/openapi.json`,
    flow: ['POST /api/find', 'POST /api/render', 'GET /api/status', 'GET /api/result'],
    qualities: qualityList(),
    fps: FPS_OPTIONS,
    styles: STYLE_KEYS,
    limits: {
      minSeconds: MIN_SECONDS,
      maxSeconds: MAX_SECONDS,
      maxUploadBytes: MAX_BYTES,
      max3dSeconds: MAX_3D_SECONDS,
      requestsPerMinute: RATE_MAX,
    },
  });
}

/** true kalau request ini milik studio lirik (sudah dijawab). */
async function handle(req, res, url) {
  const p = url.pathname;
  if (p !== PREFIX && !p.startsWith(`${PREFIX}/`)) return false;
  const method = req.method || 'GET';

  // Preflight CORS untuk pemanggil dari domain lain (API publik).
  if (method === 'OPTIONS') {
    res.writeHead(204, CORS).end();
    return true;
  }

  const servePage = (file) => {
    try {
      const html = fs.readFileSync(file);
      res.writeHead(200, {
        ...CORS,
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-cache',
        'Content-Length': html.length,
      });
      if (method === 'HEAD') res.end();
      else res.end(html);
      return true;
    } catch {
      return false;
    }
  };

  try {
    if (p === PREFIX || p === `${PREFIX}/`) {
      if (method !== 'GET' && method !== 'HEAD') {
        json(res, 405, { error: 'GET saja' });
        return true;
      }
      if (!servePage(PAGE)) json(res, 200, { ok: true, service: 'lirikvid' });
      return true;
    }
    if (p === `${PREFIX}/docs` || p === `${PREFIX}/docs/`) {
      if (!servePage(API_DOCS)) json(res, 404, { error: 'Dokumentasi tidak ada' });
      return true;
    }
    if (p === `${PREFIX}/api` || p === `${PREFIX}/api/`) {
      apiIndex(res);
      return true;
    }
    if (p === `${PREFIX}/api/openapi.json`) {
      json(res, 200, openapi());
      return true;
    }
    if (p === `${PREFIX}/api/upload`) {
      if (method !== 'POST') { json(res, 405, { error: 'POST dulu' }); return true; }
      if (tooFast(req)) { json(res, 429, { error: 'Terlalu banyak permintaan, coba lagi sebentar' }); return true; }
      await upload(req, res);
      return true;
    }
    if (p === `${PREFIX}/api/find`) {
      if (method !== 'POST') { json(res, 405, { error: 'POST dulu' }); return true; }
      if (tooFast(req)) { json(res, 429, { error: 'Terlalu banyak permintaan, coba lagi sebentar' }); return true; }
      await findSong(req, res);
      return true;
    }
    if (p === `${PREFIX}/api/render`) {
      if (method !== 'POST') { json(res, 405, { error: 'POST dulu' }); return true; }
      if (tooFast(req)) { json(res, 429, { error: 'Terlalu banyak permintaan, coba lagi sebentar' }); return true; }
      await startRender(req, res, url);
      return true;
    }
    if (p === `${PREFIX}/api/session`) { session(req, res, url); return true; }
    if (p === `${PREFIX}/api/status`) { status(req, res, url); return true; }
    if (p === `${PREFIX}/api/audio`) { audio(req, res, url); return true; }
    if (p === `${PREFIX}/api/result`) { result(req, res, url); return true; }
    json(res, 404, { error: 'Endpoint studio lirik tidak ada' });
    return true;
  } catch (err) {
    log('error:', err.message);
    if (!res.headersSent) json(res, err.status || 500, { error: 'server error' });
    else res.end();
    return true;
  }
}

module.exports = { handle, SPOOL, QUALITIES, STYLE_KEYS, FPS_OPTIONS };
