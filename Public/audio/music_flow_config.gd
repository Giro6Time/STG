class_name MusicFlowConfig
extends Resource

# Boss/关卡的 BGM 流程配置：状态 -> Section、事件 -> 转场/层事件/停止。
@export var initial_state: StringName = &""
@export var states: Dictionary = {}
@export var transitions: Array[MusicTransition] = []
@export var layer_events: Array[MusicLayerEvent] = []
@export var stop_events: Dictionary = {}


# 兼容 .tres 里 String/StringName key 的差异。
func get_section(state: StringName) -> MusicSection:
	var target := String(state)
	for key in states.keys():
		if String(key) == target:
			return states[key] as MusicSection
	return null


# 不是 stop 事件时返回 -1。
func get_stop_fade(event: StringName) -> float:
	var target := String(event)
	for key in stop_events.keys():
		if String(key) == target:
			return float(stop_events[key])
	return -1.0
