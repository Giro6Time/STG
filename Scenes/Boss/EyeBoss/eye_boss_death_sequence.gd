class_name EyeBossDeathSequence
extends Node2D

# EyeBoss 死亡演出：先原地抖动 + 持续血块粒子（逐渐加剧），再裂成碎块受重力旋转下落。
# 作为 EyeBoss 的子节点存在；结束后发 finished，由 EyeBoss._finish_death 广播 died。

signal finished

@export var shake_duration: float = 2.8
@export var fragment_duration: float = 1.0
@export var fragment_columns: int = 4
@export var fragment_rows: int = 4
@export var shake_pixels: float = 5.0
@export var screen_shake_intensity: float = 3.0
@export var gravity: float = 900.0

var _playing: bool = false
var _shattered: bool = false
var _elapsed: float = 0.0
var _boss: EyeBoss = null
var _sprite: Sprite2D = null
var _base_sprite_position: Vector2 = Vector2.ZERO
var _base_sprite_rotation: float = 0.0
var _fragments: Array[Dictionary] = []
var _continuous_emitter: CPUParticles2D = null


func _ready() -> void:
	set_process(false)


# 开始死亡演出（由 EyeBoss._start_death_sequence 调用）。
func start(boss: EyeBoss) -> void:
	if _playing:
		return

	_boss = boss
	_sprite = boss.get_sprite() as Sprite2D
	if _sprite != null:
		_base_sprite_position = _sprite.position
		_base_sprite_rotation = _sprite.rotation

	_elapsed = 0.0
	_shattered = false
	_fragments.clear()
	_playing = true

	# 持续血块粒子：抖动阶段不断堆叠；碎裂时停止并由碎裂爆发层接替。
	_continuous_emitter = EyeBossVfx.create_blood_particles(false, 32, 1.2)
	add_child(_continuous_emitter)

	var camera := get_tree().get_first_node_in_group(ScreenShakeCamera.GROUP_NAME) as ScreenShakeCamera
	if camera != null:
		camera.shake(screen_shake_intensity, shake_duration)

	set_process(true)


# 当前是否正在播放死亡演出。
func is_playing() -> bool:
	return _playing


func _process(delta: float) -> void:
	if not _playing:
		return

	_elapsed += delta

	if not _shattered:
		_update_shake()
		if _elapsed >= shake_duration:
			_shatter()
		return

	_update_fragments(delta)
	if _elapsed >= shake_duration + fragment_duration:
		_finish()


func _update_shake() -> void:
	if _sprite == null or not is_instance_valid(_sprite):
		return

	var t: float = clampf(_elapsed / maxf(shake_duration, 0.001), 0.0, 1.0)
	var amplitude: float = shake_pixels * lerpf(0.3, 1.0, t)
	_sprite.position = _base_sprite_position + Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * amplitude
	_sprite.rotation = _base_sprite_rotation + deg_to_rad(randf_range(-1.0, 1.0) * amplitude * 1.5)


func _shatter() -> void:
	_shattered = true

	if _continuous_emitter != null and is_instance_valid(_continuous_emitter):
		_continuous_emitter.emitting = false

	if _sprite == null or not is_instance_valid(_sprite):
		return

	var texture: Texture2D = _sprite.texture
	var sprite_offset: Vector2 = _sprite.offset
	var sprite_scale: Vector2 = _sprite.scale
	var sprite_rotation: float = _sprite.rotation
	_sprite.visible = false

	if texture != null:
		var texture_size: Vector2 = texture.get_size()
		var cols: int = maxi(fragment_columns, 1)
		var rows: int = maxi(fragment_rows, 1)
		var cell_size: Vector2 = Vector2(texture_size.x / float(cols), texture_size.y / float(rows))

		for row in range(rows):
			for col in range(cols):
				var region := Rect2(Vector2(float(col), float(row)) * cell_size, cell_size)
				var fragment := Sprite2D.new()
				fragment.texture = texture
				fragment.region_enabled = true
				fragment.region_rect = region
				fragment.scale = sprite_scale
				fragment.rotation = sprite_rotation
				# 区域中心相对整张贴图中心 + 原 Sprite offset，再按原旋转对齐到 Boss 位置。
				var cell_center: Vector2 = region.position + cell_size * 0.5 - texture_size * 0.5
				fragment.position = ((cell_center + sprite_offset) * sprite_scale).rotated(sprite_rotation)
				add_child(fragment)

				_fragments.append({
					"node": fragment,
					"velocity": Vector2(randf_range(-90.0, 90.0), randf_range(-140.0, -20.0)),
					"angular_velocity": randf_range(-360.0, 360.0),
				})

	var burst := EyeBossVfx.create_blood_particles(true, 48, 1.0)
	add_child(burst)


func _update_fragments(delta: float) -> void:
	for index in range(_fragments.size()):
		var entry: Dictionary = _fragments[index]
		var node: Sprite2D = entry.get("node") as Sprite2D
		if node == null or not is_instance_valid(node):
			continue

		var velocity: Vector2 = entry.get("velocity", Vector2.ZERO)
		velocity.y += gravity * delta
		entry["velocity"] = velocity
		_fragments[index] = entry

		node.position += velocity * delta
		node.rotation += deg_to_rad(float(entry.get("angular_velocity", 0.0))) * delta


func _finish() -> void:
	if not _playing:
		return

	_playing = false
	set_process(false)
	finished.emit()
