class_name CoordinatePlane
extends Control

@export var grid_step: float = 50.0
@export var axis_color := Color.BLACK
@export var grid_color := Color(0.8, 0.8, 0.8, 0.3)
@export var label_color := Color.DARK_GRAY
@export var show_labels: bool = true

@export var line_width: float = 2.0

## Шаг выборки графика в пикселях экрана.
const SAMPLE_STEP_PX := 2.0
## Вертикальный скачок (в пикселях), который считаем разрывом функции.
const MAX_SEGMENT_JUMP_PX := 10000.0
## Пределы масштабирования, чтобы сетка не разрасталась до бесконечности.
const MIN_ZOOM := 0.2
const MAX_ZOOM := 10.0

@onready var maze_renderer: Node2D = $MazeRenderer
@onready var graph_container: Node2D = $GraphContainer

var zoom_factor: float = 1.0
var pan_offset: Vector2 = Vector2.ZERO

var formulas: Dictionary = {} # { id: String }
var expressions: Dictionary = {} # { id: Expression }
var active_lines: Dictionary = {} # { id: Array[Line2D] }
## Параметры каждой функции: { id: { "k": 1.0 } }.
## У разных функций параметры независимы, даже если называются одинаково.
var active_params: Dictionary = {}
var colors: Dictionary = {} # { id: Color }
var errors: Dictionary = {} # { id: String }
var domains: Dictionary = {} # { id: Vector2 } — область определения по x
# Кэш полилиний в математических координатах: пересчёт при zoom/pan не нужен.
var math_polylines: Dictionary = {} # { id: Array[PackedVector2Array] }
# Диапазон X, для которого посчитаны math_polylines.
var _has_cached_range: bool = false
var _cached_x_range: Vector2 = Vector2.ZERO

## Сигналы для Status'а уровня.
signal collision_detected(is_colliding: bool)
signal target_reached(is_reached: bool)

## Набор параметров функции изменился (например, после ввода формулы).
signal params_changed(id: String, new_params: Dictionary)
## Ошибка в формуле; пустое сообщение означает, что ошибки больше нет.
signal formula_error(id: String, message: String)

func _ready() -> void:
	resized.connect(_refresh)

func _refresh() -> void:
	queue_redraw()
	if maze_renderer:
		maze_renderer.queue_redraw()
	# При изменении размера/масштаба/сдвига меняется только проекция:
	# математические полилинии берём из кэша и не вычисляем Expression заново.
	if not expressions.is_empty():
		var current_x_range := _visible_x_range()
		if _has_cached_range \
				and current_x_range.x >= _cached_x_range.x - 0.001 \
				and current_x_range.y <= _cached_x_range.y + 0.001:
			_reproject_all()
		else:
			_update_all_graphs()

func set_level_data(data: LevelData) -> void:
	for lines in active_lines.values():
		for line in lines:
			line.queue_free()
	active_lines.clear()
	colors.clear()
	errors.clear()
	domains.clear()
	formulas.clear()
	expressions.clear()
	active_params.clear()
	math_polylines.clear()
	_has_cached_range = false

	maze_renderer.walls = data.walls
	maze_renderer.target_zone = data.target_zone
	maze_renderer.queue_redraw()
	_refresh()

## Извлекает все буквенные переменные из формулы (кроме "x").
## [br] "y" запрещён.
## [br] Возвращает {"params": Array[String], "error": String}.
func _extract_params(formula: String) -> Dictionary:
	var found: Array[String] = []
	var regex := RegEx.new()
	regex.compile("\\b[a-zA-Z]\\b")

	var builtins := ["x"]
	var not_allowed := ["y"]

	for result in regex.search_all(formula):
		var token := result.get_string()
		if token in not_allowed:
			return {"params": found, "error": "Переменная 'y' недопустима: функция должна иметь вид y = f(x)."}
		if token in builtins or token in found:
			continue
		found.append(token)
	return {"params": found, "error": ""}

