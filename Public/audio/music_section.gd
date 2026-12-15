class_name MusicSection
extends Resource

# 一个音乐段落：BPM/拍号 + 有序 Part 列表。
@export var section_name: StringName = &""
## 必须 > 0；0 表示未配置，BgmDirector 会拒绝播放。
@export var bpm: float = 0.0
@export var bar_beats: int = 4
@export var parts: Array[MusicPart] = []


func get_bar_seconds() -> float:
	if bpm <= 0.0:
		return 0.0
	return float(bar_beats) * 60.0 / bpm
