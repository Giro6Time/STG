class_name AfterimageCapability
extends Node

# Boss 残影能力组件：挂在 Boss 下，由 Boss 的 begin_afterimage / emit_afterimage /
# end_afterimage 接口转发调用。负责从 Boss 当前 Sprite 取快照、在世界层创建 AfterimageTrail
# 并管理生命周期；任何想拥有残影能力的 Boss 只需挂这个组件（或由 Boss 基类自动创建）。
# 默认参数可在 EyeBoss 场景的 AfterimageCapability 节点上调整，单次调用可用 overrides 覆盖。

@export var enabled: bool = true
@export var spacing: float = 40.0
@export var fade_duration: float = 0.3
@export var start_alpha: float = 0.45
@export var tint: Color = Color(1.0, 1.0, 1.0, 1.0)
@export var max_ghosts: int = 32

var _boss: Boss = null
var _trail: AfterimageTrail = null


# 由 Boss 在 _ready 中注入宿主引用。
func setup(boss: Boss) -> void:
	_boss = boss


# 开始一次残影发射；overrides 支持键：spacing / fade_duration / start_alpha / tint / max_ghosts。
func begin_emission(overrides: Dictionary = {}) -> void:
	if not enabled or _boss == null or not is_instance_valid(_boss):
		return

	var world_parent: Node = _boss.get_parent()
	if world_parent == null:
		return

	# 上一段未显式 end 时先收尾，旧残影会在原 Trail 中自然淡出。
	if _trail != null and is_instance_valid(_trail):
		_trail.end_emission()
		_trail.finish()

	var trail := AfterimageTrail.new()
	trail.name = "AfterimageTrail"
	trail.spacing = float(overrides.get("spacing", spacing))
	trail.fade_duration = float(overrides.get("fade_duration", fade_duration))
	trail.start_alpha = float(overrides.get("start_alpha", start_alpha))
	trail.max_ghosts = int(overrides.get("max_ghosts", max_ghosts))
	var tint_override: Variant = overrides.get("tint", tint)
	if tint_override is Color:
		trail.tint = tint_override as Color
	world_parent.add_child(trail)
	_trail = trail


# 发射期间每帧调用：由 Trail 按间距决定是否记录当前视觉快照。
func emit_snapshot() -> void:
	if _trail == null or not is_instance_valid(_trail):
		return
	if _boss == null or not is_instance_valid(_boss):
		return

	var visual: Sprite2D = _boss.get_sprite() as Sprite2D
	if visual == null:
		return
	_trail.emit_if_moved(visual)


# 结束当前发射：停止生成；已有残影自然淡出，最后一张结束后 Trail 自释放。
func end_emission() -> void:
	if _trail != null and is_instance_valid(_trail):
		_trail.end_emission()
		_trail.finish()
	_trail = null


# 返回当前发射段仍存活的残影数量（无 Trail 时为 0）。
func get_active_ghost_count() -> int:
	if _trail == null or not is_instance_valid(_trail):
		return 0
	return _trail.get_active_ghost_count()