## Пересобирает параметры одной функции по её формуле, сохраняя значения
## одноимённых параметров. Возвращает true, если набор имён изменился.
func _rebuild_params_for(id: String) -> bool:
	var old_params: Dictionary = active_params.get(id, {})
	var new_params := {}
	if formulas.has(id):
		var result := _extract_params(formulas[id])
		if result["error"] == "":
			for p in result["params"]:
				new_params[p] = old_params.get(p, 1.0)

	var changed := new_params.size() != old_params.size()
	if not changed:
		for p in new_params:
			if not old_params.has(p):
				changed = true
				break

	active_params[id] = new_params
	return changed

func _param_names(id: String) -> Array:
	var names: Array = ["x"]
	var params: Dictionary = active_params.get(id, {})
	names.append_array(params.keys())
	return names

func _report_error(id: String, message: String) -> void:
	if errors.get(id, "") == message:
		return
	if message.is_empty():
		errors.erase(id)
	else:
		errors[id] = message
	formula_error.emit(id, message)

## Выполняет выражение без вывода красных сообщений движка в консоль.
## [br] Ошибка всё равно доступна через has_execute_failed()/get_error_text().
func _execute_silent(expr: Expression, args: Array) -> Variant:
	var previous := Engine.print_error_messages
	Engine.print_error_messages = false
	var value: Variant = expr.execute(args)
	Engine.print_error_messages = previous
	return value

## Проверяет, что выражение можно вычислить и оно даёт число.
## [br] Возвращает текст ошибки или пустую строку.
func _validate_expression(expr: Expression, id: String) -> String:
	var args: Array = [0.0]
	for p in active_params.get(id, {}).values():
		args.append(p)

	var first_error := ""
	var has_numeric := false
	for probe_x in [0.0, 1.0, -1.0]:
		args[0] = probe_x
		var value: Variant = _execute_silent(expr, args)
		if expr.has_execute_failed():
			if first_error.is_empty():
				first_error = expr.get_error_text()
			continue
		if value is float or value is int:
			has_numeric = true
		else:
			return "Формула должна задавать число."

	if has_numeric:
		return ""
	if not first_error.is_empty():
		return first_error
	return "Expression must return a number."

## Возвращает область определения функции по x (включительно).
func _get_domain(id: String) -> Vector2:
	return domains.get(id, FunctionData.DEFAULT_DOMAIN)

func add_function(id: String, formula: String, color: Color, domain: Vector2 = FunctionData.DEFAULT_DOMAIN) -> void:
	formula = formula.strip_edges()
	if formula.is_empty():
		_clear_function(id)
		return

	formulas[id] = formula
	colors[id] = color
	domains[id] = domain

	var had_params := active_params.has(id)
	var result := _extract_params(formula)
	if result["error"] != "":
		_fail_expression(id, result["error"])
		var invalid_changed := _rebuild_params_for(id)
		if invalid_changed or not had_params:
			params_changed.emit(id, active_params[id].duplicate())
		_update_all_graphs()
		return

	var params_changed_flag := _rebuild_params_for(id)
	_reparse(id)
	if params_changed_flag or not had_params:
		params_changed.emit(id, active_params[id].duplicate())

	for line in active_lines.get(id, []):
		line.default_color = color
	_update_all_graphs()

## Убирает функцию (пустая формула).
func _clear_function(id: String) -> void:
	formulas.erase(id)
	expressions.erase(id)
	math_polylines.erase(id)
	_set_polylines(id, [])
	_report_error(id, "")
	if active_params.has(id):
		active_params.erase(id)
		params_changed.emit(id, {})
	_update_all_graphs()

