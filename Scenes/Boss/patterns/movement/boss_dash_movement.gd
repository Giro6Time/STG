class_name BossDashMovement
extends BossMovementPattern

## 蓄力冲刺：先蓄力并实时瞄准玩家，冲刺前 lock_lead 秒锁定目标，然后冲向"锁定点 + 冲过头距离"。

@export var charge_duration: float = 1.0
## 冲刺前多久锁定位置（之后不再跟随玩家）。
@export var lock_lead: float = 0.3
@export var dash_speed: float = 1200.0
## 锁定后冲过目标点的额外距离（惯性冲过头）。
@export var overshoot_distance: float = 56.0
## 目标点距屏幕边缘的余量，避免冲到屏幕外。
@export var screen_margin: float = 40.0

enum DashState { CHARGING, DASHING }

var _state: DashState = DashState.CHARGING
var _elapsed: float = 0.0
var _locked_target: Vector2 = Vector2.ZERO
var _dash_target: Vector2 = Vector2.ZERO
var _telegraph: DashTelegraph2D = null


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)

	_state = DashState.CHARGING
	_elapsed = 0.0
	_locked_target = get_owner_position()
	_telegraph = resolve_telegraph()
	_update_telegraph(get_owner_position(), 0.0, false)


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running:
		return

	var owner_node: Node2D = get_owner_as_node2d()
	if owner_node == null:
		return

	match _state:
		DashState.CHARGING:
			_update_charging(owner_node, runtime_data)
		DashState.DASHING:
			_update_dashing(owner_node, runtime_data)


func stop_pattern() -> void:
	if _telegraph != null:
		_telegraph.hide_aim()
	super.stop_pattern()


# 蓄力：锁定前持续跟随玩家，锁定后提示冻结。
func _update_charging(owner_node: Node2D, runtime_data: FlowPhaseRuntimeData) -> void:
	_elapsed += runtime_data.delta
	var lock_time: float = max(charge_duration - lock_lead, 0.0)
	var locked: bool = _elapsed >= lock_time

	if not locked:
		_locked_target = clamp_to_screen(get_player_position(runtime_data), screen_margin)

	var ratio: float = clampf(_elapsed / max(charge_duration, 0.01), 0.0, 1.0)
	_update_telegraph(owner_node.global_position, ratio, locked)

	if _elapsed >= charge_duration:
		_dash_target = compute_dash_endpoint(owner_node.global_position, _locked_target, overshoot_distance, screen_margin)
		_state = DashState.DASHING
		if _telegraph != null:
			_telegraph.hide_aim()


# 冲刺：直线冲向"锁定点 + 冲过头距离"，到达后完成。
func _update_dashing(owner_node: Node2D, runtime_data: FlowPhaseRuntimeData) -> void:
	owner_node.global_position = owner_node.global_position.move_toward(_dash_target, dash_speed * runtime_data.delta)
	if owner_node.global_position.distance_to(_dash_target) <= 0.5:
		owner_node.global_position = _dash_target
		mark_completed()


func _update_telegraph(origin: Vector2, ratio: float, locked: bool) -> void:
	if _telegraph == null:
		return
	var endpoint: Vector2 = compute_dash_endpoint(origin, _locked_target, overshoot_distance, screen_margin)
	_telegraph.show_aim(origin, endpoint, ratio, locked)
