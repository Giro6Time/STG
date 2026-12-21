#!/usr/bin/env node
// BGM tail-overlap PCM 渲染脚本（REAPER → float32 WAV → 游戏 PCM 素材）。
// 用法: node tools/bgm_render/render_bgm.js [--config songs/eyeboss_cthulhu.json] [--reuse-raw] [--skip-deploy]
const fs = require('fs');
const path = require('path');
const os = require('os');
const crypto = require('crypto');
const { spawnSync } = require('child_process');

const SCRIPT_DIR = __dirname;
const REPO_ROOT = path.resolve(SCRIPT_DIR, '..', '..');
const PS_HELPER = path.join(SCRIPT_DIR, 'run_reaper.ps1');
const FLOAT_RENDER_CFG = 'ZXZhdyAAAQ==';

function parseArgs(argv) {
  const out = { config: path.join(SCRIPT_DIR, 'songs', 'eyeboss_cthulhu.json'), reuseRaw: false, skipDeploy: false };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--config') out.config = path.resolve(argv[++i]);
    else if (a === '--reuse-raw') out.reuseRaw = true;
    else if (a === '--skip-deploy') out.skipDeploy = true;
    else throw new Error(`Unknown argument: ${a}`);
  }
  return out;
}

function runReaperRender(rpp, outFile, timeoutSec) {
  const args = ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', PS_HELPER, '-Mode', 'render', '-Target', rpp, '-OutFile', outFile, '-TimeoutSec', String(timeoutSec || 240)];
  const r = spawnSync('powershell.exe', args, { encoding: 'utf8', timeout: (timeoutSec + 30) * 1000, windowsHide: false });
  if (r.error) throw new Error(`REAPER helper failed: ${r.error.message}`);
  if (r.status !== 0) throw new Error(`REAPER render failed (${rpp}):\n${r.stdout || ''}\n${r.stderr || ''}`);
}

function readWav(file) {
  const b = fs.readFileSync(file);
  if (b.toString('ascii', 0, 4) !== 'RIFF' || b.toString('ascii', 8, 12) !== 'WAVE') throw new Error(`Not RIFF/WAVE: ${file}`);
  let o = 12, fmt = null, data = null;
  while (o + 8 <= b.length) {
    const id = b.toString('ascii', o, o + 4);
    const size = b.readUInt32LE(o + 4);
    const body = o + 8;
    if (id === 'fmt ') fmt = { format: b.readUInt16LE(body), channels: b.readUInt16LE(body + 2), sampleRate: b.readUInt32LE(body + 4), bits: b.readUInt16LE(body + 14) };
    else if (id === 'data') data = { offset: body, size };
    o = body + size + (size % 2);
  }
  if (!fmt || !data) throw new Error(`Missing fmt/data: ${file}`);
  if (fmt.format !== 3 || fmt.bits !== 32 || fmt.channels !== 2) throw new Error(`Expected 32-bit float stereo WAV: ${file} ${JSON.stringify(fmt)}`);
  const frames = Math.floor(data.size / 8);
  const samples = new Float32Array(frames * 2);
  for (let i = 0; i < samples.length; i++) samples[i] = b.readFloatLE(data.offset + i * 4);
  return { fmt, frames, samples };
}

function writeWavFloat32(file, samples, frames, rate) {
  const dataSize = frames * 2 * 4;
  const b = Buffer.alloc(56 + dataSize);
  b.write('RIFF', 0, 'ascii');
  b.writeUInt32LE(56 + dataSize - 8, 4);
  b.write('WAVE', 8, 'ascii');
  b.write('fmt ', 12, 'ascii');
  b.writeUInt32LE(16, 16);
  b.writeUInt16LE(3, 20);
  b.writeUInt16LE(2, 22);
  b.writeUInt32LE(rate, 24);
  b.writeUInt32LE(rate * 8, 28);
  b.writeUInt16LE(8, 32);
  b.writeUInt16LE(32, 34);
  b.write('fact', 36, 'ascii');
  b.writeUInt32LE(4, 40);
  b.writeUInt32LE(frames, 44);
  b.write('data', 48, 'ascii');
  b.writeUInt32LE(dataSize, 52);
  for (let i = 0; i < frames * 2; i++) b.writeFloatLE(samples[i], 56 + i * 4);
  fs.writeFileSync(file, b);
}

