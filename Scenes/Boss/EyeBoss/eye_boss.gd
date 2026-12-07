class_name EyeBoss
extends Boss

## 克苏鲁之眼 Boss。
## 通用能力（血量、信号、阶段机、召唤）全部继承自 Boss；
## 本类只放这场 Boss 战专属的内容（阶段配置、演出、专属接口），不复制基类逻辑。

## 从第 3 阶段（2NS）开始，克苏鲁之眼从完整瞳孔切换成裂口形态。
const PHASE2_VISUAL_START_ID: int = 3

## 一阶段贴图：眼睛完整，瞳孔正常。
@export var phase1_texture: Texture2D
## 二阶段贴图：瞳孔撕裂成嘴。
@export var phase2_texture: Texture2D

var _eye_sprite: Sprite2D = null


func _ready() -> void:
	super._ready()
	_eye_sprite = get_sprite() as Sprite2D
	var callback: Callable = Callable(self, "_on_visual_phase_changed")
	if not phase_changed.is_connected(callback):
		phase_changed.connect(callback)
	_refresh_sprite(current_phase)


# 阶段切换时同步外观；当前阶段 id 由 Boss 基类维护。
func _on_visual_phase_changed(current: int) -> void:
	_refresh_sprite(current)


# 阶段 1-2 显示一阶段外观，阶段 3 起显示二阶段外观。
func _refresh_sprite(current: int) -> void:
	if _eye_sprite == null:
		return

	var target_texture: Texture2D = phase1_texture
	if current >= PHASE2_VISUAL_START_ID:
		target_texture = phase2_texture

	if target_texture != null:
		_eye_sprite.texture = target_texture
