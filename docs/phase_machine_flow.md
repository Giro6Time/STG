# PhaseMachine 流程体系说明

本文说明当前项目中用于 Boss 阶段、弹幕波次和流程编排的 `FlowPhaseMachine` 体系。它的目标是把“谁在执行流程”和“流程如何编排”拆开，让 Boss、子弹或后续其他发射源都可以复用同一套 Phase / Pattern 机制。

## 核心类

### FlowPhaseMachine

位置：`res://Public/flow/flow_phase_machine.gd`

职责：读取 `FlowPhase` 配置，持有底层 `StateMachine`，每帧生成 `FlowPhaseRuntimeData`，驱动当前阶段更新，并根据 transition key 切换阶段。

关键接口：

```gdscript
func setup(pattern_owner: Node) -> void
func transition_to_phase_id(phase_id: int) -> bool
func get_active_phase_id() -> int
func shutdown() -> void
```

### FlowPhase

位置：`res://Public/flow/flow_phase.gd`

职责：表示一个流程阶段，负责启动、更新、停止本阶段配置的 `FlowPattern`，并根据时间、血量比例、Pattern 完成状态决定是否转场。

关键配置：

```gdscript
@export var phase_id: int
@export var phase_name: String
@export var pattern_paths: Array[NodePath]
@export var auto_transition_after: float
@export var hp_ratio_below: float
@export var transition_keys: Array[String]
@export var transition_target_phase_ids: Array[int]
```

### FlowPattern

位置：`res://Public/flow/flow_pattern.gd`

职责：表示阶段内的一个行为单元，可以是移动、开火、等待、演出请求，也可以扩展成子弹的二次发射。它只保存 `_pattern_owner`，不再保存 Boss。

常用接口：

```gdscript
func start_pattern(pattern_owner: Node) -> void
func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void
func stop_pattern() -> void
func mark_completed() -> void
func get_owner_as_boss() -> Boss
func get_owner_as_node2d() -> Node2D
```

### FlowPhaseRuntimeData

位置：`res://Public/flow/flow_phase_runtime_data.gd`

职责：保存当前帧阶段更新需要的上下文。它永远包含 `pattern_owner`、`delta`、`phase_elapsed`；当 owner 是 Boss 时，额外填充 `hp`、`max_hp`、`hp_ratio`、`player`。

## 数据流

```mermaid
flowchart TD
    Owner[Boss / Bullet / 其他 pattern_owner] -->|setup(owner)| Machine[FlowPhaseMachine]
    Machine -->|enter_state(owner)| Phase[FlowPhase]
    Phase -->|start_pattern(owner)| Pattern[FlowPattern]
    Machine -->|每帧创建| Runtime[FlowPhaseRuntimeData]
    Runtime --> Phase
    Phase -->|update_pattern(runtime)| Pattern
    Phase -->|transition key| Machine
    Machine -->|phase_changed| Owner
```

## Boss 弹幕发射流

```mermaid
flowchart TD
    Boss[Boss] --> Machine[FlowPhaseMachine]
    Machine --> Phase[FlowPhase]
    Phase --> Attack[BossAttackPattern]
    Attack -->|owner is Boss| BossData[子弹场景 / 碰撞初始化]
    Attack -->|group 查找 bullet_layers| Layer[BulletLayer]
    Attack --> Rule[BulletSpawnRule]
    Rule --> Layer
    Layer --> Bullet[BulletBase]
```

## 使用方式

在宿主脚本中：

```gdscript
@onready var phase_machine: FlowPhaseMachine = $FlowPhaseMachine

func _ready() -> void:
    phase_machine.setup(self)
```

在场景中：

1. 给宿主节点添加 `FlowPhaseMachine` 子节点。
2. 创建 `Phases` 容器，里面放多个挂载 `FlowPhase` 的节点。
3. 在 `FlowPhaseMachine.phase_paths` 中配置阶段路径，或使用默认 `../Phases` 自动收集。
4. 在每个 `FlowPhase.pattern_paths` 中配置本阶段要运行的 Pattern。

新增 Pattern 时：

```gdscript
class_name MyPattern
extends FlowPattern

func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
    var owner_node: Node2D = get_owner_as_node2d()
    if owner_node == null:
        return

    # 在这里编写移动、发射或演出逻辑。
```

如果 Pattern 只支持 Boss：

```gdscript
var boss: Boss = get_owner_as_boss()
if boss == null:
    return
```

这种写法比 `has_method()` 更明确，也避免了运行时反射式调用带来的拼写风险。

## BulletLayer 获取

Boss 不再保存 `BulletLayer`。`BulletLayer` 会在 `_ready()` 中加入 `bullet_layers` group。需要发射子弹的 Pattern 使用：

```gdscript
get_tree().get_first_node_in_group("bullet_layers") as BulletLayer
```

