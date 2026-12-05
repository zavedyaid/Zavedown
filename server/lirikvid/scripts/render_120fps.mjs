#!/usr/bin/env node
// ============================================================================
// LYRICSENRAI DETERMINISTIC 1080x1920 @ 120FPS FULL HD MP4 RENDERER
// By Enrai (enraidev · https://github.com/enraidev/lyricsenrai)
// Drives headless Chromium (WebGL2) frame-by-frame via window.__seek(t)
// and pipes lossless PNG frames directly into FFmpeg (Rec.709, CRF 14, AAC 320k).
//
// Env Vars:
//   STUDIO_URL   default: http://127.0.0.1:4174/?capture=1
//   AUDIO_WAV    default: ./assets/edit.wav
//   OUTPUT_MP4   default: ./output_vscode_120fps_fhd.mp4
//   FPS          default: 120
//   DURATION     optional override (otherwise read from window.webContentStudio.meta.duration)
// ============================================================================

import fs from 'node:fs/promises';
import fsSync from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { spawn, spawnSync } from 'node:child_process';

const CWD = process.cwd();

// ── Resolution / FPS presets (360p/720p/1080p @ 30/60fps) ──────────────────
const argv = process.argv.slice(2);
const argOf = (name) => {
  const i = argv.indexOf('--' + name);
  if (i >= 0 && argv[i + 1] && !argv[i + 1].startsWith('--')) return argv[i + 1];
  return undefined;
};
const PRESETS = {
  '360p30': { width: 360, height: 640, fps: 30 },
  '360p60': { width: 360, height: 640, fps: 60 },
  '720p30': { width: 720, height: 1280, fps: 30 },
  '720p60': { width: 720, height: 1280, fps: 60 },
  '1080p30': { width: 1080, height: 1920, fps: 30 },
  '1080p60': { width: 1080, height: 1920, fps: 60 },
};
const presetName = argOf('preset');
const preset = presetName ? PRESETS[presetName] : null;
if (presetName && !preset) {
  console.error(`Preset "${presetName}" tidak dikenal. Pilihan: ${Object.keys(PRESETS).join(', ')}`);
  process.exit(1);
}
const WIDTH = Number(preset?.width || process.env.WIDTH || 1080);
const HEIGHT = Number(preset?.height || process.env.HEIGHT || 1920);
const FPS = Number(preset?.fps || process.env.FPS || 120);
if (![360, 720, 1080].includes(WIDTH) || ![30, 60, 120].includes(FPS)) {
  console.error(`Kombinasi tidak didukung: ${WIDTH}x${HEIGHT} @ ${FPS}fps. Pakai --preset ${Object.keys(PRESETS).join('|')}`);
  process.exit(1);
}

const URL = process.env.STUDIO_URL || 'http://127.0.0.1:4174/?capture=1';
const AUDIO_WAV = path.resolve(process.env.AUDIO_WAV || path.join(CWD, 'assets/edit.wav'));
const OUTPUT_MP4 = path.resolve(process.env.OUTPUT_MP4 || path.join(CWD, 'output_vscode_120fps_fhd.mp4'));

await fs.access(AUDIO_WAV);
await fs.rm(OUTPUT_MP4, { force: true });

async function loadPlaywright() {
  if (process.env.PLAYWRIGHT_PATH) {
    return import(pathToFileURL(process.env.PLAYWRIGHT_PATH).href);
  }
  for (const pkg of ['playwright', 'playwright-core']) {
    try {
      return await import(pkg);
    } catch {}
  }
  const npmCmd = process.platform === 'win32' ? 'npm.cmd' : 'npm';
  const npmRoot = spawnSync(npmCmd, ['root', '-g'], { encoding: 'utf8', windowsHide: true });
  if (npmRoot.status === 0) {
    for (const pkg of ['playwright', 'playwright-core']) {
      const candidate = path.join(npmRoot.stdout.trim(), pkg, 'index.mjs');
      if (fsSync.existsSync(candidate)) {
        return import(pathToFileURL(candidate).href);
      }
    }
  }
  throw new Error('Playwright not found. Run: npm install playwright-core (uses installed Chrome/Edge) or npm install playwright && npx playwright install chromium');
}

function findFallbackBrowser() {
  if (process.env.CHROME && fsSync.existsSync(process.env.CHROME)) return process.env.CHROME;
  const candidates = process.platform === 'win32'
    ? [
        path.join(process.env['PROGRAMFILES'] || 'C:\\Program Files', 'Google\\Chrome\\Application\\chrome.exe'),
        path.join(process.env['PROGRAMFILES(X86)'] || 'C:\\Program Files (x86)', 'Google\\Chrome\\Application\\chrome.exe'),
        path.join(process.env['LOCALAPPDATA'] || '', 'Google\\Chrome\\Application\\chrome.exe'),
        path.join(process.env['PROGRAMFILES(X86)'] || 'C:\\Program Files (x86)', 'Microsoft\\Edge\\Application\\msedge.exe'),
        path.join(process.env['PROGRAMFILES'] || 'C:\\Program Files', 'Microsoft\\Edge\\Application\\msedge.exe'),
      ]
    : process.platform === 'darwin'
      ? [
          '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
          '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge',
        ]
      : ['/usr/bin/google-chrome', '/usr/bin/chromium-browser', '/usr/bin/chromium', '/usr/bin/microsoft-edge'];
  return candidates.find((p) => p && fsSync.existsSync(p)) || undefined;
}

const pwMod = await loadPlaywright();
const { chromium } = pwMod;

