extends Node

# 通用 BGM 播放层（autoload BgmDirector）。
# 手动 sample timeline：预加载 PCM → 单个 AudioStreamGenerator 输出 →
# 所有循环 / 尾音叠层 / 切段 / 鼓点增益都按 44100Hz 整数采样帧调度，不依赖引擎计时器或播放位置。

const MUSIC_BUS := "Music"
const SAMPLE_RATE := 44100
const POOL_SIZE := 16
const CHUNK_FRAMES := 1024
const BUFFER_LENGTH := 0.20
const TARGET_BUFFER_FRAMES := 5292 # 0.12s
const BOUNDARY_EPSILON := 0.02
const INF_FRAME := 1 << 60

signal section_started(section: MusicSection)
signal section_ended(section: MusicSection)
signal transition_started(from_section: MusicSection, to_section: MusicSection)
signal transition_finished(to_section: MusicSection)


class Voice:
	var active := false
	var data: PackedFloat32Array
	var layer_id := ""
	var owner_gen := 0
	var source_start := 0
	var timeline_start := 0
	var timeline_end := 0
	var fade_from := 1.0
	var fade_to := 1.0
	var fade_start := 0
	var fade_end := 0


var _pool: Array[Voice] = []
var _active: Array[Voice] = []
var _out_buf := PackedFloat32Array()
# path -> { data: PackedFloat32Array, frames: int }
var _pcm_cache: Dictionary = {}

var _gen: AudioStreamGenerator
var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _buffer_capacity := 0
var _generator_running := false
var _playing := false

var _timeline_frame := 0
var _next_boundary_frame := INF_FRAME
var _primary_started_timeline := 0
var _primary_source_start := 0
var _gen_seq := 0
var _current_gen := 0

var _current_section: MusicSection
var _current_part: MusicPart
var _current_loop_start_seconds := 0.0
var _current_body_end_seconds := 0.0
var _current_stream_length_seconds := 0.0
var _current_loop_start_frame := 0
var _current_body_end_frame := 0
var _current_stream_length_frames := 0

var _desired_layer_db: Dictionary = {}
var _layer_gain_current: Dictionary = {}
var _layer_gain_target: Dictionary = {}
var _layer_ramp_step: Dictionary = {}

var _transition_token := 0
var _transition_waiting := false
var _pending_section: MusicSection
var _pending_new_gen := 0
var _pending_boundary_frame := INF_FRAME
var _pending_trigger_frame := INF_FRAME
var _pending_commit_frame := INF_FRAME
var _pending_overlap_frames := 0
var _pending_fade_frames := 0
var _pending_target_triggered := false
var _pending_target_start_frame := 0

var _stop_fade_end_frame := INF_FRAME
var _stop_fade_active := false


func _ready() -> void:
	_ensure_music_bus()
	for i in range(POOL_SIZE):
		_pool.append(Voice.new())


func _ensure_music_bus() -> void:
	var index := AudioServer.get_bus_index(MUSIC_BUS)
	if index == -1:
		index = AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, MUSIC_BUS)
		AudioServer.set_bus_send(index, "Master")

	# 素材为 pre-master 分层并预留 -6.5 dB headroom 渲染，用 pre-gain 还原电平。
	# 总线已存在 limiter 时也要校准参数，避免外部预设的 pre_gain_db=0 导致整体小 6.5 dB。
	for effect_index in range(AudioServer.get_bus_effect_count(index)):
		var existing := AudioServer.get_bus_effect(index, effect_index)
		if existing is AudioEffectHardLimiter:
			var limiter_existing := existing as AudioEffectHardLimiter
			limiter_existing.ceiling_db = -1.0
			limiter_existing.pre_gain_db = 6.5
			limiter_existing.release = 0.1
			return

	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	limiter.pre_gain_db = 6.5
	limiter.release = 0.1
	AudioServer.add_bus_effect(index, limiter)


# ==================== PCM 预加载 ====================