这让 Boss、子弹、炮台等不同发射源都可以共用场景里的弹幕层。

## 转阶段 Phase 模式

Boss 的阶段切换演出（清场、归位、背景切换、阶段专属特效）也复用 `FlowPhaseMachine`：在玩法阶段之间插入“过渡 Phase”。

- **为什么这样拆**：过渡 Phase 本身就是一个 `FlowPhase`，复用状态机的进入/退出/退出清理；演出步骤由 Pattern 数据化编排，触发源只影响玩法阶段的配置，不需要为转阶段单独造一套管理器。
- **约定**：
  - 过渡 Phase 设置 `is_transition_phase = true`，`phase_id` 使用 101+ 与玩法阶段 id（1、2、3…）区分（例如 EyeBoss：`Phase1(1) → 101 → Phase2(2) → 102 → … → 104 → Phase5(5)`）。
  - 过渡 Phase 配 `auto_transition_when_patterns_completed = true`，用 `BossActionSequencePattern`（`required_for_phase_completion = true`，`entry_steps` 按顺序放步骤、`loop_steps` 留空）执行过渡步骤，顺序由各过渡 Phase 的 `entry_steps` 决定，常见组合为：清场（`BossClearFieldPattern`）→ 阶段表现事件（按需，`BossExternalEventPattern`）→ 阶段专属特效（按需）→ 归位（`BossRepositionMovement`，即使已在目标点也走满 duration），全部完成后自动进入下一玩法阶段。例如 EyeBoss 的 101/102/103 为“清场 → 表现事件 → 归位”，104 为“清场 → 表现事件（暗红）→ 裂口特效（`BossMawEffectPattern`）→ 归位”（特效先于归位）。
- **职责边界**：`Boss` 根据当前 `FlowPhase.is_transition_phase` 统一切换无敌与接触伤害；Pattern 只负责清场/背景/归位/特效，不直接改 Boss 受击状态。清场实现放在 `Boss.clear_battlefield()`，死亡流程复用同一入口。
- **表现与玩法解耦（外部事件桥）**：背景/音效/BGM 等舞台表现通过 `BossExternalEventPattern` 广播——Pattern 在合适时机发出 `external_event_requested(event_name, payload, pattern)`，`Boss` 在 `_ready` 中收集并转发为本体的 `external_event_requested(event_name, payload)` 信号。`StagePresentation` 表现层监听该信号并消费：`phase_transition_presentation` 的 payload 目前携带 `target_phase` 与 `background_theme`（`ArenaBackground.set_background_theme`），后续音效等表现可在同一分发入口按事件名或 payload 扩展。正式关卡由 `LevelManager` 自动创建并绑定表现层，预览场景在场景中挂 `StagePresentation` 并通过 `boss_path` 直接绑定 Boss。Boss 场景不再直接调用背景节点。
- **触发源可替换**：玩法阶段仍用 `FlowPhase` 现有配置（`hp_ratio_below`、`auto_transition_after`、`auto_transition_when_patterns_completed`）或外部调用 `transition_to_phase_id`；过渡 Phase 自身不读血量、不绑定触发方式。未来换驱动方式只改玩法阶段的转场配置（或外部调用点）。
- **注意事项**：进入过渡 Phase 时 `Boss.phase_changed` 会广播过渡阶段 id（101+），按阶段 id 配置的消息/音乐事件既可以挂过渡 id（过渡开始时触发），也可以挂目标玩法阶段 id（归位结束后触发）。

## 拓展方向

- 子弹作为 owner：子弹命中墙壁、死亡或计时结束后，可以启动自己的 Pattern 发射二次弹幕。
- 新 owner 类型：例如炮台、召唤物、关卡机关，只要在 Pattern 中添加显式类型判断即可。
- 通用攻击 Pattern：当前 `BossAttackPattern` 仍依赖 Boss 的子弹场景和碰撞初始化，后续可抽出更通用的发射上下文。
- 更丰富转场条件：现在支持时间、血量、Pattern 完成状态；后续可加入外部事件、玩家位置、清屏完成等条件。
- 多 BulletLayer 策略：当前使用 `get_first_node_in_group()`，未来如果有多个弹幕层，可以增加 group 名配置或 layer key。

## 当前不足

- `FlowPhaseRuntimeData` 仍认识 Boss，用于兼容血量转场和瞄准玩家；它不是完全纯粹的通用数据容器。
- `BossAttackPattern` 仍是 Boss 专用攻击基类，子弹二次发射建议新增专用 Pattern 或继续抽象发射上下文。
- `FlowPhaseMachine` 当前一次只运行一个阶段，不负责并行阶段、阶段栈或暂停恢复。
- `FlowPhase.pattern_paths` 仍依赖场景 NodePath 配置，重排场景节点时需要同步 Inspector 配置。