## Создаёт/обновляет Line2D-сегменты для функции.
func _set_polylines(id: String, polylines: Array) -> void:
	var lines: Array = active_lines.get(id, [])
	while lines.size() < polylines.size():
		var line := Line2D.new()
		line.width = line_width
		line.default_color = colors.get(id, Color.WHITE)
		graph_container.add_child(line)
		lines.append(line)
	active_lines[id] = lines

	for i in lines.size():
		var line: Line2D = lines[i]
		if i < polylines.size():
			line.points = polylines[i]
			line.visible = true
		else:
			line.points = PackedVector2Array()
			line.visible = false

## Убирает выражение и его график, запоминая ошибку.
func _fail_expression(id: String, message: String) -> void:
	expressions.erase(id)
	math_polylines.erase(id)
	_set_polylines(id, [])
	_report_error(id, message)

## Перепарсивает одно выражение; при ошибке убирает старый график.
func _reparse(id: String) -> bool:
	if not formulas.has(id):
		expressions.erase(id)
		return false

	var extraction := _extract_params(formulas[id])
	if extraction["error"] != "":
		_fail_expression(id, extraction["error"])
		return false

	var expr := Expression.new()
	if expr.parse(formulas[id], _param_names(id)) != OK:
		_fail_expression(id, expr.get_error_text())
		return false

	var validation_error := _validate_expression(expr, id)
	if not validation_error.is_empty():
		_fail_expression(id, validation_error)
		return false

	expressions[id] = expr
	_report_error(id, "")
	return true

func remove_function(id: String) -> void:
	if active_lines.has(id):
		for line in active_lines[id]:
			line.queue_free()
		active_lines.erase(id)
	colors.erase(id)
	expressions.erase(id)
	formulas.erase(id)
	errors.erase(id)
	math_polylines.erase(id)
	domains.erase(id)
	active_params.erase(id)
	_update_all_graphs()

## Меняет значение параметра конкретной функции.
func update_parameter(id: String, param_name: String, value: float) -> void:
	if active_params.has(id):
		active_params[id][param_name] = value
	_update_all_graphs()

## Вычисляет значение функции id в точке x.
## [br] Возвращает NAN, если функция не задана, не вычисляется или даёт не число.
func evaluate_function_at(id: String, x: float) -> float:
	if not expressions.has(id):
		return NAN
	var expr: Expression = expressions[id]
	var args: Array = [x]
	for p in active_params.get(id, {}).values():
		args.append(p)
	var value: Variant = _execute_silent(expr, args)
	if expr.has_execute_failed():
		return NAN
	if value is float or value is int:
		return float(value)
	return NAN

## Меняет область определения функции и перестраивает только её график.
func set_function_domain(id: String, domain: Vector2) -> void:
	domains[id] = domain
	if not formulas.has(id):
		return
	_update_all_graphs()

## Перепроецирует закэшированные математические полилинии в экранные.
func _reproject_all() -> void:
	for id in expressions:
		if not math_polylines.has(id):
			continue
		var screen_lines: Array = []
		for poly in math_polylines[id]:
			var screen_poly := PackedVector2Array()
			for p in poly:
				screen_poly.append(math_to_screen(p))
			screen_lines.append(screen_poly)
		_set_polylines(id, screen_lines)

