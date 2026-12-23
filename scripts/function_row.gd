class_name FunctionRow
extends VBoxContainer

signal formula_changed(row: FunctionRow, formula: String, color: Color)
signal delete_requested(row: FunctionRow)
signal domain_changed(row: FunctionRow, domain: Vector2)
signal parameter_changed(row: FunctionRow, param_name: String, value: float)

## Точность SpinBox: с нулевым step Godot выводит сырой float (0.2799999999999994).
const PARAM_VALUE_STEP := 1e-9

@onready var color_picker_button: ColorPickerButton = $Row/ColorPickerButton
@onready var formula_input: LineEdit = $Row/FormulaInput
@onready var delete_button: Button = $Row/DeleteButton
@onready var domain_left_input: LineEdit = $DomainRow/DomainLeftInput
@onready var domain_right_input: LineEdit = $DomainRow/DomainRightInput
@onready var error_label: Label = $ErrorLabel
@onready var parameters_title: Label = $ParametersTitle
@onready var parameters_panel: VBoxContainer = $ParametersPanel

var _last_formula: String = ""
var _last_color: Color = Color.WHITE
var _domain: Vector2 = FunctionData.DEFAULT_DOMAIN
var _formula_error: String = ""
var _domain_error: String = ""
var _chain_mode: bool = false

func _ready() -> void:
	_last_formula = formula_input.text
	_last_color = color_picker_button.color

	formula_input.text_submitted.connect(_on_submit)
	formula_input.focus_exited.connect(_on_submit)
	color_picker_button.color_changed.connect(_on_color_changed)
	delete_button.pressed.connect(func(): delete_requested.emit(self))
	domain_left_input.text_submitted.connect(_on_domain_submit)
	domain_left_input.focus_exited.connect(_on_domain_submit)
	domain_right_input.text_submitted.connect(_on_domain_submit)
	domain_right_input.focus_exited.connect(_on_domain_submit)

	set_error("")

## Настраивает строку: начальные формулу, цвет, область определения
## и режим редактирования.
## [br] Область определения можно менять всегда, даже если formula_input заблокирован.
## [br] В режиме цепочки (chain_mode) редактируется только правая граница.
func configure(formula: String, color: Color, editable: bool = true, domain: Vector2 = FunctionData.DEFAULT_DOMAIN, chain_mode: bool = false) -> void:
	_chain_mode = chain_mode
	formula_input.text = formula
	color_picker_button.color = color
	_last_formula = formula
	_last_color = color

	formula_input.editable = editable
	formula_input.clear_button_enabled = editable
	color_picker_button.disabled = not editable
	delete_button.visible = editable

	domain_left_input.editable = not chain_mode
	domain_left_input.clear_button_enabled = not chain_mode
	if chain_mode:
		domain_left_input.tooltip_text = "Левая граница равна правой границе предыдущей функции"
		domain_left_input.modulate = Color(1, 1, 1, 0.65)
	else:
		domain_left_input.tooltip_text = ""
		domain_left_input.modulate = Color.WHITE

	apply_domain(domain)
	set_domain_error(_domain_validation_message(domain.x, domain.y))

## Применяет область определения к строке без испускания сигналов.
func apply_domain(domain: Vector2) -> void:
	_domain = domain
	domain_left_input.text = _format_domain_value(domain.x)
	domain_right_input.text = _format_domain_value(domain.y)

## Перепроверяет ошибку области определения для текущих значений.
func revalidate_domain() -> void:
	set_domain_error(_domain_validation_message(_domain.x, _domain.y))

## Посылает сигнал, если формула или цвет действительно изменились.
## [br] Защищает от двойной отправки при Enter + потере фокуса.
func _emit_if_changed() -> void:
	var formula := formula_input.text
	var color := color_picker_button.color
	if formula == _last_formula and color == _last_color:
		return
	_last_formula = formula
	_last_color = color
	formula_changed.emit(self, formula, color)