func _load_wav_float32(path: String) -> Dictionary:
	if _pcm_cache.has(path):
		return _pcm_cache[path]
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		push_warning("BgmDirector: 找不到 PCM 素材 %s" % path)
		return {}
	var pos := 12
	var data_offset := -1
	var data_size := 0
	var fmt_format := 0
	var fmt_channels := 0
	var fmt_rate := 0
	var fmt_bits := 0
	while pos + 8 <= bytes.size():
		var id := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var size := bytes.decode_u32(pos + 4)
		var body := pos + 8
		if id == "fmt ":
			fmt_format = bytes.decode_u16(body)
			fmt_channels = bytes.decode_u16(body + 2)
			fmt_rate = bytes.decode_u32(body + 4)
			fmt_bits = bytes.decode_u16(body + 14)
		elif id == "data":
			data_offset = body
			data_size = size
			break
		pos = body + size + (size % 2)
	if data_offset < 0 or fmt_rate != SAMPLE_RATE or (fmt_channels != 1 and fmt_channels != 2):
		push_warning("BgmDirector: 不支持的 WAV 格式 %s (fmt=%d ch=%d rate=%d bits=%d)" % [path, fmt_format, fmt_channels, fmt_rate, fmt_bits])
		return {}
	var data := bytes.slice(data_offset, data_offset + data_size)
	var samples := PackedFloat32Array()
	var frames := 0
	if fmt_format == 3 and fmt_bits == 32:
		samples = data.to_float32_array()
		frames = samples.size() / fmt_channels
	elif fmt_format == 1 and fmt_bits == 16:
		frames = int(data.size() / (2 * fmt_channels))
		samples.resize(frames * fmt_channels)
		for i in range(samples.size()):
			samples[i] = data.decode_s16(i * 2) / 32768.0
		if fmt_channels == 1:
			var stereo := PackedFloat32Array()
			stereo.resize(frames * 2)
			for f in range(frames):
				stereo[f * 2] = samples[f]
				stereo[f * 2 + 1] = samples[f]
			samples = stereo
		return _cache_pcm(path, samples, frames)
	else:
		push_warning("BgmDirector: 不支持的 WAV 位深 %s (fmt=%d bits=%d)" % [path, fmt_format, fmt_bits])
		return {}

	if fmt_channels == 1:
		var stereo := PackedFloat32Array()
		stereo.resize(frames * 2)
		for f in range(frames):
			stereo[f * 2] = samples[f]
			stereo[f * 2 + 1] = samples[f]
		samples = stereo
	return _cache_pcm(path, samples, frames)


func _cache_pcm(path: String, samples: PackedFloat32Array, frames: int) -> Dictionary:
	var entry := {"data": samples, "frames": frames}
	_pcm_cache[path] = entry
	return entry


func preload_section(section: MusicSection) -> void:
	if section == null:
		return
	for part in section.parts:
		if part == null:
			continue
		for layer in part.layers:
			if layer != null and not layer.pcm_path.is_empty():
				_load_wav_float32(layer.pcm_path)


# ==================== 池 / 时间轴调度 ====================

func _next_gen_id() -> int:
	_gen_seq += 1
	return _gen_seq


func _measure_part(part: MusicPart) -> Dictionary:
	var frames := -1
	for layer in part.layers:
		if layer == null or layer.pcm_path.is_empty():
			continue
		var pcm := _load_wav_float32(layer.pcm_path)
		if pcm.is_empty():
			continue
		if frames < 0:
			frames = int(pcm["frames"])
	if frames <= 0:
		return {}
	var stream_seconds := float(frames) / SAMPLE_RATE
	var body_end_seconds := part.get_body_end_seconds(stream_seconds)
	return {
		"frames": frames,
		"stream_seconds": stream_seconds,
		"body_end_seconds": body_end_seconds,
		"loop_start_frame": int(round(part.loop_start_seconds * SAMPLE_RATE)),
		"body_end_frame": int(round(body_end_seconds * SAMPLE_RATE)),
	}


func _acquire_voice(data: PackedFloat32Array, frames: int, source_start: int, timeline_start: int, layer_id: String, gen: int, fade_frames: int) -> void:
	if source_start >= frames:
		return
	var v: Voice = null
	for cand in _pool:
		if not cand.active:
			v = cand
			break
	if v == null:
		# 池满兜底：优先抢占非当前段 gen 的最早结束 voice，避免抢走正在播的主声部
		v = null
		for cand in _pool:
			if cand.owner_gen != _current_gen and (v == null or cand.timeline_end < v.timeline_end):
				v = cand
		if v == null:
			v = _pool[0]
			for cand in _pool:
				if cand.timeline_end < v.timeline_end:
					v = cand
		push_warning("BgmDirector: voice 池已满，抢占一个正在播放的 voice")
		_active.erase(v)
	v.active = true
	v.data = data
	v.layer_id = layer_id
	v.owner_gen = gen
	v.source_start = source_start
	v.timeline_start = timeline_start
	v.timeline_end = timeline_start + (frames - source_start)
	if fade_frames > 0:
		v.fade_from = 0.0
		v.fade_to = 1.0
		v.fade_start = timeline_start
		v.fade_end = timeline_start + fade_frames
	else:
		v.fade_from = 1.0
		v.fade_to = 1.0
		v.fade_start = 0
		v.fade_end = 0
	_active.append(v)


func _spawn_section_voices(part: MusicPart, timeline_start: int, source_start: int, gen: int, fade_frames: int) -> void:
	for layer in part.layers:
		if layer == null or layer.pcm_path.is_empty():
			continue
		var pcm := _load_wav_float32(layer.pcm_path)
		if pcm.is_empty():
			continue
		_acquire_voice(pcm["data"], int(pcm["frames"]), source_start, timeline_start, String(layer.layer_id), gen, fade_frames)


