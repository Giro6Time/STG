extends Node

# EyeBoss 冲刺残影冒烟测试：单 CanvasItem AfterimageTrail 快照/淡出/回收 +
# Boss AfterimageCapability 接口（begin/emit/end、overrides）+ FrenzyDash 仅 DASHING 驱动。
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
	var trail := AfterimageTrail.new()
	trail.spacing = 40.0
	trail.fade_duration = 0.08
	trail.start_alpha = 0.45
	trail.tint = Color(1.0, 0.5, 0.25, 1.0)
	trail.max_ghosts = 2
	trail_parent.add_child(trail)
	await get_tree().process_frame
	_check(trail.z_index < 0, "残影容器应绘制在 Boss 之下")
	_check(trail.get_child_count() == 0, "单 CanvasItem 残影不应创建子 Sprite 节点")

	trail.begin_emission()
	trail.emit_if_moved(source)
	_check(trail.get_active_ghost_count() == 1, "首次调用应生成 1 张残影")
	_check(trail.get_child_count() == 0, "生成残影后仍不应创建子节点")
	var snapshot: Dictionary = trail._snapshots[0]
	_check(snapshot.get("texture") == source.texture, "快照应记录源贴图")
	var snapshot_xform: Transform2D = snapshot.get("global_transform") as Transform2D
	_check(
		snapshot_xform.origin.is_equal_approx(source.global_position),
		"父节点非单位变换时快照位置仍应对齐源全局位置"
	)
	_check(
		snapshot_xform.x.is_equal_approx(source.global_transform.x)
		and snapshot_xform.y.is_equal_approx(source.global_transform.y),
		"父节点非单位变换时快照旋转/缩放仍应对齐源全局变换"
	)
	var snapshot_src: Rect2 = snapshot.get("src_rect") as Rect2
	_check(snapshot_src.size.x < 0.0, "快照应保留 flip_h 的镜像采样")
	_check(
		absf(trail.tint.r - 1.0) < 0.01 and absf(trail.tint.g - 0.5) < 0.01
		and absf(trail.tint.b - 0.25) < 0.01 and absf(trail.start_alpha - 0.45) < 0.01,
		"残影应保留配置的 tint 与初始透明度"
	)

	source.global_position += Vector2(39.0, 0.0)
	trail.emit_if_moved(source)
	_check(trail.get_active_ghost_count() == 1, "位移不足 spacing 不应生成新残影")
	source.global_position += Vector2(1.0, 0.0)
	trail.emit_if_moved(source)
	_check(trail.get_active_ghost_count() == 2, "位移达到 spacing 应生成新残影")
	source.global_position += Vector2(40.0, 0.0)
	trail.emit_if_moved(source)
	_check(trail.get_active_ghost_count() == 2, "残影数量不应超过 max_ghosts")

	await get_tree().create_timer(0.2).timeout
	_check(trail.get_active_ghost_count() == 0, "淡出结束后残影计数应归零")
	_check(trail.get_child_count() == 0, "淡出结束后也不应有子节点残留")

	# finish：已有残影时等自然淡出后容器自释放；无残影时立即释放
	var trail2 := AfterimageTrail.new()
	trail2.fade_duration = 0.06
	add_child(trail2)
	trail2.begin_emission()
	trail2.emit_if_moved(source)
	trail2.finish()
	_check(is_instance_valid(trail2), "finish 时已有残影不应立即释放容器")
	await get_tree().create_timer(0.18).timeout
	_check(not is_instance_valid(trail2), "最后一张残影淡出后容器应自释放")

	var trail3 := AfterimageTrail.new()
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

	var capability: AfterimageCapability = boss.get_afterimage_capability()
	_check(capability != null, "Boss 应持有 AfterimageCapability 能力组件")
	if capability == null:
		return
	_check(capability == boss.get_node_or_null("AfterimageCapability"), "EyeBoss 场景应挂载可配置的 AfterimageCapability 节点")

	# Boss 接口 + overrides：参数由能力组件接收并透传给 Trail，而不是写在 Pattern 上
	boss.begin_afterimage({"spacing": 20.0, "start_alpha": 0.3, "fade_duration": 0.05})
	boss.emit_afterimage()
	var api_trail := _latest_trail()
	_check(api_trail != null, "begin/emit 后应在世界层创建 AfterimageTrail")
	if api_trail != null:
		_check(is_equal_approx(api_trail.spacing, 20.0), "begin_afterimage overrides 应覆盖间距")
		_check(is_equal_approx(api_trail.start_alpha, 0.3), "begin_afterimage overrides 应覆盖初始透明度")
		_check(api_trail.get_active_ghost_count() == 1, "emit_afterimage 应生成快照")
	boss.end_afterimage()
	await get_tree().create_timer(0.18).timeout
	_check(_latest_trail() == null, "end_afterimage 后已有残影淡出并释放 Trail")

	# Pattern 只通过 Boss 接口驱动残影（参数默认来自 Boss 能力组件）
	capability.spacing = 40.0
	capability.fade_duration = 5.0
	capability.start_alpha = 0.45
	capability.max_ghosts = 32

	var pattern := BossFrenzyDashPattern.new()
	add_child(pattern)
	pattern.dashes_per_group = 1
	pattern.first_charge_duration = 0.2
	pattern.lock_lead = 0.15
	pattern.gap_after_dash = 0.05
	pattern.rest_duration = 5.0
	pattern.start_pattern(boss)
	_check(_latest_trail() == null, "蓄力期间不应创建残影 Trail")

	var elapsed: float = 0.0
	for _index in range(20):
		if pattern._state == BossFrenzyDashPattern.FrenzyState.DASHING:
			break
		pattern.update_pattern(_make_runtime(boss, 0.02, elapsed))
		elapsed += 0.02
	_check(pattern._state == BossFrenzyDashPattern.FrenzyState.DASHING, "驱动蓄力后应进入 DASHING")
	var trail := _latest_trail()
	_check(trail != null, "进入 DASHING 应通过 Boss 接口创建残影 Trail")
	if trail == null:
		pattern.stop_pattern()
		return
	_check(trail.get_active_ghost_count() == 1, "冲刺起始应生成第一张残影（实际 %d）" % trail.get_active_ghost_count())
	_check(trail.get_child_count() == 0, "Pattern 驱动的残影同样不创建子 Sprite 节点")
	var first_snapshot: Dictionary = trail._snapshots[0]
	_check(first_snapshot.get("texture") == boss.phase2_texture, "残影应复制二阶段裂口贴图")
	var first_xform: Transform2D = first_snapshot.get("global_transform") as Transform2D
	var visual: Sprite2D = boss.get_sprite() as Sprite2D
	_check(
		first_xform.origin.is_equal_approx(visual.global_position),
		"首张残影应对齐冲刺起点"
	)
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


func _latest_trail() -> AfterimageTrail:
	var latest: AfterimageTrail = null
	for child in get_children():
		if child is AfterimageTrail and is_instance_valid(child):
			latest = child as AfterimageTrail
	return latest


func _make_runtime(boss: Boss, delta: float, elapsed: float) -> FlowPhaseRuntimeData:
	var runtime_data := FlowPhaseRuntimeData.new()
	runtime_data.setup(boss, delta, elapsed)
	return runtime_data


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
