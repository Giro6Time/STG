class_name Boss
extends Area2D

# Boss 对外广播血量、阶段和死亡事件，后续关卡流程或弹幕控制器可以监听这些信号。
signal hp_changed(current_hp: int, max_hp: int)
signal phase_changed(current_phase: int)
signal phase_transition_started(current_phase: int)
signal phase_transition_finished(current_phase: int)
## 血量归零、死亡演出开始（供音乐淡出等收束表现监听）。
signal death_started
## 死亡演出结束、Boss 即将移除（BossSegment 完成与死亡台词监听此信号）。
signal died
signal entrance_finished
## Boss 场景内 BossExternalEventPattern 触发的演出/表现事件转发（如转阶段表现意图）。
signal external_event_requested(event_name: String, payload: Dictionary)

@export var max_hp: int = 100
@export var contact_damage: int = 1
@export var bullet_scene: PackedScene

## Boss 主视觉节点路径；旋转接口只作用于这个节点。
@export var sprite_path: NodePath = NodePath("Sprite2D")
## Boss 的逻辑朝向（度，0 = 朝右，+90 = 朝下）。
@export var sprite_rotation_degrees: float = 0.0:
	set(value):
		sprite_rotation_degrees = value
		_apply_sprite_rotation()
## 贴图原生朝向修正（度）。逻辑 0 度 = 朝右；素材原生朝下时填 -90。
@export var sprite_rotation_offset_degrees: float = 0.0:
	set(value):
		sprite_rotation_offset_degrees = value
		_apply_sprite_rotation()
## 残影能力组件路径；场景未配置时由 Boss 在 _ready 自动创建默认组件。
@export var afterimage_capability_path: NodePath = NodePath("AfterimageCapability")

## 本场战斗可召唤的敌人场景；由 LevelManager 依据 BossSegment 注入，本次只提供能力借口，不设时机。
@export var summonable_enemy_scenes: Array[PackedScene] = []

@onready var health_bar: BossHealthBar = $BossHealthBar
@onready var phase_machine: FlowPhaseMachine = $FlowPhaseMachine

var hp: int = 0
var current_phase: int = 0
var active_phase: FlowPhase

var _sprite: Node2D = null
var _invulnerable: bool = false
var _defeated: bool = false
var _death_finished: bool = false
var _afterimage_capability: AfterimageCapability = null


# 初始化 Boss 血量、调试绘制、碰撞事件和阶段流程。
func _ready() -> void:
	DebugHelper.register_debug_drawable(self)
	add_to_group("bosses")
	add_to_group("enemies")
	_setup_afterimage_capability()
	hp = max_hp
	body_entered.connect(_on_body_entered)

	_sprite = get_node_or_null(sprite_path) as Node2D
	if _sprite == null:
		push_warning("Boss %s: 缺少视觉节点 %s，sprite_rotation_degrees 不会生效" % [name, sprite_path])
	else:
		_apply_sprite_rotation()

	# 血条是 Boss 自带显示组件；缺失时不影响 Boss 本体逻辑。
	if health_bar != null:
		health_bar.setup(max_hp)
		health_bar.set_hp(hp, max_hp)

	_connect_phase_machine()
	_forward_external_events()
	hp_changed.emit(hp, max_hp)
	phase_machine.setup(self)


# 把逻辑朝向与贴图原生朝向修正合并后写入实际视觉节点。
# 运行时 Sprite2D.rotation 由本方法接管；编辑器里手动旋转 Sprite2D 会在 _ready 被覆盖。
func _apply_sprite_rotation() -> void:
	if _sprite == null or not is_instance_valid(_sprite):
		return

	_sprite.rotation = deg_to_rad(sprite_rotation_degrees + sprite_rotation_offset_degrees)


# 返回 Boss 的主视觉节点；供子类做贴图切换等视觉操作。
func get_sprite() -> Node2D:
	return _sprite


# 设置 Boss 是否处于无敌状态（转阶段过渡、死亡演出期间使用）。
func set_invulnerable(value: bool) -> void:
	if _defeated:
		_invulnerable = true
		return
	_invulnerable = value


# 返回 Boss 当前是否无敌。
func is_invulnerable() -> bool:
	return _invulnerable


# 返回 Boss 是否已进入死亡流程（血量归零后为 true）。
func is_defeated() -> bool:
	return _defeated


# 清场：清空所有敌方子弹，并移除除 Boss 自身以外的小怪/分身。
# 玩家子弹不受影响；召唤物通过自身的 die() 走正常死亡回收。
func clear_battlefield() -> void:
	var layer := get_tree().get_first_node_in_group(BulletLayer.GROUP_NAME) as BulletLayer
	if layer != null:
		layer.clear_enemy_bullets()
	else:
		DebugState.debug_log("Boss: 找不到 bullet_layers，跳过清弹", "Boss")

	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy == self:
			continue
		if is_instance_valid(enemy) and enemy.has_method("die"):
			enemy.die()


