class_name BossFrenzyDashPattern
extends BossMovementPattern

## 疯狗冲刺：第一下蓄力自机狙，后续每下为固定距离冲刺。
## 后续冲刺的尾段会提前转向下一次的锁定点（平滑、慢-快-慢），
## 冲刺结束时若还没转完，会停在终点继续转，转完才冲下一段。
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
## 锁定后冲过目标点的额外距离（惯性冲过头，仅第一下）。
@export var overshoot_distance: float = 56.0
## 回顶部时的匀速速度。
@export var return_speed: float = 1400.0
@export var top_y: float = 120.0
@export var margin_x: float = 110.0
## 最后一下冲完后到回顶部的停留。
@export var gap_after_dash: float = 0.15
## 一组冲完后的休息时长。
@export var rest_duration: float = 1.5
@export var screen_margin: float = 40.0

## 后续冲刺的固定距离。
@export var followup_dash_distance: float = 480.0
## 后续固定冲刺的最小有效距离；低于该值提前结束本组，避免贴角落原地空转。
@export var min_followup_dash_distance: float = 24.0
## 本次冲刺结束前多少秒开始转向下一次冲刺。
@export var turn_start_before_dash_end: float = 0.25
## 转向持续时长（秒）。
@export var turn_duration: float = 0.45
## 本次冲刺开始后多少秒，把玩家当前位置锁为下一次冲刺的目标。
@export var next_target_lock_delay: float = 0.1
## 蓄力时眼睛追随玩家的平滑速度（越大越快）。
@export var look_turn_rate: float = 12.0

## 冲刺残影参数（仅在 DASHING 冲刺段生成；默认原图半透明，不额外染色）。
@export_group("Dash Afterimage")
@export var afterimage_enabled: bool = true
@export var afterimage_spacing: float = 40.0
@export var afterimage_fade_duration: float = 0.3
@export var afterimage_start_alpha: float = 0.45
@export var afterimage_tint: Color = Color(1.0, 1.0, 1.0, 1.0)
@export var afterimage_max_count: int = 32

enum FrenzyState { CHARGING, DASHING, TURNING, HOLDING, RETURNING, RESTING }

var _state: FrenzyState = FrenzyState.CHARGING
var _elapsed: float = 0.0
var _dash_count: int = 0
var _target: Vector2 = Vector2.ZERO
var _telegraph: DashTelegraph2D = null

var _dash_start: Vector2 = Vector2.ZERO
var _dash_distance: float = 0.0
var _dash_target: Vector2 = Vector2.ZERO

# 内部转向角度用弧度；Boss 对外的 sprite_rotation_degrees 用度，读写时转换。
var _boss: Boss = null
var _initial_sprite_rotation: float = 0.0
var _return_start_position: Vector2 = Vector2.ZERO
var _return_start_rotation: float = 0.0
var _return_distance: float = 0.0

var _next_target_locked: bool = false
var _next_locked_target: Vector2 = Vector2.ZERO
var _next_dash_target: Vector2 = Vector2.ZERO
var _lock_elapsed: float = 0.0

var _turning: bool = false
var _turn_completed: bool = false
var _turn_elapsed: float = 0.0
var _turn_start_rotation: float = 0.0
var _turn_angle_delta: float = 0.0
var _warned_turn_params: bool = false

# 冲刺残影容器（挂在 Boss 的世界父节点，不跟随 Boss 移动）。
var _afterimage_trail: DashAfterimageTrail = null


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)

	_state = FrenzyState.CHARGING
	_elapsed = 0.0
	_dash_count = 0
	_target = get_owner_position()
	_telegraph = resolve_telegraph()
	_boss = get_owner_as_boss()
	_initial_sprite_rotation = deg_to_rad(_boss.sprite_rotation_degrees) if _boss != null else 0.0
	_dash_distance = 0.0
	_reset_next_target()
	_reset_turn()
	_warned_turn_params = false
	_create_afterimage_trail()


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running:
		return

	var owner_node: Node2D = get_owner_as_node2d()
	if owner_node == null:
		return

	match _state:
		FrenzyState.CHARGING:
			_update_charging(owner_node, runtime_data)
		FrenzyState.DASHING:
			_update_dashing(owner_node, runtime_data)
		FrenzyState.TURNING:
			_update_turning(owner_node, runtime_data)
		FrenzyState.HOLDING:
			_update_holding(owner_node, runtime_data)
		FrenzyState.RETURNING:
			_update_returning(owner_node, runtime_data)
		FrenzyState.RESTING:
			_update_resting(runtime_data)


