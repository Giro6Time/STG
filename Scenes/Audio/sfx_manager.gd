class_name GameSfxManager
extends Node

@export var sfx_events: Array[AudioSfxEvent] = []
@export var initial_sfx_pool_size: int = 12
@export var initial_sfx_2d_pool_size: int = 24

var _sfx_by_name: Dictionary = {}
var _sfx_by_id: Dictionary = {}
var _free_sfx_players: Array[AudioStreamPlayer] = []
var _free_sfx_2d_players: Array[AudioStreamPlayer2D] = []
var _active_sfx_players: Dictionary = {}
var _active_sfx_by_event: Dictionary = {}
var _played_sfx_frame_by_event: Dictionary = {}


# 建立音效池和配置索引，Autoload 初始化后即可被玩法脚本调用。
func _ready() -> void:
	_rebuild_config_index()
	_warmup_sfx_pool()


# 每帧同步跟随目标的位置，并清理已经失效的绑定。
func _process(_delta: float) -> void:
	for player in _active_sfx_players.keys().duplicate():
		var state: Dictionary = _active_sfx_players[player]
		var follow_target: Node2D = state.get("follow_target") as Node2D
		if follow_target == null:
			continue
		if not is_instance_valid(follow_target):
			_stop_sfx_player(player)
			continue

		if player is AudioStreamPlayer2D:
			(player as AudioStreamPlayer2D).global_position = follow_target.global_position


# 重新扫描 Inspector 中配置的音效资源。
func rebuild_config_index() -> void:
	_rebuild_config_index()


# 播放普通音效，适合 UI 或不需要空间定位的声音。
func play_sfx(event_name: String, options: Dictionary = {}) -> Node:
	return _play_sfx_internal(event_name, options)


# 通过数字 id 播放音效，适合调用侧使用 enum。
func play_sfx_id(event_id: int, options: Dictionary = {}) -> Node:
	var event: AudioSfxEvent = _sfx_by_id.get(event_id) as AudioSfxEvent
	if event == null:
		push_warning("SFX event id not found: %d" % event_id)
		return null

	return _play_sfx_internal(event.event_name, options)


# 在世界坐标播放 2D 音效，用于子弹、命中、爆炸等空间声音。
func play_sfx_at(event_name: String, global_position: Vector2, options: Dictionary = {}) -> Node:
	options = options.duplicate()
	options["position"] = global_position
	options["use_2d_player"] = true
	return _play_sfx_internal(event_name, options)


# 通过数字 id 在世界坐标播放 2D 音效。
func play_sfx_id_at(event_id: int, global_position: Vector2, options: Dictionary = {}) -> Node:
	var event: AudioSfxEvent = _sfx_by_id.get(event_id) as AudioSfxEvent
	if event == null:
		push_warning("SFX event id not found: %d" % event_id)
		return null

	return play_sfx_at(event.event_name, global_position, options)


# 播放会跟随目标移动的 2D 音效，目标失效后会自动停止并回收播放器。
func play_sfx_follow(event_name: String, follow_target: Node2D, options: Dictionary = {}) -> Node:
	options = options.duplicate()
	options["follow_target"] = follow_target
	options["use_2d_player"] = true
	if follow_target != null:
		options["position"] = follow_target.global_position

	return _play_sfx_internal(event_name, options)


# 通过数字 id 播放跟随场景对象移动的 2D 音效。
func play_sfx_id_follow(event_id: int, follow_target: Node2D, options: Dictionary = {}) -> Node:
	var event: AudioSfxEvent = _sfx_by_id.get(event_id) as AudioSfxEvent
	if event == null:
		push_warning("SFX event id not found: %d" % event_id)
		return null

	return play_sfx_follow(event.event_name, follow_target, options)


# 停止指定音效播放器，通常用于手动结束循环音效。
func stop_sfx(player: Node) -> void:
	_stop_sfx_player(player)


# 停止某个事件名下所有正在播放的音效。
func stop_sfx_by_event(event_name: String) -> void:
	var players: Array = _active_sfx_by_event.get(event_name, []).duplicate()
	for player in players:
		_stop_sfx_player(player)


# 音效内部播放入口，统一处理池化、打断、每帧限制、循环和跟随目标。
func _play_sfx_internal(event_name: String, options: Dictionary) -> Node:
	var event: AudioSfxEvent = _sfx_by_name.get(event_name) as AudioSfxEvent
	if event == null:
		push_warning("SFX event not found: %s" % event_name)
		return null

	if event.once_per_frame:
		var current_frame: int = Engine.get_process_frames()
		if _played_sfx_frame_by_event.get(event_name, -1) == current_frame:
			return null
		_played_sfx_frame_by_event[event_name] = current_frame

	if event.same_event_policy == AudioSfxEvent.SameEventPolicy.INTERRUPT_PREVIOUS:
		stop_sfx_by_event(event_name)

	var active_count: int = (_active_sfx_by_event.get(event_name, []) as Array).size()
	if event.max_instances > 0 and active_count >= event.max_instances:
		return null

	var use_2d_player: bool = bool(options.get("use_2d_player", event.use_2d_player))
	var player: Node = _take_sfx_player(use_2d_player)
	if player == null:
		return null

	_setup_sfx_player(player, event, options)
	_register_active_sfx_player(player, event, options)

	if player is AudioStreamPlayer2D:
		(player as AudioStreamPlayer2D).play()
	elif player is AudioStreamPlayer:
		(player as AudioStreamPlayer).play()

	return player


