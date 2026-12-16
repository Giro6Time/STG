extends Node

# Boss 死亡台词冒烟测试：死亡演出期间 BossSegment 不完成、不弹台词；
# died（演出结束）后触发 eye_defeated 单行消息并结束关卡段。
# 遵循双层防挂死：脚本内帧计数硬超时 + 引擎级 --quit-after。

const HARD_TIMEOUT_FRAMES: int = 1500

var _failures: Array[String] = []
var _check_count: int = 0
var _finished: bool = false
var _frame_count: int = 0
var _manager: LevelManager
var _controller: MessageController


func _ready() -> void:
	call_deferred("_run")


func _process(_delta: float) -> void:
	_frame_count += 1
	if _frame_count > HARD_TIMEOUT_FRAMES and not _finished:
		push_error("Boss defeat message smoke test hard timeout after %d frames" % HARD_TIMEOUT_FRAMES)
		_finished = true
		get_tree().quit(1)


func _run() -> void:
	_manager = get_parent() as LevelManager
	_controller = get_tree().get_first_node_in_group(MessageController.GROUP_NAME) as MessageController
	_check(_controller != null, "应能找到 MessageController")
	if _controller == null:
		_finish()
		return

	_check(await _wait_until(func() -> bool: return _manager.boss != null, 3.0), "Boss 应在 3 秒内生成")
	if _manager.boss == null:
		_finish()
		return

	var boss: EyeBoss = _manager.boss as EyeBoss
	var seq := boss.get_node("DeathSequence") as EyeBossDeathSequence
	_check(seq != null, "Boss 应有 DeathSequence")
	if seq == null:
		_finish()
		return
	seq.shake_duration = 0.12
	seq.fragment_duration = 0.1

	_check(not _controller.is_busy(), "死亡前台词未显示")

	boss.take_damage(boss.max_hp)
	_check(not _manager._segment_finished, "死亡演出中 BossSegment 不应完成")
	_check(not _controller.is_busy(), "死亡演出中不应提前弹死亡台词")

	_check(
		await _wait_until(func() -> bool: return _manager._segment_finished, 1.0),
		"死亡演出结束后 BossSegment 应完成"
	)
	_check(_controller.is_busy(), "died 后应弹出 eye_defeated")

	await get_tree().create_timer(0.8).timeout
	var shown_text: String = _controller._message_box.content_label.get_parsed_text()
	_check(
		shown_text.contains("视线"),
		"死亡台词正文应为 eye_defeated，实际为：%s" % shown_text
	)
	_check(_manager._current_segment == null, "Boss 段完成后关卡流程应结束")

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
		print("Boss defeat message smoke test passed: %d checks" % _check_count)
		get_tree().quit(0)
		return

	for failure in _failures:
		push_error("Boss defeat message smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_check_count += 1
	if not condition:
		_failures.append(message)
