class_name MusicPart
extends Resource

# Section 内的播放单元。本期只播放第一个 Part。
enum PlayMode { ONCE, LOOP }

@export var layers: Array[MusicLayer] = []
@export var play_mode: PlayMode = PlayMode.LOOP
@export var loop_start_seconds: float = 0.0
@export var loop_count: int = 0


func get_loop_start_seconds() -> float:
	return loop_start_seconds
