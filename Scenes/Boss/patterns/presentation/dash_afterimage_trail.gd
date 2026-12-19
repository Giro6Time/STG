class_name DashAfterimageTrail
extends Node2D

# 冲刺残影容器：按世界位移间距生成源 Sprite2D 的半透明快照副本，淡出后自动释放。
# 放在 Boss 的父节点（世界层）下，不跟随 Boss 移动；由冲刺 Pattern 在开始/移动/停止时驱动。

@export var spacing: float = 40.0
@export var fade_duration: float = 0.3
@export var start_alpha: float = 0.45
@export var tint: Color = Color(1.0, 1.0, 1.0, 1.0)
@export var max_ghosts: int = 32

var _last_emit_position: Vector2 = Vector2.ZERO
var _has_last_emit_position: bool = false
var _ghosts: Array[Sprite2D] = []
var _finished: bool = false


# 开始一段新的冲刺：下一次 update_emission 总会在当前位置生成第一张残影。
func begin_dash() -> void:
	_has_last_emit_position = false


# 结束当前冲刺：后续不再生成，直到下一次 begin_dash。
func end_dash() -> void:
	_has_last_emit_position = false


# 冲刺中每帧调用：按世界位移间距决定是否生成新的残影快照。
func update_emission(source: Sprite2D, world_position: Vector2) -> void:
	if _finished or source == null or source.texture == null:
		return

	_prune_ghosts()
	if _has_last_emit_position and world_position.distance_to(_last_emit_position) < maxf(spacing, 0.001):
		return

	_last_emit_position = world_position
	_has_last_emit_position = true
	_spawn_ghost(source)


# 返回当前仍存活的残影数量。
func get_active_ghost_count() -> int:
	_prune_ghosts()
	return _ghosts.size()


# 宿主 Pattern 结束时调用：立即停止生成；已生成的残影自然淡出，最后一张结束后容器自释放。
func finish() -> void:
	_finished = true
	_has_last_emit_position = false
	_prune_ghosts()
	if _ghosts.is_empty():
		queue_free()


func _spawn_ghost(source: Sprite2D) -> void:
	if _ghosts.size() >= max_ghosts:
		return

	var ghost := Sprite2D.new()
	ghost.texture = source.texture
	ghost.offset = source.offset
	ghost.centered = source.centered
	ghost.flip_h = source.flip_h
	ghost.flip_v = source.flip_v
	ghost.texture_filter = source.texture_filter
	# 世界层新增节点默认绘制在 Boss 之上，压在 Boss 下层避免遮挡本体。
	ghost.z_index = -1
	ghost.z_as_relative = false
	add_child(ghost)
	# 用全局变换做快照：即使 Boss 父节点带缩放/旋转，残影仍与本体完全对齐。
	ghost.global_transform = source.global_transform
	ghost.modulate = Color(tint.r, tint.g, tint.b, clampf(start_alpha * tint.a, 0.0, 1.0))
	_ghosts.append(ghost)

	var tween := ghost.create_tween()
	tween.tween_property(ghost, "modulate:a", 0.0, maxf(fade_duration, 0.001)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_callback(_on_ghost_finished.bind(ghost))


func _prune_ghosts() -> void:
	for index in range(_ghosts.size() - 1, -1, -1):
		var ghost: Sprite2D = _ghosts[index]
		if ghost == null or not is_instance_valid(ghost):
			_ghosts.remove_at(index)


func _on_ghost_finished(ghost: Sprite2D) -> void:
	_ghosts.erase(ghost)
	if is_instance_valid(ghost):
		ghost.queue_free()
	if _finished and _ghosts.is_empty():
		queue_free()
