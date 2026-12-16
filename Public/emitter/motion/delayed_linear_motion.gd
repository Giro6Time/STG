class_name DelayedLinearMotion
extends BulletMotion

## 延迟直线：先原地停留 delay 秒（用于"召唤成型/预警"），随后沿方向直线飞行。
## 与 LinearMotion 的区别只在于起跑前有一段静止时间。

@export var delay: float = 0.3
@export var speed: float = 120.0
@export var acceleration: float = 0.0

var _velocity: Vector2 = Vector2.DOWN
var _elapsed: float = 0.0
var _speed: float = 0.0
var _launched: bool = false


func setup(_bullet: BulletBase, init_data: Dictionary = {}) -> void:
	_velocity = init_data.get("direction", Vector2.DOWN)
	_elapsed = 0.0
	_speed = speed
	_launched = false


func process(bullet: BulletBase, delta: float) -> void:
	if not _launched:
		_elapsed += delta
		if _elapsed < delay:
			return
		_launched = true

	_speed = max(_speed + acceleration * delta, 0.0)
	bullet.global_position += _velocity.normalized() * _speed * delta
