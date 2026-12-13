extends Node

# 通用 BGM 播放层（autoload BgmDirector）。
# Task 3：Section 第一个 Part 的播放、原生循环、分层音量。
# 段落切换在 Task 4 补；本文件先保留切换所需的字段接缝。

const MUSIC_BUS := "Music"

signal section_started(section: MusicSection)
signal section_ended(section: MusicSection)
signal transition_started(from_section: MusicSection, to_section: MusicSection)
signal transition_finished(to_section: MusicSection)

var _current_player: AudioStreamPlayer
var _next_player: AudioStreamPlayer
var _current_section: MusicSection
var _current_part: MusicPart
var _current_loop_start: float = 0.0
var _current_layer_index: Dictionary = {}
var _desired_layer_db: Dictionary = {}
var _fade_tween: Tween
var _layer_tweens: Dictionary = {}
var _pending_section: MusicSection
var _pending_overlap: float = 0.0
var _pending_fade: float = 0.0
var _transition_token: int = 0


func _ready() -> void:
	_ensure_music_bus()
	_current_player = _create_player("Current")
	_next_player = _create_player("Next")


func _create_player(player_name: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = player_name
	player.bus = MUSIC_BUS
	add_child(player)
	return player


func _ensure_music_bus() -> void:
	var index := AudioServer.get_bus_index(MUSIC_BUS)
	if index == -1:
		index = AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, MUSIC_BUS)
		AudioServer.set_bus_send(index, "Master")

	# 已存在 Music 总线但没有 limiter 时补一个。
	var has_limiter := false
	for effect_index in range(AudioServer.get_bus_effect_count(index)):
		if AudioServer.get_bus_effect(index, effect_index) is AudioEffectHardLimiter:
			has_limiter = true
			break

	if has_limiter:
		return

	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	limiter.pre_gain_db = 0.0
	limiter.release = 0.1
	AudioServer.add_bus_effect(index, limiter)


func play_section(section: MusicSection, fade_in: float = 0.0) -> void:
	if section == null:
		push_warning("BgmDirector.play_section: section 为空")
		return
	if section.parts.is_empty():
		push_warning("BgmDirector.play_section: section 没有 parts")
		return
	if section.parts.size() > 1:
		push_warning("BgmDirector: 本期只播放第一个 Part")

	_transition_token += 1
	_pending_section = null
	if _current_section != null:
		section_ended.emit(_current_section)

	var part := section.parts[0]
	var stream := _build_stream(part)
	if stream == null:
		push_warning("BgmDirector.play_section: 没有有效 layer")
		return

	_kill_fade_tween()
	_kill_layer_tweens()
	_current_player.stop()
	_current_player.stream = stream
	_current_player.volume_db = -80.0 if fade_in > 0.0 else 0.0
	_current_player.play()

	if fade_in > 0.0:
		_fade_tween = create_tween()
		_fade_tween.tween_property(_current_player, "volume_db", 0.0, fade_in)

	_current_section = section
	_current_part = part
	_current_loop_start = part.loop_start_seconds
	section_started.emit(section)


func stop(fade_out: float = 0.0) -> void:
	_transition_token += 1
	_pending_section = null
	if _current_section != null:
		section_ended.emit(_current_section)
	_kill_fade_tween()
	_kill_layer_tweens()
	if fade_out > 0.0 and _current_player != null and _current_player.playing:
		var tween := create_tween()
		tween.tween_property(_current_player, "volume_db", -80.0, fade_out)
		tween.tween_callback(_stop_players_and_reset)
		_fade_tween = tween
	else:
		_stop_players_and_reset()

	_current_section = null
	_current_part = null
	_current_loop_start = 0.0


func _stop_players_and_reset() -> void:
	if _current_player != null:
		_current_player.stop()
		_current_player.volume_db = 0.0
	if _next_player != null:
		_next_player.stop()
		_next_player.volume_db = 0.0


func set_layer_volume(layer_id: StringName, target_db: float, fade: float = 0.0) -> void:
	var key := String(layer_id)
	_desired_layer_db[key] = target_db

	if _current_player == null or not (_current_player.stream is AudioStreamSynchronized):
		return
	if not _current_layer_index.has(key):
		return

	var sync := _current_player.stream as AudioStreamSynchronized
	var index: int = _current_layer_index[key]
	_kill_layer_tween(key)

	if fade <= 0.0:
		sync.set_sync_stream_volume(index, target_db)
		return

	var from_db := sync.get_sync_stream_volume(index)
	var tween := create_tween()
	tween.tween_method(
		func(db: float) -> void: sync.set_sync_stream_volume(index, db),
		from_db,
		target_db,
		fade
	)
	_layer_tweens[key] = tween


func reset_layer_volumes() -> void:
	_desired_layer_db.clear()


func get_current_section() -> MusicSection:
	return _current_section


func get_current_playback_position() -> float:
	if _current_player == null:
		return 0.0
	return _current_player.get_playback_position()


func get_current_loop_start() -> float:
	return _current_loop_start


func get_current_stream_length() -> float:
	if _current_player == null or _current_player.stream == null:
		return 0.0
	return _current_player.stream.get_length()


func get_current_loop_length() -> float:
	return maxf(get_current_stream_length() - get_current_loop_start(), 0.0)


func get_layer_count() -> int:
	if _current_part == null:
		return 0
	return _current_part.layers.size()


