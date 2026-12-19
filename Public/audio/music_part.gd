class_name MusicPart
extends Resource

# Section 内的播放单元。本期只播放第一个 Part。
enum PlayMode { ONCE, LOOP }

@export var layers: Array[MusicLayer] = []
@export var play_mode: PlayMode = PlayMode.LOOP
@export var loop_start_seconds: float = 0.0
## 音乐本体结束时间（相对素材开头）。0 表示等于素材长度。
## body_end_seconds 之后到素材末尾是完整尾音；循环边界按 body_end_seconds 判定。
@export var body_end_seconds: float = 0.0
@export var loop_count: int = 0


func get_loop_start_seconds() -> float:
	return loop_start_seconds


func get_body_end_seconds(stream_length: float) -> float:
	if body_end_seconds <= 0.0:
		return stream_length
	return minf(body_end_seconds, stream_length)
