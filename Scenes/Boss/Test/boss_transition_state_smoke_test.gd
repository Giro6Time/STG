extends Node

# Boss 转阶段状态冒烟测试：验证过渡阶段无敌/无接触伤害、通用清场与 PhaseMachine 关机清理。
# 遵循双层防挂死：脚本内帧计数硬超时 + 引擎级 --quit-after。

const BOSS_SCENE: PackedScene = preload("res://Scenes/Boss/boss_base.tscn")
const BULLET_LAYER_SCENE: PackedScene = preload("res://Scenes/BulletLayer/bullet_layer.tscn")
const ENEMY_SCENE: PackedScene = preload("res://Scenes/Enemy/enemy_base.tscn")
const TOMATO_BULLET_SCENE: PackedScene = preload("res://Scenes/Bullet/ConcreateScene/TomatoBullet.tscn")
const PLAYER_BULLET_SCENE: PackedScene = preload("res://Scenes/Bullet/ConcreateScene/PlayerBullet.tscn")
const HARD_TIMEOUT_FRAMES: int = 1200


class DummyBody:
	extends Node2D
	var damage_taken: int = 0

	func take_damage(amount: int) -> void:
		damage_taken += amount


var _failures: Array[String] = []
var _check_count: int = 0
var _finished: bool = false
var _frame_count: int = 0
var _shutdown_completed_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _process(_delta: float) -> void:
	_frame_count += 1
	if _frame_count > HARD_TIMEOUT_FRAMES and not _finished:
		push_error("Boss transition state smoke test hard timeout after %d frames" % HARD_TIMEOUT_FRAMES)
		_finished = true
		get_tree().quit(1)


