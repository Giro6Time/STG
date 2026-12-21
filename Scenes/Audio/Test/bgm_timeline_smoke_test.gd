extends Node

# 手动 sample timeline smoke test：验证循环边界按整数采样帧精确排 voice、
# 尾音重叠、COMPLETE_LOOP 在边界自动切换（不调用 _finish_pending_transition）。

const TEST_PCM := "res://Art/Audio/Test/bgm_boss_layer.wav"
const SR := 44100
const BODY_END := 1.2
const LOOP_START := 0.5
const BODY_END_FRAME := 52920 # round(1.2 * 44100)
const LOOP_START_FRAME := 22050 # round(0.5 * 44100)

var _failures: Array[String] = []
var _checks: int = 0
var _transition_finished := false


func _ready() -> void:
	call_deferred("_run")


func _make_section(name: StringName, body_end: float, loop_start: float) -> MusicSection:
	var layer := MusicLayer.new()
	layer.layer_id = &"base"
	layer.pcm_path = TEST_PCM
	var layers: Array[MusicLayer] = [layer]
	var part := MusicPart.new()
	part.layers = layers
	part.play_mode = MusicPart.PlayMode.LOOP
	part.loop_start_seconds = loop_start
	part.body_end_seconds = body_end
	var parts: Array[MusicPart] = [part]
	var section := MusicSection.new()
	section.section_name = name
	section.bpm = 130.0
	section.bar_beats = 4
	section.parts = parts
	return section


func _wait_timeline(target_frame: int, timeout_sec: float = 4.0) -> bool:
	var t0 := Time.get_ticks_usec()
	while BgmDirector._timeline_frame < target_frame:
		if (Time.get_ticks_usec() - t0) / 1000000.0 > timeout_sec:
			return false
		await get_tree().process_frame
	return true


func _make_two_layer_section(name: StringName, body_end: float, loop_start: float) -> MusicSection:
	var base_layer := MusicLayer.new()
	base_layer.layer_id = &"base"
	base_layer.pcm_path = TEST_PCM
	var drums_layer := MusicLayer.new()
	drums_layer.layer_id = &"drums"
	drums_layer.pcm_path = TEST_PCM
	var layers: Array[MusicLayer] = [base_layer, drums_layer]
	var part := MusicPart.new()
	part.layers = layers
	part.play_mode = MusicPart.PlayMode.LOOP
	part.loop_start_seconds = loop_start
	part.body_end_seconds = body_end
	var parts: Array[MusicPart] = [part]
	var section := MusicSection.new()
	section.section_name = name
	section.bpm = 130.0
	section.bar_beats = 4
	section.parts = parts
	return section


