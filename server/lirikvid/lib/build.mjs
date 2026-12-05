// Generator choreography.js untuk studio lirik ZaveDown.
// Mesin liriknya milik LyricsEnrai (enraidev); di sini kita cuma merangkai
// LINES + kamera dari lirik bertimestamp, jadi tiap lagu dapat file sendiri.

const q = (s) => JSON.stringify(String(s));

const PALETTE = {
  kw: '#c678dd',
  fn: '#61afef',
  obj: '#e06c75',
  strGold: '#e5c07b',
  strGreen: '#98c379',
  teal: '#56b6c2',
  orange: '#d19a66',
  danger: '#ff5370',
  white: '#e6edf3',
  punct: '#8b949e',
  brGold: '#e5c07b',
  brViolet: '#c678dd',
  brCyan: '#56b6c2',
  comment: '#5c6370',
  backing: '#f472b6',
  gutter: '#2f3644',
  gutterAct: '#7d8590',
};

export const STYLES = {
  oled: {
    label: 'OLED halus (default)',
    darkFx: 1.0,
    monitorFx: 1.0,
    blurAmount: 1.4,
    camBold: 1.05,
    accentCol: '#f472b6',
    string: 'strGold',
    heroString: 'strGold',
    altString: 'strGreen',
  },
  crisp: {
    label: 'Crisp bening',
    darkFx: 0.0,
    monitorFx: 0.35,
    blurAmount: 1.15,
    camBold: 1.0,
    accentCol: '#61afef',
    string: 'strGreen',
    heroString: 'strGold',
    altString: 'teal',
  },
  bold: {
    label: 'Bold handheld',
    darkFx: 1.0,
    monitorFx: 1.0,
    blurAmount: 1.5,
    camBold: 1.65,
    accentCol: '#ff5370',
    string: 'strGold',
    heroString: 'danger',
    altString: 'strGreen',
  },
  rose: {
    label: 'Rose glow',
    darkFx: 1.0,
    monitorFx: 1.15,
    blurAmount: 1.45,
    camBold: 1.2,
    accentCol: '#f472b6',
    string: 'strGold',
    heroString: 'brGold',
    altString: 'strGold',
  },
};

const MAX_COLS = 41;
const INDENT = 2;

export function slugFn(name) {
  const parts = String(name || 'lirik')
    .replace(/[^A-Za-z0-9 ]+/g, ' ')
    .trim()
    .split(/\s+/)
    .filter(Boolean);
  if (!parts.length) return 'lirik';
  return parts
    .map((p, i) => (i === 0 ? p.toLowerCase() : p[0].toUpperCase() + p.slice(1).toLowerCase()))
    .join('')
    .slice(0, 22);
}

/** Pecah satu baris lirik jadi potongan <= maxKar biar nggak nabrak minimap. */
function chunkLine(text, max) {
  const words = String(text).replace(/\s+/g, ' ').trim().split(' ').filter(Boolean);
  if (!words.length) return [];
  const out = [];
  let cur = '';
  for (const w of words) {
    if (!cur) cur = w;
    else if (cur.length + 1 + w.length <= max) cur += ` ${w}`;
    else {
      out.push(cur);
      cur = w;
    }
  }
  if (cur) out.push(cur);
  return out;
}

