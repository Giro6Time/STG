class_name BossFrenzyDashPattern
extends BossMovementPattern

## 疯狗冲刺：连续自机狙冲刺，每 dashes_per_group 次为一组。
## 只有每组第一下会显示瞄准提示（蓄力 + 锁定），其余几下无提示直接冲。
## 冲刺/回冲使用速度曲线：起步最快，越接近终点越慢（带惯性）；回程匀速。

@export var dashes_per_group: int = 5
## 每组第一下的蓄力时长。
@export var first_charge_duration: float = 0.7
## 冲刺前多久锁定目标（仅第一下）。
@export var lock_lead: float = 0.3
## 冲刺起始速度（最快）。
@export var dash_speed_start: float = 2400.0
## 冲刺到达时的速度（"萎了"之后的速度）。
@export var dash_speed_end: float = 400.0
## 速度曲线次数：2 = 抛物线式衰减，越大前段掉得越狠。
@export var speed_curve_power: float = 2.0
## 锁定后冲过目标点的额外距离（惯性冲过头）。
@export var overshoot_distance: float = 56.0
## 回顶部时的匀速速度。
@export var return_speed: float = 1400.0
@export var top_y: float = 120.0
@export var margin_x: float = 110.0
## 回到顶部后到下一冲的间隔。
@export var gap_before_dash: float = 0.12
## 冲到玩家位置后的停留。
@export var gap_after_dash: float = 0.15
## 一组冲完后的休息时长。
@export var rest_duration: float = 1.5
@export var screen_margin: float = 40.0

enum FrenzyState { CHARGING, PREPARING, DASHING, HOLDING, RETURNING, RESTING }

var _state: FrenzyState = FrenzyState.CHARGING
var _elapsed: float = 0.0
var _dash_count: int = 0
var _target: Vector2 = Vector2.ZERO
var _telegraph: DashTelegraph2D = null

var _dash_start: Vector2 = Vector2.ZERO
var _dash_distance: float = 0.0
var _dash_target: Vector2 = Vector2.ZERO


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)

	_state = FrenzyState.CHARGING
	_elapsed = 0.0
	_dash_count = 0
	_target = get_owner_position()
	_telegraph = resolve_telegraph()


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running:
		return

	var owner_node: Node2D = get_owner_as_node2d()
	if owner_node == null:
		return

	match _state:
		FrenzyState.CHARGING:
			_update_charging(owner_node, runtime_data)
		FrenzyState.PREPARING:
			_update_preparing(owner_node, runtime_data)
		FrenzyState.DASHING:
			_update_dashing(owner_node, runtime_data)
		FrenzyState.HOLDING:
			_update_holding(owner_node, runtime_data)
		FrenzyState.RETURNING:
			_update_returning(owner_node, runtime_data)
		FrenzyState.RESTING:
			_update_resting(runtime_data)


func stop_pattern() -> void:
	if _telegraph != null:
		_telegraph.hide_aim()
	super.stop_pattern()


# 每组第一下：蓄力 + 实时瞄准 + 最后 0.3 秒锁定。
func _update_charging(owner_node: Node2D, runtime_data: FlowPhaseRuntimeData) -> void:
	_elapsed += runtime_data.delta
	var lock_time: float = max(first_charge_duration - lock_lead, 0.0)
	var locked: bool = _elapsed >= lock_time

	if not locked:
		_target = clamp_to_screen(get_player_position(runtime_data), screen_margin)

	if _telegraph != null:
		var ratio: float = clampf(_elapsed / max(first_charge_duration, 0.01), 0.0, 1.0)
		var endpoint: Vector2 = compute_dash_endpoint(owner_node.global_position, _target, overshoot_distance, screen_margin)
		_telegraph.show_aim(owner_node.global_position, endpoint, ratio, locked)

	if _elapsed >= first_charge_duration:
		if _telegraph != null:
			_telegraph.hide_aim()
		_begin_dash(owner_node)


# 后续几下：短暂停顿后直接锁定玩家当前位置。
func _update_preparing(owner_node: Node2D, runtime_data: FlowPhaseRuntimeData) -> void:
	_elapsed += runtime_data.delta
	if _elapsed >= gap_before_dash:
		_target = clamp_to_screen(get_player_position(runtime_data), screen_margin)
		_begin_dash(owner_node)


func _begin_dash(owner_node: Node2D) -> void:
	_dash_start = owner_node.global_position
	_dash_target = compute_dash_endpoint(_dash_start, _target, overshoot_distance, screen_margin)
	_dash_distance = _dash_start.distance_to(_dash_target)
	_elapsed = 0.0
	_state = FrenzyState.DASHING


# 冲刺：速度随已走距离递减（指数曲线），起步最快、末段变慢。
func _update_dashing(owner_node: Node2D, runtime_data: FlowPhaseRuntimeData) -> void:
	if _dash_distance <= 0.5:
		_arrive_at_target(owner_node)
		return

	var traveled: float = _dash_start.distance_to(owner_node.global_position)
	var progress: float = clampf(traveled / _dash_distance, 0.0, 1.0)
	var speed: float = _speed_for_progress(progress)
	owner_node.global_position = owner_node.global_position.move_toward(_dash_target, speed * runtime_data.delta)

	if owner_node.global_position.distance_to(_dash_target) <= 0.5:
		_arrive_at_target(owner_node)


func _arrive_at_target(owner_node: Node2D) -> void:
	owner_node.global_position = _dash_target
	_elapsed = 0.0
	_state = FrenzyState.HOLDING


func _update_holding(owner_node: Node2D, runtime_data: FlowPhaseRuntimeData) -> void:
	_elapsed += runtime_data.delta
	if _elapsed < gap_after_dash:
		return

	_dash_count += 1

	# 一组内的后续冲刺直接从当前位置再冲，不回顶部。
	# 只有一组冲完后才飞回顶部并进入休息。
	if _dash_count >= dashes_per_group:
		_target = Vector2(pick_random_x(margin_x), top_y)
		_state = FrenzyState.RETURNING
	else:
		_elapsed = 0.0
		_state = FrenzyState.PREPARING


# 回冲：匀速飞回顶部。
func _update_returning(owner_node: Node2D, runtime_data: FlowPhaseRuntimeData) -> void:
	owner_node.global_position = owner_node.global_position.move_toward(_target, return_speed * runtime_data.delta)

	if owner_node.global_position.distance_to(_target) <= 0.5:
		_finish_return(owner_node)


func _finish_return(owner_node: Node2D) -> void:
	owner_node.global_position = _target
	_elapsed = 0.0
	_state = FrenzyState.RESTING


func _update_resting(runtime_data: FlowPhaseRuntimeData) -> void:
	_elapsed += runtime_data.delta
	if _elapsed >= rest_duration:
		_elapsed = 0.0
		_dash_count = 0
		_state = FrenzyState.CHARGING


# 速度曲线：progress=0 时最快，progress=1 时最慢。
func _speed_for_progress(progress: float) -> float:
	var remaining: float = pow(1.0 - clampf(progress, 0.0, 1.0), speed_curve_power)
	return dash_speed_end + (dash_speed_start - dash_speed_end) * remaining