func stop_pattern() -> void:
	if _telegraph != null:
		_telegraph.hide_aim()
	if _boss != null and is_instance_valid(_boss):
		_boss.sprite_rotation_degrees = rad_to_deg(_initial_sprite_rotation)
	_finish_afterimage_trail()
	super.stop_pattern()


# 按导出参数在 Boss 的世界父节点创建残影容器；关闭残影或 Boss 不在场景树时跳过。
func _create_afterimage_trail() -> void:
	_afterimage_trail = null
	if not afterimage_enabled or _boss == null or not is_instance_valid(_boss):
		return

	var world_parent: Node = _boss.get_parent()
	if world_parent == null:
		return

	var trail := DashAfterimageTrail.new()
	trail.name = "DashAfterimageTrail"
	trail.spacing = afterimage_spacing
	trail.fade_duration = afterimage_fade_duration
	trail.start_alpha = afterimage_start_alpha
	trail.tint = afterimage_tint
	trail.max_ghosts = afterimage_max_count
	world_parent.add_child(trail)
	_afterimage_trail = trail


# 停止生成新残影；已生成的残影在容器内自然淡出，最后一张结束后容器自释放。
func _finish_afterimage_trail() -> void:
	if _afterimage_trail != null and is_instance_valid(_afterimage_trail):
		_afterimage_trail.end_dash()
		_afterimage_trail.finish()
	_afterimage_trail = null


func _emit_afterimage(world_position: Vector2) -> void:
	if _afterimage_trail == null or not is_instance_valid(_afterimage_trail):
		return
	if _boss == null or not is_instance_valid(_boss):
		return

	var visual: Sprite2D = _boss.get_sprite() as Sprite2D
	if visual == null:
		return
	_afterimage_trail.update_emission(visual, world_position)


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
		_start_dash(owner_node, true)
		return

	# 蓄力期间盯住玩家，避免冲刺前一直侧着脸。
	_face_position(owner_node, _target, runtime_data.delta)


# 让眼睛平滑朝向目标位置；Phase5 蓄力时用来盯住玩家。
func _face_position(owner_node: Node2D, target: Vector2, delta: float) -> void:
	if _boss == null or not is_instance_valid(_boss):
		return

	var direction: Vector2 = target - owner_node.global_position
	if direction.length() <= 0.5:
		return

	var current_rotation: float = deg_to_rad(_boss.sprite_rotation_degrees)
	var weight: float = 1.0 - exp(-look_turn_rate * delta)
	var next_rotation: float = lerp_angle(current_rotation, direction.angle(), clampf(weight, 0.0, 1.0))
	_boss.sprite_rotation_degrees = rad_to_deg(next_rotation)


# 冲刺开始时立即对准冲刺方向，避免第一段冲刺侧着飞。
func _face_direction(direction: Vector2) -> void:
	if direction.length() <= 0.5 or _boss == null or not is_instance_valid(_boss):
		return
	_boss.sprite_rotation_degrees = rad_to_deg(direction.angle())


# 冲刺：速度随已走距离递减（指数曲线），转向与冲刺并行。
func _update_dashing(owner_node: Node2D, runtime_data: FlowPhaseRuntimeData) -> void:
	_lock_elapsed += runtime_data.delta

	# 冲刺开始后按参数锁定下一次的目标位置。
	if _dash_count < dashes_per_group and not _next_target_locked and _lock_elapsed >= maxf(next_target_lock_delay, 0.0):
		_lock_next_target(runtime_data)

	# 尾段提前开始转向；转向和冲刺同时进行。
	if _dash_count < dashes_per_group and not _turning and not _turn_completed:
		var traveled_for_turn: float = _dash_start.distance_to(owner_node.global_position)
		var progress_for_turn: float = clampf(traveled_for_turn / maxf(_dash_distance, 0.001), 0.0, 1.0)
		if _estimate_remaining_time(progress_for_turn) <= _effective_turn_start_before_end():
			_lock_next_target(runtime_data)
			_begin_turn()

	if _turning:
		_advance_turn(runtime_data.delta)

	if _dash_distance <= 0.5:
		_arrive_at_target(owner_node, runtime_data)
		return

	var traveled: float = _dash_start.distance_to(owner_node.global_position)
	var progress: float = clampf(traveled / _dash_distance, 0.0, 1.0)
	var speed: float = _speed_for_progress(progress)
	owner_node.global_position = owner_node.global_position.move_toward(_dash_target, speed * runtime_data.delta)
	_emit_afterimage(owner_node.global_position)

	if owner_node.global_position.distance_to(_dash_target) <= 0.5:
		_arrive_at_target(owner_node, runtime_data)


# 冲刺已结束：停在终点把剩余的转向转完，再开始下一冲。
func _update_turning(owner_node: Node2D, runtime_data: FlowPhaseRuntimeData) -> void:
	_advance_turn(runtime_data.delta)
	if not _turning:
		_start_dash(owner_node, false)


