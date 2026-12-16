extends Node

# 转场表现冒烟测试：背景节点/外部事件驱动、归位移动、清场 Pattern、Boss 外部事件转发。
# 遵循双层防挂死：脚本内帧计数硬超时 + 引擎级 --quit-after。

const ARENA_BACKGROUND_SCENE: PackedScene = preload("res://Scenes/Main/arena_background.tscn")
const BOSS_SCENE: PackedScene = preload("res://Scenes/Boss/boss_base.tscn")
const BULLET_LAYER_SCENE: PackedScene = preload("res://Scenes/BulletLayer/bullet_layer.tscn")
const ENEMY_SCENE: PackedScene = preload("res://Scenes/Enemy/enemy_base.tscn")
const TOMATO_BULLET_SCENE: PackedScene = preload("res://Scenes/Bullet/ConcreateScene/TomatoBullet.tscn")
const PLAYER_BULLET_SCENE: PackedScene = preload("res://Scenes/Bullet/ConcreateScene/PlayerBullet.tscn")
const HARD_TIMEOUT_FRAMES: int = 1200

var _failures: Array[String] = []
var _check_count: int = 0
var _finished: bool = false
var _frame_count: int = 0
var _received_event_name: String = ""
var _received_payload: Dictionary = {}


func _ready() -> void:
	call_deferred("_run")


func _process(_delta: float) -> void:
	_frame_count += 1
	if _frame_count > HARD_TIMEOUT_FRAMES and not _finished:
		push_error("Transition patterns smoke test hard timeout after %d frames" % HARD_TIMEOUT_FRAMES)
		_finished = true
		get_tree().quit(1)


func _run() -> void:
	# A. ArenaBackground
	var bg: ArenaBackground = ARENA_BACKGROUND_SCENE.instantiate() as ArenaBackground
	add_child(bg)
	await get_tree().process_frame
	_check(bg.get_theme_id() == ArenaBackground.THEME_DEFAULT, "背景初始为 default")
	_check(bg.color.is_equal_approx(bg.default_color), "背景初始颜色为 default_color")
	bg.set_background_theme(ArenaBackground.THEME_DARK_RED, 0.05)
	_check(bg.get_theme_id() == ArenaBackground.THEME_DARK_RED, "切换后主题 id 立即变为 dark_red")
	await get_tree().process_frame
	await get_tree().create_timer(0.12).timeout
	_check(bg.color.is_equal_approx(bg.dark_red_color), "淡入完成后颜色为暗红，实际 %s" % str(bg.color))
	bg.set_background_theme(ArenaBackground.THEME_DEFAULT, 0.0)
	_check(bg.color.is_equal_approx(bg.default_color), "0 秒切换立即恢复默认色")

	# B. StagePresentation 消费 Boss 外部事件切换背景
	var presentation := StagePresentation.new()
	add_child(presentation)
	presentation.handle_boss_external_event("phase_transition_presentation", {
		"target_phase": 2,
		"background_theme": "dark_red"
	})
	_check(bg.get_theme_id() == ArenaBackground.THEME_DARK_RED, "阶段表现事件应切换暗红背景")
	presentation.handle_boss_external_event("phase_transition_presentation", {
		"target_phase": 3,
		"background_theme": "default"
	})
	_check(bg.get_theme_id() == ArenaBackground.THEME_DEFAULT, "阶段表现事件应恢复默认背景")
	presentation.handle_boss_external_event("unknown_event", {})
	_check(bg.get_theme_id() == ArenaBackground.THEME_DEFAULT, "未识别事件不应影响当前背景")

	# C. BossRepositionMovement（固定时长 + smoothstep）
	var owner_node := Node2D.new()
	add_child(owner_node)
	owner_node.global_position = Vector2(100, 100)
	var move := BossRepositionMovement.new()
	add_child(move)
	move.target_position = Vector2(300, 200)
	move.duration = 0.8
	move.start_pattern(owner_node)
	var rd1 := FlowPhaseRuntimeData.new()
	rd1.setup(owner_node, 0.4, 0.4)
	move.update_pattern(rd1)
	_check(owner_node.global_position.is_equal_approx(Vector2(200, 150)), "0.4s 时应在中点")
	_check(not move.is_completed(), "0.4s 时归位未完成")
	var rd2 := FlowPhaseRuntimeData.new()
	rd2.setup(owner_node, 0.4, 0.8)
	move.update_pattern(rd2)
	_check(owner_node.global_position.is_equal_approx(Vector2(300, 200)), "0.8s 时到达目标点")
	_check(move.is_completed(), "到时后归位完成")

	# D. 已在目标点也要消耗完整 duration（提供读招窗口）
	move = BossRepositionMovement.new()
	add_child(move)
	move.target_position = Vector2(300, 200)
	move.duration = 0.8
	move.start_pattern(owner_node)
	var rd3 := FlowPhaseRuntimeData.new()
	rd3.setup(owner_node, 0.4, 0.4)
	move.update_pattern(rd3)
	_check(not move.is_completed(), "原地归位在 duration 未到前不应提前完成")
	var rd4 := FlowPhaseRuntimeData.new()
	rd4.setup(owner_node, 0.4, 0.8)
	move.update_pattern(rd4)
	_check(move.is_completed(), "原地归位到 duration 后完成")

	# E. BossClearFieldPattern 调用清场
	var boss: Boss = BOSS_SCENE.instantiate() as Boss
	add_child(boss)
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

	var clear_pattern := BossClearFieldPattern.new()
	add_child(clear_pattern)
	clear_pattern.start_pattern(boss)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(clear_pattern.is_completed(), "清场 Pattern 应立即完成")
	_check(
		_count_enemy_bullets(layer) == 0 and _count_active_bullets(layer) == 1,
		"清场 Pattern 清敌弹留玩家弹"
	)
	_check(get_tree().get_nodes_in_group("enemies").size() == 1, "清场 Pattern 清掉小怪且保留 Boss")

	# F. Boss 转发 BossExternalEventPattern 的外部事件到 Boss 对外信号
	var event_boss: Boss = BOSS_SCENE.instantiate() as Boss
	var external_pattern := BossExternalEventPattern.new()
	external_pattern.event_name = "test_event"
	external_pattern.payload = {"value": 7}
	external_pattern.complete_on_request = true
	event_boss.add_child(external_pattern)
	event_boss.external_event_requested.connect(_on_test_boss_external_event)
	add_child(event_boss)
	await get_tree().process_frame
	external_pattern.start_pattern(event_boss)
	_check(_received_event_name == "test_event", "Boss 应转发外部事件名")
	_check(int(_received_payload.get("value", -1)) == 7, "Boss 应转发外部事件 payload")
	_check(external_pattern.is_completed(), "complete_on_request 的外部事件 Pattern 应立即完成")

	_finish()


func _on_test_boss_external_event(event_name: String, payload: Dictionary) -> void:
	_received_event_name = event_name
	_received_payload = payload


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
		print("Transition patterns smoke test passed: %d checks" % _check_count)
		get_tree().quit(0)
		return

	for failure in _failures:
		push_error("Transition patterns smoke test failed: %s" % failure)
	get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	_check_count += 1
	if not condition:
		_failures.append(message)