func _run() -> void:
	BgmDirector.transition_finished.connect(func(_to: MusicSection) -> void: _transition_finished = true)

	# 1) 循环边界：body_end=1.2s, loop_start=0.5s
	var synth := _make_section(&"timeline_loop", BODY_END, LOOP_START)
	BgmDirector.play_section(synth)
	_check(BgmDirector.get_current_section() == synth, "play_section 后当前 section 正确")
	_check(BgmDirector._next_boundary_frame == BODY_END_FRAME, "初始边界帧 = %d" % BODY_END_FRAME)
	_check(BgmDirector._active.size() == 1, "初始只有 1 个 voice")
	var old_voice: Variant = BgmDirector._active[0]

	var ok := await _wait_timeline(BODY_END_FRAME + 2000)
	_check(ok, "等待循环边界推进")
	_check(BgmDirector._primary_started_timeline == BODY_END_FRAME, "新 voice 精确排在 body_end 帧（实际 %d）" % BgmDirector._primary_started_timeline)
	_check(BgmDirector._primary_source_start == LOOP_START_FRAME, "新 voice 从 loop_start 帧开始（实际 %d）" % BgmDirector._primary_source_start)
	var expected_next := BODY_END_FRAME + (BODY_END_FRAME - LOOP_START_FRAME)
	_check(BgmDirector._next_boundary_frame == expected_next, "下一次边界帧 = boundary + loop_body（实际 %d / 期望 %d）" % [BgmDirector._next_boundary_frame, expected_next])
	_check(BgmDirector._active.size() >= 2, "旧 voice 保留播尾音，与新 voice 重叠（active=%d）" % BgmDirector._active.size())
	var old_still_active := false
	for v in BgmDirector._active:
		if v == old_voice:
			old_still_active = true
			_check(v.owner_gen == BgmDirector._current_gen, "同段循环复用同一 gen")
	_check(old_still_active, "旧 voice 仍在播尾音")

	# 2) COMPLETE_LOOP 边界自动切换（不手动调用 _finish_pending_transition）
	var target := _make_section(&"timeline_target", BODY_END, LOOP_START)
	BgmDirector.play_section(synth)
	_transition_finished = false
	BgmDirector.switch_section(target, MusicTransition.Mode.COMPLETE_LOOP)
	_check(BgmDirector.is_transition_pending(), "COMPLETE_LOOP 进入 pending")
	var before: int = BgmDirector._timeline_frame
	ok = await _wait_timeline(BODY_END_FRAME + 2000)
	_check(ok, "等待自动边界切换")
	_check(BgmDirector.get_current_section() == target, "边界后自动切到目标 section")
	_check(not BgmDirector.is_transition_pending(), "边界切换后 pending 清除")
	_check(_transition_finished, "边界切换发出 transition_finished")
	_check(BgmDirector._primary_started_timeline == BODY_END_FRAME, "目标段从精确边界帧开始（实际 %d）" % BgmDirector._primary_started_timeline)
	_check(BgmDirector._active.size() >= 2, "旧段 voice 转入尾音与新段重叠（active=%d）" % BgmDirector._active.size())

	# 2b) 回归：普通边界自动切到多层目标段后，目标段新增的层（drums）必须初始化增益，
	#     set_layer_volume("drums", -80) 必须生效（A 段没有 drums 层的真实流程）。
	var target_two := _make_two_layer_section(&"timeline_target_two", BODY_END, LOOP_START)
	BgmDirector.play_section(synth)
	BgmDirector.switch_section(target_two, MusicTransition.Mode.COMPLETE_LOOP)
	# 切段 pending 期间先触发 drums_off（缓存 desired），边界切换后也应生效
	BgmDirector.set_layer_volume(&"drums", -80.0, 0.0)
	ok = await _wait_timeline(BODY_END_FRAME + 2000)
	_check(ok, "等待多层目标段自动切换")
	_check(BgmDirector.get_current_section() == target_two, "自动切到多层目标段")
	_check(BgmDirector.get_layer_count() == 2, "多层目标段有 base+drums 两层")
	_check(BgmDirector._layer_gain_current.has("drums"), "目标段 drums 层已初始化增益状态")
	_check(is_equal_approx(BgmDirector.get_layer_volume(&"drums"), -80.0), "切换后缓存的 drums_off 生效（-80）")
	BgmDirector.set_layer_volume(&"drums", 0.0, 0.0)
	_check(is_equal_approx(BgmDirector.get_layer_volume(&"drums"), 0.0), "drums_on 恢复为 0")
	BgmDirector.set_layer_volume(&"drums", -80.0, 0.0)
	_check(is_equal_approx(BgmDirector.get_layer_volume(&"drums"), -80.0), "切换后 set_layer_volume(drums,-80) 立即生效")

	# 2c) 回归：非边界处手动 overlap（旧段还在本体中段）commit 后旧段 voice 必须停止
	BgmDirector.play_section(synth)
	var old_gen_xfade: int = BgmDirector._current_gen
	BgmDirector.switch_section(target, MusicTransition.Mode.COMPLETE_LOOP, 0.05, 0.0)
	BgmDirector._finish_pending_transition()
	var commit_xfade: int = BgmDirector._pending_commit_frame
	ok = await _wait_timeline(commit_xfade + 1000)
	_check(ok, "等待手动 crossfade commit")
	var old_xfade_left := 0
	for v in BgmDirector._active:
		if v.owner_gen == old_gen_xfade:
			old_xfade_left += 1
	_check(old_xfade_left == 0, "本体中段 overlap 后旧段 voice 不残留（实际 %d）" % old_xfade_left)

	# 2d) 回归：overlap 窗口跨过旧段循环边界时，不给旧段再起新循环 voice
	var short_synth := _make_section(&"timeline_short", 0.5, 0.0)
	BgmDirector.play_section(short_synth)
	var old_gen_short: int = BgmDirector._current_gen
	BgmDirector.switch_section(target, MusicTransition.Mode.COMPLETE_LOOP, 0.7, 0.0)
	var commit_short: int = BgmDirector._pending_commit_frame
	ok = await _wait_timeline(commit_short + 1000)
	_check(ok, "等待跨旧段循环边界的 overlap commit")
	var old_short_left := 0
	for v in BgmDirector._active:
		if v.owner_gen == old_gen_short:
			old_short_left += 1
	_check(old_short_left <= 1, "跨旧段循环边界时未给旧段起新循环（旧 gen voice=%d）" % old_short_left)

	# 2e) 回归：crossfade 已 trigger 后再次 switch_section，应回收上一个目标段 voice
	BgmDirector.play_section(synth)
	BgmDirector.switch_section(target, MusicTransition.Mode.COMPLETE_LOOP, 0.05, 0.0)
	BgmDirector._finish_pending_transition()
	var triggered_target_gen: int = BgmDirector._pending_new_gen
	BgmDirector.switch_section(synth, MusicTransition.Mode.IMMEDIATE)
	var leaked_target := 0
	for v in BgmDirector._active:
		if v.owner_gen == triggered_target_gen:
			leaked_target += 1
	_check(leaked_target == 0, "二次 switch 后回收已 trigger 的旧目标 voice（残留 %d）" % leaked_target)

	# 2f) 回归：ONCE 播完（generator 已停）后 NEXT_BAR 切段应立即重启目标段而不是卡 pending
	var once_section := _make_section(&"timeline_once", 0.5, 0.0)
	once_section.parts[0].play_mode = MusicPart.PlayMode.ONCE
	BgmDirector.play_section(once_section)
	BgmDirector._playing = false
	BgmDirector._shutdown_generator()
	BgmDirector.switch_section(target, MusicTransition.Mode.NEXT_BAR)
	_check(BgmDirector.get_current_section() == target, "ONCE 结束后 NEXT_BAR 立即切到目标段")
	_check(BgmDirector.is_playing(), "ONCE 结束后切段重新启动播放")

	# 2g) 回归：目标段同 id 层使用不同默认 volume_db 时切段后生效
	var target_vol := _make_two_layer_section(&"timeline_target_vol", 0.5, 0.0)
	target_vol.parts[0].layers[1].volume_db = -6.0
	BgmDirector.reset_layer_volumes()
	BgmDirector.play_section(short_synth)
	BgmDirector.switch_section(target_vol, MusicTransition.Mode.COMPLETE_LOOP)
	ok = await _wait_timeline(22050 + 2000)
	_check(ok, "等待不同默认层音量切段")
	_check(BgmDirector.get_current_section() == target_vol, "切到不同层音量目标段")
	_check(absf(BgmDirector.get_layer_volume(&"drums") - (-6.0)) < 0.05, "目标段 drums 默认 volume_db=-6 生效（实际 %.2f）" % BgmDirector.get_layer_volume(&"drums"))

	BgmDirector.stop(0.0)
	_check(not BgmDirector.is_playing(), "stop(0) 后停止")
	_check(BgmDirector._active.is_empty(), "stop(0) 后 voice 池清空")

	# 3) 池复用：反复 play_section/stop 不超过预分配池
	for i in range(3):
		BgmDirector.play_section(synth)
		BgmDirector.stop(0.0)
	_check(BgmDirector._pool.size() == 16, "voice 池保持预分配 16 个")
	_check(BgmDirector._active.is_empty(), "多次重播后无残留 voice")

	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("bgm timeline smoke test passed: %d checks" % _checks)
		get_tree().quit(0)
		return
	for failure in _failures:
		push_error("bgm timeline smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