func _arrive_at_target(owner_node: Node2D, runtime_data: FlowPhaseRuntimeData) -> void:
	owner_node.global_position = _dash_target
	if _afterimage_trail != null and is_instance_valid(_afterimage_trail):
		_afterimage_trail.end_dash()
	_elapsed = 0.0

	if _dash_count >= dashes_per_group:
		_state = FrenzyState.HOLDING
		return

	_lock_next_target(runtime_data)
	# 下一段被屏幕边界压得几乎没有距离时，提前结束本组，避免原地空转。
	if not _has_next_dash():
		_state = FrenzyState.HOLDING
		return

	if not _turning and not _turn_completed:
		_begin_turn()

	if _turning:
		_state = FrenzyState.TURNING
	else:
		_start_dash(owner_node, false)


func _update_holding(owner_node: Node2D, runtime_data: FlowPhaseRuntimeData) -> void:
	_elapsed += runtime_data.delta
	if _elapsed < gap_after_dash:
		return

	_target = Vector2(pick_random_x(margin_x), top_y)
	_return_start_position = owner_node.global_position
	_return_start_rotation = deg_to_rad(_boss.sprite_rotation_degrees) if _boss != null and is_instance_valid(_boss) else 0.0
	_return_distance = _return_start_position.distance_to(_target)
	_elapsed = 0.0
	_state = FrenzyState.RETURNING


# 回冲：匀速飞回顶部，同时把旋转平滑归位。
func _update_returning(owner_node: Node2D, runtime_data: FlowPhaseRuntimeData) -> void:
	owner_node.global_position = owner_node.global_position.move_toward(_target, return_speed * runtime_data.delta)

	if _boss != null and is_instance_valid(_boss) and _return_distance > 0.001:
		var traveled: float = _return_start_position.distance_to(owner_node.global_position)
		var ratio: float = clampf(traveled / _return_distance, 0.0, 1.0)
		_boss.sprite_rotation_degrees = rad_to_deg(lerp_angle(_return_start_rotation, _initial_sprite_rotation, smoothstep(0.0, 1.0, ratio)))

	if owner_node.global_position.distance_to(_target) <= 0.5:
		_finish_return(owner_node)


func _finish_return(owner_node: Node2D) -> void:
	owner_node.global_position = _target
	if _boss != null and is_instance_valid(_boss):
		_boss.sprite_rotation_degrees = rad_to_deg(_initial_sprite_rotation)
	_elapsed = 0.0
	_state = FrenzyState.RESTING


func _update_resting(runtime_data: FlowPhaseRuntimeData) -> void:
	_elapsed += runtime_data.delta
	if _elapsed >= rest_duration:
		_elapsed = 0.0
		_dash_count = 0
		_reset_next_target()
		_reset_turn()
		_state = FrenzyState.CHARGING


# 开始一段冲刺。第一下沿用蓄力锁定点 + 冲过头，后续为固定距离。
func _start_dash(owner_node: Node2D, is_first: bool) -> void:
	_dash_count += 1
	_dash_start = owner_node.global_position

	if is_first:
		_dash_target = compute_dash_endpoint(_dash_start, _target, overshoot_distance, screen_margin)
	elif _next_target_locked:
		_dash_target = _next_dash_target
	else:
		var direction: Vector2 = _get_locked_direction()
		_dash_target = clamp_to_screen(_dash_start + direction * followup_dash_distance, screen_margin)

	_dash_distance = _dash_start.distance_to(_dash_target)
	# 安全兜底：正常流程会在 _arrive_at_target 提前结束，这里避免零长度冲刺。
	if not is_first and _dash_distance < min_followup_dash_distance:
		_state = FrenzyState.HOLDING
		return

	_face_direction(_dash_target - _dash_start)
	_lock_elapsed = 0.0
	_reset_next_target()
	_reset_turn()
	_elapsed = 0.0
	_state = FrenzyState.DASHING

	if _afterimage_trail != null and is_instance_valid(_afterimage_trail):
		_afterimage_trail.begin_dash()
		_emit_afterimage(owner_node.global_position)


# 下一冲的方向：当前位置指向锁定的玩家位置；重合时退回当前朝向。
func _get_locked_direction() -> Vector2:
	if not _next_target_locked:
		if _boss != null and is_instance_valid(_boss):
			return Vector2.RIGHT.rotated(deg_to_rad(_boss.sprite_rotation_degrees))
		return Vector2.DOWN

	var direction: Vector2 = _next_locked_target - _dash_start
	if direction.length() <= 0.5:
		if _boss != null and is_instance_valid(_boss):
			return Vector2.RIGHT.rotated(deg_to_rad(_boss.sprite_rotation_degrees))
		return Vector2.DOWN
	return direction.normalized()


