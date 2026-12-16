class_name BossMawEffectPattern
extends FlowPattern

# 2SC → 3SC 裂口特效 Pattern：先加速旋转 Boss，转到收尾时把瞳孔甩飞并切换裂口形态，
# 再停留一小段让粒子/形态亮相，随后完成并交给归位步骤。

@export var spin_duration: float = 0.45
@export var spin_speed_degrees: float = 1080.0
@export var reveal_hold_duration: float = 0.35

var _elapsed: float = 0.0
var _revealed: bool = false
var _eye_boss: EyeBoss = null
var _initial_rotation_degrees: float = 0.0


func _init() -> void:
	required_for_phase_completion = true


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)
	_elapsed = 0.0
	_revealed = false
	_eye_boss = null

	if not _is_running:
		return

	var owner_boss: Boss = get_owner_as_boss()
	if owner_boss is EyeBoss:
		_eye_boss = owner_boss as EyeBoss
		_initial_rotation_degrees = _eye_boss.sprite_rotation_degrees

	if _eye_boss == null:
		mark_completed()


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running:
		return

	if _eye_boss == null or not is_instance_valid(_eye_boss):
		mark_completed()
		return

	_elapsed += runtime_data.delta

	if not _revealed:
		_eye_boss.sprite_rotation_degrees += spin_speed_degrees * runtime_data.delta
		if _elapsed >= spin_duration:
			_revealed = true
			_eye_boss.reveal_maw_form()

	if _elapsed >= spin_duration + reveal_hold_duration:
		mark_completed()


func stop_pattern() -> void:
	# 被中断（例如转阶段期间死亡）且尚未揭示时还原旋转角，避免 Boss 歪着离场。
	if _eye_boss != null and is_instance_valid(_eye_boss) and not _revealed:
		_eye_boss.sprite_rotation_degrees = _initial_rotation_degrees

	_eye_boss = null
	super.stop_pattern()
