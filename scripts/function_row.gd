class_name FunctionRow
extends HBoxContainer

signal formula_changed(row: FunctionRow, formula: String, color: Color)
signal delete_requested(row: FunctionRow)

@onready var color_picker_button: ColorPickerButton = $ColorPickerButton
@onready var formula_input: LineEdit = $FormulaInput
@onready var delete_button: Button = $DeleteButton

func _ready() -> void:
	formula_input.text_submitted.connect(_on_submit)
	formula_input.focus_exited.connect(_on_submit.bind(formula_input.text))
	color_picker_button.color_changed.connect(_on_color_changed)
	delete_button.pressed.connect(func(): delete_requested.emit(self))

## Посылает сигнал об изменении текста.
## [br] При этом отсылает сам узел ввода функции,
## [br] введённый текст и цвет графика функции
func _on_submit(_text: String = "") -> void:
	formula_changed.emit(self, formula_input.text, color_picker_button.color)

## Посылает сигнал об изменении цвета графика функции.
## [br] При этом отсылает сам узел ввода функции,
## [br] введённый текст и цвет графика функции
func _on_color_changed(_c: Color) -> void:
	formula_changed.emit(self, formula_input.text, color_picker_button.color)

func get_formula() -> String:
	return formula_input.text

func get_color() -> Color:
	return color_picker_button.color
