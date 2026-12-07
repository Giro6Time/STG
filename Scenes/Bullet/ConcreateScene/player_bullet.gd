class_name PlayerBullet
extends BulletBase

## 玩家子弹：直线飞行；未指定 motion 时注入 LinearMotion。
## 方向由发射方 init_data 提供，速度固定使用自身默认值。

const DEFAULT_SPEED: float = 900.0


func setup(owner_layer: BulletLayer, spawn_position: Vector2, init_data: Dictionary = {}) -> void:
	super.setup(owner_layer, spawn_position, init_data)

	if motion != null:
		return

	var direction: Vector2 = init_data.get("direction", Vector2.UP)
	if direction.length_squared() < 0.0001:
		direction = Vector2.UP
	var linear := LinearMotion.new()
	linear.speed = DEFAULT_SPEED
	linear.setup(self, {"direction": direction})
	motion = linear