func get_layer_volume(layer_id: StringName) -> float:
	var key := String(layer_id)
	if _current_player != null and _current_player.stream is AudioStreamSynchronized:
		var sync := _current_player.stream as AudioStreamSynchronized
		if _current_layer_index.has(key):
			return sync.get_sync_stream_volume(_current_layer_index[key])

	if _desired_layer_db.has(key):
		return float(_desired_layer_db[key])

	if _current_part != null:
		for layer in _current_part.layers:
			if layer != null and String(layer.layer_id) == key:
				return layer.volume_db
	return 0.0


func is_playing() -> bool:
	return _current_player != null and _current_player.playing


func is_transition_pending() -> bool:
	return _pending_section != null


func get_seconds_to_next_boundary(mode: MusicTransition.Mode, position: float) -> float:
	if mode == MusicTransition.Mode.IMMEDIATE:
		return 0.0

	position = maxf(position, 0.0)

	if mode == MusicTransition.Mode.NEXT_BAR:
		var section := get_current_section()
		if section == null:
			return 0.0
		var bar := section.get_bar_seconds()
		if bar <= 0.0:
			return 0.0
		return maxf(bar - fmod(position, bar), 0.0)

	if _current_part == null:
		return 0.0

	var length := get_current_stream_length()
	if length <= 0.0:
		return 0.0

	if _current_part.play_mode == MusicPart.PlayMode.ONCE:
		return maxf(length - position, 0.0)

	var loop_start := get_current_loop_start()
	if position < loop_start:
		return maxf(length - position, 0.0)

	var loop_body := length - loop_start
	if loop_body <= 0.0:
		return 0.0

	var remaining := loop_body - fmod(position - loop_start, loop_body)
	return 0.0 if remaining < 0.02 else remaining


func switch_section(section: MusicSection, mode: MusicTransition.Mode, overlap_seconds: float = 0.0, fade_seconds: float = 0.0) -> void:
	if section == null:
		push_warning("BgmDirector.switch_section: section 为空")
		return

	_transition_token += 1
	var token := _transition_token
	_pending_section = section
	_pending_overlap = overlap_seconds
	_pending_fade = fade_seconds
	transition_started.emit(get_current_section(), section)

	if mode == MusicTransition.Mode.IMMEDIATE or get_current_section() == null:
		_finish_pending_transition()
		return

	var position := get_current_playback_position()
	position += AudioServer.get_time_since_last_mix()
	position -= AudioServer.get_output_latency()
	position = maxf(position, 0.0)

	var remaining := get_seconds_to_next_boundary(mode, position)
	if overlap_seconds > 0.0:
		remaining = maxf(remaining - overlap_seconds, 0.0)

	if remaining <= 0.0:
		_finish_pending_transition()
		return

	await get_tree().create_timer(remaining).timeout
	if token != _transition_token:
		return
	_finish_pending_transition()


func _finish_pending_transition() -> void:
	if _pending_section == null:
		return

	var target := _pending_section
	var overlap := _pending_overlap
	var fade := _pending_fade
	_pending_section = null
	_transition_token += 1

	if overlap > 0.0:
		_crossfade_to(target, overlap)
	else:
		play_section(target, fade)
		transition_finished.emit(target)


func _crossfade_to(target: MusicSection, duration: float) -> void:
	if _current_player == null or _next_player == null:
		return
	if target.parts.is_empty():
		return

	var part := target.parts[0]
	var stream := _build_stream(part)
	if stream == null:
		return

	_next_player.stream = stream
	_next_player.volume_db = -80.0
	_next_player.play()

	_current_section = target
	_current_part = part
	_current_loop_start = part.loop_start_seconds

	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(_current_player, "volume_db", -80.0, duration)
	tween.tween_property(_next_player, "volume_db", 0.0, duration)
	await tween.finished

	_current_player.stop()
	_current_player.volume_db = 0.0
	var previous := _current_player
	_current_player = _next_player
	_next_player = previous
	transition_finished.emit(target)


func _build_stream(part: MusicPart) -> AudioStream:
	var valid_layers: Array[MusicLayer] = []
	for layer in part.layers:
		if layer == null or layer.stream == null:
			push_warning("BgmDirector: layer 或 stream 为空，跳过")
			continue
		valid_layers.append(layer)

	if valid_layers.is_empty():
		return null

	_current_layer_index.clear()
	for index in range(valid_layers.size()):
		var layer := valid_layers[index]
		_configure_stream(layer.stream, part)
		_current_layer_index[String(layer.layer_id)] = index

	if valid_layers.size() == 1:
		return valid_layers[0].stream

	var sync := AudioStreamSynchronized.new()
	sync.stream_count = valid_layers.size()
	for index in range(valid_layers.size()):
		var layer := valid_layers[index]
		sync.set_sync_stream(index, layer.stream)
		var key := String(layer.layer_id)
		var volume := float(_desired_layer_db.get(key, layer.volume_db))
		sync.set_sync_stream_volume(index, volume)
	return sync


func _configure_stream(stream: AudioStream, part: MusicPart) -> void:
	var ogg := stream as AudioStreamOggVorbis
	if ogg == null:
		return

	if part.play_mode == MusicPart.PlayMode.LOOP:
		ogg.loop = true
		ogg.loop_offset = part.loop_start_seconds
		ogg.beat_count = 0
	else:
		ogg.loop = false


func _kill_fade_tween() -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = null


func _kill_layer_tweens() -> void:
	for key in _layer_tweens.keys():
		var tween: Tween = _layer_tweens[key]
		if tween != null and tween.is_valid():
			tween.kill()
	_layer_tweens.clear()


func _kill_layer_tween(layer_key: String) -> void:
	if not _layer_tweens.has(layer_key):
		return
	var tween: Tween = _layer_tweens[layer_key]
	if tween != null and tween.is_valid():
		tween.kill()
	_layer_tweens.erase(layer_key)