const launchArgs = ['--enable-webgl', '--enable-gpu', '--ignore-gpu-blocklist'];
if (process.platform === 'win32') launchArgs.push('--use-angle=d3d11');

let browser;
try {
  browser = await chromium.launch({
    headless: true,
    args: launchArgs,
    executablePath: process.env.CHROME || undefined,
  });
} catch (err) {
  const sysBrowser = findFallbackBrowser();
  if (!process.env.CHROME && sysBrowser) {
    browser = await chromium.launch({ headless: true, args: launchArgs, executablePath: sysBrowser });
  } else {
    throw err;
  }
}

let encoder = null;
let encoderExit = null;
let ffErr = '';

try {
  const page = await browser.newPage({ viewport: { width: WIDTH, height: HEIGHT }, deviceScaleFactor: 1 });
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  page.on('console', (m) => { if (m.type() === 'error') errors.push(m.text()); });

  await page.goto(URL, { waitUntil: 'networkidle', timeout: 30000 });
  await page.waitForFunction(() => window.webContentStudio?.ready === true, null, { timeout: 20000 });

  const metaDuration = await page.evaluate(() => Number(window.webContentStudio?.meta?.duration || 36));
  const DURATION = Number(process.env.DURATION || metaDuration);
  const TOTAL_FRAMES = Math.round(FPS * DURATION);

  await page.evaluate((cfg) => window.webContentStudio.reset(cfg), { capture: true, width: WIDTH, height: HEIGHT, fps: FPS });

  const ffArgs = [
    '-y', '-hide_banner', '-loglevel', 'error',
    '-f', 'image2pipe', '-framerate', String(FPS), '-vcodec', 'png', '-i', 'pipe:0',
    '-i', AUDIO_WAV,
    '-map', '0:v:0', '-map', '1:a:0',
    '-vf', 'scale=in_range=pc:out_range=tv:out_color_matrix=bt709,format=yuv420p,setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709:range=tv',
    '-c:v', 'libx264', '-profile:v', 'high', '-level:v', '5.1', '-preset', 'medium', '-crf', '14',
    '-x264-params', 'aq-mode=3:aq-strength=1.05:colorprim=bt709:transfer=bt709:colormatrix=bt709',
    '-color_range', 'tv', '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709',
    '-r', String(FPS), '-frames:v', String(TOTAL_FRAMES),
    '-c:a', 'aac', '-b:a', '320k', '-ar', '48000', '-ac', '2',
    '-shortest', '-movflags', '+faststart',
    OUTPUT_MP4,
  ];

  encoder = spawn('ffmpeg', ffArgs, { windowsHide: true, stdio: ['pipe', 'ignore', 'pipe'] });
  encoder.stderr.on('data', (d) => { ffErr = (ffErr + d.toString()).slice(-8000); });
  encoder.stdin.on('error', () => {});
  const encoderDone = new Promise((resolve) => {
    encoder.on('error', (e) => { encoderExit = -1; resolve({ code: -1, err: e.message }); });
    encoder.on('close', (code) => { encoderExit = code; resolve({ code }); });
  });

  const tStart = performance.now();
  const reportEvery = Math.max(1, Math.floor(TOTAL_FRAMES / 10));

  for (let frame = 0; frame < TOTAL_FRAMES; frame++) {
    if (encoderExit !== null) throw new Error('FFmpeg exited early: ' + ffErr);
    const time = frame / FPS;
    const b64 = await page.evaluate((t) => {
      const diag = window.__seek(t);
      if (!diag?.finite) throw new Error('Non-finite camera/scene at t=' + t);
      return document.getElementById('stage').toDataURL('image/png').split(',')[1];
    }, time);
    if (errors.length) throw new Error('Browser error: ' + errors[0]);

    const buf = Buffer.from(b64, 'base64');
    if (!encoder.stdin.write(buf)) await new Promise((res) => encoder.stdin.once('drain', res));
    if ((frame + 1) % reportEvery === 0 || frame === TOTAL_FRAMES - 1) {
      const elapsed = (performance.now() - tStart) / 1000;
      console.log(`Rendered ${frame + 1}/${TOTAL_FRAMES} (${(((frame + 1) / TOTAL_FRAMES) * 100).toFixed(1)}%) | ${elapsed.toFixed(1)}s | ${((frame + 1) / elapsed).toFixed(1)} render-fps`);
    }
  }

  encoder.stdin.end();
  const res = await encoderDone;
  if (res.code !== 0) throw new Error('FFmpeg failed: ' + (res.err || ffErr));

  const probe = spawnSync('ffprobe', ['-v', 'error', '-count_frames', '-show_streams', '-show_format', '-of', 'json', OUTPUT_MP4], { encoding: 'utf8', windowsHide: true });
  const meta = JSON.parse(probe.stdout);
  const v = meta.streams.find((s) => s.codec_type === 'video');
  const a = meta.streams.find((s) => s.codec_type === 'audio');
  console.log('=== VERIFIED 120FPS MASTER EXPORT ===');
  console.log({
    output: OUTPUT_MP4,
    sizeMB: (Number(meta.format.size) / 1048576).toFixed(2),
    resolution: `${v.width}x${v.height}`,
    avgFrameRate: v.avg_frame_rate,
    readFrames: Number(v.nb_read_frames),
    duration: Number(v.duration).toFixed(4),
    color: `${v.color_space}/${v.color_transfer}/${v.color_primaries}`,
    audio: a ? `${a.codec_name} ${a.sample_rate}Hz ${a.channels}ch` : 'none',
  });
} finally {
  if (encoder && encoderExit === null) { encoder.stdin.destroy(); encoder.kill(); }
  await browser.close();
}
