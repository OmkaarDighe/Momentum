extends Control
## A dot that tells you if a wall is in reach. Each hand has its own half: the
## bracket shows it is aiming, the arc inside is the slow motion it has left.

var player: CharacterBody3D
var props: Node3D

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(_dt: float) -> void:
	queue_redraw()

func _draw() -> void:
	if player.state == player.DEAD: return
	var c := get_viewport_rect().size * 0.5
	var on: bool = not player.target.is_empty()
	var col := Color("ffd27a") if on else Color(1, 1, 1, 0.45)
	var thing = props.aimed
	if thing != null and props.held.has(thing) and not (thing.mass >= props.TWO_HANDS and props.held[0] != props.held[1]): thing = null
	if thing != null:
		# Square corners: this shot grabs rather than swings.
		on = true
		col = Color("8fe0ff") if thing.mass < props.TWO_HANDS else Color("ffb070")
		for x in [-1, 1]:
			for y in [-1, 1]:
				var k := c + Vector2(x, y) * 15.0
				draw_line(k, k - Vector2(x * 7.0, 0), col, 2.5, true)
				draw_line(k, k - Vector2(0, y * 7.0), col, 2.5, true)
		var what := "" if thing.mass < props.TWO_HANDS else ("both hands" if thing.mass <= props.LIFT_MAX else "tow only")
		if what != "": draw_string(ThemeDB.fallback_font, c + Vector2(24, 5), what, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, col)
	draw_circle(c, 4.0, Color(0.1, 0.12, 0.16, 0.5))
	draw_circle(c, 2.5, col)
	if not on: col = Color("ff7a5c")
	for i in 2:
		if not player.aim[i]: continue
		var mid := PI if i == 0 else 0.0
		draw_arc(c, 42.0, mid - 0.5, mid + 0.5, 16, col, 4.0, true)
		var left: float = clampf(player.aim_left[i] / player.aim_time, 0.0, 1.0)
		if left > 0.0: draw_arc(c, 28.0, mid - 1.4 * left, mid + 1.4 * left, 32, col, 3.0, true)
