extends Node

# 冒烟测试：验证番茄弹（敌方子弹）在发射方未显式注入 motion 时，
# 会退化为沿 init_data["direction"] 飞行的直线弹。
# 覆盖 Enemy.delay_shooting / gameover 集成测试共用的"只传 direction"路径。
# 防挂死：脚本内帧计数硬超时 + 外部 --quit-after 双层保护。

const BULLET_LAYER_SCENE: PackedScene = preload("res://Scenes/BulletLayer/bullet_layer.tscn")
const ENEMY_BULLET_SCENE: PackedScene = preload("res://Scenes/Bullet/ConcreateScene/TomatoBullet.tscn")
const HARD_TIMEOUT_FRAMES: int = 300
const OBSERVE_FRAMES: int = 10

var _finished: bool = false
var _frame_count: int = 0
var _failed: bool = false


func _ready() -> void:
	call_deferred("_run")


func _process(_delta: float) -> void:
	_frame_count += 1
	if _frame_count > HARD_TIMEOUT_FRAMES and not _finished:
		push_error("bullet default motion test hard timeout after %d frames" % HARD_TIMEOUT_FRAMES)
		_finished = true
		get_tree().quit(1)


func _check(condition: bool, message: String) -> void:
	if condition:
		return
	_failed = true
	push_error("bullet default motion test failed: " + message)


func _run() -> void:
	var layer: BulletLayer = BULLET_LAYER_SCENE.instantiate() as BulletLayer
	add_child(layer)

	var bullet: BulletBase = layer.spawn_bullet(
		ENEMY_BULLET_SCENE,
		Vector2(100.0, 300.0),
		{"direction": Vector2.UP}
	)
	var start_position: Vector2 = bullet.global_position

	for _i in range(OBSERVE_FRAMES):
		await get_tree().process_frame

	var moved: Vector2 = bullet.global_position - start_position
	_check(moved.y < -1.0, "默认直线弹应沿 direction 移动（实际 y 位移 %f）" % moved.y)
	_check(absf(moved.x) < 0.01, "默认直线弹不应横向偏移（实际 x 位移 %f）" % moved.x)

	_finished = true
	if _failed:
		get_tree().quit(1)
	else:
		print("bullet default motion test passed")
		get_tree().quit(0)
