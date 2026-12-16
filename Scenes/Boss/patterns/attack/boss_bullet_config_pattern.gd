class_name BossBulletConfigPattern
extends FlowPattern

## 配置驱动的一次性弹幕 Pattern：启动时按 BulletPatternConfig 构建内部 BossBulletPattern。
## 用于把 data/ 下的弹幕 .tres 直接挂进阶段或动作序列，避免为每个弹幕写脚本。

@export var config: BulletPatternConfig

var _pattern: BossBulletPattern = null


func start_pattern(pattern_owner: Node) -> void:
	_cleanup_pattern()
	super.start_pattern(pattern_owner)

	if not _is_running or config == null:
		return

	var owner_node: Node2D = get_owner_as_node2d()
	if owner_node == null:
		return

	_pattern = config.build(owner_node)
	_pattern.name = "BulletPattern"
	add_child(_pattern)
	_pattern.start_pattern(owner_node)


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running or _pattern == null:
		return

	_pattern.update_pattern(runtime_data)
	if _pattern.is_completed():
		mark_completed()


func stop_pattern() -> void:
	_cleanup_pattern()
	super.stop_pattern()


# 释放上一次构建的内部 Pattern（动作序列循环时会重复启动）。
func _cleanup_pattern() -> void:
	if _pattern != null and is_instance_valid(_pattern):
		_pattern.stop_pattern()
		_pattern.queue_free()
	_pattern = null
