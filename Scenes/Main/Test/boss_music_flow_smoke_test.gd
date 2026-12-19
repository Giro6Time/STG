extends Node

# EyeBoss 音乐流程集成测试：真实 LevelManager + BossSegment + EyeBoss。
# 等 Boss spawn 后验证 intro -> battle、phase 层事件、boss_defeated、退出停止。

var _failures: Array[String] = []
var _checks: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await get_tree().create_timer(0.7).timeout

	var manager := get_parent()
	_check(manager.has_method("start_music_flow"), "LevelManager.start_music_flow 存在")

	var player = manager.get("_music_flow_player")
	_check(player != null, "MusicFlowPlayer 已创建")
	if player == null:
		_finish()
		return

	_check(String(player.get_current_state()) == "intro", "Boss spawn 后 state = intro")

	BgmDirector._finish_pending_transition()
	_check(String(player.get_current_state()) == "battle", "finish 后 state = battle")

	var boss = manager.get("boss")
	_check(boss != null, "Boss 已注册")
	if boss != null:
		boss.phase_machine.transition_to_phase_id(2)
		await get_tree().create_timer(1.5).timeout
		_check(is_equal_approx(BgmDirector.get_layer_volume(&"drums"), -80.0), "phase 2 后 drums 层 -80")

		boss.die()
		await get_tree().process_frame
		_check(String(player.get_current_state()) == "", "boss death 后 state 清空")

	var flow: MusicFlowConfig = load("res://data/audio/boss/eye_boss_flow.tres") as MusicFlowConfig
	manager.start_music_flow(flow, {}, &"battle_start", &"boss_defeated")
	_check(String(player.get_current_state()) == "intro", "重新 start 后 state = intro")
	manager.start_music_flow(null, {}, &"battle_start", &"boss_defeated")
	_check(String(player.get_current_state()) == "", "config 为空时 state 清空")

	manager._exit_tree()
	await get_tree().create_timer(0.3).timeout
	_check(not BgmDirector.is_playing(), "LevelManager 退出后停止播放")

	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("boss music flow smoke test passed: %d checks" % _checks)
		get_tree().quit(0)
		return
	for failure in _failures:
		push_error("boss music flow smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