func _update_all_graphs() -> void:
	var is_colliding := false
	var is_reached := false
	_cached_x_range = _visible_x_range()
	_has_cached_range = true

	for id in expressions:
		var expr: Expression = expressions[id]
		var polylines: Array = []
		var current := PackedVector2Array()
		var last_math := Vector2.ZERO
		var last_screen := Vector2.ZERO
		var has_last := false
		var execute_error := ""

		var args: Array = [0.0]
		for p in active_params.get(id, {}).values():
			args.append(p)

		var domain := _get_domain(id)
		var visible_x_range := _visible_x_range()
		var x_left := maxf(domain.x, visible_x_range.x)
		var x_right := minf(domain.y, visible_x_range.y)
		if x_left <= x_right:
			var screen_left := math_to_screen(Vector2(x_left, 0.0)).x
			var screen_right := math_to_screen(Vector2(x_right, 0.0)).x
			var sx := screen_left
			var finished := false
			while not finished:
				# Последняя выборка всегда приходится точно на правую границу,
				# поэтому график доходит до края области определения.
				var is_last_sample := sx >= screen_right - 0.0001
				var mx := x_right if is_last_sample \
						else clampf(screen_to_math(Vector2(sx, 0.0)).x, domain.x, domain.y)
				args[0] = mx

				var value: Variant = _execute_silent(expr, args)
				var my := NAN
				if expr.has_execute_failed():
					if execute_error.is_empty():
						execute_error = expr.get_error_text()
				elif value is float or value is int:
					my = float(value)

				if is_finite(my):
					var math_pos := Vector2(mx, my)
					var screen_pos := math_to_screen(math_pos)

					var is_gap := false
					if has_last:
						is_gap = absf(screen_pos.y - last_screen.y) > MAX_SEGMENT_JUMP_PX

					if is_gap:
						if current.size() >= 2:
							polylines.append(current)
						current = PackedVector2Array()
					elif has_last:
						# --- ПРОВЕРКА КОЛЛИЗИЙ (Математическая) ---
						if _check_segment_in_walls(last_math, math_pos):
							is_colliding = true
						if _check_segment_in_target(last_math, math_pos):
							is_reached = true

					current.append(math_pos)
					last_math = math_pos
					last_screen = screen_pos
					has_last = true

					if _check_point_in_walls(math_pos):
						is_colliding = true
					if _check_point_in_target(math_pos):
						is_reached = true
				else:
					# Точка не определена (разрыв области определения) — новый сегмент.
					if current.size() >= 2:
						polylines.append(current)
					current = PackedVector2Array()
					has_last = false

				if is_last_sample:
					finished = true
				else:
					sx = minf(sx + SAMPLE_STEP_PX, screen_right)

		if current.size() >= 2:
			polylines.append(current)
		math_polylines[id] = polylines

		var screen_lines: Array = []
		for poly in polylines:
			var screen_poly := PackedVector2Array()
			for p in poly:
				screen_poly.append(math_to_screen(p))
			screen_lines.append(screen_poly)
		_set_polylines(id, screen_lines)

		if polylines.is_empty() and not execute_error.is_empty():
			_report_error(id, execute_error)
		else:
			_report_error(id, "")

	emit_signal("collision_detected", is_colliding)
	emit_signal("target_reached", is_reached)

## Возвращает диапазон математических X, видимых на плоскости.
func _visible_x_range() -> Vector2:
	return Vector2(
		screen_to_math(Vector2(0.0, 0.0)).x,
		screen_to_math(Vector2(size.x, 0.0)).x
	)

## Проверка: находится ли математическая точка внутри любого из полигонов стен.
func _check_point_in_walls(math_point: Vector2) -> bool:
	for wall in maze_renderer.walls:
		if Geometry2D.is_point_in_polygon(math_point, wall):
			return true
	return false

## Проверка: пересекает ли отрезок (a, b) хоть одно ребро стен.
func _check_segment_in_walls(a: Vector2, b: Vector2) -> bool:
	for wall in maze_renderer.walls:
		var n: int = wall.size()
		for i in n:
			var c: Vector2 = wall[i]
			var d: Vector2 = wall[(i + 1) % n]
			if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
				return true
	return false

func _check_point_in_target(math_point: Vector2) -> bool:
	return maze_renderer.target_zone.has_point(math_point)

## Проверка: пересекает ли отрезок (a, b) прямоугольник цели
func _check_segment_in_target(a: Vector2, b: Vector2) -> bool:
	var rect: Rect2 = maze_renderer.target_zone
	if rect.size == Vector2.ZERO:
		return false
	if rect.has_point(a) or rect.has_point(b):
		return true
	var corners: Array[Vector2] = [
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	]
	for i in 4:
		if Geometry2D.segment_intersects_segment(a, b, corners[i], corners[(i + 1) % 4]) != null:
			return true
	return false

