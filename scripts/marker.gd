extends Control
## Points at the current job, pinned to the edge of the screen when it is out of view.

var courier: Node3D
var cam: Camera3D
var player: CharacterBody3D

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(_dt: float) -> void: queue_redraw()

func _draw() -> void:
	if courier.kind == "" or player.state == player.DEAD: return
	var at: Vector3 = courier.mark()
	var view := get_viewport_rect().size
	var local: Vector3 = cam.global_transform.affine_inverse() * at
	var p := view * 0.5
	var edge := local.z > -0.1
	if not edge: p = cam.unproject_position(at)
	var room := Rect2(Vector2(50, 90), view - Vector2(100, 180))
	if edge or not room.has_point(p):
		var d := Vector2(local.x, -local.y).normalized() if edge else (p - view * 0.5).normalized()
		if d == Vector2.ZERO: d = Vector2.DOWN
		p = view * 0.5 + d * minf(room.size.x * 0.5 / maxf(absf(d.x), 0.001), room.size.y * 0.5 / maxf(absf(d.y), 0.001))
	var col := Color("ffb23e") if courier.picked else Color("8fe0ff")
	draw_colored_polygon(PackedVector2Array([p + Vector2(0, -9), p + Vector2(8, 0), p + Vector2(0, 9), p + Vector2(-8, 0)]), col)
	draw_string(ThemeDB.fallback_font, p + Vector2(-40, 28), "%d m" % at.distance_to(player.global_position), HORIZONTAL_ALIGNMENT_CENTER, 80, 17, col)
