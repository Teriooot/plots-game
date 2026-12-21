class_name FunctionRow
extends VBoxContainer

signal formula_changed(row: FunctionRow, formula: String, color: Color)
signal delete_requested(row: FunctionRow)

@onready var color_picker_button: ColorPickerButton = $Row/ColorPickerButton
@onready var formula_input: LineEdit = $Row/FormulaInput
@onready var delete_button: Button = $Row/DeleteButton
@onready var error_label: Label = $ErrorLabel

var _last_formula: String = ""
var _last_color: Color = Color.WHITE

func _ready() -> void:
	_last_formula = formula_input.text
	_last_color = color_picker_button.color

	formula_input.text_submitted.connect(_on_submit)
	formula_input.focus_exited.connect(_on_submit)
	color_picker_button.color_changed.connect(_on_color_changed)
	delete_button.pressed.connect(func(): delete_requested.emit(self))

	set_error("")

## Настраивает строку: начальные формулу и цвет, а также режим редактирования.
func configure(formula: String, color: Color, editable: bool = true) -> void:
	formula_input.text = formula
	color_picker_button.color = color
	_last_formula = formula
	_last_color = color

	formula_input.editable = editable
	formula_input.clear_button_enabled = editable
	color_picker_button.disabled = not editable
	delete_button.visible = editable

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

## Показывает ошибку под строкой ввода; пустая строка скрывает её.
func set_error(message: String) -> void:
	error_label.text = message
	error_label.visible = not message.is_empty()

func focus_formula() -> void:
	formula_input.grab_focus()

func get_formula() -> String:
	return formula_input.text

func get_color() -> Color:
	return color_picker_button.color
