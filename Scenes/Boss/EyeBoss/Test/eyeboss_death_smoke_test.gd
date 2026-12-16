extends Node

# EyeBoss 死亡演出冒烟测试：验证死亡生命周期（death_started/died 时序、清场、幂等）、
# 抖动 + 粒子 + 碎块下落演出时长与屏幕震动清理。
# 遵循双层防挂死：脚本内帧计数硬超时 + 引擎级 --quit-after。

const EYE_BOSS_SCENE: PackedScene = preload("res://Scenes/Boss/EyeBoss/eye_boss.tscn")
const BULLET_LAYER_SCENE: PackedScene = preload("res://Scenes/BulletLayer/bullet_layer.tscn")
const ENEMY_SCENE: PackedScene = preload("res://Scenes/Enemy/enemy_base.tscn")
const TOMATO_BULLET_SCENE: PackedScene = preload("res://Scenes/Bullet/ConcreateScene/TomatoBullet.tscn")
const PLAYER_BULLET_SCENE: PackedScene = preload("res://Scenes/Bullet/ConcreateScene/PlayerBullet.tscn")
const HARD_TIMEOUT_FRAMES: int = 1200

var _failures: Array[String] = []
var _check_count: int = 0
var _finished: bool = false
var _frame_count: int = 0
var _death_started_count: int = 0
var _died_count: int = 0
var _layer: BulletLayer


func _ready() -> void:
	call_deferred("_run")


func _process(_delta: float) -> void:
	_frame_count += 1
	if _frame_count > HARD_TIMEOUT_FRAMES and not _finished:
		push_error("EyeBoss death smoke test hard timeout after %d frames" % HARD_TIMEOUT_FRAMES)
		_finished = true
		get_tree().quit(1)


func _run() -> void:
	_layer = BULLET_LAYER_SCENE.instantiate() as BulletLayer
	add_child(_layer)
	var camera := ScreenShakeCamera.new()
	camera.position = Vector2(320.0, 360.0)
	add_child(camera)

	var boss: EyeBoss = EYE_BOSS_SCENE.instantiate() as EyeBoss
	add_child(boss)
	await get_tree().process_frame

	var seq := boss.get_node("DeathSequence") as EyeBossDeathSequence
	_check(seq != null, "EyeBoss 应挂有 DeathSequence 节点")
	if seq == null:
		_finish()
		return

	seq.shake_duration = 0.15
	seq.fragment_duration = 0.12
	boss.death_started.connect(_on_death_started)
	boss.died.connect(_on_died)

	# 注入敌弹 / 玩家子弹 / 小怪
	_layer.spawn_bullet(TOMATO_BULLET_SCENE, Vector2(400.0, 300.0), {
		"direction": Vector2.DOWN,
		"collision_layer": CollisionLayers.ENEMY_BULLET,
		"collision_mask": CollisionLayers.ENEMY_BULLET_MASK
	})
	_layer.spawn_bullet(PLAYER_BULLET_SCENE, Vector2(150.0, 400.0), {
		"direction": Vector2.UP,
		"collision_layer": CollisionLayers.PLAYER_BULLET,
		"collision_mask": CollisionLayers.PLAYER_BULLET_MASK
	})
	var injected_enemy: Enemy = ENEMY_SCENE.instantiate() as Enemy
	injected_enemy.auto_shoot = false
	injected_enemy.position = Vector2(500.0, 200.0)
	add_child(injected_enemy)
	await get_tree().process_frame

	var sprite := boss.get_sprite() as Sprite2D
	boss.take_damage(boss.max_hp)

	# 立即断言
	_check(boss.is_defeated(), "致命伤害后 is_defeated 应为 true")
	_check(boss.is_invulnerable(), "死亡演出中应保持无敌")
	_check(boss.phase_machine.active_phase == null, "死亡时 PhaseMachine 应已关机清空 active_phase")
	_check(boss.active_phase == null, "死亡时 Boss.active_phase 应同步清空")
	_check(boss.current_phase == 0, "死亡时 Boss.current_phase 应同步归零")
	_check(_death_started_count == 1, "death_started 应立即发一次")
	_check(_died_count == 0, "死亡演出结束前不应发 died")
	_check(is_instance_valid(boss) and not boss.is_queued_for_deletion(), "演出期间 Boss 不应立即释放")
	_check(seq.is_playing(), "死亡演出应已开始播放")
	_check(camera.is_shaking(), "死亡抖动应触发屏幕震动")
	_check(not is_instance_valid(injected_enemy) or injected_enemy.is_queued_for_deletion(), "死亡清场应清除小怪")
	boss.take_damage(10)
	_check(boss.hp == 0, "死亡演出中 take_damage 不应再改变血量")
	boss.die()
	_check(_death_started_count == 1, "重复 die() 不应重复触发 death_started")

	await get_tree().process_frame
	_check(_count_enemy_bullets() == 0, "死亡清场应清空敌方子弹")
	_check(_count_active_bullets() == 1, "死亡清场应保留玩家子弹")
	_check(_died_count == 0, "一帧后仍不应发 died")

	await get_tree().create_timer(0.05).timeout
	_check(_died_count == 0, "抖动中段不应发 died")
	_check(sprite.visible, "抖动中段 Boss 主贴图应仍可见")
	_check(seq.is_playing(), "抖动中段死亡演出应仍在播放")

	_check(await _wait_until(func() -> bool: return _died_count == 1, 1.0), "死亡演出应在 1 秒内结束并发 died")
	_check(_died_count == 1, "died 只能发一次")
	await get_tree().process_frame
	_check(not is_instance_valid(boss), "died 后 Boss 应被移除")
	await get_tree().create_timer(0.05).timeout
	_check(not camera.is_shaking(), "抖动结束后屏幕震动应停止")
	_check(camera.offset == Vector2.ZERO, "屏幕震动结束后 offset 应归零")

	_finish()


func _on_death_started() -> void:
	_death_started_count += 1


func _on_died() -> void:
	_died_count += 1


func _wait_until(condition: Callable, timeout_seconds: float) -> bool:
	var start_ms: int = Time.get_ticks_msec()
	var timeout_ms: int = int(timeout_seconds * 1000.0)
	while Time.get_ticks_msec() - start_ms < timeout_ms:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()


func _count_enemy_bullets() -> int:
	var count: int = 0
	for child in _layer.active_bullets.get_children():
		var bullet: BulletBase = child as BulletBase
		if bullet != null and (bullet.collision_layer & CollisionLayers.ENEMY_BULLET) != 0:
			count += 1
	return count


func _count_active_bullets() -> int:
	var count: int = 0
	for child in _layer.active_bullets.get_children():
		if child is BulletBase:
			count += 1
	return count


func _finish() -> void:
	_finished = true
	if _failures.is_empty():
		print("EyeBoss death smoke test passed: %d checks" % _check_count)
		get_tree().quit(0)
		return

	for failure in _failures:
		push_error("EyeBoss death smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_check_count += 1
	if not condition:
		_failures.append(message)
