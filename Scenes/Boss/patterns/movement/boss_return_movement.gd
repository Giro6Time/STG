class_name BossReturnMovement
extends BossMovementPattern

## 回冲归位：在冲刺终点停留一小会，再匀速冲回屏幕顶部（每次随机水平位置）。

@export var hold_duration: float = 0.2
@export var return_speed: float = 1200.0
@export var top_y: float = 120.0
@export var margin_x: float = 110.0

enum ReturnState { HOLDING, RETURNING }

var _state: ReturnState = ReturnState.HOLDING
var _elapsed: float = 0.0
var _target: Vector2 = Vector2.ZERO


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)

	_state = ReturnState.HOLDING
	_elapsed = 0.0
	_target = get_owner_position()


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running:
		return

	var owner_node: Node2D = get_owner_as_node2d()
	if owner_node == null:
		return

	match _state:
		ReturnState.HOLDING:
			_elapsed += runtime_data.delta
			if _elapsed >= hold_duration:
				_state = ReturnState.RETURNING
				_target = Vector2(pick_random_x(margin_x), top_y)
		ReturnState.RETURNING:
			owner_node.global_position = owner_node.global_position.move_toward(_target, return_speed * runtime_data.delta)
			if owner_node.global_position.distance_to(_target) <= 0.5:
				owner_node.global_position = _target
				mark_completed()
