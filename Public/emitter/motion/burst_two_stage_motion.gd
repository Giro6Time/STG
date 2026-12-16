class_name BurstTwoStageMotion
extends MultiStageMotion

## 两段式：第一段 burst，第二段 cruise。
## 两段各自拥有方向配置；方向的参考基准由每段的 rotate_from_initial_direction 决定。
## second_speed = 0 且 second_acceleration = 0 表示第一段结束后永久停止。

@export var first_speed: float = 0.0
@export var first_acceleration: float = 0.0
@export var first_duration: float = 0.2
@export var first_direction_mode: StageDirection.StageDirectionMode = StageDirection.StageDirectionMode.KEEP:
	set(value):
		first_direction_mode = value
		if Engine.is_editor_hint():
			notify_property_list_changed()
@export var first_rotation_degrees: float = 0.0
@export var first_rotate_from_initial_direction: bool = false
@export var first_fixed_direction: Vector2 = Vector2.DOWN

@export var second_speed: float = 0.0
@export var second_acceleration: float = 0.0
@export var second_direction_mode: StageDirection.StageDirectionMode = StageDirection.StageDirectionMode.KEEP:
	set(value):
		second_direction_mode = value
		if Engine.is_editor_hint():
			notify_property_list_changed()
@export var second_rotation_degrees: float = 0.0
@export var second_rotate_from_initial_direction: bool = false
@export var second_fixed_direction: Vector2 = Vector2.DOWN

var _in_first: bool = true
var _first_elapsed: float = 0.0
var _second_elapsed: float = 0.0
var _speed: float = 0.0

func setup(bullet: BulletBase, init_data: Dictionary = {}) -> void:
	super.setup(bullet, init_data)
	_in_first = true
	_first_elapsed = 0.0
	_second_elapsed = 0.0
	_speed = first_speed
	_enter_first_stage(bullet)

func process(bullet: BulletBase, delta: float) -> void:
	# 按阶段边界拆分本帧位移：跨过 first_duration 的那一帧，前半段用第一段速度，
	# 后半段立即切到第二段速度，保证两段时长与速度都严格生效。
	var remaining: float = delta
	if _in_first:
		var time_to_end: float = maxf(first_duration - _first_elapsed, 0.0)
		var first_time: float = minf(remaining, time_to_end)
		_first_elapsed += first_time
		_speed = first_speed + first_acceleration * _first_elapsed
		bullet.global_position += _facing * _speed * first_time
		remaining -= first_time
		if _first_elapsed >= first_duration:
			_in_first = false
			_second_elapsed = 0.0
			_enter_second_stage(bullet)
	if not _in_first:
		_second_elapsed += remaining
		# second_speed = 0 且 second_acceleration = 0 时速度恒为 0，即第一段结束后永久停止。
		_speed = maxf(second_speed + second_acceleration * _second_elapsed, 0.0)
		bullet.global_position += _facing * _speed * remaining

## 进入第一段：解析该段方向；AIM_PLAYER 在进入时取一次玩家快照。
func _enter_first_stage(bullet: BulletBase) -> void:
	var target: Vector2 = Vector2.ZERO
	if first_direction_mode == StageDirection.StageDirectionMode.AIM_PLAYER:
		target = _snapshot_player_direction(bullet.global_position)
	_resolve_stage_direction(
		first_direction_mode,
		first_rotation_degrees,
		first_fixed_direction,
		target,
		first_rotate_from_initial_direction
	)

## 进入第二段：解析该段方向；AIM_PLAYER 在进入时取一次玩家快照。
func _enter_second_stage(bullet: BulletBase) -> void:
	var target: Vector2 = Vector2.ZERO
	if second_direction_mode == StageDirection.StageDirectionMode.AIM_PLAYER:
		target = _snapshot_player_direction(bullet.global_position)
	_resolve_stage_direction(
		second_direction_mode,
		second_rotation_degrees,
		second_fixed_direction,
		target,
		second_rotate_from_initial_direction
	)
