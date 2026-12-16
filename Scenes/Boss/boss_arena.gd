class_name BossArena
extends RefCounted

## Boss 战斗场地工具：屏幕尺寸、随机落点、边界钳制、左右镜像、玩家查找。
## 所有 Pattern 共用这一份，避免 640/720、边界和取玩家逻辑散落在各处。

## 仅在拿不到 viewport 时使用的兜底尺寸（与 project.godot 保持一致）。
const FALLBACK_SCREEN_SIZE: Vector2 = Vector2(640.0, 720.0)


static func get_screen_size(tree: SceneTree) -> Vector2:
	if tree != null and tree.root != null:
		return tree.root.get_visible_rect().size
	return FALLBACK_SCREEN_SIZE


static func pick_random_x(tree: SceneTree, margin_x: float) -> float:
	var width: float = get_screen_size(tree).x
	return randf_range(margin_x, width - margin_x)


static func clamp_to_screen(tree: SceneTree, point: Vector2, margin: float) -> Vector2:
	var size: Vector2 = get_screen_size(tree)
	return Vector2(
		clampf(point.x, margin, size.x - margin),
		clampf(point.y, margin, size.y - margin)
	)


# 以屏幕垂直中线为轴镜像 x。
static func mirror_x(tree: SceneTree, x: float) -> float:
	return get_screen_size(tree).x - x


# 优先取阶段运行数据里的玩家，测试场景没有 Player 节点时回退到 players group。
static func get_player(runtime_data: FlowPhaseRuntimeData, tree: SceneTree) -> Node2D:
	if runtime_data != null and runtime_data.player != null and is_instance_valid(runtime_data.player):
		return runtime_data.player

	if tree != null:
		return tree.get_first_node_in_group(BulletSpawnRule.PLAYER_GROUP) as Node2D

	return null
