extends Control
## A dot that tells you if a wall is in reach. While aiming, a ring runs down
## to the moment the line fires; the bracket shows which hand is firing.

var player: CharacterBody3D

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(_dt: float) -> void:
	queue_redraw()

func _draw() -> void:
	if player.state == player.DEAD: return
	var c := get_viewport_rect().size * 0.5
	var on: bool = not player.target.is_empty()
	var col := Color("ffd27a") if on else Color(1, 1, 1, 0.45)
	draw_circle(c, 4.0, Color(0.1, 0.12, 0.16, 0.5))
	draw_circle(c, 2.5, col)
	if player.aim_side == 0: return
	if not on: col = Color("ff7a5c")
	var left: float = clampf(player.aim_left / player.aim_time, 0.0, 1.0)
	var r := 16.0 + left * 16.0
	draw_arc(c, r, -PI / 2, -PI / 2 + TAU * left, 48, col, 3.0, true)
	var mid := PI if player.aim_side < 0 else 0.0
	draw_arc(c, 42.0, mid - 0.5, mid + 0.5, 16, col, 4.0, true)
