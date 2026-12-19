extends Node

# BgmDirector 段落转场 smoke test：COMPLETE_LOOP / NEXT_BAR / IMMEDIATE / crossfade。

const INTRO_PATH := "res://data/audio/boss/boss_intro_section.tres"
const MAIN_PATH := "res://data/audio/boss/boss_main_section.tres"

var _failures: Array[String] = []
var _checks: int = 0
var _transition_finished: bool = false


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var required: Array[String] = [
		"switch_section", "is_transition_pending",
		"get_seconds_to_next_boundary", "_finish_pending_transition",
	]
	for method in required:
		_check(BgmDirector.has_method(method), "BgmDirector.%s 存在" % method)

	var has_signal: bool = BgmDirector.has_signal("transition_finished")
	_check(has_signal, "transition_finished 信号存在")
	if has_signal:
		BgmDirector.transition_finished.connect(func(_to: MusicSection) -> void: _transition_finished = true)

	if not BgmDirector.has_method("switch_section"):
		_finish()
		return

	var intro: MusicSection = load(INTRO_PATH) as MusicSection
	var main: MusicSection = load(MAIN_PATH) as MusicSection
	_check(intro != null and main != null, "两个 Section 资源可以加载")
	if intro == null or main == null:
		_finish()
		return

	# A：loop_start = 0，首次边界 = body_end。
	BgmDirector.play_section(intro)
	var a_body_end: float = BgmDirector.get_current_body_end()
	var a_remaining: float = BgmDirector.get_seconds_to_next_boundary(MusicTransition.Mode.COMPLETE_LOOP, 1.0)
	_check(absf(a_remaining - (a_body_end - 1.0)) < 0.02, "A 首次边界剩余 = body_end - position")

	# B：头部和循环体两种位置；边界使用 body_end 而不是含 tail 的 stream length。
	BgmDirector.play_section(main)
	var main_length: float = BgmDirector.get_current_stream_length()
	var main_body_end: float = BgmDirector.get_current_body_end()
	var loop_start: float = BgmDirector.get_current_loop_start()
	var loop_body: float = BgmDirector.get_current_loop_length()
	_check(main_length > main_body_end + 2.0, "main 素材长度包含完整尾音")
	_check(absf(loop_body - (main_body_end - loop_start)) < 0.01, "loop_length = body_end - loop_start")

	var head_position: float = loop_start - 5.0
	var head_remaining: float = BgmDirector.get_seconds_to_next_boundary(MusicTransition.Mode.COMPLETE_LOOP, head_position)
	_check(absf(head_remaining - (main_body_end - head_position)) < 0.02, "B 头部剩余 = body_end - position")

	var body_position: float = loop_start + 10.0
	var body_remaining: float = BgmDirector.get_seconds_to_next_boundary(MusicTransition.Mode.COMPLETE_LOOP, body_position)
	var expected_body: float = loop_body - fmod(body_position - loop_start, loop_body)
	_check(absf(body_remaining - expected_body) < 0.02, "B 循环体剩余正确")

	# COMPLETE_LOOP：进入 pending，手动完成。
	BgmDirector.play_section(intro)
	_transition_finished = false
	BgmDirector.switch_section(main, MusicTransition.Mode.COMPLETE_LOOP)
	_check(BgmDirector.is_transition_pending(), "COMPLETE_LOOP 进入 pending")
	_check(BgmDirector.get_current_section() == intro, "pending 时还未切换")
	BgmDirector._finish_pending_transition()
	_check(BgmDirector.get_current_section() == main, "finish 后切到 main")
	_check(not BgmDirector.is_transition_pending(), "finish 后 pending 清除")
	_check(_transition_finished, "transition_finished 发出")

	# IMMEDIATE：立即切换。
	BgmDirector.switch_section(intro, MusicTransition.Mode.IMMEDIATE)
	_check(BgmDirector.get_current_section() == intro, "IMMEDIATE 立即切换")
	_check(not BgmDirector.is_transition_pending(), "IMMEDIATE 无 pending")

	# NEXT_BAR：剩余落在 0..bar，IMMEDIATE 边界为 0。
	var next_bar: float = BgmDirector.get_seconds_to_next_boundary(MusicTransition.Mode.NEXT_BAR, 1.234)
	var bar: float = intro.get_bar_seconds()
	_check(next_bar >= 0.0 and next_bar <= bar + 0.001, "NEXT_BAR 剩余在 0..bar")
	_check(is_equal_approx(BgmDirector.get_seconds_to_next_boundary(MusicTransition.Mode.IMMEDIATE, 1.0), 0.0), "IMMEDIATE 边界为 0")

	# 刚开始播放时，延迟补偿可能让位置为负；剩余时间应包含启动延迟，不能钳到 0。
	BgmDirector.play_section(intro)
	var intro_body_end_neg: float = BgmDirector.get_current_body_end()
	var pre_start_loop: float = BgmDirector.get_seconds_to_next_boundary(MusicTransition.Mode.COMPLETE_LOOP, -0.02)
	_check(absf(pre_start_loop - (intro_body_end_neg + 0.02)) < 0.02, "负位置：COMPLETE_LOOP 剩余包含启动延迟")
	var pre_start_bar: float = BgmDirector.get_seconds_to_next_boundary(MusicTransition.Mode.NEXT_BAR, -0.02)
	var intro_bar_for_negative: float = intro.get_bar_seconds()
	_check(absf(pre_start_bar - (intro_bar_for_negative + 0.02)) < 0.02, "负位置：NEXT_BAR 剩余包含启动延迟")

	# 交叉淡化：手动完成后 overlap 期间仍保持源段，overlap 结束后才切到目标段。
	BgmDirector.play_section(intro)
	_transition_finished = false
	BgmDirector.switch_section(main, MusicTransition.Mode.COMPLETE_LOOP, 0.05, 0.0)
	BgmDirector._finish_pending_transition()
	_check(BgmDirector.get_current_section() == intro, "crossfade 期间当前段仍是 intro")
	_check(BgmDirector.get_layer_count() == 1, "crossfade 期间层数仍是 intro")
	await get_tree().create_timer(0.45).timeout
	_check(BgmDirector.get_current_section() == main, "crossfade 完成后切到 main")
	_check(BgmDirector.get_layer_count() == 2, "crossfade 完成后层数是 main")
	_check(_transition_finished, "crossfade 完成发 transition_finished")

	# NEXT_BAR：头部以 0 为基准，循环体以 loop_start 为基准（复用 intro 的 PCM 路径）。
	var intro_layer := intro.parts[0].layers[0]
	var synth_layer := MusicLayer.new()
	synth_layer.layer_id = &"base"
	synth_layer.pcm_path = intro_layer.pcm_path
	var synth_layers: Array[MusicLayer] = [synth_layer]
	var synth_part := MusicPart.new()
	synth_part.layers = synth_layers
	synth_part.play_mode = MusicPart.PlayMode.LOOP
	synth_part.loop_start_seconds = 0.5
	var synth_parts: Array[MusicPart] = [synth_part]
	var synth := MusicSection.new()
	synth.bpm = 130.0
	synth.bar_beats = 4
	synth.parts = synth_parts
	BgmDirector.play_section(synth)
	var synth_bar: float = synth.get_bar_seconds()
	var head_next: float = BgmDirector.get_seconds_to_next_boundary(MusicTransition.Mode.NEXT_BAR, 0.2)
	_check(absf(head_next - (synth_bar - fmod(0.2, synth_bar))) < 0.02, "NEXT_BAR 头部以 0 为基准")
	var body_next: float = BgmDirector.get_seconds_to_next_boundary(MusicTransition.Mode.NEXT_BAR, 0.6)
	var expected_body_next: float = synth_bar - fmod(0.6 - 0.5, synth_bar)
	_check(absf(body_next - expected_body_next) < 0.02, "NEXT_BAR 循环体以 loop_start 为基准")

	BgmDirector.stop(0.0)
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("music transition smoke test passed: %d checks" % _checks)
		get_tree().quit(0)
		return
	for failure in _failures:
		push_error("music transition smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