const esc = (s) => String(s).replace(/\\/g, '\\\\').replace(/"/g, '\\"');

/** Lirik mentah -> [{ t, text }] dengan timestamp detik. */
export function normalizeLines(lines, duration) {
  const clean = (lines || [])
    .map((l) => ({ t: Number(l.t), text: String(l.text || '').trim() }))
    .filter((l) => l.text && Number.isFinite(l.t))
    .map((l) => ({ t: Math.max(0, Math.min(duration - 0.35, l.t)), text: l.text }));
  clean.sort((a, b) => a.t - b.t);
  return clean;
}

export function buildChoreography(cfg) {
  const {
    title = 'lirik.ts',
    artist = '',
    author = 'ZaveDown',
    fnName = 'lirik',
    duration,
    totalFrames,
    bpm = 110,
    beatPhase = 0,
    style = 'oled',
    lines = [],
    seed = 2026,
  } = cfg;

  const S = STYLES[style] || STYLES.oled;
  const brandTab = `${String(author).toLowerCase().replace(/[^a-z0-9]/g, '') || 'zavedown'}.ts`;
  const intensity = S.camBold;
  const multiLine = lines.length > 6;

  // ---- rente token: deklarasi array + tiap lirik jadi elemen string ----
  const lineDefs = [];
  const push = (num, indent, tokens, extra = {}) => lineDefs.push({ num, indent, tokens, ...extra });

  let num = 0;
  const nn = () => String(++num).padStart(2, '0');

  const startT = 0.05;
  push(nn(), 0, [
    { text: 'export ', color: 'kw', t0: startT, t1: startT + 0.12 },
    { text: 'const ', color: 'kw', t0: startT + 0.14, t1: startT + 0.24 },
    { text: fnName, color: 'fn', t0: startT + 0.26, t1: startT + 0.52, hero: 0.9 },
    { text: ' = [', color: 'punct', t0: startT + 0.54, t1: startT + 0.66 },
  ]);

  // deteksi baris chorus (muncul lebih dari sekali) buat aksen kamera & warna
  const freq = new Map();
  for (const l of lines) {
    const key = l.text.toLowerCase();
    freq.set(key, (freq.get(key) || 0) + 1);
  }

  let lastEnd = 0;
  let chorusSeen = false;
  let badgeDone = false;
  let liveDone = false;
  let autoDone = false;
  let squiggleDone = false;

  lines.forEach((line, idx) => {
    const next = lines[idx + 1];
    const lineEnd = next ? Math.min(next.t, line.t + 6.0) : Math.min(duration - 0.4, line.t + 5.5);
    const gap = line.t - lastEnd;
    lastEnd = lineEnd;

    // komentar pemisah di jeda panjang (verse / bridge)
    if (multiLine && idx > 0 && gap > 2.6) {
      const label = gap > 9 ? '// bridge' : idx < lines.length / 2 ? '// verse ii' : '// chorus ii';
      push(nn(), 0, [{ text: label, color: 'comment', t0: line.t - 1.35, t1: line.t - 1.15 }]);
    }

    const isChorus = (freq.get(line.text.toLowerCase()) || 0) > 1;
    if (isChorus) chorusSeen = true;
    const chunks = chunkLine(line.text, MAX_COLS - INDENT - 4);
    const chunkSpan = (lineEnd - line.t) / Math.max(1, chunks.length);

    chunks.forEach((chunk, ci) => {
      const t0 = line.t + ci * chunkSpan;
      const tEnd = t0 + Math.max(0.7, Math.min(chunkSpan, 0.10 * chunk.length + 0.6));
      const color = isChorus ? S.heroString : (ci % 2 ? S.altString : S.string);
      const hero = isChorus ? 1.15 : 0.85;

      const tokens = [];
      const italicEcho = isChorus && chunks.length === 1 && !line.echoDone;

      tokens.push({ text: '"', color, t0, t1: t0 });
      tokens.push({ text: esc(chunk) + (ci === chunks.length - 1 ? '"' : ' "'), color, t0: t0 + 0.02, t1: tEnd, hero, snapIn: isChorus && ci === 0 });
      if (ci === chunks.length - 1) tokens.push({ text: ',', color: 'punct', t0: tEnd, t1: tEnd + 0.04 });

      const extra = {};
      if (italicEcho) extra.cursorColor = '#f472b6';
      if (isChorus) extra.reflection = true;

      // ---- showpiece: autocomplete di baris chorus pertama ----
      if (!autoDone && isChorus) {
        autoDone = true;
        extra.autocomplete = {
          tOpen: Math.max(0.2, t0 - 1.1),
          tSelect: Math.max(0.3, t0 - 0.65),
          tAccept: Math.max(0.4, t0 - 0.35),
          anchorChar: Math.min(24, 1 + Math.min(chunk.length, 12)),
          items: [
            { kind: 'm', label: 'keepYouInTheDark', sig: '(light: false)', color: '#e5c07b' },
            { kind: 'm', label: 'showYouTheShape', sig: '(of: heart)', color: '#98c379' },
          ],
        };
      }

      // ---- showpiece: squiggle di baris chorus pertama ----
      if (!squiggleDone && isChorus && chunk.length > 10) {
        squiggleDone = true;
        extra.squiggle = {
          tStart: t0 + Math.min(1.5, (tEnd - t0) * 0.7),
          startChar: 1,
          endChar: Math.min(chunk.length + 1, 1 + Math.max(8, Math.floor(chunk.length * 0.55))),
          color: '#e5c07b',
        };
      }

      // ---- showpiece: badge verified di chorus terakhir ----
      if (!badgeDone && isChorus && idx > lines.length * 0.6) {
        badgeDone = true;
        extra.badge = { tStart: tEnd + 0.25, text: '✓ on beat', color: '#98c379' };
      }

      // ---- showpiece: live replace di pengulangan chorus terakhir ----
      if (!liveDone && isChorus && idx > lines.length * 0.7 && chunk.length > 14) {
        liveDone = true;
        const cut = Math.max(6, Math.floor(chunk.length * 0.55));
        const prefix = esc(chunk.slice(0, cut));
        const tail = esc(chunk.slice(cut)) + '",';
        const tReplace = tEnd + 0.05;
        tokens.length = 0;
        tokens.push({ text: '"', color, t0, t1: t0 });
        tokens.push({ text: prefix, color, t0: t0 + 0.02, t1: tEnd, hero });
        tokens.push({ text: tail, color: 'orange', t0: tReplace + 0.18, t1: tReplace + 1.05, hero: 1.2 });
        extra.liveReplace = {
          tOldStart: tEnd + 0.05,
          tOldEnd: tEnd + 0.55,
          tSelectStart: tEnd + 0.62,
          tReplaceAt: tReplace + 0.18,
          colStart: 1 + cut,
          oldText: chunk.slice(cut) + '",',
          oldColor: 'orange',
        };
      }

      push(nn(), INDENT, tokens, extra);
    });
  });

  const closeT = Math.max(lastEnd + 0.6, duration - 1.1);
  push(nn(), 0, [{ text: ']', color: 'brViolet', t0: closeT, t1: closeT + 0.06 }]);
  push(nn(), 0, [{ text: 'as const;', color: 'punct', t0: closeT + 0.08, t1: closeT + 0.24 }]);

  // ---- kamera: satu shot tiap ~1.1s, buka/tutup wide ----
  const shots = [];
  const curves = ['float', 'whip', 'zolly', 'float'];
  shots.push({ t: 0, dist: 780, yaw: 0.5, pitch: -0.21, roll: 0.13, fov: 46, trackX: 0.25, panBiasX: -22, panBiasY: 20, curve: 'snapOut' });
  let ct = 0.62;
  let i = 0;
  while (ct < duration - 1.5) {
    const curve = curves[i % curves.length];
    const d = curve === 'whip' ? 228 + (i % 3) * 16 : curve === 'zolly' ? 330 + (i % 3) * 18 : 280 + (i % 4) * 18;
    shots.push({
      t: Number(ct.toFixed(3)),
      dist: Math.round(d / Math.max(0.85, intensity)),
      yaw: Number(((i % 2 ? -1 : 1) * (0.3 + (i % 4) * 0.06)).toFixed(3)),
      pitch: Number(((i % 3 - 1) * 0.11).toFixed(3)),
      roll: Number(((i % 2 ? -1 : 1) * (0.08 + (i % 3) * 0.03)).toFixed(3)),
      fov: curve === 'zolly' ? 35 : curve === 'whip' ? 49 : 42,
      trackX: Number((0.86 + (i % 3) * 0.04).toFixed(2)),
      panBiasX: (i % 5 - 2) * 6,
      panBiasY: (i % 3 - 1) * 5,
      curve,
    });
    ct += 1.02 + (i % 4) * 0.11;
    i++;
  }
  shots.push({ t: Number((duration - 1.2).toFixed(3)), dist: 830, yaw: -0.28, pitch: 0.2, roll: -0.08, fov: 46, trackX: 0.25, panBiasX: -8, panBiasY: -10, curve: 'float' });

  // ---- impact / glitch / rack focus ----
  const impacts = lines.filter((_, k) => k % 2 === 0).slice(0, 14).map((l, k) => ({ t: Number(l.t.toFixed(2)), s: Number((1.0 + (k % 3) * 0.12).toFixed(2)) }));
  const glitches = [];
  if (lines.length > 3) {
    glitches.push({ t0: Number((lines[1].t + 0.02).toFixed(2)), t1: Number((lines[1].t + 0.2).toFixed(2)), strength: 0.72 });
  }
  const rack = [
    { t0: 0, t1: 0.46, shift: 56, mode: 'intro' },
    { t0: Number(Math.max(0, duration - 1.35).toFixed(2)), t1: duration, shift: 66, mode: 'outro' },
  ];

  // ---- brand chrome ----
  const terminal = [
    { t0: 0.15, t1: 0.58, prefix: `${String(author).toLowerCase()}@dev `, pCol: '#98c379', text: `~/${author} (main*) $ bun run ${title}`, col: '#d1d5db' },
    { t0: Number((lines[0]?.t || 1).toFixed(2)), t1: Number(((lines[0]?.t || 1) + 0.5).toFixed(2)), prefix: 'info ', pCol: '#61afef', text: 'lirik sinkron · siap render', col: '#9ca3af' },
    { t0: Number(Math.max(0, lastEnd - 0.3).toFixed(2)), t1: Number(Math.max(0, lastEnd + 0.4).toFixed(2)), prefix: '✓ ', pCol: '#98c379', text: `compiled by ${author} · 0 errors`, col: '#98c379' },
  ];
  if (chorusSeen) {
    const firstChorus = lines.find((l) => (freq.get(l.text.toLowerCase()) || 0) > 1);
    terminal.splice(2, 0, { t0: Number(firstChorus.t.toFixed(2)), t1: Number((firstChorus.t + 0.55).toFixed(2)), prefix: 'git ', pCol: '#e5c07b', text: 'commit lirik: chorus hook', col: '#e5c07b' });
  }

  const explorer = [
    { indent: 1, icon: '▾', iconCol: '#9ca3af', name: 'src', col: '#cbd5e1' },
    { indent: 2, icon: 'TS', iconCol: '#3178c6', name: title, col: '#f0f6fc', active: true, git: 'M' },
    { indent: 2, icon: 'TS', iconCol: '#56b6c2', name: brandTab, col: '#9ca3af' },
    { indent: 2, icon: 'TS', iconCol: '#3178c6', name: 'lagu.d.ts', col: '#8b949e' },
    { indent: 1, icon: '{}', iconCol: '#e5c07b', name: 'package.json', col: '#8b949e' },
  ];

  const tk = (t) => `{ text: ${q(t.text)}, color: ${q(t.color)}, t0: ${Number(t.t0.toFixed(3))}, t1: ${Number(t.t1.toFixed(3))}${t.hero ? `, hero: ${t.hero}` : ''}${t.snapIn ? `, snapIn: true` : ''} }`;
  const lineSrc = lineDefs
    .map((l) => {
      const extras = [];
      if (l.reflection) extras.push('reflection: true');
      if (l.cursorColor) extras.push(`cursorColor: ${q(l.cursorColor)}`);
      if (l.autocomplete) extras.push(`autocomplete: ${JSON.stringify(l.autocomplete)}`);
      if (l.squiggle) extras.push(`squiggle: ${JSON.stringify(l.squiggle)}`);
      if (l.badge) extras.push(`badge: ${JSON.stringify(l.badge)}`);
      if (l.liveReplace) extras.push(`liveReplace: ${JSON.stringify(l.liveReplace)}`);
      const head = [`num: ${q(l.num)}`, `indent: ${l.indent}`, ...extras].join(', ');
      return `  {\n    ${head},\n    tokens: [\n${l.tokens.map((t) => `      ${tk(t)},`).join('\n')}\n    ],\n  },`;
    })
    .join('\n');

  return `// AUTO-GENERATED oleh server/lirikvid — ${new Date().toISOString()}
// Engine: LyricsEnrai (enraidev). Style: ${style}

export const META = {
  title: ${q(title)},
  artist: ${q(artist)},
  author: ${q(author)},
  brandTab: ${q(brandTab)},
  fnName: ${q(fnName)},
  width: ${cfg.width || 1080},
  height: ${cfg.height || 1920},
  fps: ${cfg.fps || 120},
  duration: ${Number(duration.toFixed(3))},
  totalFrames: ${totalFrames},
  bpm: ${Number(bpm.toFixed(2))},
  beatPhase: ${Number(beatPhase.toFixed(4))},
  gitBumpAt: ${Number((lines[Math.floor(lines.length / 2)]?.t || duration / 2).toFixed(2))},
  errorTimes: [${lines[1] ? Number((lines[1].t + 0.05).toFixed(2)) : 3.55}],
  clearErrorAt: ${Number(Math.max(0, lastEnd - 0.4).toFixed(2))},
  fileIcon: 'TS',
  langLabel: 'TypeScript',
  tabIconCol: '#3178c6',
  tab2IconCol: '#9d174d',
  accentCol: ${q(S.accentCol)},
  moodShift: [9998, 9999],
  flareWindow: [9996, 9997, 9998, 9999],
  highlightWord: 'heart',
  highlightAt: ${Number(Math.max(0, (lines[lines.length - 1]?.t || duration) - 3).toFixed(2))},
  blurAmount: ${S.blurAmount},
  monitorFx: ${S.monitorFx},
  darkFx: ${S.darkFx},
  darkDesat: 0.0,
  camBold: ${S.camBold},
  scrollKeepRow: 14,
  seed: ${seed},
};

export const PALETTE = ${JSON.stringify(PALETTE, null, 2)};

export const EXPLORER_FILES = ${JSON.stringify(explorer, null, 2)};

export const TERMINAL_LOGS = ${JSON.stringify(terminal, null, 2)};

export const IMPACT_TIMES = ${JSON.stringify(impacts, null, 2)};

export const ERROR_GLITCH_WINDOWS = ${JSON.stringify(glitches, null, 2)};

export const RACK_FOCUS_WINDOWS = ${JSON.stringify(rack, null, 2)};

export const FLYOVER_TRANSITIONS = [];

export const CAMERA_SHOTS = ${JSON.stringify(shots, null, 2)};

export const LINES = [
${lineSrc}
];
`;
}
