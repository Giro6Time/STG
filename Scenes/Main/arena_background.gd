class_name ArenaBackground
extends ColorRect

# 竞技场背景色层：按阶段切换主题（默认底色 / SC 阶段暗红），支持淡入。
# 由 StagePresentation 消费 Boss 外部事件后通过 group 查找并驱动，Boss 本身不持有背景引用。

const GROUP_NAME: String = "arena_backgrounds"
const THEME_DEFAULT: StringName = &"default"
const THEME_DARK_RED: StringName = &"dark_red"

@export var default_color: Color = Color(0.05882353, 0.05882353, 0.05882353, 1.0)
@export var dark_red_color: Color = Color(0.23, 0.03, 0.05, 1.0)
@export var fade_seconds: float = 0.25

var _theme_id: StringName = THEME_DEFAULT
var _tween: Tween = null


func _ready() -> void:
	add_to_group(GROUP_NAME)
	color = default_color
	_theme_id = THEME_DEFAULT


# 切换背景主题；override_fade_seconds >= 0 时覆盖默认淡入时长，0 表示立即切换。
func set_background_theme(theme_id: StringName, override_fade_seconds: float = -1.0) -> void:
	_theme_id = theme_id
	var target_color: Color = _color_for_theme(theme_id)
	var fade: float = fade_seconds if override_fade_seconds < 0.0 else override_fade_seconds

	if _tween != null and _tween.is_valid():
		_tween.kill()
		_tween = null

	if fade <= 0.0:
		color = target_color
		return

	_tween = create_tween()
	_tween.tween_property(self, "color", target_color, fade)


# 返回当前背景主题 id。
func get_theme_id() -> StringName:
	return _theme_id


func _color_for_theme(theme_id: StringName) -> Color:
	if theme_id == THEME_DARK_RED:
		return dark_red_color
	return default_color
