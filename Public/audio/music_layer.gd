class_name MusicLayer
extends Resource

# 一条音乐 stem：层 id、PCM 素材路径（44.1kHz stereo float32 WAV，本体+完整尾音）、默认音量。
@export var layer_id: StringName = &"base"
@export_file("*.wav") var pcm_path: String = ""
@export var volume_db: float = 0.0
