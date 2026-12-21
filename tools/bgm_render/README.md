# BGM Render Tool (Tail-Overlap → PCM WAV)

`node tools/bgm_render/render_bgm.js [--config songs/eyeboss_cthulhu.json] [--reuse-raw] [--skip-deploy]`

- Requires: Node.js, REAPER 7 (`D:\Dev\REAPER\reaper.exe`), Windows PowerShell.
- **Close REAPER before running**: helper refuses to run if `reaper.exe` is already running.
- Steps:
  1. Generate 6 RPP copies from the song RPP: strip master FX (pre-master), 32-bit float WAV, CRLF, time selection + generous render tail (`maxTailMs=8000`).
  2. REAPER CLI renders raw stems (`A/B × full/base/drums`).
  3. Auto-detect tail decay: find last sample above `-80 dBFS` after `body_frames`, add 200 ms margin, align to 100 ms → uniform tail length (Eyeboss Cthulhu = **2400 ms**). Fail if not decayed within `maxTailMs`.
  4. Trim every deliverable to `body_frames + tail_frames`, apply `headroomDb` (`-6.5 dB`); verify peak < 0 dBFS and tail last 100 ms ≤ -80 dBFS.
  5. Write 44.1 kHz stereo 32-bit float WAV directly into `Art/Audio/BGM/EyeBoss/pcm/` (`.gdignore` folder, preloaded by `BgmDirector`) and write `report.json` in work dir (`%TEMP%/opencode/bgm_render/<song>/`).
- `--reuse-raw`: reuse rendered raws in work dir; `--skip-deploy`: only verify/report.
- Optional env `BGM_REAPER_EXE`: override REAPER executable (e.g. isolated portable copy).
- Song config: `songs/eyeboss_cthulhu.json`; see `docs/bgm_rendering_pipeline.md` for full paradigm.
