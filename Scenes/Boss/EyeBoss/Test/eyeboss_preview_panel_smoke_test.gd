extends Node

# EyeBoss 预览面板冒烟测试：验证按钮走过渡 Phase（而非直接跳阶段）、
# 过渡期间按钮禁用不可打断、SC 背景与 3SC 裂口形态预览正确。
# 遵循双层防挂死：脚本内帧计数硬超时 + 引擎级 --quit-after。

const PREVIEW_SCENE: PackedScene = preload("res://Scenes/Boss/EyeBoss/Test/eye_boss_preview.tscn")
const HARD_TIMEOUT_FRAMES: int = 2400

var _failures: Array[String] = []
var _check_count: int = 0
var _finished: bool = false
var _frame_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _process(_delta: float) -> void:
	_frame_count += 1
	if _frame_count > HARD_TIMEOUT_FRAMES and not _finished:
		push_error("EyeBoss preview panel smoke test hard timeout after %d frames" % HARD_TIMEOUT_FRAMES)
		_finished = true
		get_tree().quit(1)


func _run() -> void:
	var preview := PREVIEW_SCENE.instantiate()
	add_child(preview)
	await get_tree().process_frame

	var panel := preview.get_node("PhaseSwitchPanel") as BossPhaseSwitchPanel
	var boss := preview.get_node("EyeBoss") as EyeBoss
	var background := preview.get_node("ArenaBackground") as ArenaBackground
	_check(panel != null and boss != null and background != null, "预览场景应包含面板、Boss 与背景")
	if panel == null or boss == null or background == null:
		_finish()
		return

	_check(boss.current_phase == 1, "预览初始应为 1NS（Phase 1）")
	_check(background.get_theme_id() == ArenaBackground.THEME_DEFAULT, "初始背景应为默认")

	# 点击 3SC：应进入过渡 Phase 104，而不是直接跳 Phase 5。
	panel._switch_phase(5)
	_check(boss.current_phase == 104, "点击 3SC 应进入过渡 Phase 104（实际 %d）" % boss.current_phase)
	await get_tree().process_frame
	var all_disabled: bool = true
	for button in panel._phase_buttons:
		if not button.disabled:
			all_disabled = false
	_check(all_disabled, "过渡期间阶段按钮应全部禁用")
	_check(background.get_theme_id() == ArenaBackground.THEME_DARK_RED, "3SC 过渡应切到暗红背景")
	_check(not boss.is_maw_form(), "104 早期尚未揭示裂口")

	# 过渡期间点击其他阶段不应打断当前过渡。
	panel._switch_phase(3)
	await get_tree().process_frame
	_check(boss.current_phase == 104, "过渡期间点击其他阶段不应打断当前过渡")

	_check(await _wait_until(func() -> bool: return boss.current_phase == 5, 3.0), "104 结束后应进入 3SC")
	_check(boss.is_maw_form(), "进入 3SC 后应为裂口形态")
	_check((boss.get_sprite() as Sprite2D).texture == boss.phase2_texture, "3SC 贴图应为裂口贴图")
	_check(background.get_theme_id() == ArenaBackground.THEME_DARK_RED, "3SC 背景应保持暗红")
	_check(panel._phase_buttons[4].disabled, "当前 3SC 按钮应禁用")
	_check(not panel._phase_buttons[0].disabled, "非当前阶段按钮应可用")

	# 点击 2NS：应走过渡 102，背景恢复默认。
	panel._switch_phase(3)
	_check(boss.current_phase == 102, "点击 2NS 应进入过渡 Phase 102（实际 %d）" % boss.current_phase)
	_check(await _wait_until(func() -> bool: return boss.current_phase == 3, 2.0), "过渡 102 应进入 2NS")
	_check(background.get_theme_id() == ArenaBackground.THEME_DEFAULT, "2NS 背景应恢复默认")
	_check(not boss.is_maw_form(), "切回 2NS 后裂口形态应复位为完整眼球")
	_check((boss.get_sprite() as Sprite2D).texture == boss.phase1_texture, "切回 2NS 后贴图应恢复 phase1_texture")

	_finish()


func _wait_until(condition: Callable, timeout_seconds: float) -> bool:
	var start_ms: int = Time.get_ticks_msec()
	var timeout_ms: int = int(timeout_seconds * 1000.0)
	while Time.get_ticks_msec() - start_ms < timeout_ms:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()


func _finish() -> void:
	_finished = true
	if _failures.is_empty():
		print("EyeBoss preview panel smoke test passed: %d checks" % _check_count)
		get_tree().quit(0)
		return

	for failure in _failures:
		push_error("EyeBoss preview panel smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_check_count += 1
	if not condition:
		_failures.append(message)
