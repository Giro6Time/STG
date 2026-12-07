class_name BurstStopMotion
extends BulletMotion

## 爆发后定格：先沿发射方向匀速飞一段固定时间，然后完全停下。
## 用于"弹幕到达一定距离后定格，再触发后续行为"（如半圆停住后自机狙）。

@export var burst_speed: float = 130.0
@export var burst_duration: float = 0.45
@export var burst_acceleration: float = 0.0

var _velocity: Vector2 = Vector2.DOWN
var _elapsed: float = 0.0
var _stopped: bool = false


func setup(_bullet: BulletBase, init_data: Dictionary = {}) -> void:
	_velocity = init_data.get("direction", Vector2.DOWN)
	_elapsed = 0.0
	_stopped = false


func process(bullet: BulletBase, delta: float) -> void:
	if _stopped:
		return

	_elapsed += delta
	if _elapsed >= burst_duration:
		_stopped = true
		return

	var speed: float = burst_speed + burst_acceleration * _elapsed
	bullet.global_position += _velocity.normalized() * speed * delta
