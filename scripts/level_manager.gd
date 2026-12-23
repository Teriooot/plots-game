extends Node2D

@onready var plane: CoordinatePlane = $GameWorld/CoordinatePlane
@onready var status_label: Label = $UI/ScrollContainer/VBoxContainer/Status
@onready var gap_status_label: Label = $UI/ScrollContainer/VBoxContainer/GapStatus
@onready var task_panel: Label = $UI/ScrollContainer/VBoxContainer/TaskPanel
@onready var sections_title: Label = $UI/ScrollContainer/VBoxContainer/SectionsTitle
@onready var function_tabs: TabContainer = $UI/ScrollContainer/VBoxContainer/FunctionTabContainer
@onready var add_function_button: Button = $UI/ScrollContainer/VBoxContainer/AddFunctionButton

const FUNCTION_ROW_SCENE = preload("res://scenes/function_row.tscn")
## Ширина участка новой функции в режиме цепочки по умолчанию.
const CHAIN_DEFAULT_STEP := 5.0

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

	# Очищает UI: каждая вкладка TabContainer — отдельный участок функции.
	_clear_tabs()
	rows.clear()
	plane.active_params.clear()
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
	if function_tabs.get_tab_count() > 0:
		function_tabs.current_tab = 0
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
	var row: FunctionRow = FUNCTION_ROW_SCENE.instantiate()
	function_tabs.add_child(row)
	rows.append(row)
	row.configure(formula, color, editable, domain, chain_mode)
	row.formula_changed.connect(_on_row_formula_changed)
	row.delete_requested.connect(_on_row_delete)
	row.domain_changed.connect(_on_row_domain_changed)
	row.parameter_changed.connect(_on_row_parameter_changed)
	if not formula.strip_edges().is_empty():
		plane.add_function(str(row.get_instance_id()), formula, color, domain)
	_update_tab_titles()
	if editable:
		row.call_deferred("focus_formula")
	return row

func _clear_tabs() -> void:
	for child in function_tabs.get_children():
		function_tabs.remove_child(child)
		child.queue_free()

## Вкладки называются по порядку: 1, 2, 3, ...
func _update_tab_titles() -> void:
	for i in rows.size():
		if is_instance_valid(rows[i]):
			function_tabs.set_tab_title(i, str(i + 1))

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

func _on_row_parameter_changed(row: FunctionRow, param_name: String, value: float) -> void:
	plane.update_parameter(str(row.get_instance_id()), param_name, value)
	_update_gap_status()

func _on_row_delete(row: FunctionRow) -> void:
	var id = str(row.get_instance_id())
	plane.remove_function(id)
	var index := rows.find(row)
	rows.erase(row)
	if index >= 0 and index < function_tabs.get_tab_count() and function_tabs.get_tab_control(index) == row:
		function_tabs.remove_child(row)
	row.queue_free()
	_update_tab_titles()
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
## [br] Порядок функций — порядок участков (вкладок слева направо), массив rows.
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
	var tolerance: float = maxf(current_level.gap_tolerance, 0.0)
	var within_tolerance := false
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
		var difference := absf(first_value - second_value)
		var gap_ok := false
		if tolerance > 0.0:
			gap_ok = difference <= tolerance
		else:
			gap_ok = is_equal_approx(first_value, second_value)
		if not gap_ok:
			gap_lines.append("Разрыв между функциями %d и %d (x = %s): f₁ = %s, f₂ = %s." % [
				i + 1, i + 2, format_number(boundary), format_number(first_value), format_number(second_value)
			])
		elif not is_equal_approx(first_value, second_value):
			within_tolerance = true

	if gap_lines.is_empty() and unknown_lines.is_empty():
		if within_tolerance and tolerance > 0.0:
			gap_status_label.text = "Разрыв в пределах допуска (%s)." % String.num(tolerance, 6)
		else:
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

## Пересобирает UI параметров только у изменившейся функции.
func _on_params_changed(id: String, params: Dictionary) -> void:
	var row := _find_row(id)
	if row == null:
		return
	row.set_parameters(params, current_level.param_range)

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
