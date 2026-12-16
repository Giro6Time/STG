class_name EyeBossVfx
extends RefCounted

# EyeBoss 专属特效工厂：用运行时生成的径向渐变贴图制作血块粒子与瞳孔特效，
# 不依赖额外美术资源；裂口揭示与死亡演出共用这里的粒子配置。

const BLOOD_COLOR: Color = Color(0.65, 0.03, 0.05, 1.0)
const BLOOD_EDGE_COLOR: Color = Color(0.35, 0.0, 0.02, 0.0)
const PUPIL_COLOR: Color = Color(0.16, 0.02, 0.04, 1.0)
const PUPIL_EDGE_COLOR: Color = Color(0.55, 0.06, 0.08, 0.0)


static func create_blood_texture() -> GradientTexture2D:
	return _create_radial_texture(BLOOD_COLOR, BLOOD_EDGE_COLOR)


static func create_pupil_texture() -> GradientTexture2D:
	return _create_radial_texture(PUPIL_COLOR, PUPIL_EDGE_COLOR)


# 创建血块粒子发射器：
# - one_shot = true：一次性向外喷发，随后受重力下落（裂口揭示 / 碎裂爆发）；
# - one_shot = false：持续向下滴落 / 残留，配合定时释放模拟堆叠量感。
static func create_blood_particles(one_shot: bool, amount: int = 48, lifetime: float = 1.2) -> CPUParticles2D:
	var particles := CPUParticles2D.new()
	particles.texture = create_blood_texture()
	particles.amount = maxi(amount, 1)
	particles.lifetime = maxf(lifetime, 0.01)
	particles.one_shot = one_shot
	particles.emitting = true
	particles.explosiveness = 1.0 if one_shot else 0.0
	particles.gravity = Vector2(0.0, 520.0)
	particles.scale_amount_min = 0.6
	particles.scale_amount_max = 1.4
	particles.angular_velocity_min = -180.0
	particles.angular_velocity_max = 180.0

	if one_shot:
		particles.direction = Vector2.UP
		particles.spread = 180.0
		particles.initial_velocity_min = 140.0
		particles.initial_velocity_max = 320.0
		particles.damping_min = 20.0
		particles.damping_max = 60.0
	else:
		particles.direction = Vector2.DOWN
		particles.spread = 35.0
		particles.initial_velocity_min = 30.0
		particles.initial_velocity_max = 90.0

	return particles


static func _create_radial_texture(center_color: Color, edge_color: Color) -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, center_color)
	gradient.set_color(1, edge_color)

	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 16
	texture.height = 16
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	return texture
