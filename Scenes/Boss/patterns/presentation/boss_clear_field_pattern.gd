class_name BossClearFieldPattern
extends FlowPattern

# 转阶段清场 Pattern：清空敌方子弹并移除小怪/分身，立即完成。
# 清场本身由 Boss.clear_battlefield() 提供，方便死亡流程等其它入口复用。


func _init() -> void:
	required_for_phase_completion = true


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)
	if not _is_running:
		return

	var boss: Boss = get_owner_as_boss()
	if boss != null:
		boss.clear_battlefield()
	else:
		DebugState.debug_log("%s: owner 不是 Boss，跳过清场" % get_pattern_label(), "Boss")

	mark_completed()