func _release_finished(frame_end: int) -> void:
	for i in range(_active.size() - 1, -1, -1):
		if _active[i].timeline_end <= frame_end:
			_active[i].active = false
			_active.remove_at(i)


func _clear_all_voices() -> void:
	_active.clear()
	for v in _pool:
		v.active = false


func _stop_gen_voices(gen: int) -> void:
	for i in range(_active.size() - 1, -1, -1):
		if _active[i].owner_gen == gen:
			_active[i].active = false
			_active.remove_at(i)


func _voice_fade_value(v: Voice, frame: int) -> float:
	if v.fade_end > v.fade_start:
		var t := clampf(float(frame - v.fade_start) / float(v.fade_end - v.fade_start), 0.0, 1.0)
		return v.fade_from + (v.fade_to - v.fade_from) * t
	return v.fade_to


func _start_voice_fade(v: Voice, start_frame: int, end_frame: int, target: float) -> void:
	v.fade_from = _voice_fade_value(v, start_frame)
	v.fade_to = target
	v.fade_start = start_frame
	v.fade_end = maxi(end_frame, start_frame + 1)


func _compute_next_boundary(part: MusicPart, timeline_start: int, source_start: int, measure: Dictionary) -> int:
	if part.play_mode == MusicPart.PlayMode.LOOP:
		return timeline_start + (int(measure["body_end_frame"]) - source_start)
	return timeline_start + (int(measure["frames"]) - source_start)


func _do_boundary(frame: int) -> void:
	if _current_part == null:
		return
	if _current_part.play_mode == MusicPart.PlayMode.LOOP:
		if _pending_section != null:
			# 已有待提交的换段转场（含 overlap/fade 窗口跨过旧段循环边界）：
			# 不再给旧段起新的循环 voice，旧主 voice 自然播到尾音结束，commit 时再处理。
			_next_boundary_frame = INF_FRAME
			return
		_spawn_section_voices(_current_part, frame, _current_loop_start_frame, _current_gen, 0)
		_primary_started_timeline = frame
		_primary_source_start = _current_loop_start_frame
		_next_boundary_frame = frame + (_current_body_end_frame - _current_loop_start_frame)
	else:
		_next_boundary_frame = INF_FRAME
		if not _transition_waiting and _pending_trigger_frame >= INF_FRAME and _pending_commit_frame >= INF_FRAME:
			_playing = false


func _prepare_target_layers(section: MusicSection) -> void:
	if section == null or section.parts.is_empty():
		return
	for layer in section.parts[0].layers:
		if layer == null:
			continue
		var key := String(layer.layer_id)
		var db := float(_desired_layer_db.get(key, layer.volume_db))
		var target := db_to_linear(db)
		_layer_gain_target[key] = target
		if not _layer_gain_current.has(key):
			_layer_gain_current[key] = target
			_layer_ramp_step[key] = 0.0
		elif float(_layer_ramp_step.get(key, 0.0)) == 0.0 and not is_equal_approx(float(_layer_gain_current[key]), target):
			# 目标段同 id 层使用不同的默认/缓存音量时，切段后应生效（旧实现每次重建 sync 音量）
			_layer_gain_current[key] = target


func _prepare_section_layers_for_start(part: MusicPart) -> void:
	_layer_gain_current.clear()
	_layer_gain_target.clear()
	_layer_ramp_step.clear()
	for layer in part.layers:
		if layer == null:
			continue
		var key := String(layer.layer_id)
		var db := float(_desired_layer_db.get(key, layer.volume_db))
		var lin := db_to_linear(db)
		_layer_gain_current[key] = lin
		_layer_gain_target[key] = lin
		_layer_ramp_step[key] = 0.0


func _trigger_crossfade(frame: int, overlap_frames: int, fade_frames: int) -> void:
	var target := _pending_section
	if target == null or target.parts.is_empty():
		return
	_prepare_target_layers(target)
	var envelope := 0
	if fade_frames > 0:
		envelope = mini(fade_frames, overlap_frames)
		if fade_frames > overlap_frames:
			push_warning("BgmDirector: fade_seconds > overlap_seconds，按 overlap 截断")
	var gen := _pending_new_gen
	if gen == 0:
		gen = _next_gen_id()
		_pending_new_gen = gen
	_spawn_section_voices(target.parts[0], frame, 0, gen, envelope)
	_pending_target_triggered = true
	_pending_target_start_frame = frame
	if envelope > 0:
		for v in _active:
			if v.owner_gen == _current_gen and v.active:
				_start_voice_fade(v, frame, frame + envelope, 0.0)


func _do_pending_trigger(frame: int) -> void:
	if _pending_section == null:
		return
	if _pending_overlap_frames > 0:
		_trigger_crossfade(frame, _pending_overlap_frames, _pending_fade_frames)
	elif _pending_fade_frames > 0:
		for v in _active:
			if v.owner_gen == _current_gen and v.active:
				_start_voice_fade(v, frame, _pending_boundary_frame, 0.0)


