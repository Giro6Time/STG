class_name ScreenShakeCamera
extends Camera2D

# 屏幕震动相机：居中在世界中心时不影响坐标映射；通过 offset 做线性衰减的随机抖动。
# 死亡演出等表现通过 group 查找并调用 shake()，不直接依赖具体场景。

const GROUP_NAME: String = "screen_shake_cameras"

var _intensity: float = 0.0
var _duration: float = 0.0
var _remaining: float = 0.0


func _ready() -> void:
	add_to_group(GROUP_NAME)


# 开始一次屏幕震动；duration 内强度线性衰减到 0。
func shake(intensity: float = 4.0, duration: float = 1.0) -> void:
	_intensity = maxf(intensity, 0.0)
	_duration = maxf(duration, 0.001)
	_remaining = _duration


# 当前是否仍在震动。
func is_shaking() -> bool:
	return _remaining > 0.0


# 立即停止震动并复位偏移。
func stop() -> void:
	_remaining = 0.0
	_duration = 0.0
	_intensity = 0.0
	offset = Vector2.ZERO


func _process(delta: float) -> void:
	if _remaining <= 0.0:
		return

	_remaining -= delta
	if _remaining <= 0.0:
		_remaining = 0.0
		offset = Vector2.ZERO
		return

	var ratio: float = _remaining / _duration
	offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _intensity * ratio