func _run() -> void:
	# 1) 初始玩法阶段可受伤
	var boss: Boss = BOSS_SCENE.instantiate() as Boss
	(boss.get_node("Phases/Phase1To2Transition") as FlowPhase).is_transition_phase = true
	add_child(boss)
	await get_tree().process_frame
	_check(not boss.is_invulnerable(), "初始玩法阶段应为可受伤")

	# 1b) 触发源替换后的配置陷阱：hp_ratio_below 仍 >=0 但未配置有效血量转场时，
	#     伤害不应被旧阈值钳制（否则玩家打不掉血形成软锁）。
	var active_ref: FlowPhase = boss.active_phase
	var original_phase_id: int = boss.current_phase
	var original_ratio: float = active_ref.hp_ratio_below
	var original_keys: Array[String] = active_ref.transition_keys.duplicate()
	var original_targets: Array[int] = active_ref.transition_target_phase_ids.duplicate()

	# 1b-1) 有 hp_ratio_below 但没有 hp_threshold 映射
	active_ref.hp_ratio_below = 0.5
	active_ref.transition_keys.clear()
	active_ref.transition_keys.append("next")
	boss.take_damage(60)
	_check(boss.hp == 40, "未配置有效血量转场时不应钳制伤害（期望 40，实际 %d）" % boss.hp)
	await get_tree().process_frame
	_check(boss.current_phase == original_phase_id, "未配置有效血量转场时不应切换阶段")

	# 1b-2) 有 hp_threshold 映射但目标阶段 id 不存在（如 999）
	active_ref.hp_ratio_below = 0.5
	active_ref.transition_keys.clear()
	active_ref.transition_keys.append("hp_threshold")
	active_ref.transition_target_phase_ids.clear()
	active_ref.transition_target_phase_ids.append(999)
	boss.hp = boss.max_hp
	boss.take_damage(60)
	_check(boss.hp == 40, "目标阶段不存在时不应钳制伤害（期望 40，实际 %d）" % boss.hp)
	await get_tree().process_frame
	_check(boss.current_phase == original_phase_id, "目标阶段不存在时不应切换阶段")

	active_ref.hp_ratio_below = original_ratio
	active_ref.transition_keys.clear()
	for key in original_keys:
		active_ref.transition_keys.append(key)
	active_ref.transition_target_phase_ids.clear()
	for target_id in original_targets:
		active_ref.transition_target_phase_ids.append(target_id)
	boss.hp = boss.max_hp

	# 2) 清场：1 发敌弹 + 1 发玩家子弹 + 2 个小怪
	var layer: BulletLayer = BULLET_LAYER_SCENE.instantiate() as BulletLayer
	add_child(layer)
	await get_tree().process_frame
	layer.spawn_bullet(TOMATO_BULLET_SCENE, Vector2(300.0, 300.0), {
		"direction": Vector2.DOWN,
		"collision_layer": CollisionLayers.ENEMY_BULLET,
		"collision_mask": CollisionLayers.ENEMY_BULLET_MASK
	})
	layer.spawn_bullet(PLAYER_BULLET_SCENE, Vector2(200.0, 400.0), {
		"direction": Vector2.UP,
		"collision_layer": CollisionLayers.PLAYER_BULLET,
		"collision_mask": CollisionLayers.PLAYER_BULLET_MASK
	})
	for index in range(2):
		var enemy: Enemy = ENEMY_SCENE.instantiate() as Enemy
		enemy.auto_shoot = false
		enemy.position = Vector2(120.0 + index * 80.0, 200.0)
		add_child(enemy)
	await get_tree().process_frame
	_check(get_tree().get_nodes_in_group("enemies").size() == 3, "清场前应存在 Boss + 2 个小怪")

	boss.clear_battlefield()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(_count_enemy_bullets(layer) == 0, "清场后敌弹应清空")
	_check(_count_active_bullets(layer) == 1, "清场不应清掉玩家子弹")
	_check(
		get_tree().get_nodes_in_group("enemies").size() == 1
		and get_tree().get_nodes_in_group("enemies")[0] == boss,
		"清场只移除小怪，不应误杀 Boss 自身"
	)

	# 3) 接触伤害 + 转阶段无敌
	var dummy := DummyBody.new()
	add_child(dummy)
	boss._on_body_entered(dummy)
	_check(dummy.damage_taken == boss.contact_damage, "正常阶段接触应造成伤害")
	dummy.damage_taken = 0

	boss.phase_machine.transition_to_phase_id(101)
	await get_tree().process_frame
	_check(boss.current_phase == 101, "应进入过渡 Phase 101")
	_check(boss.is_invulnerable(), "过渡 Phase 中应无敌")
	var hp_before: int = boss.hp
	boss.take_damage(10)
	_check(boss.hp == hp_before, "过渡 Phase 中 take_damage 不应扣血")
	boss._on_body_entered(dummy)
	_check(dummy.damage_taken == 0, "过渡 Phase 中接触不应造成伤害")

	boss.phase_machine.transition_to_phase_id(2)
	await get_tree().process_frame
	_check(not boss.is_invulnerable(), "回到玩法阶段应恢复可受伤")
	boss.take_damage(10)
	_check(boss.hp == hp_before - 10, "玩法阶段应正常扣血")
	boss._on_body_entered(dummy)
	_check(dummy.damage_taken == boss.contact_damage, "玩法阶段接触伤害应恢复")

	# 4) shutdown 清理（含幂等：重复 shutdown 只广播一次 shutdown_completed）
	boss.phase_machine.shutdown_completed.connect(_on_shutdown_completed)
	boss.phase_machine.shutdown()
	boss.phase_machine.shutdown()
	_check(_shutdown_completed_count == 1, "重复 shutdown 只应广播一次 shutdown_completed（实际 %d）" % _shutdown_completed_count)
	_check(boss.phase_machine.active_phase == null, "shutdown 后 active_phase 为 null")
	_check(boss.phase_machine.get_active_phase_id() == 0, "shutdown 后 active_phase_id 为 0")
	_check(boss.active_phase == null, "shutdown 后 Boss.active_phase 应同步清空")
	_check(boss.current_phase == 0, "shutdown 后 Boss.current_phase 应同步归零")
	await get_tree().create_timer(0.1).timeout
	_check(boss.phase_machine.active_phase == null, "shutdown 后 PhaseMachine 不应继续驱动")

	# 关机应保持：再次请求切换阶段不能唤醒 PhaseMachine（例如死亡演出期间点预览面板）。
	var revived: bool = boss.phase_machine.transition_to_phase_id(101)
	_check(not revived, "shutdown 后 transition_to_phase_id 应返回 false")
	_check(boss.phase_machine.active_phase == null, "shutdown 后调用切换不应复活 PhaseMachine")
	await get_tree().create_timer(0.05).timeout
	_check(boss.phase_machine.active_phase == null, "shutdown 后等待若干帧仍不应恢复推进")

	# 5) setup 重新启用：关机契约不破坏重新初始化
	boss.phase_machine.setup(boss)
	_check(boss.phase_machine.active_phase != null, "重新 setup 后 active_phase 应恢复")
	_check(boss.phase_machine.get_active_phase_id() == 0, "重新 setup 后应回到 boss_base 的第一个阶段 Intro（id 0）")
	_check(boss.phase_machine.transition_to_phase_id(101), "重新 setup 后应允许切换阶段")

	_finish()


func _on_shutdown_completed() -> void:
	_shutdown_completed_count += 1


func _count_enemy_bullets(layer: BulletLayer) -> int:
	var count: int = 0
	for child in layer.active_bullets.get_children():
		var bullet: BulletBase = child as BulletBase
		if bullet != null and (bullet.collision_layer & CollisionLayers.ENEMY_BULLET) != 0:
			count += 1
	return count


func _count_active_bullets(layer: BulletLayer) -> int:
	var count: int = 0
	for child in layer.active_bullets.get_children():
		if child is BulletBase:
			count += 1
	return count


func _finish() -> void:
	_finished = true
	if _failures.is_empty():
		print("Boss transition state smoke test passed: %d checks" % _check_count)
		get_tree().quit(0)
		return

	for failure in _failures:
		push_error("Boss transition state smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_check_count += 1
	if not condition:
		_failures.append(message)
