extends Node2D

@onready var plane: CoordinatePlane = $GameWorld/CoordinatePlane
@onready var status_label: Label = $UI/ScrollContainer/VBoxContainer/Status
@onready var gap_status_label: Label = $UI/ScrollContainer/VBoxContainer/GapStatus
@onready var task_panel: Label = $UI/ScrollContainer/VBoxContainer/TaskPanel
@onready var function_list: VBoxContainer = $UI/ScrollContainer/VBoxContainer/FunctionList
@onready var parameters_panel: VBoxContainer = $UI/ScrollContainer/VBoxContainer/ParametersPanel
@onready var add_function_button: Button = $UI/ScrollContainer/VBoxContainer/AddFunctionButton

const FUNCTION_ROW_SCENE = preload("res://scenes/function_row.tscn")
## Ширина участка новой функции в режиме цепочки по умолчанию.
const CHAIN_DEFAULT_STEP := 5.0
## Точность значения параметра SpinBox. Нужна ненулевая величина:
## при step = 0 Godot выводит сырое значение float (0.2799999999999994),
## а с этим шагом значение округляется и красиво отображается.
const PARAM_VALUE_STEP := 1e-9

var current_level: LevelData
var rows: Array[FunctionRow] = []
var _chain_mode: bool = false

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
	current_level = data
	_chain_mode = data.chain_domains
	task_panel.text = data.task_text
	status_label.text = data.level_name
	plane.set_level_data(data)
	add_function_button.visible = not data.functions_fixed

	# Очищает UI
	_clear_children(function_list)
	rows.clear()
	_clear_children(parameters_panel)
	gap_status_label.visible = _chain_mode
	gap_status_label.text = ""

	if data.functions_fixed:
		for function_data in data.fixed_functions:
			_add_function_row_with(
				function_data.formula,
				function_data.color,
				false,
				Vector2(function_data.domain_left, function_data.domain_right),
				_chain_mode
			)
	else:
		if _chain_mode:
			var start := data.chain_start_x
			_add_function_row_with("", Color.WHITE, true, Vector2(start, start + CHAIN_DEFAULT_STEP), true)
		else:
			# Добавляет одну пустую строку для начала
			_add_function_row()

	if _chain_mode:
		_sync_chain_domains()
	_update_gap_status()

func _add_function_row() -> void:
	if _chain_mode:
		var left := current_level.chain_start_x
		if not rows.is_empty():
			left = rows.back().get_domain().y
		_add_function_row_with("", Color.WHITE, true, Vector2(left, left + CHAIN_DEFAULT_STEP), true)
		_sync_chain_domains()
	else:
		_add_function_row_with("", Color.WHITE, true)
	_update_gap_status()

func _add_function_row_with(formula: String, color: Color, editable: bool, domain: Vector2 = FunctionData.DEFAULT_DOMAIN, chain_mode: bool = false) -> FunctionRow:
	var row = FUNCTION_ROW_SCENE.instantiate()
	function_list.add_child(row)
	rows.append(row)
	row.configure(formula, color, editable, domain, chain_mode)
	row.formula_changed.connect(_on_row_formula_changed)
	row.delete_requested.connect(_on_row_delete)
	row.domain_changed.connect(_on_row_domain_changed)
	if not formula.strip_edges().is_empty():
		plane.add_function(str(row.get_instance_id()), formula, color, domain)
	if editable:
		row.call_deferred("focus_formula")
	return row

