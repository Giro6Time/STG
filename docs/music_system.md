# 音乐系统（BGM）设计

本文说明 STG 的 BGM 播放与 Boss 音乐流程。目标是把“音乐怎么播”和“游戏什么时候让音乐做什么”分开，避免继续把段落、循环和流程判断堆进 SFX 管理器。

## 职责边界

- `SFXManager`：原 `AudioManager`，只负责 SFX、2D 音效、音效池、总线音量。迁移完成后不再管理 BGM。
- `BgmDirector`：通用音乐播放层。负责 PCM 预加载、手动采样帧时间轴调度、循环与尾音叠层、分层音量、段落切换。不知道 Boss 阶段，也不知道“开战”是什么。
- `MusicFlowPlayer`：Boss/关卡流程适配层。读取 `MusicFlowConfig`，把游戏事件翻译成 `BgmDirector` 的播放/切换/调层动作。
- Boss 流程脚本：只决定何时触发事件，例如 `battle_start`、`drums_on`、`drums_off`。不硬编码音乐段落和切换方式。

```text
Boss 流程
  trigger(event)
      ↓
MusicFlowPlayer + MusicFlowConfig
      ↓
BgmDirector
      ↓
MusicSection / MusicPart / MusicLayer
      ↓
AudioStreamGenerator（手动 sample timeline + voice 池）
      ↓
Music 总线 + limiter
```

## 数据模型

### MusicLayer

一条 stem：

- `layer_id: StringName`
- `pcm_path: String`（44.1kHz、stereo、32-bit float WAV，包含「本体 + 完整尾音」；路径在 `Art/Audio/BGM/EyeBoss/pcm/` 下，该目录用 `.gdignore` 阻止 Godot 导入，由 `BgmDirector` 用 `FileAccess` 预加载为 PackedFloat32Array）
- `volume_db: float`

所有层的帧数必须一致（`BgmDirector._validate_section` 校验）。

### MusicPart

Section 内部的一个播放单元：

- `layers: Array[MusicLayer]`
- `play_mode: ONCE / LOOP`
- `loop_start_seconds: float`（音乐循环起点，秒）
- `body_end_seconds: float`（音乐本体结束时间，秒；`0` 表示等于素材长度。本体之后到文件末尾是完整尾音）
- `loop_count: int`（0 表示无限）

`loop_start_seconds .. body_end_seconds` 是循环体，`body_end_seconds .. 文件末尾` 是完整尾音。Loop Start / 循环体长度最好落在小节边界上，否则给出 warning。本期只实现无限循环，`loop_count > 0` 先警告并忽略。

### MusicSection

- `section_name: StringName`
- `bpm: float`（必须 > 0；默认 0 表示未配置，Section 会被 `BgmDirector` 拒绝）
- `bar_beats: int`（默认 4，必须 > 0）
- `parts: Array[MusicPart]`

当前用法：

- `boss_intro`：一个 `LOOP` Part，`loop_start_seconds = 0`，`body_end_seconds = 2 小节`
- `boss_main`：一个 `LOOP` Part，`loop_start_seconds = 18 小节`，`body_end_seconds = 50 小节`（循环体 32 小节）
- 以后可以加更多 Section，不需要改 `BgmDirector`

Section 是单段资源；多个 Section 用独立 `.tres`（如 `boss_intro_section.tres` / `boss_main_section.tres`），由 `MusicFlowConfig.states` 引用，不做多段容器。

**实现范围：** 本期 `BgmDirector` 只播放 Section 的第一个 Part；`parts` 数组保留给后续多 Part 编排。遇到多个 Part 时先 `push_warning` 并只播放第一个，避免静默行为。多 Part 顺序播放不在本期范围。

### MusicTransition

- `from_state: StringName`
- `to_state: StringName`
- `event: StringName`
- `mode: COMPLETE_LOOP / NEXT_BAR / IMMEDIATE`
- `overlap_seconds: float`
- `fade_seconds: float`

`overlap_seconds`：目标段提前进入的窗口（两段同时播放的时长）；0 = 在循环边界处切换。
`fade_seconds`：源段淡出 / 目标段淡入的音量包络时长；0 = 硬切。
- `overlap > 0`：目标段提前 `overlap` 秒启动，包络取 `min(fade, overlap)`（`fade > overlap` 会截断并 warning）；`fade = 0` 时两段满音量重叠 `overlap` 秒。
- `overlap = 0` 且 `fade > 0`：源段在边界前 `fade` 秒淡出，目标段在边界处淡入 `fade` 秒，无重叠。
- `overlap = 0` 且 `fade = 0`：边界硬切（A→B 当前配置）。
- `IMMEDIATE` 忽略 overlap/fade，立即硬切。

### MusicFlowConfig

