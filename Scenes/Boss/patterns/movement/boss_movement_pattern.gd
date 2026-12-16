class_name BossMovementPattern
extends FlowPattern

## Boss 移动 Pattern 基类：统一场地/玩家/冲刺提示的取法，子类只写自己的运动逻辑。

## 冲刺提示节点相对 Boss 的路径（只有需要提示的移动会用到）。
@export var telegraph_path: NodePath = NodePath("DashTelegraph")


# 启动移动 Pattern，并输出移动开始日志。
func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)

	if _is_running:
		DebugState.debug_log("Boss movement start: %s" % get_pattern_label(), "Boss")


# 停止移动 Pattern，并输出移动停止日志。
func stop_pattern() -> void:
	if _is_running:
		DebugState.debug_log("Boss movement stop: %s" % get_pattern_label(), "Boss")

	super.stop_pattern()


func get_owner_position() -> Vector2:
	var owner_node: Node2D = get_owner_as_node2d()
	return owner_node.global_position if owner_node != null else Vector2.ZERO


func get_screen_size() -> Vector2:
	return BossArena.get_screen_size(get_tree())


func pick_random_x(margin_x: float) -> float:
	return BossArena.pick_random_x(get_tree(), margin_x)


func clamp_to_screen(point: Vector2, margin: float) -> Vector2:
	return BossArena.clamp_to_screen(get_tree(), point, margin)


# 玩家位置：优先运行数据，测试场景回退 players group。
func get_player_position(runtime_data: FlowPhaseRuntimeData) -> Vector2:
	var player: Node2D = BossArena.get_player(runtime_data, get_tree())
	if player != null:
		return player.global_position

	var owner_node: Node2D = get_owner_as_node2d()
	return owner_node.global_position + Vector2.DOWN * 120.0 if owner_node != null else Vector2.ZERO


# 解析冲刺提示节点；节点丢失时给出明确警告，避免静默变成"无预警冲刺"。
func resolve_telegraph() -> DashTelegraph2D:
	var owner_node: Node2D = get_owner_as_node2d()
	if owner_node == null:
		return null

	var telegraph: DashTelegraph2D = owner_node.get_node_or_null(telegraph_path) as DashTelegraph2D
	if telegraph == null:
		push_warning("%s: 缺少冲刺提示节点 %s（冲刺将没有预警）" % [get_pattern_label(), telegraph_path])

	return telegraph


# 冲刺终点 = 锁定目标 + 沿冲刺方向再多冲一段（惯性冲过头），并限制在屏幕内。
func compute_dash_endpoint(from: Vector2, locked_target: Vector2, overshoot_distance: float, margin: float) -> Vector2:
	var direction: Vector2 = locked_target - from
	if direction.length() <= 0.001:
		return locked_target

	return clamp_to_screen(locked_target + direction.normalized() * overshoot_distance, margin)
