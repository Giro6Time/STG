class_name BossTwinAimedShotPattern
extends BossAttackPattern

## 左前/右前两点齐射自机狙（单次）。
## 配合动作序列里的 BossWaitPattern 形成低频连射，避免为频率再写计时逻辑。

@export var left_offset: Vector2 = Vector2(-32, 36)
@export var right_offset: Vector2 = Vector2(32, 36)
@export var bullet_speed: float = 150.0
@export var bullet_lifetime: float = 6.0
@export var damage: int = 1

var _spawn_rule: BulletSpawnRule = BulletSpawnRule.new()


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running:
		return

	_fire_pair(runtime_data)
	mark_completed()


# 左右两点同时朝玩家当前位置发射。
func _fire_pair(runtime_data: FlowPhaseRuntimeData) -> void:
	var boss: Boss = get_owner_as_boss()
	if boss == null:
		return

	var player: Node2D = get_player_node(runtime_data)
	if player == null:
		return

	var boss_position: Vector2 = boss.global_position
	var player_position: Vector2 = player.global_position
	_fire_one(boss, boss_position + left_offset, player_position)
	_fire_one(boss, boss_position + right_offset, player_position)


func _fire_one(boss: Boss, from: Vector2, target: Vector2) -> void:
	var direction: Vector2 = target - from
	if direction.length() <= 0.001:
		direction = Vector2.DOWN

	_spawn_rule.bullet_speed = bullet_speed
	_spawn_rule.damage = damage
	_spawn_rule.bullet_lifetime = bullet_lifetime
	_spawn_rule.spawn_bullet(
		get_bullet_layer(),
		boss.get_bullet_scene(),
		from,
		direction.normalized(),
		boss.get_enemy_bullet_init_data()
	)
