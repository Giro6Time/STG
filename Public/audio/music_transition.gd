class_name MusicTransition
extends Resource

# 状态机转场：哪个事件、从哪个 state 到哪个 state、怎么切。
enum Mode { COMPLETE_LOOP, NEXT_BAR, IMMEDIATE }

@export var from_state: StringName = &""
@export var to_state: StringName = &""
@export var event: StringName = &""
@export var mode: Mode = Mode.COMPLETE_LOOP
@export var overlap_seconds: float = 0.0
@export var fade_seconds: float = 0.0
