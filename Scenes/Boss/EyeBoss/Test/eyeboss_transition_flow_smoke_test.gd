extends Node

# EyeBoss 转阶段流程集成冒烟测试：验证插入式转阶段 Phase、触发源可替换、清场、
# 无敌锁血、SC 暗红背景、2SC 尾裂口形态切换（2NS 不得提前变身）。
# 遵循双层防挂死：脚本内帧计数硬超时 + 引擎级 --quit-after。

const ENEMY_SCENE: PackedScene = preload("res://Scenes/Enemy/enemy_base.tscn")
const TOMATO_BULLET_SCENE: PackedScene = preload("res://Scenes/Bullet/ConcreateScene/TomatoBullet.tscn")
const PLAYER_BULLET_SCENE: PackedScene = preload("res://Scenes/Bullet/ConcreateScene/PlayerBullet.tscn")
const HARD_TIMEOUT_FRAMES: int = 3000

var _failures: Array[String] = []
var _check_count: int = 0
var _finished: bool = false
var _frame_count: int = 0
var _manager: LevelManager
var _background: ArenaBackground
var _layer: BulletLayer


func _ready() -> void:
	call_deferred("_run")


func _process(_delta: float) -> void:
	_frame_count += 1
	if _frame_count > HARD_TIMEOUT_FRAMES and not _finished:
		push_error("EyeBoss transition flow smoke test hard timeout after %d frames" % HARD_TIMEOUT_FRAMES)
		_finished = true
		get_tree().quit(1)