# 处理 Boss 受到伤害后的血量变化、UI 更新和死亡判定。
func take_damage(damage: int) -> void:
	if damage <= 0 or _invulnerable or _defeated:
		return

	# 统一伤害入口，玩家子弹只需要调用 take_damage() 就能命中 Boss。
	# 非致命伤害在当前阶段的血量阈值处截断：一次只推进下一个阶段，溢出伤害不连跳；
	# 致命伤害（hp <= 0）不受截断限制，仍直接进入死亡流程。
	var new_hp: int = hp - damage
	if new_hp > 0:
		var threshold_hp: int = _get_current_hp_transition_threshold()
		if threshold_hp > 0 and hp >= threshold_hp and new_hp < threshold_hp:
			new_hp = threshold_hp
	hp = max(new_hp, 0)
	DebugState.debug_log("Boss hit: %d/%d (-%d)" % [hp, max_hp, damage], "Boss")

	if health_bar != null:
		health_bar.set_hp(hp, max_hp)

	hp_changed.emit(hp, max_hp)

	if hp <= 0:
		die()


# 返回当前玩法阶段的血量转场阈值（整数 HP）；无有效血量转场或处于过渡阶段时返回 -1。
func _get_current_hp_transition_threshold() -> int:
	if active_phase == null or active_phase.is_transition_phase:
		return -1
	if not active_phase.has_valid_hp_transition():
		return -1
	var target_phase_id: int = active_phase.get_transition_target_phase_id(active_phase.hp_transition_key)
	if target_phase_id < 0 or phase_machine == null or not phase_machine.has_phase_id(target_phase_id):
		return -1
	# 与 FlowPhaseMachine 的 hp_ratio <= hp_ratio_below 判定对齐，加微小 epsilon 抵消浮点误差。
	return int(floor(float(max_hp) * active_phase.hp_ratio_below + 0.0001))


# 进入死亡流程：停火清场 → death_started → 播放死亡演出 → 演出结束后由 _finish_death 发 died。
func die() -> void:
	if _defeated:
		return

	_defeated = true
	_invulnerable = true
	# 死亡/退场时停止继续生成残影，已生成的残影自然淡出。
	end_afterimage()
	if phase_machine != null:
		phase_machine.shutdown()
	clear_battlefield()
	DebugState.debug_log("Boss destroyed", "Boss")
	death_started.emit()
	_start_death_sequence()


# 死亡演出入口：基类默认立即死亡；子类可覆写为多帧演出（结束后调用 _finish_death）。
func _start_death_sequence() -> void:
	_finish_death()


# 结束死亡流程：广播 died 并移除 Boss。只允许执行一次。
func _finish_death() -> void:
	if _death_finished:
		return
	_death_finished = true
	died.emit()
	queue_free()


# 提供 Boss 默认使用的子弹场景资源。
func get_bullet_scene() -> PackedScene:
	return bullet_scene


# 返回敌方子弹的碰撞层和碰撞掩码初始化数据。
func get_enemy_bullet_init_data() -> Dictionary:
	return {
		"collision_layer": CollisionLayers.ENEMY_BULLET,
		"collision_mask": CollisionLayers.PLAYER
	}


# 从当前场景中查找玩家节点供攻击模式瞄准。
func get_player() -> Node2D:
	var player: Node = get_tree().current_scene.get_node_or_null("Player")
	return player as Node2D


# 返回 Boss 当前血量。
func get_hp() -> int:
	return hp


# 返回 Boss 最大血量。
func get_max_hp() -> int:
	return max_hp


# 连接阶段流程信号到 Boss 对外广播接口。
func _connect_phase_machine() -> void:
	var phase_changed_callback: Callable = Callable(self, "_on_phase_machine_phase_changed")
	var transition_started_callback: Callable = Callable(self, "_on_phase_transition_started")
	var transition_finished_callback: Callable = Callable(self, "_on_phase_transition_finished")
	var shutdown_callback: Callable = Callable(self, "_on_phase_machine_shutdown_completed")

	if not phase_machine.phase_changed.is_connected(phase_changed_callback):
		phase_machine.phase_changed.connect(phase_changed_callback)
	if not phase_machine.phase_transition_started.is_connected(transition_started_callback):
		phase_machine.phase_transition_started.connect(transition_started_callback)
	if not phase_machine.phase_transition_finished.is_connected(transition_finished_callback):
		phase_machine.phase_transition_finished.connect(transition_finished_callback)
	if not phase_machine.shutdown_completed.is_connected(shutdown_callback):
		phase_machine.shutdown_completed.connect(shutdown_callback)


