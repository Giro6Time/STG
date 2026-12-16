class_name StageDirection
extends RefCounted

## 多段 Motion 的阶段方向模式。与发射层 BulletSpawnRule.DirectionMode 对齐：
## AIM_PLAYER / FIXED 同名；KEEP / ROTATE 为多段特有。
enum StageDirectionMode { KEEP, ROTATE, AIM_PLAYER, FIXED }

## 解析阶段方向。所有输入都是单位方向；返回单位方向。
## - KEEP：reference
## - ROTATE：reference 旋转 angle_degrees
## - AIM_PLAYER：target_direction（空则 reference）
## - FIXED：fixed_direction
## 零向量回退 reference，再回退 Vector2.DOWN。
static func resolve(
	reference: Vector2,
	mode: StageDirectionMode,
	angle_degrees: float,
	fixed_direction: Vector2,
	target_direction: Vector2
) -> Vector2:
	var result: Vector2 = reference
	match mode:
		StageDirectionMode.KEEP:
			result = reference
		StageDirectionMode.ROTATE:
			result = reference.rotated(deg_to_rad(angle_degrees))
		StageDirectionMode.AIM_PLAYER:
			result = target_direction if target_direction.length_squared() > 0.000001 else reference
		StageDirectionMode.FIXED:
			result = fixed_direction
	if result.length_squared() <= 0.000001:
		result = reference
	if result.length_squared() <= 0.000001:
		result = Vector2.DOWN
	return result.normalized()
