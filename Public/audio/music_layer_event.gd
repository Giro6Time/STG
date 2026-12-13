class_name MusicLayerEvent
extends Resource

# 层事件：某个事件触发时，把某一层调到目标音量。
@export var event: StringName = &""
@export var layer_id: StringName = &""
@export var volume_db: float = 0.0
@export var fade_seconds: float = 0.0