func _clear_children(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

func _on_row_formula_changed(row: FunctionRow, formula: String, color: Color) -> void:
	var id = str(row.get_instance_id())
	plane.add_function(id, formula, color, row.get_domain())
	_update_gap_status()

func _on_row_domain_changed(row: FunctionRow, domain: Vector2) -> void:
	var id = str(row.get_instance_id())
	plane.set_function_domain(id, domain)
	if _chain_mode:
		_sync_chain_domains()
	_update_gap_status()

func _on_row_delete(row: FunctionRow) -> void:
	var id = str(row.get_instance_id())
	plane.remove_function(id)
	rows.erase(row)
	row.queue_free()
	if _chain_mode:
		_sync_chain_domains()
	_update_gap_status()

## В режиме цепочки выставляет левые границы областей определения:
## у первой функции — chain_start_x, у каждой следующей —
## правая граница предыдущей функции.
func _sync_chain_domains() -> void:
	if not _chain_mode:
		return
	var left := current_level.chain_start_x if current_level != null else FunctionData.DEFAULT_DOMAIN.x
	for row in rows:
		if not is_instance_valid(row):
			continue
		var right := row.get_domain().y
		var new_domain := Vector2(left, right)
		if new_domain != row.get_domain():
			row.apply_domain(new_domain)
			row.revalidate_domain()
		var id := str(row.get_instance_id())
		if plane.domains.get(id) != new_domain:
			plane.set_function_domain(id, new_domain)
		left = right

## Обновляет статус под статусом уровня: есть ли разрыв между соседними функциями.
## [br] Порядок функций — сверху вниз в списке (массив rows), а не порядок в словаре.
func _update_gap_status() -> void:
	if not _chain_mode:
		gap_status_label.visible = false
		gap_status_label.text = ""
		return

	gap_status_label.visible = true
	if rows.size() < 2:
		gap_status_label.text = "Недостаточно функций для проверки разрыва."
		gap_status_label.modulate = Color.WHITE
		return

	var gap_lines: PackedStringArray = []
	var unknown_lines: PackedStringArray = []
	for i in range(rows.size() - 1):
		var first_row: FunctionRow = rows[i]
		var second_row: FunctionRow = rows[i + 1]
		if not is_instance_valid(first_row) or not is_instance_valid(second_row):
			continue
		var boundary := first_row.get_domain().y
		var first_ok := first_row.get_domain().x < first_row.get_domain().y
		var second_ok := second_row.get_domain().x < second_row.get_domain().y
		var first_value := NAN
		var second_value := NAN
		if first_ok:
			first_value = plane.evaluate_function_at(str(first_row.get_instance_id()), boundary)
		if second_ok:
			second_value = plane.evaluate_function_at(str(second_row.get_instance_id()), boundary)
		if not is_finite(first_value) or not is_finite(second_value):
			unknown_lines.append("Невозможно проверить разрыв между функциями %d и %d (x = %s)." % [i + 1, i + 2, format_number(boundary)])
			continue
		if not is_equal_approx(first_value, second_value):
			gap_lines.append("Разрыв между функциями %d и %d (x = %s): f₁ = %s, f₂ = %s." % [
				i + 1, i + 2, format_number(boundary), format_number(first_value), format_number(second_value)
			])

	if gap_lines.is_empty() and unknown_lines.is_empty():
		gap_status_label.text = "Разрывов нет."
		gap_status_label.modulate = Color.GREEN
	else:
		var all_lines := gap_lines
		all_lines.append_array(unknown_lines)
		gap_status_label.text = "\n".join(all_lines)
		gap_status_label.modulate = Color(1.0, 0.55, 0.55) if not gap_lines.is_empty() else Color(1.0, 0.85, 0.4)

## Форматирует число для вывода в статусе разрыва.
func format_number(value: float) -> String:
	var rounded := snappedf(value, 0.001)
	if is_equal_approx(rounded, roundf(rounded)):
		return str(int(roundf(rounded)))
	return String.num(rounded, 3)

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
		slider.custom_minimum_size.x = 160

		var spin = SpinBox.new()
		spin.min_value = param_min
		spin.max_value = param_max
		# Маленький step сохраняет высокую точность ручного ввода,
		# убирает артефакты float при выводе, а стрелки по-прежнему
		# меняют значение шагами по 0.01.
		spin.step = PARAM_VALUE_STEP
		spin.custom_arrow_step = 0.01
		spin.value = params[param_name]
		spin.custom_minimum_size.x = 95

		slider.value_changed.connect(func(v):
			spin.set_value_no_signal(v)
			plane.update_parameter(param_name, v)
			_update_gap_status()
		)

		spin.value_changed.connect(func(v):
			# Ползунок не должен затирать введённое вручную точное значение:
			# синхронизируем его без сигнала (он покажет ближайшее значение шага 0.01).
			slider.set_value_no_signal(v)
			plane.update_parameter(param_name, v)
			_update_gap_status()
		)

		hbox.add_child(label)
		hbox.add_child(slider)
		hbox.add_child(spin)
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