- `initial_state: StringName`
- `states: Dictionary`（key 为 StringName，value 为 MusicSection；运行前校验）
- `get_section(state)`：统一处理 `.tres` 里 key 可能是 String 或 StringName 的差异
- `stop_events: Dictionary`（event -> fade 秒）：触发时停止音乐，例如 `boss_defeated -> 1.0s`
- `transitions: Array[MusicTransition]`
- `layer_events: Array[MusicLayerEvent]`

Boss 示例：

```text
initial_state = "intro"

states:
  intro  -> boss_intro
  battle -> boss_main

transitions:
  battle_start:
    intro -> battle
    mode = COMPLETE_LOOP
    overlap = 0.0
    fade = 0.0

layer_events:
  drums_on  -> layer "drums", 0 dB, fade 0.25
  drums_off -> layer "drums", -80 dB, fade 1.0
```

Boss 流程只调用：

```gdscript
music_flow.trigger("battle_start")
music_flow.trigger("drums_on")
```

## 播放规则

- **手动 sample timeline**：`BgmDirector` 预加载 PCM 到内存，用一个 `AudioStreamGenerator`（mix_rate=44100）输出；自己维护整数采样帧 `_timeline_frame`，不使用 `create_timer` / `get_playback_position` / `get_time_since_last_mix` / `output_latency` 做音频对齐。
- 循环：主 voice 到达 `body_end_frame` 时，在时间轴同一帧启动新 voice（从 `loop_start_frame` 开始），旧 voice 继续混到素材末尾播完尾音；`finished` 不参与边界判断。
- 多层：每个 voice 是一条 layer PCM（voice 对象池预分配 16 个），同一边界帧同时启动 base/drums 等所有层；层音量与 0.25s/1s 淡入淡出由混音器逐采样线性 ramp 实现。
- `NEXT_BAR`：头部以 0 为小节基准；进入循环体后以 `loop_start_seconds` 为小节基准。
- 切段：`IMMEDIATE` 立即重启目标段；A→B 默认 `COMPLETE_LOOP` 在旧段 `body_end` 边界帧启动 B，同时旧 A voice 继续播完尾音（不再折进素材）；`fade_seconds > 0` 在边界前淡出、边界处目标淡入；`overlap_seconds > 0` 在边界前 overlap 帧提前启动目标并交叉淡化。
- `set_layer_volume` 会记住目标音量；当前 Section 没有该层时先缓存，进入含该层的 Section 后自动应用（例如 A 段没有鼓点层，`drums_on` 先记住，进入 B 后生效）。
- 素材为 master 前分层并预留 -6.5 dB headroom（避免 PCM/渲染峰值超过 0 dBFS 或后续编码削峰），`Music` 总线 `AudioEffectHardLimiter`：`pre_gain_db = +6.5` 还原电平，ceiling -1 dB，release 0.1。
- 渲染/素材制作工具与范式见 `docs/bgm_rendering_pipeline.md` 和 `tools/bgm_render/`。

## Boss 流程接入点

`BossSegment` 持有：

- `music_flow_config: MusicFlowConfig`
- `phase_music_events: Dictionary`（phase_id -> event name）

`LevelManager` 负责：

- Boss 生成时启动当前段的音乐 flow：先播 `intro`，随即触发 `battle_start`；由 `COMPLETE_LOOP` 等 A 完整循环（约 3.69 秒）后切 B。新一段开始会清空上一场的 `phase_music_events`；config 为空则停 BGM，避免旧事件残留。
  - `Boss.entrance_finished` 目前只有声明、没有发射，暂不作为触发点；将来加入入场演出再接。
  - `Boss._ready()` 内的首次 `phase_changed` 发生在信号连接之前，收不到；初始音乐行为统一由 `battle_start` 表达。
- `boss.phase_changed`（spawn 之后的阶段）-> 查 `phase_music_events` 并触发对应事件。先触发音乐再处理消息；message id 为空也要触发音乐。
- `boss.died` -> 触发 `boss_defeated`，由配置决定淡出或停。
- 场景退出 / Game Over -> `BgmDirector.stop()`，避免 autoload 让 BGM 跨场景残留。

这样 Boss 流程仍然是“何时触发事件”，音乐段落和切换规则全部在 `MusicFlowConfig` 里。

## 迁移策略

1. `AudioManager` 改名 `SFXManager`，暂时保留旧 BGM 代码作为兼容层。
2. 新增 `BgmDirector`、数据资源和 `Music` 总线，用当前 A/B 素材在测试场景跑通。
3. 接入 `MusicFlowPlayer`，Boss 流程改为事件驱动。
4. 删除 `SFXManager` 里的 BGM 代码、`AudioBgmTrack` 和旧 BGM 测试资源。
5. 更新 `docs/audio_system.md` 或拆成 `docs/sfx_system.md`。

## 非目标

- 不重写 Boss 的 Phase/Pattern 系统。
- 不改变已经确认的编曲和混音。
- 不引入 Wwise/FMOD。
- 不为“未来可能需要的所有音乐形式”提前造通用音序器；当前只实现 Section/Part/Layer 和三种切换模式。
