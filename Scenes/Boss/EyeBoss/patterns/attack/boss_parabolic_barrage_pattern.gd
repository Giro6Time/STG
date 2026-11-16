class_name BossParabolicBarragePattern
extends BossAttackPattern

## 狂暴抛物线弹幕：持续从 Boss 表面随机位置向上抛出抛物线弹。
## 每次发射有概率改为抛出一个低血量追踪分身（继承同一初速度，之后进入追踪行为）。
## 同时负责 Boss 的自转视觉。

@export var initial_delay: float = 0.9
## 两轮齐射之间的间隔（秒）。
@export var volley_interval: float = 0.9
## 每轮齐射的子弹数量范围（随机取 3~4）。
@export var volley_size_min: int = 3
@export var volley_size_max: int = 4
## 发射点距 Boss 中心的半径（表面）。
@export var spawn_radius: float = 38.0
## 水平初速度范围（较小、随机）。
@export var horizontal_speed_min: float = -100.0
@export var horizontal_speed_max: float = 100.0
## 向上初速度范围。
@export var upward_speed_min: float = 150.0
@export var upward_speed_max: float = 230.0
@export var gravity: float = 380.0
@export var bullet_lifetime: float = 6.0
@export var damage: int = 1
## Boss 自转速度（度/秒）。
@export var spin_speed_degrees: float = 480.0
## 自转视觉节点相对 Boss 的路径。
@export var visual_path: NodePath = NodePath("Sprite2D")
## 用分身替代子弹的概率。
@export var clone_chance: float = 0.06
@export var clone_scene: PackedScene
## 分身血量（很低）。
@export var clone_hp: int = 15
@export var max_active_clones: int = 2

var _timer: float = 0.0
var _spawn_rule: BulletSpawnRule = BulletSpawnRule.new()
var _gravity_motion: GravityMotion = GravityMotion.new()
var _spin_target: Node2D = null
var _clones: Array[EyeBossClone] = []


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)

	_timer = initial_delay
	_clones.clear()
	_gravity_motion.gravity = gravity
	_spawn_rule.motion = _gravity_motion

	var boss: Boss = get_owner_as_boss()
	if boss != null:
		_spin_target = boss.get_node_or_null(visual_path) as Node2D
		if _spin_target == null:
			push_warning("%s: 缺少自转视觉节点 %s（Boss 不会自转）" % [get_pattern_label(), visual_path])


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running:
		return

	_update_spin(runtime_data.delta)

	_timer -= runtime_data.delta
	if _timer > 0.0:
		return

	_timer = volley_interval
	_emit_volley()


func stop_pattern() -> void:
	_kill_clones()
	if _spin_target != null and is_instance_valid(_spin_target):
		_spin_target.rotation = 0.0
	super.stop_pattern()


# Boss 自转：只转 Sprite2D，不影响碰撞与子节点。
func _update_spin(delta: float) -> void:
	if _spin_target == null or not is_instance_valid(_spin_target):
		return
	_spin_target.rotation += deg_to_rad(spin_speed_degrees) * delta


# 一轮齐射：一次发射 3~4 颗，每颗独立随机位置与初速度。
func _emit_volley() -> void:
	var boss: Boss = get_owner_as_boss()
	if boss == null:
		return

	var count: int = randi_range(volley_size_min, volley_size_max)
	for _index in range(count):
		_emit_one(boss)


# 从 Boss 表面随机位置发射一次（子弹或分身）。
func _emit_one(boss: Boss) -> void:
	var angle: float = randf() * TAU
	var spawn_position: Vector2 = boss.global_position + Vector2(cos(angle), sin(angle)) * spawn_radius
	var initial_velocity: Vector2 = Vector2(
		randf_range(horizontal_speed_min, horizontal_speed_max),
		-randf_range(upward_speed_min, upward_speed_max)
	)

	if _should_spawn_clone():
		_spawn_clone(boss, spawn_position, initial_velocity)
	else:
		_spawn_bullet(boss, spawn_position, initial_velocity)


func _spawn_bullet(boss: Boss, spawn_position: Vector2, initial_velocity: Vector2) -> void:
	var speed: float = initial_velocity.length()
	if speed <= 0.001:
		return

	_spawn_rule.bullet_speed = speed
	_spawn_rule.damage = damage
	_spawn_rule.bullet_lifetime = bullet_lifetime
	_spawn_rule.spawn_bullet(
		get_bullet_layer(),
		boss.get_bullet_scene(),
		spawn_position,
		initial_velocity.normalized(),
		boss.get_enemy_bullet_init_data()
	)


func _should_spawn_clone() -> bool:
	if clone_scene == null:
		return false
	if _live_clone_count() >= max_active_clones:
		return false
	return randf() < clone_chance


func _spawn_clone(boss: Boss, spawn_position: Vector2, initial_velocity: Vector2) -> void:
	var parent: Node = boss.get_parent()
	var clone: EyeBossClone = clone_scene.instantiate() as EyeBossClone
	if parent == null or clone == null:
		return

	# max_hp 必须在入树前设置：EyeBossClone._ready() 会用 max_hp 初始化 hp。
	clone.max_hp = clone_hp
	parent.add_child(clone)
	clone.global_position = spawn_position
	clone.start_with_initial_velocity(initial_velocity)
	_clones.append(clone)


func _live_clone_count() -> int:
	for index in range(_clones.size() - 1, -1, -1):
		if _clones[index] == null or not is_instance_valid(_clones[index]):
			_clones.remove_at(index)
	return _clones.size()


# 阶段结束时清理本阶段召唤的分身。
func _kill_clones() -> void:
	for clone in _clones:
		if clone != null and is_instance_valid(clone):
			clone.die()
	_clones.clear()