func _set_current_section_state(section: MusicSection, part: MusicPart, measure: Dictionary) -> void:
	_current_section = section
	_current_part = part
	_current_stream_length_frames = int(measure["frames"])
	_current_stream_length_seconds = float(measure["stream_seconds"])
	_current_body_end_seconds = float(measure["body_end_seconds"])
	_current_body_end_frame = int(measure["body_end_frame"])
	_current_loop_start_seconds = part.loop_start_seconds
	_current_loop_start_frame = int(measure["loop_start_frame"])


func _retain_only_tail_old_gen(gen: int, frame: int) -> void:
	for i in range(_active.size() - 1, -1, -1):
		var v := _active[i]
		if v.owner_gen != gen:
			continue
		var source_pos := v.source_start + (frame - v.timeline_start)
		var in_tail := v.timeline_end <= frame or (_current_body_end_frame > 0 and source_pos >= _current_body_end_frame - 1)
		if not in_tail:
			v.active = false
			_active.remove_at(i)


func _do_pending_commit(frame: int) -> void:
	var target := _pending_section
	if target == null or target.parts.is_empty():
		return
	var part := target.parts[0]
	var measure := _measure_part(part)
	if measure.is_empty():
		return
	var old_section := _current_section
	var old_gen := _current_gen
	var target_gen := _pending_new_gen if _pending_new_gen != 0 else _next_gen_id()
	var overlap := _pending_overlap_frames
	var fade := _pending_fade_frames
	var target_start_timeline := frame
	# 普通边界切换（A→B 等）也必须初始化目标段的 layer 增益状态；
	# 否则旧段没有的层（例如 A 没有 drums，B 有 drums）不会出现在 _layer_gain_current 中，
	# 混音时会退回默认 1.0，之后 set_layer_volume("drums", -80) 也会因 key 缺失被忽略。
	_prepare_target_layers(target)

	if overlap > 0:
		target_start_timeline = _pending_target_start_frame
		if fade > 0:
			_stop_gen_voices(old_gen)
		else:
			# 只有 commit 时已经在尾音区的旧 voice 才保留；非边界处手工/钳制 overlap 的旧本体 voice 必须停止
			_retain_only_tail_old_gen(old_gen, frame)
	elif fade > 0:
		_stop_gen_voices(old_gen)
		_spawn_section_voices(part, frame, 0, target_gen, fade)
	else:
		var old_primary_pos := _primary_source_start + (frame - _primary_started_timeline)
		var old_at_body_end := _current_part != null and _current_part.play_mode == MusicPart.PlayMode.LOOP and absi(old_primary_pos - _current_body_end_frame) <= 1
		if not old_at_body_end:
			_stop_gen_voices(old_gen)
		_spawn_section_voices(part, frame, 0, target_gen, 0)

	if old_section != null:
		section_ended.emit(old_section)
	_set_current_section_state(target, part, measure)
	_current_gen = target_gen
	_primary_started_timeline = target_start_timeline
	_primary_source_start = 0
	_next_boundary_frame = _compute_next_boundary(part, target_start_timeline, 0, measure)

	_transition_waiting = false
	_pending_section = null
	_pending_new_gen = 0
	_pending_boundary_frame = INF_FRAME
	_pending_trigger_frame = INF_FRAME
	_pending_commit_frame = INF_FRAME
	_pending_overlap_frames = 0
	_pending_fade_frames = 0
	_pending_target_triggered = false
	section_started.emit(target)
	transition_finished.emit(target)


func _schedule_until(frame_end: int) -> void:
	while true:
		var next_frame := _next_boundary_frame
		if _pending_trigger_frame < next_frame:
			next_frame = _pending_trigger_frame
		if _pending_commit_frame < next_frame:
			next_frame = _pending_commit_frame
		if next_frame >= frame_end or next_frame >= INF_FRAME:
			break
		if _pending_trigger_frame == next_frame:
			_pending_trigger_frame = INF_FRAME
			_do_pending_trigger(next_frame)
		if _pending_commit_frame == next_frame:
			_pending_commit_frame = INF_FRAME
			_do_pending_commit(next_frame)
		if _next_boundary_frame == next_frame:
			_do_boundary(next_frame)


# ==================== 混音 ====================

func _advance_layer_gains(frames: int) -> Dictionary:
	var ramps := {}
	for key in _layer_gain_current.keys():
		var g0: float = _layer_gain_current[key]
		var g1 := g0
		var step: float = _layer_ramp_step.get(key, 0.0)
		if step != 0.0:
			var target: float = _layer_gain_target.get(key, g0)
			g1 = g0 + step * float(frames)
			if (step > 0.0 and g1 >= target) or (step < 0.0 and g1 <= target):
				g1 = target
				_layer_ramp_step[key] = 0.0
			_layer_gain_current[key] = g1
		ramps[key] = Vector2(g0, g1)
	return ramps


