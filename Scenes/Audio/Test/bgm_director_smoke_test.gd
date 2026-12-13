extends Node

# BgmDirector 核心播放/分层 smoke test。
# 先检查方法是否存在，避免缺少 API 时运行期报错后不退出。

const MAIN_PATH := "res://data/audio/boss/boss_main_section.tres"
const EXPECTED_LOOP_LENGTH := 59.07692307692308

var _failures: Array[String] = []
var _checks: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var required: Array[String] = [
		"play_section", "stop", "set_layer_volume", "get_current_section",
		"get_current_loop_length", "get_layer_count", "get_layer_volume",
	]
	for method in required:
		_check(BgmDirector.has_method(method), "BgmDirector.%s 存在" % method)

	var bus := AudioServer.get_bus_index("Music")
	_check(bus != -1, "Music 总线存在")
	if bus != -1:
		var has_limiter := false
		for effect_index in range(AudioServer.get_bus_effect_count(bus)):
			if AudioServer.get_bus_effect(bus, effect_index) is AudioEffectHardLimiter:
				has_limiter = true
				break
		_check(has_limiter, "Music 总线有 AudioEffectHardLimiter")

	if not BgmDirector.has_method("play_section"):
		_finish()
		return

	var main: MusicSection = load(MAIN_PATH) as MusicSection
	_check(main != null, "boss_main_section.tres 可以加载")
	if main == null:
		_finish()
		return

	BgmDirector.play_section(main)
	_check(BgmDirector.get_current_section() == main, "当前 section 是 boss_main")
	_check(BgmDirector.get_layer_count() == 2, "boss_main 有 2 层")
	_check(absf(BgmDirector.get_current_loop_length() - EXPECTED_LOOP_LENGTH) < 0.1, "循环体长度 ≈ 59.08s")

	BgmDirector.set_layer_volume(&"drums", -80.0, 0.0)
	_check(is_equal_approx(BgmDirector.get_layer_volume(&"drums"), -80.0), "drums 层音量变为 -80")

	BgmDirector.stop(0.0)
	_check(not BgmDirector.is_playing(), "stop 后不再播放")
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("bgm director smoke test passed: %d checks" % _checks)
		get_tree().quit(0)
		return
	for failure in _failures:
		push_error("bgm director smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