func _run() -> void:
	_manager = get_parent() as LevelManager
	_background = _manager.get_node("ArenaBackground") as ArenaBackground
	_layer = _manager.get_node("BulletLayer") as BulletLayer

	# 0) 等 Boss 生成
	_check(await _wait_until(func() -> bool: return _manager.boss != null, 3.0), "Boss 应在 3 秒内生成")
	if _manager.boss == null:
		_finish()
		return

	var boss: EyeBoss = _manager.boss as EyeBoss
	_check(boss != null, "Boss 应为 EyeBoss")
	if boss == null:
		_finish()
		return

	var initial_rotation: float = boss.sprite_rotation_degrees
	_check(boss.current_phase == 1, "初始阶段应为 1（1NS）")
	_check(not boss.is_invulnerable(), "初始不应无敌")
	_check(not boss.is_maw_form(), "初始不应是裂口形态")
	_check(_background.get_theme_id() == ArenaBackground.THEME_DEFAULT, "初始背景应为 default")

	# 1) 触发源可替换：把 Phase1 临时改成计时驱动（不靠 HP）
	var phase1 := boss.get_node("Phases/Phase1") as FlowPhase
	phase1.hp_ratio_below = -1.0
	phase1.auto_transition_after = 0.05
	phase1.transition_keys.clear()
	phase1.transition_keys.append("next")

	# 注入敌弹 / 玩家子弹 / 小怪，供清场断言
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
	_manager.add_child(injected_enemy)
	await get_tree().process_frame
	var hp_before: int = boss.hp

	# 2) 等待进入过渡 Phase 101
	_check(await _wait_until(func() -> bool: return boss.current_phase == 101, 1.0), "计时驱动应触发进入过渡 Phase 101")
	await get_tree().process_frame
	_check(boss.active_phase != null and boss.active_phase.is_transition_phase, "Phase 101 应为过渡 Phase")
	_check(boss.is_invulnerable(), "过渡 Phase 101 中应无敌")
	boss.take_damage(50)
	_check(boss.hp == hp_before, "过渡 Phase 中 take_damage 不应扣血")
	_check(_count_enemy_bullets() == 0, "过渡 Phase 应清空敌方子弹")
	_check(_count_active_bullets() == 1, "过渡 Phase 应保留玩家子弹")
	_check(not is_instance_valid(injected_enemy) or injected_enemy.is_queued_for_deletion(), "过渡 Phase 应清除小怪")
	_check(_background.get_theme_id() == ArenaBackground.THEME_DARK_RED, "进入 1SC 过渡时应切暗红背景")

	# 3) 过渡结束进入 Phase 2
	_check(await _wait_until(func() -> bool: return boss.current_phase == 2, 2.0), "过渡 101 应进入 Phase 2（1SC）")
	_check(not boss.is_invulnerable(), "进入 1SC 后应恢复可受伤")
	_check(_background.get_theme_id() == ArenaBackground.THEME_DARK_RED, "1SC 背景应保持暗红")
	_check(boss.hp == hp_before, "过渡期间血量应保持不变")

	# 4) HP 60%：1SC -> 2NS（单次大伤害超过 60% 血线，验证溢出截断不连跳）
	boss.take_damage(350)
	_check(await _wait_until(func() -> bool: return boss.current_phase == 102, 1.0), "单次大伤害应进入过渡 Phase 102")
	_check(boss.is_invulnerable(), "过渡 Phase 102 中应无敌")
	_check(_background.get_theme_id() == ArenaBackground.THEME_DEFAULT, "进入 2NS 过渡时背景应恢复默认")
	_check(await _wait_until(func() -> bool: return boss.current_phase == 3, 2.0), "过渡 102 应进入 Phase 3（2NS）")
	_check(not boss.is_invulnerable(), "进入 2NS 后应恢复可受伤")
	_check(boss.hp == 300, "非致命溢出伤害应截断在当前血线（期望 300，实际 %d）" % boss.hp)
	await get_tree().create_timer(0.1).timeout
	_check(boss.current_phase == 3, "截断后应停留在 2NS，不应自动连跳到下一过渡")
	_check(not boss.is_maw_form(), "2NS 不应提前切换裂口形态")
	_check((boss.get_sprite() as Sprite2D).texture == boss.phase1_texture, "2NS 贴图应仍为完整眼球")

	# 5) HP 40%：2NS -> 2SC
	boss.take_damage(boss.hp - 200)
	_check(await _wait_until(func() -> bool: return boss.current_phase == 103, 1.0), "HP 40% 应进入过渡 Phase 103")
	_check(_background.get_theme_id() == ArenaBackground.THEME_DARK_RED, "进入 2SC 过渡时应切暗红背景")
	_check(await _wait_until(func() -> bool: return boss.current_phase == 4, 2.0), "过渡 103 应进入 Phase 4（2SC）")
	_check(not boss.is_invulnerable(), "进入 2SC 后应恢复可受伤")
	_check(not boss.is_maw_form(), "2SC 战斗中不应提前切换裂口形态")

	# 6) HP 20%：2SC -> 3SC（裂口特效）
	boss.take_damage(boss.hp - 100)
	_check(await _wait_until(func() -> bool: return boss.current_phase == 104, 1.0), "HP 20% 应进入过渡 Phase 104")
	_check(boss.is_invulnerable(), "过渡 Phase 104 中应无敌")
	_check(_background.get_theme_id() == ArenaBackground.THEME_DARK_RED, "2SC→3SC 背景应保持暗红")
	_check(not boss.is_maw_form(), "裂口旋转结束前不应切换形态")
	_check(await _wait_until(func() -> bool: return boss.is_maw_form(), 1.5), "裂口特效应在 104 中切换裂口形态")
	_check((boss.get_sprite() as Sprite2D).texture == boss.phase2_texture, "裂口形态贴图应为 phase2_texture")
	_check(await _wait_until(func() -> bool: return boss.current_phase == 5, 2.0), "过渡 104 应进入 Phase 5（3SC）")
	_check(not boss.is_invulnerable(), "进入 3SC 后应恢复可受伤")
	_check(_background.get_theme_id() == ArenaBackground.THEME_DARK_RED, "3SC 背景应保持暗红")
	_check(boss.is_maw_form(), "3SC 应保持裂口形态")
	_check(boss.hp == 100, "3SC 血量应为 100")
	_check(boss.active_phase != null and boss.active_phase.get_phase_label() == "3SC", "当前阶段标签应为 3SC")
	_check(
		is_equal_approx(boss.sprite_rotation_degrees, initial_rotation),
		"进入 3SC 时 Boss 旋转应回到初始朝向（实际 %f，期望 %f）" % [boss.sprite_rotation_degrees, initial_rotation]
	)

	_finish()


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
		print("EyeBoss transition flow smoke test passed: %d checks" % _check_count)
		get_tree().quit(0)
		return

	for failure in _failures:
		push_error("EyeBoss transition flow smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_check_count += 1
	if not condition:
		_failures.append(message)
