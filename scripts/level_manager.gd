extends Node2D

@onready var plane: CoordinatePlane = $GameWorld/CoordinatePlane
@onready var status_label: Label = $UI/ScrollContainer/VBoxContainer/Status
@onready var task_panel: Label = $UI/ScrollContainer/VBoxContainer/TaskPanel
@onready var function_list: VBoxContainer = $UI/ScrollContainer/VBoxContainer/FunctionList
@onready var parameters_panel: VBoxContainer = $UI/ScrollContainer/VBoxContainer/ParametersPanel
@onready var add_function_button: Button = $UI/ScrollContainer/VBoxContainer/AddFunctionButton

const FUNCTION_ROW_SCENE = preload("res://scenes/function_row.tscn")

var current_level: LevelData
var rows: Array[FunctionRow] = []

func _ready() -> void:
	current_level = GameManager.current_level
	if current_level == null:
		current_level = load("res://resources/levels/level_1.tres")

	plane.collision_detected.connect(_on_collision)
	plane.target_reached.connect(_on_target_reached)
	plane.params_changed.connect(_on_params_changed)
	plane.formula_error.connect(_on_formula_error)

	add_function_button.pressed.connect(_add_function_row)

	_load_level(current_level)

## Загружает ресурсы уровня из LevelData
func _load_level(data: LevelData) -> void:
	task_panel.text = data.task_text
	status_label.text = data.level_name
	plane.set_level_data(data)
	add_function_button.visible = not data.functions_fixed

	# Очищает UI
	_clear_children(function_list)
	rows.clear()
	_clear_children(parameters_panel)

	if data.functions_fixed:
		for function_data in data.fixed_functions:
			_add_function_row_with(function_data.formula, function_data.color, false)
	else:
		# Добавляет одну пустую строку для начала
		_add_function_row()

func _add_function_row() -> void:
	_add_function_row_with("", Color.WHITE, true)

func _add_function_row_with(formula: String, color: Color, editable: bool) -> FunctionRow:
	var row = FUNCTION_ROW_SCENE.instantiate()
	function_list.add_child(row)
	rows.append(row)
	row.configure(formula, color, editable)
	row.formula_changed.connect(_on_row_formula_changed)
	row.delete_requested.connect(_on_row_delete)
	if not formula.strip_edges().is_empty():
		plane.add_function(str(row.get_instance_id()), formula, color)
	if editable:
		row.call_deferred("focus_formula")
	return row

func _clear_children(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

func _on_row_formula_changed(row: FunctionRow, formula: String, color: Color) -> void:
	var id = str(row.get_instance_id())
	plane.add_function(id, formula, color)

func _on_row_delete(row: FunctionRow) -> void:
	var id = str(row.get_instance_id())
	plane.remove_function(id)
	rows.erase(row)
	row.queue_free()

func _on_formula_error(id: String, message: String) -> void:
	var row := _find_row(id)
	if row == null:
		return
	row.set_error(message)

func _find_row(id: String) -> FunctionRow:
	for row in rows:
		if is_instance_valid(row) and str(row.get_instance_id()) == id:
			return row
	return null

func _on_params_changed(params: Dictionary) -> void:
	# Пересобирает UI ползунков
	_clear_children(parameters_panel)

	var param_min: float = current_level.param_range.x
	var param_max: float = current_level.param_range.y

	for param_name in params:
		var hbox = HBoxContainer.new()

		var label = Label.new()
		label.text = param_name
		label.custom_minimum_size.x = 30

		var slider = HSlider.new()
		slider.min_value = param_min
		slider.max_value = param_max
		slider.step = 0.01
		slider.value = params[param_name]
		slider.custom_minimum_size.x = 200

		var value_label = Label.new()
		value_label.text = "%.2f" % params[param_name]
		value_label.custom_minimum_size.x = 60

		slider.value_changed.connect(func(v):
			value_label.text = "%.2f" % v
			plane.update_parameter(param_name, v)
		)

		hbox.add_child(label)
		hbox.add_child(slider)
		hbox.add_child(value_label)
		parameters_panel.add_child(hbox)

func _on_collision(is_colliding: bool) -> void:
	if is_colliding:
		status_label.text = "СТОЛКНОВЕНИЕ!"
		status_label.modulate = Color.RED
	else:
		status_label.text = current_level.level_name
		status_label.modulate = Color.WHITE

func _on_target_reached(is_reached: bool) -> void:
	if is_reached and status_label.text != "СТОЛКНОВЕНИЕ!":
		status_label.text = "ЦЕЛЬ ДОСТИГНУТА!"
		status_label.modulate = Color.GREEN
