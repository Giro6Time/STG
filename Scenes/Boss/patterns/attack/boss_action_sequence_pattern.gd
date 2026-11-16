class_name BossActionSequencePattern
extends FlowPattern

## 顺序动作编排：按顺序执行子 FlowPattern，当前动作完成后自动切下一个。
## entry_steps 只播一遍（进入阶段的入场动作），之后在 loop_steps 里无限循环。
## 与 BossBulletSequencePattern 的区别：这里等动作完成再切换，适合"冲刺→停留→回冲"这类编排。

@export var entry_steps: Array[NodePath] = []
@export var loop_steps: Array[NodePath] = []

var _current: FlowPattern = null
var _step_index: int = -1
var _in_entry: bool = false
var _started_steps: Array[FlowPattern] = []


func start_pattern(pattern_owner: Node) -> void:
	_stop_started_steps()
	super.start_pattern(pattern_owner)

	if not _is_running:
		return

	_in_entry = not entry_steps.is_empty()
	_step_index = -1
	_advance()


func update_pattern(runtime_data: FlowPhaseRuntimeData) -> void:
	if not _is_running:
		return

	if _current == null:
		_advance()
		return

	if not _current.is_completed():
		_current.update_pattern(runtime_data)
		return

	_advance()


func stop_pattern() -> void:
	_stop_started_steps()
	super.stop_pattern()


# 切换到下一个动作；跳过缺失节点，全部走完则回到循环开头。
func _advance() -> void:
	var max_attempts: int = entry_steps.size() + loop_steps.size() + 2
	for _attempt in range(max_attempts):
		var steps: Array[NodePath] = entry_steps if _in_entry else loop_steps

		if _in_entry:
			_step_index += 1
			if _step_index >= steps.size():
				_in_entry = false
				_step_index = 0
				steps = loop_steps
				if steps.is_empty():
					mark_completed()
					_current = null
					return
		else:
			if steps.is_empty():
				mark_completed()
				_current = null
				return
			_step_index += 1
			if _step_index >= steps.size():
				_step_index = 0

		var step: FlowPattern = get_node_or_null(steps[_step_index]) as FlowPattern
		if step == null:
			continue

		_current = step
		if not _started_steps.has(step):
			_started_steps.append(step)
		_current.start_pattern(get_pattern_owner())
		if not _current.is_completed():
			return

	_current = null
	push_warning("%s: no runnable step, check entry_steps/loop_steps paths" % get_pattern_label())
	mark_completed()


# 停止所有已启动过的动作（含已完成但需要清理资源的动作，例如召唤出的分身）。
func _stop_started_steps() -> void:
	for step in _started_steps:
		if step != null and is_instance_valid(step) and step.is_inside_tree():
			step.stop_pattern()
	_started_steps.clear()
	_current = null
