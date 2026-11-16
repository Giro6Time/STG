class_name GravityMotion
extends BulletMotion

## 抛物线运动：给一个初速度后持续受向下重力影响（v.y += gravity * dt）。
## 初速度由发射方通过 direction + speed 注入。

@export var gravity: float = 380.0

var _velocity: Vector2 = Vector2.UP


func setup(_bullet: BulletBase, init_data: Dictionary = {}) -> void:
	var direction: Vector2 = init_data.get("velocity", Vector2.UP)
	var speed: float = float(init_data.get("speed", 0.0))
	_velocity = direction.normalized() * speed


func process(bullet: BulletBase, delta: float) -> void:
	_velocity.y += gravity * delta
	bullet.global_position += _velocity * delta
