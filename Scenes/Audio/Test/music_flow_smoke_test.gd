extends Node

# MusicFlowPlayer smoke test：start / trigger / pending / 层事件 / stop 事件 / 错误状态。

const FLOW_PATH := "res://data/audio/boss/eye_boss_flow.tres"
const PLAYER_SCRIPT := "res://Scenes/Audio/music_flow_player.gd"

var _failures: Array[String] = []
var _checks: int = 0
var _player: Node


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var script: Script = load(PLAYER_SCRIPT) as Script
	_check(script != null, "MusicFlowPlayer 脚本存在")
	if script == null:
		_finish()
		return

	var flow: MusicFlowConfig = load(FLOW_PATH) as MusicFlowConfig
	_check(flow != null, "eye_boss_flow.tres 可以加载")
	if flow == null:
		_finish()
		return

	_player = script.new()
	_check(_player != null, "MusicFlowPlayer 可以实例化")
	if _player == null:
		_finish()
		return

	add_child(_player)
	_player.config = flow

	for method in ["start", "stop", "trigger", "get_current_state"]:
		_check(_player.has_method(method), "MusicFlowPlayer.%s 存在" % method)
	if not _player.has_method("start"):
		_finish()
		return

	_player.start()
	_check(String(_player.get_current_state()) == "intro", "start 后 state = intro")

	# 正确状态的转场。
	_check(_player.trigger(&"battle_start"), "intro 触发 battle_start 返回 true")
	_check(String(_player.get_current_state()) == "intro", "pending 时 state 仍为 intro")
	_check(_player.trigger(&"battle_start") == false, "pending 时重复转场返回 false")

	BgmDirector._finish_pending_transition()
	_check(String(_player.get_current_state()) == "battle", "finish 后 state = battle")

	# battle 状态下再触发 intro->battle 是错误状态。
	_check(_player.trigger(&"battle_start") == false, "错误 from_state 返回 false")

	# 层事件（配置 fade 1.0s，等待淡出完成）。
	_check(_player.trigger(&"drums_off"), "drums_off 返回 true")
	await get_tree().create_timer(1.5).timeout
	_check(is_equal_approx(BgmDirector.get_layer_volume(&"drums"), -80.0), "drums 层变为 -80")

	# 未知事件。
	_check(_player.trigger(&"unknown_event") == false, "未知事件返回 false")

	# stop 事件：即使没有 pending 也执行并清空 state。
	_check(_player.trigger(&"boss_defeated"), "boss_defeated 返回 true")
	_check(String(_player.get_current_state()) == "", "stop 后 state 清空")

	# 同一个 event 配多个 transition / layer event 时都应被索引。
	var intro_section: MusicSection = load("res://data/audio/boss/boss_intro_section.tres") as MusicSection
	var main_section: MusicSection = load("res://data/audio/boss/boss_main_section.tres") as MusicSection
	var multi := MusicFlowConfig.new()
	multi.initial_state = &"intro"
	multi.states = { &"intro": intro_section, &"battle": main_section, &"back": intro_section }
	var t1 := MusicTransition.new()
	t1.event = &"go"
	t1.from_state = &"intro"
	t1.to_state = &"battle"
	t1.mode = MusicTransition.Mode.COMPLETE_LOOP
	var t2 := MusicTransition.new()
	t2.event = &"go"
	t2.from_state = &"battle"
	t2.to_state = &"back"
	t2.mode = MusicTransition.Mode.COMPLETE_LOOP
	var multi_transitions: Array[MusicTransition] = [t1, t2]
	multi.transitions = multi_transitions
	var l1 := MusicLayerEvent.new()
	l1.event = &"both"
	l1.layer_id = &"base"
	l1.volume_db = -3.0
	l1.fade_seconds = 0.0
	var l2 := MusicLayerEvent.new()
	l2.event = &"both"
	l2.layer_id = &"drums"
	l2.volume_db = -6.0
	l2.fade_seconds = 0.0
	var multi_layers: Array[MusicLayerEvent] = [l1, l2]
	multi.layer_events = multi_layers

	_player.config = multi
	_player.start()
	_check(String(_player.get_current_state()) == "intro", "multi: start = intro")
	_check(_player.trigger(&"go"), "multi: 第一次 go")
	BgmDirector._finish_pending_transition()
	_check(String(_player.get_current_state()) == "battle", "multi: 切到 battle")
	_check(_player.trigger(&"both"), "multi: both 层事件")
	_check(is_equal_approx(BgmDirector.get_layer_volume(&"base"), -3.0), "multi: base -3")
	_check(is_equal_approx(BgmDirector.get_layer_volume(&"drums"), -6.0), "multi: drums -6")
	_check(_player.trigger(&"go"), "multi: 第二次 go（同 event 的第二个 transition）")
	BgmDirector._finish_pending_transition()
	_check(String(_player.get_current_state()) == "back", "multi: 切到 back")

	_player.stop(0.0)
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("music flow smoke test passed: %d checks" % _checks)
		get_tree().quit(0)
		return
	for failure in _failures:
		push_error("music flow smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