func _lock_next_target(runtime_data: FlowPhaseRuntimeData) -> void:
	if _next_target_locked:
		return
	_next_locked_target = clamp_to_screen(get_player_position(runtime_data), screen_margin)
	_next_dash_target = _compute_followup_endpoint(_dash_target, _next_locked_target)
	_next_target_locked = true


# 从当前冲刺终点朝锁定点计算下一段固定距离的终点，并 clamp 到屏幕内。
func _compute_followup_endpoint(from: Vector2, target: Vector2) -> Vector2:
	var direction: Vector2 = target - from
	if direction.length() <= 0.5:
		return from
	return clamp_to_screen(from + direction.normalized() * followup_dash_distance, screen_margin)


# 下一段冲刺是否还有足够距离；距离太短时提前结束本组。
func _has_next_dash() -> bool:
	if not _next_target_locked:
		return false
	return _next_dash_target.distance_to(_dash_target) >= maxf(min_followup_dash_distance, 0.5)


# 以本次冲刺终点为支点，朝锁定点开始转向。
func _begin_turn() -> void:
	if _boss == null or not is_instance_valid(_boss):
		_turning = false
		_turn_completed = true
		return

	# 没有有效的下一段冲刺时不要转向，让 _arrive_at_target 结束本组。
	if not _has_next_dash():
		_turning = false
		_turn_completed = true
		return

	var direction: Vector2 = _next_dash_target - _dash_target
	if direction.length() <= 0.5:
		_turning = false
		_turn_completed = true
		return

	var target_rotation: float = direction.angle()
	_turn_start_rotation = deg_to_rad(_boss.sprite_rotation_degrees)
	_turn_angle_delta = angle_difference(_turn_start_rotation, target_rotation)
	_turn_elapsed = 0.0
	_turning = true
	_turn_completed = false


# 平滑转向：smoothstep 缓动，先慢后快再慢。
func _advance_turn(delta: float) -> void:
	if not _turning or _boss == null or not is_instance_valid(_boss):
		return

	_turn_elapsed += delta
	var ratio: float = clampf(_turn_elapsed / maxf(turn_duration, 0.001), 0.0, 1.0)
	var eased: float = smoothstep(0.0, 1.0, ratio)
	_boss.sprite_rotation_degrees = rad_to_deg(_turn_start_rotation + _turn_angle_delta * eased)

	if ratio >= 1.0:
		_boss.sprite_rotation_degrees = rad_to_deg(_turn_start_rotation + _turn_angle_delta)
		_turning = false
		_turn_completed = true


# 保证转向结束时冲刺已经结束；参数不合理时压到 turn_duration - 0.02。
func _effective_turn_start_before_end() -> float:
	var requested: float = maxf(turn_start_before_dash_end, 0.0)
	var max_before_end: float = maxf(turn_duration - 0.02, 0.0)
	if requested > max_before_end:
		if not _warned_turn_params:
			_warned_turn_params = true
			push_warning("%s: turn_start_before_dash_end=%.2f 不小于 turn_duration=%.2f，已压到 %.2f 以保证冲刺结束时仍在转向" % [get_pattern_label(), requested, turn_duration, max_before_end])
		return max_before_end
	return requested


# 估算从 progress 冲到终点还需要多少秒（按速度曲线积分）。
func _estimate_remaining_time(progress: float) -> float:
	if _dash_distance <= 0.001:
		return 0.0

	var start_progress: float = clampf(progress, 0.0, 1.0)
	if start_progress >= 1.0:
		return 0.0

	var steps: int = 24
	var step_progress: float = (1.0 - start_progress) / float(steps)
	var remaining: float = 0.0
	for index in range(steps):
		var sample_progress: float = start_progress + (float(index) + 0.5) * step_progress
		var sample_speed: float = maxf(_speed_for_progress(sample_progress), 0.001)
		remaining += (_dash_distance * step_progress) / sample_speed
	return remaining


func _reset_next_target() -> void:
	_next_target_locked = false
	_next_locked_target = Vector2.ZERO
	_next_dash_target = Vector2.ZERO


func _reset_turn() -> void:
	_turning = false
	_turn_completed = false
	_turn_elapsed = 0.0
	_turn_start_rotation = 0.0
	_turn_angle_delta = 0.0


# 速度曲线：progress=0 时最快，progress=1 时最慢。
func _speed_for_progress(progress: float) -> float:
	var remaining: float = pow(1.0 - clampf(progress, 0.0, 1.0), speed_curve_power)
	return dash_speed_end + (dash_speed_start - dash_speed_end) * remaining
