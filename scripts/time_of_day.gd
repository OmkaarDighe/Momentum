extends Node
## Day, evening or night. One table drives the sky, the light and the city's lamps.

const NAMES := ["Day", "Evening", "Night"]
const LOOKS := [
	{ sun_at = Vector2(-52, -30), sun = "fff4e2", sun_power = 1.7, ambient = 0.8, haze = "b9d3e2", haze_amount = 0.0012, bloom = 0.3,
		low = "b4d6ea", high = "2268b0", glow = "fff0d0", cloud_dark = "a9b6c4", cloud_lit = "ffffff", disc = 7.0, stars = 0.0,
		windows = 0.05, window_power = 0.25, shops = 0.35, lamps = 0.0 },
	{ sun_at = Vector2(-34, -38), sun = "ffd9a8", sun_power = 1.5, ambient = 0.65, haze = "eec6a0", haze_amount = 0.002, bloom = 0.5,
		low = "f7cba2", high = "558699", glow = "ffc48a", cloud_dark = "ada2ad", cloud_lit = "ffe4c4", disc = 5.0, stars = 0.0,
		windows = 0.2, window_power = 0.9, shops = 1.0, lamps = 0.25 },
	{ sun_at = Vector2(-42, -50), sun = "9db8ff", sun_power = 0.4, ambient = 1.5, haze = "2a3550", haze_amount = 0.0025, bloom = 0.8,
		low = "46506f", high = "101a33", glow = "7f93c8", cloud_dark = "1f2740", cloud_lit = "56648c", disc = 1.6, stars = 1.0,
		windows = 0.42, window_power = 1.3, shops = 2.0, lamps = 1.0 },
]

var sun: DirectionalLight3D
var env: Environment
var sky: ShaderMaterial
var city: Node3D
var time := 1:
	set(v):
		time = clampi(v, 0, LOOKS.size() - 1)
		if sun: apply()

func apply() -> void:
	var k: Dictionary = LOOKS[time]
	sun.rotation_degrees = Vector3(k.sun_at.x, k.sun_at.y, 0)
	sun.light_color = Color(k.sun)
	sun.light_energy = k.sun_power
	env.ambient_light_energy = k.ambient
	env.fog_light_color = Color(k.haze)
	env.fog_density = k.haze_amount
	env.glow_intensity = k.bloom
	for n in ["low", "high", "glow", "cloud_dark", "cloud_lit"]: sky.set_shader_parameter(n, Color(k[n]))
	sky.set_shader_parameter("disc", k.disc)
	sky.set_shader_parameter("stars", k.stars)
	city.set_lights(k.windows, k.window_power, k.shops, k.lamps)
