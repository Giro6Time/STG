class_name MultiStageMotion
extends BulletMotion

## 多段 Motion 基类：负责初始方向、当前朝向、阶段方向解析、AIM_PLAYER 快照。
## 子类只定义各阶段字段（first_/second_/third_），并在进入阶段时调用
## _resolve_stage_direction(...)，不要重复写方向解析。
##
## 阶段字段命名约定：子类使用这些前缀，基类据此做 Inspector 条件显示。
## 子类定义 *_direction_mode 字段时，setter 必须调用 notify_property_list_changed()，
## 否则 Inspector 不会按模式立即刷新显隐。
const STAGE_PREFIXES: Array[String] = ["first_", "second_", "third_"]

var _initial_direction: Vector2 = Vector2.DOWN
var _facing: Vector2 = Vector2.DOWN

func setup(_bullet: BulletBase, init_data: Dictionary = {}) -> void:
	_initial_direction = _read_direction(init_data)
	_facing = _initial_direction

## 读取 init_data.direction；零向量回退 DOWN。
func _read_direction(init_data: Dictionary) -> Vector2:
	var direction: Vector2 = init_data.get("direction", Vector2.DOWN)
	if direction.length_squared() <= 0.000001:
		direction = Vector2.DOWN
	return direction.normalized()

## 解析某个阶段的方向，并把结果记为当前朝向。
## rotate_from_initial 只对 ROTATE 生效：
##   true  -> 以 _initial_direction 为基准
##   false -> 以上一段结束时的 _facing 为基准
func _resolve_stage_direction(
	mode: StageDirection.StageDirectionMode,
	angle_degrees: float,
	fixed_direction: Vector2,
	target_direction: Vector2,
	rotate_from_initial: bool
) -> Vector2:
	var reference: Vector2 = _facing
	if mode == StageDirection.StageDirectionMode.ROTATE:
		reference = _initial_direction if rotate_from_initial else _facing
	var result: Vector2 = StageDirection.resolve(
		reference, mode, angle_degrees, fixed_direction, target_direction
	)
	_facing = result
	return result

## 进入 AIM_PLAYER 阶段时取一次玩家方向快照；找不到玩家返回零向量。
## 子类应在本阶段开始时调用一次并缓存，不要每帧调用。
func _snapshot_player_direction(from_position: Vector2) -> Vector2:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return Vector2.ZERO
	var player := tree.get_first_node_in_group("players") as Node2D
	if player == null:
		return Vector2.ZERO
	var delta: Vector2 = player.global_position - from_position
	if delta.length_squared() <= 0.000001:
		return Vector2.ZERO
	return delta.normalized()

## Inspector 条件显示：按阶段前缀和该阶段的 direction_mode 隐藏无关字段。
## 隐藏时只移除 EDITOR，保留 STORAGE，切回模式不丢值。
func _validate_property(property: Dictionary) -> void:
	var property_name := String(property.name)
	for prefix in STAGE_PREFIXES:
		if not property_name.begins_with(prefix):
			continue
		var mode: int = int(get(prefix + "direction_mode"))
		if property_name == prefix + "rotation_degrees" \
				or property_name == prefix + "rotate_from_initial_direction":
			if mode != StageDirection.StageDirectionMode.ROTATE:
				property.usage &= ~PROPERTY_USAGE_EDITOR
		elif property_name == prefix + "fixed_direction":
			if mode != StageDirection.StageDirectionMode.FIXED:
				property.usage &= ~PROPERTY_USAGE_EDITOR