# 同步当前阶段数据并更新血条阶段文字。
func _on_phase_machine_phase_changed(phase: FlowPhase) -> void:
	active_phase = phase
	current_phase = phase.phase_id
	# 过渡阶段关闭受击与接触伤害，回到玩法阶段后恢复。
	set_invulnerable(phase.is_transition_phase)

	if health_bar != null:
		health_bar.set_phase_label(phase.get_phase_label())

	phase_changed.emit(current_phase)


# 收集并转发场景内所有 BossExternalEventPattern 的事件到 Boss 对外信号，
# 保持“Boss 只发事件，表现层决定如何演出”的边界。需在 phase_machine.setup 之前调用，
# 避免首个阶段立即触发的外部事件被漏接。
func _forward_external_events() -> void:
	for child in find_children("*", "", true, false):
		if child is BossExternalEventPattern:
			var pattern: BossExternalEventPattern = child as BossExternalEventPattern
			var callback: Callable = Callable(self, "_on_pattern_external_event")
			if not pattern.external_event_requested.is_connected(callback):
				pattern.external_event_requested.connect(callback)


func _on_pattern_external_event(event_name: String, payload: Dictionary, _pattern: FlowPattern) -> void:
	external_event_requested.emit(event_name, payload)


# 阶段机关机后同步清空 Boss 侧阶段镜像，避免死亡/停止后仍暴露旧阶段状态。
func _on_phase_machine_shutdown_completed() -> void:
	active_phase = null
	current_phase = 0
	if health_bar != null:
		health_bar.set_phase_label("已击败" if _defeated else "已停止")


# 向外转发阶段切换开始事件。
func _on_phase_transition_started(phase_id: int) -> void:
	phase_transition_started.emit(phase_id)


# 向外转发阶段切换完成事件。
func _on_phase_transition_finished(phase_id: int) -> void:
	phase_transition_finished.emit(phase_id)


# Boss 接触可受伤对象时造成碰撞伤害；转阶段无敌期间不造成伤害。
func _on_body_entered(body: Node2D) -> void:
	if _invulnerable or _defeated:
		return
	if body.has_method("take_damage"):
		body.take_damage(contact_damage)


# 在调试模式下绘制 Boss 的碰撞形状。
func _draw() -> void:
	DebugHelper.draw_collision_shape(self, self as Area2D)


# 由外部（LevelManager）注入本次可召唤的敌人场景列表。
func set_summonable_enemy_scenes(scenes: Array[PackedScene]) -> void:
	summonable_enemy_scenes = scenes


# 召唤一个敌人：从召唤列表取指定场景实例化为 owner 挂入父节点（即关卡），避免跟随 Boss 移动。
func summon_enemy(scene_index: int = 0) -> Enemy:
	if scene_index < 0 or scene_index >= summonable_enemy_scenes.size():
		return null
	var scene: PackedScene = summonable_enemy_scenes[scene_index]
	if scene == null:
		return null
	var enemy: Enemy = scene.instantiate() as Enemy
	if enemy == null:
		return null
	var parent: Node = get_parent()
	if parent != null:
		parent.add_child(enemy)
	return enemy


# 装配残影能力：优先使用场景中配置的 AfterimageCapability 节点，否则自动创建默认组件。
func _setup_afterimage_capability() -> void:
	_afterimage_capability = get_node_or_null(afterimage_capability_path) as AfterimageCapability
	if _afterimage_capability == null:
		_afterimage_capability = AfterimageCapability.new()
		_afterimage_capability.name = "AfterimageCapability"
		add_child(_afterimage_capability)
	_afterimage_capability.setup(self)


# 返回 Boss 的残影能力组件（用于配置或调试）。
func get_afterimage_capability() -> AfterimageCapability:
	return _afterimage_capability


# Boss 能力接口：开始一次残影发射；overrides 可覆盖默认外观参数。
func begin_afterimage(overrides: Dictionary = {}) -> void:
	if _afterimage_capability != null:
		_afterimage_capability.begin_emission(overrides)


# Boss 能力接口：发射期间每帧调用，由能力组件按间距决定是否记录快照。
func emit_afterimage() -> void:
	if _afterimage_capability != null:
		_afterimage_capability.emit_snapshot()


# Boss 能力接口：结束当前残影发射，已有残影自然淡出。
func end_afterimage() -> void:
	if _afterimage_capability != null:
		_afterimage_capability.end_emission()