func _mix_chunk(start_frame: int, frames: int) -> PackedVector2Array:
	_schedule_until(start_frame + frames)
	var floats := _out_buf
	floats.resize(frames * 2)
	floats.fill(0.0)
	var frame_end := start_frame + frames
	var layer_ramps := _advance_layer_gains(frames)

	for v in _active:
		var f0 := maxi(start_frame, v.timeline_start)
		var f1 := mini(frame_end, v.timeline_end)
		if f1 <= f0:
			continue
		var src := v.data
		var src_i := (v.source_start + (f0 - v.timeline_start)) * 2
		var out_i := (f0 - start_frame) * 2
		var ramp: Vector2 = layer_ramps.get(v.layer_id, Vector2(1.0, 1.0))
		var has_fade := v.fade_end > v.fade_start or v.fade_to != 1.0
		if not has_fade and ramp.x == 1.0 and ramp.y == 1.0:
			var count := (f1 - f0) * 2
			for k in range(count):
				floats[out_i + k] += src[src_i + k]
		else:
			var local_start := f0 - start_frame
			var layer_dg := (ramp.y - ramp.x) / float(maxi(frames, 1))
			for fi in range(f1 - f0):
				var idx_in_chunk := local_start + fi
				var g := ramp.x + layer_dg * float(idx_in_chunk)
				if has_fade:
					var vf := v.fade_to
					if v.fade_end > v.fade_start:
						var t := clampf(float(start_frame + idx_in_chunk - v.fade_start) / float(v.fade_end - v.fade_start), 0.0, 1.0)
						vf = v.fade_from + (v.fade_to - v.fade_from) * t
					g *= vf
				var si := src_i + fi * 2
				var oi := out_i + fi * 2
				floats[oi] += src[si] * g
				floats[oi + 1] += src[si + 1] * g

	_release_finished(frame_end)

	if _stop_fade_active and frame_end >= _stop_fade_end_frame:
		_finish_stop_fade()

	var out := PackedVector2Array()
	out.resize(frames)
	for f in range(frames):
		out[f] = Vector2(floats[f * 2], floats[f * 2 + 1])
	return out


# ==================== Generator 生命周期 ====================

func _start_generator(prefill_only: bool = false) -> void:
	if _player == null:
		_gen = AudioStreamGenerator.new()
		_player = AudioStreamPlayer.new()
		_player.name = "TimelinePlayer"
		_player.bus = MUSIC_BUS
		add_child(_player)
	_player.stop()
	_gen.mix_rate = float(SAMPLE_RATE)
	_gen.buffer_length = BUFFER_LENGTH
	_player.stream = _gen
	_player.bus = MUSIC_BUS
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	_buffer_capacity = _playback.get_frames_available() if _playback != null else 0
	_generator_running = _playback != null
	if prefill_only:
		_prefill()


func _prefill() -> void:
	if _playback == null:
		return
	var guard := 0
	while guard < 16:
		var avail := _playback.get_frames_available()
		var queued := _buffer_capacity - avail
		var need := TARGET_BUFFER_FRAMES - queued
		if need <= 0 or avail <= 0:
			break
		var n := mini(mini(need, avail), CHUNK_FRAMES)
		var buf := _mix_chunk(_timeline_frame, n)
		_playback.push_buffer(buf)
		_timeline_frame += n
		guard += 1


func _shutdown_generator() -> void:
	if _player != null:
		_player.stop()
	_playback = null
	_buffer_capacity = 0
	_generator_running = false


func _process(_delta: float) -> void:
	if not _generator_running or _playback == null:
		return
	# 已停止 / ONCE 播完：把缓冲里剩余的淡出/静音播完再关掉 generator。
	var idle := not _playing and _active.is_empty() and not _stop_fade_active \
		and _pending_trigger_frame >= INF_FRAME and _pending_commit_frame >= INF_FRAME
	if idle:
		var queued := _buffer_capacity - _playback.get_frames_available()
		if queued <= 0:
			_shutdown_generator()
			return
		return

	var guard := 0
	while guard < 8:
		var avail := _playback.get_frames_available()
		var queued := _buffer_capacity - avail
		var need := TARGET_BUFFER_FRAMES - queued
		if need <= 0 or avail <= 0:
			break
		var n := mini(mini(need, avail), CHUNK_FRAMES)
		var buf := _mix_chunk(_timeline_frame, n)
		_playback.push_buffer(buf)
		_timeline_frame += n
		guard += 1


func _finish_stop_fade() -> void:
	_stop_fade_active = false
	_stop_fade_end_frame = INF_FRAME
	_playing = false
	_clear_all_voices()


# ==================== 公开 API ====================

