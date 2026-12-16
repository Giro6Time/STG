class_name BossPhaseSwitchPanel
extends CanvasLayer

## 测试用：手动切换 EyeBoss 阶段，替代自动掉血转阶段。
## 只挂在预览场景，不参与正式关卡。

@export var boss_path: NodePath = NodePath("../EyeBoss")

## 显示阶段按钮对应的过渡 Phase id：先播过渡表现（清场/背景/裂口/归位），再进入目标玩法阶段。
## 1NS 没有前置过渡，点击时直接重开预览场景恢复到干净初始状态。
const PHASE_TO_TRANSITION_ID: Dictionary = {
	2: 101,
	3: 102,
	4: 103,
	5: 104,
}

@onready var _status_label: Label = %StatusLabel

var _boss: Boss = null
var _phase_buttons: Array[Button] = []


func _ready() -> void:
	_boss = get_node_or_null(boss_path) as Boss
	_phase_buttons = [%Phase1Button, %Phase2Button, %Phase3Button, %Phase4Button, %Phase5Button]

	for index in range(_phase_buttons.size()):
		_phase_buttons[index].pressed.connect(_switch_phase.bind(index + 1))

	%ReloadButton.pressed.connect(_reload_scene)
	_refresh_status()


func _process(_delta: float) -> void:
	_refresh_status()


# 按钮请求切换阶段：通过过渡 Phase 播放转阶段表现；过渡中或已击败时忽略点击。
func _switch_phase(phase_id: int) -> void:
	if _boss == null or not is_instance_valid(_boss) or _boss.phase_machine == null:
		return
	if _boss.is_defeated():
		return
	if _boss.active_phase != null and _boss.active_phase.is_transition_phase:
		return

	# 1NS 直接重开预览场景，顺便重置背景与裂口形态。
	if phase_id == 1:
		_reload_scene()
		return

	# 从 3SC 裂口形态切回早期阶段预览前，先把形态复位为完整眼球。
	if phase_id < 5 and _boss is EyeBoss:
		var eye_boss: EyeBoss = _boss as EyeBoss
		if eye_boss.is_maw_form():
			eye_boss.reset_maw_form_for_preview()

	var target_phase_id: int = int(PHASE_TO_TRANSITION_ID.get(phase_id, phase_id))
	if not _boss.phase_machine.transition_to_phase_id(target_phase_id):
		DebugState.debug_log("Manual phase switch failed: %d (target %d)" % [phase_id, target_phase_id], "Flow")


func _reload_scene() -> void:
	get_tree().reload_current_scene()


# 同步状态文字并禁用当前阶段按钮。
func _refresh_status() -> void:
	if _boss == null or not is_instance_valid(_boss) or _boss.is_queued_for_deletion():
		_status_label.text = "Boss 未找到"
		return

	# 死亡演出期间状态栏显示已击败并禁用切阶段按钮，避免误点。
	if _boss.is_defeated():
		_status_label.text = "已击败    HP %d/%d" % [_boss.hp, _boss.max_hp]
		for index in range(_phase_buttons.size()):
			_phase_buttons[index].disabled = true
		return

	var phase_label: String = ""
	if _boss.active_phase != null:
		phase_label = _boss.active_phase.get_phase_label()

	_status_label.text = "当前：Phase %d · %s    HP %d/%d" % [
		_boss.current_phase,
		phase_label,
		_boss.hp,
		_boss.max_hp
	]

	var in_transition: bool = _boss.active_phase != null and _boss.active_phase.is_transition_phase
	for index in range(_phase_buttons.size()):
		_phase_buttons[index].disabled = in_transition or index + 1 == _boss.current_phase
