extends Node
## Checks the time of day setting. Run with:
##   godot --path . -- --times [--shots=DIR]
var main: Node3D
var fails := 0

func check(what: String, ok: bool, info = "") -> void:
	if not ok: fails += 1
	print("ok    " if ok else "FAIL  ", what, "  ", info)

func snap(n: String) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/%s.png" % [a.substr(8), n])

func wait(n: int) -> void:
	for i in n: await get_tree().process_frame

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var m = main.menu
	var row = m._rows.filter(func(r): return r.key == "time")[0]
	check("starts in the evening", main.clock.time == 1)
	await wait(30)
	for i in 3:
		for high in [false, true]:
			main.player.respawn(Vector3(32, 45, 26) if high else Vector3(30, 1.0, 26))
			main.cam.yaw = 0.0
			main.cam.pitch = -0.05 if high else 0.12
			m.open()
			row.control.select(i)
			row.control.item_selected.emit(i)
			m.close()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			await wait(12)
			await snap("%d_%s" % [i, "high" if high else "street"])
		check("menu sets " + main.clock.NAMES[i], main.clock.time == i and is_equal_approx(main.clock.sun.light_energy, main.clock.LOOKS[i].sun_power))
	main.clock.time = 0
	m._load()
	check("choice is saved", main.clock.time == 2)
	m.open()
	await wait(3)
	await snap("menu")
	m.reset()
	check("reset returns to evening", main.clock.time == 1)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(m.path))
	print("%d failures" % fails)
	get_tree().quit(fails)
