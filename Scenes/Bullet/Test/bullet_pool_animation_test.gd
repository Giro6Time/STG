extends Node

# 冒烟测试：验证子弹对象池复用后动画状态被正确复位。
# 期望语义：每次生成都从第 0 帧开始播放；回收进池后动画停止，
# 避免同一波次中"新实例 + 复用实例"动画相位参差不齐。
# 防挂死：脚本内帧计数硬超时 + 外部 --quit-after 双层保护。

const BULLET_LAYER_SCENE: PackedScene = preload("res://Scenes/BulletLayer/bullet_layer.tscn")
const ENEMY_BULLET_SCENE: PackedScene = preload("res://Scenes/Bullet/ConcreateScene/TomatoBullet.tscn")
const HARD_TIMEOUT_FRAMES: int = 300

var _finished: bool = false
var _frame_count: int = 0
var _failed: bool = false


func _ready() -> void:
	call_deferred("_run")


func _process(_delta: float) -> void:
	_frame_count += 1
	if _frame_count > HARD_TIMEOUT_FRAMES and not _finished:
		push_error("bullet pool animation test hard timeout after %d frames" % HARD_TIMEOUT_FRAMES)
		_finished = true
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if condition:
		return
	_failed = true
	push_error("bullet pool animation test failed: " + message)


func _run() -> void:
	var layer: BulletLayer = BULLET_LAYER_SCENE.instantiate() as BulletLayer
	add_child(layer)

	var first: BulletBase = layer.spawn_bullet(ENEMY_BULLET_SCENE, Vector2(100.0, 100.0))
	var first_sprite: AnimatedSprite2D = first.get_node("AnimatedSprite2D") as AnimatedSprite2D

	_check(first_sprite.frame == 0, "首次生成应从第 0 帧开始（实际 %d）" % first_sprite.frame)
	_check(
		is_zero_approx(first_sprite.frame_progress),
		"首次生成帧进度应为 0（实际 %f）" % first_sprite.frame_progress
	)
	_check(first_sprite.is_playing(), "首次生成动画应在播放")

	# 人为写入池化残留，模拟复用前动画已推进到任意位置。
	first_sprite.frame = 4
	first_sprite.frame_progress = 0.5
	first.recycle()
	# recycle 通过 call_deferred 执行，等两帧确保已进池。
	await get_tree().process_frame
	await get_tree().process_frame

	_check(not first_sprite.is_playing(), "回收进池后动画应停止")
	_check(first_sprite.frame == 0, "回收进池后应复位到第 0 帧（实际 %d）" % first_sprite.frame)
	_check(
		is_zero_approx(first_sprite.frame_progress),
		"回收进池后帧进度应复位为 0（实际 %f）" % first_sprite.frame_progress
	)

	var second: BulletBase = layer.spawn_bullet(ENEMY_BULLET_SCENE, Vector2(200.0, 100.0))
	var second_sprite: AnimatedSprite2D = second.get_node("AnimatedSprite2D") as AnimatedSprite2D

	_check(second == first, "第二次生成应复用对象池中的同一实例")
	_check(second_sprite.frame == 0, "池中复用后再生成应从第 0 帧开始（实际 %d）" % second_sprite.frame)
	_check(
		is_zero_approx(second_sprite.frame_progress),
		"池中复用后再生成帧进度应为 0（实际 %f）" % second_sprite.frame_progress
	)
	_check(second_sprite.is_playing(), "池中复用后再生成动画应在播放")

	_finished = true
	if _failed:
		get_tree().quit(1)
	else:
		print("bullet pool animation test passed")
		get_tree().quit(0)
