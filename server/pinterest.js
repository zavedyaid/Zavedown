'use strict';

/**
 * Pencarian Pinterest lewat server.
 *
 * Halaman `pinterest.com/search/pins/` membawa seluruh hasil di state redux
 * (`__PWS_INITIAL_PROPS__`), jadi cukup satu GET + regex. Kenapa tidak dari HP:
 * halaman itu ~1,4 MB, di jaringan seluler Indonesia sering lewat dari timeout
 * 22 detik — dan sebagian jaringan kantor/ISP memblokir pinterest.com
 * sepenuhnya. Di sini hasilnya dipangkas jadi JSON ~10 KB dan di-cache.
 *
 *   GET /pinterest/search?q=kucing&kind=photo|video
 *   -> { query, kind, count, hits: [{ title, page, image, thumb, video }] }
 *
 * Tanpa dependensi: node:http + global fetch.
 */

const UA =
  'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 ' +
  '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

/** Pinterest mengarahkan /search ke domain lokal; dua-duanya sah. */
const HOSTS = ['https://www.pinterest.com', 'https://id.pinterest.com'];

const PWS = /<script id="__PWS_INITIAL_PROPS__"[^>]*>([\s\S]*?)<\/script>/;

const TTL_MS = 10 * 60_000;
const MAX_CACHE = 200;
const cache = new Map();

function log(...args) {
  console.log(new Date().toISOString(), ...args);
}

function unescape(s) {
  return String(s)
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#0?39;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>');
}

function text(v) {
  if (typeof v !== 'string') return null;
  const t = v.trim();
  return t === '' ? null : t;
}

function imageUrl(image, key) {
  if (!image || typeof image !== 'object') return null;
  const entry = image[key];
  if (!entry || typeof entry !== 'object') return null;
  return text(entry.url);
}

/** `videos.video_list` -> MP4 dengan lebar terbesar. */
function videoUrl(videos) {
  if (!videos || typeof videos !== 'object') return null;
  const list = videos.video_list;
  if (!list || typeof list !== 'object') return null;
  const mp4 = Object.values(list)
    .filter((v) => v && typeof v === 'object')
    .filter((v) => typeof v.url === 'string' && v.url.includes('.mp4'));
  if (mp4.length === 0) return null;
  mp4.sort((a, b) => (Number(b.width) || 0) - (Number(a.width) || 0));
  return text(mp4[0].url);
}

/**
 * Pure: `__PWS_INITIAL_PROPS__` -> daftar pin. Diekspor supaya bisa dites
 * langsung dari halaman contoh tanpa jaringan.
 */
function parsePinterest(html, kind, query = '') {
  const match = PWS.exec(html);
  if (!match) return [];
  let root;
  try {
    root = JSON.parse(match[1]);
  } catch {
    return [];
  }
  const pins = root && root.initialReduxState && root.initialReduxState.pins;
  if (!pins || typeof pins !== 'object') return [];

  const out = [];
  for (const raw of Object.values(pins)) {
    if (!raw || typeof raw !== 'object' || raw.type !== 'pin') continue;
    const images = raw.images;
    const thumb = imageUrl(images, '474x') || imageUrl(images, '236x');
    const title =
      text(raw.grid_title) ||
      text(raw.title) ||
      (query ? `Pinterest · ${query}` : 'Pinterest');
    const id = text(raw.id);
    const page = id ? `https://www.pinterest.com/pin/${id}/` : null;

    if (kind === 'video') {
      const video = videoUrl(raw.videos);
      if (!video) continue;
      out.push({ title, page: page || video, image: null, thumb, video });
      continue;
    }

    // Pin video juga punya cover; pencarian foto tidak boleh mengembalikan
    // klip yang lalu gagal dibuka sebagai gambar.
    if (raw.videos != null) continue;
    const full = imageUrl(images, 'orig');
    if (!full) continue;
    out.push({ title, page: page || full, image: full, thumb: thumb || full, video: null });
  }
  return out.slice(0, 24);
}

async function fetchPage(host, q) {
  const res = await fetch(
    `${host}/search/pins/?q=${encodeURIComponent(q)}&rs=typed`,
    {
      headers: {
        'user-agent': UA,
        accept: 'text/html,application/xhtml+xml',
        'accept-language': 'en-US,en;q=0.9,id;q=0.8',
      },
      redirect: 'follow',
      signal: AbortSignal.timeout(20_000),
    },
  );
  if (!res.ok) throw new Error(`${host} balas ${res.status}`);
  return res.text();
}

/** Coba tiap host; host pertama yang menghasilkan pin menang. */
async function search(query, kind) {
  const key = `${kind}|${query.toLowerCase()}`;
  const hit = cache.get(key);
  if (hit && Date.now() - hit.at < TTL_MS) return { hits: hit.hits, cached: true };

  const errors = [];
  let pageLoaded = false;
  for (const host of HOSTS) {
    try {
      const html = await fetchPage(host, query);
      pageLoaded = true;
      const hits = parsePinterest(html, kind, query);
      if (hits.length > 0) {
        // Cache seadanya: cukup buang entri tertua saat penuh.
        if (cache.size >= MAX_CACHE) cache.delete(cache.keys().next().value);
        cache.set(key, { at: Date.now(), hits });
        return { hits, cached: false };
      }
      // Halaman terbaca tapi tidak ada pin jenis ini (mis. query video tanpa
      // klip): itu hasil kosong yang sah, bukan kegagalan.
    } catch (err) {
      errors.push(`${host}: ${err.message}`);
    }
  }
  if (pageLoaded) return { hits: [], cached: false };
  throw new Error(errors.join('; '));
}

async function handle(req, res, url) {
  if (url.pathname !== '/pinterest/search') return false;

  const method = req.method || 'GET';
  if (method !== 'GET' && method !== 'HEAD') {
    res.writeHead(405, { Allow: 'GET, HEAD' }).end();
    return true;
  }

  const q = (url.searchParams.get('q') || '').trim();
  const kind = url.searchParams.get('kind') === 'video' ? 'video' : 'photo';
  if (q === '') {
    res
      .writeHead(400, { 'Content-Type': 'application/json; charset=utf-8' })
      .end(JSON.stringify({ error: 'q wajib diisi' }));
    return true;
  }

  const started = Date.now();
  try {
    const { hits, cached } = await search(q, kind);
    const body = JSON.stringify({ query: q, kind, count: hits.length, cached, hits });
    res.writeHead(200, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'public, max-age=300',
      'Access-Control-Allow-Origin': '*',
    });
    if (method === 'HEAD') res.end();
    else res.end(body);
    log('pinterest', kind, JSON.stringify(q), hits.length, cached ? 'cache' : `${Date.now() - started}ms`);
  } catch (err) {
    res
      .writeHead(502, {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-store',
        'Access-Control-Allow-Origin': '*',
      })
      .end(JSON.stringify({ error: err.message }));
  }
  return true;
}

module.exports = { handle, search, parsePinterest };
