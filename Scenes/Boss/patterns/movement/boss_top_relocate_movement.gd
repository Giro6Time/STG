class_name BossTopRelocateMovement
extends BossMovementPattern

## 入场归位：移动到屏幕顶部的随机水平位置（阶段开始时先找位置再开始循环）。

@export var top_y: float = 120.0
@export var margin_x: float = 110.0
@export var move_speed: float = 420.0

var _target: Vector2 = Vector2.ZERO
var _moving: bool = false


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)
	_moving = false

	if not _is_running:
		return

	var owner_node: Node2D = get_owner_as_node2d()
	if owner_node == null:
		return

	_target = Vector2(pick_random_x(margin_x), top_y)
	_moving = true


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running or not _moving:
		return

	var owner_node: Node2D = get_owner_as_node2d()
	if owner_node == null:
		return

	owner_node.global_position = owner_node.global_position.move_toward(_target, move_speed * runtime_data.delta)
	if owner_node.global_position.distance_to(_target) <= 0.5:
		owner_node.global_position = _target
		_moving = false
		mark_completed()