func play_section(section: MusicSection, fade_in: float = 0.0) -> void:
	if not _validate_section(section):
		return
	if section.parts.size() > 1:
		push_warning("BgmDirector: 本期只播放第一个 Part")
	var part := section.parts[0]
	var measure := _measure_part(part)
	if measure.is_empty():
		push_warning("BgmDirector.play_section: 没有有效 layer")
		return

	_transition_token += 1
	_transition_waiting = false
	_clear_pending_scheduling()
	_stop_fade_active = false
	_stop_fade_end_frame = INF_FRAME

	if _current_section != null:
		section_ended.emit(_current_section)

	_shutdown_generator()
	_clear_all_voices()
	_timeline_frame = 0
	_prepare_section_layers_for_start(part)
	_set_current_section_state(section, part, measure)
	_current_gen = _next_gen_id()
	var fade_frames := int(round(fade_in * SAMPLE_RATE))
	_spawn_section_voices(part, 0, 0, _current_gen, fade_frames)
	_primary_started_timeline = 0
	_primary_source_start = 0
	_next_boundary_frame = _compute_next_boundary(part, 0, 0, measure)
	_playing = true
	_start_generator(true)
	section_started.emit(section)


func stop(fade_out: float = 0.0) -> void:
	_transition_token += 1
	_transition_waiting = false
	_clear_pending_scheduling()
	if _current_section != null:
		section_ended.emit(_current_section)
	_current_section = null
	_current_part = null
	_current_loop_start_seconds = 0.0
	_current_body_end_seconds = 0.0
	_current_stream_length_seconds = 0.0
	_current_loop_start_frame = 0
	_current_body_end_frame = 0
	_current_stream_length_frames = 0
	_next_boundary_frame = INF_FRAME

	if fade_out <= 0.0 or not _generator_running or _playback == null:
		_stop_fade_active = false
		_stop_fade_end_frame = INF_FRAME
		_playing = false
		_clear_all_voices()
		_shutdown_generator()
		return

	var fade_frames := maxi(int(round(fade_out * SAMPLE_RATE)), 1)
	var start := _timeline_frame
	var end := start + fade_frames
	for v in _active:
		if v.active:
			_start_voice_fade(v, start, end, 0.0)
	_stop_fade_end_frame = end
	_stop_fade_active = true


func _discard_pending_target_voices() -> void:
	if _pending_target_triggered and _pending_new_gen != 0 and _pending_new_gen != _current_gen:
		_stop_gen_voices(_pending_new_gen)
	_pending_target_triggered = false


func _clear_pending_scheduling() -> void:
	_discard_pending_target_voices()
	_pending_section = null
	_pending_new_gen = 0
	_pending_boundary_frame = INF_FRAME
	_pending_trigger_frame = INF_FRAME
	_pending_commit_frame = INF_FRAME
	_pending_overlap_frames = 0
	_pending_fade_frames = 0
	_pending_target_start_frame = 0


func set_layer_volume(layer_id: StringName, target_db: float, fade: float = 0.0) -> void:
	var key := String(layer_id)
	_desired_layer_db[key] = target_db
	var target := db_to_linear(target_db)
	_layer_gain_target[key] = target
	if not _layer_gain_current.has(key):
		return
	var current: float = _layer_gain_current[key]
	if fade <= 0.0:
		_layer_gain_current[key] = target
		_layer_ramp_step[key] = 0.0
		return
	var frames := maxi(int(round(fade * SAMPLE_RATE)), 1)
	_layer_ramp_step[key] = (target - current) / float(frames)


func reset_layer_volumes() -> void:
	_desired_layer_db.clear()
	if _current_part != null:
		for layer in _current_part.layers:
			if layer == null:
				continue
			var key := String(layer.layer_id)
			var lin := db_to_linear(layer.volume_db)
			_layer_gain_current[key] = lin
			_layer_gain_target[key] = lin
			_layer_ramp_step[key] = 0.0


func get_current_section() -> MusicSection:
	return _current_section


func _heard_timeline_frame() -> int:
	if not _generator_running or _playback == null:
		return _timeline_frame
	var queued := _buffer_capacity - _playback.get_frames_available()
	return _timeline_frame - maxi(queued, 0)


func get_current_playback_position() -> float:
	if _current_part == null:
		return 0.0
	var heard := _heard_timeline_frame()
	var pos := 0
	if _current_part.play_mode == MusicPart.PlayMode.LOOP and _primary_started_timeline > 0 and heard < _primary_started_timeline:
		# 混音领先缓冲：新循环 voice 已排入时间轴但听感还在上一轮末尾，按上一轮尾音位置显示
		pos = _current_body_end_frame - (_primary_started_timeline - heard)
	else:
		pos = _primary_source_start + (heard - _primary_started_timeline)
	if _current_stream_length_frames > 0:
		pos = clampi(pos, 0, _current_stream_length_frames)
	return float(pos) / SAMPLE_RATE


func get_current_loop_start() -> float:
	return _current_loop_start_seconds


func get_current_stream_length() -> float:
	return _current_stream_length_seconds


func get_current_body_end() -> float:
	return _current_body_end_seconds


func get_current_loop_end() -> float:
	return _current_body_end_seconds


