class_name AfterimageTrail
extends Node2D

# 通用残影渲染器：单个 CanvasItem 维护快照环形缓冲，在 _draw() 中批量绘制所有残影，
# 不为每张残影创建子节点/Tween。放在世界层（Boss 父节点）下，不跟随 Boss 移动；
# 由 AfterimageCapability 创建并驱动，也可被其他需要残影的节点直接复用。

@export var spacing: float = 40.0
@export var fade_duration: float = 0.3
@export var start_alpha: float = 0.45
@export var tint: Color = Color(1.0, 1.0, 1.0, 1.0)
@export var max_ghosts: int = 32

var _snapshots: Array[Dictionary] = []
var _last_emit_position: Vector2 = Vector2.ZERO
var _has_last_emit_position: bool = false
var _finished: bool = false


func _ready() -> void:
	# 世界层新增节点默认绘制在 Boss 之上，压在 Boss 下层避免遮挡本体。
	z_index = -1
	z_as_relative = false
	set_process(false)


# 开始一段新的发射：下一次 emit_if_moved 总会在当前位置生成第一张残影。
func begin_emission() -> void:
	_has_last_emit_position = false


# 结束当前发射：后续不再生成，直到下一次 begin_emission。
func end_emission() -> void:
	_has_last_emit_position = false


# 发射中每帧调用：按世界位移间距决定是否记录一张源 Sprite 的快照。
func emit_if_moved(source: Sprite2D) -> void:
	if _finished or source == null or source.texture == null:
		return

	var world_position: Vector2 = source.global_position
	if _has_last_emit_position and world_position.distance_to(_last_emit_position) < maxf(spacing, 0.001):
		return

	_last_emit_position = world_position
	_has_last_emit_position = true
	_spawn_snapshot(source)


# 返回当前仍存活的残影数量。
func get_active_ghost_count() -> int:
	return _snapshots.size()


# 宿主结束时调用：停止生成；已有残影自然淡出，最后一张结束后容器自释放。
func finish() -> void:
	_finished = true
	_has_last_emit_position = false
	if _snapshots.is_empty():
		queue_free()


func _spawn_snapshot(source: Sprite2D) -> void:
	if _snapshots.size() >= max_ghosts:
		return

	var texture: Texture2D = source.texture
	var texture_size: Vector2 = texture.get_size()
	var top_left: Vector2 = source.offset
	if source.centered:
		top_left -= texture_size * 0.5

	# flip 用负尺寸的采样区域实现，和 Sprite2D 的预览效果保持一致。
	var src_rect := Rect2(Vector2.ZERO, texture_size)
	if source.flip_h:
		src_rect.position.x += src_rect.size.x
		src_rect.size.x = -src_rect.size.x
	if source.flip_v:
		src_rect.position.y += src_rect.size.y
		src_rect.size.y = -src_rect.size.y

	_snapshots.append({
		"texture": texture,
		"global_transform": source.global_transform,
		"dst_rect": Rect2(top_left, texture_size),
		"src_rect": src_rect,
		"age": 0.0,
	})
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	if _snapshots.is_empty():
		set_process(false)
		if _finished:
			queue_free()
		return

	var duration: float = maxf(fade_duration, 0.001)
	for index in range(_snapshots.size() - 1, -1, -1):
		var snapshot: Dictionary = _snapshots[index]
		var age: float = float(snapshot.get("age", 0.0)) + delta
		if age >= duration:
			_snapshots.remove_at(index)
		else:
			snapshot["age"] = age
			_snapshots[index] = snapshot

	if _snapshots.is_empty():
		set_process(false)
		if _finished:
			queue_free()
	queue_redraw()


func _draw() -> void:
	if _snapshots.is_empty():
		return

	var trail_inverse: Transform2D = global_transform.affine_inverse()
	var duration: float = maxf(fade_duration, 0.001)
	var base_alpha: float = clampf(start_alpha * tint.a, 0.0, 1.0)

	for snapshot in _snapshots:
		var age: float = float(snapshot.get("age", 0.0))
		var remaining: float = clampf(1.0 - age / duration, 0.0, 1.0)
		# 与之前 Tween(TRANS_QUAD, EASE_OUT) 一致的淡出曲线：alpha = base * (1 - t)^2
		var alpha: float = base_alpha * remaining * remaining
		if alpha <= 0.001:
			continue

		var xform: Transform2D = trail_inverse * (snapshot.get("global_transform") as Transform2D)
		draw_set_transform_matrix(xform)
		draw_texture_rect_region(
			snapshot.get("texture") as Texture2D,
			snapshot.get("dst_rect") as Rect2,
			snapshot.get("src_rect") as Rect2,
			Color(tint.r, tint.g, tint.b, alpha)
		)

	draw_set_transform_matrix(Transform2D.IDENTITY)