function peakOf(s, f0 = 0, f1 = Infinity) {
  let p = 0;
  f1 = Math.min(f1, Math.floor(s.length / 2));
  for (let i = f0 * 2; i < f1 * 2; i++) { const a = Math.abs(s[i]); if (a > p) p = a; }
  return p;
}
function db(x) { return 20 * Math.log10(Math.max(x, 1e-12)); }
function sha256(file) { return crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex'); }
function r(n, digits = 6) { return Number(n.toFixed(digits)); }

function buildRpp(src, cfg, section, stem, outWav) {
  let text = src.replace(/  <MASTERFXLIST[\s\S]*?\r?\n  >/, '  <MASTERFXLIST\r\n    SHOW 0\r\n    LASTSEL 0\r\n    DOCKED 0\r\n  >');
  if (/ReaLimit/i.test(text)) throw new Error('ReaLimit still present after stripping MASTERFXLIST');
  const barSec = cfg.barBeats * 60 / cfg.bpm;
  const startSec = section.startBar * barSec;
  const endSec = section.endBar * barSec;
  const drums = new Set(cfg.drumTracks);
  const lines = text.split(/\r?\n/);
  let trackIndex = 0;
  const out = [];
  for (const line of lines) {
    if (/^  <TRACK /.test(line)) trackIndex++;
    if (/^  RENDER_FILE /.test(line)) out.push(`  RENDER_FILE "${outWav.replace(/\\/g, '/')}"`);
    else if (/^  RENDER_PATTERN /.test(line)) out.push('  RENDER_PATTERN ""');
    else if (/^  RENDER_RANGE /.test(line)) out.push(`  RENDER_RANGE 2 0 0 4 ${cfg.maxTailMs}`);
    else if (/^  RENDER_STEMS /.test(line)) out.push('  RENDER_STEMS 0');
    else if (/^  SELECTION /.test(line)) out.push(`  SELECTION ${startSec} ${endSec}`);
    else if (/^  SELECTION2 /.test(line)) out.push(`  SELECTION2 ${startSec} ${endSec}`);
    else if (/^    MUTESOLO /.test(line)) {
      const isDrum = drums.has(trackIndex);
      const muted = stem === 'base' ? isDrum : stem === 'drums' ? !isDrum : false;
      out.push(line.replace(/^    MUTESOLO \d+/, `    MUTESOLO ${muted ? 1 : 0}`));
    } else out.push(line);
  }
  text = out.join('\r\n').replace(/(<RENDER_CFG\r?\n\s+)ZXZh\w+AAQ==(\r?\n\s+>)/, `$1${FLOAT_RENDER_CFG}$2`);
  if (!text.includes(FLOAT_RENDER_CFG)) throw new Error('RENDER_CFG float replace failed');
  return text;
}

function main() {
  const args = parseArgs(process.argv);
  const cfg = JSON.parse(fs.readFileSync(args.config, 'utf8'));
  const rate = cfg.sampleRate || 44100;
  const barSec = cfg.barBeats * 60 / cfg.bpm;
  const workDir = cfg.workDir || path.join(os.tmpdir(), 'opencode', 'bgm_render', cfg.name);
  for (const sub of ['rpp', 'raw', 'prepared']) fs.mkdirSync(path.join(workDir, sub), { recursive: true });
  const maxTailFrames = Math.round(cfg.maxTailMs / 1000 * rate);
  const windowFrames = Math.round(cfg.tailWindowMs / 1000 * rate);
  const marginFrames = Math.round(cfg.tailMarginMs / 1000 * rate);
  const minTailFrames = Math.round((cfg.minTailMs || 1000) / 1000 * rate);
  const thresholdLin = Math.pow(10, cfg.tailThresholdDb / 20);
  const gain = Math.pow(10, cfg.headroomDb / 20);
  console.log(`[bgm_render] ${cfg.name} workDir=${workDir}`);

  const src = fs.readFileSync(cfg.reaperProject, 'utf8');
  const sections = {};
  for (const s of cfg.sections) {
    const startSec = s.startBar * barSec;
    const endSec = s.endBar * barSec;
    const bodyFrames = Math.round(endSec * rate) - Math.round(startSec * rate);
    sections[s.id] = { ...s, bodyFrames, expectedRawFrames: bodyFrames + maxTailFrames, loopStartSeconds: s.loopStartBar * barSec, bodyEndSeconds: s.bodyBars * barSec };
  }

  const rawCache = {};
  for (const s of cfg.sections) {
    for (const stem of cfg.renderStems) {
      const key = `${s.id}_${stem}`;
      const rpp = path.join(workDir, 'rpp', `${key}.rpp`);
      const rawWav = path.join(workDir, 'raw', `${key}_raw.wav`);
      if (!(args.reuseRaw && fs.existsSync(rawWav))) {
        fs.writeFileSync(rpp, buildRpp(src, cfg, s, stem, rawWav), 'utf8');
        console.log(`[render] ${key} ...`);
        runReaperRender(rpp, rawWav, 240);
      } else {
        console.log(`[reuse] ${key}`);
      }
      const w = readWav(rawWav);
      if (w.fmt.sampleRate !== rate) throw new Error(`${key}: sample rate ${w.fmt.sampleRate} != ${rate}`);
      if (w.frames !== sections[s.id].expectedRawFrames) throw new Error(`${key}: frames ${w.frames} != expected ${sections[s.id].expectedRawFrames}`);
      rawCache[key] = w;
      console.log(`  ok frames=${w.frames} peak=${db(peakOf(w.samples)).toFixed(2)} dBFS`);
    }
  }

  let maxLastOffset = -1;
  const tailReport = {};
  for (const s of cfg.sections) {
    for (const stem of cfg.renderStems) {
      const key = `${s.id}_${stem}`;
      const w = rawCache[key];
      const body = sections[s.id].bodyFrames;
      let lastOffset = -1;
      for (let f = w.frames - 1; f >= body; f--) {
        const i = f * 2;
        if (Math.abs(w.samples[i]) > thresholdLin || Math.abs(w.samples[i + 1]) > thresholdLin) { lastOffset = f - body; break; }
      }
      tailReport[key] = { lastExceedOffset: lastOffset, lastExceedMs: lastOffset >= 0 ? r(lastOffset / rate * 1000, 1) : 0 };
      if (lastOffset > maxLastOffset) maxLastOffset = lastOffset;
      console.log(`[tail] ${key}: last > ${cfg.tailThresholdDb} dBFS at +${lastOffset >= 0 ? (lastOffset / rate).toFixed(3) : '0'}s`);
    }
  }
  if (maxLastOffset >= maxTailFrames - marginFrames) throw new Error(`Tail not decayed within maxTailMs=${cfg.maxTailMs}; increase maxTailMs`);
  let finalTailFrames = Math.ceil((Math.max(maxLastOffset + 1, 0) + marginFrames) / windowFrames) * windowFrames;
  finalTailFrames = Math.max(finalTailFrames, minTailFrames);
  if (finalTailFrames > maxTailFrames) finalTailFrames = maxTailFrames;
  console.log(`[tail] detected final tail = ${finalTailFrames} frames (${(finalTailFrames / rate * 1000).toFixed(1)} ms)`);

  const reportFiles = {};
  for (const d of cfg.deliverables) {
    const sec = sections[d.section];
    if (!sec) throw new Error(`Deliverable ${d.name}: section "${d.section}" not found in config.sections`);
    const key = `${d.section}_${d.stem}`;
    const raw = rawCache[key];
    if (!raw) throw new Error(`Deliverable ${d.name}: no raw render for ${key}`);
    const outFrames = sec.bodyFrames + finalTailFrames;
    const out = new Float32Array(outFrames * 2);
    const rawPeak = peakOf(raw.samples, 0, outFrames);
    for (let i = 0; i < out.length; i++) out[i] = raw.samples[i] * gain;
    const postPeak = peakOf(out);
    const lastWinPeak = peakOf(raw.samples, outFrames - windowFrames, outFrames);
    if (postPeak >= 0.999) throw new Error(`${d.name}: post-headroom peak ${db(postPeak).toFixed(2)} dBFS >= 0; reduce headroomDb`);
    if (lastWinPeak > thresholdLin) throw new Error(`${d.name}: tail not decayed after trim`);
    const preparedPath = path.join(workDir, 'prepared', `${d.name}.wav`);
    writeWavFloat32(preparedPath, out, outFrames, rate);
    const dest = path.join(REPO_ROOT, d.outputPath);
    if (!args.skipDeploy) {
      fs.mkdirSync(path.dirname(dest), { recursive: true });
      fs.copyFileSync(preparedPath, dest);
      console.log(`[deploy] ${d.name} -> ${dest}`);
    }
    reportFiles[d.name] = {
      outputPath: d.outputPath,
      frames: outFrames,
      durationSeconds: r(outFrames / rate, 6),
      bodyFrames: sec.bodyFrames,
      bodyEndSeconds: r(sec.bodyEndSeconds, 10),
      loopStartSeconds: r(sec.loopStartSeconds, 10),
      tailFrames: finalTailFrames,
      tailSeconds: r(finalTailFrames / rate, 6),
      rawPeakDb: r(db(rawPeak), 2),
      postHeadroomPeakDb: r(db(postPeak), 2),
      tailLastWindowPeakDb: r(db(lastWinPeak), 2),
      sha256: args.skipDeploy ? null : sha256(dest),
    };
    console.log(`[prepared] ${d.name}: frames=${outFrames} body=${sec.bodyFrames} tail=${finalTailFrames} peak=${db(postPeak).toFixed(2)} dBFS tailLastWin=${db(lastWinPeak).toFixed(2)} dBFS`);
  }

  const report = {
    song: cfg.name,
    generatedAt: new Date().toISOString(),
    reaperProject: cfg.reaperProject,
    bpm: cfg.bpm,
    barBeats: cfg.barBeats,
    headroomDb: cfg.headroomDb,
    godotPreGainDb: -cfg.headroomDb,
    maxTailMs: cfg.maxTailMs,
    detectedTailMs: r(finalTailFrames / rate * 1000, 1),
    tailThresholdDb: cfg.tailThresholdDb,
    sections: Object.fromEntries(Object.entries(sections).map(([id, s]) => [id, {
      startBar: s.startBar, endBar: s.endBar, bodyBars: s.bodyBars, loopStartBar: s.loopStartBar,
      bodyFrames: s.bodyFrames, bodyEndSeconds: r(s.bodyEndSeconds, 10), loopStartSeconds: r(s.loopStartSeconds, 10),
    }])),
    tailDetection: tailReport,
    files: reportFiles,
  };
  fs.writeFileSync(path.join(workDir, 'report.json'), JSON.stringify(report, null, 2) + '\n', 'utf8');
  console.log(`[done] report: ${path.join(workDir, 'report.json')}`);
  console.log(`[done] tail=${report.detectedTailMs}ms bodyEnd A=${report.sections.A.bodyEndSeconds} B=${report.sections.B.bodyEndSeconds} loopStartB=${report.sections.B.loopStartSeconds}`);
}

try { main(); } catch (err) { console.error(`[bgm_render] ERROR: ${err && err.stack ? err.stack : err}`); process.exit(1); }
