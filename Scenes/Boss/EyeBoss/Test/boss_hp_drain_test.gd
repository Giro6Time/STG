class_name BossHpDrainTest
extends Node

## 测试用：按固定间隔扣除 Boss 最大血量的百分比，用于验证血量驱动的阶段转换。
## 只挂在预览场景，不参与正式关卡。

@export var boss_path: NodePath = NodePath("../EyeBoss")
@export var start_delay: float = 2.0
## 每隔多少秒扣一次血。
@export var chunk_interval: float = 8.0
## 每次扣除最大血量的比例（0.2 = 20%，即 1/5）。
@export var chunk_percent: float = 0.2

var _boss: Boss = null
var _elapsed: float = 0.0
var _next_damage_at: float = 0.0


func _ready() -> void:
	_boss = get_node_or_null(boss_path) as Boss
	_next_damage_at = start_delay


func _process(delta: float) -> void:
	if _boss == null or not is_instance_valid(_boss) or _boss.is_queued_for_deletion():
		return

	_elapsed += delta
	if _elapsed < _next_damage_at:
		return

	_next_damage_at += chunk_interval
	var damage: int = maxi(1, int(round(_boss.get_max_hp() * chunk_percent)))
	_boss.take_damage(damage)
