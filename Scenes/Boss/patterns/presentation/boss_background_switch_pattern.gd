class_name BossBackgroundSwitchPattern
extends FlowPattern

# 转阶段背景切换 Pattern：按 theme_id 驱动场景中的 ArenaBackground，立即完成。

@export var theme_id: StringName = ArenaBackground.THEME_DARK_RED


func _init() -> void:
	required_for_phase_completion = true


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)
	if not _is_running:
		return

	var background := get_tree().get_first_node_in_group(ArenaBackground.GROUP_NAME) as ArenaBackground
	if background == null:
		DebugState.debug_log("BossBackgroundSwitchPattern: 找不到 ArenaBackground，跳过", "Flow")
	else:
		background.set_background_theme(theme_id)

	mark_completed()
