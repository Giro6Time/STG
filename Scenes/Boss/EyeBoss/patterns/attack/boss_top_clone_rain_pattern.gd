class_name BossTopCloneRainPattern
extends FlowPattern

## 屏幕顶部持续刷直线分身：低血量、可击破、垂直向下 ±angle 度。

@export var initial_delay: float = 1.0
@export var spawn_interval: float = 0.55
@export var clone_scene: PackedScene
@export var clone_hp: int = 6
@export var margin_x: float = 40.0
@export var spawn_y: float = -20.0
@export var speed_min: float = 110.0
@export var speed_max: float = 160.0
## 相对垂直向下的随机角度（度）。
@export var angle_degrees: float = 10.0

var _timer: float = 0.0
var _clones: Array[EyeBossClone] = []


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)
	_timer = initial_delay
	_clones.clear()


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running:
		return

	_timer -= runtime_data.delta
	if _timer > 0.0:
		return

	_timer = spawn_interval
	_spawn_clone()


func stop_pattern() -> void:
	_kill_clones()
	super.stop_pattern()


func _spawn_clone() -> void:
	_prune_dead_clones()

	if clone_scene == null:
		return

	var owner_node: Node2D = get_owner_as_node2d()
	if owner_node == null:
		return

	var parent: Node = owner_node.get_parent()
	var clone: EyeBossClone = clone_scene.instantiate() as EyeBossClone
	if parent == null or clone == null:
		return

	clone.max_hp = clone_hp
	parent.add_child(clone)
	clone.global_position = Vector2(BossArena.pick_random_x(get_tree(), margin_x), spawn_y)

	var angle: float = deg_to_rad(randf_range(-angle_degrees, angle_degrees))
	var direction: Vector2 = Vector2.DOWN.rotated(angle)
	clone.start_straight(direction * randf_range(speed_min, speed_max))
	_clones.append(clone)


# 阶段结束/本体死亡时清理本阶段刷出的分身。
func _kill_clones() -> void:
	for clone in _clones:
		if clone != null and is_instance_valid(clone):
			clone.die()
	_clones.clear()


# 清理已经离开屏幕/被击破的失效引用，避免数组无界增长。
func _prune_dead_clones() -> void:
	for index in range(_clones.size() - 1, -1, -1):
		if _clones[index] == null or not is_instance_valid(_clones[index]):
			_clones.remove_at(index)
