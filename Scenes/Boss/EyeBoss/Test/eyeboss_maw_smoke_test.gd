extends Node

# EyeBoss 裂口形态冒烟测试：验证 2SC 尾裂口特效 Pattern 的旋转、揭示时机与中断还原。
# 遵循双层防挂死：脚本内帧计数硬超时 + 引擎级 --quit-after。

const EYE_BOSS_SCENE: PackedScene = preload("res://Scenes/Boss/EyeBoss/eye_boss.tscn")
const BULLET_LAYER_SCENE: PackedScene = preload("res://Scenes/BulletLayer/bullet_layer.tscn")
const HARD_TIMEOUT_FRAMES: int = 1200

var _failures: Array[String] = []
var _check_count: int = 0
var _finished: bool = false
var _frame_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _process(_delta: float) -> void:
	_frame_count += 1
	if _frame_count > HARD_TIMEOUT_FRAMES and not _finished:
		push_error("EyeBoss maw smoke test hard timeout after %d frames" % HARD_TIMEOUT_FRAMES)
		_finished = true
		get_tree().quit(1)


func _run() -> void:
	var layer: BulletLayer = BULLET_LAYER_SCENE.instantiate() as BulletLayer
	add_child(layer)
	var boss: EyeBoss = EYE_BOSS_SCENE.instantiate() as EyeBoss
	add_child(boss)
	await get_tree().process_frame

	var sprite := boss.get_sprite() as Sprite2D
	var initial_rotation: float = boss.sprite_rotation_degrees
	_check(not boss.is_maw_form(), "初始不是裂口形态")
	_check(sprite.texture == boss.phase1_texture, "初始贴图为 phase1_texture")

	var pattern := BossMawEffectPattern.new()
	add_child(pattern)
	pattern.spin_duration = 0.05
	pattern.spin_speed_degrees = 1080.0
	pattern.reveal_hold_duration = 0.03
	pattern.start_pattern(boss)

	var d1 := FlowPhaseRuntimeData.new()
	d1.setup(boss, 0.02, 0.02)
	pattern.update_pattern(d1)
	pattern.update_pattern(d1)
	_check(not boss.is_maw_form(), "旋转结束前不应切换裂口形态")

	var d2 := FlowPhaseRuntimeData.new()
	d2.setup(boss, 0.02, 0.06)
	pattern.update_pattern(d2)
	_check(boss.is_maw_form(), "旋转结束后应切换为裂口形态")
	_check(sprite.texture == boss.phase2_texture, "裂口形态贴图应为 phase2_texture")
	_check(
		is_equal_approx(boss.sprite_rotation_degrees, initial_rotation),
		"揭示裂口时应回到初始朝向，实际 %f（期望 %f）" % [boss.sprite_rotation_degrees, initial_rotation]
	)
	_check(not pattern.is_completed(), "reveal_hold 未结束前 Pattern 不应完成")

	var d3 := FlowPhaseRuntimeData.new()
	d3.setup(boss, 0.03, 0.09)
	pattern.update_pattern(d3)
	_check(pattern.is_completed(), "reveal_hold 结束后 Pattern 应完成")
	_check(
		is_equal_approx(boss.sprite_rotation_degrees, initial_rotation),
		"裂口揭示完成后应保持初始朝向"
	)

	# 中断恢复：未揭示前 stop_pattern 还原旋转角
	boss.sprite_rotation_degrees = 0.0
	var cancel_pattern := BossMawEffectPattern.new()
	add_child(cancel_pattern)
	cancel_pattern.spin_duration = 0.2
	cancel_pattern.start_pattern(boss)
	var d4 := FlowPhaseRuntimeData.new()
	d4.setup(boss, 0.05, 0.05)
	cancel_pattern.update_pattern(d4)
	_check(not is_zero_approx(boss.sprite_rotation_degrees), "旋转中角度应变化")
	cancel_pattern.stop_pattern()
	_check(is_zero_approx(boss.sprite_rotation_degrees), "停止后应还原初始旋转")

	# 提前释放 Boss + 非单位父节点变换：
	# 1) 瞳孔甩飞动画应使用全局坐标（父节点有缩放/旋转时仍按世界方向飞出）；
	# 2) 脱离 Boss 的持续血块粒子也应被定时清理，不能无限发射残留。
	var host := Node2D.new()
	host.position = Vector2(100.0, 50.0)
	host.scale = Vector2(2.0, 2.0)
	add_child(host)
	var boss2: EyeBoss = EYE_BOSS_SCENE.instantiate() as EyeBoss
	boss2.position = Vector2(120.0, 90.0)
	host.add_child(boss2)
	await get_tree().process_frame
	boss2.reveal_maw_form()
	_check(_count_particles_under(host) >= 2, "揭示裂口应生成喷发与持续两组粒子")
	var pupil := _find_pupil_under(host)
	_check(pupil != null, "揭示裂口应生成瞳孔甩飞物")
	if pupil != null:
		_check(
			pupil.global_position.is_equal_approx(boss2.global_position),
			"瞳孔应从 Boss 当前全局位置出发"
		)
		await get_tree().create_timer(0.3).timeout
		var traveled: float = pupil.global_position.distance_to(boss2.global_position)
		_check(
			traveled > 100.0 and traveled <= 270.0,
			"非单位父节点变换下瞳孔应按世界位移飞出（0.3s 距离 %.1f）" % traveled
		)
	boss2.queue_free()
	await get_tree().process_frame
	await get_tree().create_timer(1.6).timeout
	_check(_count_particles_under(host) == 0, "Boss 提前释放后残留血块粒子仍应被清理")

	_finish()


func _count_particles_under(node: Node) -> int:
	var count: int = 0
	for child in node.get_children():
		if child is CPUParticles2D:
			count += 1
	return count


func _find_pupil_under(node: Node) -> Sprite2D:
	for child in node.get_children():
		if child is Sprite2D:
			return child as Sprite2D
	return null


func _finish() -> void:
	_finished = true
	if _failures.is_empty():
		print("EyeBoss maw smoke test passed: %d checks" % _check_count)
		get_tree().quit(0)
		return

	for failure in _failures:
		push_error("EyeBoss maw smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_check_count += 1
	if not condition:
		_failures.append(message)