func get_current_loop_length() -> float:
	return maxf(_current_body_end_seconds - _current_loop_start_seconds, 0.0)


func get_layer_count() -> int:
	if _current_part == null:
		return 0
	return _current_part.layers.size()


func get_layer_volume(layer_id: StringName) -> float:
	var key := String(layer_id)
	if _current_part != null:
		for layer in _current_part.layers:
			if layer != null and String(layer.layer_id) == key:
				if _layer_gain_current.has(key):
					return linear_to_db(maxf(float(_layer_gain_current[key]), 0.0001))
				return layer.volume_db
	if _desired_layer_db.has(key):
		return float(_desired_layer_db[key])
	return 0.0


func is_playing() -> bool:
	return _playing


func is_transition_pending() -> bool:
	return _transition_waiting


func get_seconds_to_next_boundary(mode: MusicTransition.Mode, position: float) -> float:
	if mode == MusicTransition.Mode.IMMEDIATE:
		return 0.0
	if mode == MusicTransition.Mode.NEXT_BAR:
		var section := get_current_section()
		if section == null:
			return 0.0
		var bar := section.get_bar_seconds()
		if bar <= 0.0:
			return 0.0
		var anchor := 0.0
		if _current_part != null and _current_part.play_mode == MusicPart.PlayMode.LOOP and position >= _current_loop_start_seconds:
			anchor = _current_loop_start_seconds
		var rel := position - anchor
		if rel < 0.0:
			return maxf(bar - rel, 0.0)
		return maxf(bar - fmod(rel, bar), 0.0)
	if _current_part == null:
		return 0.0
	var stream_length := get_current_stream_length()
	if stream_length <= 0.0:
		return 0.0
	if _current_part.play_mode == MusicPart.PlayMode.ONCE:
		return maxf(stream_length - position, 0.0)
	var loop_start := get_current_loop_start()
	var body_end := get_current_body_end()
	var loop_body := body_end - loop_start
	if loop_body <= 0.0:
		return 0.0
	if position < loop_start:
		return maxf(body_end - position, 0.0)
	var remaining := loop_body - fmod(position - loop_start, loop_body)
	return 0.0 if remaining < BOUNDARY_EPSILON else remaining


func _compute_next_bar_timeline_frame() -> int:
	if _current_section == null or _current_part == null:
		return INF_FRAME
	var bar := _current_section.get_bar_seconds()
	if bar <= 0.0:
		return INF_FRAME
	var bar_frames := bar * SAMPLE_RATE
	var source_pos := float(_primary_source_start) + float(_timeline_frame - _primary_started_timeline)
	var anchor := 0.0
	if _current_part.play_mode == MusicPart.PlayMode.LOOP and source_pos >= float(_current_loop_start_frame):
		anchor = float(_current_loop_start_frame)
	var delta := source_pos - anchor
	var offset := bar_frames - fmod(delta, bar_frames)
	if offset <= 0.001:
		offset += bar_frames
	return _timeline_frame + maxi(int(round(offset)), 1)


func switch_section(section: MusicSection, mode: MusicTransition.Mode, overlap_seconds: float = 0.0, fade_seconds: float = 0.0) -> void:
	if not _validate_section(section):
		return
	_transition_token += 1
	var from_section := _current_section
	# 取消旧的待处理调度；若上一个目标段的 voice 已经起播，也要回收掉，避免泄漏继续播
	_discard_pending_target_voices()
	_pending_trigger_frame = INF_FRAME
	_pending_commit_frame = INF_FRAME
	_pending_overlap_frames = maxi(int(round(overlap_seconds * SAMPLE_RATE)), 0)
	_pending_fade_frames = maxi(int(round(fade_seconds * SAMPLE_RATE)), 0)
	_pending_section = section
	_pending_new_gen = _next_gen_id()
	_pending_target_triggered = false
	_pending_target_start_frame = 0
	_transition_waiting = true
	transition_started.emit(from_section, section)

	if mode == MusicTransition.Mode.IMMEDIATE or from_section == null or _current_part == null or not _playing or not _generator_running:
		_pending_overlap_frames = 0
		_pending_fade_frames = 0
		_finish_pending_transition()
		return

	var boundary := INF_FRAME
	if mode == MusicTransition.Mode.COMPLETE_LOOP:
		boundary = _next_boundary_frame
		if boundary >= INF_FRAME:
			_finish_pending_transition()
			return
	else:
		boundary = _compute_next_bar_timeline_frame()
	if boundary <= _timeline_frame:
		_finish_pending_transition()
		return

	_pending_boundary_frame = boundary
	if _pending_overlap_frames > 0:
		var trigger := boundary - _pending_overlap_frames
		if trigger < _timeline_frame:
			trigger = _timeline_frame
		_pending_trigger_frame = trigger
		_pending_commit_frame = trigger + _pending_overlap_frames
	else:
		if _pending_fade_frames > 0:
			var trigger := boundary - _pending_fade_frames
			if trigger < _timeline_frame:
				trigger = _timeline_frame
			_pending_trigger_frame = trigger
			_pending_fade_frames = maxi(boundary - trigger, 1)
		else:
			_pending_trigger_frame = INF_FRAME
		_pending_commit_frame = boundary


