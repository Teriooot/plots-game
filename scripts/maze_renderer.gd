extends Node2D

var walls: Array[PackedVector2Array] = []
var target_zone: Rect2 = Rect2()

func setup(data: LevelData) -> void:
	walls = data.walls
	target_zone = data.target_zone
	queue_redraw()

func _draw() -> void:
	# ПЕРЕСМОТРЕТЬ
	var plane = get_parent()
	
	# Рисуем стены
	for wall in walls:
		var screen_poly := PackedVector2Array()
		for p in wall:
			screen_poly.append(plane.math_to_screen(p))
		if screen_poly.size() >= 3:
			draw_colored_polygon(screen_poly, Color(0.2, 0.2, 0.3, 0.9))
			# Обводка
			var outline = screen_poly.duplicate()
			outline.append(screen_poly[0])
			draw_polyline(outline, Color.BLACK, 2.0)
	
	# Рисуем цель
	if target_zone.size != Vector2.ZERO:
		var top_left = plane.math_to_screen(target_zone.position)
		var bottom_right = plane.math_to_screen(target_zone.position + target_zone.size)
		var rect = Rect2(top_left, bottom_right - top_left)
		draw_rect(rect, Color.GREEN, false, 3.0)
		draw_rect(rect, Color(0, 1, 0, 0.1), true)
