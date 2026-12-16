class_name MusicFlowPlayer
extends Node

# Boss/关卡流程适配层：读取 MusicFlowConfig，把事件翻译成 BgmDirector 动作。
# 只做事件 -> 动作，不硬编码任何音乐段落名。

@export var config: MusicFlowConfig

var _current_state: StringName = &""
var _pending_state: StringName = &""
var _transitions_by_event: Dictionary = {}
var _layer_events_by_event: Dictionary = {}


func _ready() -> void:
	BgmDirector.transition_finished.connect(_on_transition_finished)


func start() -> void:
	if config == null:
		push_warning("MusicFlowPlayer.start: config 为空")
		return

	var initial := StringName(config.initial_state)
	var section := config.get_section(initial)
	if section == null:
		push_warning("MusicFlowPlayer.start: initial section 缺失")
		return

	_build_indexes()
	_pending_state = &""
	_current_state = initial
	BgmDirector.reset_layer_volumes()
	BgmDirector.play_section(section)


func stop(fade_out: float = 0.2) -> void:
	_pending_state = &""
	_current_state = &""
	BgmDirector.stop(fade_out)


func trigger(event: StringName) -> bool:
	if config == null:
		return false

	var key := String(event)

	# stop event 优先，且不受 pending 影响。
	var stop_fade := config.get_stop_fade(event)
	if stop_fade >= 0.0:
		_pending_state = &""
		_current_state = &""
		BgmDirector.stop(stop_fade)
		return true

	# 转场事件：pending 时拒绝；from_state 必须匹配。
	if _transitions_by_event.has(key):
		if BgmDirector.is_transition_pending():
			push_warning("MusicFlowPlayer: 转场 pending，忽略事件 %s" % key)
			return false
		for transition in _transitions_by_event[key]:
			if String(transition.from_state) != String(_current_state):
				continue
			var target := config.get_section(transition.to_state)
			if target == null:
				push_warning("MusicFlowPlayer: 目标 section 缺失 %s" % transition.to_state)
				return false
			_pending_state = StringName(transition.to_state)
			BgmDirector.switch_section(target, transition.mode, transition.overlap_seconds, transition.fade_seconds)
			return true
		push_warning("MusicFlowPlayer: 事件 %s 与当前 state 不匹配" % key)
		return false

	# 层事件：应用所有匹配项，不受 pending 影响。
	if _layer_events_by_event.has(key):
		for layer_event in _layer_events_by_event[key]:
			BgmDirector.set_layer_volume(layer_event.layer_id, layer_event.volume_db, layer_event.fade_seconds)
		return true

	push_warning("MusicFlowPlayer: 未知事件 %s" % key)
	return false


func get_current_state() -> StringName:
	return _current_state


func _on_transition_finished(_to: MusicSection) -> void:
	if _pending_state == &"":
		return
	_current_state = _pending_state
	_pending_state = &""


func _build_indexes() -> void:
	_transitions_by_event.clear()
	_layer_events_by_event.clear()
	if config == null:
		return

	for transition in config.transitions:
		var key := String(transition.event)
		if not _transitions_by_event.has(key):
			_transitions_by_event[key] = []
		_transitions_by_event[key].append(transition)

	for layer_event in config.layer_events:
		var key := String(layer_event.event)
		if not _layer_events_by_event.has(key):
			_layer_events_by_event[key] = []
		_layer_events_by_event[key].append(layer_event)
