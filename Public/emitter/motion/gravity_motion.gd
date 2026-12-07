class_name GravityMotion
extends BulletMotion

## 抛物线运动：给一个初速度后持续受向下重力影响（v.y += gravity * dt）。
## 方向由发射层的 direction 提供，初速度大小在本 Motion 的 speed_min/max 范围内逐弹随机。

@export var gravity: float = 380.0
@export var speed_min: float = 90.0
@export var speed_max: float = 90.0

var _velocity: Vector2 = Vector2.UP


func setup(_bullet: BulletBase, init_data: Dictionary = {}) -> void:
	var direction: Vector2 = init_data.get("direction", Vector2.UP)
	var speed: float = randf_range(min(speed_min, speed_max), max(speed_min, speed_max))
	_velocity = direction.normalized() * speed


func process(bullet: BulletBase, delta: float) -> void:
	_velocity.y += gravity * delta
	bullet.global_position += _velocity * delta
