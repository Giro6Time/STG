extends Node

# BgmDirector 核心播放/分层 smoke test（手动 sample timeline 版本）。

const MAIN_PATH := "res://data/audio/boss/boss_main_section.tres"
const INTRO_PATH := "res://data/audio/boss/boss_intro_section.tres"
const EXPECTED_LOOP_LENGTH := 59.07692307692308

var _failures: Array[String] = []
var _checks: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var required: Array[String] = [
		"play_section", "stop", "set_layer_volume", "get_current_section",
		"get_current_loop_length", "get_current_body_end", "get_current_loop_end",
		"get_layer_count", "get_layer_volume", "preload_section",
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
	_check(is_equal_approx(BgmDirector.get_current_body_end(), 92.3076923076923) or absf(BgmDirector.get_current_body_end() - 92.3076923076923) < 0.01, "body_end ≈ 92.3077s")
	_check(BgmDirector.get_current_stream_length() > BgmDirector.get_current_body_end() + 2.0, "素材长度包含完整尾音（> body_end + 2s）")
	_check(absf(BgmDirector.get_current_loop_length() - EXPECTED_LOOP_LENGTH) < 0.1, "循环体长度 ≈ 59.08s（按 body_end 计算）")
	_check(BgmDirector.is_playing(), "play_section 后处于播放状态")

	BgmDirector.set_layer_volume(&"drums", -80.0, 0.0)
	_check(is_equal_approx(BgmDirector.get_layer_volume(&"drums"), -80.0), "drums 层音量变为 -80")

	BgmDirector.stop(0.0)
	_check(not BgmDirector.is_playing(), "stop 后不再播放")
	_check(BgmDirector.get_current_section() == null, "stop 后当前 section 为空")

	# 单层 Section 也能正常播放/调层音量。
	var intro: MusicSection = load(INTRO_PATH) as MusicSection
	_check(intro != null, "boss_intro_section.tres 可以加载")
	if intro != null:
		BgmDirector.play_section(intro)
		_check(BgmDirector.get_current_section() == intro, "当前 section 是 boss_intro")
		_check(BgmDirector.get_layer_count() == 1, "boss_intro 有 1 层")
		_check(absf(BgmDirector.get_current_body_end() - 3.69230769230769) < 0.01, "intro body_end ≈ 3.6923s")
		_check(BgmDirector.get_current_stream_length() > BgmDirector.get_current_body_end() + 2.0, "intro 素材包含完整尾音")
		BgmDirector.set_layer_volume(&"base", -6.0, 0.0)
		_check(is_equal_approx(BgmDirector.get_layer_volume(&"base"), -6.0), "单层 base 音量可调")

	# bpm / bar_beats 非法时拒绝播放，保持当前 section。
	BgmDirector.play_section(main)
	var bad_bpm := MusicSection.new()
	bad_bpm.bpm = 0.0
	bad_bpm.bar_beats = 4
	bad_bpm.parts = main.parts
	BgmDirector.play_section(bad_bpm)
	_check(BgmDirector.get_current_section() == main, "bpm<=0 的 Section 被拒绝")

	var bad_bar := MusicSection.new()
	bad_bar.bpm = 130.0
	bad_bar.bar_beats = 0
	bad_bar.parts = main.parts
	BgmDirector.play_section(bad_bar)
	_check(BgmDirector.get_current_section() == main, "bar_beats<=0 的 Section 被拒绝")

	BgmDirector.stop(0.0)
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
