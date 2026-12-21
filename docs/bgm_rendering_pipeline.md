# BGM Tail-Overlap + 手动 Sample Timeline 范式

适用于 Eyeboss《CthulhuReinventing》以及以后修改 BGM / 新歌。

## 1. 素材渲染（REAPER → PCM WAV）

使用 `tools/bgm_render/`：

```powershell
# 运行前关闭 REAPER（脚本检测到 reaper.exe 会报错，避免干扰打开中的工程）
node tools/bgm_render/render_bgm.js
```

脚本自动完成：

1. 读取 `tools/bgm_render/songs/eyeboss_cthulhu.json`（源 RPP、BPM/拍号、小节范围、鼓轨编号、headroom、输出路径）。
2. 生成 6 个临时 RPP（A/B × full/base/drums）：去掉 master `<MASTERFXLIST>`，32-bit float WAV、CRLF、time selection + `RENDER_RANGE 2 0 0 4 8000`。
3. REAPER CLI 渲染 raw stems；校验帧数。
4. 自动检测尾音：在 `body_frames` 之后从后往前找最后一个 > `-80 dBFS` 的样本，加 200 ms 余量、向上对齐 100 ms；本曲测得 **tail = 2400 ms**。若到 `maxTailMs` 仍未衰减完则报错，提示加大 `maxTailMs`。
5. 统一裁到 `body_frames + tail_frames`，整体乘 `-6.5 dB` headroom；校验峰值 < 0 dBFS、tail 最后 100 ms ≤ -80 dBFS。
6. 直接输出 44.1kHz stereo 32-bit float WAV 到 `Art/Audio/BGM/EyeBoss/pcm/`（该目录有 `.gdignore`，Godot 不导入，由 `BgmDirector` 用 `FileAccess` 预加载成 PackedFloat32Array），并写 `report.json`。

本曲参数：

- BPM 130，4 拍/小节；小节 = 1.846153846 s。
- A（`boss_intro`）：本体 0..2 小节 = 162,831 帧（3.6923077 s），`loop_start_seconds = 0`，`body_end_seconds = 3.69230769230769`；素材 = 本体 + 2.400 s tail（268,671 帧）。
- B（`boss_main`）：本体 2..52 小节 = 4,070,769 帧（92.307687 s），`loop_start_seconds = 18 小节 = 33.23076923076923 s`，`body_end_seconds = 50 小节 = 92.3076923076923`；素材 = 本体 + 2.400 s tail（4,176,609 帧）。
- 鼓点层 = RPP 第 9/10 轨 `Drum` + `Pop Drum`；base = 其余轨。
- 素材为 pre-master 分层，headroom -6.5 dB；Godot `Music` 总线 `AudioEffectHardLimiter`：`pre_gain_db = +6.5`、`ceiling_db = -1.0`、`release = 0.1`。
- `Art/Audio/BGM/EyeBoss/*.ogg` 仅作为参考/试听预览保留，游戏运行时不再加载 Ogg。

## 2. 运行时（BgmDirector 手动 sample timeline）

- **预加载 PCM**：`MusicLayer.pcm_path` 指向 WAV；`BgmDirector` 在首次校验/播放时用 `FileAccess` 读取并缓存为 `PackedFloat32Array`（44.1kHz stereo）。`preload_section(section)` 可提前加载。
- **自管整数采样帧时间轴**：一个 `AudioStreamGenerator`（mix_rate=44100、buffer 0.20s、target 0.12s）作为唯一 BGM 输出；自己维护 `_timeline_frame`（下一个要混音的采样帧）。不使用 `create_timer` / `get_playback_position` / `get_time_since_last_mix` / `output_latency` 对齐音频。
- **voice 对象池**：预分配 16 个 `Voice{data, layer_id, owner_gen, source_start, timeline_start, timeline_end, fade...}`，播放结束（`timeline_end <= frame_end`）自动回收复用；不创建 AudioStreamPlayer/解码器/seek。
- **循环边界**：主 voice 到 `body_end_frame` 时，在时间轴同一帧排入新 voice（source 从 `loop_start_frame` 开始），旧 voice 的 `timeline_end` 在素材末尾，自然继续播尾音并与之叠加；边界由整数帧精确控制。
- **A→B**：`COMPLETE_LOOP` 在旧段 `body_end_frame` 边界帧启动 B（source 0），旧 A voice 继续播尾音；`IMMEDIATE` 立即重启目标段；`fade_seconds > 0` 边界前淡出、边界处目标淡入；`overlap_seconds > 0` 提前 overlap 帧启动目标并交叉淡化（fade 截断到 overlap）。
- **层音量**：`set_layer_volume` 更新全局 layer 增益；`fade > 0` 在混音器里逐采样线性 ramp；`get_layer_volume` 返回当前增益换算后的 dB 值。
- **API 兼容**：保留 `play_section` / `stop` / `switch_section` / `set_layer_volume` / `get_current_*` / `get_seconds_to_next_boundary` / `_finish_pending_transition` 等接口与信号。

## 3. 试听与验证

1. Godot 重新导入：`godot.windows.opt.tools.64.exe --headless --import --path <工作区>`。
   - **导出注意**：PCM 目录带 `.gdignore`，不属于资源文件系统，`export_presets.cfg` 必须通过 `include_filter` 显式包含 `Art/Audio/BGM/EyeBoss/pcm/*.wav`（已配置）；发布前需实际导出一次，确认 PCK 内含 PCM 且游戏内 BGM 正常播放。
2. 跑 smoke tests（7 个）：
   - `audio_manager_smoke_test.tscn`
   - `music_resource_smoke_test.tscn`
   - `bgm_director_smoke_test.tscn`
   - `music_transition_smoke_test.tscn`
   - `music_flow_smoke_test.tscn`
   - `bgm_timeline_smoke_test.tscn`（循环边界精确帧 / 尾音重叠 / 自动 COMPLETE_LOOP / 池复用）
   - `boss_music_flow_smoke_test.tscn`
3. 也可先在 `bgm_spike` 试听项目验证同一套混音器原理。

## 4. 改 BGM / 新歌适配

1. 复制并修改 `tools/bgm_render/songs/eyeboss_cthulhu.json`：`reaperProject`、`bpm`/`barBeats`、`sections`（`startBar`/`endBar`/`bodyBars`/`loopStartBar` 为 0 起始小节序号；注意 `bodyBars` 表示“相对全曲起点第几小节结束”，例如 B 是第 3–52 小节，填 `bodyBars: 50`，不是 50 小节长度；`drumTracks` 为 1 起始轨号）、`deliverables`（输出路径 `Art/Audio/BGM/EyeBoss/pcm/*.wav`）。
2. 运行 `node tools/bgm_render/render_bgm.js --config tools/bgm_render/songs/<song>.json`，把 `report.json` 的 `bodyEndSeconds`/`loopStartSeconds` 填进对应 `MusicPart` `.tres`，`MusicLayer.pcm_path` 指向输出 WAV。
3. 若新歌 headroom 不足，脚本会失败并提示所需 `headroomDb`；需同步修改 `BgmDirector._ensure_music_bus()` 的 `pre_gain_db = -headroomDb`（整个 Music 总线共享同一 limiter/pre-gain，所有歌曲使用同一 headroom）。