func _finish_pending_transition() -> void:
	if _pending_section == null:
		return
	_transition_token += 1
	_transition_waiting = false
	var target := _pending_section
	var overlap_frames := _pending_overlap_frames
	var fade_frames := _pending_fade_frames
	if overlap_frames > 0 and _current_section != null and _current_part != null:
		# 立即开始 crossfade，在 overlap 帧后 commit；期间 current_section 保持源段。
		var start := _timeline_frame
		_trigger_crossfade(start, overlap_frames, fade_frames)
		_pending_trigger_frame = INF_FRAME
		_pending_commit_frame = start + overlap_frames
		_pending_boundary_frame = _pending_commit_frame
		_pending_target_start_frame = start
		return
	# 无 overlap：立即硬切到目标段（fade_frames 作为淡入时长）
	_pending_trigger_frame = INF_FRAME
	_pending_commit_frame = INF_FRAME
	_pending_section = null
	_pending_overlap_frames = 0
	_pending_fade_frames = 0
	_force_switch_now(target, fade_frames)


func _force_switch_now(target: MusicSection, fade_frames: int) -> void:
	if target == null or target.parts.is_empty():
		return
	var part := target.parts[0]
	var measure := _measure_part(part)
	if measure.is_empty():
		return
	var old_section := _current_section
	if old_section != null:
		section_ended.emit(old_section)
	_shutdown_generator()
	_clear_all_voices()
	_stop_fade_active = false
	_stop_fade_end_frame = INF_FRAME
	_timeline_frame = 0
	_prepare_section_layers_for_start(part)
	_set_current_section_state(target, part, measure)
	_current_gen = _next_gen_id()
	_spawn_section_voices(part, 0, 0, _current_gen, fade_frames)
	_primary_started_timeline = 0
	_primary_source_start = 0
	_next_boundary_frame = _compute_next_boundary(part, 0, 0, measure)
	_playing = true
	_start_generator(true)
	section_started.emit(target)
	transition_finished.emit(target)


# ==================== 校验 ====================

func _validate_section(section: MusicSection) -> bool:
	if section == null:
		push_warning("BgmDirector: section 为空")
		return false
	if section.bpm <= 0.0:
		push_warning("BgmDirector: section.bpm 必须 > 0")
		return false
	if section.bar_beats <= 0:
		push_warning("BgmDirector: section.bar_beats 必须 > 0")
		return false
	if section.parts.is_empty():
		push_warning("BgmDirector: section 没有 parts")
		return false
	var part := section.parts[0]
	if part.layers.is_empty():
		push_warning("BgmDirector: part 没有 layers")
		return false

	var first_frames := -1
	for layer in part.layers:
		if layer == null or layer.pcm_path.is_empty():
			push_warning("BgmDirector: layer 或 pcm_path 为空")
			return false
		var pcm := _load_wav_float32(layer.pcm_path)
		if pcm.is_empty():
			return false
		var frames := int(pcm["frames"])
		if first_frames < 0:
			first_frames = frames
		elif frames != first_frames:
			push_warning("BgmDirector: 多层 PCM 帧数不一致")
			return false
	if first_frames <= 0:
		return false

	var stream_seconds := float(first_frames) / SAMPLE_RATE
	if part.body_end_seconds < 0.0 or part.body_end_seconds > stream_seconds + 0.02:
		push_warning("BgmDirector: body_end_seconds 超出范围")
		return false
	var body_end := part.get_body_end_seconds(stream_seconds)
	if part.loop_start_seconds < 0.0 or part.loop_start_seconds >= body_end:
		push_warning("BgmDirector: loop_start_seconds 超出范围")
		return false
	if part.body_end_seconds > 0.0 and part.play_mode == MusicPart.PlayMode.LOOP:
		var loop_start_frame := int(round(part.loop_start_seconds * SAMPLE_RATE))
		var body_end_frame := int(round(body_end * SAMPLE_RATE))
		if loop_start_frame >= body_end_frame:
			push_warning("BgmDirector: 循环体长度 <= 0")
			return false
		var bar := section.get_bar_seconds()
		if bar > 0.0:
			if part.loop_start_seconds > 0.0:
				var rem := fmod(part.loop_start_seconds, bar)
				if rem > 0.02 and (bar - rem) > 0.02:
					push_warning("BgmDirector: loop_start_seconds 不在小节边界（NEXT_BAR 以 loop_start 为基准）")
			var loop_body := body_end - part.loop_start_seconds
			var rem_body := fmod(loop_body, bar)
			if rem_body > 0.02 and (bar - rem_body) > 0.02:
				push_warning("BgmDirector: 循环体长度不在整小节边界")
	return true
