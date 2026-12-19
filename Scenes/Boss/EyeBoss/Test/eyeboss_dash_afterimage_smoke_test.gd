extends Node

# EyeBoss 冲刺残影冒烟测试：DashAfterimageTrail 快照/淡出/回收 + BossFrenzyDashPattern 仅 DASHING 生成。
# 遵循双层防挂死：脚本内帧计数硬超时 + 引擎级 --quit-after。

const EYE_BOSS_SCENE: PackedScene = preload("res://Scenes/Boss/EyeBoss/eye_boss.tscn")
const TEST_TEXTURE: Texture2D = preload("res://Art/EyeBoss/eye_boss_phase1.png")
const HARD_TIMEOUT_FRAMES: int = 1800

var _failures: Array[String] = []
var _check_count: int = 0
var _finished: bool = false
var _frame_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _process(_delta: float) -> void:
	_frame_count += 1
	if _frame_count > HARD_TIMEOUT_FRAMES and not _finished:
		push_error("EyeBoss dash afterimage smoke test hard timeout after %d frames" % HARD_TIMEOUT_FRAMES)
		_finished = true
		get_tree().quit(1)


func _run() -> void:
	await _test_trail_unit()
	await _test_pattern_integration()
	_finish()


func _test_trail_unit() -> void:
	# 父节点带缩放/旋转：验证快照使用全局变换对齐源 Sprite
	var source_host := Node2D.new()
	source_host.position = Vector2(100.0, 50.0)
	source_host.rotation = deg_to_rad(25.0)
	source_host.scale = Vector2(1.5, 1.2)
	add_child(source_host)
	var source := Sprite2D.new()
	source.texture = TEST_TEXTURE
	source.offset = Vector2(0.0, -17.34)
	source.flip_h = true
	source.scale = Vector2(1.2, 0.8)
	source.rotation = deg_to_rad(30.0)
	source.position = Vector2(80.0, 60.0)
	source_host.add_child(source)

	var trail_parent := Node2D.new()
	trail_parent.position = Vector2(30.0, 40.0)
	trail_parent.scale = Vector2(0.8, 0.8)
	add_child(trail_parent)
	var trail := DashAfterimageTrail.new()
	trail.spacing = 40.0
	trail.fade_duration = 0.08
	trail.start_alpha = 0.45
	trail.tint = Color(1.0, 0.5, 0.25, 1.0)
	trail.max_ghosts = 2
	trail_parent.add_child(trail)

	trail.begin_dash()
	trail.update_emission(source, Vector2(0.0, 0.0))
	_check(trail.get_active_ghost_count() == 1, "首次调用应生成 1 张残影")
	var ghost := _first_ghost(trail)
	_check(ghost != null, "残影容器下应存在 Sprite2D 副本")
	if ghost != null:
		_check(ghost.texture == source.texture, "残影应复制源贴图")
		_check(ghost.offset.is_equal_approx(source.offset), "残影应复制源 offset")
		_check(ghost.flip_h == source.flip_h, "残影应复制源 flip_h")
		_check(
			ghost.global_position.is_equal_approx(source.global_position),
			"父节点非单位变换时残影位置仍应对齐源全局位置"
		)
		_check(
			ghost.global_transform.x.is_equal_approx(source.global_transform.x)
			and ghost.global_transform.y.is_equal_approx(source.global_transform.y),
			"父节点非单位变换时残影旋转/缩放仍应对齐源全局变换"
		)
		_check(absf(ghost.modulate.r - 1.0) < 0.01 and absf(ghost.modulate.g - 0.5) < 0.01, "残影应带上 tint 颜色")
		_check(absf(ghost.modulate.b - 0.25) < 0.01 and absf(ghost.modulate.a - 0.45) < 0.01, "残影初始透明度应为 start_alpha")
		_check(ghost.z_index < 0, "残影应绘制在 Boss 之下")

	trail.update_emission(source, Vector2(39.0, 0.0))
	_check(trail.get_active_ghost_count() == 1, "位移不足 spacing 不应生成新残影")
	trail.update_emission(source, Vector2(40.0, 0.0))
	_check(trail.get_active_ghost_count() == 2, "位移达到 spacing 应生成新残影")
	trail.update_emission(source, Vector2(80.0, 0.0))
	_check(trail.get_active_ghost_count() == 2, "残影数量不应超过 max_ghosts")

	await get_tree().create_timer(0.2).timeout
	_check(trail.get_active_ghost_count() == 0, "淡出结束后残影计数应归零")
	_check(_first_ghost(trail) == null, "淡出结束后残影节点应被释放")

	# finish：已有残影时等自然淡出后容器自释放；无残影时立即释放
	var trail2 := DashAfterimageTrail.new()
	trail2.fade_duration = 0.06
	add_child(trail2)
	trail2.begin_dash()
	trail2.update_emission(source, Vector2(0.0, 0.0))
	trail2.finish()
	_check(is_instance_valid(trail2), "finish 时已有残影不应立即释放容器")
	await get_tree().create_timer(0.15).timeout
	_check(not is_instance_valid(trail2), "最后一张残影淡出后容器应自释放")

	var trail3 := DashAfterimageTrail.new()
	add_child(trail3)
	trail3.finish()
	await get_tree().process_frame
	_check(not is_instance_valid(trail3), "无残影时 finish 应立即释放容器")