# 根据配置创建普通或 2D 播放器。
func _take_sfx_player(use_2d_player: bool) -> Node:
	if use_2d_player:
		if _free_sfx_2d_players.is_empty():
			_free_sfx_2d_players.append(_create_sfx_2d_player())
		return _free_sfx_2d_players.pop_back()

	if _free_sfx_players.is_empty():
		_free_sfx_players.append(_create_sfx_player())
	return _free_sfx_players.pop_back()


# 写入音效播放参数，调用侧 options 可以临时覆盖音量、音调和总线。
func _setup_sfx_player(player: Node, event: AudioSfxEvent, options: Dictionary) -> void:
	var volume_db: float = float(options.get("volume_db", event.volume_db))
	var pitch_scale: float = float(options.get("pitch_scale", event.pitch_scale))
	var bus: StringName = StringName(options.get("bus", event.bus))
	var position: Vector2 = options.get("position", Vector2.ZERO) as Vector2

	if player is AudioStreamPlayer2D:
		var player_2d: AudioStreamPlayer2D = player as AudioStreamPlayer2D
		player_2d.stream = event.stream
		player_2d.volume_db = volume_db
		player_2d.pitch_scale = pitch_scale
		player_2d.bus = bus
		player_2d.global_position = position
	elif player is AudioStreamPlayer:
		var plain_player: AudioStreamPlayer = player as AudioStreamPlayer
		plain_player.stream = event.stream
		plain_player.volume_db = volume_db
		plain_player.pitch_scale = pitch_scale
		plain_player.bus = bus


# 记录活跃音效状态，供完成回调、循环和跟随逻辑使用。
func _register_active_sfx_player(player: Node, event: AudioSfxEvent, options: Dictionary) -> void:
	var event_name: String = event.event_name
	var follow_target: Node2D = options.get("follow_target") as Node2D
	var state: Dictionary = {
		"event": event,
		"event_name": event_name,
		"follow_target": follow_target
	}
	_active_sfx_players[player] = state

	if not _active_sfx_by_event.has(event_name):
		_active_sfx_by_event[event_name] = []
	(_active_sfx_by_event[event_name] as Array).append(player)


# 音效自然播放完成时，循环音效重新播放，否则放回对象池。
func _on_sfx_player_finished(player: Node) -> void:
	var state: Dictionary = _active_sfx_players.get(player, {})
	var event: AudioSfxEvent = state.get("event") as AudioSfxEvent
	if event != null and event.loop:
		if player is AudioStreamPlayer2D:
			(player as AudioStreamPlayer2D).play()
		elif player is AudioStreamPlayer:
			(player as AudioStreamPlayer).play()
		return

	_recycle_sfx_player(player)


# 停止并回收音效播放器。
func _stop_sfx_player(player: Node) -> void:
	if player == null:
		return
	if not _active_sfx_players.has(player):
		return

	if player is AudioStreamPlayer2D:
		(player as AudioStreamPlayer2D).stop()
	elif player is AudioStreamPlayer:
		(player as AudioStreamPlayer).stop()

	_recycle_sfx_player(player)


# 清理活跃索引并把播放器放回对应池。
func _recycle_sfx_player(player: Node) -> void:
	var state: Dictionary = _active_sfx_players.get(player, {})
	var event_name: String = state.get("event_name", "")

	if event_name != "" and _active_sfx_by_event.has(event_name):
		(_active_sfx_by_event[event_name] as Array).erase(player)

	_active_sfx_players.erase(player)

	if player is AudioStreamPlayer2D:
		var player_2d: AudioStreamPlayer2D = player as AudioStreamPlayer2D
		player_2d.stream = null
		player_2d.global_position = Vector2.ZERO
		_free_sfx_2d_players.append(player_2d)
	elif player is AudioStreamPlayer:
		var plain_player: AudioStreamPlayer = player as AudioStreamPlayer
		plain_player.stream = null
		_free_sfx_players.append(plain_player)


# 创建普通音效播放器，并绑定完成回调。
func _create_sfx_player() -> AudioStreamPlayer:
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.name = "SfxPlayer"
	add_child(player)
	player.finished.connect(_on_sfx_player_finished.bind(player))
	return player


# 创建 2D 音效播放器，并绑定完成回调。
func _create_sfx_2d_player() -> AudioStreamPlayer2D:
	var player: AudioStreamPlayer2D = AudioStreamPlayer2D.new()
	player.name = "SfxPlayer2D"
	add_child(player)
	player.finished.connect(_on_sfx_player_finished.bind(player))
	return player


# 预热音效池，减少首次弹幕密集播放时的节点创建。
func _warmup_sfx_pool() -> void:
	for _index in range(initial_sfx_pool_size):
		_free_sfx_players.append(_create_sfx_player())

	for _index in range(initial_sfx_2d_pool_size):
		_free_sfx_2d_players.append(_create_sfx_2d_player())


# 将 Inspector 配置转成字典索引，缺失或重复 id 会给出 warning。
func _rebuild_config_index() -> void:
	_sfx_by_name.clear()
	_sfx_by_id.clear()
	for event in sfx_events:
		if event == null:
			continue
		if not event.is_valid_event():
			push_warning("Invalid SFX event ignored.")
			continue
		if _sfx_by_name.has(event.event_name):
			push_warning("Duplicate SFX event overwritten: %s" % event.event_name)
		_sfx_by_name[event.event_name] = event
		if event.event_id >= 0:
			if _sfx_by_id.has(event.event_id):
				push_warning("Duplicate SFX event id overwritten: %d" % event.event_id)
			_sfx_by_id[event.event_id] = event
