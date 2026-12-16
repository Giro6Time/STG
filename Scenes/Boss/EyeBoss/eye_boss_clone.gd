class_name EyeBossClone
extends Enemy

## EyeBoss 的分身/仆从：复用 Enemy 的血量/受击/死亡/接触伤害，本类只负责运动。
## 三种出生方式：
## - start_launch：被"发射"到屏幕对称点，停顿后追踪；
## - start_with_initial_velocity：带初速度出生后立即追踪（2SC 抛出的分身）；
## - start_straight：直线飞行不追踪（3SC 顶部刷出的脆皮分身）。

## 被发射到目标位置的耗时。
@export var launch_duration: float = 0.45
## 到位后停顿多久才开始追踪。
@export var launch_hold_duration: float = 1.0
## 追踪最大速度（像素/秒）。
@export var chase_speed: float = 300.0
## 追踪加速度：越大转向越急；越小越容易冲过头再慢慢绕回来。
@export var chase_acceleration: float = 700.0

enum MotionState { LAUNCHING, HOLDING, CHASING, STRAIGHT }

var velocity: Vector2 = Vector2.ZERO

var _state: MotionState = MotionState.CHASING
var _launch_from: Vector2 = Vector2.ZERO
var _launch_to: Vector2 = Vector2.ZERO
var _launch_elapsed: float = 0.0
var _hold_elapsed: float = 0.0


func _ready() -> void:
	# 分身不参与 Enemy 的自动向下射击。
	auto_shoot = false
	super._ready()


# 由召唤方调用：从当前位置发射到目标点，然后停顿再开始追踪。
func start_launch(target_position: Vector2) -> void:
	_state = MotionState.LAUNCHING
	_launch_from = global_position
	_launch_to = target_position
	_launch_elapsed = 0.0
	_hold_elapsed = 0.0
	velocity = Vector2.ZERO


# 带初速度出生：立即进入追踪，但保留这个初速度（用于从 Boss 表面被"抛出"）。
func start_with_initial_velocity(initial_velocity: Vector2) -> void:
	velocity = initial_velocity
	_state = MotionState.CHASING


# 直线飞行：保持固定速度沿一条直线飞（不追踪），用于顶部刷出的脆皮分身。
func start_straight(straight_velocity: Vector2) -> void:
	velocity = straight_velocity
	_state = MotionState.STRAIGHT


func _physics_process(delta: float) -> void:
	if _dead:
		return

	match _state:
		MotionState.LAUNCHING:
			_update_launching(delta)
		MotionState.HOLDING:
			_update_holding(delta)
		MotionState.CHASING:
			_update_chasing(delta)
		MotionState.STRAIGHT:
			global_position += velocity * delta

	if _is_out_of_bounds():
		queue_free()


func _is_out_of_bounds() -> bool:
	var screen_width: float = 640.0
	var screen_height: float = 720.0
	var tree: SceneTree = get_tree()
	if tree != null and tree.root != null:
		var size: Vector2 = tree.root.get_visible_rect().size
		screen_width = size.x
		screen_height = size.y

	return (
		global_position.x < -100.0
		or global_position.x > screen_width + 100.0
		or global_position.y > screen_height + 100.0
		or global_position.y < -150.0
	)


# 发射阶段：缓出插值，起步快、到位前减速。
func _update_launching(delta: float) -> void:
	_launch_elapsed += delta
	var progress: float = clampf(_launch_elapsed / max(launch_duration, 0.01), 0.0, 1.0)
	var eased: float = 1.0 - pow(1.0 - progress, 2.0)
	global_position = _launch_from.lerp(_launch_to, eased)

	if progress >= 1.0:
		global_position = _launch_to
		_state = MotionState.HOLDING
		_hold_elapsed = 0.0


# 到位后原地停顿。
func _update_holding(delta: float) -> void:
	_hold_elapsed += delta
	if _hold_elapsed >= launch_hold_duration:
		_state = MotionState.CHASING


# 追踪阶段：速度向量向"朝玩家"的目标速度逼近，转向时自然先减速再加速。
func _update_chasing(delta: float) -> void:
	var player: Node2D = get_tree().get_first_node_in_group(BulletSpawnRule.PLAYER_GROUP) as Node2D
	if player != null:
		var to_player: Vector2 = player.global_position - global_position
		var desired_velocity: Vector2 = Vector2.ZERO
		if to_player.length() > 1.0:
			desired_velocity = to_player.normalized() * chase_speed
		velocity = velocity.move_toward(desired_velocity, chase_acceleration * delta)

	global_position += velocity * delta