func _test_pattern_integration() -> void:
	var boss: EyeBoss = EYE_BOSS_SCENE.instantiate() as EyeBoss
	boss.position = Vector2(320.0, 300.0)
	add_child(boss)
	await get_tree().process_frame
	boss.phase_machine.shutdown()
	boss.reveal_maw_form()

	var pattern := BossFrenzyDashPattern.new()
	add_child(pattern)
	pattern.dashes_per_group = 1
	pattern.first_charge_duration = 0.2
	pattern.lock_lead = 0.15
	pattern.gap_after_dash = 0.05
	pattern.rest_duration = 5.0
	pattern.afterimage_enabled = true
	pattern.afterimage_spacing = 40.0
	pattern.afterimage_fade_duration = 5.0
	pattern.afterimage_start_alpha = 0.45
	pattern.afterimage_tint = Color(1.0, 1.0, 1.0, 1.0)
	pattern.afterimage_max_count = 32
	pattern.start_pattern(boss)

	var trail: DashAfterimageTrail = pattern._afterimage_trail
	_check(trail != null, "start_pattern 应在世界层创建 DashAfterimageTrail")
	if trail == null:
		pattern.stop_pattern()
		return
	_check(trail.get_active_ghost_count() == 0, "蓄力期间不应生成残影")

	var elapsed: float = 0.0
	for _index in range(20):
		if pattern._state == BossFrenzyDashPattern.FrenzyState.DASHING:
			break
		pattern.update_pattern(_make_runtime(boss, 0.02, elapsed))
		elapsed += 0.02
	_check(pattern._state == BossFrenzyDashPattern.FrenzyState.DASHING, "驱动蓄力后应进入 DASHING")
	_check(trail.get_active_ghost_count() == 1, "冲刺起始应生成第一张残影（实际 %d）" % trail.get_active_ghost_count())
	var first_ghost := _first_ghost(trail)
	_check(first_ghost != null and first_ghost.texture == boss.phase2_texture, "残影应复制二阶段裂口贴图")
	_check(first_ghost != null and first_ghost.global_position.is_equal_approx(boss.global_position), "首张残影应对齐冲刺起点")
	var count_after_start: int = trail.get_active_ghost_count()

	for _index in range(120):
		if pattern._state != BossFrenzyDashPattern.FrenzyState.DASHING:
			break
		pattern.update_pattern(_make_runtime(boss, 0.02, elapsed))
		elapsed += 0.02
	_check(pattern._state != BossFrenzyDashPattern.FrenzyState.DASHING, "冲刺应离开 DASHING 状态")
	var count_at_dash_end: int = trail.get_active_ghost_count()
	_check(count_at_dash_end > count_after_start, "冲刺移动超过间距后应生成多张残影")

	var saw_returning: bool = false
	for _index in range(120):
		if pattern._state == BossFrenzyDashPattern.FrenzyState.RESTING:
			break
		pattern.update_pattern(_make_runtime(boss, 0.02, elapsed))
		elapsed += 0.02
		if pattern._state == BossFrenzyDashPattern.FrenzyState.RETURNING:
			saw_returning = true
	_check(saw_returning, "冲刺后应经过 RETURNING 回顶阶段")
	_check(pattern._state == BossFrenzyDashPattern.FrenzyState.RESTING, "回顶后应进入 RESTING")
	_check(
		trail.get_active_ghost_count() == count_at_dash_end,
		"非 DASHING 阶段不应新增残影（期望 %d，实际 %d）" % [count_at_dash_end, trail.get_active_ghost_count()]
	)

	pattern.stop_pattern()
	_check(is_instance_valid(trail), "stop_pattern 时已有残影应保留至自然淡出")
	var count_after_stop: int = trail.get_active_ghost_count()
	pattern.update_pattern(_make_runtime(boss, 0.02, elapsed))
	_check(trail.get_active_ghost_count() == count_after_stop, "stop_pattern 后不应继续生成残影")
	trail.queue_free()


func _make_runtime(boss: Boss, delta: float, elapsed: float) -> FlowPhaseRuntimeData:
	var runtime_data := FlowPhaseRuntimeData.new()
	runtime_data.setup(boss, delta, elapsed)
	return runtime_data


func _first_ghost(trail: DashAfterimageTrail) -> Sprite2D:
	for child in trail.get_children():
		if child is Sprite2D and is_instance_valid(child):
			return child as Sprite2D
	return null


func _finish() -> void:
	_finished = true
	if _failures.is_empty():
		print("EyeBoss dash afterimage smoke test passed: %d checks" % _check_count)
		get_tree().quit(0)
		return

	for failure in _failures:
		push_error("EyeBoss dash afterimage smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_check_count += 1
	if not condition:
		_failures.append(message)
