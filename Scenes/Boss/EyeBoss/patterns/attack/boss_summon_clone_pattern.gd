class_name BossSummonClonePattern
extends BossAttackPattern

## 召唤分身：在 Boss 位置生成分身，并向屏幕另一侧"发射"到与本体左右对称的位置。
## 发射/停顿由分身自己完成；Pattern 停止（阶段结束/本体换阶段）时分身一起死亡。

@export var clone_scene: PackedScene
## 2NS 分身血量（比 2SC/3SC 的脆皮分身厚）。
@export var clone_hp: int = 60

var _clone: EyeBossClone = null


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)
	_kill_clone()

	if not _is_running or clone_scene == null:
		return

	var boss: Boss = get_owner_as_boss()
	if boss == null:
		return

	var parent: Node = boss.get_parent()
	var clone: EyeBossClone = clone_scene.instantiate() as EyeBossClone
	if parent == null or clone == null:
		return

	# max_hp 必须在入树前设置：Enemy._ready() 会用 max_hp 初始化 hp。
	clone.max_hp = clone_hp
	parent.add_child(clone)
	clone.global_position = boss.global_position
	var mirrored_x: float = BossArena.mirror_x(get_tree(), boss.global_position.x)
	clone.start_launch(Vector2(mirrored_x, boss.global_position.y))
	_clone = clone
	mark_completed()


func stop_pattern() -> void:
	_kill_clone()
	super.stop_pattern()


# 本体转阶段或死亡时，分身一起死亡。
func _kill_clone() -> void:
	if _clone != null and is_instance_valid(_clone):
		_clone.die()
	_clone = null
