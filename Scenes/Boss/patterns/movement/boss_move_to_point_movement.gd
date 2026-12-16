class_name BossMoveToPointMovement
extends BossMovementPattern

## 移动到固定点：用于阶段开场走到指定位置。

@export var target_position: Vector2 = Vector2(180, 150)
@export var move_speed: float = 320.0

var _target: Vector2 = Vector2.ZERO


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)
	_target = target_position


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running:
		return

	var owner_node: Node2D = get_owner_as_node2d()
	if owner_node == null:
		return

	owner_node.global_position = owner_node.global_position.move_toward(_target, move_speed * runtime_data.delta)
	if owner_node.global_position.distance_to(_target) <= 0.5:
		owner_node.global_position = _target
		mark_completed()
