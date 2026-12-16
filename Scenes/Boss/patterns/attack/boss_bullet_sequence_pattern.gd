class_name BossBulletSequencePattern
extends FlowPattern

## 循环播放多条弹幕配置：按固定发射间隔依次触发，不等上一波子弹消失。
## 每条配置构建独立的 BossBulletPattern 子节点，各自推进自己的 timeline 与套娃。

## 按顺序循环的弹幕配置（每条配置内部的 timeline 决定这一波怎么发）。
@export var steps: Array[BulletPatternConfig] = []
## 进入阶段后到第一波的等待。
@export var initial_delay: float = 1.0
## 两波之间的发射间隔（只看时间，不看上一波是否消失）。
@export var step_interval: float = 2.0
## 单条弹幕 Pattern 的存活时间（从触发起算），到期清理节点，避免无限堆积。
@export var pattern_lifetime: float = 5.0
## 播完一遍后是否回到第一条继续循环。
@export var loop: bool = true

var _step_index: int = 0
var _timer: float = 0.0
var _active: Array[Dictionary] = []


func start_pattern(pattern_owner: Node) -> void:
	super.start_pattern(pattern_owner)
	if not _is_running:
		return

	_step_index = 0
	_timer = initial_delay
	_clear_active_patterns()


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running:
		return

	_age_active_patterns(runtime_data)

	if steps.is_empty():
		return

	_timer -= runtime_data.delta
	if _timer > 0.0:
		return

	if not loop and _step_index >= steps.size():
		return

	_trigger_step()
	_timer = step_interval


func stop_pattern() -> void:
	_clear_active_patterns()
	super.stop_pattern()


# 构建并启动当前步骤的弹幕，启动后由 sequence 自行驱动它。
func _trigger_step() -> void:
	var config: BulletPatternConfig = steps[_step_index % steps.size()]
	var owner_node: Node2D = get_owner_as_node2d()
	_step_index += 1

	if config == null or owner_node == null:
		return

	var pattern: BossBulletPattern = config.build(owner_node)
	pattern.name = "BulletStep_%d" % (_step_index - 1)
	add_child(pattern)
	pattern.start_pattern(owner_node)
	_active.append({"pattern": pattern, "age": 0.0})


# 推进所有历史弹幕的执行，并清理超过存活时间的节点。
func _age_active_patterns(runtime_data: FlowPhaseRuntimeData) -> void:
	for index in range(_active.size() - 1, -1, -1):
		var entry: Dictionary = _active[index]
		entry["age"] = float(entry["age"]) + runtime_data.delta

		var pattern: BossBulletPattern = entry["pattern"]
		if not is_instance_valid(pattern) or float(entry["age"]) >= pattern_lifetime:
			if is_instance_valid(pattern):
				pattern.stop_pattern()
				pattern.queue_free()
			_active.remove_at(index)
			continue

		if not pattern.is_completed():
			pattern.update_pattern(runtime_data)


# 停止并释放全部历史弹幕节点。
func _clear_active_patterns() -> void:
	for entry in _active:
		var pattern: BossBulletPattern = entry["pattern"]
		if pattern != null and is_instance_valid(pattern):
			pattern.stop_pattern()
			pattern.queue_free()
	_active.clear()
