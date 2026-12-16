extends Node2D

## 预览用假玩家：加入 players group，并在水平方向缓慢巡航。
## 目的：让自机狙、冲刺锁定、追踪分身等效果在预览场景里能看出瞄准变化。

@export var move_amplitude: float = 110.0
@export var move_speed: float = 1.2

var _origin: Vector2 = Vector2.ZERO
var _elapsed: float = 0.0


func _ready() -> void:
	add_to_group("players")
	_origin = position


func _process(delta: float) -> void:
	_elapsed += delta
	position = _origin + Vector2(sin(_elapsed * move_speed) * move_amplitude, 0.0)
