# 音乐系统（BGM）设计

本文说明 STG 的 BGM 播放与 Boss 音乐流程。目标是把“音乐怎么播”和“游戏什么时候让音乐做什么”分开，避免继续把段落、循环和流程判断堆进 SFX 管理器。

## 职责边界

- `SFXManager`：原 `AudioManager`，只负责 SFX、2D 音效、音效池、总线音量。迁移完成后不再管理 BGM。
- `BgmDirector`：通用音乐播放层。只负责播放 Section、原生循环、分层音量、段落切换。不知道 Boss 阶段，也不知道“开战”是什么。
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
AudioStreamPlayer ×2 + AudioStreamSynchronized
      ↓
Music 总线 + limiter
```

## 数据模型

### MusicLayer

一条 stem：

- `layer_id: StringName`
- `stream: AudioStream`
- `volume_db: float`

所有层的长度、循环起点必须一致。

### MusicPart

Section 内部的一个播放单元：

- `layers: Array[MusicLayer]`
- `play_mode: ONCE / LOOP`
- `loop_start_seconds: float`
- `loop_count: int`（0 表示无限）

`loop_start_seconds > 0` 表示头部播放一次后，从该位置循环。Loop Start 最好落在小节边界上；否则 `NEXT_BAR` 会把循环体的小节基准设到 `loop_start_seconds` 并给出 warning。

`ONCE` 时 `stream.loop = false`；`LOOP` 时 `stream.loop = true`、`loop_offset = loop_start_seconds`。本期只实现无限循环，`loop_count > 0` 先警告并忽略。

### MusicSection

- `section_name: StringName`
- `bpm: float`（必须 > 0；默认 0 表示未配置，Section 会被 `BgmDirector` 拒绝）
- `bar_beats: int`（默认 4，必须 > 0）
- `parts: Array[MusicPart]`

当前用法：

- `boss_intro`：一个 `LOOP` Part，`loop_start_seconds = 0`
- `boss_main`：一个 `LOOP` Part，`loop_start_seconds = 18 小节`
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

- 循环交给音频流本身，不用 `AudioStreamPlayer.finished` 重播。
- 多层的循环起点必须一致，使用 `AudioStreamSynchronized` 保证同步；单层 Section 也包装成 `AudioStreamSynchronized`，保证 `set_layer_volume` 对所有 Section 行为一致。
- `NEXT_BAR`：头部以 0 为小节基准；进入循环体后以 `loop_start_seconds` 为小节基准。
- 交叉淡化期间 `_current_section`/`_current_layer_index` 仍指向源段，淡化完成后才交换；`set_layer_volume` 同时作用于源和目标播放器。
- A→B 默认 `COMPLETE_LOOP`：等当前 Section 当前循环完整播完再切，`overlap = 0`。
- 切段时机按“当前播放位置 + `get_time_since_last_mix()` − `get_output_latency()`”算剩余时长，再用计时器等到边界；不靠 `finished`，也不只靠播放位置回跳检测。
- 切段用 token 防竞态：重复触发时旧计时器醒来直接放弃。
- `set_layer_volume` 会记住目标音量；当前 Section 没有该层时先缓存，进入含该层的 Section 后自动应用（例如 A 段没有鼓点层，`drums_on` 先记住，进入 B 后生效）。
- 以后 B→C 可以配置成 `NEXT_BAR` 或 `IMMEDIATE`。
- 混响尾音不靠运行时处理：A 的尾音已经折进 A 开头和 B 开头（tail-to-head），B 文件长度不变。
- 游戏素材为 master 前的分层，Godot 的 `Music` 总线加 `AudioEffectHardLimiter`（ceiling -1 dB）。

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