## Посылает сигнал об изменении текста.
func _on_submit(_text: String = "") -> void:
	_emit_if_changed()

## Посылает сигнал об изменении цвета графика функции.
func _on_color_changed(_c: Color) -> void:
	_emit_if_changed()

func _format_domain_value(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return String.num(value, 6)

func _parse_domain_value(text: String) -> float:
	var stripped := text.strip_edges()
	if stripped.is_empty() or not stripped.is_valid_float():
		return NAN
	var value := stripped.to_float()
	if not is_finite(value):
		return NAN
	return value

func _domain_validation_message(left: float, right: float) -> String:
	if not is_finite(left) or not is_finite(right):
		return "Введите числа в границы области определения."
	if left >= right:
		return "Левая граница должна быть меньше правой."
	return ""

func set_domain_error(message: String) -> void:
	_domain_error = message
	_refresh_error_label()

func _refresh_error_label() -> void:
	var messages: PackedStringArray = []
	if not _formula_error.is_empty():
		messages.append(_formula_error)
	if not _domain_error.is_empty():
		messages.append(_domain_error)
	error_label.text = "\n".join(messages)
	error_label.visible = not messages.is_empty()

func _on_domain_submit(_text: String = "") -> void:
	if _chain_mode:
		_submit_chain_right()
		return
	_submit_full_domain()

## В режиме цепочки пользователь задаёт только правую границу;
## левая приходит из соседней функции и только проверяется.
func _submit_chain_right() -> void:
	var right := _parse_domain_value(domain_right_input.text)
	var left := _domain.x
	var message := _domain_validation_message(left, right)
	if not message.is_empty():
		set_domain_error(message)
		return
	set_domain_error("")
	var proposed := Vector2(left, right)
	if proposed != _domain:
		_domain = proposed
		domain_changed.emit(self, proposed)

func _submit_full_domain() -> void:
	var left := _parse_domain_value(domain_left_input.text)
	var right := _parse_domain_value(domain_right_input.text)
	var message := _domain_validation_message(left, right)
	if not message.is_empty():
		set_domain_error(message)
		return

	set_domain_error("")
	var domain := Vector2(left, right)
	if domain != _domain:
		_domain = domain
		domain_changed.emit(self, domain)

## Показывает ошибку под строкой ввода; пустая строка скрывает её.
func set_error(message: String) -> void:
	_formula_error = message
	_refresh_error_label()

func focus_formula() -> void:
	formula_input.grab_focus()

func get_formula() -> String:
	return formula_input.text

func get_color() -> Color:
	return color_picker_button.color

func get_domain() -> Vector2:
	return _domain

## Перестраивает UI параметров этой функции. Параметры принадлежат только
## этой строке-участку и не зависят от параметров других функций.
func set_parameters(params: Dictionary, param_range: Vector2) -> void:
	for child in parameters_panel.get_children():
		parameters_panel.remove_child(child)
		child.queue_free()
	parameters_title.visible = not params.is_empty()

	for param_name in params:
		var hbox = HBoxContainer.new()

		var label = Label.new()
		label.text = param_name
		label.custom_minimum_size.x = 30

		var slider = HSlider.new()
		slider.min_value = param_range.x
		slider.max_value = param_range.y
		slider.step = 0.01
		slider.value = params[param_name]
		slider.custom_minimum_size.x = 150

		var spin = SpinBox.new()
		spin.min_value = param_range.x
		spin.max_value = param_range.y
		spin.step = PARAM_VALUE_STEP
		spin.custom_arrow_step = 0.01
		spin.value = params[param_name]
		spin.custom_minimum_size.x = 95

		slider.value_changed.connect(func(v):
			spin.set_value_no_signal(v)
			parameter_changed.emit(self, param_name, v)
		)

		spin.value_changed.connect(func(v):
			slider.set_value_no_signal(v)
			parameter_changed.emit(self, param_name, v)
		)

		hbox.add_child(label)
		hbox.add_child(slider)
		hbox.add_child(spin)
		parameters_panel.add_child(hbox)
