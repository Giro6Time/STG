class_name MusicLayer
extends Resource

# 一条音乐 stem：层 id、音频流、默认音量。
@export var layer_id: StringName = &"base"
@export var stream: AudioStream
@export var volume_db: float = 0.0
