extends BulletBase

## 番茄弹：对象池复用后必须显式复位 AnimatedSprite2D。
## autoplay 只在节点首次进入场景树（_ready）时触发一次，
## 复用进树不会重播；若不复位，会接着池中已推进的帧继续播放。
## 注意：play() 传入同名动画不会重置帧，必须先 stop()。
## 另外：发射方未显式注入 motion 时（如 Enemy.delay_shooting），
## 使用默认直线弹，与 PlayerBullet 的兜底策略一致。

const SPRITE_PATH: NodePath = ^"AnimatedSprite2D"
const ANIMATION_NAME: StringName = &"default"
const DEFAULT_SPEED: float = 200.0
const DEFAULT_DIRECTION: Vector2 = Vector2.DOWN


# 注：TomatoBullet 被大量用于测试，这里注入默认 Motion 仅为方便调试；普通弹幕子弹不需要这样做。
func setup(owner_layer: BulletLayer, spawn_position: Vector2, init_data: Dictionary = {}) -> void:
	super.setup(owner_layer, spawn_position, init_data)

	# 发射方已提供运动策略时优先使用，不覆盖。
	if motion != null:
		return

	var direction: Vector2 = init_data.get("direction", DEFAULT_DIRECTION)
	if direction.length_squared() < 0.0001:
		direction = DEFAULT_DIRECTION

	var linear := LinearMotion.new()
	linear.speed = float(init_data.get("speed", DEFAULT_SPEED))
	linear.setup(self, {"direction": direction})
	motion = linear


func _on_spawned() -> void:
	# setup 可能早于入树（如测试中先 setup 再 add_child），
	# 因此用 get_node_or_null 而不是 @onready 缓存，避免空引用。
	var sprite: AnimatedSprite2D = get_node_or_null(SPRITE_PATH) as AnimatedSprite2D
	if sprite == null:
		return
	sprite.stop()
	sprite.play(ANIMATION_NAME)


func _on_despawned() -> void:
	var sprite: AnimatedSprite2D = get_node_or_null(SPRITE_PATH) as AnimatedSprite2D
	if sprite == null:
		return
	sprite.stop()
