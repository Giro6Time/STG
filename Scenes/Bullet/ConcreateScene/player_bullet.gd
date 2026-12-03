class_name PlayerBullet
extends BulletBase

## 玩家子弹：直线飞行；未指定 motion 时注入 LinearMotion。
## 速度/方向由发射方 init_data 提供，默认 900 向上。

const DEFAULT_SPEED: float = 900.0


func setup(owner_layer: BulletLayer, spawn_position: Vector2, init_data: Dictionary = {}) -> void:
	super.setup(owner_layer, spawn_position, init_data)

	if motion != null:
		return

	var direction: Vector2 = init_data.get("velocity", Vector2.UP)
	if direction.length_squared() < 0.0001:
		direction = Vector2.UP
	var linear := LinearMotion.new()
	linear.speed = float(init_data.get("speed", DEFAULT_SPEED))
	linear.acceleration = float(init_data.get("acceleration", 0.0))
	linear.setup(self, {"velocity": direction})
	motion = linear
