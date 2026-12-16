class_name BossRepositionMovement
extends BossMovementPattern

## 转阶段归位移动：在固定时长内从当前位置平滑移动到目标点。
## 即使起点就在目标点也会走满 duration，为玩家留出清场后的读招窗口。

@export var target_position: Vector2 = Vector2(316.0, 134.0)
@export var duration: float = 0.8

var _start_position: Vector2 = Vector2.ZERO
var _elapsed: float = 0.0


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)
	_elapsed = 0.0
	_start_position = get_owner_position()

	if not _is_running:
		return

	if duration <= 0.0:
		var owner_node: Node2D = get_owner_as_node2d()
		if owner_node != null:
			owner_node.global_position = target_position
		mark_completed()


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running:
		return

	var owner_node: Node2D = get_owner_as_node2d()
	if owner_node == null:
		mark_completed()
		return

	_elapsed += runtime_data.delta
	var t: float = clampf(_elapsed / duration, 0.0, 1.0)
	var eased: float = smoothstep(0.0, 1.0, t)
	owner_node.global_position = _start_position.lerp(target_position, eased)

	if t >= 1.0:
		owner_node.global_position = target_position
		mark_completed()
