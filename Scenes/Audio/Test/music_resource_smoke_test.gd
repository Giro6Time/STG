extends Node

# BGM 资源 smoke test：验证 Section / Flow 资源结构与关键字段。

const INTRO_PATH := "res://data/audio/boss/boss_intro_section.tres"
const MAIN_PATH := "res://data/audio/boss/boss_main_section.tres"
const FLOW_PATH := "res://data/audio/boss/eye_boss_flow.tres"

var _failures: Array[String] = []
var _checks: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var intro: Resource = load(INTRO_PATH)
	_check(intro != null, "boss_intro_section.tres 可以加载")
	if intro != null:
		_check(intro.parts.size() == 1, "intro 只有 1 个 Part")
		if intro.parts.size() > 0:
			_check(intro.parts[0].layers.size() == 1, "intro 只有 1 个 Layer")
			_check(is_equal_approx(intro.parts[0].loop_start_seconds, 0.0), "intro loop_start = 0")
			_check(absf(intro.parts[0].body_end_seconds - 2.0 * 60.0 * 4.0 / 130.0) < 0.001, "intro body_end = 2 小节")
			var intro_path: String = intro.parts[0].layers[0].pcm_path
			_check(intro_path.ends_with("boss_intro.wav"), "intro layer 指向 boss_intro.wav PCM")
			_check(FileAccess.file_exists(intro_path), "intro PCM 文件存在")
		_check(is_equal_approx(intro.get_bar_seconds(), 60.0 * 4.0 / 130.0), "intro bar_seconds = 1.84615")
		_check(is_equal_approx(intro.bpm, 130.0), "intro bpm = 130")
		_check(intro.bar_beats == 4, "intro bar_beats = 4")

	var main: Resource = load(MAIN_PATH)
	_check(main != null, "boss_main_section.tres 可以加载")
	if main != null:
		_check(main.parts.size() == 1, "main 只有 1 个 Part")
		if main.parts.size() > 0:
			_check(main.parts[0].layers.size() == 2, "main 有 base/drums 两层")
			var expected_loop: float = 18.0 * 60.0 * 4.0 / 130.0
			_check(is_equal_approx(main.parts[0].loop_start_seconds, expected_loop), "main loop_start = 18 小节")
			_check(absf(main.parts[0].body_end_seconds - 50.0 * 60.0 * 4.0 / 130.0) < 0.001, "main body_end = 50 小节")
			var base_path: String = main.parts[0].layers[0].pcm_path
			var drums_path: String = main.parts[0].layers[1].pcm_path
			_check(base_path.ends_with("boss_main_base.wav"), "main base 指向 boss_main_base.wav PCM")
			_check(drums_path.ends_with("boss_main_drums.wav"), "main drums 指向 boss_main_drums.wav PCM")
			_check(FileAccess.file_exists(base_path) and FileAccess.file_exists(drums_path), "main PCM 文件存在")
		_check(is_equal_approx(main.bpm, 130.0), "main bpm = 130")
		_check(main.bar_beats == 4, "main bar_beats = 4")

	var flow: Resource = load(FLOW_PATH)
	_check(flow != null, "eye_boss_flow.tres 可以加载")
	if flow != null:
		_check(String(flow.initial_state) == "intro", "flow initial_state = intro")
		_check(flow.get_section(&"intro") != null, "flow 有 intro section")
		_check(flow.get_section(&"battle") != null, "flow 有 battle section")
		var found_battle_start: bool = false
		for transition in flow.transitions:
			if String(transition.event) == "battle_start":
				found_battle_start = true
				_check(transition.mode == 0, "battle_start 是 COMPLETE_LOOP")
				_check(is_equal_approx(transition.overlap_seconds, 0.0), "battle_start overlap = 0")
		_check(found_battle_start, "flow 有 battle_start transition")
		_check(flow.get_stop_fade(&"boss_defeated") >= 0.0, "flow 有 boss_defeated stop event")
		_check(flow.get_section(&"intro") == intro, "flow intro 引用独立 section 文件")
		_check(flow.get_section(&"battle") == main, "flow battle 引用独立 section 文件")

	if _failures.is_empty():
		print("music resource smoke test passed: %d checks" % _checks)
		get_tree().quit(0)
		return

	for failure in _failures:
		push_error("music resource smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