func screen_to_math(px: Vector2) -> Vector2:
	var center := size / 2.0 + pan_offset
	var scaled_step := grid_step * zoom_factor
	return Vector2(
		(px.x - center.x) / scaled_step,
		(center.y - px.y) / scaled_step
	)

func math_to_screen(m: Vector2) -> Vector2:
	var center := size / 2.0 + pan_offset
	var scaled_step := grid_step * zoom_factor
	return Vector2(
		center.x + m.x * scaled_step,
		center.y - m.y * scaled_step
	)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_at(event.position, 1.1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_at(event.position, 1.0 / 1.1)
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		pan_offset += event.relative
		_refresh()

func _zoom_at(cursor: Vector2, factor: float) -> void:
	var old_zoom := zoom_factor
	zoom_factor = clampf(zoom_factor * factor, MIN_ZOOM, MAX_ZOOM)
	if is_equal_approx(zoom_factor, old_zoom):
		return
	var k := zoom_factor / old_zoom
	var center_old := size / 2.0 + pan_offset
	pan_offset += (1.0 - k) * (cursor - center_old)
	_refresh()

func _draw() -> void:
	var center := size / 2.0

	_draw_grid(center)
	_draw_axes(center)
	if show_labels:
		_draw_labels(center)

func _draw_grid(_center: Vector2) -> void:
	var step := grid_step * zoom_factor
	var origin := math_to_screen(Vector2.ZERO) # экранная позиция (0,0) в мат. координатах

	# Вертикальные линии
	var x := origin.x
	while x > 0: x -= step
	while x < size.x:
		draw_line(Vector2(x, 0), Vector2(x, size.y), grid_color, 1.0)
		x += step

	# Горизонтальные линии
	var y := origin.y
	while y > 0: y -= step
	while y < size.y:
		draw_line(Vector2(0, y), Vector2(size.x, y), grid_color, 1.0)
		y += step

func _draw_axes(_center: Vector2) -> void:
	var origin := math_to_screen(Vector2.ZERO)
	draw_line(Vector2(0, origin.y), Vector2(size.x, origin.y), axis_color, 2.0)
	draw_line(Vector2(origin.x, 0), Vector2(origin.x, size.y), axis_color, 2.0)

func _draw_labels(_center: Vector2) -> void:
	var font := get_theme_default_font()
	if font == null:
		return

	var step := grid_step * zoom_factor
	if step < 8.0:
		return

	var font_size := 12
	var every := maxi(1, int(ceil(40.0 / step)))
	var origin := math_to_screen(Vector2.ZERO)

	var x_min := int(ceil(screen_to_math(Vector2(0.0, 0.0)).x))
	var x_max := int(floor(screen_to_math(Vector2(size.x, 0.0)).x))
	for n in range(x_min, x_max + 1):
		if n == 0 or n % every != 0:
			continue
		var pos := math_to_screen(Vector2(n, 0.0))
		var label_pos := Vector2(pos.x - 20.0, clampf(origin.y + 18.0, 14.0, size.y - 4.0))
		draw_string(font, label_pos, str(n), HORIZONTAL_ALIGNMENT_CENTER, 40.0, font_size, label_color)

	var y_min := int(ceil(screen_to_math(Vector2(0.0, size.y)).y))
	var y_max := int(floor(screen_to_math(Vector2(0.0, 0.0)).y))
	for n in range(y_min, y_max + 1):
		if n == 0 or n % every != 0:
			continue
		var pos := math_to_screen(Vector2(0.0, n))
		var label_pos := Vector2(clampf(origin.x - 44.0, 4.0, size.x - 44.0), pos.y + 4.0)
		draw_string(font, label_pos, str(n), HORIZONTAL_ALIGNMENT_RIGHT, 40.0, font_size, label_color)
