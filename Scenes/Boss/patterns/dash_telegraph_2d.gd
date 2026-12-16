class_name DashTelegraph2D
extends Node2D

## 冲刺瞄准提示：画出冲撞路径带、落点标记与蓄力环。
## 作为 Boss 子节点使用，坐标随 Boss 变换；由 BossDashMovement 每帧调用。

@export var band_width: float = 26.0
@export var target_radius: float = 12.0
@export var charge_ring_radius: float = 34.0
@export var charge_color: Color = Color(1.0, 0.35, 0.4, 0.55)
@export var locked_color: Color = Color(1.0, 0.1, 0.2, 0.95)

var _active: bool = false
var _origin: Vector2 = Vector2.ZERO
var _target: Vector2 = Vector2.ZERO
var _charge_ratio: float = 0.0
var _locked: bool = false


# 更新瞄准提示（origin/target 为世界坐标）。
func show_aim(origin: Vector2, target: Vector2, charge_ratio: float, locked: bool) -> void:
	_active = true
	_origin = origin
	_target = target
	_charge_ratio = charge_ratio
	_locked = locked
	queue_redraw()


# 隐藏提示。
func hide_aim() -> void:
	_active = false
	queue_redraw()


func _draw() -> void:
	if not _active:
		return

	var from: Vector2 = to_local(_origin)
	var to: Vector2 = to_local(_target)
	var color: Color = locked_color if _locked else charge_color

	# 冲撞路径带：外层半透明表示范围，内层实线表示中心线。
	draw_line(from, to, Color(color, color.a * 0.35), band_width)
	draw_line(from, to, color, 2.0)

	# 落点标记。
	draw_arc(to, target_radius, 0.0, TAU, 24, color, 2.0)
	draw_line(to - Vector2(target_radius, 0.0), to + Vector2(target_radius, 0.0), color, 2.0)

	# 蓄力环：随蓄力进度变大。
	var ring_radius: float = charge_ring_radius + _charge_ratio * 12.0
	draw_arc(from, ring_radius, 0.0, TAU, 32, Color(color, 0.85), 2.0)
