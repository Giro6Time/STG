# 音频系统说明（SFX）

本文档说明当前项目的 **音效（SFX）** 管理方式。BGM 已拆到独立系统，见 [`music_system.md`](music_system.md)。

## 核心入口

`SFXManager` 是 Autoload：

```text
res://Scenes/Audio/sfx_manager.tscn
res://Scenes/Audio/sfx_manager.gd
```

项目启动后可以直接在任意脚本中调用：

```gdscript
SFXManager.play_sfx("player_shoot")
SFXManager.play_sfx_id(AudioIds.Sfx.PLAYER_SHOOT)
SFXManager.play_sfx_at("enemy_hit", global_position)
SFXManager.play_sfx_follow("laser_loop", boss_node)
SFXManager.stop_sfx(loop_player)
```

## 配置方式

音效配置直接在 Godot Inspector 中完成。

1. 打开 `Scenes/Audio/sfx_manager.tscn`。
2. 在根节点 `SFXManager` 上配置：
   - `sfx_events`：音效事件数组。
   - `initial_sfx_pool_size`：普通音效播放器预热数量。
   - `initial_sfx_2d_pool_size`：2D 音效播放器预热数量。
3. `sfx_events` 元素使用 `AudioSfxEvent` 资源。

### AudioSfxEvent

位置：`res://Public/audio/audio_sfx_event.gd`

关键字段：

- `event_name`：事件名，玩法脚本用这个字符串播放音效。
- `event_id`：可选数字 id，默认 `-1` 表示不用。
- `stream`：音效资源。
- `volume_db`：默认音量。
- `pitch_scale`：默认音调。
- `bus`：音频总线，默认 `Master`。
- `loop`：是否循环。循环音效需要调用 `stop_sfx()` 或 `stop_sfx_by_event()` 停止。
- `use_2d_player`：是否默认使用 `AudioStreamPlayer2D`。
- `max_instances`：同一事件最多同时播放数量，`0` 表示不限制。
- `same_event_policy`：同名音效允许叠加，或打断之前的同名音效。
- `once_per_frame`：同一事件每帧最多播放一次，适合高频命中、擦弹等场景。

## 音效调用

普通音效：

```gdscript
SFXManager.play_sfx("player_shoot")
```

enum / 数字 id 音效：

```gdscript
enum Sfx {
	PLAYER_SHOOT = 1,
	ENEMY_HIT = 2
}

SFXManager.play_sfx_id(Sfx.PLAYER_SHOOT)
```

指定位置的 2D 音效：

```gdscript
SFXManager.play_sfx_at("enemy_destroyed", enemy.global_position)
```

跟随场景对象的循环音效：

```gdscript
var loop_player: Node = SFXManager.play_sfx_follow("boss_charge_loop", boss)
SFXManager.stop_sfx(loop_player)
```

临时覆盖音量或音调：

```gdscript
SFXManager.play_sfx("graze", {
	"volume_db": -6.0,
	"pitch_scale": 1.15
})
```

## 音频总线

- 音效默认走 `Master`；`AudioSfxEvent.bus` 可以把单个事件路由到其他总线。
- BGM 使用独立的 `Music` 总线 + `AudioEffectHardLimiter`（由 `BgmDirector` 创建），不影响 SFX。

## BGM

BGM 不再由 `SFXManager` 管理。播放、循环、分层和 Boss 流程见：

- [`music_system.md`](music_system.md)
- 入口：`BgmDirector`（autoload）、`MusicFlowPlayer`、`MusicFlowConfig`

## 测试场景

SFX 冒烟测试：

```text
res://Scenes/Audio/Test/audio_manager_smoke_test.tscn
```

BGM 资源/播放/转场/流程测试：

```text
res://Scenes/Audio/Test/music_resource_smoke_test.tscn
res://Scenes/Audio/Test/bgm_director_smoke_test.tscn
res://Scenes/Audio/Test/music_transition_smoke_test.tscn
res://Scenes/Audio/Test/music_flow_smoke_test.tscn
res://Scenes/Main/Test/boss_music_flow_smoke_test.tscn
```

测试 WAV 位于 `res://Art/Audio/Test/`。需要重新生成时，在项目目录执行：

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\generate_audio_test_data.ps1
```

## 应用正式音频

1. 把正式音效放到项目内，例如 `res://Art/Audio/SFX/`。
2. 在 FileSystem 面板右键目标目录新建 Resource，选择 `AudioSfxEvent`，保存为 `.tres`。
3. 将音频文件拖入资源的 `stream`，并设置事件名、可选数字 id、音量和循环等参数。
4. 打开 `res://Scenes/Audio/sfx_manager.tscn`，把正式 `.tres` 加入根节点的 `sfx_events` 数组。
5. 在玩法脚本中通过 `SFXManager.play_sfx(...)` 或 `play_sfx_id(...)` 调用。
