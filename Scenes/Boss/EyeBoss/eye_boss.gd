class_name EyeBoss
extends Boss

## 克苏鲁之眼 Boss。
## 通用能力（血量、信号、阶段机、召唤）全部继承自 Boss；
## 本类只放这场 Boss 战专属的内容（阶段配置、演出、专属接口），不复制基类逻辑。

## 一阶段贴图：眼睛完整，瞳孔正常。
@export var phase1_texture: Texture2D
## 二阶段贴图：瞳孔撕裂成嘴。
@export var phase2_texture: Texture2D
## 死亡演出节点路径（EyeBossDeathSequence）。
@export var death_sequence_path: NodePath = NodePath("DeathSequence")

var _eye_sprite: Sprite2D = null
var _is_maw_form: bool = false
var _death_sequence: EyeBossDeathSequence = null


func _ready() -> void:
	super._ready()
	_eye_sprite = get_sprite() as Sprite2D
	_is_maw_form = false
	# 初始保持完整眼球形态；裂口切换只由 2SC → 3SC 转阶段的裂口特效触发。
	if _eye_sprite != null and phase1_texture != null:
		_eye_sprite.texture = phase1_texture

	_death_sequence = get_node_or_null(death_sequence_path) as EyeBossDeathSequence
	if _death_sequence != null and not _death_sequence.finished.is_connected(_finish_death):
		_death_sequence.finished.connect(_finish_death)


# 覆写基类死亡入口：用死亡演出节点播完后，由 finished 信号回调 _finish_death。
func _start_death_sequence() -> void:
	if _death_sequence == null:
		_finish_death()
		return
	_death_sequence.start(self)


# 当前是否已经切换成二阶段裂口形态。
func is_maw_form() -> bool:
	return _is_maw_form


# 仅预览工具使用：把裂口形态复位为完整眼球（正式流程不会回到早期阶段）。
func reset_maw_form_for_preview() -> void:
	_is_maw_form = false
	if _eye_sprite != null and phase1_texture != null:
		_eye_sprite.texture = phase1_texture


# 揭示裂口形态：切换贴图，甩飞瞳孔并喷出血块粒子（由 2SC→3SC 裂口特效 Pattern 调用）。
func reveal_maw_form() -> void:
	if _is_maw_form:
		return

	_is_maw_form = true
	if _eye_sprite != null and phase2_texture != null:
		_eye_sprite.texture = phase2_texture

	_spawn_pupil_fling()
	_spawn_maw_blood()


func _spawn_pupil_fling() -> void:
	var effect_parent: Node = get_parent() if get_parent() != null else self
	var pupil := Sprite2D.new()
	pupil.texture = EyeBossVfx.create_pupil_texture()
	pupil.scale = Vector2(0.55, 0.55)
	effect_parent.add_child(pupil)

	# 起点与目标统一在世界坐标计算；父节点是 Node2D 时直接 Tween global_position，
	# 不依赖父节点的 Transform 恰好为单位变换（缩放/旋转下仍按世界方向飞出）。
	var world_start: Vector2 = global_position
	var facing: float = deg_to_rad(sprite_rotation_degrees + sprite_rotation_offset_degrees)
	var fling_direction: Vector2 = Vector2.RIGHT.rotated(facing).rotated(deg_to_rad(-25.0))
	var world_target: Vector2 = world_start + fling_direction.normalized() * 260.0 + Vector2(0.0, -40.0)
	var use_global_position: bool = effect_parent is Node2D

	var tween := pupil.create_tween().set_parallel(true)
	if use_global_position:
		(pupil as Node2D).global_position = world_start
		tween.tween_property(pupil, "global_position", world_target, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		pupil.position = world_start
		tween.tween_property(pupil, "position", world_target, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(pupil, "rotation", TAU * 1.5, 0.55)
	tween.tween_property(pupil, "modulate:a", 0.0, 0.55).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(pupil.queue_free)


func _spawn_maw_blood() -> void:
	var burst := EyeBossVfx.create_blood_particles(true, 36, 1.0)
	_attach_world_effect(burst)
	_free_effect_later(burst, 1.4)

	var drip := EyeBossVfx.create_blood_particles(false, 24, 1.2)
	_attach_world_effect(drip)
	_free_effect_later(drip, 1.6)


func _attach_world_effect(effect: Node2D) -> void:
	var effect_parent: Node = get_parent() if get_parent() != null else self
	effect_parent.add_child(effect)
	if effect_parent is Node2D:
		effect.global_position = global_position
	else:
		effect.position = global_position


# 延时释放脱离 Boss 的特效节点，避免粒子残留泄漏。
# 定时器回调直接绑定到 effect 自身而不是 Boss 协程：即使 Boss 在延时期间被提前释放，
# 定时器仍会释放独立挂在场景父节点上的持续粒子（effect 先被释放时信号连接会自动失效）。
func _free_effect_later(effect: Node, delay: float) -> void:
	get_tree().create_timer(delay).timeout.connect(effect.queue_free)
