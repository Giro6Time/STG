class_name ThreeStageMotion
extends MultiStageMotion

## 三段式：first -> second -> third。
## 每段独立方向配置；second_speed = 0 可表达停顿。
## third 是终点段：third_duration <= 0 表示持续到寿命/离场，
## third_duration > 0 表示到时间后速度归零。

@export var first_speed: float = 0.0
@export var first_acceleration: float = 0.0
@export var first_duration: float = 0.0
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
@export var second_duration: float = 0.0
@export var second_direction_mode: StageDirection.StageDirectionMode = StageDirection.StageDirectionMode.KEEP:
	set(value):
		second_direction_mode = value
		if Engine.is_editor_hint():
			notify_property_list_changed()
@export var second_rotation_degrees: float = 0.0
@export var second_rotate_from_initial_direction: bool = false
@export var second_fixed_direction: Vector2 = Vector2.DOWN

@export var third_speed: float = 0.0
@export var third_acceleration: float = 0.0
@export var third_duration: float = 0.0
@export var third_direction_mode: StageDirection.StageDirectionMode = StageDirection.StageDirectionMode.KEEP:
	set(value):
		third_direction_mode = value
		if Engine.is_editor_hint():
			notify_property_list_changed()
@export var third_rotation_degrees: float = 0.0
@export var third_rotate_from_initial_direction: bool = false
@export var third_fixed_direction: Vector2 = Vector2.DOWN

var _stage: int = 0
var _stage_elapsed: float = 0.0
var _speed: float = 0.0

func setup(bullet: BulletBase, init_data: Dictionary = {}) -> void:
	super.setup(bullet, init_data)
	_stage = 0
	_stage_elapsed = 0.0
	_stage_entered(bullet, 0)
	_speed = first_speed

func process(bullet: BulletBase, delta: float) -> void:
	_stage_elapsed += delta
	match _stage:
		0:
			_speed = first_speed + first_acceleration * _stage_elapsed
			if first_duration <= 0.0 or _stage_elapsed >= first_duration:
				_advance_stage(bullet, 1)
		1:
			_speed = max(second_speed + second_acceleration * _stage_elapsed, 0.0)
			if second_duration <= 0.0 or _stage_elapsed >= second_duration:
				_advance_stage(bullet, 2)
		2:
			_speed = max(third_speed + third_acceleration * _stage_elapsed, 0.0)
			if third_duration > 0.0 and _stage_elapsed >= third_duration:
				_speed = 0.0
	bullet.global_position += _facing * _speed * delta

func _advance_stage(bullet: BulletBase, stage: int) -> void:
	_stage = stage
	_stage_elapsed = 0.0
	_stage_entered(bullet, stage)
	_speed = _base_speed(stage)

func _base_speed(stage: int) -> float:
	match stage:
		0: return first_speed
		1: return second_speed
		_: return third_speed

func _stage_entered(bullet: BulletBase, stage: int) -> void:
	var mode: StageDirection.StageDirectionMode
	var angle: float
	var fixed: Vector2
	var rotate_from_initial: bool
	match stage:
		0:
			mode = first_direction_mode
			angle = first_rotation_degrees
			fixed = first_fixed_direction
			rotate_from_initial = first_rotate_from_initial_direction
		1:
			mode = second_direction_mode
			angle = second_rotation_degrees
			fixed = second_fixed_direction
			rotate_from_initial = second_rotate_from_initial_direction
		_:
			mode = third_direction_mode
			angle = third_rotation_degrees
			fixed = third_fixed_direction
			rotate_from_initial = third_rotate_from_initial_direction
	var target := Vector2.ZERO
	if mode == StageDirection.StageDirectionMode.AIM_PLAYER:
		target = _snapshot_player_direction(bullet.global_position)
	_resolve_stage_direction(mode, angle, fixed, target, rotate_from_initial)
