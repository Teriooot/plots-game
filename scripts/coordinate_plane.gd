class_name CoordinatePlane
extends Control

@export var grid_step: float = 50.0
@export var axis_color := Color.BLACK
@export var grid_color := Color(0.8, 0.8, 0.8, 0.3)
@export var label_color := Color.DARK_GRAY
@export var show_labels: bool = true

@export var line_width: float = 2.0

@onready var maze_renderer: Node2D = $MazeRenderer
@onready var graph_container: Node2D = $GraphContainer

var zoom_factor: float = 1.0
var pan_offset: Vector2 = Vector2.ZERO

var formulas: Dictionary = {} # { id: String }
var expressions: Dictionary = {} # { id: Expression }
var active_lines: Dictionary = {} # { id: Line2D }
var active_params: Dictionary = {} # { "k": 1.0 }
var param_sliders: Dictionary = {} # { "k": HScrollBar }

# Сигналы для Status'а уровня
signal collision_detected(is_colliding: bool)
signal target_reached(is_reached: bool)

signal params_changed(new_params: Dictionary)

func _ready() -> void:
	resized.connect(_refresh)

func _refresh() -> void:
	queue_redraw()
	if maze_renderer:
		maze_renderer.queue_redraw()
	if not expressions.is_empty():
		_update_all_graphs()

func set_level_data(data: LevelData) -> void:
	for line in active_lines.values(): line.queue_free()
	active_lines.clear()
	formulas.clear()
	expressions.clear()
	active_params.clear()
	
	maze_renderer.walls = data.walls
	maze_renderer.target_zone = data.target_zone
	maze_renderer.queue_redraw()
	_refresh()

## Извлекает все буквенные переменные из формулы (кроме "x" и "y").
## [br] "y" запрещён.
## [br] formula: String -- сама функция.
## [br] Возвращает массив уникальных переменных.
func _extract_params(formula: String) -> Array[String]:
	var found: Array[String] = []
	# Регулярка
	var regex := RegEx.new()
	regex.compile("\\b[a-zA-Z]\\b")
	
	var builtins := ["x"]
	var not_allowed := ["y"]
	
	for result in regex.search_all(formula):
		var token = result.get_string()
		if token in not_allowed:
			found.append("err")
			break
		if token in builtins or token in found:
			continue
		if token.is_valid_float() or token.is_valid_int():
			continue
		found.append(token)
	return found

func add_function(id: String, formula: String, color: Color) -> void:
	formulas[id] = formula
	
	var found_params = _extract_params(formula)
	var new_params_added := false
	for p in found_params:
		if p == "err":
			print("err in add_function()")
			return
		if not active_params.has(p):
			active_params[p] = 1.0
			new_params_added = true
	
	if new_params_added:
		_reparse_all()
		emit_signal("params_changed", active_params)
	else:
		_reparse_one(id)
	
	if not active_lines.has(id):
		var line := Line2D.new()
		line.width = line_width
		graph_container.add_child(line)
		active_lines[id] = line
	
	active_lines[id].default_color = color
	_update_all_graphs()

## Обновляет параметры для всех выражений.
## [br] Нужно, так как имеет значение порядок параметров.
func _reparse_all() -> void:
	var param_names: Array = ["x"]
	param_names.append_array(active_params.keys())
	for id in formulas:
		var expr := Expression.new()
		if expr.parse(formulas[id], param_names) == OK:
			expressions[id] = expr
		else:
			print("Ошибка в ", formulas[id], ": ", expr.get_error_text())

## Обновляет параметры для одного конкретного выражения.
func _reparse_one(id: String) -> void:
	var param_names: Array = ["x"]
	param_names.append_array(active_params.keys())
	var expr := Expression.new()
	if expr.parse(formulas[id], param_names) == OK:
		expressions[id] = expr

func remove_function(id: String) -> void:
	if active_lines.has(id):
		active_lines[id].queue_free()
		active_lines.erase(id)
	if expressions.has(id):
		expressions.erase(id)
	if formulas.has(id):
		formulas.erase(id)
	_update_all_graphs()

func update_parameter(param_name: String, value: float) -> void:
	active_params[param_name] = value
	_update_all_graphs()

func _update_all_graphs() -> void:
	var is_colliding := false
	var is_reached := false
	
	for id in expressions:
		var expr = expressions[id]
		var line = active_lines[id]
		var pts := PackedVector2Array()
		
		# Проходим по экрану слева направо
		for sx in range(0, int(size.x), 2): # Шаг 2 пикселя для оптимизации
			var mx := screen_to_math(Vector2(sx, 0)).x
			
			var args = [mx]
			for p in active_params.values():
				args.append(p)
			
			var my = expr.execute(args)
			if expr.has_execute_failed():
				print("Ошибка в ", formulas[id], ": ", expr.get_error_text())
				break
			
			var screen_pos = math_to_screen(Vector2(mx, my))
			pts.append(screen_pos)
			
			# --- ПРОВЕРКА КОЛЛИЗИЙ (Математическая) ---
			# Проверка, не попала ли точка в стену
			if _check_point_in_walls(Vector2(mx, my)):
				is_colliding = true
			
			# Проверка достижения цели
			if _check_point_in_target(Vector2(mx, my)):
				is_reached = true
			
		line.points = pts
		
	emit_signal("collision_detected", is_colliding)
	emit_signal("target_reached", is_reached)

## Проверка: находится ли математическая точка внутри любого из полигонов стен
func _check_point_in_walls(math_point: Vector2) -> bool:
	for wall in maze_renderer.walls:
		if Geometry2D.is_point_in_polygon(math_point, wall):
			return true
	return false

func _check_point_in_target(math_point: Vector2) -> bool:
	return maze_renderer.target_zone.has_point(math_point)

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
	zoom_factor *= factor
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

func _draw_labels(center: Vector2) -> void:
	pass
