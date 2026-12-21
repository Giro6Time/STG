class_name StagePresentation
extends Node

# 舞台表现层：消费 Boss 广播的外部事件，驱动背景、后续音效/BGM/镜头等表现。
# Boss 只负责在正确时机发事件，不直接持有或修改背景/音频等舞台节点。
# 正式关卡由 LevelManager 在注册 Boss 时 bind_boss()；预览场景可用 boss_path 直接绑定。

const GROUP_NAME: String = "stage_presentations"
const EVENT_PHASE_TRANSITION_PRESENTATION: String = "phase_transition_presentation"

## 可选：预览场景直接绑定指定 Boss 路径；为空时由 LevelManager 调用 bind_boss()。
@export var boss_path: NodePath


func _ready() -> void:
	add_to_group(GROUP_NAME)
	if not boss_path.is_empty():
		var boss_node := get_node_or_null(boss_path) as Boss
		if boss_node != null:
			bind_boss(boss_node)


# 绑定 Boss 的外部事件信号（幂等）。
func bind_boss(boss: Boss) -> void:
	if boss == null:
		return
	if not boss.external_event_requested.is_connected(handle_boss_external_event):
		boss.external_event_requested.connect(handle_boss_external_event)


# Boss 外部事件统一分发入口；后续音效/BGM/镜头等表现可按事件名或 payload 在此扩展。
func handle_boss_external_event(event_name: String, payload: Dictionary) -> void:
	match event_name:
		EVENT_PHASE_TRANSITION_PRESENTATION:
			_handle_phase_transition_presentation(payload)
		_:
			DebugState.debug_log("StagePresentation: 未识别外部事件 %s" % event_name, "Presentation")


# 转阶段表现：目前只有背景主题切换；payload 约定见 EyeBoss 过渡 Phase 的 PresentationEvent。
func _handle_phase_transition_presentation(payload: Dictionary) -> void:
	if payload.has("background_theme"):
		var theme_text: String = str(payload.get("background_theme", ""))
		if not theme_text.is_empty():
			var background := get_tree().get_first_node_in_group(ArenaBackground.GROUP_NAME) as ArenaBackground
			if background == null:
				DebugState.debug_log(
					"StagePresentation: 找不到 ArenaBackground，跳过背景切换 %s" % theme_text,
					"Presentation"
				)
			else:
				background.set_background_theme(StringName(theme_text))
	DebugState.debug_log("StagePresentation: phase_transition_presentation -> %s" % str(payload), "Presentation")
